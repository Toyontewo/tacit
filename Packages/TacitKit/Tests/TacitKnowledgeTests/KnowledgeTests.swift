import TacitCore
import TacitEngine
@testable import TacitKnowledge
import Foundation
import Testing

/// Deterministic bag-of-words embedder: each content word lights up one hashed dimension.
struct HashEmbedder: TextEmbedder {
    let modelID = "hash-test"
    let dimension = 64

    func embed(_ text: String) throws -> [Float] {
        var v = [Float](repeating: 0, count: dimension)
        for word in KnowledgeStore.keywords(in: text).split(separator: " ") {
            var h: UInt64 = 1469598103934665603
            for byte in word.utf8 { h = (h ^ UInt64(byte)) &* 1099511628211 }
            v[Int(h % UInt64(dimension))] += 1
        }
        return VectorMath.normalized(v)
    }
}

private func chunk(_ i: Int, _ text: String, heading: String? = nil) -> TextChunk {
    TextChunk(index: i, text: text, heading: heading)
}

@Suite("Knowledge store")
struct KnowledgeStoreTests {
    let embedder = HashEmbedder()

    func store(with docs: [(title: String, tags: [String], chunks: [TextChunk])]) throws -> KnowledgeStore {
        let store = try KnowledgeStore(path: nil)
        for doc in docs {
            try store.addDocument(
                title: doc.title, fileName: "\(doc.title).md", contentHash: doc.title, tags: doc.tags,
                characterCount: doc.chunks.map(\.text.count).reduce(0, +),
                chunks: try doc.chunks.map { ($0, try embedder.embed($0.text)) }
            )
        }
        return store
    }

    @Test func addsListsAndDeletesDocuments() throws {
        let store = try store(with: [
            ("Pricing", ["Pricing"], [chunk(0, "Starter automation costs between 1000 and 2000 pounds."), chunk(1, "Monthly support is extra.")]),
            ("Services", [], [chunk(0, "We build lead handling systems.")]),
        ])
        let docs = try store.documents()
        #expect(docs.map(\.title).sorted() == ["Pricing", "Services"])
        let pricing = try #require(docs.first { $0.title == "Pricing" })
        #expect(pricing.chunkCount == 2)
        #expect(pricing.tags == ["pricing"])

        try store.deleteDocument(pricing.id)
        #expect(try store.documents().map(\.title) == ["Services"])
        #expect(try store.keywordSearch("starter automation", limit: 5).isEmpty)
        #expect(try store.embeddings().count == 1)
    }

    @Test func rejectsDuplicateContent() throws {
        let store = try store(with: [("Pricing", [], [chunk(0, "Starter automation pricing details here.")])])
        #expect(throws: KnowledgeStore.StoreError.duplicate("Pricing")) {
            try store.addDocument(title: "Copy", fileName: "c.md", contentHash: "Pricing", tags: [], characterCount: 1, chunks: [])
        }
    }

    @Test func keywordSearchIgnoresStopWordsAndStems() throws {
        let store = try store(with: [
            ("Pricing", [], [chunk(0, "The starter package costs 1500 pounds.", heading: "Packages")]),
            ("Integrations", [], [chunk(0, "HubSpot Starter has API limits on daily requests.")]),
        ])
        let hits = try store.keywordSearch("what does it cost?", limit: 5)
        #expect(hits.count == 1)
        #expect(try store.chunks(hits).first?.text.contains("1500") == true)
        #expect(try store.keywordSearch("is it the", limit: 5).isEmpty)
        #expect(try store.keywordSearch("integrating hubspot", limit: 5).count == 1)
    }

    @Test func tagsAndMetaRoundTrip() throws {
        let store = try store(with: [("Doc", [], [chunk(0, "Some useful content about onboarding.")])])
        let id = try #require(try store.documents().first?.id)
        try store.setTags(["Case Studies", "pricing", "pricing"], for: id)
        #expect(try store.documents().first?.tags == ["case-studies", "pricing"])
        try store.setMeta("embeddingModel", "x")
        #expect(try store.meta("embeddingModel") == "x")
    }

    @Test func vectorsRoundTripThroughData() {
        let v: [Float] = [0.25, -1, 3.5]
        #expect(VectorMath.vector(VectorMath.data(v)) == v)
        #expect(abs(VectorMath.dot(VectorMath.normalized([3, 4]), VectorMath.normalized([3, 4])) - 1) < 0.0001)
        #expect(VectorMath.centered([2, 1], on: [1, 1]) == [1, 0])
    }
}

