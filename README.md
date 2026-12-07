# Tacit

Native macOS menu bar app that listens to live calls and shows short real-time advice. See `docs/PLAN.md` for decisions and phase status, and `call-copilot-build-prompt.md` for the full brief.

## Requirements
- macOS 26+, Apple Silicon
- Xcode 27 (`/Applications/Xcode.app`)
- XcodeGen (`brew install xcodegen`)

## Build and run
```sh
xcodegen generate
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild -project Tacit.xcodeproj -scheme Tacit -configuration Debug -derivedDataPath build build
open build/Build/Products/Debug/Tacit.app
```
Or run `xcodegen generate` and open `Tacit.xcodeproj` in Xcode.

## Tests
```sh
cd Packages/TacitKit
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test

# Live provider test (uses the AssemblyAI key saved in the app, costs < $0.01)
TACIT_LIVE_TESTS=1 DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --filter LiveTests
```

## Layout
```
App/                    SwiftUI + AppKit shell (menu bar, windows, settings, permissions)
Packages/TacitKit/    Logic, testable without the UI
  TacitCore           Models (transcript, STT protocol), Keychain secret store, app paths
  TacitEngine         Pure logic: transcript assembly, echo detection, advice engine, text extraction and chunking
  TacitAudio          Mic capture, Core Audio process tap, 16 kHz PCM chunking
  TacitProviders      AssemblyAI streaming and DeepSeek clients, API key validation
  TacitKnowledge      Knowledge base: GRDB store with FTS5, on-device embeddings, hybrid retrieval
  TacitHistory        Saved calls (GRDB, calls.sqlite)
project.yml             XcodeGen spec (the .xcodeproj is generated, not committed)
```

## Advice engine

- Call types live in `~/Library/Application Support/Tacit/CallTypes/*.json` (defaults copied on first run, editable in the main window under Call Types).
- Simulation: menu bar → Simulate Call → sample for the selected call type, or a transcript exported from the Live Transcript window.
- Live advice test against DeepSeek (Keychain key, fractions of a cent):

```sh
cd Packages/TacitKit && TACIT_LIVE_TESTS=1 swift test --filter AdviceLiveTests
```

## Knowledge base

- Main window → Knowledge → Add Files… (or drop files). Copies live in `~/Library/Application Support/Tacit/Knowledge/`, passages and vectors in `knowledge.sqlite`. Nothing is uploaded; only the few passages that match a moment go to DeepSeek with that advice request.
- Tags decide which call types use a document: untagged documents are always used, tagged ones only when a tag is in the call type's `knowledge_sources`. A tag is guessed from the file name (`pricing.md` → `pricing`).
- Sample documents to try: `docs/sample-knowledge/`.
- Live test (on-device retrieval check, then the sales sample against DeepSeek):

```sh
cd Packages/TacitKit && TACIT_LIVE_TESTS=1 swift test --filter KnowledgeLiveTests
```

## After a call

- When a call or simulation ends it's saved to `~/Library/Application Support/Tacit/calls.sqlite` and opened in the main window under Calls. Notes are written on DeepSeek V4 Pro (about 5 s); a follow-up email is drafted when the call type's `post_call` includes `follow_up_email`.
- Each call has Summary and Transcript tabs, an editable email (Copy, Open in Mail), "Ask about this meeting…", and Export as Markdown in the ⋯ menu.
- Set your name in Settings → General to sign emails.
- Each call shows what it cost next to its duration ("≈ $0.004"); hover for DeepSeek tokens and speech-to-text minutes. The live transcript window shows the running total.
- Live test (notes, email and one question per sample):

```sh
cd Packages/TacitKit && TACIT_LIVE_TESTS=1 swift test --filter PostCallLiveTests
```

## When things go wrong

- If transcription drops mid-call, Tacit reconnects on its own and the pill shows RECONNECTING. Speech during the gap isn't captured.
- Offline: Start Call refuses with a clear message; during a call the pill shows OFFLINE and transcription resumes when the network is back.
- Rejected keys, empty DeepSeek or AssemblyAI balances, rate limits and outages are named in plain words on the card or in the call's notes.
- Debug: `-debugDropSTT 20` drops the Them stream 20 s into a live call; `-debugPreviewOverlay YES -debugConnectionBadge reconnecting|offline` shows the badges.

## Before a call

- Menu bar → New Call… (⌘N): pick the call type, who it's with, and type or dictate a brief (on device). Notes from earlier calls with the same person or company show under "From previous calls" and go to the advice model with the brief.
- Meeting detection (Settings → General → Detect meetings): when a meeting app or browser holds the mic for about 6 seconds, an offer appears where the pill sits: Start, Brief…, or Not Now.
- Debug launch options: `-debugMeetingPrompt Zoom` shows the offer, `-debugOpenWindow precall` opens New Call, `-debugNextCall "Name|Company|Brief"` pre-fills it.
- Live test for dictation and mic detection: `TACIT_LIVE_TESTS=1 swift test --filter DictationLiveTests`
