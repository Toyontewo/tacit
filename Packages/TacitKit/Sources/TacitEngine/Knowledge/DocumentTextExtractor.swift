import AppKit
import Foundation
import PDFKit

public enum DocumentTextExtractor {
    public static let supportedExtensions: Set<String> = [
        "txt", "md", "markdown", "rtf", "docx", "pdf", "html", "htm", "csv"
    ]

    public struct Extracted: Equatable, Sendable {
        public var title: String
        public var text: String

        public init(title: String, text: String) {
            self.title = title
            self.text = text
        }
    }

    public enum ExtractError: Error, LocalizedError, Equatable {
        case unsupported(String)
        case unreadable(String)
        case empty

        public var errorDescription: String? {
            switch self {
            case .unsupported(let ext): "Unsupported file type: \(ext)"
            case .unreadable(let reason): "Could not read document: \(reason)"
            case .empty: "The document contains no usable text."
            }
        }
    }

    public static func extract(from url: URL) throws -> Extracted {
        let ext = url.pathExtension.lowercased()
        guard supportedExtensions.contains(ext) else { throw ExtractError.unsupported(ext) }

        let extracted: (text: String, preferredTitle: String?)
        do {
            switch ext {
            case "txt", "md", "markdown", "csv":
                extracted = (cleanMarkdown(try readText(at: url)), nil)
            case "rtf":
                extracted = (try attributedText(at: url, type: .rtf), nil)
            case "docx":
                extracted = (try attributedText(at: url, type: .officeOpenXML), nil)
            case "pdf":
                guard let document = PDFDocument(url: url) else {
                    throw ExtractError.unreadable("invalid PDF")
                }
                extracted = (document.string ?? "", document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String)
            case "html", "htm":
                let html = try readText(at: url)
                extracted = (cleanHTML(html), htmlTitle(in: html))
            default:
                throw ExtractError.unsupported(ext)
            }
        } catch let error as ExtractError {
            throw error
        } catch {
            throw ExtractError.unreadable(error.localizedDescription)
        }

        let text = normalise(extracted.text)
        guard letterCount(in: text) >= 20 else { throw ExtractError.empty }

        let title = normalise(extracted.preferredTitle ?? markdownTitle(in: text) ?? url.deletingPathExtension().lastPathComponent)
        return Extracted(title: title, text: text)
    }

    private static func readText(at url: URL) throws -> String {
        var encoding: String.Encoding = .utf8
        return try String(contentsOf: url, usedEncoding: &encoding)
    }

    private static func attributedText(at url: URL, type: NSAttributedString.DocumentType) throws -> String {
        try NSAttributedString(url: url, options: [.documentType: type], documentAttributes: nil).string
    }

    private static func cleanMarkdown(_ text: String) -> String {
        let withoutImages = replacing("!\\[[^\\]]*\\]\\([^)]*\\)", in: text, with: "")
        return replacing("\\[([^\\]]+)\\]\\([^)]*\\)", in: withoutImages, with: "$1")
    }

    private static func cleanHTML(_ html: String) -> String {
        let withoutBlocks = replacing("(?is)<(script|style)\\b[^>]*>.*?</\\1\\s*>", in: html, with: "")
        let withBreaks = replacing("(?i)</?(br|p|div|h[1-6]|li|tr)[^>]*>", in: withoutBlocks, with: "\n")
        return decodeEntities(replacing("(?s)<[^>]+>", in: withBreaks, with: " "))
    }

    private static func htmlTitle(in html: String) -> String? {
        guard let match = firstMatch("(?is)<title\\b[^>]*>(.*?)</title\\s*>", in: html, group: 1) else { return nil }
        return decodeEntities(replacing("(?s)<[^>]+>", in: match, with: " "))
    }

    private static func markdownTitle(in text: String) -> String? {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .first { $0.hasPrefix("# ") }
            .map { String($0.dropFirst(2)) }
    }

    private static func decodeEntities(_ text: String) -> String {
        var result = text
        ["&amp;": "&", "&lt;": "<", "&gt;": ">", "&quot;": "\"", "&#39;": "'", "&nbsp;": " "].forEach {
            result = result.replacingOccurrences(of: $0.key, with: $0.value)
        }
        let pattern = "&#(x[0-9A-Fa-f]+|[0-9]+);"
        let regex = try? NSRegularExpression(pattern: pattern)
        let matches = regex?.matches(in: result, range: NSRange(result.startIndex..., in: result)) ?? []
        for match in matches.reversed() {
            guard let range = Range(match.range, in: result), let valueRange = Range(match.range(at: 1), in: result) else { continue }
            let value = String(result[valueRange])
            let number = value.hasPrefix("x") ? Int(value.dropFirst(), radix: 16) : Int(value)
            if let number, let scalar = UnicodeScalar(number) {
                result.replaceSubrange(range, with: String(Character(scalar)))
            }
        }
        return result
    }

    private static func normalise(_ text: String) -> String {
        let unixLines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let spaced = replacing("[ \\t]+", in: unixLines, with: " ")
        return replacing("\\n[ \\t]*\\n(?:[ \\t]*\\n)+", in: spaced, with: "\n\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func letterCount(in text: String) -> Int {
        text.unicodeScalars.count(where: CharacterSet.letters.contains)
    }

    private static func replacing(_ pattern: String, in text: String, with replacement: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: replacement)
    }

    private static func firstMatch(_ pattern: String, in text: String, group: Int) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: group), in: text) else { return nil }
        return String(text[range])
    }
}
