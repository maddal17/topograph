import CryptoKit
import Foundation

public struct MarkdownPlantUMLBlock: Sendable, Equatable {
    public let index: Int
    public let contentHash: String
    public let rawCode: String
    public let normalizedSource: String
    public let startLine: Int

    public init(
        index: Int,
        contentHash: String,
        rawCode: String,
        normalizedSource: String,
        startLine: Int
    ) {
        self.index = index
        self.contentHash = contentHash
        self.rawCode = rawCode
        self.normalizedSource = normalizedSource
        self.startLine = startLine
    }
}

public struct MarkdownEmbeddedDiagramEntry: Codable, Sendable, Equatable {
    public let index: Int
    public let hash: String
    public let svg: String?
    public let error: String?
    public let startLine: Int
    public let pending: Bool

    public init(
        index: Int,
        hash: String,
        svg: String?,
        error: String?,
        startLine: Int,
        pending: Bool
    ) {
        self.index = index
        self.hash = hash
        self.svg = svg
        self.error = error
        self.startLine = startLine
        self.pending = pending
    }
}

public enum MarkdownPlantUMLSupport {
    public static func sha256Hex(_ text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func normalizePlantUMLSource(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("@start") {
            return raw
        }
        return "@startuml\n\(raw)\n@enduml"
    }

    public static func extractBlocks(from markdown: String) -> [MarkdownPlantUMLBlock] {
        let normalized = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")

        var blocks: [MarkdownPlantUMLBlock] = []
        var activeFenceChar: Character?
        var activeFenceLength = 0
        var activeIsPlantUML = false
        var bodyStartLine = 1
        var bodyLines: [String] = []

        for (zeroBasedIdx, line) in lines.enumerated() {
            let lineNumber = zeroBasedIdx + 1

            if let fenceChar = activeFenceChar {
                if isClosingFence(line: line, fenceChar: fenceChar, minLength: activeFenceLength) {
                    if activeIsPlantUML {
                        let rawCode = bodyLines.joined(separator: "\n")
                        let normSource = normalizePlantUMLSource(rawCode)
                        let hash = sha256Hex(normSource)
                        blocks.append(
                            MarkdownPlantUMLBlock(
                                index: blocks.count,
                                contentHash: hash,
                                rawCode: rawCode,
                                normalizedSource: normSource,
                                startLine: bodyStartLine
                            )
                        )
                    }
                    activeFenceChar = nil
                    activeFenceLength = 0
                    activeIsPlantUML = false
                    bodyLines = []
                } else if activeIsPlantUML {
                    bodyLines.append(line)
                }
                continue
            }

            if let opening = parseOpeningFence(line: line) {
                activeFenceChar = opening.char
                activeFenceLength = opening.length
                let langToken = opening.info
                    .split(whereSeparator: { $0.isWhitespace })
                    .first
                    .map { String($0).lowercased() } ?? ""
                activeIsPlantUML = (langToken == "plantuml" || langToken == "puml")
                bodyStartLine = lineNumber + 1
                bodyLines = []
            }
        }

        // Handle unclosed fence gracefully if it was marked plantuml/puml
        if activeFenceChar != nil && activeIsPlantUML && !bodyLines.isEmpty {
            let rawCode = bodyLines.joined(separator: "\n")
            let normSource = normalizePlantUMLSource(rawCode)
            let hash = sha256Hex(normSource)
            blocks.append(
                MarkdownPlantUMLBlock(
                    index: blocks.count,
                    contentHash: hash,
                    rawCode: rawCode,
                    normalizedSource: normSource,
                    startLine: bodyStartLine
                )
            )
        }

        return blocks
    }

    private static func stripLeadingSpaces(from line: String, maxCount: Int = 3) -> Substring {
        var idx = line.startIndex
        var count = 0
        while idx < line.endIndex && count < maxCount && line[idx] == " " {
            idx = line.index(after: idx)
            count += 1
        }
        return line[idx...]
    }

    private static func parseOpeningFence(line: String) -> (char: Character, length: Int, info: String)? {
        let content = stripLeadingSpaces(from: line)
        guard let first = content.first, first == "`" || first == "~" else {
            return nil
        }
        var idx = content.startIndex
        var length = 0
        while idx < content.endIndex && content[idx] == first {
            length += 1
            idx = content.index(after: idx)
        }
        guard length >= 3 else { return nil }
        let info = content[idx...].trimmingCharacters(in: .whitespaces)
        // Per CommonMark, backtick info strings cannot contain backticks
        if first == "`" && info.contains("`") {
            return nil
        }
        return (first, length, info)
    }

    private static func isClosingFence(line: String, fenceChar: Character, minLength: Int) -> Bool {
        let content = stripLeadingSpaces(from: line)
        var idx = content.startIndex
        var length = 0
        while idx < content.endIndex && content[idx] == fenceChar {
            length += 1
            idx = content.index(after: idx)
        }
        guard length >= minLength else { return false }
        let trailing = content[idx...]
        return trailing.allSatisfy { $0 == " " || $0 == "\t" }
    }
}
