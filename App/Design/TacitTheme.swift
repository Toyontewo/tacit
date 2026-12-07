import AppKit
import SwiftUI

/// Tacit's look: a studio-dark shell around card-stock surfaces, one heavy cue line per screen,
/// Tacit blue as the marker colour and amber as the single "now" light.
enum Tacit {
    // MARK: Palette

    /// The shell (sidebar, pill, rail). Dark in both appearances.
    static let studio = Color(hex: 0x0E1016)
    static let studioRaised = Color(hex: 0x1F2330)
    static let onStudio = Color.white.opacity(0.92)
    static let onStudioSecondary = Color.white.opacity(0.58)

    /// Window ground behind cards.
    static let ground = Color.dynamic(light: 0xE9ECF2, dark: 0x16191F)
    /// Card stock.
    static let card = Color.dynamic(light: 0xFFFFFF, dark: 0x1F232B)
    /// A sunken field on a card (text fields, email body).
    static let field = Color.dynamic(light: 0xF3F5F9, dark: 0x181B21)

    static let ink = Color.dynamic(light: 0x0E1016, dark: 0xF2F4F8)
    static let ink2 = Color.dynamic(light: 0x4A5163, dark: 0xA7AEBE)
    static let ink3 = Color.dynamic(light: 0x626979, dark: 0x8A91A3)
    static let rule = Color.dynamic(light: 0x0E1016, dark: 0xFFFFFF, lightAlpha: 0.09, darkAlpha: 0.08)

    /// Marker blue: actions, selection, the key phrase. Lifted in dark mode to keep contrast.
    static let blue = Color.dynamic(light: 0x1D6CF2, dark: 0x5B9BFF)
    static let blueFill = Color(hex: 0x1D6CF2)
    static let blueWash = Color.dynamic(light: 0x1D6CF2, dark: 0x5B9BFF, lightAlpha: 0.10, darkAlpha: 0.16)
    /// The cue light: live, now, needs doing. Nothing else is amber.
    static let amber = Color(hex: 0xFFB547)
    static let amberInk = Color.dynamic(light: 0x9A5B00, dark: 0xFFC56E)
    static let danger = Color.dynamic(light: 0xD93A3F, dark: 0xFF6B6E)
    static let dangerFill = Color(hex: 0xE5484D)
    static let done = Color.dynamic(light: 0x1E8E50, dark: 0x4CC97F)

    // MARK: Type (one family: SF Pro and its rounded cut)

    /// The cue line: the one thing to read on this screen.
    static func cue(_ size: CGFloat) -> Font { .system(size: size, weight: .heavy, design: .rounded) }
    static let pageTitle = Font.system(size: 22, weight: .bold, design: .rounded)
    static let sectionTitle = Font.system(size: 13, weight: .semibold)
    static let rowTitle = Font.system(size: 13.5, weight: .semibold, design: .rounded)
    static let body = Font.system(size: 13)
    static let reading = Font.system(size: 14)
    static let meta = Font.system(size: 11.5)
    static let label = Font.system(size: 11, weight: .semibold)

    // MARK: Metrics

    static let cardRadius: CGFloat = 14
    static let sidebarWidth: CGFloat = 212
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }

    static func dynamic(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                           green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255,
                           alpha: isDark ? darkAlpha : lightAlpha)
        })
    }
}

// MARK: - Surfaces

extension View {
    /// A sheet of card stock on the grey ground.
    func cueCard(radius: CGFloat = Tacit.cardRadius, padding: CGFloat = 20) -> some View {
        self.padding(padding)
            .background(Tacit.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Tacit.rule, lineWidth: 0.5))
            .shadow(color: .black.opacity(0.07), radius: 10, y: 4)
            .shadow(color: .black.opacity(0.04), radius: 1, y: 1)
    }

    /// The window's grey ground, edge to edge.
    func tacitGround() -> some View {
        background(Tacit.ground)
    }
}

