import TacitCore
import Foundation

/// Runs the post-call jobs against an LLM. Stateless; callers save the results.
public struct PostCallGenerator: Sendable {
    public let llm: any LLMClient
    public var tier: LLMTier

    public init(llm: any LLMClient, tier: LLMTier = .strong) {
        self.llm = llm
        self.tier = tier
    }

    /// Notes for a finished call. One retry when the JSON can't be read.
    public func summarize(_ record: CallRecord, config: CallTypeConfig?) async throws -> (CallSummary, LLMUsage?) {
        let request = LLMRequest(
            messages: PostCallPrompts.summaryMessages(for: record, config: config),
            tier: tier, jsonOutput: true, maxTokens: 2_000, temperature: 0.2
        )
        var usage = LLMUsage.zero
        var lastError: Error = CallSummaryParser.ParseError.notJSON
        for _ in 0..<2 {
            let (text, callUsage) = try await llm.complete(request)
            if let callUsage { usage += callUsage }
            do {
                let summary = try CallSummaryParser.parse(text, fallbackTitle: record.title)
                return (summary, usage)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    public func followUpEmail(_ record: CallRecord, senderName: String?) async throws -> (String, LLMUsage?) {
        let request = LLMRequest(
            messages: PostCallPrompts.emailMessages(for: record, senderName: senderName),
            tier: tier, maxTokens: 700, temperature: 0.4
        )
        let (text, usage) = try await llm.complete(request)
        let email = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !email.isEmpty else { throw LLMError.emptyResponse }
        return (email, usage)
    }

    /// Streams the answer to a question about the call.
    public func answer(_ question: String, about record: CallRecord, history: [ChatMessage]) -> AsyncThrowingStream<LLMEvent, Error> {
        llm.stream(LLMRequest(
            messages: PostCallPrompts.chatMessages(for: record, history: history, question: question),
            tier: tier, maxTokens: 700, temperature: 0.3
        ))
    }
}

public extension CallRecord.Card {
    /// The card as stored, timed against the call's start.
    init(_ card: AdviceCard, callStartedAt: Date) {
        self.init(
            id: card.id, label: card.label, quotedLine: card.quotedLine, suggestion: card.suggestion,
            origin: card.origin.rawValue, atMs: max(0, Int(card.createdAt.timeIntervalSince(callStartedAt) * 1000))
        )
    }
}
