import TacitCore
import TacitEngine
import Foundation
import Observation
import OSLog

/// Call-type configs as JSON files in Application Support/Tacit/CallTypes.
/// The bundled defaults are copied there the first time, then the files are the source of truth.
@MainActor
@Observable
final class CallTypeStore {
    struct Entry: Identifiable, Equatable {
        let url: URL
        var config: CallTypeConfig?
        var error: String?
        var id: String { config?.id ?? url.lastPathComponent }
        var name: String { config?.name ?? url.deletingPathExtension().lastPathComponent }
    }

    private(set) var entries: [Entry] = []
    let folder: URL?
    private let log = Logger(subsystem: "xyz.toyontewo.Tacit", category: "calltypes")

    init(folder: URL?) {
        self.folder = folder
        seedIfEmpty()
        reload()
    }

    var configs: [CallTypeConfig] { entries.compactMap(\.config) }

    func config(id: String) -> CallTypeConfig? {
        configs.first { $0.id == id } ?? configs.first
    }

    func reload() {
        guard let folder else {
            entries = (try? BundledContent.callTypes())?.map { Entry(url: URL(filePath: "/\($0.id).json"), config: $0) } ?? []
            return
        }
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        entries = files.map { url in
            do {
                return Entry(url: url, config: try CallTypeConfig.decode(Data(contentsOf: url)))
            } catch {
                return Entry(url: url, error: Self.describe(error))
            }
        }
    }

    /// Validates and writes edited JSON. Returns an error message instead of saving if invalid.
    func save(_ text: String, to url: URL) -> String? {
        do {
            let config = try CallTypeConfig.decode(Data(text.utf8))
            if let clash = entries.first(where: { $0.config?.id == config.id && $0.url != url }) {
                return "Another file (\(clash.url.lastPathComponent)) already uses the id \"\(config.id)\"."
            }
            try Data(text.utf8).write(to: url, options: .atomic)
            reload()
            return nil
        } catch {
            return Self.describe(error)
        }
    }

    /// Writes any bundled defaults that are missing, and overwrites the ones that exist.
    func restoreDefaults() {
        guard let folder else { return }
        for source in BundledContent.callTypeURLs {
            let target = folder.appending(path: source.lastPathComponent)
            try? FileManager.default.removeItem(at: target)
            try? FileManager.default.copyItem(at: source, to: target)
        }
        reload()
    }

    /// New file based on an existing config, with a fresh id.
    func duplicate(_ config: CallTypeConfig) -> URL? {
        guard let folder else { return nil }
        var copy = config
        var n = 2
        while configs.contains(where: { $0.id == "\(config.id)-\(n)" }) { n += 1 }
        copy.id = "\(config.id)-\(n)"
        copy.name = "\(config.name) (copy)"
        let url = folder.appending(path: "\(copy.id).json")
        do {
            try copy.encoded().write(to: url, options: .atomic)
            reload()
            return url
        } catch {
            log.error("Duplicate failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    func delete(_ url: URL) {
        try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
        reload()
    }

    private func seedIfEmpty() {
        guard let folder else { return }
        let existing = (try? FileManager.default.contentsOfDirectory(atPath: folder.path(percentEncoded: false))) ?? []
        guard !existing.contains(where: { $0.hasSuffix(".json") }) else { return }
        for source in BundledContent.callTypeURLs {
            try? FileManager.default.copyItem(at: source, to: folder.appending(path: source.lastPathComponent))
        }
        log.info("Seeded default call types")
    }

    static func describe(_ error: Error) -> String {
        switch error {
        case let error as CallTypeConfig.ValidationError:
            return error.message
        case DecodingError.keyNotFound(let key, let context):
            return "Missing \"\(key.stringValue.snakeCased)\"\(path(context))."
        case DecodingError.typeMismatch(_, let context), DecodingError.valueNotFound(_, let context):
            return "Wrong type\(path(context)): \(context.debugDescription)"
        case DecodingError.dataCorrupted(let context):
            let underlying = (context.underlyingError as NSError?)?.userInfo[NSDebugDescriptionErrorKey] as? String
            return "Not valid JSON: \(underlying ?? context.debugDescription)"
        default:
            return error.localizedDescription
        }
    }

    private static func path(_ context: DecodingError.Context) -> String {
        let keys = context.codingPath.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue.snakeCased }
        return keys.isEmpty ? "" : " at \(keys.joined(separator: "."))"
    }
}

private extension String {
    var snakeCased: String {
        unicodeScalars.reduce(into: "") { result, scalar in
            if CharacterSet.uppercaseLetters.contains(scalar) {
                result += "_" + String(scalar).lowercased()
            } else {
                result.unicodeScalars.append(scalar)
            }
        }
    }
}
