import TacitCore
import TacitEngine
import TacitProviders
import Foundation
import Observation
import OSLog

/// Runs one advice engine per call: feeds it finalised lines from the call, forwards its
/// updates to the overlay, and keeps a few stats for the transcript window.
@MainActor
@Observable
final class AdviceCoordinator {
    private(set) var engine: AdviceEngine?
    private(set) var setupError: String?
    private(set) var cardCount = 0
    private(set) var lastFirstTextMs: Int?
    private(set) var medianFirstTextMs: Int?
    private(set) var usage = LLMUsage.zero

    private unowned let app: AppModel
    private let log = Logger(subsystem: "xyz.toyontewo.Tacit", category: "advice")

    init(app: AppModel) {
        self.app = app
        app.call.onUtterance = { [weak self] utterance, transcript in
            self?.engine?.utteranceFinalised(utterance, transcript: transcript)
        }
    }

    var isRunning: Bool { engine != nil }

    /// Creates the engine for a call. Returns false (and sets `setupError`) without a DeepSeek key.
    @discardableResult
    func prepare(config: CallTypeConfig, brief: String? = nil) -> Bool {
        engine?.cancel()
        engine = nil
        cardCount = 0
        lastFirstTextMs = nil
        medianFirstTextMs = nil
        usage = .zero

        guard let key = try? app.secrets.read(.deepSeek), !key.isEmpty else {
            setupError = "Add your DeepSeek key in Settings → API Keys to get advice."
            return false
        }
        setupError = nil
        let llm = DeepSeekClient(apiKey: key, fastModel: app.adviceModel)
        let engine = AdviceEngine(config: config, llm: llm)
        engine.automaticEnabled = app.automaticAdvice
        engine.brief = brief
        engine.onUpdate = { [weak self] update in self?.handle(update) }
        let knowledge = app.knowledge
        let sources = config.knowledgeSources
        engine.knowledgeProvider = { kind, transcript in
            await knowledge.notes(for: kind, transcript: transcript, sources: sources)
        }
        self.engine = engine
        log.notice("Advice ready: \(config.id, privacy: .public), \(self.app.adviceModel.rawValue, privacy: .public), brief \(brief?.count ?? 0) chars, deal memory: \(brief?.contains("From previous calls") == true)")
        return true
    }

    func callEnded() {
        engine?.cancel()
        engine = nil
    }

    func assist() {
        guard let engine else { return showSetupError() }
        engine.assist(transcript: app.call.transcript.utterances)
    }

    func ask(_ question: String) {
        guard let engine else { return showSetupError() }
        engine.ask(question, transcript: app.call.transcript.utterances)
    }

    func toggleStage(_ index: Int) {
        engine?.toggleStage(index)
    }

    func setAutomatic(_ enabled: Bool) {
        engine?.automaticEnabled = enabled
    }

    private func handle(_ update: AdviceUpdate) {
        app.overlay.overlay.apply(update)
        guard let engine else { return }
        if case .complete = update { cardCount = engine.cards.count }
        lastFirstTextMs = engine.firstTextLatenciesMs.last
        medianFirstTextMs = engine.medianFirstTextMs
        usage = engine.usage
    }

    private func showSetupError() {
        app.overlay.overlay.apply(.failed(
            id: UUID(), message: setupError ?? "Start a call (or a simulation) to get advice."
        ))
    }
}
