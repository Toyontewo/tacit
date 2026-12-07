import AppKit
import TacitEngine
import TacitKnowledge
import SwiftUI
import UniformTypeIdentifiers

/// Main-window page: add documents, tag them, and test what retrieval finds.
struct KnowledgeView: View {
    static func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }

    @Environment(AppModel.self) private var model
    @State private var dropTargeted = false
    @State private var testQuery = ""
    @State private var testResults: [RetrievedChunk]?
    @State private var testSources = ""

    private var kb: KnowledgeBase { model.knowledge }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            switch kb.state {
            case .loading:
                ProgressView("Loading the on-device model…")
                    .font(Tacit.body)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .unavailable(let reason):
                TacitEmptyState(title: "Knowledge base unavailable", systemImage: "exclamationmark.triangle", message: reason)
            case .ready:
                content
            }
        }
        .contentShape(Rectangle())
        .dropDestination(for: URL.self) { urls, _ in
            let files = urls.filter(\.isFileURL)
            guard !files.isEmpty, kb.isReady else { return false }
            kb.importFiles(files)
            return true
        } isTargeted: { dropTargeted = $0 }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Tacit.blue, style: StrokeStyle(lineWidth: 2.5, dash: [8, 6]))
                    .background(Tacit.blueWash, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .padding(12)
                    .allowsHitTesting(false)
            }
        }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Knowledge").font(Tacit.pageTitle).foregroundStyle(Tacit.ink)
                Text("\(Self.count(kb.documents.count, "document")) · \(Self.count(kb.totalChunks, "passage")) · searched on this Mac; only matching passages go out with advice requests")
                    .font(Tacit.meta)
                    .foregroundStyle(Tacit.ink3)
            }
            Spacer()
            Button("Add Files…", systemImage: "plus", action: pickFiles)
                .buttonStyle(.tacitPrimaryCompact)
                .disabled(!kb.isReady)
        }
        .padding(.horizontal, 24)
        .padding(.top, 40)
        .padding(.bottom, 14)
    }

    @ViewBuilder
    private var content: some View {
        if kb.documents.isEmpty && kb.importing.isEmpty && kb.problems.isEmpty {
            VStack(spacing: 14) {
                TacitEmptyState(
                    title: "No documents yet",
                    systemImage: "books.vertical",
                    message: "Drop files or a folder here: pricing, case studies, objection lists, technical notes (PDF, Word, RTF, Markdown, text, HTML, CSV). Advice uses the passages that match the moment."
                )
                .frame(maxHeight: 260)
                Button("Add Files…", action: pickFiles).buttonStyle(.tacitPrimary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(alignment: .top, spacing: 16) {
                documentList.frame(minWidth: 360, maxWidth: .infinity)
                tester.frame(width: 320)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 20)
        }
    }

    private var documentList: some View {
        ScrollView {
            GroupedCard {
                ForEach(kb.problems) { problem in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Tacit.danger)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(problem.fileName).font(Tacit.body.weight(.semibold)).foregroundStyle(Tacit.ink)
                            Text(problem.message).font(Tacit.meta).foregroundStyle(Tacit.ink2)
                        }
                        Spacer()
                        Button("Dismiss") { kb.dismissProblem(problem) }.buttonStyle(.tacitSecondary)
                    }
                }
                ForEach(kb.importing, id: \.self) { name in
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Importing \(name)…").font(Tacit.body).foregroundStyle(Tacit.ink2)
                    }
                }
                ForEach(kb.documents) { document in
                    DocumentRow(document: document, kb: kb)
                }
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 2)
        }
    }

    private var tester: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Try a search").font(Tacit.cue(17)).foregroundStyle(Tacit.ink)
            Text("Type something a client might say to see which passages advice would get.")
                .font(Tacit.meta).foregroundStyle(Tacit.ink3)
                .fixedSize(horizontal: false, vertical: true)
            TacitTextField(placeholder: "e.g. We tried a chatbot before and it felt robotic", text: $testQuery)
                .onSubmit(runTest)
            Picker("Call type", selection: $testSources) {
                Text("Any (ignore tags)").tag("")
                ForEach(model.callTypes.configs) { config in
                    Text(config.name).tag(config.knowledgeSources.joined(separator: ","))
                }
            }
            .font(Tacit.body)
            .onChange(of: testSources) { runTest() }

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let testResults {
                        if testResults.isEmpty {
                            Text("Nothing relevant enough. Advice would get no notes for this.")
                                .font(Tacit.body).foregroundStyle(Tacit.ink2)
                        }
                        ForEach(Array(testResults.enumerated()), id: \.offset) { _, result in
                            ResultCard(result: result)
                        }
                    } else if let last = kb.lastUsed {
                        Text("Last used during a call").font(Tacit.label).foregroundStyle(Tacit.ink2)
                        Text("“\(last.query)”").font(Tacit.meta).italic().foregroundStyle(Tacit.ink2)
                        ForEach(Array(last.results.enumerated()), id: \.offset) { _, result in
                            ResultCard(result: result)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .cueCard(padding: 16)
        .padding(.vertical, 4)
    }

    private func runTest() {
        let query = testQuery
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { testResults = nil; return }
        let sources = testSources.split(separator: ",").map(String.init)
        Task { testResults = await kb.search(query, sources: sources, limit: 4) }
    }

    private func pickFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.allowedContentTypes = DocumentTextExtractor.supportedExtensions.compactMap { UTType(filenameExtension: $0) }
        panel.message = "Files are copied into Tacit's folder and searched on this Mac."
        guard panel.runModal() == .OK else { return }
        kb.importFiles(panel.urls)
    }

}

