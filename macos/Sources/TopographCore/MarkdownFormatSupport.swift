import Foundation

public enum MarkdownFormatAction: String, CaseIterable, Sendable, Identifiable {
    case bold
    case italic
    case strikethrough
    case inlineCode
    case link
    case image
    case heading1
    case heading2
    case heading3
    case bulletList
    case numberedList
    case taskList
    case blockquote
    case codeBlock
    case plantUMLBlock
    case table
    case horizontalRule

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .bold: return "Bold"
        case .italic: return "Italic"
        case .strikethrough: return "Strikethrough"
        case .inlineCode: return "Inline Code"
        case .link: return "Insert Link"
        case .image: return "Insert Image"
        case .heading1: return "Heading 1"
        case .heading2: return "Heading 2"
        case .heading3: return "Heading 3"
        case .bulletList: return "Bullet List"
        case .numberedList: return "Numbered List"
        case .taskList: return "Task Checklist"
        case .blockquote: return "Blockquote"
        case .codeBlock: return "Code Block"
        case .plantUMLBlock: return "Insert PlantUML Block"
        case .table: return "Insert Table"
        case .horizontalRule: return "Horizontal Rule"
        }
    }

    public var shortLabel: String {
        switch self {
        case .bold: return "B"
        case .italic: return "I"
        case .strikethrough: return "S"
        case .inlineCode: return "</>"
        case .link: return "Link"
        case .image: return "Image"
        case .heading1: return "H1"
        case .heading2: return "H2"
        case .heading3: return "H3"
        case .bulletList: return "List"
        case .numberedList: return "1."
        case .taskList: return "Task"
        case .blockquote: return "Quote"
        case .codeBlock: return "Code"
        case .plantUMLBlock: return "PlantUML"
        case .table: return "Table"
        case .horizontalRule: return "HR"
        }
    }

    public var systemImage: String {
        switch self {
        case .bold: return "bold"
        case .italic: return "italic"
        case .strikethrough: return "strikethrough"
        case .inlineCode: return "chevron.left.forwardslash.chevron.right"
        case .link: return "link"
        case .image: return "photo"
        case .heading1: return "textformat.size.larger"
        case .heading2: return "textformat.size"
        case .heading3: return "textformat.size.smaller"
        case .bulletList: return "list.bullet"
        case .numberedList: return "list.number"
        case .taskList: return "checklist"
        case .blockquote: return "text.quote"
        case .codeBlock: return "curlybraces"
        case .plantUMLBlock: return "point.3.connected.trianglepath.dotted"
        case .table: return "tablecells"
        case .horizontalRule: return "minus"
        }
    }

    public var shortcutHint: String? {
        switch self {
        case .bold: return "⇧⌘B"
        case .italic: return "⌘I"
        case .inlineCode: return "⇧⌘K"
        case .link: return "⌘K"
        default: return nil
        }
    }
}

public struct MarkdownFormatEditResult: Sendable, Equatable {
    public let replacementRange: NSRange
    public let replacementText: String
    public let newSelectedRange: NSRange

    public init(replacementRange: NSRange, replacementText: String, newSelectedRange: NSRange) {
        self.replacementRange = replacementRange
        self.replacementText = replacementText
        self.newSelectedRange = newSelectedRange
    }
}

