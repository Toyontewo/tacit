import AppKit
import SwiftUI

/// Borderless, non-activating floating panel for the overlay. It sits above full-screen apps,
/// shows on every Space, and never activates Tacit, so the meeting app keeps focus.
final class OverlayPanel: NSPanel {
    /// Only the panel with the ask box should take keyboard focus.
    private let acceptsKey: Bool

    init(acceptsKey: Bool = false) {
        self.acceptsKey = acceptsKey
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 10, height: 10),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false  // SwiftUI draws softer shadows inside the content.
        isReleasedWhenClosed = false
        animationBehavior = .utilityWindow
    }

    override var canBecomeKey: Bool { acceptsKey }
    override var canBecomeMain: Bool { false }

    /// `.none` asks macOS to keep this window out of screen sharing and recordings.
    /// The share check verifies whether that actually holds on this macOS version.
    func applySharing(hidden: Bool) {
        sharingType = hidden ? .none : .readOnly
    }
}

/// Edge of the panel that stays fixed when its SwiftUI content changes size.
enum PanelAnchor {
    case top(x: CGFloat, y: CGFloat)       // top-centre point
    case right(x: CGFloat, midY: CGFloat)  // right edge, vertically centred

    func frame(for size: CGSize) -> NSRect {
        switch self {
        case .top(let x, let y):
            NSRect(x: (x - size.width / 2).rounded(), y: (y - size.height).rounded(), width: size.width, height: size.height)
        case .right(let x, let midY):
            NSRect(x: (x - size.width).rounded(), y: (midY - size.height / 2).rounded(), width: size.width, height: size.height)
        }
    }
}

/// Hosts SwiftUI content in an `OverlayPanel` and resizes the panel to fit it.
@MainActor
final class HostedPanel<Content: View> {
    let panel: OverlayPanel
    var anchor: PanelAnchor {
        didSet { reposition() }
    }
    private var contentSize = CGSize(width: 10, height: 10)

    init(acceptsKey: Bool = false, anchor: PanelAnchor, @ViewBuilder content: () -> Content) {
        panel = OverlayPanel(acceptsKey: acceptsKey)
        self.anchor = anchor
        let root = content()
            .fixedSize()
            .onGeometryChange(for: CGSize.self, of: \.size) { [weak self] size in
                MainActor.assumeIsolated { self?.resize(to: size) }
            }
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        panel.contentView = host
    }

    func show() {
        reposition()
        panel.orderFrontRegardless()
    }

    func hide() {
        panel.orderOut(nil)
    }

    private func resize(to size: CGSize) {
        guard size.width > 0, size.height > 0, size != contentSize else { return }
        contentSize = size
        reposition()
    }

    private func reposition() {
        panel.setFrame(anchor.frame(for: contentSize), display: true)
    }
}
