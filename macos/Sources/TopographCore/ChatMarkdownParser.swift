import Foundation

public struct ChatNumberedListItem: Equatable, Sendable {
    public let number: String
    public let text: String

    public init(number: String, text: String) {
        self.number = number
        self.text = text
    }
}

public enum ChatMarkdownBlock: Equatable, Sendable, Identifiable {
    case heading(id: String, level: Int, text: String)
    case paragraph(id: String, text: String)
    case bulletList(id: String, items: [String])
    case numberedList(id: String, items: [ChatNumberedListItem])
    case blockquote(id: String, text: String)
    case codeBlock(id: String, language: String, code: String)
    case divider(id: String)

    public var id: String {
        switch self {
        case .heading(let id, _, _),
             .paragraph(let id, _),
             .bulletList(let id, _),
             .numberedList(let id, _),
             .blockquote(let id, _),
             .codeBlock(let id, _, _),
             .divider(let id):
            return id
        }
    }
}

/// Lightweight streaming-safe Markdown parser & workspace-file reference extractor
/// tailored for Topograph's Branch Chat UI.
public enum ChatMarkdownParser {
    private static let headingRegex = try! NSRegularExpression(pattern: #"^(#{1,4})\s+(.+?)\s*#*\s*$"#)
    private static let bulletRegex = try! NSRegularExpression(pattern: #"^\s*[-*•]\s+(.+)$"#)
    private static let numberedRegex = try! NSRegularExpression(pattern: #"^\s*(\d+)[.)]\s+(.+)$"#)
    private static let dividerRegex = try! NSRegularExpression(pattern: #"^\s*(?:---+|===+|\*\*\*+)\s*$"#)
    private static let backtickPathRegex = try! NSRegularExpression(pattern: #"`([^`\n]+)`"#)
    private static let rawPathTokenRegex = try! NSRegularExpression(pattern: #"(?:[A-Za-z0-9._-]+/)+[A-Za-z0-9._-]+\.[A-Za-z0-9]{1,8}"#)

    public static func parse(_ rawText: String) -> [ChatMarkdownBlock] {
        let normalized = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var blocks: [ChatMarkdownBlock] = []
        var paragraphLines: [String] = []
        var bulletItems: [String] = []
        var numberedItems: [ChatNumberedListItem] = []
        var quoteLines: [String] = []

        var inCodeFence = false
        var codeLanguage = ""
        var codeLines: [String] = []

        func nextID(_ prefix: String) -> String {
            "\(prefix)-\(blocks.count)"
        }

        func flushParagraph() {
            guard !paragraphLines.isEmpty else { return }
            let joined = paragraphLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            paragraphLines.removeAll(keepingCapacity: true)
            if !joined.isEmpty {
                blocks.append(.paragraph(id: nextID("p"), text: joined))
            }
        }

        func flushBullets() {
            guard !bulletItems.isEmpty else { return }
            let copy = bulletItems
            bulletItems.removeAll(keepingCapacity: true)
            blocks.append(.bulletList(id: nextID("ul"), items: copy))
        }

        func flushNumbered() {
            guard !numberedItems.isEmpty else { return }
            let copy = numberedItems
            numberedItems.removeAll(keepingCapacity: true)
            blocks.append(.numberedList(id: nextID("ol"), items: copy))
        }

        func flushQuote() {
            guard !quoteLines.isEmpty else { return }
            let joined = quoteLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            quoteLines.removeAll(keepingCapacity: true)
            if !joined.isEmpty {
                blocks.append(.blockquote(id: nextID("q"), text: joined))
            }
        }

        func flushAllNonCode() {
            flushParagraph()
            flushBullets()
            flushNumbered()
            flushQuote()
        }

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // Handle fenced code blocks (streaming-safe: unclosed fences flush at EOF)
            if trimmed.hasPrefix("```") {
                if inCodeFence {
                    blocks.append(.codeBlock(
                        id: nextID("code"),
                        language: codeLanguage,
                        code: codeLines.joined(separator: "\n")
                    ))
                    inCodeFence = false
                    codeLanguage = ""
                    codeLines.removeAll(keepingCapacity: true)
                } else {
                    flushAllNonCode()
                    inCodeFence = true
                    codeLanguage = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces).lowercased()
                    codeLines.removeAll(keepingCapacity: true)
                }
                continue
            }

            if inCodeFence {
                codeLines.append(line)
                continue
            }

            if trimmed.isEmpty {
                flushAllNonCode()
                continue
            }

            let ns = line as NSString
            let fullRange = NSRange(location: 0, length: ns.length)

            if dividerRegex.firstMatch(in: line, range: fullRange) != nil {
                flushAllNonCode()
                blocks.append(.divider(id: nextID("hr")))
                continue
            }

            if let match = headingRegex.firstMatch(in: line, range: fullRange), match.numberOfRanges >= 3 {
                flushAllNonCode()
                let level = ns.substring(with: match.range(at: 1)).count
                let headingText = ns.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
                blocks.append(.heading(id: nextID("h"), level: level, text: headingText))
                continue
            }

            if trimmed.hasPrefix(">") {
                flushParagraph()
                flushBullets()
                flushNumbered()
                var after = String(trimmed.dropFirst())
                if after.hasPrefix(" ") { after.removeFirst() }
                quoteLines.append(after)
                continue
            }

            if let match = bulletRegex.firstMatch(in: line, range: fullRange), match.numberOfRanges >= 2 {
                flushParagraph()
                flushNumbered()
                flushQuote()
                bulletItems.append(ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces))
                continue
            }

            if let match = numberedRegex.firstMatch(in: line, range: fullRange), match.numberOfRanges >= 3 {
                flushParagraph()
                flushBullets()
                flushQuote()
                let num = ns.substring(with: match.range(at: 1))
                let text = ns.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
                numberedItems.append(ChatNumberedListItem(number: num, text: text))
                continue
            }

            flushBullets()
            flushNumbered()
            flushQuote()
            paragraphLines.append(line)
        }

        if inCodeFence {
            blocks.append(.codeBlock(
                id: nextID("code"),
                language: codeLanguage,
                code: codeLines.joined(separator: "\n")
            ))
        }
        flushAllNonCode()
        return blocks
    }

    /// Extracts valid, unique workspace-relative file paths referenced in tool summaries or Markdown text.
    public static func extractReferencedWorkspaceFiles(
        text: String,
        toolSummaries: [String],
        validRelativePaths: Set<String>,
        limit: Int = 10
    ) -> [String] {
        guard !validRelativePaths.isEmpty, limit > 0 else { return [] }

        var seen = Set<String>()
        var results: [String] = []

        func matchCandidate(_ raw: String) -> String? {
            let trimmed = raw
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'()[]{}.,;:"))
            guard !trimmed.isEmpty else { return nil }

            // Strip trailing :line or #anchor suffix
            let cleanBase: String = {
                if let hash = trimmed.firstIndex(of: "#") {
                    return String(trimmed[..<hash])
                }
                if let colon = trimmed.lastIndex(of: ":") {
                    let tail = trimmed[trimmed.index(after: colon)...]
                    if !tail.isEmpty && tail.allSatisfy({ $0.isNumber || $0 == "-" }) {
                        return String(trimmed[..<colon])
                    }
                }
                return trimmed
            }()

            var rel = cleanBase
            while rel.hasPrefix("./") { rel = String(rel.dropFirst(2)) }
            if validRelativePaths.contains(rel) {
                return rel
            }

            // Suffix-match absolute paths emitted by tools (e.g. /Users/.../credits/flow.puml)
            if rel.hasPrefix("/") {
                let candidates = validRelativePaths.filter { rel.hasSuffix("/" + $0) }
                return candidates.max(by: { $0.count < $1.count })
            }
            return nil
        }

        func appendIfValid(_ raw: String) {
            guard results.count < limit,
                  let matched = matchCandidate(raw),
                  seen.insert(matched).inserted else { return }
            results.append(matched)
        }

        // 1. Prioritize tool summaries (files actually touched/read by the agent)
        for summary in toolSummaries {
            appendIfValid(summary)
        }

        // 2. Scan backticked spans in assistant text
        let ns = text as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        for m in backtickPathRegex.matches(in: text, range: fullRange) where m.numberOfRanges >= 2 {
            appendIfValid(ns.substring(with: m.range(at: 1)))
        }

        // 3. Scan explicit relative path tokens (e.g. credits/flow.puml)
        for m in rawPathTokenRegex.matches(in: text, range: fullRange) {
            appendIfValid(ns.substring(with: m.range))
        }

        return results
    }
}
