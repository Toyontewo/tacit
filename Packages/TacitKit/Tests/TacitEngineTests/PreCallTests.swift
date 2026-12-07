import TacitCore
@testable import TacitEngine
import Foundation
import Testing

@Suite("Deal memory")
struct DealMemoryTests {
    @Test(arguments: [
        ("Sarah", nil, "Sarah Jones", nil, true),
        ("sarah jones", nil, "Sarah Jones", nil, true),
        ("Sarah Jones", nil, "Sarah Smith", nil, false),
        ("Tom", nil, "Sarah", nil, false),
        (nil, "Smile Dental Ltd", nil, "smile dental", true),
        ("Sarah", "Smile Dental", "Sarah", "Bright Smiles", false),
        ("Priya", "Smile Dental", "Tom", "Smile Dental", true),
        ("Sarah", "Smile Dental", "Sarah", nil, true),
        (nil, nil, "Sarah", nil, false),
    ] as [(String?, String?, String?, String?, Bool)])
    func matching(_ contact: String?, _ company: String?, _ otherContact: String?, _ otherCompany: String?, _ expected: Bool) {
        #expect(DealMemory.matches(contact: contact, company: company, againstContact: otherContact, company: otherCompany) == expected)
    }

    func call(_ title: String, daysAgo: Double, notes: CallRecord.Notes) -> CallRecord {
        CallRecord(
            title: title, callTypeID: "sales-discovery", callTypeName: "Sales discovery",
            startedAt: Date(timeIntervalSince1970: 1_765_000_000 - daysAgo * 86_400), durationMs: 60_000,
            utterances: [], notes: notes
        )
    }

    @Test func contextIsNewestFirstWithOpenItemsAndSkipsCallsWithoutNotes() throws {
        let older = call("First call", daysAgo: 10, notes: .ready(CallSummary(
            title: "Discovery", overview: "Missing weekend enquiries.", concerns: ["Budget is tight"]
        )))
        let newer = call("Second call", daysAgo: 2, notes: .ready(CallSummary(
            title: "Proposal review", overview: "Walked through the starter package.",
            actionItems: [.init(owner: "Them", task: "Ask partner", due: "Friday")], nextSteps: ["Decision call"]
        )))
        let failed = call("Failed", daysAgo: 1, notes: .failed("x"))
        let text = try #require(DealMemory.context(from: [older, failed, newer]))
        let proposal = try #require(text.range(of: "Proposal review"))
        let discovery = try #require(text.range(of: "Discovery"))
        #expect(proposal.lowerBound < discovery.lowerBound)
        #expect(text.contains("Action items then: Them: Ask partner (Friday)"))
        #expect(text.contains("Concerns raised: Budget is tight"))
        #expect(text.contains("Next steps then: Decision call"))
        #expect(!text.contains("Failed"))
        #expect(DealMemory.context(from: [failed]) == nil)
    }

    @Test func contextIsCapped() {
        let long = (0..<10).map { call("Call \($0)", daysAgo: Double($0), notes: .ready(CallSummary(title: "T\($0)", overview: String(repeating: "word ", count: 100)))) }
        let text = DealMemory.context(from: long, maxCharacters: 1_200) ?? ""
        #expect(text.count <= 1_210)
        #expect(text.contains("T0"))
        #expect(!text.contains("T9"))
    }

    @Test func briefTextCombinesWhoNotesAndMemory() {
        #expect(PreCallBrief.text(contact: " ", company: nil, brief: "\n", memory: nil) == nil)
        let text = PreCallBrief.text(contact: "Sarah", company: "Smile Dental", brief: "Wants weekend cover.", memory: "Last call: budget tight.")
        #expect(text == "Call with: Sarah, Smile Dental\n\nMy notes before the call:\nWants weekend cover.\n\nFrom previous calls with them:\nLast call: budget tight.")
    }

