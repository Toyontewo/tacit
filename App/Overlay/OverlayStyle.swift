import AppKit
import SwiftUI

/// Shared look for overlay surfaces. The pill and rail are studio-dark in both appearances;
/// the advice card and ask box are card stock that follows the system.
enum OverlayStyle {
    static let primary = Tacit.blueFill
    /// The key phrase in a card.
    static let highlight = Tacit.blue
    static let done = Tacit.done
    static let danger = Tacit.dangerFill
}

extension View {
    /// Solid surface with a hairline edge and soft offset shadow. Padding leaves room for the
    /// shadow inside the panel so it isn't clipped.
    func overlaySurface<S: InsettableShape>(_ shape: S, studio: Bool = false) -> some View {
        background(studio ? Tacit.studio : Tacit.card, in: shape)
            .overlay(shape.strokeBorder(studio ? Color.white.opacity(0.08) : Tacit.rule, lineWidth: 0.5))
            .shadow(color: .black.opacity(studio ? 0.28 : 0.16), radius: 14, y: 6)
            .shadow(color: .black.opacity(0.08), radius: 2, y: 1)
            .padding(18)
    }
}
