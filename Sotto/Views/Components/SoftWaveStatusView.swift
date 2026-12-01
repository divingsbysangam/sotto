import SwiftUI

/// Scoped reading surfaces; these do not change the main window's shared surface style.
enum SoftWaveStyle {
    static let inset: CGFloat = 14 // Figma popover inset and corner radius.
    static let spacing: CGFloat = 12
    static let secondary = SottoDesign.cream.opacity(0.6)
    static let link = Color(red: 94.0 / 255, green: 234.0 / 255, blue: 212.0 / 255)
}

struct SoftWaveStatusView: View {
    let status: SottoStatusPresentation
    var onAction: (() -> Void)?
    var compact = false
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.sottoAccessibilityPreview) private var accessibilityPreview

    var body: some View {
        HStack(alignment: .top, spacing: SoftWaveStyle.spacing) {
            Group {
                if status.usesSoftWaveMark {
                    Image("SoftWaveMark")
                        .resizable()
                        .scaledToFit()
                        .frame(width: compact ? 22 : 30, height: compact ? 22 : 30)
                        .clipShape(RoundedRectangle(cornerRadius: compact ? 6 : 8))
                } else {
                    Image(systemName: status.symbol)
                        .font(.system(size: 16))
                        .foregroundStyle(SoftWaveStyle.link)
                }
            }
            .frame(width: compact ? 28 : 30, alignment: .center)
            .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 4) {
                Text(status.title)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(SottoDesign.cream)
                Text(status.detail)
                    .font(.system(size: 12.5))
                    .foregroundStyle(contrast == .increased || accessibilityPreview ? SottoDesign.cream : SoftWaveStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let progress = status.progress {
                    ProgressView(value: progress)
                        .tint(SoftWaveStyle.link)
                        .accessibilityLabel(status.title)
                }
                if let title = status.actionTitle, let onAction {
                    Button(title, action: onAction)
                        .buttonStyle(.plain)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(SoftWaveStyle.link)
                        .padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, compact ? 0 : 18) // Figma standalone card inset.
        .padding(.vertical, compact ? 0 : 16)
        .frame(maxWidth: compact ? .infinity : 339, alignment: .leading)
        .background(compact ? Color.clear : SottoDesign.card, in: RoundedRectangle(cornerRadius: SoftWaveStyle.inset))
        .overlay {
            if !compact {
                RoundedRectangle(cornerRadius: SoftWaveStyle.inset)
                    .strokeBorder(SottoDesign.cream.opacity(contrast == .increased || accessibilityPreview ? 0.4 : 0.07))
            }
        }
    }
}

/// A full row remains a native Button for keyboard activation and accessibility.
struct SoftWaveMenuButtonStyle: ButtonStyle {
    var primary = false
    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration, primary: primary)
    }

    private struct Row: View {
        let configuration: Configuration
        let primary: Bool
        @Environment(\.isEnabled) private var enabled
        @State private var hovering = false

        var body: some View {
            configuration.label
                .padding(.horizontal, primary ? 12 : 4)
                .padding(.vertical, primary ? 9 : 7) // Figma action row insets.
                .foregroundStyle(primary ? Color.white : SottoDesign.cream.opacity(0.88))
                .background(background, in: RoundedRectangle(cornerRadius: 10))
                .opacity(enabled ? 1 : 0.4)
                .contentShape(Rectangle())
                .onHover { hovering = $0 }
        }

        private var background: Color {
            if primary { return SottoDesign.accent.opacity(configuration.isPressed ? 0.75 : 1) }
            return SottoDesign.cream.opacity(enabled && (hovering || configuration.isPressed) ? 0.08 : 0)
        }
    }
}
