import Foundation

enum SpeechHelperClientError: Error { case unavailable }

@MainActor
protocol SpeechHelperTransport: AnyObject {
    func connect() async throws -> SpeechHelperStatus
    func status() async throws -> SpeechHelperStatus
    func warmUp(requestID: UUID) async throws -> SpeechHelperStatus
    func retryLoad(requestID: UUID) async throws -> SpeechHelperStatus
    func transcribe(audioURL: URL, translate: Bool, options: SpeechRequestOptions, requestID: UUID) async throws -> SpeechHelperResponse
    func preview(samples: [Float], options: SpeechRequestOptions, requestID: UUID) async throws -> SpeechHelperResponse
    func cancel(_ requestID: UUID)
    func disconnect()
}

/// Resolves a reply exactly once across XPC errors, timeouts, and cancellation.
private final class PendingXPCReply {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Data, Error>?
    private var result: Result<Data, Error>?
    private var timeout: DispatchWorkItem?

    func install(_ continuation: CheckedContinuation<Data, Error>) {
        lock.lock()
        if let result { lock.unlock(); continuation.resume(with: result); return }
        self.continuation = continuation
        lock.unlock()
    }

    func scheduleTimeout(after seconds: TimeInterval) {
        let item = DispatchWorkItem { [weak self] in self?.finish(.failure(SpeechHelperClientError.unavailable)) }
        lock.lock()
        if result != nil { lock.unlock(); return }
        timeout = item
        lock.unlock()
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + seconds, execute: item)
    }

    func finish(_ value: Result<Data, Error>) {
        lock.lock()
        guard result == nil else { lock.unlock(); return }
        result = value
        let continuation = self.continuation
        self.continuation = nil
        let timeout = self.timeout
        self.timeout = nil
        lock.unlock()
        timeout?.cancel()
        continuation?.resume(with: value)
    }
}

@MainActor
final class SpeechHelperClient: SpeechHelperTransport {
    private var connection: NSXPCConnection?
    private var connectedStatus: SpeechHelperStatus?
    private let label: String
    private let expectedBuild: String
    private let helperIdentifier = "com.divingsbysangam.sotto.speech-helper"

    init(label: String = speechHelperLabel, build: String = SpeechBuildStamp.current) {
        self.label = label
        self.expectedBuild = build
    }

    func connect() async throws -> SpeechHelperStatus {
        if connection != nil, let status = connectedStatus { return status }
        guard !expectedBuild.isEmpty, let requirement = CodeSigningRequirement.peer(identifier: helperIdentifier) else {
            throw SpeechHelperClientError.unavailable
        }
        let candidate = NSXPCConnection(machServiceName: label)
        candidate.setCodeSigningRequirement(requirement)
        candidate.remoteObjectInterface = NSXPCInterface(with: SpeechHelperProtocol.self)
        candidate.invalidationHandler = { [weak self, weak candidate] in
            Task { @MainActor in
                guard let self, let candidate, self.connection === candidate else { return }
                self.connection = nil
                self.connectedStatus = nil
            }
        }
        candidate.interruptionHandler = { [weak self, weak candidate] in
            Task { @MainActor in
                guard let self, let candidate, self.connection === candidate else { return }
                self.disconnect()
            }
        }
        connection = candidate
        candidate.resume()
        do {
            let response = try await send(timeout: 5) { proxy, reply in proxy.handshake(self.expectedBuild, reply: reply) }
            guard response.code == nil, let status = response.status, status.build == expectedBuild else {
                throw SpeechHelperClientError.unavailable
            }
            connectedStatus = status
            return status
        } catch {
            disconnect()
            throw error is CancellationError ? CancellationError() : SpeechHelperClientError.unavailable
        }
    }

    func status() async throws -> SpeechHelperStatus {
        let result = try await perform(timeout: 5) { proxy, reply in proxy.status(reply: reply) }
        guard let status = result.status else { throw SpeechHelperClientError.unavailable }
        connectedStatus = status
        return status
    }

    func warmUp(requestID: UUID) async throws -> SpeechHelperStatus {
        let result = try await perform(timeout: LocalTranscriptionService.modelLoadTimeoutSeconds, requestID: requestID) { proxy, reply in
            proxy.warmUp(requestID.uuidString, reply: reply)
        }
        guard let status = result.status else { throw SpeechHelperClientError.unavailable }
        connectedStatus = status
        return status
    }

