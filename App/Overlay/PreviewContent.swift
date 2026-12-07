import TacitCore

/// Sample cards for previewing the overlay without a call.
@MainActor
enum PreviewContent {
    private static let samples: [AdviceCard] = [
        AdviceCard(
            label: "Buyer concern",
            quotedLine: "To be honest, I would like to have as much as possible, but I have a strict budget.",
            suggestion: "What specific budget range are you working with for this launch?",
            highlight: "budget range are you working with",
            origin: .preview
        ),
        AdviceCard(
            label: "Objection: Need to check with my boss",
            quotedLine: "This looks good, but I'd need to run it past my manager first.",
            suggestion: "Makes sense. What will your manager want to see to say yes, and can we put 15 minutes in with them this week?",
            highlight: "what will your manager want to see",
            origin: .preview
        ),
        AdviceCard(
            label: "Vague requirement",
            quotedLine: "We just want the onboarding to feel smoother for new clients.",
            suggestion: "When a new client onboards today, where exactly does it slow down or go wrong?",
            highlight: "where exactly does it slow down",
            origin: .preview
        ),
        AdviceCard(
            label: "Technical question",
            quotedLine: "Can this connect to our HubSpot, or do we need something custom?",
            suggestion: "Yes, HubSpot has an open API, so we can sync contacts and deals directly without a custom tool.",
            highlight: "sync contacts and deals directly",
            origin: .preview
        ),
    ]

    private static var nextIndex = 0

    static func nextCard() -> AdviceCard {
        defer { nextIndex = (nextIndex + 1) % samples.count }
        var card = samples[nextIndex]
        card.id = .init()
        card.createdAt = .now
        return card
    }

    static func answer(to question: String) -> AdviceCard {
        AdviceCard(
            label: "Your question (preview)",
            quotedLine: question,
            suggestion: "Start a call or a simulation to get real answers to typed questions.",
            highlight: "Start a call or a simulation",
            origin: .preview
        )
    }
}
