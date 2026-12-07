import TacitCore
import TacitEngine
import TacitKnowledge
import TacitProviders
import Foundation
import Testing

/// Ingests docs/sample-knowledge with the real on-device embedder, checks retrieval quality,
/// then replays the sales sample against real DeepSeek with knowledge wired in.
///
///     TACIT_LIVE_TESTS=1 swift test --filter KnowledgeLiveTests
@MainActor
@Suite("Knowledge live", .enabled(if: ProcessInfo.processInfo.environment["TACIT_LIVE_TESTS"] == "1"), .serialized)
struct KnowledgeLiveTests {
    static let samples = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "docs/sample-knowledge")

    static func loadSamples() async throws -> (KnowledgeRetriever, KnowledgeStore) {
        let embedder = try ContextualTextEmbedder()
        try await embedder.prepare()
        let store = try KnowledgeStore(path: nil)
        let folder = FileManager.default.temporaryDirectory.appending(path: "cc-knowledge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let ingestor = KnowledgeIngestor(store: store, embedder: embedder, folder: folder)
        let files = try FileManager.default.contentsOfDirectory(at: samples, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "md" }
        let start = ContinuousClock.now
        var chunks = 0
        for file in files { chunks += try ingestor.ingest(file).chunkCount }
        print("Ingested \(files.count) files, \(chunks) chunks in \(ContinuousClock.now - start)")
        return (KnowledgeRetriever(store: store, embedder: embedder), store)
    }

    /// Lines a prospect might say, and the file whose passage should come first.
    static let cases: [(String, String)] = [
        ("How much does something like this usually cost?", "pricing.md"),
        ("We tried one of those chatbot tools last year but it felt robotic", "objections.md"),
        ("I'd need to run it past my business partner before we commit", "objections.md"),
        ("Have you done this for other dental practices?", "case-study-dental.md"),
        ("Can it update our HubSpot contacts automatically?", "integrations.md"),
        ("Where is the data stored, is it kept in the UK or EU?", "objections.md"),
        ("Couldn't we just set this up ourselves with Zapier?", "objections.md"),
        ("What exactly do you offer?", "services.md"),
        ("What are our package prices?", "pricing.md"),
        ("If someone messages on a Saturday nobody replies until Monday", "case-study-dental.md"),
    ]

    @Test(.timeLimit(.minutes(2)))
    func retrievalFindsTheRightDocument() async throws {
        let (retriever, store) = try await Self.loadSamples()
        let files = Dictionary(uniqueKeysWithValues: try store.documents().map { ($0.id, $0.fileName) })
        var correct = 0
        var timings: [Duration] = []
        for (query, expected) in Self.cases {
            let start = ContinuousClock.now
            let hits = try retriever.search(query)
            timings.append(ContinuousClock.now - start)
            let top = hits.first.flatMap { files[$0.chunk.documentID] } ?? "-"
            if top == expected { correct += 1 }
            print("\(top == expected ? "✓" : "✗") \(query)")
            for hit in hits.prefix(3) {
                let sim = hit.similarity.map { String(format: "%.2f", $0) } ?? "-"
                print("     \(files[hit.chunk.documentID] ?? "?") › \(hit.chunk.heading ?? "") kw=\(hit.keywordRank.map(String.init) ?? "-") sim=\(sim)")
            }
        }
        let smallTalk = try retriever.search("Yes thirty minutes is fine, how was your weekend?")
        print("Small talk hits: \(smallTalk.map { "\(files[$0.chunk.documentID] ?? "?") sim=\($0.similarity ?? 0)" })")
        print("Top-1 correct: \(correct)/\(Self.cases.count); search time max \(timings.max() ?? .zero)")
        #expect(correct >= Self.cases.count - 2)
        // Small talk can still match single keywords ("weekend"); the trigger gate keeps most small
        // talk from reaching advice at all, so only meaning-only hits count as a failure here.
        #expect(smallTalk.allSatisfy { $0.keywordRank != nil }, "small talk matched on meaning alone")
    }

    @Test(.timeLimit(.minutes(3)))
    func salesAdviceUsesKnowledge() async throws {
        let key = try #require(try KeychainSecretStore().read(.deepSeek), "Save a DeepSeek key in Settings first.")
        let (retriever, _) = try await Self.loadSamples()
        let config = try #require(try BundledContent.callTypes().first { $0.id == "sales-discovery" })
        let fixture = try #require(try BundledContent.fixture(forCallType: config.id))
        let engine = AdviceEngine(config: config, llm: DeepSeekClient(apiKey: key), throttle: AdviceThrottle(minimumGap: 4.5))
        var notesUsed = 0
        engine.knowledgeProvider = { kind, transcript in
            let query = KnowledgeQuery.text(for: kind, transcript: transcript)
            let notes = (try? retriever.search(query, sources: config.knowledgeSources).map { $0.promptNote() }) ?? []
            if !notes.isEmpty { notesUsed += 1 }
            for note in notes { print("     note: \(note.prefix(110))") }
            return notes
        }
        engine.onUpdate = { update in
            if case .complete(let card) = update { print("  ✦ [\(card.label)] \(card.suggestion)") }
            if case .failed(_, let message) = update { print("  ! \(message)") }
        }

        var transcript: [Utterance] = []
        for await utterance in TranscriptReplayer(fixture: fixture, speed: 2).play() {
            transcript.append(utterance)
            print("\(utterance.speaker == .me ? "Me  " : "Them"): \(utterance.text)")
            engine.utteranceFinalised(utterance, transcript: transcript)
        }
        try await Task.sleep(for: .seconds(4))
        engine.ask("What are our package prices?", transcript: transcript)
        try await Task.sleep(for: .seconds(5))

        let cards = engine.cards.map(\.suggestion).joined(separator: " ")
        print("cards \(engine.cards.count), requests with notes \(notesUsed), first-text ms \(engine.firstTextLatenciesMs)")
        #expect(notesUsed > 0)
        // Cards are written to be spoken, so "£1,200" may come back as "twelve hundred pounds".
        let quotesFigure = ["£", "pounds", "hundred", "thousand"].contains { cards.contains($0) }
        #expect(quotesFigure, "a pricing answer should quote figures from the notes")
    }
}
