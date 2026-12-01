import Foundation
import Observation

@Observable
final class RemoteWhisperTranscriptionEngine: TranscriptionEngine {
    let id: SpeechEngineID = .whisper
    let capabilities = SpeechEngineCapabilities.whisper
    @ObservationIgnored private let client: any SpeechHelperTransport
    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let prepareAssets: @MainActor () async throws -> Void
    private var snapshot: SpeechHelperStatus?
    private var preparingAssets = false
    private(set) var lastLanguage: String?

    @MainActor
    init(client: any SpeechHelperTransport, settings: AppSettings = .shared,
         prepareAssets: @escaping @MainActor () async throws -> Void = { _ = try await LocalTranscriptionService.shared.prepareFiles() }) {
        self.client = client
        self.settings = settings
        self.prepareAssets = prepareAssets
    }

    private var requestOptions: SpeechRequestOptions {
        SpeechRequestOptions(languageMode: settings.languageMode, languages: settings.dictationLanguages, vocabulary: settings.vocabularyList)
    }

    var phase: SpeechEnginePhase {
        if preparingAssets {
            switch LocalTranscriptionService.shared.phase {
            case .downloading: return .downloading
            case .loading: return LocalTranscriptionService.shared.verification == .checking ? .verifying : .loading
            case .failed(let error): return .failed(error)
            case .ready, .idle: return .loading
            }
        }
        guard let snapshot else { return .idle }
        switch snapshot.phase {
        case "downloading": return .downloading
        case "verifying": return .verifying
        case "loading": return .loading
        case "ready": return .ready
        case "failed": return .failed(snapshot.message ?? "Speech model failed to load.")
        default: return .idle
        }
    }
    var progress: Double { preparingAssets ? LocalTranscriptionService.shared.downloadProgress : (snapshot?.progress ?? 0) }
    var verified: Bool { snapshot?.verified ?? false }
    var isReady: Bool { phase == .ready }
    var loadError: String? { if case .failed(let error) = phase { return error }; return nil }
    var statusMessage: String {
        switch phase {
        case .downloading:
            let percent = Int((progress * 100).rounded(.down))
            return percent > 0 ? "Downloading model… \(percent)%" : "Downloading model…"
        case .verifying: return "Verifying model…"
        case .loading: return "Loading model…"
        case .failed: return "Model failed to load"
        case .ready, .idle, .notInstalled: return ""
        }
    }

    @MainActor func prepare() async throws {
        snapshot = try await client.connect()
        if isReady { return }
        preparingAssets = true
        do { try await prepareAssets(); preparingAssets = false }
        catch { preparingAssets = false; throw error }
        let polling = Task { @MainActor in
            while !Task.isCancelled {
                if let next = try? await client.status() { snapshot = next }
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
        }
        defer { polling.cancel() }
        snapshot = try await client.warmUp(requestID: UUID())
        guard isReady else { throw SpeechHelperClientError.unavailable }
    }

    @MainActor func transcribe(audioURL: URL, translate: Bool) async throws -> String {
        guard try await SpeechAudio.hasSignal(audioURL) else { return "" }
        let response = try await client.transcribe(audioURL: audioURL, translate: translate, options: requestOptions, requestID: UUID())
        if let status = response.status { snapshot = status }
        guard let text = response.text else { throw SpeechHelperClientError.unavailable }
        lastLanguage = response.language
        return text
    }

    @MainActor func previewTranscribe(_ samples: [Float]) async -> String? {
        guard isReady else { return nil }
        guard let response = try? await client.preview(samples: samples, options: requestOptions, requestID: UUID()) else { return nil }
        if let status = response.status { snapshot = status }
        return response.text
    }

    @MainActor func retry() async throws {
        snapshot = try await client.connect()
        preparingAssets = true
        do { try await prepareAssets(); preparingAssets = false }
        catch { preparingAssets = false; throw error }
        snapshot = try await client.retryLoad(requestID: UUID())
        guard isReady else { throw SpeechHelperClientError.unavailable }
    }

    @MainActor func unload() async { client.disconnect(); snapshot = nil }
}
