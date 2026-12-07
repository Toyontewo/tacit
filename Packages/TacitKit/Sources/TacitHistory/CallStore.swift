import TacitCore
import TacitEngine
import Foundation
import GRDB

/// One row in the call list: enough to show it without decoding the transcript.
public struct CallListItem: Identifiable, Equatable, Sendable {
    public enum NotesState: String, Sendable { case pending, ready, failed }

    public var id: UUID
    public var title: String
    public var callTypeName: String
    public var startedAt: Date
    public var durationMs: Int
    public var isSimulated: Bool
    public var notesState: NotesState
    public var contact: String?
    public var company: String?
}

/// Saved calls in their own SQLite file (`calls.sqlite`). Each call is stored whole as JSON,
/// with the columns the list and search need pulled out beside it.
public final class CallStore: Sendable {
    let db: DatabaseQueue

    /// Pass nil for an in-memory database (tests).
    public init(path: URL?) throws {
        db = try path.map { try DatabaseQueue(path: $0.path(percentEncoded: false)) } ?? DatabaseQueue()
        try Self.migrator.migrate(db)
    }

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("calls-v1") { db in
            try db.create(table: "call") { t in
                t.primaryKey("id", .text)
                t.column("title", .text).notNull()
                t.column("callTypeID", .text).notNull()
                t.column("callTypeName", .text).notNull()
                t.column("startedAt", .datetime).notNull().indexed()
                t.column("durationMs", .integer).notNull()
                t.column("isSimulated", .boolean).notNull()
                t.column("notesState", .text).notNull()
                t.column("contact", .text)
                t.column("company", .text)
                t.column("record", .blob).notNull()
            }
        }
        return migrator
    }

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()

    /// Inserts or replaces the call.
    public func save(_ record: CallRecord) throws {
        let data = try Self.encoder.encode(record)
        let state: CallListItem.NotesState = switch record.notes {
        case .pending: .pending
        case .ready: .ready
        case .failed: .failed
        }
        try db.write { db in
            try db.execute(
                sql: """
                INSERT OR REPLACE INTO call
                (id, title, callTypeID, callTypeName, startedAt, durationMs, isSimulated, notesState, contact, company, record)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    record.id.uuidString, record.title, record.callTypeID, record.callTypeName, record.startedAt,
                    record.durationMs, record.isSimulated, state.rawValue, record.contactName, record.companyName, data,
                ]
            )
        }
    }

    public func record(_ id: UUID) throws -> CallRecord? {
        let data = try db.read { db in
            try Data.fetchOne(db, sql: "SELECT record FROM call WHERE id = ?", arguments: [id.uuidString])
        }
        return try data.map { try Self.decoder.decode(CallRecord.self, from: $0) }
    }

    /// Newest first.
    public func list() throws -> [CallListItem] {
        try db.read { db in
            try Row.fetchAll(db, sql: """
                SELECT id, title, callTypeName, startedAt, durationMs, isSimulated, notesState, contact, company
                FROM call ORDER BY startedAt DESC
                """).compactMap { row in
                guard let id = UUID(uuidString: row["id"]) else { return nil }
                return CallListItem(
                    id: id, title: row["title"], callTypeName: row["callTypeName"], startedAt: row["startedAt"],
                    durationMs: row["durationMs"], isSimulated: row["isSimulated"],
                    notesState: CallListItem.NotesState(rawValue: row["notesState"]) ?? .pending,
                    contact: row["contact"], company: row["company"]
                )
            }
        }
    }

    public func delete(_ id: UUID) throws {
        _ = try db.write { db in
            try db.execute(sql: "DELETE FROM call WHERE id = ?", arguments: [id.uuidString])
        }
    }

    /// Earlier calls with the same person or company that have notes, newest first.
    public func related(contact: String?, company: String?, excluding id: UUID? = nil, limit: Int = 3) throws -> [CallRecord] {
        let ids = try list()
            .filter { $0.id != id && $0.notesState == .ready }
            .filter { DealMemory.matches(contact: contact, company: company, againstContact: $0.contact, company: $0.company) }
            .prefix(limit)
            .map(\.id)
        return try ids.compactMap { try record($0) }
    }

    /// People and companies from past calls, most recent first, for suggestions.
    public func knownContacts() throws -> [(contact: String?, company: String?)] {
        var seen = Set<String>()
        return try list().compactMap { item in
            guard item.contact != nil || item.company != nil else { return nil }
            let key = "\(item.contact?.lowercased() ?? "")|\(item.company?.lowercased() ?? "")"
            guard seen.insert(key).inserted else { return nil }
            return (item.contact, item.company)
        }
    }

    /// Calls left with notes pending (the app quit while summarizing).
    public func pendingIDs() throws -> [UUID] {
        try db.read { db in
            try String.fetchAll(db, sql: "SELECT id FROM call WHERE notesState = 'pending'").compactMap(UUID.init(uuidString:))
        }
    }
}
