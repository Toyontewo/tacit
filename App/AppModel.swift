import TacitAudio
import TacitCore
import TacitEngine
import TacitProviders
import Observation
import OSLog
import SwiftUI

/// App-wide state shared by the menu bar, main window and settings.
@MainActor
@Observable
final class AppModel {
    let secrets: SecretStore
    let permissions: PermissionsService
    let paths: AppPaths?
    let call = CallSession()
    let network = NetworkMonitor()
    let callTypes: CallTypeStore
    let knowledge: KnowledgeBase
    @ObservationIgnored private(set) var history: CallHistory!
    @ObservationIgnored private(set) var meetings: MeetingWatcher!

    /// Set up in the New Call window; used by the next call that starts, then cleared.
    var nextCall = PreCallSetup()
    /// The setup the running call started with, saved with it when it ends.
    @ObservationIgnored private var activeSetup = PreCallSetup()
    @ObservationIgnored private(set) var advice: AdviceCoordinator!
    @ObservationIgnored private(set) var overlay: OverlayController!

    /// SwiftUI's window actions, captured from the menu bar label so non-SwiftUI code
    /// (overlay panels, hotkeys) can open windows.
    @ObservationIgnored var openWindowAction: ((String) -> Void)?
    @ObservationIgnored var openSettingsAction: (() -> Void)?

    func openWindow(_ id: String) {
        openWindowAction?(id)
        NSApp.activate()
    }

    func openSettings() {
        openSettingsAction?()
        NSApp.activate()
    }

    /// Which page the main window shows.
    var sidebar: SidebarItem = {
        #if DEBUG
        // `--args -debugSidebar knowledge` opens on that page.
        if let item = UserDefaults.standard.string(forKey: "debugSidebar").flatMap(SidebarItem.init(rawValue:)) { return item }
        #endif
        return .calls
    }()

    /// Offer to start a call when a meeting app starts using the mic.
    var detectMeetings: Bool {
        get { bool("detectMeetings", default: true, \.detectMeetings) }
        set { setBool(newValue, "detectMeetings", \.detectMeetings); meetings?.setEnabled(newValue) }
    }

    /// Used to sign follow-up emails.
    var userName: String {
        get {
            access(keyPath: \.userName)
            return UserDefaults.standard.string(forKey: "userName") ?? ""
        }
        set { withMutation(keyPath: \.userName) { UserDefaults.standard.set(newValue, forKey: "userName") } }
    }

    /// The call type the next call uses. Persisted by id.
    var selectedCallTypeID: String {
        get {
            access(keyPath: \.selectedCallTypeID)
            return UserDefaults.standard.string(forKey: "selectedCallTypeID") ?? "sales-discovery"
        }
        set { withMutation(keyPath: \.selectedCallTypeID) { UserDefaults.standard.set(newValue, forKey: "selectedCallTypeID") } }
    }

    var currentCallType: CallTypeConfig? { callTypes.config(id: selectedCallTypeID) }

    var adviceModel: DeepSeekModel {
        get {
            access(keyPath: \.adviceModel)
            return UserDefaults.standard.string(forKey: "adviceModel").flatMap(DeepSeekModel.init) ?? .flash
        }
        set { withMutation(keyPath: \.adviceModel) { UserDefaults.standard.set(newValue.rawValue, forKey: "adviceModel") } }
    }

    var automaticAdvice: Bool {
        get { bool("automaticAdvice", default: true, \.automaticAdvice) }
        set { setBool(newValue, "automaticAdvice", \.automaticAdvice); advice?.setAutomatic(newValue) }
    }

    /// Which audio counts as "them". Resets to all system audio each launch.
    var audioSource: SystemAudioSource = .allSystemAudio
    var startError: String?

    var echoCancellation: Bool {
        get { access(keyPath: \.echoCancellation); return UserDefaults.standard.object(forKey: "echoCancellation") as? Bool ?? true }
        set { withMutation(keyPath: \.echoCancellation) { UserDefaults.standard.set(newValue, forKey: "echoCancellation") } }
    }

