import Foundation
import Observation
import os

/// Routes local Whisper recognition. Operations retain a stable engine for imported files.
@Observable
final class TranscriptionEngineManager {
    static let shared = TranscriptionEngineManager()
    private static let logger = Logger(subsystem: "com.divingsbysangam.sotto", category: "ModelMigration")

    private let settings: AppSettings
    private let engines: [SpeechEngineID: any TranscriptionEngine]
    private let usesInjectedEngines: Bool
    @ObservationIgnored private let registrationOverride: SpeechHelperRegistration?
    private var activeWhisperEngine: (any TranscriptionEngine)?
    @ObservationIgnored private var remoteEngine: RemoteWhisperTranscriptionEngine?
    @ObservationIgnored private var remoteUnavailableUntil: Date?
    private(set) var selectedID: SpeechEngineID
    private(set) var activeID: SpeechEngineID?
    private(set) var operationCount = 0
    private(set) var maintenanceError: String?
    private(set) var helperFallbackActive = false
    @ObservationIgnored private var reservations: [UUID: SpeechEngineID] = [:]

    struct Operation {
        let token: UUID
        let engineID: SpeechEngineID
    }

    var effectiveID: SpeechEngineID {
        SpeechEngineID.effective(selected: selectedID, languageMode: settings.languageMode)
    }
    var engine: any TranscriptionEngine { activeWhisperEngine ?? engines[activeID ?? effectiveID]! }
    var selectedEngine: any TranscriptionEngine { activeWhisperEngine ?? engines[selectedID]! }
    var fallbackNotice: String? { nil }
    var livePreviewAvailable: Bool { engine.capabilities.livePreview }

    func engine(for id: SpeechEngineID) -> any TranscriptionEngine {
        if id == activeID, let activeWhisperEngine { return activeWhisperEngine }
        return engines[id]!
    }

    /// Best-effort user-facing phase while processing a dictation.
    var statusMessage: String {
        let message = engine.statusMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        return message.isEmpty ? "Transcribing…" : message
    }

    /// N10: language code of the last transcription ("en", "es", …).
    private(set) var lastLanguage: String?

    init(settings: AppSettings = .shared, engines: [SpeechEngineID: any TranscriptionEngine]? = nil,
         remoteEngine: RemoteWhisperTranscriptionEngine? = nil, registration: SpeechHelperRegistration? = nil) {
        self.settings = settings
        self.usesInjectedEngines = engines != nil && remoteEngine == nil
        self.remoteEngine = remoteEngine
        self.registrationOverride = registration
        selectedID = .whisper
        settings.speechEngine = .whisper
        self.engines = engines ?? [.whisper: WhisperTranscriptionEngine()]
    }

    @MainActor func beginOperation() -> Operation {
        let operation = Operation(token: UUID(), engineID: effectiveID)
        reservations[operation.token] = operation.engineID
        operationCount = reservations.count
        return operation
    }

    @MainActor func endOperation(_ operation: Operation) {
        reservations.removeValue(forKey: operation.token)
        operationCount = reservations.count
    }

    @MainActor func select(_ id: SpeechEngineID) {
        selectedID = id
        settings.speechEngine = id
    }

    @MainActor private func activate(_ id: SpeechEngineID) async throws -> any TranscriptionEngine {
        try migrateModelIfNeeded()
        let local = engines[id]!
        activeID = id
        guard !usesInjectedEngines, settings.keepModelWarmAfterQuit,
              remoteUnavailableUntil.map({ $0 <= Date() }) ?? true,
              await registration.ensureRegistered(enabled: true) else {
            helperFallbackActive = !usesInjectedEngines && settings.keepModelWarmAfterQuit
            activeWhisperEngine = local
            try await local.prepare()
            try Task.checkCancellation()
            return local
        }
        if remoteEngine == nil {
            remoteEngine = RemoteWhisperTranscriptionEngine(client: SpeechHelperClient(), settings: settings)
        }
        guard let remoteEngine else { throw SpeechHelperClientError.unavailable }
        if activeWhisperEngine !== remoteEngine { await local.unload() }
        activeWhisperEngine = remoteEngine
        do { try await remoteEngine.prepare() }
        catch is CancellationError { throw CancellationError() }
        catch { return try await fallbackToLocal(local) }
        helperFallbackActive = false
        try Task.checkCancellation()
        return remoteEngine
    }

    @MainActor private var registration: SpeechHelperRegistration { registrationOverride ?? .shared }

    @MainActor private func fallbackToLocal(_ local: any TranscriptionEngine) async throws -> any TranscriptionEngine {
        helperFallbackActive = true
        if let remoteEngine { await remoteEngine.unload() }
        do { try await registration.disable() }
        catch {
            throw LocalTranscriptionError.modelUnavailable("The speech helper could not be stopped safely. Retry or reopen Sotto.")
        }
        remoteUnavailableUntil = Date().addingTimeInterval(60)
        activeWhisperEngine = local
        try await local.prepare()
        return local
    }

    @MainActor func setKeepModelWarmAfterQuit(_ enabled: Bool) async {
        await ModelWorkGate.shared.acquire()
        guard settings.keepModelWarmAfterQuit == enabled else { ModelWorkGate.shared.release(); return }
        if !enabled {
            if let remoteEngine { await remoteEngine.unload() }
            do { try await registration.disable(); maintenanceError = nil }
            catch { maintenanceError = "The speech helper could not be stopped. Try again." }
            activeWhisperEngine = engines[.whisper]
            helperFallbackActive = false
        } else {
            remoteUnavailableUntil = nil
        }
        ModelWorkGate.shared.release()
        if enabled { await prepare() }
    }