public enum MarkdownFormatter {
    public static func computeEdit(
        for action: MarkdownFormatAction,
        in text: String,
        selectedRange rawRange: NSRange
    ) -> MarkdownFormatEditResult {
        let ns = text as NSString
        let loc = max(0, min(rawRange.location, ns.length))
        let len = max(0, min(rawRange.length, ns.length - loc))
        let range = NSRange(location: loc, length: len)

        switch action {
        case .bold:
            return toggleInlineWrapper(marker: "**", placeholder: "bold text", ns: ns, range: range)
        case .italic:
            return toggleInlineWrapper(marker: "*", placeholder: "italic text", ns: ns, range: range)
        case .strikethrough:
            return toggleInlineWrapper(marker: "~~", placeholder: "strikethrough", ns: ns, range: range)
        case .inlineCode:
            return toggleInlineWrapper(marker: "`", placeholder: "code", ns: ns, range: range)
        case .link:
            return formatLink(ns: ns, range: range)
        case .image:
            return formatImage(ns: ns, range: range)
        case .heading1:
            return toggleHeading(level: 1, ns: ns, range: range)
        case .heading2:
            return toggleHeading(level: 2, ns: ns, range: range)
        case .heading3:
            return toggleHeading(level: 3, ns: ns, range: range)
        case .bulletList:
            return toggleLinePrefix(prefix: "- ", numbered: false, ns: ns, range: range)
        case .numberedList:
            return toggleLinePrefix(prefix: "1. ", numbered: true, ns: ns, range: range)
        case .taskList:
            return toggleLinePrefix(prefix: "- [ ] ", numbered: false, ns: ns, range: range)
        case .blockquote:
            return toggleLinePrefix(prefix: "> ", numbered: false, ns: ns, range: range)
        case .codeBlock:
            return insertFencedBlock(
                language: "",
                placeholder: "code",
                ns: ns,
                range: range
            )
        case .plantUMLBlock:
            return insertPlantUMLBlock(ns: ns, range: range)
        case .table:
            return insertTable(ns: ns, range: range)
        case .horizontalRule:
            return insertHorizontalRule(ns: ns, range: range)
        }
    }

    // MARK: - Inline Wrapping & Toggling

    private static func toggleInlineWrapper(
        marker: String,
        placeholder: String,
        ns: NSString,
        range: NSRange
    ) -> MarkdownFormatEditResult {
        let markerLen = (marker as NSString).length
        let selectedText = ns.substring(with: range)

        // Empty selection: insert marker + placeholder + marker and select placeholder
        if range.length == 0 {
            let replacement = "\(marker)\(placeholder)\(marker)"
            let newSel = NSRange(location: range.location + markerLen, length: (placeholder as NSString).length)
            return MarkdownFormatEditResult(
                replacementRange: range,
                replacementText: replacement,
                newSelectedRange: newSel
            )
        }

        // Case 1: Selected text itself starts and ends with the marker
        if selectedText.count >= marker.count * 2
            && selectedText.hasPrefix(marker)
            && selectedText.hasSuffix(marker) {
            // Avoid mistaking **bold** as italic *...* when toggling single *
            let isDoubleStarConflict = (marker == "*" && selectedText.hasPrefix("**") && selectedText.hasSuffix("**") && selectedText.count >= 4)
            if !isDoubleStarConflict {
                let innerStart = selectedText.index(selectedText.startIndex, offsetBy: marker.count)
                let innerEnd = selectedText.index(selectedText.endIndex, offsetBy: -marker.count)
                let inner = String(selectedText[innerStart..<innerEnd])
                let newSel = NSRange(location: range.location, length: (inner as NSString).length)
                return MarkdownFormatEditResult(
                    replacementRange: range,
                    replacementText: inner,
                    newSelectedRange: newSel
                )
            }
        }

        // Case 2: Markers immediately surround the selection in the document
        let canCheckSurrounding = range.location >= markerLen && (NSMaxRange(range) + markerLen) <= ns.length
        if canCheckSurrounding {
            let beforeRange = NSRange(location: range.location - markerLen, length: markerLen)
            let afterRange = NSRange(location: NSMaxRange(range), length: markerLen)
            let beforeStr = ns.substring(with: beforeRange)
            let afterStr = ns.substring(with: afterRange)
            if beforeStr == marker && afterStr == marker {
                // Guard against unwrapping inner single * of a **...** wrapper when toggling italic
                var skip = false
                if marker == "*" && range.location >= 2 && (NSMaxRange(range) + 2) <= ns.length {
                    let b2 = ns.substring(with: NSRange(location: range.location - 2, length: 2))
                    let a2 = ns.substring(with: NSRange(location: NSMaxRange(range), length: 2))
                    if b2 == "**" && a2 == "**" {
                        // Only skip if there isn't a triple-star ***
                        let hasTripleBefore = range.location >= 3 && ns.substring(with: NSRange(location: range.location - 3, length: 3)) == "***"
                        let hasTripleAfter = (NSMaxRange(range) + 3) <= ns.length && ns.substring(with: NSRange(location: NSMaxRange(range), length: 3)) == "***"
                        if !(hasTripleBefore && hasTripleAfter) {
                            skip = true
                        }
                    }
                }
                if !skip {
                    let expanded = NSRange(location: range.location - markerLen, length: range.length + markerLen * 2)
                    let newSel = NSRange(location: expanded.location, length: range.length)
                    return MarkdownFormatEditResult(
                        replacementRange: expanded,
                        replacementText: selectedText,
                        newSelectedRange: newSel
                    )
                }
            }
        }

        // Wrap selected text
        let replacement = "\(marker)\(selectedText)\(marker)"
        let newSel = NSRange(location: range.location + markerLen, length: range.length)
        return MarkdownFormatEditResult(
            replacementRange: range,
            replacementText: replacement,
            newSelectedRange: newSel
        )
    }

