import Foundation

public struct DiagramHitContext: Codable, Sendable, Equatable {
    public var rawSourceLine: Int?
    public var qualifiedName: String?
    public var clickedText: String?
    public var groupTexts: [String]
    public var elementClass: String?

    public init(
        rawSourceLine: Int? = nil,
        qualifiedName: String? = nil,
        clickedText: String? = nil,
        groupTexts: [String] = [],
        elementClass: String? = nil
    ) {
        self.rawSourceLine = rawSourceLine
        self.qualifiedName = qualifiedName
        self.clickedText = clickedText
        self.groupTexts = groupTexts
        self.elementClass = elementClass
    }
}

public struct DiagramSourceLocation: Sendable, Equatable {
    public let line: Int
    public let displayLabel: String

    public init(line: Int, displayLabel: String) {
        self.line = line
        self.displayLabel = displayLabel
    }
}

public enum DiagramSourceNavigator {
    public static func resolve(
        hit: DiagramHitContext,
        in source: String,
        sourceLineOffset: Int = 0
    ) -> DiagramSourceLocation? {
        let normalizedSource = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalizedSource.components(separatedBy: "\n")
        guard !lines.isEmpty else { return nil }

        // Tier 1: Direct mapping via PlantUML's SVG `data-source-line` / `codeLine` attribute
        if let rawLine = hit.rawSourceLine {
            let candidateLine = min(max(1, rawLine + 1 + sourceLineOffset), lines.count)
            let lineText = lines[candidateLine - 1]
            let trimmed = lineText.trimmingCharacters(in: .whitespaces)
            let isNonSemanticLine = trimmed.isEmpty
                || trimmed.hasPrefix("'")
                || trimmed.lowercased().hasPrefix("@start")
                || trimmed.lowercased().hasPrefix("@end")

            if !isNonSemanticLine {
                // Attempt sub-line resolution when clicking a field/method inside a `{ ... }` entity/class block
                if let memberLine = resolveMemberSubLine(
                    clickedText: hit.clickedText,
                    blockHeaderLineIndex: candidateLine - 1,
                    lines: lines
                ) {
                    let memberLabel = cleanDisplayLabel(hit.clickedText ?? lines[memberLine - 1])
                    return DiagramSourceLocation(line: memberLine, displayLabel: memberLabel)
                }

                let label = preferredDisplayLabel(hit: hit, fallbackLine: trimmed)
                return DiagramSourceLocation(line: candidateLine, displayLabel: label)
            }

            // If line shifted because user edited code above it with an unrecovered syntax error, try Tier 2 first
            if let fallbackMatch = resolveByTextMatching(hit: hit, lines: lines) {
                return fallbackMatch
            }
            return DiagramSourceLocation(
                line: candidateLine,
                displayLabel: preferredDisplayLabel(hit: hit, fallbackLine: trimmed)
            )
        }

        // Tier 2: Text / qualified name fallback for Activity, MindMap, WBS, guards, and notes
        return resolveByTextMatching(hit: hit, lines: lines)
    }

    // MARK: - Block Member Sub-Line Resolution

