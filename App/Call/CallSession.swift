import TacitAudio
import TacitCore
import TacitEngine
import TacitProviders
import Foundation
import Observation
import OSLog

/// Runs one call: captures both sides, streams each to its own STT session,
/// and assembles the live transcript. Audio is never written anywhere.
@MainActor
@Observable
final class CallSession {
    enum Phase: Equatable { case idle, starting, live, stopping }

    enum StreamStatus: Equatable {
        case off, connecting, live
        /// The stream dropped mid-call and a new one is being opened.
        case reconnecting
        /// Dropped while offline; reconnects when the network is back.
        case waitingForNetwork
        case error(String)

        var label: String {
            switch self {
            case .off: "Off"
            case .connecting: "Connecting…"
            case .live: "Live"
            case .reconnecting: "Reconnecting…"
            case .waitingForNetwork: "Waiting for internet…"
            case .error(let message): message
            }
        }

        var isRecovering: Bool { self == .reconnecting || self == .waitingForNetwork }
    }

    private(set) var phase: Phase = .idle
    private(set) var status: [Speaker: StreamStatus] = [.me: .off, .them: .off]
    private(set) var levels: [Speaker: Float] = [.me: 0, .them: 0]
    private(set) var transcript = TranscriptAssembler()
    private(set) var latency = LatencyTracker()
    private(set) var startedAt: Date?
    private(set) var endedAt: Date?
    private(set) var echoCancellationActive = false
    private(set) var heardThem = false
    private(set) var model: AssemblyAIModel = .universalStreamingEnglish
    /// Set while replaying a transcript instead of capturing audio.
    private(set) var simulationTitle: String?

    /// Called on the main actor for every finalised line, with the transcript so far.
    @ObservationIgnored var onUtterance: ((Utterance, [Utterance]) -> Void)?
    /// Asked before each reconnect attempt; set by the app from its network monitor.
    @ObservationIgnored var isOnline: () -> Bool = { true }
    @ObservationIgnored private var replayTask: Task<Void, Never>?

    @ObservationIgnored private var mic: MicCapture?
    @ObservationIgnored private var tap: SystemAudioTap?
    @ObservationIgnored private var streams: [Speaker: any STTStream] = [:]
    @ObservationIgnored private var offsetSet: Set<Speaker> = []
    @ObservationIgnored private var eventTasks: [Task<Void, Never>] = []
    /// Audio callbacks send through this, so a reconnected stream can replace a dropped one.
    @ObservationIgnored private let router = AudioRouter()
    @ObservationIgnored private var reconnectTasks: [Speaker: Task<Void, Never>] = [:]
    @ObservationIgnored private var apiKey = ""
    @ObservationIgnored private var connectedSince: [Speaker: Date] = [:]
    /// Streaming seconds already closed off (dropped or finished streams), both sides added.
    @ObservationIgnored private var closedSTTSeconds: Double = 0
    private(set) var reconnectCount = 0
    private let log = Logger(subsystem: "xyz.toyontewo.Tacit", category: "call")

    var isActive: Bool { phase != .idle }
    var isSimulating: Bool { simulationTitle != nil }

    var elapsed: TimeInterval {
        guard let startedAt else { return 0 }
        return (endedAt ?? .now).timeIntervalSince(startedAt)
    }

    /// Billed streaming time so far: each side's connected time, added together.
    var sttSeconds: Double {
        guard !isSimulating else { return 0 }
        let end = endedAt ?? .now
        return closedSTTSeconds + connectedSince.values.reduce(0) { $0 + end.timeIntervalSince($1) }
    }

    var estimatedSTTCost: Double {
        sttSeconds / 3600 * model.dollarsPerHour
    }

    func start(apiKey: String, model: AssemblyAIModel, source: SystemAudioSource, echoCancellation: Bool) async {
        guard phase == .idle else { return }
        phase = .starting
        self.model = model
        simulationTitle = nil
        transcript.reset()
        latency.reset()
        offsetSet = []
        heardThem = false
        startedAt = .now
        endedAt = nil
        status = [.me: .connecting, .them: .connecting]
        self.apiKey = apiKey
        closedSTTSeconds = 0
        connectedSince = [:]
        reconnectCount = 0

        // Open both STT sessions first so no speech is lost while connecting.
        let me = AssemblyAIStreamingClient(apiKey: apiKey, model: model)
        let them = AssemblyAIStreamingClient(apiKey: apiKey, model: model)
        async let meStarted: Error? = Self.attempt { try await me.start() }
        async let themStarted: Error? = Self.attempt { try await them.start() }
        let failures = await [Speaker.me: meStarted, .them: themStarted]

        for (speaker, client) in [(Speaker.me, me), (.them, them)] {
            if let error = failures[speaker] ?? nil {
                status[speaker] = .error(FriendlyError.message(error))
            } else {
                attach(client, as: speaker)
            }
        }

        if streams[.me] != nil { startMic(echoCancellation: echoCancellation) }
        if streams[.them] != nil { startSystemAudio(source) }

        if mic == nil && tap == nil {
            log.error("Call could not start: no audio stream running")
            await stop()
            return
        }
        phase = .live
        log.info("Call started (\(model.rawValue, privacy: .public), \(source.label, privacy: .public))")
    }

