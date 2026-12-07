import AppKit
import KeyboardShortcuts
import Observation
import SwiftUI
import TacitCore

/// Owns the three overlay panels (pill, card column, progress rail), places them on the
/// screen under the mouse, and connects their buttons and hotkeys to the app.
@MainActor
final class OverlayController {
    let overlay = OverlayModel()
    private unowned let app: AppModel
    private(set) var isPreview = false

    private lazy var pill = HostedPanel(anchor: .top(x: 0, y: 0)) { PillView(overlay: overlay) }
    private lazy var column = HostedPanel(acceptsKey: true, anchor: .top(x: 0, y: 0)) {
        CardColumnView(overlay: overlay)
    }
    private lazy var rail = HostedPanel(anchor: .right(x: 0, midY: 0)) { ProgressRailView(overlay: overlay) }
    private lazy var meetingPanel = HostedPanel(anchor: .top(x: 0, y: 0)) { MeetingPromptHost(app: app) }

    init(app: AppModel) {
        self.app = app
        wireActions()
        registerHotkeys()
        observeCall()
        observeConnection()
        observeProgressToggle()
        observeMeetingPrompt()

        #if DEBUG
        // `open Tacit.app --args -debugPreviewOverlay YES` shows the overlay with a sample card.
        if UserDefaults.standard.bool(forKey: "debugPreviewOverlay") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                self?.show(preview: true)
                self?.overlay.present(PreviewContent.nextCard(), thinkingFor: .zero)
            }
        }
        // `--args -debugSimulate sales-discovery` replays that call type's sample at 2x speed.
        if let callType = UserDefaults.standard.string(forKey: "debugSimulate") {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                guard let app = self?.app else { return }
                app.selectedCallTypeID = callType
                app.simulateSample(speed: 2)
            }
        }
        #endif
    }

    // MARK: - Showing

    func show(preview: Bool) {
        isPreview = preview
        overlay.reset(stages: app.currentCallType?.stageNames ?? [])
        if let engine = app.advice.engine, !preview { overlay.progress = engine.progress }
        overlay.modeBadge = !preview && app.call.isSimulating ? "SIMULATION" : nil
        overlay.showsShareBadge = app.showShareBadge
        #if DEBUG
        // `--args -debugPreviewOverlay YES -debugConnectionBadge reconnecting|offline` for screenshots.
        if preview, let kind = UserDefaults.standard.string(forKey: "debugConnectionBadge") {
            overlay.connection = kind == "offline"
                ? .init(text: "OFFLINE", detail: "No internet.", isError: true)
                : .init(text: "RECONNECTING", detail: "Them transcription dropped.", isError: false)
        }
        #endif
        layout()
        applySharing()
        overlay.isShown = true
        pill.show()
        column.show()
        if overlay.showsProgress { rail.show() }
        KeyboardShortcuts.enable(.assistNow, .focusAsk)

        if app.autoShareCheck, !overlay.shareCheck.isConfirmedHidden || preview {
            Task { await runShareCheck() }
        }
    }

    func hide() {
        overlay.isShown = false
        overlay.dismissCard()
        pill.hide()
        column.hide()
        rail.hide()
        KeyboardShortcuts.disable(.assistNow, .focusAsk)
        isPreview = false
    }

    /// Hotkey and menu toggle. During a call this only hides the panels; the call keeps running.
    func toggle() {
        if overlay.isShown {
            hide()
        } else if app.call.phase == .live {
            show(preview: false)
        } else {
            show(preview: true)
        }
    }

    func applySharing() {
        for panel in [pill.panel, column.panel, rail.panel] {
            panel.applySharing(hidden: app.hideFromSharing)
        }
        overlay.shareCheck = .notRun
    }

    func runShareCheck() async {
        overlay.shareCheck = .running
        overlay.shareCheck = await ShareExclusionChecker.run(hideFromSharing: app.hideFromSharing)
    }

    // MARK: - Layout

    private func layout() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens[0]
        // The panel's top 18 pt is transparent shadow padding, so the visible pill lands 6 pt
        // below the menu bar.
        let top = screen.visibleFrame.maxY + 12
        pill.anchor = .top(x: screen.frame.midX, y: top)
        // Pill bar ends 18 (shadow padding) + 44 pt below `top`. The card starts 8 pt lower,
        // and its panel begins 18 pt above the card's visible edge.
        column.anchor = .top(x: screen.frame.midX, y: top - 18 - 44 - 8 + 18)
        rail.anchor = .right(x: screen.visibleFrame.maxX - 2, midY: screen.visibleFrame.midY)
        meetingPanel.anchor = .top(x: screen.frame.midX, y: top)
    }

    // MARK: - Wiring

    private func wireActions() {
        overlay.onStop = { [unowned self] in
            if isPreview {
                hide()
            } else {
                Task { await app.call.stop() }
            }
        }
        overlay.onAssist = { [unowned self] in
            if app.call.isActive { app.advice.assist() } else { overlay.present(PreviewContent.nextCard()) }
        }
        overlay.onAsk = { [unowned self] question in
            if app.call.isActive { app.advice.ask(question) } else { overlay.present(PreviewContent.answer(to: question)) }
        }
        overlay.onToggleStage = { [unowned self] index in
            if app.advice.isRunning { app.advice.toggleStage(index) } else { overlay.progress.toggle(index) }
        }
        overlay.onMenuAction = { [unowned self] action in
            switch action {
            case .openMain: app.openWindow(WindowID.main)
            case .openTranscript: app.openWindow(WindowID.transcript)
            case .openSettings: app.openSettings()
            case .hideOverlay: hide()
            case .runShareCheck: Task { await runShareCheck() }
            }
        }
    }

    private func registerHotkeys() {
        KeyboardShortcuts.onKeyUp(for: .assistNow) { [unowned self] in
            guard overlay.isShown else { return }
            // Sends the typed question if there is one, otherwise asks for advice now.
            overlay.submitAsk()
        }
        KeyboardShortcuts.onKeyUp(for: .focusAsk) { [unowned self] in
            guard overlay.isShown else { return }
            column.panel.makeKey()
            overlay.focusAskRequest += 1
        }
        KeyboardShortcuts.onKeyUp(for: .toggleOverlay) { [unowned self] in toggle() }
        KeyboardShortcuts.onKeyUp(for: .startStopCall) { [unowned self] in
            Task {
                if app.call.isActive { await app.call.stop() } else { await app.startCall() }
            }
        }
        KeyboardShortcuts.disable(.assistNow, .focusAsk)
    }

    /// Show the overlay when a call goes live; hide it when the call ends.
    private func observeCall() {
        withObservationTracking {
            _ = app.call.phase
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.callPhaseChanged() }
        }
    }

    private func callPhaseChanged() {
        switch app.call.phase {
        case .live where !overlay.isShown || isPreview: show(preview: false)
        case .idle:
            app.callFinished()
            if !isPreview { hide() }
        default: break
        }
        observeCall()
    }

    /// Pill badge when transcription is reconnecting, failed, or the Mac is offline.
    private func observeConnection() {
        withObservationTracking {
            overlay.connection = Self.connectionBadge(
                phase: app.call.phase, status: app.call.status, online: app.network.isOnline, simulating: app.call.isSimulating
            )
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.observeConnection() }
        }
    }

    static func connectionBadge(
        phase: CallSession.Phase, status: [Speaker: CallSession.StreamStatus], online: Bool, simulating: Bool
    ) -> OverlayModel.ConnectionBadge? {
        guard phase == .live, !simulating else { return nil }
        if !online { return .init(text: "OFFLINE", detail: "No internet. Transcription resumes when you're back online.", isError: true) }
        let sides: [(Speaker, String)] = [(.them, "Them"), (.me, "Your mic")]
        for (speaker, name) in sides {
            if case .error(let message) = status[speaker] {
                return .init(text: "\(name.uppercased()) NOT TRANSCRIBED", detail: message, isError: true)
            }
        }
        for (speaker, name) in sides where status[speaker]?.isRecovering == true {
            return .init(text: "RECONNECTING", detail: "\(name) transcription dropped. Reconnecting; nothing said in the gap is captured.", isError: false)
        }
        return nil
    }

    private func observeMeetingPrompt() {
        withObservationTracking {
            _ = app.meetings.prompt
            _ = app.call.phase
            _ = overlay.isShown
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.meetingPromptChanged() }
        }
    }

    private func meetingPromptChanged() {
        if app.meetings.prompt != nil, !app.call.isActive, !overlay.isShown {
            layout()
            meetingPanel.panel.applySharing(hidden: app.hideFromSharing)
            meetingPanel.show()
        } else {
            meetingPanel.hide()
        }
        observeMeetingPrompt()
    }

    private func observeProgressToggle() {
        withObservationTracking {
            _ = overlay.showsProgress
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in self?.progressToggleChanged() }
        }
    }

    private func progressToggleChanged() {
        if overlay.isShown, overlay.showsProgress { rail.show() } else { rail.hide() }
        observeProgressToggle()
    }
}

/// Shows the meeting offer while there is one; the panel is hidden otherwise.
private struct MeetingPromptHost: View {
    let app: AppModel

    var body: some View {
        if let meeting = app.meetings.prompt {
            MeetingPromptView(app: app, meeting: meeting)
        }
    }
}
