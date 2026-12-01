import AVFoundation
import XCTest
@testable import Sotto

@MainActor
final class RemoteSpeechEngineTests: XCTestCase {
    func testWarmConnectionDoesNotPrepareLocalAssets() async throws {
        let client = FakeHelperTransport(phase: "ready")
        var preparations = 0
        let engine = RemoteWhisperTranscriptionEngine(client: client) { preparations += 1 }
        try await engine.prepare()
        XCTAssertTrue(engine.isReady)
        XCTAssertEqual(preparations, 0)
        XCTAssertEqual(client.warmUps, 0)
    }

    func testColdConnectionPreparesAssetsAndWarmsOnce() async throws {
        let client = FakeHelperTransport(phase: "idle")
        var preparations = 0
        let engine = RemoteWhisperTranscriptionEngine(client: client) { preparations += 1 }
        try await engine.prepare()
        XCTAssertEqual(preparations, 1)
        XCTAssertEqual(client.warmUps, 1)
        XCTAssertTrue(engine.isReady)
        XCTAssertTrue(engine.verified)
    }

    func testPreviewSkipsUnreadyEngine() async {
        let client = FakeHelperTransport(phase: "idle")
        let engine = RemoteWhisperTranscriptionEngine(client: client) {}
        let result = await engine.previewTranscribe([Float](repeating: 0.1, count: 16_000))
        XCTAssertNil(result)
        XCTAssertEqual(client.previews, 0)
    }

    func testManagerFallsBackToLocalOnRemoteFailure() async throws {
        let domain = "sotto.remote.test.\(UUID())"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set("15", forKey: "speechHelperRegisteredBuild")
        defaults.set("/Applications/Sotto.app", forKey: "speechHelperRegisteredPath")
        let settings = AppSettings(defaults: defaults)
        let service = FakeHelperService(status: .enabled)
        let registration = SpeechHelperRegistration(service: service, defaults: defaults, bundlePath: "/Applications/Sotto.app", build: "15", testing: false)
        let client = FakeHelperTransport(phase: "ready")
        client.failTranscribe = true
        let remote = RemoteWhisperTranscriptionEngine(client: client, settings: settings) {}
        let local = FakeSpeechEngine()
        let manager = TranscriptionEngineManager(settings: settings, engines: [.whisper: local], remoteEngine: remote, registration: registration)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".caf")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
        let audio = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_000)!
        buffer.frameLength = 16_000
        buffer.floatChannelData![0].initialize(repeating: 0.1, count: 16_000)
        try audio.write(from: buffer)
        let output = try await manager.transcribe(audioURL: url)
        XCTAssertEqual(output, "recognized text")
        XCTAssertEqual(local.calls, 1)
        XCTAssertTrue(client.didDisconnect)
        XCTAssertEqual(service.actions, ["unregister"])
    }

    func testManagerDoesNotLoadLocalWhenHelperIsReady() async {
        let domain = "sotto.remote.test.\(UUID())"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        defaults.set("15", forKey: "speechHelperRegisteredBuild")
        defaults.set("/Applications/Sotto.app", forKey: "speechHelperRegisteredPath")
        let settings = AppSettings(defaults: defaults)
        let registration = SpeechHelperRegistration(service: FakeHelperService(status: .enabled), defaults: defaults,
            bundlePath: "/Applications/Sotto.app", build: "15", testing: false)
        let remote = RemoteWhisperTranscriptionEngine(client: FakeHelperTransport(phase: "ready"), settings: settings) {}
        let local = FakeSpeechEngine()
        let manager = TranscriptionEngineManager(settings: settings, engines: [.whisper: local], remoteEngine: remote, registration: registration)
        await manager.prepare()
        XCTAssertEqual(local.phase, .idle)
        XCTAssertTrue(manager.engine.isReady)
        XCTAssertTrue(manager.engine(for: .whisper).isReady)
    }
}

@MainActor
final class FakeHelperTransport: SpeechHelperTransport {
    private var phase: String
    var warmUps = 0
    var previews = 0
    var failTranscribe = false
    var didDisconnect = false
    init(phase: String) { self.phase = phase }
    private var current: SpeechHelperStatus {
        SpeechHelperStatus(build: "test", phase: phase, progress: 1, verified: true, canRetry: true, message: nil)
    }
    func connect() async throws -> SpeechHelperStatus { current }
    func status() async throws -> SpeechHelperStatus { current }
    func warmUp(requestID: UUID) async throws -> SpeechHelperStatus { warmUps += 1; phase = "ready"; return current }
    func retryLoad(requestID: UUID) async throws -> SpeechHelperStatus { phase = "ready"; return current }
    func transcribe(audioURL: URL, translate: Bool, options: SpeechRequestOptions, requestID: UUID) async throws -> SpeechHelperResponse {
        if failTranscribe { throw SpeechHelperClientError.unavailable }
        return SpeechHelperResponse(status: current, text: "synthetic", language: "en")
    }
    func preview(samples: [Float], options: SpeechRequestOptions, requestID: UUID) async throws -> SpeechHelperResponse {
        previews += 1; return SpeechHelperResponse(status: current, text: "synthetic")
    }
    func cancel(_ requestID: UUID) {}
    func disconnect() { didDisconnect = true }
}