    var hideFromSharing: Bool {
        get { bool("hideFromSharing", default: true, \.hideFromSharing) }
        set { setBool(newValue, "hideFromSharing", \.hideFromSharing); overlay?.applySharing() }
    }

    var autoShareCheck: Bool {
        get { bool("autoShareCheck", default: true, \.autoShareCheck) }
        set { setBool(newValue, "autoShareCheck", \.autoShareCheck) }
    }

    var showShareBadge: Bool {
        get { bool("showShareBadge", default: true, \.showShareBadge) }
        set { setBool(newValue, "showShareBadge", \.showShareBadge); overlay?.overlay.showsShareBadge = newValue }
    }

    private func bool(_ key: String, default value: Bool, _ path: KeyPath<AppModel, Bool>) -> Bool {
        access(keyPath: path)
        return UserDefaults.standard.object(forKey: key) as? Bool ?? value
    }

    private func setBool(_ value: Bool, _ key: String, _ path: KeyPath<AppModel, Bool>) {
        withMutation(keyPath: path) { UserDefaults.standard.set(value, forKey: key) }
    }

    var sttModel: AssemblyAIModel {
        get {
            access(keyPath: \.sttModel)
            return UserDefaults.standard.string(forKey: "sttModel").flatMap(AssemblyAIModel.init) ?? .universalStreamingEnglish
        }
        set { withMutation(keyPath: \.sttModel) { UserDefaults.standard.set(newValue.rawValue, forKey: "sttModel") } }
    }

    @ObservationIgnored
    @AppStorage("hasCompletedOnboarding") var hasCompletedOnboarding = false

    private let log = Logger(subsystem: "xyz.toyontewo.Tacit", category: "app")

    func startCall() async {
        startError = nil
        guard network.isOnline else {
            startError = "You're offline. Tacit needs internet for transcription and advice."
            return
        }
        guard let key = try? secrets.read(.assemblyAI), !key.isEmpty else {
            startError = "Add your AssemblyAI key in Settings first."
            return
        }
        guard let config = currentCallType else {
            startError = "No valid call type. Check Call Types in the main window."
            return
        }
        advice.prepare(config: config, brief: beginSetup())
        await call.start(apiKey: key, model: sttModel, source: audioSource, echoCancellation: echoCancellation)
        #if DEBUG
        let dropAfter = UserDefaults.standard.integer(forKey: "debugDropSTT")
        if dropAfter > 0, call.phase == .live {
            Task { [call] in
                try? await Task.sleep(for: .seconds(dropAfter))
                call.debugDrop(.them)
            }
        }
        #endif
        if call.phase != .live {
            advice.callEnded()
            // Keep the brief for the next attempt.
            nextCall = activeSetup
            activeSetup = PreCallSetup()
        }
    }

    /// Replays a transcript through the advice pipeline as if it were a live call.
    func simulate(_ fixture: TranscriptFixture, speed: Double = 1) {
        startError = nil
        guard !call.isActive else { return }
        guard let config = currentCallType else {
            startError = "No valid call type. Check Call Types in the main window."
            return
        }
        advice.prepare(config: config, brief: beginSetup())
        call.simulate(fixture, speed: speed)
    }

    #if DEBUG
    /// `--args -debugNextCall "Sarah|Smile Dental|brief text"` pre-fills the New Call window.
    func applyDebugNextCall() {
        guard let value = UserDefaults.standard.string(forKey: "debugNextCall") else { return }
        let parts = value.components(separatedBy: "|")
        nextCall = PreCallSetup(contact: parts[safe: 0] ?? "", company: parts[safe: 1] ?? "", brief: parts[safe: 2] ?? "")
    }
    #endif

    /// Moves the New Call setup onto the starting call and builds the advice brief, with notes
    /// from earlier calls with the same person or company.
    private func beginSetup() -> String? {
        let setup = nextCall
        nextCall = PreCallSetup()
        activeSetup = setup
        let memory = history.dealMemory(contact: setup.contactName, company: setup.companyName)
        return PreCallBrief.text(contact: setup.contactName, company: setup.companyName, brief: setup.briefText, memory: memory)
    }

