import SwiftUI

// Shared building blocks for the main window's pages, so Calls, Call Types and Knowledge
// read as one product: a list column on the grey ground and content on cards.

/// Page title at the top of a list column, with a count and optional trailing controls.
struct ColumnHeader<Trailing: View>: View {
    let title: String
    var count: Int? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(title).font(Tacit.pageTitle).foregroundStyle(Tacit.ink)
            if let count {
                Text("\(count)")
                    .font(Tacit.meta.monospacedDigit())
                    .foregroundStyle(Tacit.ink3)
            }
            Spacer(minLength: 4)
            trailing
        }
        .padding(.horizontal, 20)
        .padding(.top, 40)
        .padding(.bottom, 12)
    }
}

extension ColumnHeader where Trailing == EmptyView {
    init(title: String, count: Int? = nil) {
        self.init(title: title, count: count) { EmptyView() }
    }
}

/// A row in a list column. The selected row lifts onto card stock; others show a faint hover.
struct ColumnRow<Content: View>: View {
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder var content: Content
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            content
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(Tacit.card)
                            .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
                            .shadow(color: .black.opacity(0.04), radius: 1, y: 1)
                    } else if hovering {
                        RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Tacit.ink.opacity(0.04))
                    }
                }
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Small square icon button for list-column toolbars.
struct ColumnIconButton: View {
    let systemImage: String
    let help: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Tacit.ink2.opacity(isEnabled ? 1 : 0.4))
                .frame(width: 28, height: 28)
                .background(Tacit.ink.opacity(hovering && isEnabled ? 0.08 : 0.05),
                            in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

/// The ⋯ menu used on cards and list columns.
struct MoreMenu<Items: View>: View {
    var help = "More"
    @ViewBuilder var items: Items

    var body: some View {
        Menu {
            items
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Tacit.ink2)
                .frame(width: 28, height: 28)
                .background(Tacit.ink.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(help)
    }
}

/// Inline status line under a toolbar: saved, failed, and so on.
struct StatusNote: View {
    let text: String
    let isError: Bool

    var body: some View {
        Label(text, systemImage: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
            .font(Tacit.body)
            .foregroundStyle(isError ? Tacit.danger : Tacit.done)
            .textSelection(.enabled)
    }
}

// MARK: - Settings-style cards

/// A card of settings rows separated by hairlines.
struct SettingsCard<Content: View>: View {
    var title: String? = nil
    var footer: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title {
                Text(title)
                    .font(Tacit.sectionTitle)
                    .foregroundStyle(Tacit.ink)
                    .padding(.leading, 4)
            }
            VStack(alignment: .leading, spacing: 0) {
                Group(subviews: content) { subviews in
                    ForEach(Array(subviews.enumerated()), id: \.offset) { index, subview in
                        if index > 0 {
                            Rectangle().fill(Tacit.rule).frame(height: 0.5).padding(.leading, 16)
                        }
                        subview
                            .padding(.horizontal, 16)
                            .padding(.vertical, 11)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Tacit.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Tacit.rule, lineWidth: 0.5))
            .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
            if let footer {
                Text(footer)
                    .font(Tacit.meta)
                    .foregroundStyle(Tacit.ink3)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }
}

/// Rows on one card separated by hairlines: the grouped list for item lists
/// (keys, permissions, documents). Unlike `SettingsCard` it takes rows from a ForEach.
struct GroupedCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group(subviews: content) { subviews in
                ForEach(Array(subviews.enumerated()), id: \.offset) { index, subview in
                    if index > 0 {
                        Rectangle().fill(Tacit.rule).frame(height: 0.5).padding(.leading, 16)
                    }
                    subview
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)
                }
            }
        }
        .background(Tacit.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Tacit.rule, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
    }
}

/// Label on the left, control on the right.
struct SettingsRow<Control: View>: View {
    let title: String
    var detail: String? = nil
    @ViewBuilder var control: Control

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Tacit.body.weight(.medium)).foregroundStyle(Tacit.ink)
                if let detail {
                    Text(detail)
                        .font(Tacit.meta)
                        .foregroundStyle(Tacit.ink3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control
        }
    }
}

/// A plain text field on a card: sunken fill, focus ring in marker blue.
struct TacitTextField: View {
    let placeholder: String
    @Binding var text: String
    var secure = false
    @FocusState private var focused: Bool

    var body: some View {
        Group {
            if secure {
                SecureField(placeholder, text: $text)
            } else {
                TextField(placeholder, text: $text)
            }
        }
        .textFieldStyle(.plain)
        .font(Tacit.body)
        .foregroundStyle(Tacit.ink)
        .focused($focused)
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(Tacit.field, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(focused ? Tacit.blue.opacity(0.7) : Tacit.rule, lineWidth: focused ? 1.5 : 0.5)
        )
    }
}
