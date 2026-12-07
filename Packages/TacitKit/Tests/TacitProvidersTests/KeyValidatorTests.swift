import TacitCore
@testable import TacitProviders
import Foundation
import Testing

@Suite("Key validator")
struct KeyValidatorTests {
    @Test func assemblyAIUsesRawKeyAndTokenEndpoint() throws {
        let request = KeyValidator.request(for: .assemblyAI, key: "aai-key")
        #expect(request.url?.absoluteString == "https://token.assemblyai.com/v1/token")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "aai-key")
        let body = try #require(request.httpBody)
        let json = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        #expect(json?["product"] as? String == "streaming")
    }

    @Test func bearerProviders() {
        let deepSeek = KeyValidator.request(for: .deepSeek, key: "ds")
        #expect(deepSeek.url?.absoluteString == "https://api.deepseek.com/models")
        #expect(deepSeek.value(forHTTPHeaderField: "Authorization") == "Bearer ds")

        let openAI = KeyValidator.request(for: .openAI, key: "oa")
        #expect(openAI.value(forHTTPHeaderField: "Authorization") == "Bearer oa")
    }

    @Test func anthropicUsesApiKeyHeader() {
        let request = KeyValidator.request(for: .anthropic, key: "ak")
        #expect(request.value(forHTTPHeaderField: "x-api-key") == "ak")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") != nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test(arguments: [
        (200, KeyValidationResult.valid),
        (401, .invalid("The provider rejected this key (HTTP 401).")),
        (402, .invalid("Key is valid but the account has no balance (HTTP 402).")),
        (429, .failed("Rate limited. Try again in a moment.")),
        (500, .failed("Unexpected response (HTTP 500).")),
    ])
    func statusInterpretation(code: Int, expected: KeyValidationResult) {
        #expect(KeyValidator.interpret(statusCode: code) == expected)
    }

    @Test func emptyKeyIsRejectedWithoutNetwork() async {
        let result = await KeyValidator().validate(.deepSeek, key: "   ")
        #expect(result == .invalid("No key entered."))
    }
}