    // MARK: - Links & Images

    private static func formatLink(ns: NSString, range: NSRange) -> MarkdownFormatEditResult {
        let selected = ns.substring(with: range)
        if range.length == 0 {
            let text = "[link text](https://)"
            return MarkdownFormatEditResult(
                replacementRange: range,
                replacementText: text,
                newSelectedRange: NSRange(location: range.location + 1, length: ("link text" as NSString).length)
            )
        }
        let lower = selected.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            let urlTrimmed = selected.trimmingCharacters(in: .whitespacesAndNewlines)
            let text = "[link text](\(urlTrimmed))"
            return MarkdownFormatEditResult(
                replacementRange: range,
                replacementText: text,
                newSelectedRange: NSRange(location: range.location + 1, length: ("link text" as NSString).length)
            )
        }
        let placeholder = "https://"
        let text = "[\(selected)](\(placeholder))"
        let urlOffset = range.location + 1 + (selected as NSString).length + 2
        return MarkdownFormatEditResult(
            replacementRange: range,
            replacementText: text,
            newSelectedRange: NSRange(location: urlOffset, length: (placeholder as NSString).length)
        )
    }

    private static func formatImage(ns: NSString, range: NSRange) -> MarkdownFormatEditResult {
        let selected = ns.substring(with: range)
        if range.length == 0 {
            let text = "![alt text](./image.png)"
            return MarkdownFormatEditResult(
                replacementRange: range,
                replacementText: text,
                newSelectedRange: NSRange(location: range.location + 2, length: ("alt text" as NSString).length)
            )
        }
        let placeholder = "./image.png"
        let text = "![\(selected)](\(placeholder))"
        let pathOffset = range.location + 2 + (selected as NSString).length + 2
        return MarkdownFormatEditResult(
            replacementRange: range,
            replacementText: text,
            newSelectedRange: NSRange(location: pathOffset, length: (placeholder as NSString).length)
        )
    }

    // MARK: - Line-Level Operations (Headings, Lists, Blockquote)

    private static func lineBlockRange(ns: NSString, range: NSRange) -> NSRange {
        guard ns.length > 0 else { return NSRange(location: 0, length: 0) }
        // If selection ends exactly at start of a newline-following line and length > 0, don't grab the next line.
        var adjusted = range
        if adjusted.length > 0 {
            let lastChar = ns.character(at: NSMaxRange(adjusted) - 1)
            if lastChar == 10 {
                adjusted.length -= 1
            }
        }
        return ns.lineRange(for: adjusted)
    }

    private static func splitPreservingTrailingNewline(_ block: String) -> (lines: [String], trailingNewline: String) {
        // In Swift, "\r\n" is a single extended grapheme cluster, so use UTF-16 counts safely.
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

    private static func stripHeadingPrefix(_ line: String) -> (existingLevel: Int?, remainder: String) {
        var idx = line.startIndex
        var count = 0
        while idx < line.endIndex && line[idx] == "#" && count < 6 {
            idx = line.index(after: idx)
            count += 1
        }
        if count > 0 && idx < line.endIndex && line[idx] == " " {
            let rest = String(line[line.index(after: idx)...])
            return (count, rest)
        }
        return (nil, line)
    }

    private static func toggleHeading(level: Int, ns: NSString, range: NSRange) -> MarkdownFormatEditResult {
        let blockRange = lineBlockRange(ns: ns, range: range)
        let blockText = ns.substring(with: blockRange)
        let (lines, trailing) = splitPreservingTrailingNewline(blockText)
        let targetPrefix = String(repeating: "#", count: level) + " "

        let nonEmptyLines = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let allAlreadyAtLevel = !nonEmptyLines.isEmpty && nonEmptyLines.allSatisfy {
            stripHeadingPrefix($0).existingLevel == level
        }

        let transformed = lines.map { line -> String in
            if line.trimmingCharacters(in: .whitespaces).isEmpty && lines.count > 1 {
                return line
            }
            let (_, remainder) = stripHeadingPrefix(line)
            if allAlreadyAtLevel {
                return remainder
            }
            return targetPrefix + remainder
        }

        let sep = trailing == "\r\n" ? "\r\n" : "\n"
        let replacement = transformed.joined(separator: sep) + trailing
        let newLen = (replacement as NSString).length - (trailing as NSString).length
        let newSel = range.length == 0
            ? NSRange(location: blockRange.location + newLen, length: 0)
            : NSRange(location: blockRange.location, length: max(0, newLen))
        return MarkdownFormatEditResult(
            replacementRange: blockRange,
            replacementText: replacement,
            newSelectedRange: newSel
        )
    }

    private static func stripNumberedPrefix(_ line: String) -> String? {
        var idx = line.startIndex
        while idx < line.endIndex && line[idx].isNumber {
            idx = line.index(after: idx)
        }
        guard idx > line.startIndex, idx < line.endIndex, line[idx] == "." else { return nil }
        let afterDot = line.index(after: idx)
        guard afterDot < line.endIndex, line[afterDot] == " " else { return nil }
        return String(line[line.index(after: afterDot)...])
    }

    private static func toggleLinePrefix(
        prefix: String,
        numbered: Bool,
        ns: NSString,
        range: NSRange
    ) -> MarkdownFormatEditResult {
        let blockRange = lineBlockRange(ns: ns, range: range)
        let blockText = ns.substring(with: blockRange)
        let (lines, trailing) = splitPreservingTrailingNewline(blockText)

        let nonEmptyLines = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let allHavePrefix: Bool
        if nonEmptyLines.isEmpty {
            allHavePrefix = false
        } else if numbered {
            allHavePrefix = nonEmptyLines.allSatisfy { stripNumberedPrefix($0) != nil }
        } else {
            allHavePrefix = nonEmptyLines.allSatisfy { $0.hasPrefix(prefix) }
        }

        var counter = 1
        let transformed = lines.map { line -> String in
            if line.trimmingCharacters(in: .whitespaces).isEmpty && lines.count > 1 {
                return line
            }
            if allHavePrefix {
                if numbered {
                    return stripNumberedPrefix(line) ?? line
                }
                if line.hasPrefix(prefix) {
                    return String(line.dropFirst(prefix.count))
                }
                return line
            } else {
                if numbered {
                    let out = "\(counter). \(line)"
                    counter += 1
                    return out
                }
                return prefix + line
            }
        }

        let sep = trailing == "\r\n" ? "\r\n" : "\n"
        let replacement = transformed.joined(separator: sep) + trailing
        let contentLen = max(0, (replacement as NSString).length - (trailing as NSString).length)
        let newSel = range.length == 0
            ? NSRange(location: blockRange.location + contentLen, length: 0)
            : NSRange(location: blockRange.location, length: contentLen)
        return MarkdownFormatEditResult(
            replacementRange: blockRange,
            replacementText: replacement,
            newSelectedRange: newSel
        )
    }

    // MARK: - Block Snippets

    private static func blockLineAffixes(ns: NSString, range: NSRange) -> (prefix: String, suffix: String) {
        let needsLeadingNewline: Bool
        if range.location == 0 {
            needsLeadingNewline = false
        } else {
            needsLeadingNewline = ns.character(at: range.location - 1) != 10
        }
        let needsTrailingNewline: Bool
        if NSMaxRange(range) >= ns.length {
            needsTrailingNewline = false
        } else {
            needsTrailingNewline = ns.character(at: NSMaxRange(range)) != 10
        }
        return (needsLeadingNewline ? "\n" : "", needsTrailingNewline ? "\n" : "")
    }

    private static func insertFencedBlock(
        language: String,
        placeholder: String,
        ns: NSString,
        range: NSRange
    ) -> MarkdownFormatEditResult {
        let (lead, trail) = blockLineAffixes(ns: ns, range: range)
        let selected = ns.substring(with: range)
        let body = range.length == 0 ? placeholder : selected
        let header = "```\(language)\n"
        let replacement = "\(lead)\(header)\(body)\n```\(trail)"
        let selStart = range.location + (lead as NSString).length + (header as NSString).length
        let selLen = (body as NSString).length
        return MarkdownFormatEditResult(
            replacementRange: range,
            replacementText: replacement,
            newSelectedRange: NSRange(location: selStart, length: selLen)
        )
    }

    private static func insertPlantUMLBlock(ns: NSString, range: NSRange) -> MarkdownFormatEditResult {
        let (lead, trail) = blockLineAffixes(ns: ns, range: range)
        let selected = ns.substring(with: range).trimmingCharacters(in: .newlines)
        let body: String
        let selOffsetFromBody: Int
        let selLength: Int
        if range.length > 0 && !selected.isEmpty {
            if selected.contains("@startuml") {
                body = selected
            } else {
                body = "@startuml\n\(selected)\n@enduml"
            }
            selOffsetFromBody = 0
            selLength = (body as NSString).length
        } else {
            let line = "Alice -> Bob : Request"
            body = "@startuml\n\(line)\n@enduml"
            selOffsetFromBody = ("@startuml\n" as NSString).length
            selLength = (line as NSString).length
        }
        let header = "```plantuml\n"
        let replacement = "\(lead)\(header)\(body)\n```\(trail)"
        let selStart = range.location + (lead as NSString).length + (header as NSString).length + selOffsetFromBody
        return MarkdownFormatEditResult(
            replacementRange: range,
            replacementText: replacement,
            newSelectedRange: NSRange(location: selStart, length: selLength)
        )
    }

    private static func insertTable(ns: NSString, range: NSRange) -> MarkdownFormatEditResult {
        let (lead, trail) = blockLineAffixes(ns: ns, range: range)
        let table = """
        | Column 1 | Column 2 | Column 3 |
        | --- | --- | --- |
        | Value 1 | Value 2 | Value 3 |
        | Value 4 | Value 5 | Value 6 |
        """
        let replacement = "\(lead)\(table)\(trail)"
        let selStart = range.location + (lead as NSString).length + 2
        return MarkdownFormatEditResult(
            replacementRange: range,
            replacementText: replacement,
            newSelectedRange: NSRange(location: selStart, length: ("Column 1" as NSString).length)
        )
    }

    private static func insertHorizontalRule(ns: NSString, range: NSRange) -> MarkdownFormatEditResult {
        let lead: String
        if range.location == 0 {
            lead = ""
        } else if ns.character(at: range.location - 1) == 10 {
            lead = (range.location >= 2 && ns.character(at: range.location - 2) == 10) ? "" : "\n"
        } else {
            lead = "\n\n"
        }
        let replacement = "\(lead)---\n\n"
        let caret = range.location + (replacement as NSString).length
        return MarkdownFormatEditResult(
            replacementRange: range,
            replacementText: replacement,
            newSelectedRange: NSRange(location: caret, length: 0)
        )
    }
}
