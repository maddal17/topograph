import Foundation

public enum EditorLineMoveDirection: String, Sendable {
    case up
    case down
}

public enum EditorTextUtilityAction: String, Sendable {
    case indent
    case dedent
    case toggleComment
    case duplicateLine
    case moveLineUp
    case moveLineDown
}

public struct EditorTextEditResult: Sendable, Equatable {
    public let replacementRange: NSRange
    public let replacementText: String
    public let newSelectedRange: NSRange

    public init(replacementRange: NSRange, replacementText: String, newSelectedRange: NSRange) {
        self.replacementRange = replacementRange
        self.replacementText = replacementText
        self.newSelectedRange = newSelectedRange
    }
}

public enum EditorTextUtilities {
    public static func indentSelection(
        in text: String,
        selectedRange rawRange: NSRange,
        indentUnit: String = "  "
    ) -> EditorTextEditResult {
        let ns = text as NSString
        let range = clamp(rawRange, length: ns.length)
        let blockRange = lineBlockRange(ns: ns, range: range)
        let blockText = ns.substring(with: blockRange)
        let (lines, trailing) = splitPreservingTrailingNewline(blockText)
        let sep = trailing == "\r\n" ? "\r\n" : "\n"
        let unitLen = (indentUnit as NSString).length

        let transformed = lines.map { line in
            line.isEmpty && lines.count > 1 ? line : indentUnit + line
        }
        let replacement = transformed.joined(separator: sep) + trailing
        let addedCount = transformed.enumerated().filter { i, l in !(l.isEmpty && lines.count > 1) && l != lines[i] }.count
        let newLoc = range.location + (lines.first?.isEmpty == true && lines.count > 1 ? 0 : unitLen)
        let newLen = range.length == 0 ? 0 : max(0, range.length + max(0, addedCount - 1) * unitLen)
        return EditorTextEditResult(
            replacementRange: blockRange,
            replacementText: replacement,
            newSelectedRange: clamp(NSRange(location: newLoc, length: newLen), length: blockRange.location + (replacement as NSString).length)
        )
    }

    public static func dedentSelection(
        in text: String,
        selectedRange rawRange: NSRange,
        indentUnit: String = "  "
    ) -> EditorTextEditResult {
        let ns = text as NSString
        let range = clamp(rawRange, length: ns.length)
        let blockRange = lineBlockRange(ns: ns, range: range)
        let blockText = ns.substring(with: blockRange)
        let (lines, trailing) = splitPreservingTrailingNewline(blockText)
        let sep = trailing == "\r\n" ? "\r\n" : "\n"
        let maxSpaces = max(1, indentUnit.count)

        var removedOnFirst = 0
        var totalRemoved = 0
        var transformed: [String] = []
        for (idx, line) in lines.enumerated() {
            var removeCount = 0
            if line.hasPrefix("\t") {
                removeCount = 1
            } else {
                for ch in line {
                    if ch == " " && removeCount < maxSpaces {
                        removeCount += 1
                    } else {
                        break
                    }
                }
            }
            if idx == 0 { removedOnFirst = removeCount }
            totalRemoved += removeCount
            transformed.append(removeCount > 0 ? String(line.dropFirst(removeCount)) : line)
        }

        let replacement = transformed.joined(separator: sep) + trailing
        let newLoc = max(blockRange.location, range.location - removedOnFirst)
        let newLen = range.length == 0 ? 0 : max(0, range.length - max(0, totalRemoved - removedOnFirst))
        return EditorTextEditResult(
            replacementRange: blockRange,
            replacementText: replacement,
            newSelectedRange: NSRange(location: newLoc, length: newLen)
        )
    }

