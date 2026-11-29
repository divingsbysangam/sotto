import SwiftUI

enum DictationState: Equatable {
    case recording
    case processing(status: String = "Transcribing…")
    case readyToPaste(text: String)
}

final class FloatingDictationModel: ObservableObject {
    @Published var state: DictationState
    @Published var modeName: String?
    @Published var isPresented = false
    @Published var generation = UUID()

    init(state: DictationState = .recording, modeName: String? = nil) {
        self.state = state
        self.modeName = modeName
    }

    struct CountdownKey: Equatable {
        let isReadyToPaste: Bool
        let generation: UUID
        let isPresented: Bool
    }
    var countdownKey: CountdownKey {
        let isReadyToPaste: Bool
        if case .readyToPaste = state { isReadyToPaste = true } else { isReadyToPaste = false }
        return .init(isReadyToPaste: isReadyToPaste, generation: generation, isPresented: isPresented)
    }
}

struct FloatingDictationView: View {
    @ObservedObject var model: FloatingDictationModel
    let level: CapsuleLevel
    let onCancel: () -> Void
    let onPasteNow: () -> Void
    @State private var countdown = 3
    @State private var didPaste = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var status: SottoStatusPresentation {
        switch model.state {
        case .recording: return RecordingOverlayStatus.make(isProcessing: false, message: "")
        case .processing(let message): return RecordingOverlayStatus.make(isProcessing: true, message: message)
        case .readyToPaste: return .init(title: "Ready to paste", detail: "", symbol: "doc.on.clipboard", tone: .ready)
        }
    }

    private var isRecording: Bool {
        if case .recording = model.state { return true }
        return false
    }

    private var statusIconColor: Color {
        if case .readyToPaste = model.state { return SottoDesign.cream }
        return SottoDesign.accent
    }

    var body: some View {
        VStack(alignment: .leading, spacing: SottoDesign.spacing * 0.75) {
            HStack(spacing: SottoDesign.spacing / 2) {
                Image(systemName: status.symbol)
                    .foregroundStyle(statusIconColor)
                    .accessibilityHidden(true)
                Text(status.title)
                    .foregroundStyle(isRecording ? SottoDesign.accent : SottoDesign.cream)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .id(status.title)
                    .transition(.opacity)
                SottoIconButton(symbol: .close, label: "Cancel dictation", action: onCancel)
                    .background(SottoDesign.cream.opacity(0.04), in: RoundedRectangle(cornerRadius: 7))
            }
            .font(.subheadline.weight(.semibold))
            .padding(10)
            .background(SottoDesign.cream.opacity(0.04), in: RoundedRectangle(cornerRadius: SottoDesign.cornerRadius))
            if let mode = model.modeName {
                Label(mode, systemImage: SottoSymbol.appModes.rawValue)
                    .font(.caption)
                    .foregroundStyle(SottoDesign.cream.opacity(0.55))
                    .lineLimit(1)
            }
            switch model.state {
            case .recording:
                CapsuleAudioMeter(level: level).frame(maxWidth: .infinity).frame(height: 36)
                Text("Release your shortcut to finish. In hands-free mode, tap it again to stop.")
                    .font(.callout)
                    .foregroundStyle(SottoDesign.cream.opacity(0.55))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: SottoDesign.spacing / 2) {
                    Text("Esc")
                        .font(.system(.caption, design: .monospaced))
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(SottoDesign.cream.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
                    Text("Cancel recording").font(.caption)
                }
                .foregroundStyle(SottoDesign.cream.opacity(0.55))
            case .processing:
                Text("Processing on this Mac.").font(.caption).foregroundStyle(SottoDesign.cream.opacity(0.55))
            case .readyToPaste(let text):
                Text(text)
                    .font(.callout)
                    .foregroundStyle(SottoDesign.cream)
                    .lineLimit(5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(SottoDesign.spacing * 0.75)
                    .background(SottoDesign.charcoal.opacity(0.65), in: RoundedRectangle(cornerRadius: SottoDesign.cornerRadius))
                HStack {
                    Text("Pasting in \(countdown)s…").font(.caption).foregroundStyle(SottoDesign.cream.opacity(0.55))
                    Spacer()
                    Button("Paste Now", action: pasteOnce)
                        .buttonStyle(.plain)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, SottoDesign.spacing * 0.75)
                        .padding(.vertical, SottoDesign.spacing / 2)
                        .background(SottoDesign.accent, in: RoundedRectangle(cornerRadius: 8))
                }
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule().fill(SottoDesign.cream.opacity(0.08))
                        Capsule().fill(SottoDesign.accent)
                            .frame(width: geometry.size.width * CGFloat(countdown) / 3)
                    }
                }
                .frame(height: 4)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Time before paste")
                .accessibilityValue("\(countdown) seconds remaining")
            }
        }
        .padding(14)
        .frame(width: 320)
        .background(SottoDesign.card, in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(SottoDesign.cream.opacity(0.07)))
        .animation(reduceMotion ? nil : .easeInOut(duration: SottoDesign.contentDuration), value: status.title)
        .task(id: model.countdownKey) {
            countdown = 3
            didPaste = false
            guard model.isPresented, case .readyToPaste = model.state else { return }
            for remaining in stride(from: 3, through: 1, by: -1) {
                countdown = remaining
                do { try await Task.sleep(nanoseconds: 1_000_000_000) }
                catch { return }
            }
            guard !Task.isCancelled, model.isPresented, case .readyToPaste = model.state else { return }
            pasteOnce()
        }
    }

    private func pasteOnce() {
        guard !didPaste, model.isPresented, case .readyToPaste = model.state else { return }
        didPaste = true
        onPasteNow()
    }
}

/// Only this leaf observes audio levels, so model, buttons and countdown retain identity.
struct CapsuleAudioMeter: View {
    @ObservedObject var level: CapsuleLevel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.sottoAccessibilityPreview) private var accessibilityPreview

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { index in
                let variation = Float(index % 3 + 1) / 3
                RoundedRectangle(cornerRadius: 2)
                    .fill(SottoDesign.accent)
                    .frame(width: 4, height: max(4, CGFloat(min(1, max(0, level.value))) * CGFloat(variation) * 28))
            }
        }
        .frame(height: 28)
        .animation(reduceMotion || accessibilityPreview ? nil : .easeOut(duration: SottoDesign.feedbackDuration), value: level.value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Microphone level")
    }
}
