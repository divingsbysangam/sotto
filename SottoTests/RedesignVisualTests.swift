import AppKit
import SwiftUI
import XCTest
@testable import Sotto

/// Opt-in captures of actual product views, using the app's fully isolated test environment.
/// No microphone capture, startup services, real history or general clipboard operations.
final class RedesignVisualTests: XCTestCase {
    @MainActor func testCaptureSoftWaveMenuAndStatusStates() async throws {
        guard let path = ProcessInfo.processInfo.environment["SOTTO_REDESIGN_CAPTURE_DIR"],
              !path.isEmpty, !path.contains("$(") else { throw XCTSkip("UI review captures are opt-in") }
        XCTAssertEqual(ProcessInfo.processInfo.environment["SOTTO_TESTING"], "1")
        guard NSScreen.main != nil else { throw XCTSkip("Window Server is unavailable") }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let state = AppState()
        let history = TranscriptionHistoryManager.shared
        let entry = TranscriptionEntry(text: "Let’s keep the first version small. I’ll send the revised outline after lunch.",
                                       duration: 5, sourceApp: "Notes", outputMethod: .clipboard)
        history.addEntry(entry)
        defer { history.deleteEntry(entry) }
        let cases: [(String, RecordingState, SpeechEnginePhase, Bool, String?, DictationOutput?)] = [
            ("ready", .idle, .ready, true, nil, nil),
            ("listening", .recording, .ready, true, nil, nil),
            ("processing", .processing, .ready, true, nil, nil),
            ("no-microphone", .idle, .ready, false, nil, nil),
            ("not-installed", .idle, .notInstalled, true, nil, nil),
            ("unloaded", .idle, .idle, true, nil, nil),
            ("downloading", .idle, .downloading, true, nil, nil),
            ("verifying", .idle, .verifying, true, nil, nil),
            ("loading", .idle, .loading, true, nil, nil),
            ("model-failed", .idle, .failed("Unable to load the speech model. Open speech settings to retry."), true, nil, nil),
            ("error", .idle, .ready, true, "Recording interrupted. Your previous transcript is still available.", nil),
            ("copied", .idle, .ready, true, nil, .output(.copiedMissingAccessibility))
        ]
        for (name, recording, phase, microphone, error, output) in cases {
            let presentation = DictationPresentation.make(recording: recording, processingStatus: "Transcribing on this Mac…",
                microphoneAllowed: microphone, accessibilityAllowed: true, engineName: "Whisper Turbo",
                enginePhase: phase, progress: 0.6, fallbackNotice: nil, error: error, output: output)
            state.recordingState = recording
            state.audioLevel = 0.65
            for dark in [false, true] {
                let suffix = dark ? "dark" : "light"
                let menu = MenuBarView(appState: state, onOpenSettings: {}, onOpenHistory: {},
                                       onNavigate: { _ in }, statusPresentation: presentation)
                try await capture(AnyView(menu), named: "soft-wave-menu-\(name)-\(suffix)",
                                  size: .init(width: 320, height: 700), dark: dark, directory: directory)
                let card = SottoStatusView(status: presentation.primary.status, onAction: {}, style: .softWaveCard)
                try await capture(AnyView(card), named: "soft-wave-card-\(name)-\(suffix)",
                                  size: .init(width: 339, height: 180), dark: dark, directory: directory)
            }
        }
        state.recordingState = .idle
        history.deleteEntry(entry)
        let ready = DictationPresentation.make(recording: .idle, processingStatus: "", microphoneAllowed: true,
            accessibilityAllowed: true, engineName: "Whisper Turbo", enginePhase: .ready,
            progress: 0, fallbackNotice: nil, error: nil, output: nil)
        let menu = MenuBarView(appState: state, onOpenSettings: {}, onOpenHistory: {}, onNavigate: { _ in }, statusPresentation: ready)
        try await capture(AnyView(menu), named: "soft-wave-menu-empty", size: .init(width: 320, height: 650), dark: true, directory: directory)
        let long = TranscriptionEntry(text: String(repeating: "This is a longer synthetic transcript for layout review. ", count: 20),
                                     duration: 10, sourceApp: "A long application name for layout review", outputMethod: .clipboard)
        history.addEntry(long)
        defer { history.deleteEntry(long) }
        try await capture(AnyView(menu), named: "soft-wave-menu-long", size: .init(width: 320, height: 700), dark: true, directory: directory)
        let longStatus = SottoStatusPresentation(title: "Speech model needs attention", detail: String(repeating: "A longer engine status description. ", count: 8),
            symbol: "exclamationmark.triangle.fill", tone: .attention, actionTitle: "Open Speech Settings")
        try await capture(AnyView(SottoStatusView(status: longStatus, onAction: {}, style: .softWaveCard)),
                          named: "soft-wave-card-long", size: .init(width: 280, height: 400), dark: true, directory: directory)
        // System accessibility keys are read-only. The app's preview switch simulates
        // increased contrast; this surface is already opaque and has no motion.
        try await capture(AnyView(menu.environment(\.sottoAccessibilityPreview, true)),
            named: "soft-wave-menu-accessibility", size: .init(width: 320, height: 700), dark: true, directory: directory)
    }