    public static func toggleLineComment(
        in text: String,
        selectedRange rawRange: NSRange,
        mode: DiagramDocumentMode,
        jsonFlavor: StructuredDataFlavor = .json
    ) -> EditorTextEditResult {
        let ns = text as NSString
        let range = clamp(rawRange, length: ns.length)
        let blockRange = lineBlockRange(ns: ns, range: range)
        let blockText = ns.substring(with: blockRange)
        let (lines, trailing) = splitPreservingTrailingNewline(blockText)
        let sep = trailing == "\r\n" ? "\r\n" : "\n"

        // Block-comment formats (XML / Markdown)
        if mode == .bpmn || mode == .whiteboard || mode == .markdown {
            let trimmed = lines.joined(separator: sep).trimmingCharacters(in: .whitespaces)
            let replacementBody: String
            if trimmed.hasPrefix("<!--") && trimmed.hasSuffix("-->") && trimmed.count >= 7 {
                let start = trimmed.index(trimmed.startIndex, offsetBy: 4)
                let end = trimmed.index(trimmed.endIndex, offsetBy: -3)
                replacementBody = String(trimmed[start..<end]).trimmingCharacters(in: .whitespaces)
            } else {
                replacementBody = "<!-- \(lines.joined(separator: sep)) -->"
            }
            let replacement = replacementBody + trailing
            return EditorTextEditResult(
                replacementRange: blockRange,
                replacementText: replacement,
                newSelectedRange: NSRange(location: blockRange.location, length: (replacementBody as NSString).length)
            )
        }

        let prefix: String
        switch mode {
        case .plantUML:
            prefix = "' "
        case .mermaid:
            prefix = "%% "
        case .likeC4:
            prefix = "// "
        case .sqlDDL:
            prefix = "-- "
        case .jsonData:
            switch jsonFlavor {
            case .yaml, .http, .toml, .ini:
                prefix = "# "
            default:
                prefix = "// "
            }
        case .swagger:
            prefix = text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") ? "// " : "# "
        default:
            prefix = "// "
        }

        let bareToken = prefix.trimmingCharacters(in: .whitespaces)
        let nonEmpty = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let allCommented = !nonEmpty.isEmpty && nonEmpty.allSatisfy {
            let t = $0.trimmingCharacters(in: .whitespaces)
            return t.hasPrefix(bareToken)
        }

        let transformed = lines.map { line -> String in
            if line.trimmingCharacters(in: .whitespaces).isEmpty && lines.count > 1 {
                return line
            }
            if allCommented {
                let leading = line.prefix(while: { $0 == " " || $0 == "\t" })
                let rest = String(line.dropFirst(leading.count))
                if rest.hasPrefix(prefix) {
                    return String(leading) + String(rest.dropFirst(prefix.count))
                }
                if rest.hasPrefix(bareToken) {
                    return String(leading) + String(rest.dropFirst(bareToken.count))
                }
                return line
            } else {
                return prefix + line
            }
        }

        let replacement = transformed.joined(separator: sep) + trailing
        let contentLen = max(0, (replacement as NSString).length - (trailing as NSString).length)
        let newSel = range.length == 0
            ? NSRange(location: blockRange.location + contentLen, length: 0)
            : NSRange(location: blockRange.location, length: contentLen)
        return EditorTextEditResult(
            replacementRange: blockRange,
            replacementText: replacement,
            newSelectedRange: newSel
        )
    }

    public static func duplicateLineOrSelection(
        in text: String,
        selectedRange rawRange: NSRange
    ) -> EditorTextEditResult {
        let ns = text as NSString
        let range = clamp(rawRange, length: ns.length)

        if range.length > 0 {
            let selText = ns.substring(with: range)
            let replacement = selText + selText
            let selLen = (selText as NSString).length
            return EditorTextEditResult(
                replacementRange: range,
                replacementText: replacement,
                newSelectedRange: NSRange(location: range.location + selLen, length: selLen)
            )
        }

        let lineRange = ns.lineRange(for: range)
        let lineText = ns.substring(with: lineRange)
        let (lines, trailing) = splitPreservingTrailingNewline(lineText)
        let body = lines.joined(separator: "\n")
        let sep = trailing.isEmpty ? "\n" : trailing
        let replacement = body + sep + body + trailing
        let newCaret = range.location + (body as NSString).length + (sep as NSString).length
        return EditorTextEditResult(
            replacementRange: lineRange,
            replacementText: replacement,
            newSelectedRange: NSRange(location: newCaret, length: 0)
        )
    }

