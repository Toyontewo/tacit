import TacitCore
import TacitEngine
import TacitHistory
import TacitProviders
import Foundation
import Observation
import OSLog

/// Saved calls and the post-call jobs on them: notes, follow-up email, questions.
@MainActor
@Observable
final class CallHistory {
    private(set) var items: [CallListItem] = []
    private(set) var selected: CallRecord?
    private(set) var summarizing: Set<UUID> = []
    private(set) var writingEmail: Set<UUID> = []
    /// The call whose question is being answered, and the answer so far.
    private(set) var answering: UUID?
    private(set) var streamingAnswer = ""
    /// Last failure from an email or question, shown inline.
    private(set) var actionError: String?
    private(set) var unavailableReason: String?

    var selectedID: UUID? {
        didSet { if selectedID != oldValue { loadSelected() } }
    }

    @ObservationIgnored private let store: CallStore?
    @ObservationIgnored private unowned let app: AppModel
    @ObservationIgnored private var emailSaveTask: Task<Void, Never>?
    private let log = Logger(subsystem: "xyz.toyontewo.Tacit", category: "history")

    init(app: AppModel, paths: AppPaths?) {
        self.app = app
        do {
            guard let paths else { throw CocoaError(.fileNoSuchFile) }
            store = try CallStore(path: paths.callsDatabase)
        } catch {
            store = nil
            unavailableReason = "Call history couldn't be opened: \(error.localizedDescription)"
        }
        refresh()
    }

    // MARK: Calls

    /// Saves a finished call, selects it and starts its notes.
    func add(_ record: CallRecord) {
        guard save(record) else { return }
        selectedID = record.id
        summarize(record.id)
    }

    func delete(_ id: UUID) {
        do {
            try store?.delete(id)
        } catch {
            log.error("Delete failed: \(error.localizedDescription, privacy: .public)")
        }
        if selectedID == id { selectedID = nil }
        refresh()
    }

    func record(_ id: UUID) -> CallRecord? {
        if selected?.id == id { return selected }
        return try? store?.record(id)
    }

    // MARK: Deal memory

    /// Earlier calls with this person or company that have notes.
    func related(contact: String?, company: String?, excluding id: UUID? = nil) -> [CallRecord] {
        guard contact != nil || company != nil else { return [] }
        return (try? store?.related(contact: contact, company: company, excluding: id)) ?? []
    }

    /// Notes from those calls, formatted for the advice prompt.
    func dealMemory(contact: String?, company: String?) -> String? {
        DealMemory.context(from: related(contact: contact, company: company))
    }

    /// People and companies seen before, for the New Call window.
    func knownContacts() -> [(contact: String?, company: String?)] {
        (try? store?.knownContacts()) ?? []
    }

    // MARK: Notes

    func summarize(_ id: UUID) {
        guard !summarizing.contains(id), var record = record(id) else { return }
        guard let generator = makeGenerator() else {
            record.notes = .failed("Add your DeepSeek key in Settings → API Keys, then press Try Again.")
            save(record)
            return
        }
        if record.spokenLines.count < 2 {
            record.notes = .failed("The call was too short to summarize.")
            save(record)
            return
        }
        let config = app.callTypes.config(id: record.callTypeID)
        summarizing.insert(id)
        record.notes = .pending
        save(record)
        Task {
            defer { summarizing.remove(id) }
            do {
                let (summary, usage) = try await generator.summarize(record, config: config)
                guard var latest = self.record(id) else { return }
                latest.notes = .ready(summary)
                latest.title = summary.title
                latest.usage.add(usage)
                save(latest)
                if wantsEmail(latest, config: config) {
                    writeEmail(id)
                }
            } catch {
                log.error("Notes failed: \(error.localizedDescription, privacy: .public)")
                guard var latest = self.record(id) else { return }
                latest.notes = .failed(FriendlyError.message(error))
                save(latest)
            }
        }
    }

    private func wantsEmail(_ record: CallRecord, config: CallTypeConfig?) -> Bool {
        record.followUpEmail == nil && (config?.postCall.contains("follow_up_email") ?? false)
    }

    // MARK: Follow-up email

    func writeEmail(_ id: UUID) {
        guard !writingEmail.contains(id), let record = record(id) else { return }
        guard let generator = makeGenerator() else {
            actionError = "Add your DeepSeek key in Settings → API Keys first."
            return
        }
        actionError = nil
        writingEmail.insert(id)
        let sender = app.userName.isEmpty ? nil : app.userName
        Task {
            defer { writingEmail.remove(id) }
            do {
                let (email, usage) = try await generator.followUpEmail(record, senderName: sender)
                guard var latest = self.record(id) else { return }
                latest.followUpEmail = email
                latest.usage.add(usage)
                save(latest)
            } catch {
                actionError = "The email couldn't be written. \(FriendlyError.message(error))"
            }
        }
    }

    /// Keeps the user's edits; saved shortly after typing stops.
    func editEmail(_ text: String, for id: UUID) {
        guard selected?.id == id else { return }
        selected?.followUpEmail = text
        emailSaveTask?.cancel()
        emailSaveTask = Task {
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let record = selected, record.id == id else { return }
            save(record, refreshList: false)
        }
    }

    // MARK: Questions

    func ask(_ question: String, about id: UUID) {
        let question = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !question.isEmpty, answering == nil, var record = record(id) else { return }
        guard let generator = makeGenerator() else {
            actionError = "Add your DeepSeek key in Settings → API Keys first."
            return
        }
        actionError = nil
        let history = record.chat
        record.chat.append(ChatMessage(role: .user, text: question))
        save(record, refreshList: false)
        answering = id
        streamingAnswer = ""
        Task {
            var answer = ""
            var usage: LLMUsage?
            do {
                for try await event in generator.answer(question, about: record, history: history) {
                    switch event {
                    case .text(let chunk):
                        answer += chunk
                        streamingAnswer = answer
                    case .usage(let u): usage = u
                    }
                }
            } catch {
                actionError = "No answer. \(FriendlyError.message(error))"
            }
            if var latest = self.record(id) {
                let text = answer.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { latest.chat.append(ChatMessage(role: .assistant, text: text)) }
                latest.usage.add(usage)
                save(latest, refreshList: false)
            }
            answering = nil
            streamingAnswer = ""
        }
    }

    // MARK: Plumbing

    private func makeGenerator() -> PostCallGenerator? {
        guard let key = try? app.secrets.read(.deepSeek), !key.isEmpty else { return nil }
        return PostCallGenerator(llm: DeepSeekClient(apiKey: key))
    }

    @discardableResult
    private func save(_ record: CallRecord, refreshList: Bool = true) -> Bool {
        guard let store else { return false }
        do {
            try store.save(record)
        } catch {
            log.error("Save failed: \(error.localizedDescription, privacy: .public)")
            actionError = "The call couldn't be saved: \(error.localizedDescription)"
            return false
        }
        if selectedID == record.id { selected = record }
        if refreshList { refresh() }
        return true
    }

    private func refresh() {
        guard let store else { return }
        items = (try? store.list()) ?? []
    }

    private func loadSelected() {
        actionError = nil
        selected = selectedID.flatMap { try? store?.record($0) }
    }
}
