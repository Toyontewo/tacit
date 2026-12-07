# Build prompt: native macOS real-time call copilot (Advicey-style)

You're building a native macOS app that listens to my live calls and gives me short, real-time advice on screen while I talk. The reference product is Advicey (advicey.io), a real-time AI sales coach. I've researched it, and everything I found is below. Build my own version, extended beyond sales.

I'll use it for:
- **Sales calls** (discovery, demos, closing)
- **Client onboarding calls** (kickoff, requirements gathering, setting expectations)
- **Technical / dev client calls** (scoping automation or web projects, walking clients through technical decisions, debugging sessions with a client)
- Possibly other call types later, so call types must be data-driven, not hardcoded

I run a small agency (web, automation, AI workflows). This is for me first, so optimise for a solid single-user app. Keep the architecture clean enough to add accounts and teams later.

Before writing code, read this whole brief, then propose a short plan (architecture, packages, phases) and wait for my OK. Check current docs for every Apple framework and SDK you use. Don't rely on memory for API details, because several of the APIs below changed recently.

---

## 1. What Advicey does (reference behaviour)

### Core loop
1. A desktop app sits quietly in the background. It **detects when a meeting starts**: it polls about once a second for whether Zoom, Teams, Discord, or a browser running Google Meet is using audio, and reads window titles and button labels. It **asks before starting**, and auto-detect can be turned off.
2. During the call it captures **my mic (my side)** and **system audio (the other side)** as two separate streams. That gives speaker separation for free: "me" vs "them". It **never records the screen**.
3. Audio is streamed to a **real-time speech-to-text** provider. Advicey uses AssemblyAI. Audio itself is **never stored**, only transcripts.
4. An LLM watches the rolling transcript and produces **short advice cards** about 1–2 s after a trigger moment (objection, question, buying signal, missed step).
5. After the call: **AI notes/summary**, a **one-click follow-up email**, and an **"Ask about this meeting…"** chat over the transcript.

### Overlay UI (copy this closely, it's the heart of the product)
- **Floating pill toolbar, top-centre of the screen**, always on top, translucent white rounded capsule with soft shadow. Left to right:
  - App logo button (opens the main window / menu)
  - **Stop** button (square icon), ends the session
  - **"Progress"** toggle (half-filled circle icon), shows call-plan progress
  - **"Assist"** button (sparkle icon, solid blue, primary), asks for advice right now
- **Advice card drops down directly under the pill.** Format:
  - Small grey label: the trigger type, e.g. `Buyer concern`, `Buyer question`, `Objection: Need to check with my boss`
  - The other person's line, quoted in small grey italic, e.g. *"To be honest, I would like to have as much as possible, but I have strict budget to be honest."*
  - **The suggested thing to say**, in larger dark text, with the **key phrase highlighted in purple/blue**, e.g. "What specific **budget range are you working with** for this launch?"
  - Cards **stream in** (typing dots, then text), stay a few seconds, then **fade out** on their own. They can also collapse to a one-line header with a chevron (`Objection: Need to check with my boss >`) that expands on click.
- **Vertical progress rail, right edge of the screen**: a slim white capsule showing a **call timer** at top, then a column of **step dots** for the call plan (green check = done, coloured = current, grey = upcoming), and a counter like `1/5` at the bottom.
- **Ask box**: an input reading *"Wait for the advice, type it, or use ⌘ ↩ for help."*, with a send button. So there are three ways to get advice: automatic, typed question, or **⌘↩ hotkey** to force an advice card from the current context.
- **Methodology chips**: they show selectable sales styles like `Consultative` and `Challenger`. Frameworks mentioned: **BANT, MEDDICC**, and others.
- **Invisible to screen sharing by default.** Overlay windows are excluded from screen capture, so I can share my screen and the other person never sees the advice.
- Launches at login, lives in the menu bar.

### Knowledge / personalisation
- Upload **playbooks and sales materials** (docs, pricing, case studies, objection lists). Advice is grounded in them, so retrieval over my own content.
- **Call plans per call type**: an ordered checklist of stages that drives the progress rail.
- **"Deal memory"**: context carried between calls with the same person/company.
- **Pre-call brief**: I can **dictate a brief** before the call (what I know, what I want). Dictation is transcribed **on-device**.
- Optional **LinkedIn/company lookup** for the prospect (Advicey uses People Data Labs). Low priority for me.

