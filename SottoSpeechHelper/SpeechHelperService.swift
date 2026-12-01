import Foundation
import os

/// All host state is confined to the main actor; XPC callbacks hop there explicitly.
@MainActor
final class SpeechHelperHost {
    private let build: String
    private let service: LocalTranscriptionService
    private var lifetime = HelperIdleController()
    private var idleTimer: DispatchSourceTimer?
    private var pressureSource: DispatchSourceMemoryPressure?
    private var connections: [UUID: NSXPCConnection] = [:]
    private var tasks: [String: Task<Void, Never>] = [:]
    private static let logger = Logger(subsystem: "com.divingsbysangam.sotto", category: "SpeechHelper")

    init(build: String, manifestURL: URL, tokenizerManifestURL: URL) {
        self.build = build
        service = LocalTranscriptionService(manifestURL: manifestURL, tokenizerManifestURL: tokenizerManifestURL,
                                            downloadBase: ModelStorageMigration.downloadBase, allowDownloads: false)
        let source = DispatchSource.makeMemoryPressureSource(eventMask: [.warning, .critical], queue: .main)
        source.setEventHandler { [weak self, weak source] in
            guard let source else { return }
            Task { @MainActor in
                guard let self else { return }
                let pressure: HelperIdleController.Pressure = source.data.contains(.critical) ? .critical : .warning
                self.apply(self.lifetime.pressure(pressure))
            }
        }
        pressureSource = source
        source.resume()
        apply(lifetime.start())
    }

    func connected(_ connection: NSXPCConnection, id: UUID) {
        connections[id] = connection
        apply(lifetime.connect())
    }

    func disconnected(_ id: UUID) {
        guard connections.removeValue(forKey: id) != nil else { return }
        let prefix = id.uuidString + ":"
        for (key, task) in tasks where key.hasPrefix(prefix) { task.cancel() }
        apply(lifetime.disconnect())
    }

    func snapshot() -> SpeechHelperStatus {
        let phase: String
        switch service.phase {
        case .idle: phase = "idle"
        case .downloading: phase = "downloading"
        case .loading: phase = service.verification == .checking ? "verifying" : "loading"
        case .ready: phase = "ready"
        case .failed: phase = "failed"
        }
        return SpeechHelperStatus(build: build, phase: phase, progress: service.downloadProgress,
                                  verified: service.verification == .verified, canRetry: service.canRetry,
                                  message: service.loadError)
    }

    func handshake(_ requestedBuild: String) -> SpeechHelperResponse {
        guard requestedBuild == build else {
            return SpeechHelperResponse(code: .staleBuild, message: "Speech helper build differs from the app.")
        }
        return SpeechHelperResponse(status: snapshot())
    }

    func start(id: String, connectionID: UUID, reply: @escaping (Data) -> Void,
               operation: @escaping @MainActor () async throws -> SpeechHelperResponse) {
        let key = connectionID.uuidString + ":" + id
        guard UUID(uuidString: id) != nil, tasks[key] == nil else {
            reply(Self.encode(SpeechHelperResponse(code: .invalidRequest, message: "Invalid request.")))
            return
        }
        apply(lifetime.requestStarted())
        tasks[key] = Task { @MainActor in
            defer {
                tasks.removeValue(forKey: key)
                apply(lifetime.requestEnded())
            }
            do {
                let result = try await operation()
                try Task.checkCancellation()
                reply(Self.encode(result))
            } catch is CancellationError {
                reply(Self.encode(SpeechHelperResponse(code: .cancelled, message: "Request cancelled.")))
            } catch let error as LocalTranscriptionError where error.isModelLoadFailure {
                reply(Self.encode(SpeechHelperResponse(code: .modelUnavailable, message: "Speech model is unavailable.")))
            } catch {
                reply(Self.encode(SpeechHelperResponse(code: .failure, message: "Speech request failed.")))
            }
        }
    }

    func cancel(_ requestID: String, connectionID: UUID) {
        tasks[connectionID.uuidString + ":" + requestID]?.cancel()
    }

    func warmUp() async throws -> SpeechHelperResponse {
        _ = try await service.ensureModelLoaded()
        return SpeechHelperResponse(status: snapshot())
    }

    func retry() async -> SpeechHelperResponse {
        await service.retryLoad()
        return SpeechHelperResponse(status: snapshot())
    }

    func transcribe(_ handle: FileHandle, extension ext: String, translate: Bool, options: SpeechRequestOptions) async throws -> SpeechHelperResponse {
        defer { try? handle.close() }
        try handle.seek(toOffset: 0)
        let url = URL(fileURLWithPath: "/dev/fd/\(handle.fileDescriptor)")
        let result = try await service.transcribe(audioURL: url, translate: translate, request: options)
        return SpeechHelperResponse(status: snapshot(), text: result.text, language: result.language)
    }

    func preview(_ data: Data, options: SpeechRequestOptions) async throws -> SpeechHelperResponse {
        guard data.count <= 2_000_000, data.count.isMultiple(of: MemoryLayout<Float>.size) else {
            return SpeechHelperResponse(code: .invalidRequest, message: "Invalid audio preview.")
        }
        var samples = [Float](repeating: 0, count: data.count / MemoryLayout<Float>.size)
        _ = samples.withUnsafeMutableBytes { data.copyBytes(to: $0) }
        let result = await service.previewTranscribe(samples, request: options)
        return SpeechHelperResponse(status: snapshot(), text: result)
    }

