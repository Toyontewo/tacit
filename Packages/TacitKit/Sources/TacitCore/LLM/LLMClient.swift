import Foundation

/// Which model class a request needs. Providers map these to concrete model ids.
public enum LLMTier: String, Sendable, Codable {
    /// Low latency, cheap: live advice and trigger checks.
    case fast
    /// Better reasoning: post-call notes, longer answers.
    case strong
}

public struct LLMMessage: Sendable, Equatable {
    public enum Role: String, Sendable { case system, user, assistant }
    public var role: Role
    public var content: String

    public init(_ role: Role, _ content: String) {
        self.role = role
        self.content = content
    }
}

public struct LLMRequest: Sendable, Equatable {
    public var messages: [LLMMessage]
    public var tier: LLMTier
    /// Ask the provider for a guaranteed-JSON response.
    public var jsonOutput: Bool
    public var maxTokens: Int
    public var temperature: Double

    public init(messages: [LLMMessage], tier: LLMTier = .fast, jsonOutput: Bool = false, maxTokens: Int = 400, temperature: Double = 0.4) {
        self.messages = messages
        self.tier = tier
        self.jsonOutput = jsonOutput
        self.maxTokens = maxTokens
        self.temperature = temperature
    }
}

public struct LLMUsage: Sendable, Equatable {
    public var inputTokens: Int
    public var outputTokens: Int
    public var cachedInputTokens: Int
    /// What the provider charges for these tokens, filled in by the client that knows the model.
    public var costUSD: Double

    public init(inputTokens: Int, outputTokens: Int, cachedInputTokens: Int = 0, costUSD: Double = 0) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cachedInputTokens = cachedInputTokens
        self.costUSD = costUSD
    }

    public static let zero = LLMUsage(inputTokens: 0, outputTokens: 0)

    public static func += (lhs: inout LLMUsage, rhs: LLMUsage) {
        lhs.inputTokens += rhs.inputTokens
        lhs.outputTokens += rhs.outputTokens
        lhs.cachedInputTokens += rhs.cachedInputTokens
        lhs.costUSD += rhs.costUSD
    }
}

public enum LLMEvent: Sendable, Equatable {
    case text(String)
    case usage(LLMUsage)
}

public enum LLMError: Error, LocalizedError, Equatable {
    case http(status: Int, message: String)
    case invalidResponse
    case emptyResponse

    public var errorDescription: String? {
        switch self {
        case .http(401, _): "DeepSeek rejected the API key. Check it in Settings → API Keys."
        case .http(402, _): "Your DeepSeek balance is empty. Top up at platform.deepseek.com."
        case .http(429, _): "DeepSeek is rate limiting requests. Try again in a moment."
        case .http(let status, _) where status >= 500: "DeepSeek is having problems right now (HTTP \(status)). Try again shortly."
        case .http(let status, let message): "DeepSeek error \(status): \(message)"
        case .invalidResponse: "DeepSeek sent a response the app couldn't read."
        case .emptyResponse: "DeepSeek returned nothing."
        }
    }
}

/// A chat model that streams text. Provider-specific code lives behind this.
public protocol LLMClient: Sendable {
    func stream(_ request: LLMRequest) -> AsyncThrowingStream<LLMEvent, Error>
}

public extension LLMClient {
    /// Collects a full response.
    func complete(_ request: LLMRequest) async throws -> (text: String, usage: LLMUsage?) {
        var text = ""
        var usage: LLMUsage?
        for try await event in stream(request) {
            switch event {
            case .text(let chunk): text += chunk
            case .usage(let u): usage = u
            }
        }
        return (text, usage)
    }
}

/// One plain sentence for any error shown to the user: network problems get named as such
/// instead of surfacing URLSession codes.
public enum FriendlyError {
    public static func message(_ error: Error) -> String {
        if let url = error as? URLError {
            switch url.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
                return "No internet connection."
            case .timedOut:
                return "The server didn't answer in time. Check your connection and try again."
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return "Couldn't reach the server. Check your connection."
            default:
                break
            }
        }
        return error.localizedDescription
    }
}
