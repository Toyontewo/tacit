import AppKit
import TacitAudio
import TacitEngine
import Observation
import OSLog

/// Polls which apps hold the mic and offers to start a call when a meeting app does.
/// Uses Core Audio's process list only: no window titles, no extra permissions.
@MainActor
@Observable
final class MeetingWatcher {
    /// The meeting being offered, if any.
    private(set) var prompt: MeetingApp?

    @ObservationIgnored private var watch = MeetingWatch(requiredPolls: 2)
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private unowned let app: AppModel
    private let log = Logger(subsystem: "xyz.toyontewo.Tacit", category: "meetings")
    static let interval: Duration = .seconds(3)

    init(app: AppModel) {
        self.app = app
        setEnabled(app.detectMeetings)

        #if DEBUG
        // `--args -debugMeetingPrompt Zoom` shows the offer without a real meeting.
        if let name = UserDefaults.standard.string(forKey: "debugMeetingPrompt") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(2))
                self?.prompt = MeetingApp(name: name, isBrowser: false)
            }
        }
        #endif
    }

    func setEnabled(_ enabled: Bool) {
        pollTask?.cancel()
        pollTask = nil
        if !enabled {
            prompt = nil
            return
        }
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                let users = await Task.detached(priority: .utility) { Self.micUsers() }.value
                guard let self else { return }
                self.apply(users)
                try? await Task.sleep(for: Self.interval)
            }
        }
    }

    /// "Not now", or the call was started from the offer.
    func dismiss() {
        watch.dismiss()
        prompt = nil
    }

    private func apply(_ users: [MicUser]) {
        let apps = MeetingCatalog.apps(using: users, ownPID: getpid())
        if watch.update(active: apps, callActive: app.call.isActive) {
            prompt = watch.prompt
            if let prompt { log.info("Meeting detected: \(prompt.name, privacy: .public)") }
        }
    }

    nonisolated static func micUsers() -> [MicUser] {
        AudioProcessList.processes().filter(\.isRunningInput).map { process in
            // Some processes report no bundle id to Core Audio; ask the system instead.
            let bundleID = process.bundleID ?? NSRunningApplication(processIdentifier: process.pid)?.bundleIdentifier
            return MicUser(pid: process.pid, bundleID: bundleID)
        }
    }
}