    /// Called once when a call (live or simulated) goes idle: saves it, then opens it in the main
    /// window while the notes are written.
    func callFinished() {
        let engine = advice.engine
        defer { advice.callEnded() }
        guard let startedAt = call.startedAt, startedAt != lastSavedCallStart else { return }
        let lines = call.transcript.utterances
        guard lines.contains(where: { !$0.isLikelyEcho }) else { return }
        lastSavedCallStart = startedAt

        let config = engine?.config ?? currentCallType
        let cards = (engine?.cards ?? []).filter { $0.origin != .preview }.map { CallRecord.Card($0, callStartedAt: startedAt) }
        let stages = engine?.progress.stages ?? config?.stageNames ?? []
        let covered = (engine?.progress.completed ?? []).sorted().compactMap { stages.indices.contains($0) ? stages[$0] : nil }
        var usage = TokenUsage()
        usage.add(engine?.usage)
        usage.sttSeconds = call.sttSeconds
        usage.sttCostUSD = call.estimatedSTTCost
        let name = config?.name ?? "Call"
        let record = CallRecord(
            title: "\(name), \(startedAt.formatted(date: .omitted, time: .shortened))",
            callTypeID: config?.id ?? selectedCallTypeID, callTypeName: name, startedAt: startedAt,
            durationMs: Int(((call.endedAt ?? .now).timeIntervalSince(startedAt)) * 1000),
            isSimulated: call.isSimulating, contact: activeSetup.contactName, company: activeSetup.companyName,
            brief: activeSetup.briefText, utterances: lines,
            cards: AdviceUsageDetector.mark(cards, transcript: lines),
            stages: stages, stagesCovered: covered, usage: usage
        )
        activeSetup = PreCallSetup()
        history.add(record)
        sidebar = .calls
        openWindow(WindowID.main)
    }

    @ObservationIgnored private var lastSavedCallStart: Date?

    /// The bundled sample for the selected call type.
    func simulateSample(speed: Double = 1) {
        do {
            guard let fixture = try BundledContent.fixture(forCallType: selectedCallTypeID) else {
                startError = "There's no sample transcript for this call type. Use Simulate from File instead."
                return
            }
            simulate(fixture, speed: speed)
        } catch {
            startError = "The sample transcript couldn't be read: \(error.localizedDescription)"
        }
    }

    init(secrets: SecretStore = KeychainSecretStore(), permissions: PermissionsService = PermissionsService()) {
        self.secrets = secrets
        self.permissions = permissions
        var paths: AppPaths?
        do {
            let standard = try AppPaths.standard()
            try standard.ensureExists()
            paths = standard
        } catch {
            log.error("Could not create Application Support folders: \(error.localizedDescription, privacy: .public)")
        }
        self.paths = paths
        callTypes = CallTypeStore(folder: paths?.callTypes)
        knowledge = KnowledgeBase(paths: paths)
        history = CallHistory(app: self, paths: paths)
        meetings = MeetingWatcher(app: self)
        #if DEBUG
        applyDebugNextCall()
        #endif
        let network = network
        call.isOnline = { network.isOnline }
        advice = AdviceCoordinator(app: self)
        overlay = OverlayController(app: self)
    }

    var missingRequiredKeys: [ProviderKey] {
        [.assemblyAI, .deepSeek].filter { !secrets.contains($0) }
    }
}

/// Shows a Dock icon while a regular window is open, and hides it again when none are.
@MainActor
enum DockPresence {
    private static var openWindows = 0

    static func windowOpened() {
        openWindows += 1
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    static func windowClosed() {
        openWindows = max(0, openWindows - 1)
        if openWindows == 0 { NSApp.setActivationPolicy(.accessory) }
    }
}

extension View {
    /// Attach to the root view of each regular window.
    func tracksDockPresence() -> some View {
        onAppear { DockPresence.windowOpened() }
            .onDisappear { DockPresence.windowClosed() }
    }
}

extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