    private static func resolveMemberSubLine(
        clickedText: String?,
        blockHeaderLineIndex: Int,
        lines: [String]
    ) -> Int? {
        guard let clickedText else { return nil }
        let normalizedClicked = normalizePlantUMLText(clickedText)
        guard !normalizedClicked.isEmpty else { return nil }

        // Find block opening `{` on the header line or the immediately following non-blank line
        var openLineIdx: Int?
        if lines[blockHeaderLineIndex].contains("{") {
            openLineIdx = blockHeaderLineIndex
        } else {
            var lookahead = blockHeaderLineIndex + 1
            while lookahead < lines.count && lookahead <= blockHeaderLineIndex + 2 {
                let t = lines[lookahead].trimmingCharacters(in: .whitespaces)
                if t.isEmpty {
                    lookahead += 1
                    continue
                }
                if t.hasPrefix("{") || t.contains("{") {
                    openLineIdx = lookahead
                }
                break
            }
        }
        guard let startIdx = openLineIdx else { return nil }

        let strippedClicked = stripMemberDecorators(normalizedClicked)
        guard !strippedClicked.isEmpty else { return nil }

        // Do not drill down into members if the user clicked the entity/class header itself
        let headerStripped = lines[blockHeaderLineIndex]
            .replacingOccurrences(of: "\"", with: "")
            .trimmingCharacters(in: .whitespaces)
        if headerMatchesClick(headerText: headerStripped, clicked: strippedClicked) {
            return nil
        }

        let clickedIdentifier = extractLeadingIdentifier(from: strippedClicked)

        var depth = 0
        var partialNameMatchLine: Int?
        for idx in startIdx..<lines.count {
            let raw = lines[idx]
            for ch in raw {
                if ch == "{" { depth += 1 }
                else if ch == "}" { depth -= 1 }
            }

            if idx > startIdx {
                let innerTrimmed = raw.trimmingCharacters(in: .whitespaces)
                if !innerTrimmed.isEmpty && !innerTrimmed.hasPrefix("'") && !innerTrimmed.hasPrefix("--") && !innerTrimmed.hasPrefix("==") {
                    let normalizedMember = normalizePlantUMLText(stripMemberDecorators(innerTrimmed))
                    if normalizedMember.caseInsensitiveCompare(strippedClicked) == .orderedSame {
                        return idx + 1
                    }
                    if normalizedMember.localizedCaseInsensitiveContains(strippedClicked) {
                        return idx + 1
                    }
                    if let clickedIdentifier,
                       let memberIdentifier = extractLeadingIdentifier(from: normalizedMember),
                       memberIdentifier.caseInsensitiveCompare(clickedIdentifier) == .orderedSame,
                       partialNameMatchLine == nil {
                        partialNameMatchLine = idx + 1
                    }
                }
            }

            if idx > startIdx && depth <= 0 {
                break
            }
        }

        return partialNameMatchLine
    }

    private static func headerMatchesClick(headerText: String, clicked: String) -> Bool {
        // Match standalone token word inside header (e.g. "users", "Order", "API Gateway")
        if headerText.range(of: clicked, options: [.caseInsensitive]) != nil {
            // Confirm it is near a word boundary or quote boundary rather than accidental substring inside "user_id"
            let escaped = NSRegularExpression.escapedPattern(for: clicked)
            let pattern = "(?:^|[^A-Za-z0-9_])\(escaped)(?:$|[^A-Za-z0-9_])"
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
               regex.firstMatch(in: headerText, range: NSRange(headerText.startIndex..., in: headerText)) != nil {
                return true
            }
        }
        return false
    }

    private static func stripMemberDecorators(_ text: String) -> String {
        var s = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while let first = s.first, first == "*" || first == "+" || first == "-" || first == "#" || first == "~" || first == " " {
            s.removeFirst()
        }
        return collapseSpaces(s)
    }

