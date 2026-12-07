import Foundation
import Testing
@testable import TacitCore

@Suite("Usage and errors")
struct UsageTests {
    @Test func oldSavedUsageStillDecodes() throws {
        let json = #"{"inputTokens": 120, "outputTokens": 30}"#
        let usage = try JSONDecoder().decode(TokenUsage.self, from: Data(json.utf8))
        #expect(usage.totalTokens == 150)
        #expect(usage.totalCostUSD == 0)
        #expect(usage.sttSeconds == 0)
    }

    @Test func usageAddsCostAndCachedTokens() {
        var usage = TokenUsage(sttSeconds: 120, sttCostUSD: 0.01)
        usage.add(LLMUsage(inputTokens: 10, outputTokens: 5, cachedInputTokens: 4, costUSD: 0.002))
        var llm = LLMUsage.zero
        llm += LLMUsage(inputTokens: 1, outputTokens: 1, costUSD: 0.5)
        usage.add(llm)
        #expect(usage.inputTokens == 11 && usage.cachedInputTokens == 4)
        #expect(abs(usage.totalCostUSD - 0.512) < 0.00001)
    }

    @Test func friendlyErrorsNameNetworkProblems() {
        #expect(FriendlyError.message(URLError(.notConnectedToInternet)) == "No internet connection.")
        #expect(FriendlyError.message(URLError(.timedOut)).contains("didn't answer in time"))
        #expect(FriendlyError.message(LLMError.http(status: 402, message: "")).contains("balance is empty"))
        #expect(FriendlyError.message(LLMError.http(status: 503, message: "")).contains("having problems"))
    }
}