    /// Replays a saved transcript through the same pipeline as a live call. No audio, no STT cost.
    func simulate(_ fixture: TranscriptFixture, speed: Double) {
        guard phase == .idle else { return }
        transcript.reset()
        latency.reset()
        heardThem = true
        simulationTitle = fixture.title
        startedAt = .now
        endedAt = nil
        status = [.me: .live, .them: .live]
        phase = .live

        let replayer = TranscriptReplayer(fixture: fixture, speed: speed)
        replayTask = Task { [weak self] in
            for await utterance in replayer.play() {
                guard let self, !Task.isCancelled else { return }
                if let added = self.transcript.append(utterance) {
                    self.onUtterance?(added, self.transcript.utterances)
                }
            }
            // Leave a moment for the last advice card before ending.
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            await self?.stop()
        }
        log.info("Simulation started: \(fixture.title, privacy: .public)")
    }

    func stop() async {
        guard phase == .live || phase == .starting else { return }
        phase = .stopping
        replayTask?.cancel()
        replayTask = nil
        for task in reconnectTasks.values { task.cancel() }
        reconnectTasks = [:]
        mic?.stop()
        tap?.stop()
        mic = nil
        tap = nil

        await withTaskGroup(of: Void.self) { group in
            for stream in streams.values { group.addTask { await stream.finish() } }
        }
        for task in eventTasks { await task.value }
        eventTasks = []
        endedAt = .now
        for speaker in Array(connectedSince.keys) { closeBilling(speaker, at: endedAt!) }
        streams = [:]
        router.removeAll()
        levels = [.me: 0, .them: 0]
        for speaker in Speaker.allCases where status[speaker] != nil {
            if case .error = status[speaker] { continue }
            status[speaker] = .off
        }
        transcript.clearPartials()
        phase = .idle
    }

    func fixture(title: String) -> TranscriptFixture {
        TranscriptFixture(title: title, createdAt: startedAt ?? .now, utterances: transcript.utterances)
    }

    // MARK: - Audio

    private func startMic(echoCancellation: Bool) {
        let capture = MicCapture(echoCancellation: echoCancellation)
        let router = router
        do {
            try capture.start { [weak self] pcm, level in
                router.send(pcm, for: .me)
                Task { @MainActor in self?.levels[.me] = level }
            }
            mic = capture
            echoCancellationActive = capture.echoCancellationActive
        } catch {
            status[.me] = .error("Microphone: \(error.localizedDescription)")
        }
    }

    private func startSystemAudio(_ source: SystemAudioSource) {
        let capture = SystemAudioTap(source: source)
        let router = router
        do {
            try capture.start { [weak self] pcm, level in
                router.send(pcm, for: .them)
                Task { @MainActor in
                    self?.levels[.them] = level
                    if level > 0.2 { self?.heardThem = true }
                }
            }
            tap = capture
        } catch {
            status[.them] = .error("System audio: \(error.localizedDescription)")
        }
    }

    // MARK: - Transcription events

    private func attach(_ client: any STTStream, as speaker: Speaker) {
        streams[speaker] = client
        router.set(client, for: speaker)
        connectedSince[speaker] = .now
        offsetSet.remove(speaker)
        listen(to: client, as: speaker)
    }

    private func listen(to stream: any STTStream, as speaker: Speaker) {
        let task = Task { [weak self] in
            var failure: Error?
            do {
                for try await event in stream.events {
                    self?.handle(event, from: speaker, stream: stream)
                }
            } catch {
                failure = error
            }
            self?.streamEnded(stream, as: speaker, error: failure)
        }
        eventTasks.append(task)
    }

