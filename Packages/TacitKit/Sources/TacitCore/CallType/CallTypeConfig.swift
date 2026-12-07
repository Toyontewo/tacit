import Foundation

/// One kind of call (sales, onboarding, technical...). Loaded from a JSON file the user can edit.
/// Keys in the file are snake_case.
public struct CallTypeConfig: Codable, Sendable, Equatable, Identifiable {
    public struct Stage: Codable, Sendable, Equatable {
        public var name: String
        /// What to find out or get done in this stage.
        public var cover: String
        /// How the model decides the stage is covered.
        public var doneWhen: String

        public init(name: String, cover: String, doneWhen: String) {
            self.name = name
            self.cover = cover
            self.doneWhen = doneWhen
        }
    }

    public struct Trigger: Codable, Sendable, Equatable {
        public var id: String
        /// Shown on the card, e.g. "Objection: Need to check with my boss".
        public var label: String
        /// When this moment applies.
        public var when: String
        /// How to respond.
        public var respond: String
        /// Lower-case phrases that make the local gate send a line to the model.
        public var cues: [String]

        public init(id: String, label: String, when: String, respond: String, cues: [String] = []) {
            self.id = id
            self.label = label
            self.when = when
            self.respond = respond
            self.cues = cues
        }

        enum CodingKeys: String, CodingKey { case id, label, when, respond, cues }

        public init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            label = try c.decode(String.self, forKey: .label)
            when = try c.decode(String.self, forKey: .when)
            respond = try c.decode(String.self, forKey: .respond)
            cues = try c.decodeIfPresent([String].self, forKey: .cues) ?? []
        }
    }

    public var id: String
    public var name: String
    public var description: String
    /// What success looks like for this call.
    public var goal: String
    public var stages: [Stage]
    public var triggers: [Trigger]
    /// BANT, MEDDICC, SPIN, consultative...
    public var framework: String?
    /// Knowledge-base tags or document names to search (used from phase 5).
    public var knowledgeSources: [String]
    /// Post-call outputs: summary, follow_up_email, action_items, onboarding_checklist, technical_spec.
    public var postCall: [String]

    public init(
        id: String, name: String, description: String, goal: String, stages: [Stage], triggers: [Trigger],
        framework: String? = nil, knowledgeSources: [String] = [], postCall: [String] = []
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.goal = goal
        self.stages = stages
        self.triggers = triggers
        self.framework = framework
        self.knowledgeSources = knowledgeSources
        self.postCall = postCall
    }

    enum CodingKeys: String, CodingKey {
        case id, name, description, goal, stages, triggers, framework, knowledgeSources, postCall
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        goal = try c.decode(String.self, forKey: .goal)
        stages = try c.decode([Stage].self, forKey: .stages)
        triggers = try c.decodeIfPresent([Trigger].self, forKey: .triggers) ?? []
        framework = try c.decodeIfPresent(String.self, forKey: .framework)
        knowledgeSources = try c.decodeIfPresent([String].self, forKey: .knowledgeSources) ?? []
        postCall = try c.decodeIfPresent([String].self, forKey: .postCall) ?? []
    }

    public var stageNames: [String] { stages.map(\.name) }

    // MARK: - JSON

    public static func decode(_ data: Data) throws -> CallTypeConfig {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let config = try decoder.decode(CallTypeConfig.self, from: data)
        try config.validate()
        return config
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }

    public struct ValidationError: LocalizedError, Equatable {
        public let message: String
        public var errorDescription: String? { message }
    }

    public func validate() throws {
        func fail(_ message: String) throws -> Never { throw ValidationError(message: message) }
        if id.trimmingCharacters(in: .whitespaces).isEmpty { try fail("\"id\" can't be empty.") }
        if name.trimmingCharacters(in: .whitespaces).isEmpty { try fail("\"name\" can't be empty.") }
        if stages.isEmpty { try fail("Add at least one stage.") }
        if stages.count > 12 { try fail("Keep it to 12 stages or fewer so the progress rail fits.") }
        let stageNames = stages.map { $0.name.lowercased() }
        if Set(stageNames).count != stageNames.count { try fail("Stage names must be unique.") }
        let triggerIDs = triggers.map(\.id)
        if Set(triggerIDs).count != triggerIDs.count { try fail("Trigger ids must be unique.") }
    }
}
