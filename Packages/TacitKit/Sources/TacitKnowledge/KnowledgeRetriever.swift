import TacitCore
import TacitEngine
import Foundation
import Synchronization

public struct RetrievedChunk: Equatable, Sendable {
    public var chunk: StoredChunk
    public var documentTitle: String
    public var score: Double
    public var keywordRank: Int?
    public var similarity: Float?

    /// One line for the prompt: "pricing › Packages: text".
    public func promptNote(maxCharacters: Int = 700) -> String {
        let source = [documentTitle, chunk.heading].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " › ")
        let text = chunk.text.count > maxCharacters ? String(chunk.text.prefix(maxCharacters)) + "…" : chunk.text
        return "(\(source)) \(text.replacingOccurrences(of: "\n", with: " "))"
    }
}

/// Merges keyword and vector rankings with reciprocal rank fusion.
public enum HybridRanker {
    public struct Candidate: Equatable {
        public var chunkID: Int64
        public var score: Double
        public var keywordRank: Int?
        public var similarity: Float?
    }

    /// - Parameters:
    ///   - keyword: chunk ids, best first.
    ///   - vector: (chunk id, cosine similarity), any order.
    ///   - minSimilarity: vector-only results below this are dropped (keyword hits always count).
    public static func fuse(keyword: [Int64], vector: [(Int64, Float)], limit: Int, minSimilarity: Float, k: Double = 60) -> [Candidate] {
        var candidates: [Int64: Candidate] = [:]
        for (rank, id) in keyword.enumerated() {
            candidates[id, default: Candidate(chunkID: id, score: 0)].score += 1 / (k + Double(rank + 1))
            candidates[id]?.keywordRank = rank + 1
        }
        let rankedVector = vector.sorted { $0.1 > $1.1 }
        for (rank, (id, similarity)) in rankedVector.enumerated() {
            let isKeywordHit = candidates[id]?.keywordRank != nil
            guard isKeywordHit || similarity >= minSimilarity else { continue }
            candidates[id, default: Candidate(chunkID: id, score: 0)].score += 1 / (k + Double(rank + 1))
            candidates[id]?.similarity = similarity
        }
        return candidates.values
            .sorted { $0.score != $1.score ? $0.score > $1.score : $0.chunkID < $1.chunkID }
            .prefix(limit)
            .map { $0 }
    }
}

/// Finds the knowledge chunks most relevant to a moment in the call.
public final class KnowledgeRetriever: Sendable {
    public let store: KnowledgeStore
    public let embedder: any TextEmbedder
    /// Vector-only matches need at least this similarity after centring. Measured 06-12-2026 on
    /// docs/sample-knowledge: right passages scored 0.1 to 0.5, small talk up to 0.30, so meaning
    /// alone only counts when it's clearly strong; keyword matches always count.
    public let minSimilarity: Float
    /// Below this many passages the corpus mean is too noisy to centre on, so retrieval is keyword-only.
    public static let minimumPassagesForVectors = 8

    private struct Cache {
        var vectors: [(chunkID: Int64, documentID: Int64, vector: [Float])]
        var documents: [Int64: KnowledgeDocument]
        /// Mean of all stored vectors. Mean-pooled contextual embeddings share a large common
        /// direction (raw cosine is 0.8-0.9 for unrelated text); subtracting it makes scores usable.
        var mean: [Float]?
    }
    private let cache = Mutex<Cache?>(nil)

    public init(store: KnowledgeStore, embedder: any TextEmbedder, minSimilarity: Float = 0.35) {
        self.store = store
        self.embedder = embedder
        self.minSimilarity = minSimilarity
    }

    /// Call after adding, deleting or retagging documents.
    public func invalidate() {
        cache.withLock { $0 = nil }
    }

    /// - Parameter sources: the call type's `knowledge_sources`. Documents with no tags are always
    ///   searched; tagged documents only when a tag is in `sources` (or `sources` is empty).
    public func search(_ query: String, sources: [String] = [], limit: Int = 4) throws -> [RetrievedChunk] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        let snapshot = try loadCache()
        guard !snapshot.vectors.isEmpty else { return [] }

        let allowed = Self.allowedDocuments(snapshot.documents.values, sources: sources)
        guard !allowed.isEmpty else { return [] }

        let keyword = try store.keywordSearch(query, limit: 20, documentIDs: allowed)
        var vector: [(Int64, Float)] = []
        if let mean = snapshot.mean {
            let queryVector = VectorMath.centered(try embedder.embed(query), on: mean)
            vector = Array(snapshot.vectors
                .filter { allowed.contains($0.documentID) }
                .map { ($0.chunkID, VectorMath.dot(queryVector, $0.vector)) }
                .sorted { $0.1 > $1.1 }
                .prefix(20))
        }

        let fused = HybridRanker.fuse(keyword: keyword, vector: vector, limit: limit, minSimilarity: minSimilarity)
        let chunks = try store.chunks(fused.map(\.chunkID))
        return zip(fused, chunks).map { candidate, chunk in
            RetrievedChunk(
                chunk: chunk, documentTitle: snapshot.documents[chunk.documentID]?.title ?? "",
                score: candidate.score, keywordRank: candidate.keywordRank, similarity: candidate.similarity
            )
        }
    }

    static func allowedDocuments(_ documents: some Sequence<KnowledgeDocument>, sources: [String]) -> Set<Int64> {
        let wanted = Set(KnowledgeStore.normalizeTags(sources))
        return Set(documents.filter { doc in
            doc.tags.isEmpty || wanted.isEmpty || !wanted.isDisjoint(with: doc.tags)
        }.map(\.id))
    }

    private func loadCache() throws -> Cache {
        if let cached = cache.withLock({ $0 }) { return cached }
        var vectors = try store.embeddings()
        var mean: [Float]?
        if vectors.count >= Self.minimumPassagesForVectors, let dimension = vectors.first?.vector.count {
            var sum = [Float](repeating: 0, count: dimension)
            for item in vectors { for i in 0..<min(dimension, item.vector.count) { sum[i] += item.vector[i] } }
            let m = sum.map { $0 / Float(vectors.count) }
            vectors = vectors.map { ($0.chunkID, $0.documentID, VectorMath.centered($0.vector, on: m)) }
            mean = m
        }
        let fresh = Cache(
            vectors: vectors,
            documents: Dictionary(uniqueKeysWithValues: try store.documents().map { ($0.id, $0) }),
            mean: mean
        )
        cache.withLock { $0 = fresh }
        return fresh
    }
}

/// What to search the knowledge base for at a given moment.
public enum KnowledgeQuery {
    public static func text(for kind: AdviceRequestKind, transcript: [Utterance]) -> String {
        let recent = transcript.filter { !$0.isLikelyEcho }.suffix(6)
        let lastThem = recent.filter { $0.speaker == .them }.suffix(2).map(\.text)
        switch kind {
        case .automatic(let utterance, _):
            let previous = recent.filter { $0.speaker == .them && $0.id != utterance.id }.suffix(1).map(\.text)
            return (previous + [utterance.text]).joined(separator: " ")
        case .question(let question):
            // A specific typed question searches on its own; the last line of the call would only
            // dilute it. A vague one ("what now?") borrows the last thing they said.
            let specific = KnowledgeStore.keywords(in: question).split(separator: " ").count >= 2
            return specific ? question : ([question] + lastThem.suffix(1)).joined(separator: " ")
        case .assist:
            return recent.suffix(4).map(\.text).joined(separator: " ")
        }
    }
}