    func stop() {
        for task in tasks.values { task.cancel() }
        service.unload()
        exit(0)
    }

    private func apply(_ action: HelperIdleController.Action) {
        switch action {
        case .none: break
        case .arm: armIdleTimer()
        case .disarm: idleTimer?.cancel(); idleTimer = nil
        case .exit: Self.logger.notice("exiting on memory pressure"); stop()
        }
    }

    private func armIdleTimer() {
        idleTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: .main)
        timer.setEventHandler { [weak self] in
            Task { @MainActor in
                guard let self, self.lifetime.armed, self.lifetime.connections == 0, self.lifetime.requests == 0 else { return }
                Self.logger.notice("exiting after idle timeout")
                self.stop()
            }
        }
        idleTimer = timer
        #if DEBUG
        let duration = ProcessInfo.processInfo.environment["SOTTO_HELPER_SHORT_IDLE"] == "1" ? 60.0 : 1800.0
        #else
        let duration = 1800.0
        #endif
        timer.schedule(deadline: .now() + duration, leeway: .seconds(1))
        timer.resume()
    }

    nonisolated static func encode(_ response: SpeechHelperResponse) -> Data {
        (try? JSONEncoder().encode(response)) ?? Data("{}".utf8)
    }

}

final class SpeechHelperListener: NSObject, NSXPCListenerDelegate {
    private let host: SpeechHelperHost
    private let requirement: String

    init(host: SpeechHelperHost, requirement: String) { self.host = host; self.requirement = requirement }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        let id = UUID()
        connection.setCodeSigningRequirement(requirement)
        connection.exportedInterface = NSXPCInterface(with: SpeechHelperProtocol.self)
        connection.exportedObject = SpeechHelperSession(host: host, connectionID: id)
        connection.invalidationHandler = { [host] in Task { @MainActor in host.disconnected(id) } }
        Task { @MainActor [host] in host.connected(connection, id: id); connection.resume() }
        return true
    }
}

final class SpeechHelperSession: NSObject, SpeechHelperProtocol {
    private let host: SpeechHelperHost
    private let connectionID: UUID
    @MainActor private var accepted = false
    init(host: SpeechHelperHost, connectionID: UUID) { self.host = host; self.connectionID = connectionID }
    func handshake(_ build: String, reply: @escaping (Data) -> Void) {
        Task { @MainActor in
            let result = host.handshake(build)
            accepted = result.code == nil
            reply(SpeechHelperHost.encode(result))
            if result.code == .staleBuild {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [host] in host.stop() }
            }
        }
    }
    func status(reply: @escaping (Data) -> Void) {
        Task { @MainActor in
            guard accepted else { reply(Self.unauthorized); return }
            reply(SpeechHelperHost.encode(SpeechHelperResponse(status: host.snapshot())))
        }
    }
    func warmUp(_ requestID: String, reply: @escaping (Data) -> Void) {
        Task { @MainActor in
            guard accepted else { reply(Self.unauthorized); return }
            host.start(id: requestID, connectionID: connectionID, reply: reply) { try await self.host.warmUp() }
        }
    }
    func retryLoad(_ requestID: String, reply: @escaping (Data) -> Void) {
        Task { @MainActor in
            guard accepted else { reply(Self.unauthorized); return }
            host.start(id: requestID, connectionID: connectionID, reply: reply) { await self.host.retry() }
        }
    }
    func transcribe(_ audio: FileHandle, fileExtension: String, translate: Bool, options: Data, requestID: String, reply: @escaping (Data) -> Void) {
        guard options.count <= 1_048_576, let request = try? JSONDecoder().decode(SpeechRequestOptions.self, from: options) else {
            try? audio.close()
            reply(SpeechHelperHost.encode(SpeechHelperResponse(code: .invalidRequest, message: "Invalid speech options."))); return
        }
        Task { @MainActor in
            guard accepted else { try? audio.close(); reply(Self.unauthorized); return }
            host.start(id: requestID, connectionID: connectionID, reply: reply) { try await self.host.transcribe(audio, extension: fileExtension, translate: translate, options: request) }
        }
    }
    func preview(_ samples: Data, options: Data, requestID: String, reply: @escaping (Data) -> Void) {
        guard options.count <= 1_048_576, let request = try? JSONDecoder().decode(SpeechRequestOptions.self, from: options) else {
            reply(SpeechHelperHost.encode(SpeechHelperResponse(code: .invalidRequest, message: "Invalid speech options."))); return
        }
        Task { @MainActor in
            guard accepted else { reply(Self.unauthorized); return }
            host.start(id: requestID, connectionID: connectionID, reply: reply) { try await self.host.preview(samples, options: request) }
        }
    }
    func cancel(_ requestID: String, reply: @escaping () -> Void) {
        Task { @MainActor in if accepted { host.cancel(requestID, connectionID: connectionID) }; reply() }
    }
    func shutdown(reply: @escaping () -> Void) {
        Task { @MainActor in
            reply()
            if accepted { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [host] in host.stop() } }
        }
    }

    private static var unauthorized: Data {
        SpeechHelperHost.encode(SpeechHelperResponse(code: .unavailable, message: "Speech helper handshake required."))
    }
}
