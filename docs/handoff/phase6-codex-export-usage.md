# Handoff: call Markdown export + "acted on" detection (phase 6)

You're working in the Tacit repo (native macOS app, Swift 6 strict concurrency, macOS 26 minimum, local SPM package at `Packages/TacitKit`). Claude is building the rest of phase 6 in the same checkout at the same time: call storage, summary/email/chat generation and the UI. Stay strictly inside the files listed below.

## Files you own (create these, touch nothing else)

- `Packages/TacitKit/Sources/TacitEngine/PostCall/CallMarkdownExporter.swift`
- `Packages/TacitKit/Sources/TacitEngine/PostCall/AdviceUsageDetector.swift`
- `Packages/TacitKit/Tests/TacitEngineTests/PostCallExportTests.swift`

Do not edit `Package.swift`, `project.yml`, any existing source or test file, or `.gitignore`. Don't run `xcodegen` or `xcodebuild`. Don't add dependencies. Don't commit.

## Input models (already written, read only)

`Packages/TacitKit/Sources/TacitCore/PostCall/CallRecord.swift`: `CallRecord`, `CallRecord.Card`, `CallRecord.Notes`, `CallSummary` (+ `ActionItem`, `Section`), `ChatMessage`, `TokenUsage`.
`Packages/TacitKit/Sources/TacitCore/Speech/Transcript.swift`: `Utterance` (`speaker` `.me`/`.them`, `text`, `startMs`, `endMs`, `isLikelyEcho`).

## API (Claude's code calls exactly this; keep the signatures)

```swift
// CallMarkdownExporter.swift
import TacitCore
import Foundation

public enum CallMarkdownExporter {
    /// Whole call as Markdown. Deterministic for a given record and time zone.
    public static func markdown(for record: CallRecord, timeZone: TimeZone = .current) -> String
    /// Safe file name, e.g. "06-12-2026 Sales discovery - Sarah, Smile Dental.md".
    /// Date is DD-MM-YYYY. Strip / \ : * ? " < > | and newlines; collapse spaces; max 120 chars before ".md".
    public static func fileName(for record: CallRecord, timeZone: TimeZone = .current) -> String
}

// AdviceUsageDetector.swift
import TacitCore

public enum AdviceUsageDetector {
    /// Returns `cards` with `actedOn` set on every card.
    public static func mark(_ cards: [CallRecord.Card], transcript: [Utterance], windowMs: Int = 30_000) -> [CallRecord.Card]
    /// 0...1: how much of the suggestion's content shows up in what I said.
    public static func similarity(suggestion: String, said: String) -> Double
}
```

## Markdown layout

```
# <title>

- **Date:** 06-12-2026 14:05 (DD-MM-YYYY HH:mm, 24h, given time zone)
- **Call type:** Sales discovery
- **Duration:** 31 min   (under 1 min: "<1 min"; 60+ min: "1 h 05 min")
- **Simulated:** yes   (only when isSimulated)

## Summary
<overview>

## Key moments / ## Decisions / ## Concerns     (bullets; omit a heading whose list is empty)

## Action items
- [ ] **Me:** Send the one-page summary (due Friday)    ("(due …)" only when due != nil)

## Next steps   (bullets, omit when empty)

## <section.title>   (one per summary.sections, bullets, omit empty)

## Follow-up email   (only when followUpEmail is non-empty; put the email in a blockquote, every line prefixed "> ", blank lines as ">")

## Advice shown
- 03:12 · *Objection: price* · "suggestion text" ✓ used       ("✓ used" only when actedOn == true)

## Stages
- [x] Rapport
- [ ] Budget          (from stages / stagesCovered; omit when stages empty)

## Transcript
**[00:04] You:** text
**[00:09] Them:** text
```

- Notes `.pending`: under "## Summary" write `_Notes not generated yet._`; `.failed(msg)`: `_Notes failed: msg_`. Skip the summary-derived headings in both cases.
- Timestamps are mm:ss from `startMs` (hh:mm:ss past an hour).
- Transcript and acted-on checks use `spokenLines` (echo lines dropped).
- Speaker labels: `Speaker.label` ("You" / "Them").
- Escape nothing fancy, but a transcript line that starts with `#` or `-` must not become a heading or bullet (it sits after the bold label, so it's fine; just don't put text at line start).
- Chat messages are not exported.

## Acted-on heuristic

A card counts as acted on when one of my (`.me`, non-echo) utterances that **starts** within `[card.atMs - 2_000, card.atMs + windowMs]` has `similarity >= 0.35` **and** shares at least 3 content words with the suggestion. (The 2 s grace covers me starting to speak while the card was still streaming.)

`similarity`:
- lower-case, split on non-letters/digits, drop words of 2 letters or fewer and a stopword list (the, and, you, your, that, this, with, for, what, how, are, was, have, has, would, could, can, our, any, about, just, then, them, they, there, here, into, from, when, where, will, did, does, its, it's, i'm, we're, so, if, be, of, to, in, on, at, or, as, an, is, it).
- light stemming: strip a trailing "ing", "ed", "es", "s" when the remaining word has 3+ letters.
- result = |suggestion words ∩ said words| / |suggestion words| using unique words. 0 when the suggestion has no content words.

Cards whose origin is "preview" are always `actedOn = false`.

## Tests (Swift Testing, `PostCallExportTests.swift`)

Cover at least: full export with all sections; pending and failed notes; empty lists omit headings; follow-up email blockquote; duration formats (<1 min, 31 min, 1 h 05 min); timestamp over an hour; echo lines excluded; file name sanitising and DD-MM-YYYY; acted-on true for a paraphrase inside the window, false when outside the window, false for a "them" line, false with fewer than 3 shared words, grace period before `atMs`; similarity stemming and stopwords. Use a fixed `TimeZone(identifier: "Europe/London")` and fixed dates.

Run:

```sh
cd Packages/TacitKit
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --scratch-path .build-codex --filter PostCallExport
```

GRDB is already cached; if the first build is slow it's compiling, not stuck.

## When done

Print: files changed, test command, pass/fail count, anything you deviated from in this spec and why.
