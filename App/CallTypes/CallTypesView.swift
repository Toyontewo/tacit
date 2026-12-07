import AppKit
import TacitCore
import SwiftUI

/// Lists call-type files and edits one as JSON. Saving validates first, so a broken file
/// never replaces a working one.
struct CallTypesView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: URL?
    @State private var text = ""
    @State private var savedText = ""
    @State private var message: (text: String, isError: Bool)?
    @State private var confirmRestore = false
    @FocusState private var listFocused: Bool

    private var store: CallTypeStore { model.callTypes }
    private var isDirty: Bool { text != savedText }

    var body: some View {
        HStack(spacing: 0) {
            list.frame(width: 280)
            Rectangle().fill(Tacit.rule).frame(width: 1)
            editor.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            store.reload()
            if selection == nil { select(store.entries.first(where: { $0.config?.id == model.selectedCallTypeID })?.url ?? store.entries.first?.url) }
        }
        .confirmationDialog("Restore the three default call types?", isPresented: $confirmRestore) {
            Button("Restore Defaults", role: .destructive) {
                store.restoreDefaults()
                select(selection)
                message = ("Defaults restored.", false)
            }
        } message: {
            Text("Your edits to the default files are replaced. Call types you added stay.")
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ColumnHeader(title: "Call Types", count: store.entries.count) {
                ColumnIconButton(systemImage: "plus.square.on.square", help: "Duplicate as a new call type") {
                    if let config = currentEntry?.config, let url = store.duplicate(config) { select(url) }
                }
                .disabled(currentEntry?.config == nil)
                MoreMenu {
                    Button("Reveal in Finder") {
                        if let folder = store.folder { NSWorkspace.shared.activateFileViewerSelecting([selection ?? folder]) }
                    }
                    Button("Reload from Disk") {
                        store.reload()
                        select(selection)
                    }
                    Divider()
                    Button("Move to Trash", role: .destructive) {
                        if let url = selection {
                            store.delete(url)
                            select(store.entries.first?.url)
                        }
                    }
                    .disabled(selection == nil || store.entries.count <= 1)
                    Button("Restore Defaults…") { confirmRestore = true }
                }
            }
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(store.entries) { entry in
                        ColumnRow(isSelected: selection == entry.url) {
                            select(entry.url)
                            listFocused = true
                        } content: {
                            VStack(alignment: .leading, spacing: 4) {
                                HStack(spacing: 6) {
                                    Text(entry.name).font(Tacit.rowTitle).foregroundStyle(Tacit.ink)
                                    Spacer(minLength: 4)
                                    if entry.config?.id == model.selectedCallTypeID {
                                        HStack(spacing: 5) {
                                            CueLight(size: 6)
                                            Text("Next call")
                                        }
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(Tacit.amberInk)
                                        .help("Used for the next call")
                                    }
                                }
                                if let error = entry.error {
                                    Text(error).font(Tacit.meta).foregroundStyle(Tacit.danger).lineLimit(2)
                                } else if let config = entry.config {
                                    Text("\(config.stages.count) stages · \(config.triggers.count) triggers")
                                        .font(Tacit.meta).foregroundStyle(Tacit.ink3)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 14)
            }
            .focusable()
            .focusEffectDisabled()
            .focused($listFocused)
            .onKeyPress(.upArrow) { move(-1) }
            .onKeyPress(.downArrow) { move(1) }
        }
    }

    /// Arrow keys move the selection, like the native list this replaced.
    private func move(_ step: Int) -> KeyPress.Result {
        let urls = store.entries.map(\.url)
        guard !urls.isEmpty else { return .ignored }
        let current = selection.flatMap { urls.firstIndex(of: $0) } ?? -1
        select(urls[min(max(current + step, 0), urls.count - 1)])
        return .handled
    }

    @ViewBuilder
    private var editor: some View {
        if let entry = currentEntry {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        CueLine(text: entry.name, size: 22)
                        Text(entry.url.lastPathComponent).font(Tacit.meta).foregroundStyle(Tacit.ink3)
                    }
                    Spacer()
                    if let config = entry.config, config.id != model.selectedCallTypeID {
                        Button("Use for Next Call") { model.selectedCallTypeID = config.id }
                            .buttonStyle(.tacitSecondary)
                            .disabled(model.call.isActive)
                    }
                    Button("Revert") { text = savedText; message = nil }
                        .buttonStyle(.tacitSecondary)
                        .disabled(!isDirty)
                    Button("Save") { save(to: entry.url) }
                        .buttonStyle(.tacitPrimaryCompact)
                        .keyboardShortcut("s")
                        .disabled(!isDirty)
                }

                if let message {
                    StatusNote(text: message.text, isError: message.isError)
                }

                VStack(alignment: .leading, spacing: 0) {
                    TextEditor(text: $text)
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(Tacit.ink)
                        .autocorrectionDisabled()
                        .scrollContentBackground(.hidden)
                        .padding(12)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Tacit.card, in: RoundedRectangle(cornerRadius: Tacit.cardRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Tacit.cardRadius, style: .continuous).strokeBorder(Tacit.rule, lineWidth: 0.5))
                .shadow(color: .black.opacity(0.06), radius: 8, y: 3)

                Text("Stages drive the progress rail. Trigger \"cues\" are lower-case phrases that send a line to the model; the model still decides whether to show a card. Changes apply to the next call.")
                    .font(Tacit.meta)
                    .foregroundStyle(Tacit.ink3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 24)
            .padding(.top, 34)
            .padding(.bottom, 20)
        } else {
            TacitEmptyState(title: "No call types", systemImage: "list.bullet.rectangle", message: "Use Restore Defaults in the ⋯ menu to add the built-in ones.")
        }
    }

    private var currentEntry: CallTypeStore.Entry? {
        store.entries.first { $0.url == selection }
    }

    private func select(_ url: URL?) {
        selection = url
        message = nil
        guard let url, let data = try? Data(contentsOf: url) else {
            text = ""
            savedText = ""
            return
        }
        text = String(decoding: data, as: UTF8.self)
        savedText = text
        if let error = store.entries.first(where: { $0.url == url })?.error { message = (error, true) }
    }

    private func save(to url: URL) {
        if let error = store.save(text, to: url) {
            message = (error, true)
        } else {
            savedText = text
            message = ("Saved. The next call uses these settings.", false)
        }
    }
}