    @MainActor func testCaptureWorkflowReviewMatrix() async throws {
        guard let path = ProcessInfo.processInfo.environment["SOTTO_REDESIGN_CAPTURE_DIR"],
              !path.isEmpty, !path.contains("$(") else { throw XCTSkip("UI review captures are opt-in") }
        XCTAssertEqual(ProcessInfo.processInfo.environment["SOTTO_TESTING"], "1")
        XCTAssertTrue(AudioArchive.directory.path.hasPrefix(FileManager.default.temporaryDirectory.path))
        guard NSScreen.main != nil else { throw XCTSkip("Window Server is unavailable") }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let state = AppState()
        let settings = AppSettings.shared
        let history = TranscriptionHistoryManager.shared
        settings.vocabularyWords = ["Sotto", "Core ML", "Telugu"].map { VocabWord(text: $0) }
        settings.recordingUIStyle = .dot
        settings.languageMode = .auto
        let entry = TranscriptionEntry(text: "Please send the revised outline after lunch.", duration: 4,
            sourceApp: "Notes", outputMethod: .clipboard, rawText: "please send revised outline after lunch",
            cleanedText: "Please send the revised outline after lunch.", modeName: "Default")
        let second = TranscriptionEntry(text: "A quieter workspace starts with knowing what needs your attention.", duration: 5,
            sourceApp: "Scratchpad", outputMethod: .scratchpad)
        try FileManager.default.createDirectory(at: AudioArchive.directory, withIntermediateDirectories: true)
        let audioName = "redesign-review.wav"
        try silentWAV().write(to: AudioArchive.directory.appendingPathComponent(audioName))
        let failed = TranscriptionEntry(text: "", duration: 1, sourceApp: "Imported recording", outputMethod: .notPasted,
            audioFileName: audioName, failureReason: "The speech model could not finish this synthetic transcript.")
        [entry, second, failed].forEach(history.addEntry)
        history.replaceResult(for: entry.id, text: entry.text, rawText: entry.rawText, cleanedText: entry.cleanedText,
                              modeName: "Default", timings: nil, reason: "Re-cleaned sample")
        let note = NotesManager.shared.create()
        NotesManager.shared.setText("Today's ideas\n\nMake the next step easy to see.", for: note.id)
        NotesManager.shared.flush()
        defer {
            [entry, second, failed].forEach(history.deleteEntry)
            NotesManager.shared.delete(note.id)
        }

        func main(_ route: SottoRoute) -> AnyView {
            let navigation = SottoNavigation()
            navigation.open(route)
            return AnyView(MainWindowView(appState: state, settings: settings, onSave: nil, navigation: navigation))
        }
        let meter = CapsuleLevel(value: 0.65)
        let floating = FloatingDictationModel(modeName: "Mail Mode")
        let floatingProcessing = FloatingDictationModel(state: .processing(status: "Preparing your transcript"), modeName: "Mail Mode")
        let floatingReady = FloatingDictationModel(state: .readyToPaste(text: "Please send the revised outline after lunch."))
        let floatingLong = FloatingDictationModel(state: .processing(status: "Preparing a longer synthetic transcript on this Mac"), modeName: "A long mode name that needs truncation")
        let cases: [(String, AnyView, CGSize, Bool)] = [
            ("dashboard-500-light", main(.destination(.dashboard)), .init(width: 500, height: 400), false),
            ("dashboard-700-light", main(.destination(.dashboard)), .init(width: 700, height: 500), false),
            ("dashboard-1100-dark", main(.destination(.dashboard)), .init(width: 1100, height: 750), true),
            ("transcripts-selected", AnyView(HistoryTab(appState: state, selectedID: entry.id)), .init(width: 700, height: 620), false),
            ("transcripts-failed-retry", AnyView(HistoryTab(appState: state, selectedID: failed.id)), .init(width: 700, height: 620), true),
            ("transcript-details", AnyView(TranscriptDetailView(entryID: entry.id, historyManager: history, appState: state)), .init(width: 600, height: 680), false),
            ("app-modes", main(.destination(.appModes)), .init(width: 700, height: 650), false),
            ("mode-editor", AnyView(ModeEditorSheet(mode: settings.appModes[0], isNew: false, onSave: { _ in })), .init(width: 560, height: 650), true),
            ("vocabulary", main(.destination(.vocabulary)), .init(width: 700, height: 500), false),
            ("vocabulary-dark", main(.destination(.vocabulary)), .init(width: 700, height: 500), true),
            ("settings-general", main(.settings(.general)), .init(width: 700, height: 650), false),
            ("settings-speech", main(.settings(.transcription)), .init(width: 700, height: 650), true),
            ("settings-system", main(.settings(.system)), .init(width: 700, height: 650), false),
            ("settings-system-dark", main(.settings(.system)), .init(width: 700, height: 650), true),
            ("help", main(.destination(.help)), .init(width: 700, height: 500), false),
            ("scratchpad", AnyView(ScratchpadView(appState: state)), .init(width: 760, height: 480), true),
            ("onboarding-microphone", AnyView(OnboardingView(appState: state, onFinish: {})), .init(width: 520, height: 500), false),
            ("onboarding-screen-context", AnyView(OnboardingView(appState: state, initialStep: 4, onFinish: {})), .init(width: 520, height: 500), true),
            ("bottom-listener", AnyView(NotchCapsuleView(level: meter, isProcessing: false, modeName: "Default", liveText: "Let’s keep the first version small…").padding(24)), .init(width: 520, height: 220), true),
            ("bottom-listener-light", AnyView(NotchCapsuleView(level: meter, isProcessing: false, modeName: "Default", liveText: "Let’s keep the first version small…").padding(24)), .init(width: 520, height: 220), false),
            ("bottom-processing-dark", AnyView(NotchCapsuleView(level: meter, isProcessing: true, statusText: "Transcribing on this Mac").padding(24)), .init(width: 520, height: 160), true),
            ("bottom-notice-dark", AnyView(NotchCapsuleView(level: meter, isProcessing: true, statusText: "✓ Added sample term to Vocabulary").padding(24)), .init(width: 520, height: 160), true),
            ("bottom-undo-dark", AnyView(NotchCapsuleView(level: meter, isProcessing: false, prompt: CapsulePrompt(icon: "xmark.circle", text: "Cancelled", actions: [.init(title: "Undo", handler: {})])).padding(24)), .init(width: 520, height: 160), true),
            ("bottom-vocabulary-prompt-dark", AnyView(NotchCapsuleView(level: meter, isProcessing: false, prompt: CapsulePrompt(icon: "text.badge.plus", iconColor: SottoDesign.accent, text: "Add “Sample Term” to Vocabulary?", actions: [.init(title: "Add", handler: {})], onDismiss: {})).padding(24)), .init(width: 620, height: 160), true),
            ("bottom-agent-prompt-dark", AnyView(NotchCapsuleView(level: meter, isProcessing: false, prompt: CapsulePrompt(icon: "terminal", iconColor: SottoDesign.accent, text: "Agent finished in sample project", actions: [.init(title: "Reply", handler: {}), .init(title: "Skip", isPrimary: false, handler: {})])).padding(24)), .init(width: 620, height: 160), true),
            ("dot-listener", AnyView(CursorIndicatorView(isProcessing: false).frame(maxWidth: .infinity, maxHeight: .infinity)), .init(width: 180, height: 100), false),
            ("dot-listener-dark", AnyView(CursorIndicatorView(isProcessing: false).frame(maxWidth: .infinity, maxHeight: .infinity)), .init(width: 180, height: 100), true),
            ("dot-processing-dark", AnyView(CursorIndicatorView(isProcessing: true).frame(maxWidth: .infinity, maxHeight: .infinity)), .init(width: 180, height: 100), true),
            ("floating-listener", AnyView(FloatingDictationView(model: floating, level: meter, onCancel: {}, onPasteNow: {}).padding(20)), .init(width: 380, height: 340), false),
            ("floating-listener-dark", AnyView(FloatingDictationView(model: floating, level: meter, onCancel: {}, onPasteNow: {}).padding(20)), .init(width: 380, height: 340), true),
            ("floating-processing-dark", AnyView(FloatingDictationView(model: floatingProcessing, level: meter, onCancel: {}, onPasteNow: {}).padding(20)), .init(width: 380, height: 340), true),
            ("floating-long-status-dark", AnyView(FloatingDictationView(model: floatingLong, level: meter, onCancel: {}, onPasteNow: {}).padding(20)), .init(width: 380, height: 340), true),
            ("floating-ready-dark", AnyView(FloatingDictationView(model: floatingReady, level: meter, onCancel: {}, onPasteNow: {}).padding(20)), .init(width: 380, height: 340), true),
            ("menu-bar-light", AnyView(MenuBarView(appState: state, onOpenSettings: {}, onOpenHistory: {}, onNavigate: { _ in })), .init(width: 340, height: 650), false),
            ("menu-bar-dark", AnyView(MenuBarView(appState: state, onOpenSettings: {}, onOpenHistory: {}, onNavigate: { _ in })), .init(width: 340, height: 650), true)
        ]
        for (name, view, size, dark) in cases {
            try await capture(view, named: name, size: size, dark: dark, directory: directory)
        }
        try await capture(main(.settings(.transcription)), named: "settings-whisper", size: .init(width: 700, height: 650), dark: false, directory: directory)
    }

