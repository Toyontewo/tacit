import TacitCore
import TacitEngine
import TacitProviders
import Foundation
import Testing

/// Notes, follow-up email and one question for each bundled sample, against real DeepSeek.
///
///     TACIT_LIVE_TESTS=1 swift test --filter PostCallLiveTests
@Suite("Post-call live", .enabled(if: ProcessInfo.processInfo.environment["TACIT_LIVE_TESTS"] == "1"))
struct PostCallLiveTests {
    @Test(.timeLimit(.minutes(5)))
    func samplesGetNotesEmailAndAnswers() async throws {
        let key = try #require(try KeychainSecretStore().read(.deepSeek), "Save a DeepSeek key in Settings first.")
        let generator = PostCallGenerator(llm: DeepSeekClient(apiKey: key))
        let questions = [
            "sales-discovery": "What booking system do they use, and what did they say about budget?",
            "client-onboarding": "Who needs to give us access to what?",
            "technical-dev-call": "What constraints did they mention?",
        ]

        for config in try BundledContent.callTypes() {
            let fixture = try #require(try BundledContent.fixture(forCallType: config.id))
            var record = CallRecord(
                title: config.name, callTypeID: config.id, callTypeName: config.name, startedAt: .now,
                durationMs: fixture.utterances.last?.endMs ?? 0, utterances: fixture.utterances,
                stages: config.stageNames, stagesCovered: Array(config.stageNames.prefix(2))
            )

            let start = ContinuousClock.now
            let (summary, usage) = try await generator.summarize(record, config: config)
            print("\n=== \(config.name): notes in \(ContinuousClock.now - start), tokens \(usage?.inputTokens ?? 0)/\(usage?.outputTokens ?? 0)")
            print("Title: \(summary.title) | contact: \(summary.contact ?? "-") | company: \(summary.company ?? "-")")
            print("Overview: \(summary.overview)")
            for item in summary.actionItems { print("  [ ] \(item.owner): \(item.task)\(item.due.map { " (\($0))" } ?? "")") }
            for step in summary.nextSteps { print("  → \(step)") }
            for concern in summary.concerns { print("  ! \(concern)") }
            for section in summary.sections { print("  § \(section.title): \(section.items.count) items, e.g. \(section.items.first ?? "")") }
            #expect(!summary.overview.isEmpty)
            #expect(!summary.title.isEmpty)
            if config.postCall.contains("technical_spec") { #expect(summary.sections.contains { $0.title.lowercased().contains("spec") }) }
            if config.postCall.contains("onboarding_checklist") { #expect(summary.sections.contains { $0.title.lowercased().contains("onboarding") }) }
            record.notes = .ready(summary)

            let (email, _) = try await generator.followUpEmail(record, senderName: "Toyo")
            print("--- email\n\(email)\n---")
            #expect(PostCallPrompts.splitEmail(email).subject != nil)
            #expect(!email.contains("—"), "no em dashes")

            let question = questions[config.id] ?? "What happened?"
            var answer = ""
            for try await event in generator.answer(question, about: record, history: []) {
                if case .text(let chunk) = event { answer += chunk }
            }
            print("Q: \(question)\nA: \(answer)")
            #expect(!answer.isEmpty)
        }
    }
}
