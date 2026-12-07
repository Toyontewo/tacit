import TacitCore
@testable import TacitProviders
import Foundation
import Testing

@Suite("DeepSeek client")
struct DeepSeekClientTests {
    @Test func requestBodyDisablesThinkingAndAsksForJSON() throws {
        let client = DeepSeekClient(apiKey: "sk-test")
        let request = try client.urlRequest(for: LLMRequest(
            messages: [LLMMessage(.system, "Answer in JSON."), LLMMessage(.user, "Hi")],
            tier: .fast, jsonOutput: true, maxTokens: 300, temperature: 0.3
        ))
        #expect(request.url == DeepSeekClient.endpoint)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-test")

        let data = try #require(request.httpBody)
        let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(body["model"] as? String == "deepseek-flash")
        #expect(body["stream"] as? Bool == true)
        #expect(body["max_tokens"] as? Int == 300)
        #expect((body["thinking"] as? [String: String])?["type"] == "disabled")
        #expect((body["response_format"] as? [String: String])?["type"] == "json_object")
        let messages = try #require(body["messages"] as? [[String: String]])
        #expect(messages.map { $0["role"] } == ["system", "user"])
    }

    @Test func strongTierUsesStrongModelAndPlainText() throws {
        let client = DeepSeekClient(apiKey: "k", fastModel: .flash, strongModel: .v4Pro)
        let request = try client.urlRequest(for: LLMRequest(messages: [LLMMessage(.user, "x")], tier: .strong))
        let data = try #require(request.httpBody)
        let body = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(body["model"] as? String == "deepseek-v4-pro")
        #expect(body["response_format"] == nil)
    }

    @Test func parsesContentChunk() throws {
        let line = #"data: {"id":"1","object":"chat.completion.chunk","choices":[{"index":0,"delta":{"content":"Hello"},"finish_reason":null}],"usage":null}"#
        #expect(try DeepSeekClient.parse(line: line) == [.text("Hello")])
    }

    @Test func parsesFinalChunkWithUsage() throws {
        let line = #"data: {"choices":[{"index":0,"delta":{"content":""},"finish_reason":"stop"}],"usage":{"prompt_tokens":7,"completion_tokens":11,"total_tokens":18,"prompt_cache_hit_tokens":4,"prompt_cache_miss_tokens":3}}"#
        #expect(try DeepSeekClient.parse(line: line) == [.usage(LLMUsage(inputTokens: 7, outputTokens: 11, cachedInputTokens: 4))])
    }

    @Test func doneEndsAndOtherLinesAreIgnored() throws {
        #expect(try DeepSeekClient.parse(line: "data: [DONE]") == nil)
        #expect(try DeepSeekClient.parse(line: "") == [])
        #expect(try DeepSeekClient.parse(line: ": keep-alive") == [])
        #expect(throws: LLMError.invalidResponse) { try DeepSeekClient.parse(line: "data: {not json") }
    }

    @Test func extractsErrorMessage() {
        #expect(DeepSeekClient.errorMessage(from: #"{"error":{"message":"Insufficient Balance","type":"x"}}"#) == "Insufficient Balance")
        #expect(DeepSeekClient.errorMessage(from: "") == "No details")
    }
}