    func retryLoad(requestID: UUID) async throws -> SpeechHelperStatus {
        let result = try await perform(timeout: LocalTranscriptionService.modelLoadTimeoutSeconds, requestID: requestID) { proxy, reply in
            proxy.retryLoad(requestID.uuidString, reply: reply)
        }
        guard let status = result.status else { throw SpeechHelperClientError.unavailable }
        connectedStatus = status
        return status
    }

    func transcribe(audioURL: URL, translate: Bool, options: SpeechRequestOptions, requestID: UUID) async throws -> SpeechHelperResponse {
        let encoded = try JSONEncoder().encode(options)
        for attempt in 0...1 {
            do {
                _ = try await connect()
                // Every retry has its own open-file description: an interrupted decode may
                // still be unwinding when the next helper begins reading.
                let file = try FileHandle(forReadingFrom: audioURL)
                defer { try? file.close() }
                return try await send(timeout: LocalTranscriptionService.transcriptionTimeoutSeconds, requestID: requestID) { proxy, reply in
                    proxy.transcribe(file, fileExtension: audioURL.pathExtension, translate: translate, options: encoded, requestID: requestID.uuidString, reply: reply)
                }
            } catch is CancellationError { throw CancellationError() }
            catch is SpeechHelperClientError {
                disconnect()
                if attempt == 1 { throw SpeechHelperClientError.unavailable }
            }
        }
        throw SpeechHelperClientError.unavailable
    }

    func preview(samples: [Float], options: SpeechRequestOptions, requestID: UUID) async throws -> SpeechHelperResponse {
        let encoded = try JSONEncoder().encode(options)
        let audio = samples.withUnsafeBytes { Data($0) }
        return try await perform(timeout: 15, requestID: requestID) { proxy, reply in
            proxy.preview(audio, options: encoded, requestID: requestID.uuidString, reply: reply)
        }
    }

    func cancel(_ requestID: UUID) {
        guard let proxy = connection?.remoteObjectProxyWithErrorHandler({ _ in }) as? SpeechHelperProtocol else { return }
        proxy.cancel(requestID.uuidString) {}
    }

    func disconnect() {
        let old = connection
        connection = nil
        connectedStatus = nil
        old?.invalidate()
    }

    private func perform(timeout: TimeInterval, requestID: UUID? = nil,
                         invoke: @escaping (SpeechHelperProtocol, @escaping (Data) -> Void) -> Void) async throws -> SpeechHelperResponse {
        for attempt in 0...1 {
            do {
                _ = try await connect()
                return try await send(timeout: timeout, requestID: requestID, invoke: invoke)
            } catch is CancellationError { throw CancellationError() }
            catch is SpeechHelperClientError {
                disconnect()
                if attempt == 1 { throw SpeechHelperClientError.unavailable }
            }
        }
        throw SpeechHelperClientError.unavailable
    }

    private func send(timeout: TimeInterval, requestID: UUID? = nil,
                      invoke: @escaping (SpeechHelperProtocol, @escaping (Data) -> Void) -> Void) async throws -> SpeechHelperResponse {
        guard let connection else { throw SpeechHelperClientError.unavailable }
        let pending = PendingXPCReply()
        let data = try await withTaskCancellationHandler(operation: {
            try await withCheckedThrowingContinuation { continuation in
                pending.install(continuation)
                pending.scheduleTimeout(after: timeout)
                guard !Task.isCancelled else { pending.finish(.failure(CancellationError())); return }
                guard let proxy = connection.remoteObjectProxyWithErrorHandler({ _ in
                    pending.finish(.failure(SpeechHelperClientError.unavailable))
                }) as? SpeechHelperProtocol else {
                    pending.finish(.failure(SpeechHelperClientError.unavailable)); return
                }
                invoke(proxy) { pending.finish(.success($0)) }
            }
        }, onCancel: { [weak self] in
            pending.finish(.failure(CancellationError()))
            if let requestID { Task { @MainActor in self?.cancel(requestID) } }
        })
        guard let response = try? JSONDecoder().decode(SpeechHelperResponse.self, from: data) else { throw SpeechHelperClientError.unavailable }
        switch response.code {
        case nil: return response
        case .cancelled: throw CancellationError()
        case .modelUnavailable: throw LocalTranscriptionError.modelUnavailable(response.message ?? "Speech model is unavailable.")
        case .unavailable, .staleBuild, .failure, .invalidRequest: throw SpeechHelperClientError.unavailable
        }
    }
}
