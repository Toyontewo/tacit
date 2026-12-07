import TacitCore
import Foundation

/// Call types and sample transcripts that ship with the app.
public enum BundledContent {
    public static var callTypeURLs: [URL] {
        urls(in: "CallTypes")
    }

    public static func callTypes() throws -> [CallTypeConfig] {
        try callTypeURLs.map { try CallTypeConfig.decode(Data(contentsOf: $0)) }
    }

    /// Sample fixtures, keyed by the call type id they demo.
    public static var fixtureURLs: [URL] {
        urls(in: "Fixtures")
    }

    public static func fixture(forCallType id: String) throws -> TranscriptFixture? {
        guard let url = fixtureURLs.first(where: { $0.deletingPathExtension().lastPathComponent == id }) else { return nil }
        return try TranscriptFixture.decode(Data(contentsOf: url))
    }

    private static func urls(in folder: String) -> [URL] {
        let dir = Bundle.module.resourceURL!.appending(path: folder, directoryHint: .isDirectory)
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}