// MARK: - Cue line

/// Heavy rounded line with its key phrase in marker blue.
struct CueLine: View {
    let text: String
    var highlight: String? = nil
    var size: CGFloat = 26
    var color: Color = Tacit.ink

    var body: some View {
        Text(attributed)
            .font(Tacit.cue(size))
            .foregroundStyle(color)
            .lineSpacing(size * 0.08)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var attributed: AttributedString {
        var string = AttributedString(text)
        if let highlight, !highlight.isEmpty,
           let range = text.range(of: highlight, options: [.caseInsensitive, .diacriticInsensitive]),
           let attributedRange = Range(range, in: string) {
            string[attributedRange].foregroundColor = Tacit.blue
        }
        return string
    }
}

// MARK: - Small parts

/// The amber cue light. `pulsing` breathes slowly while live (steady under Reduce Motion).
/// The pulse is scoped to the dot's opacity so it never animates surrounding layout.
struct CueLight: View {
    var size: CGFloat = 8
    var pulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let dot = Circle().fill(Tacit.amber).frame(width: size, height: size)
        Group {
            if pulsing, !reduceMotion {
                dot.phaseAnimator([false, true]) { content, dim in
                    content.opacity(dim ? 0.45 : 1)
                } animation: { _ in .easeInOut(duration: 1.2) }
            } else {
                dot
            }
        }
        .accessibilityHidden(true)
    }
}

/// Small capsule label: "Simulated", "Notes failed".
struct TagChip: View {
    let text: String
    var tint: Color = Tacit.ink2

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(tint.opacity(0.12), in: Capsule())
    }
}

/// Section heading inside a card: plain, weighted, no label above it.
struct CardSectionTitle: View {
    let text: String
    var body: some View {
        Text(text).font(Tacit.sectionTitle).foregroundStyle(Tacit.ink)
    }
}

// MARK: - Buttons

/// Filled marker-blue button for the one primary action on a screen.
struct TacitPrimaryButtonStyle: ButtonStyle {
    var compact = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .semibold))
            .foregroundStyle(.white.opacity(isEnabled ? 1 : 0.7))
            .padding(.horizontal, compact ? 12 : 16)
            .frame(height: compact ? 28 : 32)
            .background(
                Tacit.blueFill.opacity(isEnabled ? (configuration.isPressed ? 0.82 : 1) : 0.4),
                in: RoundedRectangle(cornerRadius: 9, style: .continuous)
            )
            .contentShape(.rect)
    }
}

/// Quiet button on a card: tinted text on a faint wash.
struct TacitSecondaryButtonStyle: ButtonStyle {
    var tint: Color = Tacit.ink
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(tint.opacity(isEnabled ? 1 : 0.4))
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(
                Tacit.ink.opacity(configuration.isPressed ? 0.12 : (hovering ? 0.08 : 0.05)),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(.rect)
            .onHover { hovering = $0 }
    }
}

extension ButtonStyle where Self == TacitPrimaryButtonStyle {
    static var tacitPrimary: TacitPrimaryButtonStyle { TacitPrimaryButtonStyle() }
    static var tacitPrimaryCompact: TacitPrimaryButtonStyle { TacitPrimaryButtonStyle(compact: true) }
}

extension ButtonStyle where Self == TacitSecondaryButtonStyle {
    static var tacitSecondary: TacitSecondaryButtonStyle { TacitSecondaryButtonStyle() }
}

// MARK: - Empty state

/// Empty or unavailable state that says what to do next.
struct TacitEmptyState: View {
    let title: String
    let systemImage: String
    var message: String? = nil

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: systemImage)
                .font(.system(size: 26, weight: .semibold))
                .foregroundStyle(Tacit.ink3)
            Text(title).font(Tacit.cue(18)).foregroundStyle(Tacit.ink)
            if let message {
                Text(message)
                    .font(Tacit.body)
                    .foregroundStyle(Tacit.ink2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