    public static func moveLines(
        in text: String,
        selectedRange rawRange: NSRange,
        direction: EditorLineMoveDirection
    ) -> EditorTextEditResult? {
        let ns = text as NSString
        guard ns.length > 0 else { return nil }
        let range = clamp(rawRange, length: ns.length)
        let blockRange = lineBlockRange(ns: ns, range: range)

        let usesCRLF = text.contains("\r\n")
        let sep = usesCRLF ? "\r\n" : "\n"

        switch direction {
        case .up:
            guard blockRange.location > 0 else { return nil }
            let prevLineRange = ns.lineRange(for: NSRange(location: blockRange.location - 1, length: 0))
            let prevRaw = ns.substring(with: prevLineRange)
            let curRaw = ns.substring(with: blockRange)
            let (prevLines, _) = splitPreservingTrailingNewline(prevRaw)
            let (curLines, curTrailing) = splitPreservingTrailingNewline(curRaw)
            let combined = (curLines + prevLines).joined(separator: sep) + curTrailing
            let replaceRange = NSRange(location: prevLineRange.location, length: prevLineRange.length + blockRange.length)
            let shift = (prevLines.joined(separator: sep) + sep as NSString).length
            let newLoc = max(replaceRange.location, range.location - shift)
            let maxEnd = replaceRange.location + (combined as NSString).length
            let safeLoc = min(newLoc, maxEnd)
            let safeLen = min(range.length, max(0, maxEnd - safeLoc))
            return EditorTextEditResult(
                replacementRange: replaceRange,
                replacementText: combined,
                newSelectedRange: NSRange(location: safeLoc, length: safeLen)
            )
        case .down:
            let blockEnd = NSMaxRange(blockRange)
            guard blockEnd < ns.length else { return nil }
            let nextLineRange = ns.lineRange(for: NSRange(location: blockEnd, length: 0))
            let curRaw = ns.substring(with: blockRange)
            let nextRaw = ns.substring(with: nextLineRange)
            let (curLines, _) = splitPreservingTrailingNewline(curRaw)
            let (nextLines, nextTrailing) = splitPreservingTrailingNewline(nextRaw)
            let combined = (nextLines + curLines).joined(separator: sep) + nextTrailing
            let replaceRange = NSRange(location: blockRange.location, length: blockRange.length + nextLineRange.length)
            let shift = (nextLines.joined(separator: sep) + sep as NSString).length
            let maxEnd = replaceRange.location + (combined as NSString).length
            let safeLoc = min(range.location + shift, maxEnd)
            let safeLen = min(range.length, max(0, maxEnd - safeLoc))
            return EditorTextEditResult(
                replacementRange: replaceRange,
                replacementText: combined,
                newSelectedRange: NSRange(location: safeLoc, length: safeLen)
            )
        }
    }