### Post-call (main window)
A clean main window listing past calls. Each call opens to:
- Header: date/time, title, status ("Summarizing…" → "Notes ready")
- Tabs: **Summary | Transcript**
- **Write follow-up email** button → generates an email to the client in my voice, e.g. "Hi Daniel, thanks for walking me through your goals today. Here's what we agreed on: …" with bullets for agreed actions and next steps.
- **"Ask about this meeting…"** chat input at the bottom.
- Notes capture: key moments, decisions, objections, next steps.
- Which suggestions I actually used gets tracked.
- (Later) CRM sync.

### Privacy / storage details worth matching
- Auth tokens in **macOS Keychain**.
- Local speech models downloaded on first use (they pull from Hugging Face).
- Calls waiting to upload are queued locally (up to 30 days).
- App logs kept 14 days.
- Audio never persisted.
- The app should remind me to **tell participants the call is transcribed**. Advicey does this, and so should I.

---

## 2. What I want built (my version)

### Call types (data-driven)
Each call type is a config file (JSON or YAML in an app-support folder, editable in-app) with:
- `name`, `description`
- `goal` (what success looks like for this call)
- `stages`: ordered list, each with name, what to cover, done-when criteria (drives the progress rail)
- `triggers`: the moments to react to, with how to respond
- `framework` (optional): BANT, MEDDICC, SPIN, consultative, etc.
- `knowledge_sources`: which uploaded docs to search
- `post_call`: which outputs to generate (summary, follow-up email, onboarding checklist, technical spec, action items)

Ship these defaults:
1. **Sales / discovery**: stages like rapport → current situation → pain → budget → decision process → next step. Triggers: objection, budget question, competitor mention, buying signal, "need to check with my boss", missed qualification.
2. **Client onboarding / kickoff**: stages like goals → access & credentials needed → stakeholders → timeline → communication cadence → success metrics. Triggers: scope creep, vague requirement, missing info, unrealistic deadline, unasked question from the checklist. Post-call: onboarding summary + action-item list for both sides.
3. **Technical / dev client call**: stages like current setup → problem → constraints (stack, budget, data) → proposed approach → risks → next steps. Triggers: client describes a requirement (suggest clarifying questions), asks a technical question (give a concise, correct answer I can say in plain language), mentions a tool or integration (surface relevant notes), scope or estimate question. Post-call: a short technical spec / requirements doc + follow-up email.

### Advice engine (the hard part, get this right)
- Keep a rolling transcript buffer with speaker labels (`me` / `them`) and timestamps.
- **Trigger detection**: run a cheap, fast pass on each finalised utterance from `them` (small fast model, or heuristics first, then a small model) to decide whether this moment deserves advice and what type. Don't call the big model on every sentence.
- **Advice generation**: when triggered (or on ⌘↩ / typed question), call the main LLM with: call type config, current stage, pre-call brief, top-k retrieved chunks from my knowledge base, the last ~2–3 minutes of transcript, and the advice given so far (to avoid repeats). Output strict JSON: `{label, quoted_line, suggestion, highlight_span, stage_update?}`.
- **Stream** the response into the card. Target under 2 s from end of utterance to first visible text.
- Keep suggestions **short** (one or two sentences, something I can say out loud), not essays.
- Update the progress rail when the model reports a stage as covered.
- Rate-limit cards (no more than one every ~8–10 s unless I ask), and dedupe similar advice.