    @MainActor private func migrateModelIfNeeded() throws {
        guard !settings.whisperModelMigrationComplete,
              ProcessInfo.processInfo.environment["SOTTO_TESTING"] != "1" else { return }
        do {
            _ = try ModelStorageMigration.migrate(oldRepo: ModelStorageMigration.sourceRepo,
                newRepo: ModelStorageMigration.destinationRepo, variant: WhisperModel.largev3Turbo.rawValue)
            let manifest = try PinnedTokenizerStore.manifest(at: Bundle.main.url(forResource: "tokenizer-manifest", withExtension: "json"))
            _ = try ModelStorageMigration.copyTokenizer(oldFolder: ModelStorageMigration.sourceTokenizer,
                newFolder: PinnedTokenizerStore.folder(downloadBase: ModelStorageMigration.downloadBase), manifest: manifest)
            settings.whisperModelMigrationComplete = true
        } catch ModelStorageMigration.MigrationError.rollbackFailed {
            throw LocalTranscriptionError.modelUnavailable("The model move could not be rolled back. Check the model folders before retrying.")
        } catch {
            Self.logger.error("Model migration failed; existing files were preserved.")
        }
    }

    @MainActor
    func prepare(retry: Bool = false) async {
        let id = effectiveID
        await ModelWorkGate.shared.acquire()
        defer { ModelWorkGate.shared.release() }
        do {
            try migrateModelIfNeeded()
            if retry && id == .whisper {
                remoteUnavailableUntil = nil
                if activeWhisperEngine is WhisperTranscriptionEngine { await LocalTranscriptionService.shared.retryLoad() }
            }
            _ = try await activate(id)
            maintenanceError = nil
        }
        catch { maintenanceError = error.localizedDescription }
    }

    @MainActor
    /// `translate`: L10, Whisper's X→English task instead of transcription.
    func transcribe(audioURL: URL, translate: Bool = false, engineID: SpeechEngineID? = nil, applyRules: Bool = true) async throws -> String {
        let id = translate ? .whisper : (engineID ?? effectiveID)
        await ModelWorkGate.shared.acquire()
        defer { ModelWorkGate.shared.release() }
        try Task.checkCancellation()
        var engine = try await activate(id)
        let text: String
        do { text = try await engine.transcribe(audioURL: audioURL, translate: translate) }
        catch is CancellationError { throw CancellationError() }
        catch {
            guard !usesInjectedEngines, engine is RemoteWhisperTranscriptionEngine else { throw error }
            engine = try await fallbackToLocal(engines[id]!)
            text = try await engine.transcribe(audioURL: audioURL, translate: translate)
        }
        try Task.checkCancellation()
        lastLanguage = engine.lastLanguage
        return applyRules ? corrected(text) : text
    }

    @MainActor func previewTranscribe(_ samples: [Float], engineID: SpeechEngineID) async -> String? {
        guard engineID == .whisper, activeID == .whisper, !ModelWorkGate.shared.isBusy else { return nil }
        await ModelWorkGate.shared.acquire()
        defer { ModelWorkGate.shared.release() }
        guard !Task.isCancelled else { return nil }
        return await engine.previewTranscribe(samples)
    }

    func corrected(_ input: String) -> String {
        var text = input

        let vocabulary = settings.vocabularyList
        if !vocabulary.isEmpty {
            text = applyVocabularyCorrections(text, vocabulary: vocabulary)
        }

        return DictationTextRules.applyReplacements(text, settings.replacements)
    }

    // MARK: - Vocabulary Corrections (shared)

    private func applyVocabularyCorrections(_ text: String, vocabulary: [String]) -> String {
        var correctedText = text

        for word in vocabulary {
            let pattern = "\\b\(NSRegularExpression.escapedPattern(for: word))\\b"
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                let range = NSRange(correctedText.startIndex..., in: correctedText)
                correctedText = regex.stringByReplacingMatches(
                    in: correctedText,
                    options: [],
                    range: range,
                    withTemplate: NSRegularExpression.escapedTemplate(for: word)
                )
            }

            let variations = generatePhoneticVariations(for: word)
            for variation in variations {
                let varPattern = "\\b\(NSRegularExpression.escapedPattern(for: variation))\\b"
                if let regex = try? NSRegularExpression(pattern: varPattern, options: .caseInsensitive) {
                    let range = NSRange(correctedText.startIndex..., in: correctedText)
                    correctedText = regex.stringByReplacingMatches(
                        in: correctedText,
                        options: [],
                        range: range,
                        withTemplate: NSRegularExpression.escapedTemplate(for: word)
                    )
                }
            }
        }

        return correctedText
    }

    private func generatePhoneticVariations(for word: String) -> [String] {
        var variations: [String] = []
        let lowercased = word.lowercased()

        var i = lowercased.startIndex
        while i < lowercased.endIndex {
            let nextIndex = lowercased.index(after: i)
            if nextIndex < lowercased.endIndex && lowercased[i] == lowercased[nextIndex] {
                var variation = lowercased
                variation.remove(at: nextIndex)
                variations.append(variation)
            }
            i = nextIndex
        }

        return variations
    }
}