    /// A stream's events ended. During a live call that means the connection dropped
    /// (network, server restart, session limit), so open a new one and keep going.
    private func streamEnded(_ stream: any STTStream, as speaker: Speaker, error: Error?) {
        guard phase == .live, let current = streams[speaker], current === stream else {
            if let error, phase != .stopping { status[speaker] = .error(FriendlyError.message(error)) }
            return
        }
        log.error("\(speaker.rawValue, privacy: .public) stream dropped: \(error?.localizedDescription ?? "closed", privacy: .public)")
        streams[speaker] = nil
        router.set(nil, for: speaker)
        closeBilling(speaker, at: .now)
        transcript.clearPartial(for: speaker)
        if let error, !STTReconnect.isRetryable(error) {
            status[speaker] = .error(FriendlyError.message(error))
            return
        }
        reconnect(speaker)
    }

    private func reconnect(_ speaker: Speaker) {
        reconnectTasks[speaker]?.cancel()
        status[speaker] = isOnline() ? .reconnecting : .waitingForNetwork
        let model = model, apiKey = apiKey
        reconnectTasks[speaker] = Task { [weak self] in
            var attempt = 0
            while !Task.isCancelled {
                guard let self, self.phase == .live else { return }
                if !self.isOnline() {
                    self.status[speaker] = .waitingForNetwork
                    try? await Task.sleep(for: .seconds(1))
                    continue
                }
                self.status[speaker] = .reconnecting
                let client = AssemblyAIStreamingClient(apiKey: apiKey, model: model)
                do {
                    try await client.start()
                    guard !Task.isCancelled, self.phase == .live else { await client.finish(); return }
                    self.attach(client, as: speaker)
                    self.reconnectCount += 1
                    self.reconnectTasks[speaker] = nil
                    self.log.notice("\(speaker.rawValue, privacy: .public) stream reconnected after \(attempt + 1) attempt(s)")
                    return
                } catch {
                    if !STTReconnect.isRetryable(error) {
                        self.status[speaker] = .error(FriendlyError.message(error))
                        self.reconnectTasks[speaker] = nil
                        return
                    }
                    try? await Task.sleep(for: STTReconnect.delay(afterAttempt: attempt))
                    attempt += 1
                }
            }
        }
    }

    private func closeBilling(_ speaker: Speaker, at end: Date) {
        guard let since = connectedSince.removeValue(forKey: speaker) else { return }
        closedSTTSeconds += max(0, end.timeIntervalSince(since))
    }

    #if DEBUG
    /// `--args -debugDropSTT 20` closes the Them stream 20 s into a call to exercise reconnecting.
    func debugDrop(_ speaker: Speaker) {
        guard let stream = streams[speaker] else { return }
        log.notice("DEBUG: dropping \(speaker.rawValue, privacy: .public) stream")
        Task { await stream.finish() }
    }
    #endif

    private func handle(_ event: STTEvent, from speaker: Speaker, stream: any STTStream) {
        let now = Date.now
        if !offsetSet.contains(speaker), let first = stream.capturedAt(audioMs: 0), let startedAt {
            transcript.setStreamOffset(Int(first.timeIntervalSince(startedAt) * 1000), for: speaker)
            offsetSet.insert(speaker)
        }

        switch event {
        case .began:
            if case .error = status[speaker] { break }
            status[speaker] = .live
        case .partial(_, let audioEnd?):
            record(audioEnd, at: now, speaker: speaker, kind: .partial, stream: stream)
        case .final(_, _, let audioEnd):
            record(audioEnd, at: now, speaker: speaker, kind: .final, stream: stream)
        case .partial, .terminated:
            break
        }
        if let utterance = transcript.apply(event, from: speaker, at: now) {
            onUtterance?(utterance, transcript.utterances)
        }
    }

    private func record(
        _ audioEndMs: Int, at now: Date, speaker: Speaker, kind: LatencyTracker.Kind, stream: any STTStream
    ) {
        guard let spokenAt = stream.capturedAt(audioMs: audioEndMs) else { return }
        let ms = LatencyTracker.latencyMs(spokenAt: spokenAt, receivedAt: now)
        latency.record(ms, speaker: speaker, kind: kind)
    }

    private static func attempt(_ work: () async throws -> Void) async -> Error? {
        do {
            try await work()
            return nil
        } catch {
            return error
        }
    }
}

/// Sends captured audio to whichever stream currently serves each side. Called from audio
/// threads; while a side is reconnecting its audio is dropped (there's nowhere to send it).
final class AudioRouter: @unchecked Sendable {
    private let lock = NSLock()
    private var streams: [Speaker: any STTStream] = [:]

    func set(_ stream: (any STTStream)?, for speaker: Speaker) {
        lock.withLock { streams[speaker] = stream }
    }

    func removeAll() {
        lock.withLock { streams = [:] }
    }

    func send(_ pcm: Data, for speaker: Speaker) {
        let stream = lock.withLock { streams[speaker] }
        stream?.send(pcm)
    }
}
