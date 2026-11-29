import AppKit
import SwiftUI

// MARK: - SwiftUI View

struct CursorIndicatorView: View {
    let isProcessing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.sottoAccessibilityPreview) private var accessibilityPreview
    @State private var pulsing = false

    private var status: SottoStatusPresentation {
        RecordingOverlayStatus.make(isProcessing: isProcessing, message: "")
    }

    var body: some View {
        ZStack {
            if !reduceTransparency && !accessibilityPreview {
                Circle().fill(.ultraThinMaterial)
            }
            Circle()
                .fill(SottoDesign.charcoal.opacity(reduceTransparency || accessibilityPreview ? 1 : 0.72))
                .overlay(Circle().strokeBorder(SottoDesign.cream.opacity(0.12)))
            if isProcessing {
                Circle()
                    .strokeBorder(SottoDesign.accent, lineWidth: 2)
                    .frame(width: 14, height: 14)
                Circle()
                    .fill(SottoDesign.accent)
                    .frame(width: 4, height: 4)
            } else {
                Circle()
                    .fill(SottoDesign.accent.opacity(0.28))
                    .frame(width: 14, height: 14)
                    .scaleEffect(reduceMotion ? 1 : (pulsing ? 1.1 : 0.85))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 1).repeatForever(autoreverses: true), value: pulsing)
                Circle()
                    .fill(SottoDesign.accent)
                    .frame(width: 8, height: 8)
            }
        }
        .frame(width: 24, height: 24)
        .shadow(color: .black.opacity(0.35), radius: 6, y: 3)
        .accessibilityLabel(status.title)
        .onAppear { pulsing = !reduceMotion && !isProcessing }
        .onChange(of: reduceMotion) { _, reduced in pulsing = !reduced && !isProcessing }
        .onChange(of: isProcessing) { _, processing in pulsing = !reduceMotion && !processing }
    }
}

// MARK: - NSWindow

final class CursorIndicatorWindow: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    private var isProcessing = false
    private let presentation = PanelPresentation()

    init() {
        let size: CGFloat = 24

        super.init(
            contentRect: NSRect(x: 0, y: 0, width: size, height: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        self.isOpaque = false
        self.backgroundColor = .clear
        self.level = .floating
        self.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        self.ignoresMouseEvents = true
        self.hasShadow = false

        updateContent()
    }

    /// Show at the given screen position (NSWindow bottom-left origin coords).
    /// Applies a small offset so the dot appears just below-right of the text caret.
    func show(at point: NSPoint) {
        presentation.renew()
        isProcessing = false
        updateContent()

        move(to: point)

        alphaValue = 0
        orderFront(nil)

        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : SottoDesign.feedbackDuration
            self.animator().alphaValue = 1
        }
    }

    func move(to point: NSPoint) {
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main else { return }
        setFrameOrigin(RecordingIndicatorPlacement.dotOrigin(at: point, visibleFrame: screen.visibleFrame, size: frame.size))
    }

    func hide() {
        let generation = presentation.renew()
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : SottoDesign.feedbackDuration
            self.animator().alphaValue = 0
        }, completionHandler: {
            guard self.presentation.contains(generation) else { return }
            self.orderOut(nil)
        })
    }

    func setProcessing(_ processing: Bool) {
        isProcessing = processing
        updateContent()
    }

    private func updateContent() {
        let view = CursorIndicatorView(isProcessing: isProcessing)
        if let hostingView = self.contentView as? NSHostingView<CursorIndicatorView> {
            hostingView.rootView = view
        } else {
            self.contentView = NSHostingView(rootView: view)
        }
    }
}
