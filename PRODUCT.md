# Product

<!-- impeccable:product-schema 1 -->

## Platform

ios

Native macOS 26 app (SwiftUI with AppKit panels), Apple Silicon. The schema has no macOS value; `ios` is the nearest Apple-native one. Read Apple guidance with Mac conventions: menu bar extra, multiple windows, sidebar navigation, keyboard shortcuts, pointer and hover.

## Users

- Primary today: the founder, a solo operator running an AI automation agency, on their own calls from a Mac.
- Next: other solo founders and consultants who would buy Tacit. The interface has to work as a product people pay for, not a personal script.
- Calls: sales and discovery with prospects, client onboarding and kickoff, technical and support calls with clients, and interviews, partner and collab calls.

## Product Purpose

Tacit listens to a live call (your mic and the other side's system audio), transcribes both sides, and shows short real-time advice in a floating overlay that the other side never sees. After the call it saves the call, writes notes, drafts a follow-up email, and answers questions about the call.

Success: during a call the user glances at the overlay and gets one useful line without losing the thread of the conversation; after the call the notes and email are ready without rewatching anything.

## Positioning

- Lives on the user's Mac, not in the meeting as a bot. Nobody on the call sees a participant or a recording notice from Tacit.
- The overlay is excluded from screen sharing.
- Advice uses the user's own knowledge files and notes from earlier calls with the same person or company (deal memory).
- Call types (sales, onboarding, support and so on) shape what advice it gives and what it writes after.

## Operating Context

- Works next to any call app (Zoom, Meet, Teams, browser calls). Meeting detection offers to start when a meeting app holds the mic.
- During a call the user is talking and listening. The overlay is read in a glance from the edge of their vision, often while screen sharing.
- Between calls the user works in the main window: call history, notes, follow-up email, chat about a call, call types, knowledge files, settings.
- Before a call: New Call window (call type, who it's with, a typed or dictated brief).
- Light and dark mode both in use.

## Capabilities and Constraints

- Surfaces: menu bar extra; main window (Calls, Call Types, Knowledge, Settings sidebar); New Call; Live Transcript; Settings (General, Overlay, API Keys, Permissions); onboarding; overlay panels (pill, advice card, ask box, progress rail, meeting prompt).
- Providers: AssemblyAI streaming for speech to text, DeepSeek for advice and post-call writing. The user brings their own keys.
- Transcripts, calls and knowledge stay on the Mac. Only the passages needed for a request go to DeepSeek.
- Shows cost per call and a running cost during a call.
- Handles reconnects and offline states in plain words (RECONNECTING, OFFLINE).
- Simulated calls exist for testing and are labelled as simulated.
- Pricing, licensing and distribution for selling are undecided.

## Brand Commitments

- Name: Tacit.
- Icon (V7): two overlapping speech bubbles, blue #1D6CF2 (left) and light blue #6FA8FF (right), amber #FFB547 where they overlap, on a dark navy gradient #1E2A4A to #0B1020. Files: `docs/brand/tacit-icon-1024.png`, `docs/brand/tacit-icon-fullbleed-1024.png`.
- Menu bar marks: outlined bubbles when idle, filled when live (`App/Resources/Assets.xcassets`).
- The founder wants the app to have its own identity and not look like a stock Apple app.
- Voice: plain, short, specific. No hype.

## Evidence on Hand

- Sample call fixtures and simulated calls (Sarah, sales) for demos.
- Sample knowledge documents in `docs/sample-knowledge/`.
- No customers, testimonials, usage numbers or reviews exist yet. Do not invent them.

## Product Principles

1. The call comes first. Nothing Tacit shows during a call may pull attention longer than a glance.
2. Invisible to the other side, always: no bot, no shared overlay.
3. Honest about state and cost: show when transcription drops, when it's offline, and what a call cost.
4. Your data stays yours: local storage, minimal sending, clear about what leaves the Mac.
5. Useful after the call without extra work: notes and email ready when the call ends.

## Accessibility & Inclusion

- Overlay text must stay readable at a glance in light and dark mode and over any app behind it.
- Respect Reduce Motion and Increase Contrast. Every action reachable by keyboard.