private struct DocumentRow: View {
    let document: KnowledgeDocument
    let kb: KnowledgeBase
    @State private var tags = ""
    @State private var confirmDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(Tacit.ink3).frame(width: 18)
                Text(document.title).font(Tacit.rowTitle).foregroundStyle(Tacit.ink).lineLimit(1)
                Spacer()
                Text(KnowledgeView.count(document.chunkCount, "passage")).font(Tacit.meta.monospacedDigit()).foregroundStyle(Tacit.ink3)
                MoreMenu {
                    if let url = kb.fileURL(for: document) {
                        Button("Open") { NSWorkspace.shared.open(url) }
                        Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    }
                    Divider()
                    Button("Remove…", role: .destructive) { confirmDelete = true }
                }
            }
            HStack(spacing: 8) {
                Text("Tags").font(Tacit.label).foregroundStyle(Tacit.ink2)
                TacitTextField(placeholder: "none: used by every call type", text: $tags)
                    .onSubmit { kb.setTags(tags, for: document) }
            }
            Text(document.fileName + " · added " + document.addedAt.formatted(date: .abbreviated, time: .omitted))
                .font(Tacit.meta).foregroundStyle(Tacit.ink3)
        }
        .onAppear { tags = document.tags.joined(separator: ", ") }
        .onChange(of: document.tags) { tags = document.tags.joined(separator: ", ") }
        .help("Tags decide which call types use this document: they're matched against each call type's knowledge_sources. Press Return to save.")
        .confirmationDialog("Remove \(document.title)?", isPresented: $confirmDelete) {
            Button("Remove", role: .destructive) { kb.delete(document) }
        } message: {
            Text("The imported copy and its passages are deleted. Your original file isn't touched.")
        }
    }

    private var icon: String {
        switch (document.fileName as NSString).pathExtension.lowercased() {
        case "pdf": "doc.richtext"
        case "md", "markdown", "txt": "doc.plaintext"
        case "csv": "tablecells"
        default: "doc.text"
        }
    }
}

private struct ResultCard: View {
    let result: RetrievedChunk

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text([result.documentTitle, result.chunk.heading].compactMap { $0 }.joined(separator: " › "))
                    .font(Tacit.label).foregroundStyle(Tacit.ink)
                Spacer()
                Text(scoreText).font(.system(size: 10.5).monospacedDigit()).foregroundStyle(Tacit.ink3)
            }
            Text(result.chunk.text).font(Tacit.meta).foregroundStyle(Tacit.ink2).lineLimit(6).textSelection(.enabled)
        }
        .padding(10)
        .background(Tacit.field, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }

    private var scoreText: String {
        var parts: [String] = []
        if let rank = result.keywordRank { parts.append("keyword #\(rank)") }
        if let similarity = result.similarity { parts.append(String(format: "meaning %.2f", similarity)) }
        return parts.joined(separator: " · ")
    }
}
