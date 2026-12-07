import TacitEngine
import CryptoKit
import Foundation

/// Adds files to the knowledge base: copy into the app's folder, extract text, chunk,
/// embed on-device, store. Runs off the main actor.
public struct KnowledgeIngestor: Sendable {
    public let store: KnowledgeStore
    public let embedder: any TextEmbedder
    /// Where imported copies live (Application Support/Tacit/Knowledge).
    public let folder: URL
    public var chunker = TextChunker()

    public init(store: KnowledgeStore, embedder: any TextEmbedder, folder: URL) {
        self.store = store
        self.embedder = embedder
        self.folder = folder
    }

    public struct Imported: Sendable, Equatable {
        public var documentID: Int64
        public var title: String
        public var chunkCount: Int
    }

    /// - Parameter tags: initial tags; when empty, a tag is guessed from the file name
    ///   (e.g. "pricing.md" → "pricing") so default call types pick it up.
    public func ingest(_ url: URL, tags: [String] = []) throws -> Imported {
        let extracted = try DocumentTextExtractor.extract(from: url)
        let hash = SHA256.hash(data: Data(extracted.text.utf8)).map { String(format: "%02x", $0) }.joined()

        let chunks = chunker.chunks(of: extracted.text)
        guard !chunks.isEmpty else { throw DocumentTextExtractor.ExtractError.empty }
        let embedded = try chunks.map { chunk in
            (chunk: chunk, embedding: try embedder.embed(KnowledgeStore.embeddingText(heading: chunk.heading, text: chunk.text)))
        }

        let copy = try copyIntoFolder(url)
        do {
            let id = try store.addDocument(
                title: extracted.title, fileName: copy.lastPathComponent, contentHash: hash,
                tags: tags.isEmpty ? Self.guessTags(from: url) : tags,
                characterCount: extracted.text.count, chunks: embedded
            )
            return Imported(documentID: id, title: extracted.title, chunkCount: chunks.count)
        } catch {
            try? FileManager.default.removeItem(at: copy)
            throw error
        }
    }

    public func delete(_ document: KnowledgeDocument) throws {
        try store.deleteDocument(document.id)
        try? FileManager.default.removeItem(at: folder.appending(path: document.fileName))
    }

    /// Re-embeds everything if the embedding model changed since the vectors were stored.
    public func reembedIfModelChanged() throws -> Bool {
        let stored = try store.meta("embeddingModel")
        guard stored != embedder.modelID else { return false }
        if stored != nil { try store.reembedAll { try embedder.embed($0) } }
        try store.setMeta("embeddingModel", embedder.modelID)
        return stored != nil
    }

    private func copyIntoFolder(_ url: URL) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let base = url.deletingPathExtension().lastPathComponent
        let ext = url.pathExtension
        var target = folder.appending(path: url.lastPathComponent)
        var n = 2
        while FileManager.default.fileExists(atPath: target.path(percentEncoded: false)) {
            target = folder.appending(path: "\(base) \(n).\(ext)")
            n += 1
        }
        try FileManager.default.copyItem(at: url, to: target)
        return target
    }

    static func guessTags(from url: URL) -> [String] {
        let name = url.deletingPathExtension().lastPathComponent.lowercased()
        let known = [
            "pricing", "case-studies", "objections", "services", "onboarding", "process",
            "technical-notes", "integrations",
        ]
        let aliases = ["price": "pricing", "case-study": "case-studies", "case": "case-studies", "objection": "objections",
                       "service": "services", "integration": "integrations", "technical": "technical-notes"]
        let normalized = name.replacingOccurrences(of: "_", with: "-").replacingOccurrences(of: " ", with: "-")
        if let tag = known.first(where: { normalized.contains($0) }) { return [tag] }
        if let alias = aliases.first(where: { normalized.contains($0.key) }) { return [alias.value] }
        return []
    }
}
