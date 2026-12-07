import Foundation

/// Every external service the app can hold an API key for.
/// Keys live only in the Keychain, never in files or UserDefaults.
public enum ProviderKey: String, CaseIterable, Identifiable, Sendable {
    case assemblyAI
    case deepSeek
    case openAI
    case anthropic

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .assemblyAI: "AssemblyAI"
        case .deepSeek: "DeepSeek"
        case .openAI: "OpenAI"
        case .anthropic: "Anthropic"
        }
    }

    public var purpose: String {
        switch self {
        case .assemblyAI: "Live speech-to-text during calls"
        case .deepSeek: "Advice, trigger detection and post-call notes"
        case .openAI: "Optional alternative LLM"
        case .anthropic: "Optional alternative LLM (Claude)"
        }
    }

    /// Where the user creates a key for this provider.
    public var consoleURL: URL {
        switch self {
        case .assemblyAI: URL(string: "https://www.assemblyai.com/dashboard/api-keys")!
        case .deepSeek: URL(string: "https://platform.deepseek.com/api_keys")!
        case .openAI: URL(string: "https://platform.openai.com/api-keys")!
        case .anthropic: URL(string: "https://platform.claude.com/settings/keys")!
        }
    }
}
