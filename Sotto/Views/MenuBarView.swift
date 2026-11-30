import AppKit
import SwiftUI

struct MenuBarView: View {
    @Bindable var appState: AppState
    var onOpenSettings: () -> Void
    var onOpenHistory: () -> Void
    var onNavigate: (SottoRoute) -> Void
    var statusPresentation: DictationPresentation? = nil
    @State private var contentHeight: CGFloat = 560
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sottoAccessibilityPreview) private var accessibilityPreview

    var body: some View {
        ScrollView {
            contents
                .background {
                    GeometryReader { geometry in
                        Color.clear.preference(key: MenuContentHeight.self, value: geometry.size.height)
                    }
                }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 320, height: min(contentHeight, max(160, (NSApp.keyWindow?.screen ?? NSScreen.main)?.visibleFrame.height ?? 800) - 80))
        .onPreferenceChange(MenuContentHeight.self) { height in
            if height > 0 { contentHeight = height }
        }
        .foregroundStyle(SottoDesign.cream)
        .tint(SoftWaveStyle.link)
        .background(SottoDesign.card, in: RoundedRectangle(cornerRadius: SoftWaveStyle.inset))
        .overlay {
            RoundedRectangle(cornerRadius: SoftWaveStyle.inset)
                .strokeBorder(SottoDesign.cream.opacity(contrast == .increased || accessibilityPreview ? 0.4 : 0.07))
                .allowsHitTesting(false)
        }
        .preferredColorScheme(.dark)
    }

    private var contents: some View {
        VStack(alignment: .leading, spacing: SoftWaveStyle.spacing) {
            LiveDictationStatusView(appState: appState, onNavigate: { route in
                NSApp.keyWindow?.close()
                onNavigate(route)
            }, compact: true, previewPresentation: statusPresentation)

            Divider()

            VStack(alignment: .leading, spacing: SoftWaveStyle.spacing) {
                recordingControl

                if appState.isRecording {
                    MenuAudioMeter(appState: appState)
                }

                if let entry = appState.lastSavedTranscriptEntry {
                    transcriptPreview(entry)
                }

                menuAction("Paste Last Transcript", symbol: .paste,
                           shortcut: AppSettings.shared.pasteLastDisplayName,
                           enabled: appState.lastSavedTranscriptEntry != nil) {
                    NSApp.keyWindow?.close()
                    appState.pasteLastTranscript(fromMenu: true)
                }
                menuAction("Copy Last Transcript", symbol: .copy,
                           shortcut: AppSettings.shared.copyLastDisplayName,
                           enabled: appState.lastSavedTranscriptEntry != nil) {
                    appState.copyLastTranscript()
                }
                menuAction("Scratchpad", symbol: .scratchpad,
                           shortcut: AppSettings.shared.scratchpadDisplayName) {
                    NSApp.keyWindow?.close()
                    appState.openScratchpad()
                }
                let isSpeaking = SpeechService.shared.isSpeaking
                menuAction(isSpeaking ? "Stop Reading" : "Read Last Transcript Aloud",
                           symbol: isSpeaking ? .stop : .read,
                           shortcut: AppSettings.shared.readLastDisplayName,
                           enabled: isSpeaking || appState.lastReadableTranscript != nil) {
                    appState.readLastTranscript()
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 0) {
                menuAction("Transcripts", symbol: .transcripts) {
                    NSApp.keyWindow?.close()
                    onOpenHistory()
                }
                menuAction("Open Sotto", symbol: .openApp, shortcut: "⌘,") {
                    NSApp.keyWindow?.close()
                    onOpenSettings()
                }
                menuAction("Check for Updates…", symbol: .updates) {
                    WindowManager.shared.updaterController.checkForUpdates(nil)
                }
                menuAction("Quit", symbol: .quit, shortcut: "⌘Q") {
                    NSApplication.shared.terminate(nil)
                }
            }
        }
        .font(.system(size: 13))
        .padding(SoftWaveStyle.inset)
        .frame(maxWidth: .infinity)
    }

    private var recordingControl: some View {
        Button(action: { appState.toggleRecording() }) {
            actionLabel(appState.isRecording ? "Stop Recording" : "Start Recording",
                        symbol: appState.isRecording ? .stop : .record,
                        shortcut: AppSettings.shared.hotkeyDisplayName, primary: true)
                .fontWeight(.semibold)
        }
        .buttonStyle(SoftWaveMenuButtonStyle(primary: true))
        .disabled(appState.isProcessing)
    }

    private func transcriptPreview(_ entry: TranscriptionEntry) -> some View {
        VStack(alignment: .leading, spacing: SottoDesign.spacing / 2) {
            Text("Last transcript")
                .font(.caption)
                .foregroundStyle(SoftWaveStyle.secondary)
            Text(entry.text)
                .lineLimit(3)
                .help(entry.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text("\(entry.sourceApp ?? "Sotto") · \(entry.timestamp.formatted(date: .abbreviated, time: .shortened))")
                .font(.caption)
                .foregroundStyle(SoftWaveStyle.secondary)
                .lineLimit(1)
        }
        .padding(12)
        .background(SottoDesign.charcoal.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
    }

    private func menuAction(_ title: String, symbol: SottoSymbol, shortcut: String? = nil,
                            enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            actionLabel(title, symbol: symbol, shortcut: shortcut)
        }
        .buttonStyle(SoftWaveMenuButtonStyle())
        .disabled(!enabled)
    }

    private func actionLabel(_ title: String, symbol: SottoSymbol, shortcut: String?, primary: Bool = false) -> some View {
        HStack(spacing: SottoDesign.spacing / 2) {
            Image(systemName: symbol.rawValue)
                .font(.system(size: 14, weight: .regular))
                .foregroundStyle(primary ? Color.white : SoftWaveStyle.secondary)
                .frame(width: SottoDesign.spacing)
                .accessibilityHidden(true)
            Text(title)
            Spacer(minLength: 0)
            if let shortcut {
                Text(shortcut)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(primary ? Color.white.opacity(0.85) : SoftWaveStyle.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// Audio updates stay local and never trigger readiness announcements.
private struct MenuAudioMeter: View {
    let appState: AppState

    var body: some View {
        HStack(spacing: SottoDesign.spacing / 8) {
            ForEach(0..<20, id: \.self) { index in
                RoundedRectangle(cornerRadius: SottoDesign.spacing / 8)
                    .fill(index < activeSegments ? SottoDesign.accent : SottoDesign.cream.opacity(0.1))
                    .frame(width: SottoDesign.spacing / 2, height: SottoDesign.spacing * 0.75)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Microphone level")
    }

    private var activeSegments: Int {
        let level = appState.audioLevel
        return level.isFinite ? Int(min(1, max(0, level)) * 20) : 0
    }
}

private struct MenuContentHeight: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}
