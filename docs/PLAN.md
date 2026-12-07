# Tacit: plan and decisions

Brief: `call-copilot-build-prompt.md`. This file records what was decided and why.

## Decisions (06-12-2026)

| Area | Decision | Why |
|---|---|---|
| Min macOS | 26 | SpeechAnalyzer (on-device STT) needs 26; process taps need 14.2+ |
| Project | XcodeGen (`project.yml`) + local SPM package `TacitKit` | Text-based project, logic testable with `swift test` |
| Live STT | AssemblyAI `universal-streaming-english`, one WebSocket per side, temporary-token auth | Key already owned, ~$0.15/hr per stream. Universal-3.6 Pro selectable in Settings (~$0.45/hr per stream) |
| System audio | Core Audio process tap: all system audio except this app (default) or one app plus its helper processes | Per-app capture needs no screen-recording permission; browsers play audio from helpers |
| Echo | Voice processing (AEC) on the mic, ducking at minimum, plus an `EchoDetector` that flags mic lines matching the other side | AEC alone misses some leakage on laptop speakers |
| On-device STT | Apple SpeechAnalyzer | Free; used for brief dictation and offline fallback |
| LLM | DeepSeek (OpenAI-compatible API, credits already owned) | `deepseek-flash` thinking off for triggers; `deepseek-v4-pro` for advice and post-call. Anthropic/OpenAI providers kept behind the same protocol |
| Storage | GRDB (SQLite + FTS5) | Migrations, full-text search, plain SQL |
| Retrieval | FTS5 (bm25) + mean-pooled `NLContextualEmbedding` vectors, centred on the corpus mean, fused with reciprocal rank | DeepSeek has no embeddings API; corpus is small. Raw vectors score everything 0.8 to 0.9, centring makes them usable |
| Hotkeys | KeyboardShortcuts (sindresorhus) | Configurable global shortcuts |
| Secrets | Keychain generic passwords, service `xyz.toyontewo.Tacit.apikeys` | |

## Open risks
- `sharingType = .none` may not hide the overlay from ScreenCaptureKit on macOS 15+. Checked 06-12-2026 on macOS 27.2.1: the overlay was missing from both `screencapture` and a ScreenCaptureKit display capture. Zoom, Meet and Teams still need checking by hand. The in-app self-test and the "VISIBLE IN SHARE" badge stay as a guard against future macOS changes. Fallback advice: share a single window, not the whole screen.
- Advice latency (06-12-2026, live run of the three samples): request to first suggestion words median 992 ms, p90 1063 ms on `deepseek-flash`. Add about 1.1 s for the AssemblyAI final, so roughly 2.1 s from end of speech. Firing on high-confidence partials would cut the STT part.
- Call transcripts sent to DeepSeek are processed on its servers. Fine for own calls; check before using on calls under client NDAs.
- Retrieval quality (06-12-2026, `docs/sample-knowledge`, 15 passages): top-1 correct for 8 of 10 test lines, about 20 ms per search. Keywords do most of the work; vectors only count alone above 0.35 after centring and are off below 8 passages. Small talk can still match single keywords ("weekend"); the trigger gate keeps most small talk from reaching advice. Vague lines ("what do you offer?") miss. Advice latency with knowledge was unchanged (median about 1.06 s to first words).
- Post-call (06-12-2026, live run of the three samples): notes in about 4.5 s, roughly 700 tokens in and 250 to 470 out per call. Emails stopped inventing names and deadlines after the rules were tightened, but can still count a question from Them as "agreed" or add a small deliverable. The email is a draft to edit, not to send blind.
- Calls are stored in their own file, `calls.sqlite`, so the knowledge store and call history never contend for one SQLite writer.
- Meeting detection (06-12-2026) reads which processes hold the mic from Core Audio's process list. It knows Zoom, Teams, Slack, Discord, FaceTime, Webex and the main browsers; it can't tell a Google Meet tab from any other site using the mic, so browsers get softer wording. No window titles are read, so no Accessibility or Screen Recording permission is needed.
- Dictation (06-12-2026): `DictationTranscriber` on device, about 0.3 to 0.9 s to transcribe a spoken sentence from a file. Tested with `say` output, which it mishears in places ("weekend" became "we can"); real voices should do better.
- Deal memory matches by company when both calls name one, otherwise by contact name (a first name matches a full name). Only notes from earlier calls are used, capped at 2,500 characters.
- Transcription reconnect (07-12-2026): a dropped AssemblyAI stream is reopened after 1, 2, 4, 8, then every 15 s, waiting while offline. Audio during the gap is lost, not buffered. Rejected keys and empty balances stop the retries. Covered by unit tests for the retry rules; not yet exercised on a real call (the renamed app has no mic permission yet). `-debugDropSTT 20` closes the Them stream 20 s into a live call to test it.
- Cost meter (07-12-2026): DeepSeek cost from list prices (api-docs.deepseek.com/quick_start/pricing, checked 07-12-2026) with off-peak at half price and cache hits at the cache rate; Chinese public holidays aren't modelled, so some off-peak calls read high. AssemblyAI cost is connected seconds per side times the model's hourly rate. A simulated sales call cost about $0.004 in DeepSeek tokens for advice, notes and email.
- Ad-hoc signing: macOS may re-ask for permissions and Keychain access after rebuilds until a free Apple ID team is set in Xcode.

## Phase status
- [x] 1. Skeleton: menu bar, main window shell, settings, Keychain API keys with live validation, permissions onboarding
- [x] 2. Audio + transcript: mic + system tap, AssemblyAI streams, live transcript window with latency, fixture export
- [x] 3. Overlay: pill, advice card (preview data), progress rail, ask box, global hotkeys, screen-share hiding + self-test
- [x] 4. Advice engine: call-type JSON configs + editor, local trigger gate, streamed DeepSeek cards, stage tracking, throttle + dedupe, simulation mode
- [x] 5. Knowledge base: import (PDF, Word, RTF, Markdown, text, HTML, CSV), chunking, on-device embeddings, FTS5 + vector hybrid search, tag filtering per call type, notes in advice prompts
- [x] 6. Post-call: calls saved on end (live and simulated), notes on DeepSeek V4 Pro, auto-drafted follow-up email, ask-about-meeting chat, acted-on advice tracking, call history, Markdown export
- [x] 7. Meeting detection (Core Audio mic users, no extra permission), New Call window with brief, on-device dictation (SpeechAnalyzer), deal memory from earlier calls' notes
- [x] 8. Polish (07-12-2026): renamed to Tacit (data, keys and settings moved on first launch), app and menu bar icons, transcription reconnect with backoff, offline state, plain-English API errors, per-call cost meter, dark mode check, launch at login
