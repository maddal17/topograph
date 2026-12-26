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
    case table(id: String, headers: [String], rows: [[String]])
    case codeBlock(id: String, language: String, code: String)
    case divider(id: String)

    public var id: String {
        switch self {
        case .heading(let id, _, _),
             .paragraph(let id, _),
             .bulletList(let id, _),
             .numberedList(let id, _),
             .blockquote(let id, _),
             .table(let id, _, _),
             .codeBlock(let id, _, _),
             .divider(let id):
            return id
        }
    }

    /// Plain-text representation used when quoting a block into a reply.
    public var plainTextForQuote: String {
        switch self {
        case .heading(_, _, let text), .paragraph(_, let text), .blockquote(_, let text):
            return text
        case .bulletList(_, let items):
            return items.map { "- \($0)" }.joined(separator: "\n")
        case .numberedList(_, let items):
            return items.map { "\($0.number). \($0.text)" }.joined(separator: "\n")
        case .table(_, let headers, let rows):
            var lines: [String] = []
            if !headers.isEmpty {
                lines.append("| " + headers.joined(separator: " | ") + " |")
                lines.append("| " + headers.map { _ in "---" }.joined(separator: " | ") + " |")
            }
            for r in rows {
                lines.append("| " + r.joined(separator: " | ") + " |")
            }
            return lines.joined(separator: "\n")
        case .codeBlock(_, let lang, let code):
            return "```\(lang)\n\(code)\n```"
        case .divider:
            return ""
        }
    }
}

public struct ResolvedChatLink: Equatable, Sendable {
    public enum Destination: Equatable, Sendable {
        case externalWeb(URL)
        case topographDeepLink(URL)
        case localFile(url: URL, line: Int?, headingFragment: String?)
        case unresolved(String)
    }

    public let destination: Destination

    public init(destination: Destination) {
        self.destination = destination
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

        func splitTableCells(_ raw: String) -> [String] {
            var s = raw.trimmingCharacters(in: .whitespaces)
            if s.hasPrefix("|") { s.removeFirst() }
            if s.hasSuffix("|") { s.removeLast() }
            return s.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        }

        func isTableSeparatorLine(_ raw: String) -> Bool {
            let t = raw.trimmingCharacters(in: .whitespaces)
            guard t.contains("|") && t.contains("-") else { return false }
            let cells = splitTableCells(t)
            guard !cells.isEmpty else { return false }
            return cells.allSatisfy { cell in
                let c = cell.trimmingCharacters(in: .whitespaces)
                guard !c.isEmpty else { return false }
                return c.allSatisfy { $0 == "-" || $0 == ":" } && c.contains("-")
            }
        }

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

        var lineIdx = 0
        while lineIdx < lines.count {
            let line = lines[lineIdx]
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
                lineIdx += 1
                continue
            }

            if inCodeFence {
                codeLines.append(line)
                lineIdx += 1
                continue
            }

            if trimmed.isEmpty {
                flushAllNonCode()
                lineIdx += 1
                continue
            }

            // Detect GFM pipe table: header row containing '|' followed by separator row
            if trimmed.contains("|"),
               lineIdx + 1 < lines.count,
               isTableSeparatorLine(lines[lineIdx + 1]) {
                flushAllNonCode()
                let headers = splitTableCells(line)
                var rows: [[String]] = []
                lineIdx += 2
                while lineIdx < lines.count {
                    let rowLine = lines[lineIdx]
                    let rowTrimmed = rowLine.trimmingCharacters(in: .whitespaces)
                    guard !rowTrimmed.isEmpty && rowTrimmed.contains("|") && !rowTrimmed.hasPrefix("```") else {
                        break
                    }
                    if rowTrimmed == "|" {
                        lineIdx += 1
                        continue
                    }
                    var cells = splitTableCells(rowLine)
                    while cells.count < headers.count { cells.append("") }
                    if cells.count > headers.count && !headers.isEmpty {
                        cells = Array(cells.prefix(headers.count))
                    }
                    rows.append(cells)
                    lineIdx += 1
                }
                blocks.append(.table(id: nextID("tbl"), headers: headers, rows: rows))
                continue
            }

            let ns = line as NSString
            let fullRange = NSRange(location: 0, length: ns.length)

            if dividerRegex.firstMatch(in: line, range: fullRange) != nil {
                flushAllNonCode()
                blocks.append(.divider(id: nextID("hr")))
                lineIdx += 1
                continue
            }

            if let match = headingRegex.firstMatch(in: line, range: fullRange), match.numberOfRanges >= 3 {
                flushAllNonCode()
                let level = ns.substring(with: match.range(at: 1)).count
                let headingText = ns.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
                blocks.append(.heading(id: nextID("h"), level: level, text: headingText))
                lineIdx += 1
                continue
            }

            if trimmed.hasPrefix(">") {
                flushParagraph()
                flushBullets()
                flushNumbered()
                var after = String(trimmed.dropFirst())
                if after.hasPrefix(" ") { after.removeFirst() }
                quoteLines.append(after)
                lineIdx += 1
                continue
            }

            if let match = bulletRegex.firstMatch(in: line, range: fullRange), match.numberOfRanges >= 2 {
                flushParagraph()
                flushNumbered()
                flushQuote()
                bulletItems.append(ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces))
                lineIdx += 1
                continue
            }

