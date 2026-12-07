import TacitCore
import SwiftUI

/// The column under the pill: the current advice card, then the ask box.
struct CardColumnView: View {
    @Bindable var overlay: OverlayModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: -24) {  // surfaces carry 18 pt shadow padding; overlap it
            if let card = overlay.card {
                // The cue card is held up into place from just below its slot.
                AdviceCardView(overlay: overlay, card: card)
                    .id(card.id)
                    .transition(reduceMotion ? .opacity : .offset(y: 14).combined(with: .opacity))
            }
            AskBoxView(overlay: overlay)
        }
        .frame(width: 496)
        .animation(.easeOut(duration: 0.22), value: overlay.card?.id)
        .animation(.easeOut(duration: 0.2), value: overlay.cardCollapsed)
    }
}

struct AdviceCardView: View {
    @Bindable var overlay: OverlayModel
    let card: AdviceCard

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                overlay.toggleCollapsed()
            } label: {
                HStack(spacing: 6) {
                    if overlay.cardIsError {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Tacit.danger)
                    }
                    Text(card.label)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Tacit.ink2)
                        .lineLimit(1)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Tacit.ink3)
                        .rotationEffect(.degrees(overlay.cardCollapsed ? 0 : 90))
                    Spacer(minLength: 0)
                    if !overlay.cardCollapsed {
                        Button {
                            overlay.dismissCard()
                        } label: {
                            Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Tacit.ink3)
                        }
                        .buttonStyle(.plain)
                        .help("Dismiss")
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            if !overlay.cardCollapsed {
                if let quote = card.quotedLine, !quote.isEmpty {
                    Text("“\(quote)”")
                        .font(.system(size: 13))
                        .italic()
                        .foregroundStyle(Tacit.ink2)
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if overlay.cardPhase == .thinking {
                    TypingDots().padding(.vertical, 6)
                } else {
                    Text(suggestionText)
                        .font(overlay.cardIsError ? .system(size: 14) : Tacit.cue(20))
                        .lineSpacing(overlay.cardIsError ? 0 : 1.5)
                        .foregroundStyle(Tacit.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, overlay.cardCollapsed ? 10 : 14)
        .padding(.bottom, overlay.cardCollapsed ? 10 : 18)
        .frame(width: 460, alignment: .leading)
        .overlaySurface(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .onHover { overlay.cardHovered = $0 }
    }

    /// Suggestion with the key phrase in marker blue, limited to what has streamed in.
    private var suggestionText: AttributedString {
        let visible = overlay.visibleSuggestion
        var text = AttributedString(visible)
        if let range = AdviceCard.highlightRange(of: card.highlight, in: visible),
           let attributed = Range(range, in: text) {
            text[attributed].foregroundColor = OverlayStyle.highlight
        }
        return text
    }
}

struct TypingDots: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 0.15)) { context in
            let step = Int(context.date.timeIntervalSinceReferenceDate / 0.3) % 3
            HStack(spacing: 5) {
                ForEach(0..<3) { index in
                    Circle()
                        .fill(Tacit.ink2)
                        .frame(width: 7, height: 7)
                        .opacity(index == step ? 0.9 : 0.3)
                }
            }
        }
        .accessibilityLabel("Thinking")
    }
}

struct AskBoxView: View {
    @Bindable var overlay: OverlayModel
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            TextField("Wait for the advice, type it, or use ⌘ ↩ for help.", text: $overlay.askText)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .foregroundStyle(Tacit.ink)
                .focused($focused)
                .onSubmit { overlay.submitAsk() }
                .onKeyPress(.escape) {
                    overlay.askText = ""
                    focused = false
                    return .handled
                }

            Button {
                overlay.submitAsk()
            } label: {
                Image(systemName: "arrow.up")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 24, height: 24)
                    .background(
                        overlay.askText.isEmpty ? Tacit.ink3.opacity(0.6) : OverlayStyle.primary,
                        in: .circle
                    )
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.return, modifiers: .command)
            .help(overlay.askText.isEmpty ? "Get advice now (⌘↩)" : "Ask (↩)")
        }
        .padding(.leading, 16)
        .padding(.trailing, 7)
        .frame(width: 460, height: 38)
        .overlaySurface(Capsule())
        .onChange(of: overlay.focusAskRequest) { focused = true }
    }
}
