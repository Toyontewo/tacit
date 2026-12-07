import TacitCore
import Foundation

public enum KeyValidationResult: Equatable, Sendable {
    case valid
    case invalid(String)
    case failed(String)
}

/// Checks an API key with the cheapest authenticated call each provider offers.
/// None of these calls is billed.
public struct KeyValidator: Sendable {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public static func request(for provider: ProviderKey, key: String) -> URLRequest {
        var request: URLRequest
        switch provider {
        case .assemblyAI:
            // Mints a 60 s streaming token: proves the key works without opening a session.
            request = URLRequest(url: URL(string: "https://token.assemblyai.com/v1/token")!)
            request.httpMethod = "POST"
            request.setValue(key, forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(#"{"product":"streaming","expires_in_seconds":60}"#.utf8)
        case .deepSeek:
            request = URLRequest(url: URL(string: "https://api.deepseek.com/models")!)
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        case .openAI:
            request = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
            request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        case .anthropic:
            request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/models")!)
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        }
        request.timeoutInterval = 15
        return request
    }

    public func validate(_ provider: ProviderKey, key: String) async -> KeyValidationResult {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .invalid("No key entered.") }

        do {
            let (_, response) = try await session.data(for: Self.request(for: provider, key: trimmed))
            guard let http = response as? HTTPURLResponse else { return .failed("No HTTP response.") }
            return Self.interpret(statusCode: http.statusCode)
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    static func interpret(statusCode: Int) -> KeyValidationResult {
        switch statusCode {
        case 200..<300: .valid
        case 401, 403: .invalid("The provider rejected this key (HTTP \(statusCode)).")
        case 402: .invalid("Key is valid but the account has no balance (HTTP 402).")
        case 429: .failed("Rate limited. Try again in a moment.")
        default: .failed("Unexpected response (HTTP \(statusCode)).")
        }
    }
}
