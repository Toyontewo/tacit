import Foundation

/// Local folders the app owns. Everything lives under Application Support.
public struct AppPaths: Sendable {
    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    /// ~/Library/Application Support/Tacit
    public static func standard() throws -> AppPaths {
        let base = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        return AppPaths(root: base.appending(path: "Tacit", directoryHint: .isDirectory))
    }

    public var callTypes: URL { root.appending(path: "CallTypes", directoryHint: .isDirectory) }
    public var knowledge: URL { root.appending(path: "Knowledge", directoryHint: .isDirectory) }
    public var logs: URL { root.appending(path: "Logs", directoryHint: .isDirectory) }
    public var database: URL { root.appending(path: "knowledge.sqlite") }
    public var callsDatabase: URL { root.appending(path: "calls.sqlite") }

    /// Creates every folder that does not exist yet.
    public func ensureExists() throws {
        for dir in [root, callTypes, knowledge, logs] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }
}
