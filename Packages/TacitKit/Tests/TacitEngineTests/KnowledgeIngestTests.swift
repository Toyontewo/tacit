import AppKit
import CoreGraphics
import CoreText
import Foundation
@testable import TacitEngine
import Testing

@Suite("Knowledge ingestion")
struct KnowledgeIngestTests {
    @Test func extractsTextMarkdownAndCSV() throws {
        let text = try temporaryFile("note.txt", contents: "This plain text document has enough useful letters for extraction.")
        #expect(try DocumentTextExtractor.extract(from: text).title == "note")

        let markdown = try temporaryFile("guide.md", contents: "# Getting Started\n\nUse a [booking page](https://example.com) today. ![logo](logo.png) This sentence gives the extractor enough letters to accept it.")
        let extracted = try DocumentTextExtractor.extract(from: markdown)
        #expect(extracted.title == "Getting Started")
        #expect(extracted.text.contains("booking page"))
        #expect(!extracted.text.contains("https://example.com"))
        #expect(!extracted.text.contains("logo.png"))

        let csv = try temporaryFile("leads.csv", contents: "name,status\nAcme,open\nThis row contains enough ordinary letters for a valid extraction.")
        #expect((try DocumentTextExtractor.extract(from: csv)).text.contains("Acme"))
    }

    @Test func extractsRichTextAndDOCX() throws {
        let source = NSAttributedString(string: "A formatted document contains enough readable letters for this extraction test.")
        let rtf = try temporaryFile("brief.rtf", data: try source.data(from: NSRange(location: 0, length: source.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]))
        let docx = try temporaryFile("brief.docx", data: try source.data(from: NSRange(location: 0, length: source.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML]))
        #expect((try DocumentTextExtractor.extract(from: rtf)).text.contains("formatted document"))
        #expect((try DocumentTextExtractor.extract(from: docx)).text.contains("formatted document"))
    }

    @Test func extractsPDFAndHTML() throws {
        let pdf = try temporaryPDF(named: "report.pdf", text: "The generated PDF includes enough readable letters for extraction coverage.")
        #expect((try DocumentTextExtractor.extract(from: pdf)).text.contains("generated PDF"))

        let html = try temporaryFile("page.html", contents: "<html><head><title>Helpful &amp; Clear</title><style>ignored { color: red; }</style></head><body><script>window.bad = true;</script><p>Fish &amp; chips cost &#36;20 and this paragraph has enough letters for testing.</p></body></html>")
        let extracted = try DocumentTextExtractor.extract(from: html)
        #expect(extracted.title == "Helpful & Clear")
        #expect(extracted.text.contains("Fish & chips cost $20"))
        #expect(!extracted.text.contains("window.bad"))
    }

    @Test func rejectsUnsupportedAndEmptyFiles() throws {
        let unsupported = try temporaryFile("image.png", contents: "This would otherwise have enough letters to be a document.")
        #expect(throws: DocumentTextExtractor.ExtractError.unsupported("png")) {
            try DocumentTextExtractor.extract(from: unsupported)
        }
        let empty = try temporaryFile("empty.txt", contents: "123 !?\n")
        #expect(throws: DocumentTextExtractor.ExtractError.empty) {
            try DocumentTextExtractor.extract(from: empty)
        }
    }

    @Test func chunksTextWithHeadingsOverlapAndStableIndexes() {
        let chunker = TextChunker(targetCharacters: 120, maxCharacters: 180, overlapCharacters: 100)
        let short = chunker.chunks(of: "This short paragraph has enough letters to become one useful chunk of content.")
        #expect(short.count == 1)

        let text = "# Setup\n\nFirst sentence has enough descriptive words to be useful. Second sentence also has enough descriptive words for overlap. Third sentence gives the paragraph more content before another break.\n\nFourth sentence continues with enough useful language for a separate chunk. Fifth sentence finishes the section with enough letters to preserve.\n\n# Support\n\nSupport details contain enough letters for one meaningful chunk after the heading."
        let chunks = chunker.chunks(of: text)
        #expect(chunks.allSatisfy { $0.text.count <= 180 })
        #expect(chunks.map(\.index) == Array(chunks.indices))
        #expect(chunks.contains { $0.heading == "Setup" })
        #expect(chunks.contains { $0.heading == "Support" })
        #expect(chunks.dropFirst().contains { $0.text.contains("Second sentence also has enough descriptive words for overlap.") })
        #expect(chunks == chunker.chunks(of: text))

        let tiny = chunker.chunks(of: "Small bit.\n\nThis paragraph has enough useful letters to remain after filtering and make one valid chunk.")
        #expect(tiny.count == 1)
    }

    private func temporaryFile(_ name: String, contents: String) throws -> URL {
        try temporaryFile(name, data: Data(contents.utf8))
    }

    private func temporaryFile(_ name: String, data: Data) throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: name)
        try data.write(to: url)
        return url
    }

    private func temporaryPDF(named name: String, text: String) throws -> URL {
        let url = try temporaryFile(name, data: Data())
        var mediaBox = CGRect(x: 0, y: 0, width: 612, height: 792)
        guard let context = CGContext(url as CFURL, mediaBox: &mediaBox, nil) else { throw CocoaError(.fileWriteUnknown) }
        context.beginPDFPage(nil)
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 14)]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
        context.textPosition = CGPoint(x: 50, y: 700)
        CTLineDraw(line, context)
        context.endPDFPage()
        context.closePDF()
        return url
    }
}