@Suite("Retrieval")
struct RetrievalTests {
    @Test func fusionRewardsAgreementAndDropsWeakVectorOnlyHits() {
        let fused = HybridRanker.fuse(
            keyword: [10, 20],
            vector: [(20, 0.95), (30, 0.91), (40, 0.5)],
            limit: 5, minSimilarity: 0.9
        )
        #expect(fused.map(\.chunkID) == [20, 10, 30])
        #expect(fused[0].keywordRank == 2 && fused[0].similarity == 0.95)
        #expect(!fused.contains { $0.chunkID == 40 })
    }

    @Test func keywordHitsSurviveLowSimilarity() {
        let fused = HybridRanker.fuse(keyword: [7], vector: [(7, 0.1)], limit: 3, minSimilarity: 0.9)
        #expect(fused.map(\.chunkID) == [7])
        #expect(fused[0].similarity == 0.1)
    }

    @Test func sourcesFilterTaggedDocumentsOnly() {
        let docs = [
            KnowledgeDocument(id: 1, title: "p", fileName: "", tags: ["pricing"], addedAt: .now, chunkCount: 1, characterCount: 1),
            KnowledgeDocument(id: 2, title: "t", fileName: "", tags: ["technical-notes"], addedAt: .now, chunkCount: 1, characterCount: 1),
            KnowledgeDocument(id: 3, title: "u", fileName: "", tags: [], addedAt: .now, chunkCount: 1, characterCount: 1),
        ]
        #expect(KnowledgeRetriever.allowedDocuments(docs, sources: ["Pricing"]) == [1, 3])
        #expect(KnowledgeRetriever.allowedDocuments(docs, sources: []) == [1, 2, 3])
    }

    @Test func retrieverFindsRelevantChunkAndRespectsSources() throws {
        let embedder = HashEmbedder()
        let store = try KnowledgeStore(path: nil)
        let docs: [(String, [String], String)] = [
            ("Pricing", ["pricing"], "Lead handling system costs 3000 to 5000 pounds plus monthly support."),
            ("Integrations", ["integrations"], "Dentally sync uses their booking API and needs an admin token."),
            ("Objections", ["objections"], "When a client says they tried chatbots before, ask what felt robotic."),
        ]
        for (title, tags, text) in docs {
            try store.addDocument(title: title, fileName: title, contentHash: title, tags: tags, characterCount: text.count,
                                  chunks: [(chunk(0, text), try embedder.embed(text))])
        }
        let retriever = KnowledgeRetriever(store: store, embedder: embedder, minSimilarity: 0.5)

        let hits = try retriever.search("We tried one of those chatbots and patients said it felt robotic", limit: 2)
        #expect(hits.first?.documentTitle == "Objections")

        let filtered = try retriever.search("Dentally booking sync", sources: ["pricing"], limit: 3)
        #expect(!filtered.contains { $0.documentTitle == "Integrations" })

        #expect(try retriever.search("   ").isEmpty)
        #expect(hits.first?.promptNote().hasPrefix("(Objections) When a client") == true)
    }

    @Test func vectorMatchesNeedEnoughPassagesThenCountAfterCentring() throws {
        let embedder = HashEmbedder()
        let store = try KnowledgeStore(path: nil)
        let retriever = KnowledgeRetriever(store: store, embedder: embedder, minSimilarity: 0.3)
        // A passage that shares meaning-words but whose keywords the query doesn't contain verbatim
        // can only be found by vector. With too few passages vectors are off.
        let topics = ["invoices accounting xero", "calendar booking dentally", "hosting servers frankfurt",
                      "chatbots robotic replies", "pricing packages pounds", "partner approval summary",
                      "hubspot dedupe workflow", "sheets zapier tasks"]
        for (i, text) in topics.enumerated() {
            try store.addDocument(title: "T\(i)", fileName: "t\(i)", contentHash: "t\(i)", tags: [], characterCount: 1,
                                  chunks: [(chunk(0, text), try embedder.embed(text))])
            retriever.invalidate()
            let hits = try retriever.search("frankfurt servers hosting")
            if i < KnowledgeRetriever.minimumPassagesForVectors - 1 {
                #expect(hits.allSatisfy { $0.similarity == nil || $0.keywordRank != nil })
            } else {
                #expect(hits.first?.documentTitle == "T2")
                #expect(hits.first?.similarity != nil)
            }
        }
    }