            if let match = numberedRegex.firstMatch(in: line, range: fullRange), match.numberOfRanges >= 3 {
                flushParagraph()
                flushBullets()
                flushQuote()
                let num = ns.substring(with: match.range(at: 1))
                let text = ns.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
                numberedItems.append(ChatNumberedListItem(number: num, text: text))
                lineIdx += 1
                continue
            }

            flushBullets()
            flushNumbered()
            flushQuote()
            paragraphLines.append(line)
            lineIdx += 1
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

    /// Resolves any URL clicked inside an AI chat message (`file://`, relative workspace paths,
    /// `#L10-L20` line anchors, linked repo paths, `topograph://`, or external `http(s)://`).
    public static func resolveChatLink(
        _ url: URL,
        workspaceURL: URL?,
        repoRootURL: URL?,
        activeFileURL: URL?,
        linkedRepoRoots: [URL] = [],
        validRelativePaths: Set<String> = []
    ) -> ResolvedChatLink {
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme == "topograph" {
            return ResolvedChatLink(destination: .topographDeepLink(url))
        }
        if scheme == "http" || scheme == "https" || scheme == "mailto" {
            return ResolvedChatLink(destination: .externalWeb(url))
        }

        let fragment = url.fragment?.trimmingCharacters(in: .whitespacesAndNewlines)
        var parsedLine: Int? = nil
        var headingFragment: String? = nil
        if let frag = fragment, !frag.isEmpty {
            if let lineNum = extractLineNumber(fromFragment: frag) {
                parsedLine = lineNum
            } else {
                headingFragment = frag
            }
        }

        // Extract raw path (strip any trailing :line or :line-line suffix)
        var rawPath: String
        if scheme == "file" {
            rawPath = url.path
        } else {
            let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
            rawPath = (comps?.path ?? url.absoluteString)
        }
        rawPath = rawPath.removingPercentEncoding ?? rawPath
        rawPath = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)

        if parsedLine == nil, let colonIdx = rawPath.lastIndex(of: ":") {
            let tail = String(rawPath[rawPath.index(after: colonIdx)...])
            if let lineNum = extractLineNumber(fromFragment: tail) {
                parsedLine = lineNum
                rawPath = String(rawPath[..<colonIdx])
            }
        }

        guard !rawPath.isEmpty else {
            return ResolvedChatLink(destination: .unresolved(url.absoluteString))
        }

        let fm = FileManager.default
        // 1. Direct absolute path on disk
        if rawPath.hasPrefix("/") {
            let candidate = URL(fileURLWithPath: rawPath).standardizedFileURL
            if fm.fileExists(atPath: candidate.path) {
                return ResolvedChatLink(destination: .localFile(url: candidate, line: parsedLine, headingFragment: headingFragment))
            }
        }

        var cleanRel = rawPath
        while cleanRel.hasPrefix("./") { cleanRel = String(cleanRel.dropFirst(2)) }
        let trimmedLeadingSlash = cleanRel.hasPrefix("/") ? String(cleanRel.dropFirst()) : cleanRel

        // 2. Relative to active file dir, workspace root, repo root, or linked repos
        let baseDirs: [URL] = [
            activeFileURL?.deletingLastPathComponent(),
            workspaceURL,
            repoRootURL
        ].compactMap { $0 } + linkedRepoRoots

        for base in baseDirs {
            for relCandidate in [cleanRel, trimmedLeadingSlash] where !relCandidate.isEmpty {
                let candidate = base.appendingPathComponent(relCandidate).standardizedFileURL
                if fm.fileExists(atPath: candidate.path) {
                    return ResolvedChatLink(destination: .localFile(url: candidate, line: parsedLine, headingFragment: headingFragment))
                }
            }
        }

        // 3. Suffix / basename lookup inside workspace file list (e.g. `[schema.sql](schema.sql)` or `[ADR-014](ADR-014.md)`)
        if let root = workspaceURL ?? repoRootURL, !validRelativePaths.isEmpty {
            let lowerNeedle = trimmedLeadingSlash.lowercased()
            let exactRel = validRelativePaths.first { $0.lowercased() == lowerNeedle }
            let suffixMatches = validRelativePaths.filter { rel in
                let l = rel.lowercased()
                return l.hasSuffix("/" + lowerNeedle) || (l as NSString).lastPathComponent == lowerNeedle
            }
            let activeDirPrefix: String = {
                guard let active = activeFileURL else { return "" }
                let rootPath = root.standardizedFileURL.path
                let dirPath = active.deletingLastPathComponent().standardizedFileURL.path
                if dirPath.hasPrefix(rootPath + "/") {
                    return String(dirPath.dropFirst(rootPath.count + 1)) + "/"
                }
                return ""
            }()
            let bestRel = exactRel
                ?? suffixMatches.first(where: { !activeDirPrefix.isEmpty && $0.hasPrefix(activeDirPrefix) })
                ?? suffixMatches.sorted(by: { $0.count < $1.count }).first

            if let bestRel {
                let candidate = root.appendingPathComponent(bestRel).standardizedFileURL
                if fm.fileExists(atPath: candidate.path) {
                    return ResolvedChatLink(destination: .localFile(url: candidate, line: parsedLine, headingFragment: headingFragment))
                }
            }
        }

