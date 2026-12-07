import TacitCore
import SwiftUI

/// "Ask about this meeting…": questions answered from the transcript, kept with the call.
struct CallChatView: View {
    @Environment(AppModel.self) private var model
    let record: CallRecord
    @State private var question = ""
    @FocusState private var focused: Bool

    private var history: CallHistory { model.history }
    private var isAnswering: Bool { history.answering == record.id }

    var body: some View {
        VStack(spacing: 10) {
            if !record.chat.isEmpty || isAnswering {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(record.chat) { message in
                                bubble(message.text, isUser: message.role == .user).id(message.id)
                            }
                            if isAnswering {
                                bubble(history.streamingAnswer.isEmpty ? "…" : history.streamingAnswer, isUser: false).id("streaming")
                            }
                        }
                        .padding(18)
                    }
                    .frame(maxHeight: 220)
                    .background(Tacit.card, in: RoundedRectangle(cornerRadius: Tacit.cardRadius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Tacit.cardRadius, style: .continuous).strokeBorder(Tacit.rule, lineWidth: 0.5))
                    .onChange(of: record.chat.count) { proxy.scrollTo(record.chat.last?.id, anchor: .bottom) }
                    .onChange(of: history.streamingAnswer) { proxy.scrollTo("streaming", anchor: .bottom) }
                    .onAppear { proxy.scrollTo(record.chat.last?.id, anchor: .bottom) }
                }
            }
            HStack(spacing: 10) {
                Image(systemName: "sparkle.magnifyingglass")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Tacit.ink3)
                TextField("Ask about this meeting…", text: $question)
                    .textFieldStyle(.plain)
                    .font(Tacit.reading)
                    .focused($focused)
                    .onSubmit(send)
                    .disabled(isAnswering || record.spokenLines.isEmpty)
                if isAnswering {
                    ProgressView().controlSize(.small)
                } else {
                    let empty = question.trimmingCharacters(in: .whitespaces).isEmpty
                    Button(action: send) {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(empty ? Tacit.ink3.opacity(0.6) : Tacit.blueFill, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .disabled(empty)
                    .keyboardShortcut(.return, modifiers: [])
                    .help("Ask (↩)")
                }
            }
            .padding(.leading, 16)
            .padding(.trailing, 7)
            .frame(height: 42)
            .background(Tacit.card, in: Capsule())
            .overlay(Capsule().strokeBorder(focused ? Tacit.blue.opacity(0.6) : Tacit.rule, lineWidth: focused ? 1.5 : 0.5))
            .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
        }
        .padding(.horizontal, 24)
        .padding(.top, 6)
        .padding(.bottom, 18)
        .frame(maxWidth: 780)
        .frame(maxWidth: .infinity)
    }

    private func bubble(_ text: String, isUser: Bool) -> some View {
        HStack {
            if isUser { Spacer(minLength: 60) }
            Text(text)
                .font(isUser ? .system(size: 13.5, weight: .semibold, design: .rounded) : Tacit.reading)
                .foregroundStyle(isUser ? .white : Tacit.ink)
                .textSelection(.enabled)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(isUser ? AnyShapeStyle(Tacit.blueFill) : AnyShapeStyle(Tacit.field),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            if !isUser { Spacer(minLength: 60) }
        }
    }

    private func send() {
        let text = question
        question = ""
        history.ask(text, about: record.id)
    }
}
