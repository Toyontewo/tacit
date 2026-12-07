import Foundation

/// Everything kept about one finished call: transcript, advice shown, stage progress, and the
/// notes generated afterwards. No audio, ever.
public struct CallRecord: Identifiable, Codable, Sendable, Equatable {
    public var id: UUID
    /// Starts as the call type name plus time; replaced by the summary's title when notes are ready.
    public var title: String
    public var callTypeID: String
    public var callTypeName: String
    public var startedAt: Date
    public var durationMs: Int
    /// Replayed from a transcript file rather than a live call.
    public var isSimulated: Bool
    /// Who the call was with, from the pre-call brief. Notes may fill these in afterwards.
    public var contact: String?
    public var company: String?
    /// What I wrote or dictated before the call.
    public var brief: String?
    /// Includes echo lines (flagged); exports and prompts skip them.
    public var utterances: [Utterance]
    public var cards: [Card]
    /// The call plan's stage names, in order, and which were covered.
    public var stages: [String]
    public var stagesCovered: [String]
    public var notes: Notes
    public var followUpEmail: String?
    public var chat: [ChatMessage]
    /// Tokens spent on live advice and post-call notes for this call.
    public var usage: TokenUsage

    public init(
        id: UUID = UUID(), title: String, callTypeID: String, callTypeName: String, startedAt: Date,
        durationMs: Int, isSimulated: Bool = false, contact: String? = nil, company: String? = nil,
        brief: String? = nil, utterances: [Utterance], cards: [Card] = [],
        stages: [String] = [], stagesCovered: [String] = [], notes: Notes = .pending,
        followUpEmail: String? = nil, chat: [ChatMessage] = [], usage: TokenUsage = TokenUsage()
    ) {
        self.id = id
        self.title = title
        self.callTypeID = callTypeID
        self.callTypeName = callTypeName
        self.startedAt = startedAt
        self.durationMs = durationMs
        self.isSimulated = isSimulated
        self.contact = contact
        self.company = company
        self.brief = brief
        self.utterances = utterances
        self.cards = cards
        self.stages = stages
        self.stagesCovered = stagesCovered
        self.notes = notes
        self.followUpEmail = followUpEmail
        self.chat = chat
        self.usage = usage
    }

    /// The brief's contact, else the one the notes found.
    public var contactName: String? { contact ?? notes.summary?.contact }
    public var companyName: String? { company ?? notes.summary?.company }

    /// Lines worth reading: echo lines removed.
    public var spokenLines: [Utterance] { utterances.filter { !$0.isLikelyEcho } }

    /// One advice card as it was shown during the call.
    public struct Card: Identifiable, Codable, Sendable, Equatable {
        public var id: UUID
        public var label: String
        public var quotedLine: String?
        public var suggestion: String
        /// "automatic", "assist" or "question" (`AdviceCard.Origin` raw value).
        public var origin: String
        /// When the card finished, in ms from the start of the call (same clock as `Utterance`).
        public var atMs: Int
        /// Whether I said something close to it soon after. Nil until checked.
        public var actedOn: Bool?

        public init(
            id: UUID = UUID(), label: String, quotedLine: String? = nil, suggestion: String,
            origin: String, atMs: Int, actedOn: Bool? = nil
        ) {
            self.id = id
            self.label = label
            self.quotedLine = quotedLine
            self.suggestion = suggestion
            self.origin = origin
            self.atMs = atMs
            self.actedOn = actedOn
        }
    }

    /// The state of the post-call notes.
    public enum Notes: Codable, Sendable, Equatable {
        case pending
        case ready(CallSummary)
        case failed(String)

        public var summary: CallSummary? {
            if case .ready(let summary) = self { return summary }
            return nil
        }
    }
}

