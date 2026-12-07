import TacitCore
@testable import TacitHistory
import Foundation
import Testing

@Suite("Call store")
struct CallStoreTests {
    func record(_ title: String, at seconds: TimeInterval, notes: CallRecord.Notes = .pending) -> CallRecord {
        CallRecord(
            title: title, callTypeID: "sales-discovery", callTypeName: "Sales discovery",
            startedAt: Date(timeIntervalSince1970: seconds), durationMs: 90_000, isSimulated: true,
            utterances: [Utterance(speaker: .them, text: "Hello", startMs: 0, endMs: 900)],
            cards: [.init(label: "L", suggestion: "S", origin: "automatic", atMs: 1_000, actedOn: true)],
            stages: ["A", "B"], stagesCovered: ["A"], notes: notes,
            followUpEmail: "Subject: Hi\n\nBody", chat: [ChatMessage(role: .user, text: "Q")],
            usage: TokenUsage(inputTokens: 10, outputTokens: 2)
        )
    }

    @Test func roundTripsWholeRecord() throws {
        let store = try CallStore(path: nil)
        let original = record("First", at: 1_765_000_000.25)
        try store.save(original)
        let loaded = try #require(try store.record(original.id))
        #expect(loaded.title == original.title)
        #expect(loaded.utterances == original.utterances)
        #expect(loaded.cards == original.cards)
        #expect(loaded.chat == original.chat)
        #expect(loaded.usage == original.usage)
        #expect(abs(loaded.startedAt.timeIntervalSince(original.startedAt)) < 1)
        #expect(try store.record(UUID()) == nil)
    }

    @Test func listsNewestFirstWithNotesStateAndContact() throws {
        let store = try CallStore(path: nil)
        try store.save(record("Old", at: 1_000))
        let summary = CallSummary(title: "New title", contact: "Sarah", company: "Smile Dental", overview: "o")
        var newer = record("New", at: 2_000, notes: .ready(summary))
        newer.title = summary.title
        try store.save(newer)
        try store.save(record("Failed", at: 1_500, notes: .failed("No key")))

        let list = try store.list()
        #expect(list.map(\.title) == ["New title", "Failed", "Old"])
        #expect(list.map(\.notesState) == [.ready, .failed, .pending])
        #expect(list[0].contact == "Sarah")
        #expect(list[0].company == "Smile Dental")
        #expect(list[0].isSimulated)
        #expect(list[0].durationMs == 90_000)
    }

    @Test func saveReplacesAndDeleteRemoves() throws {
        let store = try CallStore(path: nil)
        var call = record("Call", at: 1_000)
        try store.save(call)
        #expect(try store.pendingIDs() == [call.id])
        call.notes = .ready(CallSummary(title: "Done", overview: "o"))
        try store.save(call)
        #expect(try store.list().count == 1)
        #expect(try store.pendingIDs().isEmpty)
        #expect(try store.record(call.id)?.notes.summary?.title == "Done")
        try store.delete(call.id)
        #expect(try store.list().isEmpty)
    }

    @Test func persistsToDisk() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "calls-\(UUID().uuidString).sqlite")
        let call = record("Disk", at: 1_000)
        try CallStore(path: url).save(call)
        #expect(try CallStore(path: url).record(call.id)?.title == "Disk")
    }
}

@Suite("Deal memory lookup")
struct RelatedCallsTests {
    func call(contact: String?, company: String?, at seconds: TimeInterval, ready: Bool = true) -> CallRecord {
        CallRecord(
            title: "\(contact ?? "-") \(seconds)", callTypeID: "sales-discovery", callTypeName: "Sales discovery",
            startedAt: Date(timeIntervalSince1970: seconds), durationMs: 60_000, contact: contact, company: company,
            utterances: [], notes: ready ? .ready(CallSummary(title: "t\(seconds)", overview: "o")) : .pending
        )
    }

    @Test func findsSamePersonOrCompanyNewestFirst() throws {
        let store = try CallStore(path: nil)
        let a = call(contact: "Sarah Jones", company: "Smile Dental", at: 1_000)
        let b = call(contact: "Priya", company: "Smile Dental Ltd", at: 3_000)
        let c = call(contact: "Sarah", company: nil, at: 2_000)
        let other = call(contact: "Tom", company: "Acme", at: 4_000)
        let pending = call(contact: "Sarah", company: "Smile Dental", at: 5_000, ready: false)
        for record in [a, b, c, other, pending] { try store.save(record) }

        let related = try store.related(contact: "Sarah", company: "Smile Dental")
        #expect(related.map(\.id) == [b.id, c.id, a.id])
        #expect(try store.related(contact: "Sarah", company: "Smile Dental", excluding: b.id, limit: 1).map(\.id) == [c.id])
        #expect(try store.related(contact: "Nobody", company: nil).isEmpty)
    }

    @Test func contactFallsBackToNotesAndKnownContactsAreDistinct() throws {
        let store = try CallStore(path: nil)
        var fromNotes = call(contact: nil, company: nil, at: 1_000)
        fromNotes.notes = .ready(CallSummary(title: "t", contact: "Dana", company: "Bright", overview: "o"))
        try store.save(fromNotes)
        try store.save(call(contact: "dana", company: "bright", at: 2_000))
        try store.save(call(contact: nil, company: nil, at: 3_000))
        #expect(try store.list().first { $0.id == fromNotes.id }?.contact == "Dana")
        let known = try store.knownContacts()
        #expect(known.count == 1)
        #expect(known.first?.contact == "dana")
    }
}
