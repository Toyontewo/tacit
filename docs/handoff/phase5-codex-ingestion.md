# Handoff: knowledge ingestion (text extraction + chunking)

You're working in the Tacit repo (native macOS app, Swift 6 strict concurrency, macOS 26 minimum, local SPM package at `Packages/TacitKit`). Another agent (Claude) is building the rest of phase 5 in the same checkout at the same time: the SQLite store, embeddings, retrieval and UI. To avoid collisions, stay strictly inside the files listed below.

## Files you own (create these, touch nothing else)

- `Packages/TacitKit/Sources/TacitEngine/Knowledge/DocumentTextExtractor.swift`
- `Packages/TacitKit/Sources/TacitEngine/Knowledge/TextChunker.swift`
- `Packages/TacitKit/Tests/TacitEngineTests/KnowledgeIngestTests.swift`
- `docs/sample-knowledge/*.md` (sample documents, see below)

Do not edit `Package.swift`, `project.yml`, any existing source or test file, or `.gitignore`. Don't run `xcodegen` or `xcodebuild`. Don't add dependencies. Don't commit.

## API (Claude's code will call exactly this, keep the signatures)

```swift
// DocumentTextExtractor.swift
import Foundation

public enum DocumentTextExtractor {
    /// Lower-case file extensions the extractor accepts.
    public static let supportedExtensions: Set<String>   // txt, md, markdown, rtf, docx, pdf, html, htm, csv

    public struct Extracted: Equatable, Sendable {
        public var title: String
        public var text: String
    }

    public enum ExtractError: Error, LocalizedError, Equatable {
        case unsupported(String)   // the extension
        case unreadable(String)    // a short human reason
        case empty                 // no usable text (e.g. scanned PDF)
    }

    /// Synchronous; callers run it off the main actor. Must not touch AppKit/WebKit main-thread-only APIs.
    public static func extract(from url: URL) throws -> Extracted
}

// TextChunker.swift
public struct TextChunk: Equatable, Sendable {
    public var index: Int          // 0-based position in the document
    public var text: String
    public var heading: String?    // nearest Markdown heading above this chunk, without the #s
}

public struct TextChunker: Sendable {
    public var targetCharacters: Int = 900
    public var maxCharacters: Int = 1400
    public var overlapCharacters: Int = 150
    public init(targetCharacters: Int = 900, maxCharacters: Int = 1400, overlapCharacters: Int = 150)
    public func chunks(of text: String) -> [TextChunk]
}
```

## Behaviour

Extraction:
- txt, md, markdown, csv: read as UTF-8, falling back to other encodings Foundation can detect. Keep Markdown heading lines (`# ...`) since the chunker uses them. Turn `[text](url)` into `text`, drop images `![...](...)`.
- rtf, docx: `NSAttributedString(url:options:documentAttributes:)` with `.documentType` `.rtf` / `.officeOpenXML`. Plain string out.
- pdf: PDFKit `PDFDocument(url:)?.string`. Title from the PDF's title attribute if present.
- html/htm: don't use NSAttributedString HTML import (it needs the main thread). Strip `<script>`/`<style>` blocks and tags, decode the common entities (`&amp; &lt; &gt; &quot; &#39; &nbsp;` and numeric ones), use `<title>` as the title if present.
- Normalise whitespace: CRLF to LF, collapse runs of spaces/tabs, at most one blank line in a row, trim.
- Title: first `# ` heading for Markdown, PDF/HTML title when present, otherwise the file name without extension.
- Throw `.empty` when the result has fewer than 20 letters. Throw `.unsupported(ext)` for other extensions.

Chunking:
- Split into paragraphs on blank lines. A Markdown heading line starts a new chunk and sets `heading` for following chunks (heading text not repeated as body unless it's the only content).
- Pack whole paragraphs up to `targetCharacters`. A paragraph longer than `maxCharacters` is split on sentence boundaries; a single sentence longer than `maxCharacters` is hard-split on whitespace.
- Each chunk after the first in the same section starts with up to `overlapCharacters` of trailing whole sentences from the previous chunk.
- Drop chunks with fewer than 40 letters. Indexes are contiguous after dropping.
- Deterministic: the same input always gives the same chunks.

## Tests (Swift Testing: `import Testing`, `@Suite`, `@Test`, `#expect`, `#require`)

Write files to a temp directory in the tests. Cover at least:
- each format: txt, md (links/images cleaned, title from heading), rtf and docx (create them with `NSAttributedString.data(from:documentAttributes:)`), pdf (generate a one-page PDF with Core Graphics/Core Text), html (scripts stripped, entities decoded, title)
- unsupported extension and empty/near-empty file errors
- chunker: short text gives one chunk; long text respects max size; headings set `heading`; overlap present between consecutive chunks; tiny fragments dropped; indexes contiguous; deterministic

Run them from `Packages/TacitKit` with a separate build directory so you don't fight Claude's builds:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test --scratch-path .build-codex --filter KnowledgeIngest
```

## Sample knowledge documents (`docs/sample-knowledge/`)

Five short Markdown files (150-400 words each) for a small AI automation agency, used to test retrieval and demo the knowledge base. Start each with a line `> SAMPLE DOCUMENT: replace with your own.` and use clearly round, made-up numbers.
- `pricing.md`: three packages (starter automation, lead handling system, custom build) with price ranges, what's included, monthly support.
- `objections.md`: common objections (too expensive, tried chatbots before, need to ask my partner, can do it in-house with Zapier, data privacy) with short responses.
- `case-study-dental.md`: a dental clinic that missed weekend enquiries; what was built (instant replies, booking link, Dentally sync), results.
- `services.md`: what the agency does and doesn't do.
- `integrations.md`: notes on HubSpot (Starter plan API limits, dedupe), Zapier task limits, Google Sheets, Dentally, EU data hosting options.

Write the copy plainly: no em dashes, no hype words.

## When done

Reply with the test command output (pass/fail counts) and any decisions you made that differ from this spec.
