import AppKit
import ApplicationServices
import TacitAudio
import AVFoundation
import CoreGraphics
import Observation

enum PermissionKind: String, CaseIterable, Identifiable {
    case microphone
    case systemAudio
    case accessibility
    case screenRecording

    var id: String { rawValue }

    var title: String {
        switch self {
        case .microphone: "Microphone"
        case .systemAudio: "System audio recording"
        case .accessibility: "Accessibility"
        case .screenRecording: "Screen recording"
        }
    }

    var explanation: String {
        switch self {
        case .microphone:
            "Hears your side of the call. Audio is streamed for transcription and never saved."
        case .systemAudio:
            "Hears the other side by tapping the meeting app's audio. macOS asks the first time a call starts."
        case .accessibility:
            "Optional. Reads meeting window and tab titles so the app can spot a call starting."
        case .screenRecording:
            "Optional. Only used by the screen-share test that checks the overlay stays hidden. The screen is never recorded."
        }
    }

    var isRequired: Bool { self == .microphone || self == .systemAudio }

    /// Deep link into the matching System Settings pane.
    var settingsURL: URL {
        let anchor = switch self {
        case .microphone: "Privacy_Microphone"
        case .systemAudio, .screenRecording: "Privacy_ScreenCapture"
        case .accessibility: "Privacy_Accessibility"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)")!
    }
}

enum PermissionStatus: Equatable {
    case granted
    case denied
    case notDetermined
    /// macOS has no public API to read this one; it is asked on first use.
    case askedOnFirstUse

    var label: String {
        switch self {
        case .granted: "Allowed"
        case .denied: "Not allowed"
        case .notDetermined: "Not asked yet"
        case .askedOnFirstUse: "Asked on first call"
        }
    }
}

@MainActor
@Observable
final class PermissionsService {
    private(set) var statuses: [PermissionKind: PermissionStatus] = [:]
    private var activationObserver: NSObjectProtocol?

    init() {
        refresh()
        // Users grant permissions in System Settings, so re-check whenever we come back.
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func status(_ kind: PermissionKind) -> PermissionStatus {
        statuses[kind] ?? .notDetermined
    }

    var requiredGranted: Bool {
        status(.microphone) == .granted
    }

    func refresh() {
        statuses[.microphone] = switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: .granted
        case .denied, .restricted: .denied
        case .notDetermined: .notDetermined
        @unknown default: .notDetermined
        }
        statuses[.systemAudio] = .askedOnFirstUse
        statuses[.accessibility] = AXIsProcessTrusted() ? .granted : .notDetermined
        statuses[.screenRecording] = CGPreflightScreenCaptureAccess() ? .granted : .notDetermined
    }

    func request(_ kind: PermissionKind) async {
        switch kind {
        case .microphone:
            if status(.microphone) == .denied {
                openSettings(for: kind)
            } else {
                _ = await AVCaptureDevice.requestAccess(for: .audio)
            }
        case .systemAudio:
            // macOS only prompts when a tap actually starts, so run a one-second capture.
            let tap = SystemAudioTap(source: .allSystemAudio)
            do {
                try tap.start { _, _ in }
                try? await Task.sleep(for: .seconds(1))
                tap.stop()
            } catch {
                openSettings(for: kind)
            }
        case .accessibility:
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            if !AXIsProcessTrustedWithOptions(options) { openSettings(for: kind) }
        case .screenRecording:
            if !CGRequestScreenCaptureAccess() { openSettings(for: kind) }
        }
        refresh()
    }

    func openSettings(for kind: PermissionKind) {
        NSWorkspace.shared.open(kind.settingsURL)
    }
}
