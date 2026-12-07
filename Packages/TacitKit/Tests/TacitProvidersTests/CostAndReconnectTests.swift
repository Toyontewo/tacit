import Foundation
import Testing
import TacitCore
@testable import TacitProviders

@Suite("DeepSeek pricing")
struct DeepSeekPricingTests {
    private func utc(_ string: String) -> Date {
        let f = ISO8601DateFormatter()
        return f.date(from: string)!
    }

    @Test func peakHoursAreWeekdayMornings() {
        #expect(DeepSeekPricing.isPeak(utc("2026-12-07T02:30:00Z")))   // Monday 02:30
        #expect(DeepSeekPricing.isPeak(utc("2026-12-07T09:59:00Z")))
        #expect(!DeepSeekPricing.isPeak(utc("2026-12-07T04:30:00Z")))  // gap between windows
        #expect(!DeepSeekPricing.isPeak(utc("2026-12-07T10:00:00Z")))
        #expect(!DeepSeekPricing.isPeak(utc("2026-12-06T02:30:00Z")))  // Sunday
    }

    @Test func flashCostAtPeakAndOffPeak() {
        let usage = LLMUsage(inputTokens: 1_000_000, outputTokens: 1_000_000, cachedInputTokens: 0)
        let peak = DeepSeekPricing.cost(of: usage, model: .flash, at: utc("2026-12-07T02:00:00Z"))
        let off = DeepSeekPricing.cost(of: usage, model: .flash, at: utc("2026-12-07T12:00:00Z"))
        #expect(abs(peak - 1.50) < 0.0001)
        #expect(abs(off - 0.75) < 0.0001)
    }

    @Test func cachedTokensUseCacheHitRate() {
        let usage = LLMUsage(inputTokens: 1_000_000, outputTokens: 0, cachedInputTokens: 1_000_000)
        let cost = DeepSeekPricing.cost(of: usage, model: .v4Pro, at: utc("2026-12-07T02:00:00Z"))
        #expect(abs(cost - 0.044) < 0.00001)
    }
}

@Suite("STT reconnect")
struct STTReconnectTests {
    @Test func backoffCapsAt15Seconds() {
        let delays = (0..<7).map { STTReconnect.delay(afterAttempt: $0) }
        #expect(delays == [.seconds(1), .seconds(2), .seconds(4), .seconds(8), .seconds(15), .seconds(15), .seconds(15)])
    }

    @Test func accountProblemsAreNotRetried() {
        #expect(!STTReconnect.isRetryable(AssemblyAIError.tokenRequestFailed(401)))
        #expect(!STTReconnect.isRetryable(AssemblyAIError.tokenRequestFailed(402)))
        #expect(STTReconnect.isRetryable(AssemblyAIError.tokenRequestFailed(503)))
        #expect(STTReconnect.isRetryable(AssemblyAIError.closed(code: 1006, reason: "")))
        #expect(STTReconnect.isRetryable(URLError(.notConnectedToInternet)))
    }

    @Test func assemblyAIMessagesNameTheProblem() {
        #expect(AssemblyAIError.tokenRequestFailed(401).localizedDescription.contains("rejected the API key"))
        #expect(AssemblyAIError.tokenRequestFailed(402).localizedDescription.contains("balance is empty"))
    }
}