    private static func extractLeadingIdentifier(from text: String) -> String? {
        let separators = CharacterSet(charactersIn: " :(\t")
        if let range = text.rangeOfCharacter(from: separators) {
            let head = String(text[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            return head.isEmpty ? nil : head
        }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }

    // MARK: - Text Fallback Matching

    private static func resolveByTextMatching(hit: DiagramHitContext, lines: [String]) -> DiagramSourceLocation? {
        var candidates: [String] = []

        func appendCandidate(_ raw: String?) {
            guard let raw else { return }
            let norm = collapseSpaces(normalizePlantUMLText(raw))
            guard norm.count >= 2 else { return }
            if !candidates.contains(norm) {
                candidates.append(norm)
            }
            if norm.hasPrefix("["), norm.hasSuffix("]"), norm.count > 2 {
                let inner = String(norm.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
                if inner.count >= 2 && !candidates.contains(inner) {
                    candidates.append(inner)
                }
            }
        }

        appendCandidate(hit.clickedText)
        for text in hit.groupTexts {
            appendCandidate(text)
        }
        appendCandidate(hit.qualifiedName)

        guard !candidates.isEmpty else { return nil }

        var insideManagedBlock = false
        var bestMatch: (line: Int, score: Int, label: String, lineLen: Int)?

        for (idx, rawLine) in lines.enumerated() {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if DiagramParamsSyncEngine.isManagedStartMarker(trimmed) {
                insideManagedBlock = true
                continue
            }
            if DiagramParamsSyncEngine.isManagedEndMarker(trimmed) {
                insideManagedBlock = false
                continue
            }
            if insideManagedBlock || trimmed.isEmpty || trimmed.hasPrefix("'") { continue }

            let lower = trimmed.lowercased()
            if lower.hasPrefix("@start") || lower.hasPrefix("@end") { continue }

            let normalizedLine = collapseSpaces(trimmed)

            for (candIdx, cand) in candidates.enumerated() {
                let candBonus = max(0, 8 - candIdx * 2)
                var score = 0

                if isStructuralExactMatch(line: normalizedLine, candidate: cand) {
                    score = 100 + candBonus
                } else if normalizedLine.contains(cand) {
                    score = 70 + candBonus
                } else if normalizedLine.range(of: cand, options: .caseInsensitive) != nil {
                    score = 50 + candBonus
                }

                if score > 0 {
                    if let currentBest = bestMatch {
                        if score > currentBest.score || (score == currentBest.score && normalizedLine.count < currentBest.lineLen) {
                            bestMatch = (idx + 1, score, cand, normalizedLine.count)
                        }
                    } else {
                        bestMatch = (idx + 1, score, cand, normalizedLine.count)
                    }
                }
            }
        }

        guard let bestMatch else { return nil }
        return DiagramSourceLocation(line: bestMatch.line, displayLabel: cleanDisplayLabel(bestMatch.label))
    }

    private static func isStructuralExactMatch(line: String, candidate: String) -> Bool {
        let escaped = NSRegularExpression.escapedPattern(for: candidate)
        let patterns = [
            #"^\s*:\s*"# + escaped + #"\s*;?\s*$"#,
            #"^\s*\*+[+\-_]?\s+"# + escaped + #"\s*$"#,
            #"^\s*(?:else)?if\s*\(\s*"# + escaped + #"\s*\)"#,
            #"^\s*(?:else|while)\s*\(\s*"# + escaped + #"\s*\)"#,
            #"^\s*(?:alt|else|opt|loop|group|par|title|header|footer|caption)\s+"# + escaped + #"\s*$"#,
            #"\bas\s+"# + escaped + #"(?:\s|$|\{)"#,
            #""\#(candidate)""#
        ]

        // Wait: escaped regex pattern uses `escaped`, while quoted check uses literal `candidate`
        for (i, pattern) in patterns.enumerated() {
            if i == patterns.count - 1 {
                if line.range(of: "\"\(candidate)\"", options: .caseInsensitive) != nil {
                    return true
                }
                continue
            }
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
               regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil {
                return true
            }
        }
        return false
    }

    // MARK: - Normalization & Formatting

    private static func normalizePlantUMLText(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "«", with: "<<")
            .replacingOccurrences(of: "»", with: ">>")
    }

    private static func collapseSpaces(_ raw: String) -> String {
        raw.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    private static func preferredDisplayLabel(hit: DiagramHitContext, fallbackLine: String) -> String {
        if let clicked = hit.clickedText {
            let clean = collapseSpaces(clicked)
            if !clean.isEmpty {
                return cleanDisplayLabel(clean)
            }
        }
        if let firstGroup = hit.groupTexts.first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            return cleanDisplayLabel(firstGroup)
        }
        if let qn = hit.qualifiedName, !qn.isEmpty {
            return cleanDisplayLabel(qn)
        }
        return cleanDisplayLabel(fallbackLine)
    }

    private static func cleanDisplayLabel(_ text: String) -> String {
        let collapsed = collapseSpaces(text)
        if collapsed.count <= 36 {
            return collapsed
        }
        let endIdx = collapsed.index(collapsed.startIndex, offsetBy: 35)
        return String(collapsed[..<endIdx]) + "…"
    }
}
