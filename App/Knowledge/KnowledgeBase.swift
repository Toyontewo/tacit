import TacitCore
import TacitEngine
import TacitKnowledge
import Foundation
import Observation
import OSLog

/// App-side owner of the knowledge base: loads the store and embedder, imports files in the
/// background, and answers retrieval for the advice engine.
@MainActor
@Observable
final class KnowledgeBase {
    enum State: Equatable {
        case loading
        case ready
        case unavailable(String)
    }

    struct ImportProblem: Identifiable, Equatable {
        let id = UUID()
        let fileName: String
        let message: String
    }

    private(set) var state: State = .loading
    private(set) var documents: [KnowledgeDocument] = []
    private(set) var importing: [String] = []
    private(set) var problems: [ImportProblem] = []
    /// Last retrieval made for advice, shown in the Knowledge window for tuning.
    private(set) var lastUsed: (query: String, results: [RetrievedChunk])?

    @ObservationIgnored private var retriever: KnowledgeRetriever?
    @ObservationIgnored private var ingestor: KnowledgeIngestor?
    private let log = Logger(subsystem: "xyz.toyontewo.Tacit", category: "knowledge")

    init(paths: AppPaths?) {
        guard let paths else {
            state = .unavailable("The app's data folder couldn't be created.")
            return
        }
        Task { await load(paths) }
    }

    private func load(_ paths: AppPaths) async {
        do {
            let store = try KnowledgeStore(path: paths.database)
            let embedder = try ContextualTextEmbedder()
            try await embedder.prepare()
            let ingestor = KnowledgeIngestor(store: store, embedder: embedder, folder: paths.knowledge)
            let rebuilt = try await Task.detached { try ingestor.reembedIfModelChanged() }.value
            if rebuilt { log.info("Re-embedded knowledge after a model change") }
            self.ingestor = ingestor
            retriever = KnowledgeRetriever(store: store, embedder: embedder)
            state = .ready
            refresh()
            #if DEBUG
            // `--args -debugImportKnowledge /path/to/folder` imports every file in it at launch.
            if let folder = UserDefaults.standard.string(forKey: "debugImportKnowledge") {
                importFiles([URL(fileURLWithPath: folder)])
            }
            #endif
        } catch {
            log.error("Knowledge base unavailable: \(error.localizedDescription, privacy: .public)")
            state = .unavailable(error.localizedDescription)
        }
    }

    var isReady: Bool { state == .ready }
    var totalChunks: Int { documents.map(\.chunkCount).reduce(0, +) }

    // MARK: - Documents

    /// Imports files; folders are searched (including subfolders) for supported files.
    func importFiles(_ dropped: [URL]) {
        guard let ingestor else { return }
        let urls = dropped.flatMap(Self.expandingFolders)
        let files = urls.filter { DocumentTextExtractor.supportedExtensions.contains($0.pathExtension.lowercased()) }
        if urls.isEmpty, let folder = dropped.first {
            problems.append(ImportProblem(fileName: folder.lastPathComponent, message: "This folder has no files in it."))
        }
        for url in urls where !files.contains(url) {
            problems.append(ImportProblem(fileName: url.lastPathComponent, message: "This file type isn't supported. Use PDF, Word (.docx), RTF, Markdown, text, HTML or CSV."))
        }
        for url in files {
            let name = url.lastPathComponent
            importing.append(name)
            Task {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                do {
                    let imported = try await Task.detached { try ingestor.ingest(url) }.value
                    log.info("Imported \(name, privacy: .public): \(imported.chunkCount) chunks")
                } catch {
                    problems.append(ImportProblem(fileName: name, message: Self.describe(error)))
                }
                importing.removeAll { $0 == name }
                retriever?.invalidate()
                refresh()
            }
        }
    }

    private static func expandingFolders(_ url: URL) -> [URL] {
        guard (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else { return [url] }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let items = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        )?.compactMap { $0 as? URL } ?? []
        return items
            .filter { (try? $0.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true }
            .sorted { $0.path < $1.path }
    }

    func delete(_ document: KnowledgeDocument) {
        do {
            try ingestor?.delete(document)
        } catch {
            problems.append(ImportProblem(fileName: document.fileName, message: error.localizedDescription))
        }
        retriever?.invalidate()
        refresh()
    }

    func setTags(_ text: String, for document: KnowledgeDocument) {
        let tags = text.split(separator: ",").map(String.init)
        try? ingestor?.store.setTags(tags, for: document.id)
        retriever?.invalidate()
        refresh()
    }

    func rename(_ document: KnowledgeDocument, to title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        try? ingestor?.store.setTitle(trimmed, for: document.id)
        retriever?.invalidate()
        refresh()
    }

    func dismissProblem(_ problem: ImportProblem) {
        problems.removeAll { $0.id == problem.id }
    }

    func fileURL(for document: KnowledgeDocument) -> URL? {
        ingestor?.folder.appending(path: document.fileName)
    }

    private func refresh() {
        documents = (try? ingestor?.store.documents()) ?? []
    }

    // MARK: - Retrieval

    func search(_ query: String, sources: [String] = [], limit: Int = 4) async -> [RetrievedChunk] {
        guard let retriever else { return [] }
        do {
            return try await Task.detached { try retriever.search(query, sources: sources, limit: limit) }.value
        } catch {
            log.error("Search failed: \(error.localizedDescription, privacy: .public)")
            return []
        }
    }

    /// Notes for an advice request, formatted for the prompt.
    func notes(for kind: AdviceRequestKind, transcript: [Utterance], sources: [String]) async -> [String] {
        guard isReady, !documents.isEmpty else { return [] }
        let query = KnowledgeQuery.text(for: kind, transcript: transcript)
        let results = await search(query, sources: sources, limit: 4)
        lastUsed = (query, results)
        return results.map { $0.promptNote() }
    }

    private static func describe(_ error: Error) -> String {
        switch error {
        case DocumentTextExtractor.ExtractError.empty:
            "No readable text found. If it's a scanned PDF, export it with OCR first."
        default:
            error.localizedDescription
        }
    }
}