    /// Returns a smart replacement when pressing Return inside a Markdown list or blockquote.
    /// Returns `nil` when normal newline/indent behavior should apply.
    public static func markdownSmartNewline(
        in text: String,
        selectedRange rawRange: NSRange
    ) -> EditorTextEditResult? {
        let ns = text as NSString
        let range = clamp(rawRange, length: ns.length)
        guard range.length == 0 else { return nil }

        let lineRange = ns.lineRange(for: range)
        let lineRaw = ns.substring(with: lineRange)
        let (lines, _) = splitPreservingTrailingNewline(lineRaw)
        let line = lines.first ?? ""
        let cursorInLine = max(0, range.location - lineRange.location)
        let linePrefixToCursor = String(line.utf16.prefix(cursorInLine)) ?? ""
        guard cursorInLine == (line as NSString).length else {
            return nil
        }

        let leadingSpaces = String(linePrefixToCursor.prefix(while: { $0 == " " || $0 == "\t" }))
        let body = String(linePrefixToCursor.dropFirst(leadingSpaces.count))

        // Task list: - [ ] / - [x] / * [ ]
        if body.hasPrefix("- [ ] ") || body.hasPrefix("- [x] ") || body.hasPrefix("- [X] ") || body.hasPrefix("* [ ] ") || body.hasPrefix("* [x] ") {
            let content = String(body.dropFirst(6))
            if content.trimmingCharacters(in: .whitespaces).isEmpty {
                let clearRange = NSRange(location: lineRange.location, length: (line as NSString).length)
                return EditorTextEditResult(replacementRange: clearRange, replacementText: "", newSelectedRange: NSRange(location: lineRange.location, length: 0))
            }
            let marker = body.hasPrefix("*") ? "* [ ] " : "- [ ] "
            let ins = "\n\(leadingSpaces)\(marker)"
            return EditorTextEditResult(replacementRange: range, replacementText: ins, newSelectedRange: NSRange(location: range.location + (ins as NSString).length, length: 0))
        }

        // Unordered list: - / * / +
        for m in ["- ", "* ", "+ "] {
            if body.hasPrefix(m) {
                let content = String(body.dropFirst(m.count))
                if content.trimmingCharacters(in: .whitespaces).isEmpty {
                    let clearRange = NSRange(location: lineRange.location, length: (line as NSString).length)
                    return EditorTextEditResult(replacementRange: clearRange, replacementText: "", newSelectedRange: NSRange(location: lineRange.location, length: 0))
                }
                let ins = "\n\(leadingSpaces)\(m)"
                return EditorTextEditResult(replacementRange: range, replacementText: ins, newSelectedRange: NSRange(location: range.location + (ins as NSString).length, length: 0))
            }
        }

        // Blockquote: >
        if body.hasPrefix("> ") {
            let content = String(body.dropFirst(2))
            if content.trimmingCharacters(in: .whitespaces).isEmpty {
                let clearRange = NSRange(location: lineRange.location, length: (line as NSString).length)
                return EditorTextEditResult(replacementRange: clearRange, replacementText: "", newSelectedRange: NSRange(location: lineRange.location, length: 0))
            }
            let ins = "\n\(leadingSpaces)> "
            return EditorTextEditResult(replacementRange: range, replacementText: ins, newSelectedRange: NSRange(location: range.location + (ins as NSString).length, length: 0))
        }

        // Numbered list: 1. / 2. / ...
        var idx = body.startIndex
        while idx < body.endIndex && body[idx].isNumber {
            idx = body.index(after: idx)
        }
        if idx > body.startIndex, idx < body.endIndex, body[idx] == "." {
            let afterDot = body.index(after: idx)
            if afterDot < body.endIndex && body[afterDot] == " ",
               let num = Int(body[..<idx]) {
                let content = String(body[body.index(after: afterDot)...])
                if content.trimmingCharacters(in: .whitespaces).isEmpty {
                    let clearRange = NSRange(location: lineRange.location, length: (line as NSString).length)
                    return EditorTextEditResult(replacementRange: clearRange, replacementText: "", newSelectedRange: NSRange(location: lineRange.location, length: 0))
                }
                let ins = "\n\(leadingSpaces)\(num + 1). "
                return EditorTextEditResult(replacementRange: range, replacementText: ins, newSelectedRange: NSRange(location: range.location + (ins as NSString).length, length: 0))
            }
        }

        return nil
    }

    private static func clamp(_ range: NSRange, length: Int) -> NSRange {
        let loc = max(0, min(range.location, length))
        let len = max(0, min(range.length, length - loc))
        return NSRange(location: loc, length: len)
    }

    private static func lineBlockRange(ns: NSString, range: NSRange) -> NSRange {
        guard ns.length > 0 else { return NSRange(location: 0, length: 0) }
        var adjusted = range
        if adjusted.length > 0 && ns.character(at: NSMaxRange(adjusted) - 1) == 10 {
            adjusted.length -= 1
        }
        return ns.lineRange(for: adjusted)
    }

