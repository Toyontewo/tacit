import Foundation
import OSLog
import TacitCore

/// The app used to be called Call Copilot (bundle id `xyz.toyontewo.CallCopilot`). On first
/// launch as Tacit this carries over settings, the data folder and the API keys.
/// Safe to run every launch: each step only acts when there's something old and nothing new.
enum LegacyMigration {
    static let oldBundleID = "xyz.toyontewo.CallCopilot"
    private static let settingsDoneKey = "migratedSettingsFromCallCopilot"
    private static let log = Logger(subsystem: "xyz.toyontewo.Tacit", category: "migration")

    static func run() {
        moveSettings()
        moveDataFolder()
        moveKeys()
    }

    /// Copies the old preferences (onboarding done, call type, shortcuts, window frames).
    private static func moveSettings() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: settingsDoneKey) else { return }
        if let old = defaults.persistentDomain(forName: oldBundleID) {
            var copied = 0
            for (key, value) in old where defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
                copied += 1
            }
            log.notice("Copied \(copied) settings from Call Copilot")
        }
        defaults.set(true, forKey: settingsDoneKey)
    }

    /// Application Support/CallCopilot -> Application Support/Tacit, and the knowledge
    /// database file copilot.sqlite -> knowledge.sqlite.
    private static func moveDataFolder() {
        let fm = FileManager.default
        guard let paths = try? AppPaths.standard() else { return }
        let old = paths.root.deletingLastPathComponent().appending(path: "CallCopilot", directoryHint: .isDirectory)
        guard fm.fileExists(atPath: old.path(percentEncoded: false)) else { return }

        let newRoot = paths.root.path(percentEncoded: false)
        // AppPaths.standard() creates nothing below Application Support, but be safe if an
        // empty Tacit folder exists already.
        if fm.fileExists(atPath: newRoot), (try? fm.contentsOfDirectory(atPath: newRoot))?.isEmpty == true {
            try? fm.removeItem(atPath: newRoot)
        }
        guard !fm.fileExists(atPath: newRoot) else {
            log.error("Both CallCopilot and Tacit data folders exist; leaving the old one alone")
            return
        }
        do {
            try fm.moveItem(at: old, to: paths.root)
            for suffix in ["", "-wal", "-shm"] {
                let from = paths.root.appending(path: "copilot.sqlite" + suffix)
                let to = paths.root.appending(path: paths.database.lastPathComponent + suffix)
                if fm.fileExists(atPath: from.path(percentEncoded: false)) { try fm.moveItem(at: from, to: to) }
            }
            log.notice("Moved data folder from CallCopilot to Tacit")
        } catch {
            log.error("Data folder move failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Re-saves API keys under Tacit's Keychain service. Reading the old item can show the
    /// one-time "wants to use your confidential information" prompt; if it's denied the key
    /// stays where it was and the next launch tries again.
    private static func moveKeys() {
        let old = KeychainSecretStore(service: oldBundleID + ".apikeys")
        let new = KeychainSecretStore()
        for key in ProviderKey.allCases where old.contains(key) {
            do {
                if !new.contains(key), let value = try old.read(key), !value.isEmpty {
                    try new.write(value, for: key)
                }
                try old.delete(key)
                log.notice("Moved \(key.rawValue, privacy: .public) key to Tacit")
            } catch {
                log.error("Couldn't move \(key.rawValue, privacy: .public) key: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