        return ResolvedChatLink(destination: .unresolved(rawPath))
    }

    private static func extractLineNumber(fromFragment raw: String) -> Int? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let pattern = #"^[Ll]?(\d+)(?:-[Ll]?\d+)?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: trimmed, range: NSRange(location: 0, length: (trimmed as NSString).length)),
              match.numberOfRanges >= 2 else {
            return nil
        }
        let numStr = (trimmed as NSString).substring(with: match.range(at: 1))
        guard let val = Int(numStr), val > 0 else { return nil }
        return val
    }

    // MARK: - Inline Quote Token Serialization & Expansion

    public struct ExpandedInlineQuotes: Equatable, Sendable {
        public let wirePrompt: String
        public let displayText: String
        public let quoteCount: Int

        public init(wirePrompt: String, displayText: String, quoteCount: Int) {
            self.wirePrompt = wirePrompt
            self.displayText = displayText
            self.quoteCount = quoteCount
        }
    }

    public static let inlineQuoteTokenPrefix = "«TOPO_QUOTE:"
    public static let inlineQuoteTokenSuffix = "»"
    public static let inlineQuoteTokenRegex = try! NSRegularExpression(pattern: #"«TOPO_QUOTE:([A-Za-z0-9_-]+)»"#)
    public static let displayQuotePillRegex = try! NSRegularExpression(pattern: #"«Q:([^»]+)»"#)

    public static func makeInlineQuoteToken(id: String) -> String {
        "\(inlineQuoteTokenPrefix)\(id)\(inlineQuoteTokenSuffix)"
    }

    public static func shortQuoteLabel(for excerpt: String, maxChars: Int = 28) -> String {
        let collapsed = excerpt
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard collapsed.count > maxChars else { return collapsed }
        let idx = collapsed.index(collapsed.startIndex, offsetBy: max(1, maxChars - 1))
        return String(collapsed[..<idx]).trimmingCharacters(in: .whitespaces) + "…"
    }

    public static func expandInlineQuotes(in rawText: String, quotesByID: [String: String]) -> ExpandedInlineQuotes {
        let ns = rawText as NSString
        let matches = inlineQuoteTokenRegex.matches(in: rawText, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else {
            return ExpandedInlineQuotes(wirePrompt: rawText, displayText: rawText, quoteCount: 0)
        }

        var wireResult = ""
        var displayResult = ""
        var cursor = 0
        var matchedCount = 0
        var appendixQuotes: [(index: Int, excerpt: String)] = []

        for m in matches {
            guard m.numberOfRanges >= 2 else { continue }
            let fullRange = m.range(at: 0)
            let idRange = m.range(at: 1)

            if fullRange.location > cursor {
                let prefix = ns.substring(with: NSRange(location: cursor, length: fullRange.location - cursor))
                wireResult += prefix
                displayResult += prefix
            }

            let qID = ns.substring(with: idRange)
            if let excerpt = quotesByID[qID]?.trimmingCharacters(in: .whitespacesAndNewlines), !excerpt.isEmpty {
                matchedCount += 1
                let safeLabel = shortQuoteLabel(for: excerpt).replacingOccurrences(of: "»", with: "\"")
                displayResult += "«Q:\(safeLabel)»"

                let isSingleShort = !excerpt.contains("\n") && excerpt.count <= 100
                if isSingleShort {
                    wireResult += "[Quote: \(excerpt)]"
                } else {
                    let refNum = appendixQuotes.count + 1
                    appendixQuotes.append((index: refNum, excerpt: excerpt))
                    wireResult += "[Quote #\(refNum)]"
                }
            }
            cursor = fullRange.location + fullRange.length
        }

        if cursor < ns.length {
            let tail = ns.substring(from: cursor)
            wireResult += tail
            displayResult += tail
        }

        if !appendixQuotes.isEmpty {
            var refLines: [String] = ["", "Referenced Quotes:"]
            for q in appendixQuotes {
                refLines.append("[Quote #\(q.index)]:")
                for line in q.excerpt.components(separatedBy: "\n") {
                    refLines.append("> \(line)")
                }
            }
            wireResult += "\n" + refLines.joined(separator: "\n")
        }

        return ExpandedInlineQuotes(
            wirePrompt: wireResult.trimmingCharacters(in: .whitespacesAndNewlines),
            displayText: displayResult.trimmingCharacters(in: .whitespacesAndNewlines),
            quoteCount: matchedCount
        )
    }
}