    @Test func postCallPromptsUseBriefAndContact() {
        var record = call("c", daysAgo: 0, notes: .pending)
        record.contact = "Sarah Jones"
        record.company = "Smile Dental"
        record.brief = "Second call. Bring pricing."
        let user = PostCallPrompts.summaryMessages(for: record, config: nil)[1].content
        #expect(user.contains("Call with (from my pre-call brief, use these spellings): Sarah Jones, Smile Dental"))
        #expect(user.contains("Bring pricing."))
        #expect(PostCallPrompts.emailMessages(for: record, senderName: nil)[1].content.hasPrefix("Their name: Sarah Jones"))
    }
}

@Suite("Meeting detection")
struct MeetingDetectionTests {
    let zoom = MeetingApp(name: "Zoom", isBrowser: false)
    let chrome = MeetingApp(name: "Chrome", isBrowser: true)

    @Test func catalogMatchesAppsAndHelpers() {
        #expect(MeetingCatalog.app(forBundleID: "us.zoom.xos")?.name == "Zoom")
        #expect(MeetingCatalog.app(forBundleID: "com.google.Chrome.helper")?.name == "Chrome")
        #expect(MeetingCatalog.app(forBundleID: "com.microsoft.teams2")?.name == "Microsoft Teams")
        #expect(MeetingCatalog.app(forBundleID: "com.tinyspeck.slackmacgap.helper")?.name == "Slack")
        #expect(MeetingCatalog.app(forBundleID: "com.apple.WebKit.GPU")?.isBrowser == true)
        #expect(MeetingCatalog.app(forBundleID: "com.apple.VoiceMemos") == nil)
        #expect(MeetingCatalog.app(forBundleID: nil) == nil)
    }

    @Test func appsIgnoreOwnProcessAndPutDesktopAppsFirst() {
        let users = [
            MicUser(pid: 10, bundleID: "com.google.Chrome.helper"),
            MicUser(pid: 11, bundleID: "us.zoom.xos"),
            MicUser(pid: 12, bundleID: "us.zoom.CptHost"),
            MicUser(pid: 99, bundleID: "com.tinyspeck.slackmacgap"),
        ]
        #expect(MeetingCatalog.apps(using: users, ownPID: 99) == [zoom, chrome])
    }

    @Test func needsTwoPollsThenOffersOnce() {
        var watch = MeetingWatch(requiredPolls: 2)
        let first = watch.update(active: [zoom], callActive: false)
        #expect(!first)
        #expect(watch.prompt == nil)
        let second = watch.update(active: [zoom], callActive: false)
        #expect(second)
        #expect(watch.prompt == zoom)
        let third = watch.update(active: [zoom], callActive: false)
        #expect(!third)
        watch.dismiss()
        watch.update(active: [zoom], callActive: false)
        #expect(watch.prompt == nil, "dismissed stays dismissed while Zoom holds the mic")
    }

    @Test func releasingTheMicResetsAndClearsTheOffer() {
        var watch = MeetingWatch(requiredPolls: 1)
        watch.update(active: [zoom], callActive: false)
        #expect(watch.prompt == zoom)
        watch.update(active: [], callActive: false)
        #expect(watch.prompt == nil)
        watch.update(active: [zoom], callActive: false)
        #expect(watch.prompt == zoom, "a new meeting is offered again")
    }

    @Test func noOfferDuringOrRightAfterACall() {
        var watch = MeetingWatch(requiredPolls: 1)
        watch.update(active: [zoom], callActive: true)
        #expect(watch.prompt == nil)
        watch.update(active: [zoom], callActive: false)
        #expect(watch.prompt == nil, "the meeting we just ran a call for isn't re-offered")
        watch.update(active: [zoom, chrome], callActive: false)
        #expect(watch.prompt == chrome)
    }

    @Test func briefMicBlipIsIgnored() {
        var watch = MeetingWatch(requiredPolls: 2)
        watch.update(active: [chrome], callActive: false)
        watch.update(active: [], callActive: false)
        watch.update(active: [chrome], callActive: false)
        #expect(watch.prompt == nil)
    }
}