    @Test func retrieverCacheRefreshesAfterInvalidate() throws {
        let embedder = HashEmbedder()
        let store = try KnowledgeStore(path: nil)
        let retriever = KnowledgeRetriever(store: store, embedder: embedder, minSimilarity: 0.5)
        #expect(try retriever.search("pricing packages").isEmpty)
        let text = "Pricing packages start at 1000 pounds."
        try store.addDocument(title: "P", fileName: "p", contentHash: "p", tags: [], characterCount: 1,
                              chunks: [(chunk(0, text), try embedder.embed(text))])
        #expect(try retriever.search("pricing packages").isEmpty)  // cached
        retriever.invalidate()
        #expect(try retriever.search("pricing packages").count == 1)
    }

    @Test func queryTextDependsOnRequestKind() {
        let lines = [
            Utterance(speaker: .them, text: "We use Dentally.", startMs: 0, endMs: 1),
            Utterance(speaker: .me, text: "Got it.", startMs: 2, endMs: 3),
            Utterance(speaker: .them, text: "How much would it cost?", startMs: 4, endMs: 5),
        ]
        #expect(KnowledgeQuery.text(for: .automatic(lines[2], matchedTriggers: []), transcript: lines) == "We use Dentally. How much would it cost?")
        #expect(KnowledgeQuery.text(for: .question("Do we support Xero?"), transcript: lines) == "Do we support Xero?")
        #expect(KnowledgeQuery.text(for: .question("What now?"), transcript: lines) == "What now? How much would it cost?")
        #expect(KnowledgeQuery.text(for: .assist, transcript: lines) == "We use Dentally. Got it. How much would it cost?")
    }
}

@Suite("Ingestion")
struct IngestorTests {
    @Test func ingestsMarkdownWithGuessedTagAndRejectsRepeat() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "kb-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appending(path: "pricing.md")
        try """
        # Pricing

        ## Packages

        The starter automation package costs between 1000 and 2000 pounds and includes one workflow.

        ## Support

        Monthly support costs 200 pounds and covers fixes and small changes.
        """.write(to: file, atomically: true, encoding: .utf8)

        let store = try KnowledgeStore(path: nil)
        let ingestor = KnowledgeIngestor(store: store, embedder: HashEmbedder(), folder: dir.appending(path: "Knowledge"))
        let imported = try ingestor.ingest(file)
        #expect(imported.title == "Pricing")
        #expect(imported.chunkCount >= 1)
        let doc = try #require(try store.documents().first)
        #expect(doc.tags == ["pricing"])
        #expect(FileManager.default.fileExists(atPath: dir.appending(path: "Knowledge/pricing.md").path(percentEncoded: false)))

        #expect(throws: KnowledgeStore.StoreError.self) { try ingestor.ingest(file) }
        // The failed second import must not leave a stray copy behind.
        #expect(!FileManager.default.fileExists(atPath: dir.appending(path: "Knowledge/pricing 2.md").path(percentEncoded: false)))

        try ingestor.delete(doc)
        #expect(try store.documents().isEmpty)
    }

    @Test func modelChangeTriggersReembed() throws {
        let store = try KnowledgeStore(path: nil)
        let ingestor = KnowledgeIngestor(store: store, embedder: HashEmbedder(), folder: FileManager.default.temporaryDirectory)
        #expect(try ingestor.reembedIfModelChanged() == false)  // first run just records the model
        #expect(try store.meta("embeddingModel") == "hash-test")
        try store.setMeta("embeddingModel", "old-model")
        #expect(try ingestor.reembedIfModelChanged() == true)
    }

    @Test func guessesTagsFromFileNames() {
        #expect(KnowledgeIngestor.guessTags(from: URL(filePath: "/x/Case Study - Dental.pdf")) == ["case-studies"])
        #expect(KnowledgeIngestor.guessTags(from: URL(filePath: "/x/price_list.docx")) == ["pricing"])
        #expect(KnowledgeIngestor.guessTags(from: URL(filePath: "/x/notes.md")) == [])
    }
}