    @MainActor private func capture(_ view: AnyView, named name: String, size: CGSize, dark: Bool, directory: URL) async throws {
        let view = name.hasPrefix("soft-wave")
            ? AnyView(view.frame(width: size.width, height: size.height, alignment: .topLeading).background(SottoDesign.charcoal))
            : view
        let usesOpaqueFallback = name.hasPrefix("bottom-") || name.hasPrefix("floating-") || name.hasPrefix("dot-") || name.hasPrefix("menu-bar")
        let reviewView = usesOpaqueFallback
            ? AnyView(view.background(Color(nsColor: .windowBackgroundColor)).environment(\.sottoAccessibilityPreview, true))
            : view
        let host = NSHostingController(rootView: reviewView.preferredColorScheme(dark ? .dark : .light).tint(SottoDesign.accent).groupBoxStyle(SottoGroupBoxStyle()))
        host.sizingOptions = []
        let window = NSWindow(contentRect: .init(origin: .zero, size: size), styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.toolbarStyle = .unifiedCompact
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentViewController = host
        window.title = "Sotto · Synthetic UI review"
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.setContentSize(size)
        host.view.setFrameSize(size)
        window.center()
        window.alphaValue = 0
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        try await Task.sleep(nanoseconds: 700_000_000)
        // Render our own view tree. Never call screencapture/ScreenCaptureKit here: a hosted
        // XCTest app has a different signing requirement and must not ask for new TCC grants.
        host.view.layoutSubtreeIfNeeded()
        host.view.displayIfNeeded()
        let bitmap = try XCTUnwrap(host.view.bitmapImageRepForCachingDisplay(in: host.view.bounds))
        host.view.cacheDisplay(in: host.view.bounds, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: directory.appendingPathComponent(name + ".png"))
    }

    private func silentWAV() -> Data {
        var data = Data()
        func text(_ value: String) { data.append(contentsOf: value.utf8) }
        func number<T: FixedWidthInteger>(_ value: T) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        text("RIFF"); number(UInt32(32_036)); text("WAVEfmt "); number(UInt32(16))
        number(UInt16(1)); number(UInt16(1)); number(UInt32(16_000)); number(UInt32(32_000))
        number(UInt16(2)); number(UInt16(16)); text("data"); number(UInt32(32_000))
        data.append(Data(count: 32_000))
        return data
    }
}
