import AppKit
import CoreAudio
import Foundation

/// A process Core Audio knows about (anything that has opened an audio device).
public struct AudioProcessInfo: Hashable, Sendable {
    public var objectID: AudioObjectID
    public var pid: pid_t
    public var bundleID: String?
    public var isRunningInput: Bool
    public var isRunningOutput: Bool
}

/// A user-facing app, with its helper processes folded in (browsers play audio from helpers).
public struct AudioApp: Identifiable, Hashable, Sendable {
    public var bundleID: String
    public var name: String
    public var isPlayingAudio: Bool
    public var isUsingMic: Bool
    public var id: String { bundleID }
}

public enum AudioProcessList {
    public static func processes() -> [AudioProcessInfo] {
        guard let objects = try? AudioObjectID.system.readObjectList(kAudioHardwarePropertyProcessObjectList) else {
            return []
        }
        return objects.map { object in
            AudioProcessInfo(
                objectID: object,
                pid: (try? object.read(kAudioProcessPropertyPID, default: pid_t(-1))) ?? -1,
                bundleID: (try? object.readString(kAudioProcessPropertyBundleID)).flatMap { $0.isEmpty ? nil : $0 },
                isRunningInput: object.readBool(kAudioProcessPropertyIsRunningInput),
                isRunningOutput: object.readBool(kAudioProcessPropertyIsRunningOutput)
            )
        }
    }

    /// Regular apps that have audio processes, sorted with active audio first.
    @MainActor
    public static func apps() -> [AudioApp] {
        let regularApps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier
        }
        let parents = regularApps.compactMap(\.bundleIdentifier)
        var grouped: [String: AudioApp] = [:]

        for process in processes() {
            guard let bundleID = process.bundleID, let parent = parentBundleID(for: bundleID, among: parents) else {
                continue
            }
            let name = regularApps.first { $0.bundleIdentifier == parent }?.localizedName ?? parent
            var app = grouped[parent] ?? AudioApp(bundleID: parent, name: name, isPlayingAudio: false, isUsingMic: false)
            app.isPlayingAudio = app.isPlayingAudio || process.isRunningOutput
            app.isUsingMic = app.isUsingMic || process.isRunningInput
            grouped[parent] = app
        }

        return grouped.values.sorted {
            ($0.isPlayingAudio ? 0 : 1, $0.name) < ($1.isPlayingAudio ? 0 : 1, $1.name)
        }
    }

    /// Maps a helper bundle ID such as `com.google.Chrome.helper` to its app `com.google.Chrome`.
    /// Picks the longest matching parent so nested IDs resolve correctly.
    public static func parentBundleID(for bundleID: String, among parents: [String]) -> String? {
        parents
            .filter { bundleID == $0 || bundleID.hasPrefix($0 + ".") }
            .max { $0.count < $1.count }
    }

    /// Process objects belonging to an app, helpers included.
    public static func processObjects(forApp bundleID: String) -> [AudioObjectID] {
        processes()
            .filter { process in
                guard let id = process.bundleID else { return false }
                return id == bundleID || id.hasPrefix(bundleID + ".")
            }
            .map(\.objectID)
    }
}