### Providers (make them swappable)
- **LLM**: provider abstraction. Support Anthropic (Claude) and OpenAI to start, maybe Gemini. One fast/cheap model for trigger detection, one stronger model for advice and post-call. API keys entered in Settings and stored in Keychain.
- **Speech-to-text**: abstraction with
  - a cloud streaming provider (AssemblyAI or Deepgram real-time, pick one to start, check current SDK and pricing docs)
  - an **on-device** option (WhisperKit or Apple's on-device speech APIs, whichever current docs say works best for streaming on Apple Silicon) for dictation, and as an offline/cheap fallback.
- Run two STT streams (mic, system) or one multichannel stream, whichever the provider supports better.

### Audio capture (macOS)
- Mic: AVAudioEngine.
- System audio: use the current recommended approach. Check docs for **Core Audio process taps** (macOS 14.2+) vs **ScreenCaptureKit audio-only capture**. Prefer capturing only the meeting app's audio where possible.
- Handle permissions cleanly: microphone, system audio / screen recording permission, accessibility (if needed for reading window titles). Give an onboarding screen that explains each one and deep-links to System Settings.
- Never write raw audio to disk.

### Windows / UI
- **SwiftUI + AppKit**, native, Apple Silicon first. Target the latest macOS version that gives clean access to the audio APIs above (tell me what you pick and why).
- Overlay = borderless, non-activating `NSPanel`s (pill, card, rail) that float above full-screen apps, join all Spaces, and don't steal focus.
- **Exclude overlay windows from screen capture** (`sharingType = .none` or whatever the current API is). **Verify this actually works** with Zoom, Google Meet in Chrome/Brave, and macOS screen recording, because recent macOS versions changed how ScreenCaptureKit treats this. Add a settings toggle and a test mode that shows a red "VISIBLE IN SHARE" badge if exclusion can't be confirmed.
- Menu bar item: start/stop, pick call type, open main window, settings, quit.
- Main window: sidebar (Calls, Call Types, Knowledge, Settings) + detail pane for call history, summary/transcript tabs, follow-up email, ask-about-meeting chat.
- Global hotkeys (configurable): ⌘↩ = assist now, one to show/hide the overlay, one to start/stop.
- Visual style: match the reference. Light, airy, translucent white surfaces, rounded capsules, soft shadows, a blue primary (#1D6CF2-ish), purple accent for highlighted phrases, SF Pro, plenty of whitespace. Support dark mode.

### Meeting detection
- Poll for Zoom, Teams, Google Meet (browser tab), Slack huddles, Discord, plus a manual start.
- When detected: small non-intrusive prompt near the pill, "Meeting detected: start [Sales ▾]?". Also remind me to tell participants it's transcribed.
- Toggle to disable auto-detect.

### Pre-call brief
- Before starting: pick the call type, optionally pick or create a contact/company, type or **dictate** a brief (on-device transcription).
- Pull "deal memory" (summaries of past calls with that contact) into context automatically.

### Knowledge base
- Drag-and-drop PDFs, DOCX, MD, TXT, and URLs.
- Chunk, embed, and store locally (SQLite + a vector extension, or a small embedded vector store; recommend one).
- Tag docs and map tags to call types.

### Post-call
- Summary (key moments, decisions, objections or concerns, action items with owners, next steps) using the call type's `post_call` config.
- One-click follow-up email (editable, copy button, "open in Mail" via mailto).
- "Ask about this meeting" chat grounded in the transcript.
- Track which advice cards I acted on (heuristic: did I say something similar within ~30 s).
- Export call as Markdown.

### Storage & privacy
- Everything local by default: SQLite (via GRDB or SwiftData, your recommendation) in Application Support.
- Keychain for API keys.
- No audio persisted. Transcripts kept until I delete them.
- Logs rotated after 14 days.
- No telemetry.

---

## 3. Build phases (ship each one working before moving on)

1. **Skeleton**: menu bar app, main window shell, settings with Keychain-stored API keys, permissions onboarding.
2. **Audio + transcript**: mic + system audio capture, streaming STT with me/them labels, live transcript window (debug view). Verify that latency is acceptable.
3. **Overlay**: pill, advice card (static test data first), progress rail, ask box, hotkeys, screen-share exclusion + test mode.
4. **Advice engine**: call-type configs, trigger detection, advice generation with streaming into cards, stage tracking, rate limiting.
5. **Knowledge base**: ingestion, embeddings, retrieval wired into advice.
6. **Post-call**: summary, follow-up email, ask-about-meeting, call history, Markdown export.
7. **Meeting detection + pre-call brief + deal memory + on-device dictation.**
8. **Polish**: dark mode, launch at login, app icon, error states (STT drop, API errors, no internet), cost meter per call (tokens + STT minutes).

After each phase: build, run, tell me what to test by hand, and list known gaps.

## 4. Ground rules
- Native Swift. No Electron.
- Look up current docs (Apple, STT provider, LLM SDKs) before using any API. Don't guess signatures.
- Keep provider-specific code behind protocols.
- Write small focused files. Add unit tests for the advice engine's prompt building, JSON parsing, trigger debouncing, and stage tracking. You can feed it recorded transcript fixtures so the engine is testable without live audio.
- Include a **simulation mode**: replay a transcript file through the pipeline in real time, so I can tune advice without being on a call.
- Ask me when a decision is genuinely mine (e.g. paid provider choice). Otherwise pick a sensible default and note it.
