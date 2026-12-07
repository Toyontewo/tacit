import Foundation
import Synchronization

/// Non-persistent store for tests and SwiftUI previews.
public final class InMemorySecretStore: SecretStore {
    private let values: Mutex<[ProviderKey: String]>

    public init(_ initial: [ProviderKey: String] = [:]) {
        values = Mutex(initial)
    }

    public func read(_ key: ProviderKey) throws -> String? {
        values.withLock { $0[key] }
    }

    public func write(_ value: String, for key: ProviderKey) throws {
        values.withLock { $0[key] = value }
    }

    public func delete(_ key: ProviderKey) throws {
        _ = values.withLock { $0.removeValue(forKey: key) }
    }
}