/// Post-call notes. Lists may be empty; `sections` holds the call type's extra outputs
/// (technical spec, onboarding checklist).
public struct CallSummary: Codable, Sendable, Equatable {
    public var title: String
    /// The other person's name and company, when said on the call.
    public var contact: String?
    public var company: String?
    /// Two or three sentences.
    public var overview: String
    public var keyMoments: [String]
    public var decisions: [String]
    /// Objections or concerns raised, with how they were handled if they were.
    public var concerns: [String]
    public var actionItems: [ActionItem]
    public var nextSteps: [String]
    public var sections: [Section]

    public init(
        title: String, contact: String? = nil, company: String? = nil, overview: String, keyMoments: [String] = [], decisions: [String] = [],
        concerns: [String] = [], actionItems: [ActionItem] = [], nextSteps: [String] = [], sections: [Section] = []
    ) {
        self.title = title
        self.contact = contact
        self.company = company
        self.overview = overview
        self.keyMoments = keyMoments
        self.decisions = decisions
        self.concerns = concerns
        self.actionItems = actionItems
        self.nextSteps = nextSteps
        self.sections = sections
    }

    public struct ActionItem: Codable, Sendable, Equatable {
        /// "Me", "Them", or a name.
        public var owner: String
        public var task: String
        /// As said on the call ("by Friday"); nil when no date was given.
        public var due: String?

        public init(owner: String, task: String, due: String? = nil) {
            self.owner = owner
            self.task = task
            self.due = due
        }
    }

    /// An extra output such as "Technical spec" or "Onboarding checklist".
    public struct Section: Codable, Sendable, Equatable {
        public var title: String
        public var items: [String]

        public init(title: String, items: [String]) {
            self.title = title
            self.items = items
        }
    }
}

public struct ChatMessage: Identifiable, Codable, Sendable, Equatable {
    public enum Role: String, Codable, Sendable { case user, assistant }
    public var id: UUID
    public var role: Role
    public var text: String

    public init(id: UUID = UUID(), role: Role, text: String) {
        self.id = id
        self.role = role
        self.text = text
    }
}

/// What a call cost: DeepSeek tokens (live advice and post-call work) and AssemblyAI time.
public struct TokenUsage: Codable, Sendable, Equatable {
    public var inputTokens: Int
    public var outputTokens: Int
    public var cachedInputTokens: Int
    public var llmCostUSD: Double
    /// Billed streaming seconds, both sides added together.
    public var sttSeconds: Double
    public var sttCostUSD: Double

    public init(inputTokens: Int = 0, outputTokens: Int = 0, cachedInputTokens: Int = 0, llmCostUSD: Double = 0,
                sttSeconds: Double = 0, sttCostUSD: Double = 0) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cachedInputTokens = cachedInputTokens
        self.llmCostUSD = llmCostUSD
        self.sttSeconds = sttSeconds
        self.sttCostUSD = sttCostUSD
    }

    public var totalTokens: Int { inputTokens + outputTokens }
    public var totalCostUSD: Double { llmCostUSD + sttCostUSD }

    public mutating func add(_ usage: LLMUsage?) {
        guard let usage else { return }
        inputTokens += usage.inputTokens
        outputTokens += usage.outputTokens
        cachedInputTokens += usage.cachedInputTokens
        llmCostUSD += usage.costUSD
    }

    // Calls saved before the cost meter only have token counts.
    private enum CodingKeys: String, CodingKey {
        case inputTokens, outputTokens, cachedInputTokens, llmCostUSD, sttSeconds, sttCostUSD
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        inputTokens = try c.decodeIfPresent(Int.self, forKey: .inputTokens) ?? 0
        outputTokens = try c.decodeIfPresent(Int.self, forKey: .outputTokens) ?? 0
        cachedInputTokens = try c.decodeIfPresent(Int.self, forKey: .cachedInputTokens) ?? 0
        llmCostUSD = try c.decodeIfPresent(Double.self, forKey: .llmCostUSD) ?? 0
        sttSeconds = try c.decodeIfPresent(Double.self, forKey: .sttSeconds) ?? 0
        sttCostUSD = try c.decodeIfPresent(Double.self, forKey: .sttCostUSD) ?? 0
    }
}
