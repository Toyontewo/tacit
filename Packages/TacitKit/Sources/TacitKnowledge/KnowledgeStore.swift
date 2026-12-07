import TacitEngine
import Foundation
import GRDB

public struct KnowledgeDocument: Identifiable, Equatable, Sendable {
    public var id: Int64
    public var title: String
    public var fileName: String
    /// Lower-case tags matched against a call type's `knowledge_sources`. Empty = used by every call type.
    public var tags: [String]
    public var addedAt: Date
    public var chunkCount: Int
    public var characterCount: Int
}

public struct StoredChunk: Equatable, Sendable {
    public var id: Int64
    public var documentID: Int64
    public var index: Int
    public var heading: String?
    public var text: String
}

/// SQLite storage for documents, chunks, vectors and the FTS5 keyword index.
public final class KnowledgeStore: Sendable {
    let db: DatabaseQueue

    /// Pass nil for an in-memory database (tests).
    public init(path: URL?) throws {
        db = try path.map { try DatabaseQueue(path: $0.path(percentEncoded: false)) } ?? DatabaseQueue()
        try Self.migrator.migrate(db)
    }

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("knowledge-v1") { db in
            try db.create(table: "kb_document") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("title", .text).notNull()
                t.column("fileName", .text).notNull()
                t.column("contentHash", .text).notNull().unique()
                t.column("tags", .text).notNull().defaults(to: "")
                t.column("addedAt", .datetime).notNull()
                t.column("characterCount", .integer).notNull()
            }
            try db.create(table: "kb_chunk") { t in
                t.autoIncrementedPrimaryKey("id")
                t.column("documentID", .integer).notNull().indexed()
                    .references("kb_document", onDelete: .cascade)
                t.column("idx", .integer).notNull()
                t.column("heading", .text)
                t.column("text", .text).notNull()
                t.column("embedding", .blob).notNull()
            }
            try db.create(virtualTable: "kb_chunk_ft", using: FTS5()) { t in
                t.synchronize(withTable: "kb_chunk")
                t.tokenizer = .porter(wrapping: .unicode61())
                t.column("heading")
                t.column("text")
            }
            try db.create(table: "kb_meta") { t in
                t.primaryKey("key", .text)
                t.column("value", .text).notNull()
            }
        }
        return migrator
    }

    // MARK: - Writing

    public enum StoreError: Error, LocalizedError, Equatable {
        case duplicate(String)
        public var errorDescription: String? {
            switch self {
            case .duplicate(let title): "\"\(title)\" is already in the knowledge base."
            }
        }
    }

    @discardableResult
    public func addDocument(
        title: String, fileName: String, contentHash: String, tags: [String], characterCount: Int,
        chunks: [(chunk: TextChunk, embedding: [Float])], addedAt: Date = .now
    ) throws -> Int64 {
        try db.write { db in
            if let existing = try String.fetchOne(db, sql: "SELECT title FROM kb_document WHERE contentHash = ?", arguments: [contentHash]) {
                throw StoreError.duplicate(existing)
            }
            try db.execute(
                sql: "INSERT INTO kb_document (title, fileName, contentHash, tags, addedAt, characterCount) VALUES (?, ?, ?, ?, ?, ?)",
                arguments: [title, fileName, contentHash, Self.encode(tags), addedAt, characterCount]
            )
            let documentID = db.lastInsertedRowID
            for item in chunks {
                try db.execute(
                    sql: "INSERT INTO kb_chunk (documentID, idx, heading, text, embedding) VALUES (?, ?, ?, ?, ?)",
                    arguments: [documentID, item.chunk.index, item.chunk.heading, item.chunk.text, VectorMath.data(item.embedding)]
                )
            }
            return documentID
        }
    }

    public func deleteDocument(_ id: Int64) throws {
        try db.write { db in
            try db.execute(sql: "DELETE FROM kb_chunk WHERE documentID = ?", arguments: [id])
            try db.execute(sql: "DELETE FROM kb_document WHERE id = ?", arguments: [id])
        }
    }

    public func setTags(_ tags: [String], for id: Int64) throws {
        try db.write { db in
            try db.execute(sql: "UPDATE kb_document SET tags = ? WHERE id = ?", arguments: [Self.encode(tags), id])
        }
    }

    public func setTitle(_ title: String, for id: Int64) throws {
        try db.write { db in
            try db.execute(sql: "UPDATE kb_document SET title = ? WHERE id = ?", arguments: [title, id])
        }
    }

    public func meta(_ key: String) throws -> String? {
        try db.read { db in try String.fetchOne(db, sql: "SELECT value FROM kb_meta WHERE key = ?", arguments: [key]) }
    }

    public func setMeta(_ key: String, _ value: String) throws {
        try db.write { db in
            try db.execute(sql: "INSERT OR REPLACE INTO kb_meta (key, value) VALUES (?, ?)", arguments: [key, value])
        }
    }

    /// Replaces every chunk's vector (after an embedding model change).
    public func reembedAll(_ embed: (String) throws -> [Float]) throws {
        let chunks = try db.read { db in
            try Row.fetchAll(db, sql: "SELECT id, heading, text FROM kb_chunk").map {
                (id: $0["id"] as Int64, text: Self.embeddingText(heading: $0["heading"], text: $0["text"]))
            }
        }
        let vectors = try chunks.map { (id: $0.id, data: VectorMath.data(try embed($0.text))) }
        try db.write { db in
            for item in vectors {
                try db.execute(sql: "UPDATE kb_chunk SET embedding = ? WHERE id = ?", arguments: [item.data, item.id])
            }
        }
    }

    // MARK: - Reading

    public func documents() throws -> [KnowledgeDocument] {
        try db.read { db in
            try Row.fetchAll(db, sql: """
                SELECT d.*, (SELECT COUNT(*) FROM kb_chunk c WHERE c.documentID = d.id) AS chunkCount
                FROM kb_document d ORDER BY d.addedAt DESC, d.id DESC
                """).map { row in
                KnowledgeDocument(
                    id: row["id"], title: row["title"], fileName: row["fileName"], tags: Self.decode(row["tags"]),
                    addedAt: row["addedAt"], chunkCount: row["chunkCount"], characterCount: row["characterCount"]
                )
            }
        }
    }

    /// All vectors for the given documents (nil = all), for brute-force similarity.
    public func embeddings(documentIDs: Set<Int64>? = nil) throws -> [(chunkID: Int64, documentID: Int64, vector: [Float])] {
        try db.read { db in
            try Row.fetchAll(db, sql: "SELECT id, documentID, embedding FROM kb_chunk").compactMap { row in
                let documentID: Int64 = row["documentID"]
                if let documentIDs, !documentIDs.contains(documentID) { return nil }
                return (row["id"], documentID, VectorMath.vector(row["embedding"]))
            }
        }
    }

    /// Keyword matches ranked by BM25 (best first). Any-word match, porter-stemmed.
    public func keywordSearch(_ query: String, limit: Int, documentIDs: Set<Int64>? = nil) throws -> [Int64] {
        guard let pattern = FTS5Pattern(matchingAnyTokenIn: Self.keywords(in: query)) else { return [] }
        return try db.read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT kb_chunk.id AS id, kb_chunk.documentID AS documentID
                FROM kb_chunk_ft JOIN kb_chunk ON kb_chunk.id = kb_chunk_ft.rowid
                WHERE kb_chunk_ft MATCH ? ORDER BY bm25(kb_chunk_ft, 2.0, 1.0) LIMIT ?
                """, arguments: [pattern, limit * 3])
            return rows.compactMap { row -> Int64? in
                if let documentIDs, !documentIDs.contains(row["documentID"]) { return nil }
                return row["id"]
            }.prefix(limit).map { $0 }
        }
    }

    public func chunks(_ ids: [Int64]) throws -> [StoredChunk] {
        guard !ids.isEmpty else { return [] }
        let found = try db.read { db in
            try Row.fetchAll(db, sql: "SELECT id, documentID, idx, heading, text FROM kb_chunk WHERE id IN (\(ids.map { _ in "?" }.joined(separator: ",")))",
                             arguments: StatementArguments(ids))
                .map { StoredChunk(id: $0["id"], documentID: $0["documentID"], index: $0["idx"], heading: $0["heading"], text: $0["text"]) }
        }
        let byID = Dictionary(uniqueKeysWithValues: found.map { ($0.id, $0) })
        return ids.compactMap { byID[$0] }
    }

    // MARK: - Helpers

    /// What gets embedded for a chunk: its heading gives short chunks context.
    public static func embeddingText(heading: String?, text: String) -> String {
        guard let heading, !heading.isEmpty else { return text }
        return "\(heading)\n\(text)"
    }

    private static let stopWords: Set<String> = [
        "the", "and", "for", "you", "your", "that", "this", "with", "have", "are", "was", "but", "not", "what", "how",
        "can", "could", "would", "will", "just", "like", "about", "our", "we", "they", "them", "there", "it's", "its",
        "do", "does", "is", "be", "to", "of", "in", "on", "a", "an", "so", "if", "or", "me", "my", "i", "it", "at",
        "as", "by", "from", "yeah", "okay", "sure", "really", "very", "some", "any", "all", "get", "got", "know",
        "think", "right", "well", "um", "uh", "honestly", "also", "maybe", "one", "much", "lot",
    ]

    /// Content words only, so "what does it cost" matches on "cost" instead of every chunk with "it".
    static func keywords(in text: String) -> String {
        text.lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { $0.count > 2 && !stopWords.contains($0) }
            .joined(separator: " ")
    }

    static func encode(_ tags: [String]) -> String {
        normalizeTags(tags).joined(separator: ",")
    }

    static func decode(_ text: String) -> [String] {
        text.split(separator: ",").map(String.init).filter { !$0.isEmpty }
    }

    public static func normalizeTags(_ tags: [String]) -> [String] {
        var seen = Set<String>()
        return tags
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: " ", with: "-") }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }
}
