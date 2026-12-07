import Foundation

/// A process that currently has an active microphone stream, as Core Audio reports it.
public struct MicUser: Equatable, Sendable {
    public var pid: Int32
    public var bundleID: String?

    public init(pid: Int32, bundleID: String?) {
        self.pid = pid
        self.bundleID = bundleID
    }
}

/// An app that's probably in a meeting because it's using the mic.
public struct MeetingApp: Equatable, Hashable, Sendable {
    public var name: String
    /// Browsers use the mic for many things; the prompt words it more carefully.
    public var isBrowser: Bool

    public init(name: String, isBrowser: Bool) {
        self.name = name
        self.isBrowser = isBrowser
    }
}

public enum MeetingCatalog {
    /// Bundle id prefixes. Helper processes ("com.google.Chrome.helper") match their app's prefix.
    static let entries: [(prefix: String, app: MeetingApp)] = [
        ("us.zoom", MeetingApp(name: "Zoom", isBrowser: false)),
        ("com.microsoft.teams", MeetingApp(name: "Microsoft Teams", isBrowser: false)),
        ("com.tinyspeck.slackmacgap", MeetingApp(name: "Slack", isBrowser: false)),
        ("com.hnc.Discord", MeetingApp(name: "Discord", isBrowser: false)),
        ("com.apple.FaceTime", MeetingApp(name: "FaceTime", isBrowser: false)),
        ("com.apple.avconferenced", MeetingApp(name: "FaceTime", isBrowser: false)),
        ("com.cisco.webexmeetingsapp", MeetingApp(name: "Webex", isBrowser: false)),
        ("Cisco-Systems.Spark", MeetingApp(name: "Webex", isBrowser: false)),
        ("com.google.Chrome", MeetingApp(name: "Chrome", isBrowser: true)),
        ("com.brave.Browser", MeetingApp(name: "Brave", isBrowser: true)),
        ("company.thebrowser.Browser", MeetingApp(name: "Arc", isBrowser: true)),
        ("com.microsoft.edgemac", MeetingApp(name: "Edge", isBrowser: true)),
        ("org.mozilla.firefox", MeetingApp(name: "Firefox", isBrowser: true)),
        ("com.apple.Safari", MeetingApp(name: "Safari", isBrowser: true)),
        // Safari and other WebKit apps capture through WebKit's shared processes.
        ("com.apple.WebKit", MeetingApp(name: "Safari", isBrowser: true)),
    ]

    public static func app(forBundleID bundleID: String?) -> MeetingApp? {
        guard let bundleID else { return nil }
        let lower = bundleID.lowercased()
        return entries.first { entry in
            let prefix = entry.prefix.lowercased()
            return lower.hasPrefix(prefix)
        }?.app
    }

    /// Meeting apps among the mic users, desktop apps first. Our own process is ignored.
    public static func apps(using users: [MicUser], ownPID: Int32) -> [MeetingApp] {
        var seen: [MeetingApp] = []
        for user in users where user.pid != ownPID {
            if let app = app(forBundleID: user.bundleID), !seen.contains(app) { seen.append(app) }
        }
        return seen.sorted { ($0.isBrowser ? 1 : 0, $0.name) < ($1.isBrowser ? 1 : 0, $1.name) }
    }
}

/// Decides when to offer "Meeting detected: start a call?". Feed it one poll at a time.
///
/// - An app must hold the mic for `requiredPolls` polls in a row (skips quick mic checks).
/// - Once offered or dismissed, an app isn't offered again until it lets go of the mic.
/// - Nothing is offered during a call, and apps active when a call ends aren't re-offered.
public struct MeetingWatch: Equatable, Sendable {
    public var requiredPolls: Int
    /// The app currently being offered, if any.
    public private(set) var prompt: MeetingApp?
    private var streaks: [MeetingApp: Int] = [:]
    private var settled: Set<MeetingApp> = []

    public init(requiredPolls: Int = 2) {
        self.requiredPolls = requiredPolls
    }

    /// Returns true when `prompt` changed.
    @discardableResult
    public mutating func update(active: [MeetingApp], callActive: Bool) -> Bool {
        let before = prompt
        let activeSet = Set(active)
        streaks = streaks.filter { activeSet.contains($0.key) }
        settled.formIntersection(activeSet)

        if callActive {
            settled.formUnion(activeSet)
            prompt = nil
            return prompt != before
        }
        for app in active { streaks[app, default: 0] += 1 }
        if let current = prompt, !activeSet.contains(current) { prompt = nil }
        if prompt == nil, let next = active.first(where: { !settled.contains($0) && streaks[$0, default: 0] >= requiredPolls }) {
            prompt = next
            settled.insert(next)
        }
        return prompt != before
    }

    /// "Not now": hide the offer; it comes back only after the app releases the mic.
    public mutating func dismiss() {
        prompt = nil
    }
}
