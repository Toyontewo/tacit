import Foundation

public enum SecretStoreError: Error, Equatable, LocalizedError {
    case unexpectedStatus(Int32)
    case invalidData

    public var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            let message = SecCopyErrorMessageString(status, nil) as String? ?? "Unknown error"
            return "Keychain error \(status): \(message)"
        case .invalidData:
            return "The stored key could not be read."
        }
    }
}

/// Storage for API keys. Production uses the Keychain; tests and previews use memory.
public protocol SecretStore: Sendable {
    func read(_ key: ProviderKey) throws -> String?
    func write(_ value: String, for key: ProviderKey) throws
    func delete(_ key: ProviderKey) throws
    /// Whether a non-empty key is stored. Stores should answer without reading the secret
    /// when they can, so checking doesn't trigger a Keychain access prompt.
    func contains(_ key: ProviderKey) -> Bool
}

public extension SecretStore {
    func contains(_ key: ProviderKey) -> Bool {
        guard let value = try? read(key) else { return false }
        return !value.isEmpty
    }
}