    private static func splitPreservingTrailingNewline(_ block: String) -> (lines: [String], trailingNewline: String) {
        if block.hasSuffix("\r\n") {
            let body = String(block.utf16.dropLast(2)) ?? block
            return (body.components(separatedBy: "\r\n"), "\r\n")
        }
        if block.hasSuffix("\n") {
            let body = String(block.utf16.dropLast(1)) ?? block
            return (body.components(separatedBy: "\n"), "\n")
        }
        return (block.components(separatedBy: "\n"), "")
    }
}

public struct MarkdownOutlineHeading: Identifiable, Sendable, Equatable {
    public let id: String
    public let level: Int
    public let title: String
    public let line: Int

    public init(id: String, level: Int, title: String, line: Int) {
        self.id = id
        self.level = level
        self.title = title
        self.line = line
    }
}

public struct MarkdownDocumentOutline: Sendable, Equatable {
    public let headings: [MarkdownOutlineHeading]
    public let wordCount: Int
    public let readingMinutes: Int

    public init(headings: [MarkdownOutlineHeading], wordCount: Int, readingMinutes: Int) {
        self.headings = headings
        self.wordCount = wordCount
        self.readingMinutes = readingMinutes
    }
}

public enum MarkdownOutlineParser {
    public static func parse(_ markdown: String) -> MarkdownDocumentOutline {
        let lines = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        var headings: [MarkdownOutlineHeading] = []
        var inFence = false
        var fenceChar: Character = "`"
        var fenceLen = 0
        var wordCount = 0

        for (idx, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let ch = trimmed.first!
                let runLen = trimmed.prefix(while: { $0 == ch }).count
                if !inFence {
                    inFence = true
                    fenceChar = ch
                    fenceLen = runLen
                } else if ch == fenceChar && runLen >= fenceLen {
                    inFence = false
                }
                continue
            }
            if inFence { continue }

            // Headings H1–H4
            if trimmed.hasPrefix("#") {
                var level = 0
                var i = trimmed.startIndex
                while i < trimmed.endIndex && trimmed[i] == "#" && level < 6 {
                    level += 1
                    i = trimmed.index(after: i)
                }
                if level >= 1 && level <= 4 && i < trimmed.endIndex && trimmed[i] == " " {
                    let rawTitle = String(trimmed[trimmed.index(after: i)...]).trimmingCharacters(in: .whitespaces)
                    let cleanTitle = stripInlineMarkdown(
                        rawTitle.replacingOccurrences(of: #"\s+#+\s*$"#, with: "", options: .regularExpression)
                    )
                    if !cleanTitle.isEmpty {
                        headings.append(MarkdownOutlineHeading(
                            id: "h:\(idx + 1):\(cleanTitle)",
                            level: level,
                            title: cleanTitle,
                            line: idx + 1
                        ))
                    }
                }
            }

            let words = line.split(whereSeparator: { $0.isWhitespace })
            wordCount += words.count
        }

        let minutes = max(wordCount == 0 ? 0 : 1, Int(ceil(Double(wordCount) / 200.0)))
        return MarkdownDocumentOutline(headings: headings, wordCount: wordCount, readingMinutes: minutes)
    }

    public static func stripInlineMarkdown(_ raw: String) -> String {
        var result = raw
        // Images ![alt](url) -> alt
        result = result.replacingOccurrences(of: #"!\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        // Links [label](url) -> label
        result = result.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        // Reference links [label][ref] -> label
        result = result.replacingOccurrences(of: #"\[([^\]]+)\]\[[^\]]*\]"#, with: "$1", options: .regularExpression)
        // Inline code `code` -> code
        result = result.replacingOccurrences(of: #"`([^`]+)`"#, with: "$1", options: .regularExpression)
        // Bold / italic / strikethrough markers
        result = result.replacingOccurrences(of: #"\*\*([^*]+)\*\*"#, with: "$1", options: .regularExpression)
        result = result.replacingOccurrences(of: #"__([^_]+)__"#, with: "$1", options: .regularExpression)
        result = result.replacingOccurrences(of: #"~~([^~]+)~~"#, with: "$1", options: .regularExpression)
        result = result.replacingOccurrences(of: #"\*([^*]+)\*"#, with: "$1", options: .regularExpression)
        return result.trimmingCharacters(in: .whitespaces)
    }
}
