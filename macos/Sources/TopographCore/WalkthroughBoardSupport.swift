import Foundation

public enum CodePeekFreshness: String, Codable, Sendable {
    case fresh
    case shifted
    case stale
    case missing
}

public struct CodePeekPin: Codable, Sendable, Equatable {
    public let line: Int
    public let note: String

    public init(line: Int, note: String) {
        self.line = line
        self.note = note
    }
}

public struct CodePeekBlock: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(blockIndex):\(blockID ?? path)" }
    public let blockIndex: Int
    public let blockID: String?
    public let repoAlias: String?
    public let path: String
    public let startLine: Int
    public let endLine: Int
    public let symbol: String?
    public let commitSHA: String?
    public let caption: String?
    public let pins: [CodePeekPin]

    public init(
        blockIndex: Int,
        blockID: String? = nil,
        repoAlias: String? = nil,
        path: String,
        startLine: Int = 1,
        endLine: Int = 40,
        symbol: String? = nil,
        commitSHA: String? = nil,
        caption: String? = nil,
        pins: [CodePeekPin] = []
    ) {
        self.blockIndex = blockIndex
        self.blockID = blockID
        self.repoAlias = repoAlias
        self.path = path
        self.startLine = max(1, startLine)
        self.endLine = max(max(1, startLine), endLine)
        self.symbol = symbol
        self.commitSHA = commitSHA
        self.caption = caption
        self.pins = pins
    }
}

public struct CodePeekSnippetLine: Codable, Sendable, Equatable {
    public let lineNumber: Int
    public let text: String
    public let pinNote: String?

    public init(lineNumber: Int, text: String, pinNote: String? = nil) {
        self.lineNumber = lineNumber
        self.text = text
        self.pinNote = pinNote
    }
}

public struct ResolvedCodePeek: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(blockIndex):\(blockID ?? relativePath)" }
    public let blockIndex: Int
    public let blockID: String?
    public let repoAlias: String?
    public let relativePath: String
    public let absolutePath: String?
    public let startLine: Int
    public let endLine: Int
    public let symbol: String?
    public let expectedCommit: String?
    public let currentCommit: String?
    public let caption: String?
    public let freshness: CodePeekFreshness
    public let freshnessMessage: String
    public let lines: [CodePeekSnippetLine]

    public func toDictionary() -> [String: Any] {
        var d: [String: Any] = [
            "blockIndex": blockIndex,
            "relativePath": relativePath,
            "startLine": startLine,
            "endLine": endLine,
            "freshness": freshness.rawValue,
            "freshnessMessage": freshnessMessage,
            "lines": lines.map { line -> [String: Any] in
                var ld: [String: Any] = [
                    "lineNumber": line.lineNumber,
                    "text": line.text
                ]
                if let pin = line.pinNote { ld["pinNote"] = pin }
                return ld
            }
        ]
        if let blockID { d["id"] = blockID }
        if let repoAlias { d["repoAlias"] = repoAlias }
        if let absolutePath { d["absolutePath"] = absolutePath }
        if let symbol { d["symbol"] = symbol }
        if let expectedCommit { d["expectedCommit"] = expectedCommit }
        if let currentCommit { d["currentCommit"] = currentCommit }
        if let caption { d["caption"] = caption }
        return d
    }
}

public struct EvidenceBlock: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(blockIndex):\(path ?? title)" }
    public let blockIndex: Int
    public let kind: String
    public let title: String
    public let path: String?
    public let caption: String?
    public let command: String?
    public let exitCode: Int?
    public let inlineContent: String?

    public func toDictionary() -> [String: Any] {
        var d: [String: Any] = [
            "blockIndex": blockIndex,
            "kind": kind,
            "title": title
        ]
        if let path { d["path"] = path }
        if let caption { d["caption"] = caption }
        if let command { d["command"] = command }
        if let exitCode { d["exitCode"] = exitCode }
        if let inlineContent { d["inlineContent"] = inlineContent }
        return d
    }
}

public struct GoDeeperLink: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(title)::\(path)" }
    public let title: String
    public let description: String?
    public let path: String
    public let lensID: String?

    public func toDictionary() -> [String: Any] {
        var d: [String: Any] = [
            "title": title,
            "path": path
        ]
        if let description { d["description"] = description }
        if let lensID { d["lensId"] = lensID }
        return d
    }
}

public struct GoDeeperBlock: Codable, Sendable, Equatable, Identifiable {
    public var id: Int { blockIndex }
    public let blockIndex: Int
    public let links: [GoDeeperLink]

    public func toDictionary() -> [String: Any] {
        [
            "blockIndex": blockIndex,
            "links": links.map { $0.toDictionary() }
        ]
    }
}

public struct WalkthroughPageEntry: Codable, Sendable, Equatable, Identifiable {
    public var id: String { path }
    public let index: Int
    public let title: String
    public let path: String
    public let isCurrent: Bool

    public func toDictionary() -> [String: Any] {
        [
            "index": index,
            "title": title,
            "path": path,
            "isCurrent": isCurrent
        ]
    }
}

public struct WalkthroughResolution: Sendable, Equatable {
    public let isWalkthrough: Bool
    public let codePeeks: [ResolvedCodePeek]
    public let evidence: [EvidenceBlock]
    public let goDeeper: [GoDeeperBlock]
    public let pages: [WalkthroughPageEntry]

    public func toJSONString() -> String {
        let payload: [String: Any] = [
            "isWalkthrough": isWalkthrough,
            "codePeeks": codePeeks.map { $0.toDictionary() },
            "evidence": evidence.map { $0.toDictionary() },
            "goDeeper": goDeeper.map { $0.toDictionary() },
            "pages": pages.map { $0.toDictionary() }
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
              let str = String(data: data, encoding: .utf8) else {
            return "{\"isWalkthrough\":false,\"codePeeks\":[],\"evidence\":[],\"goDeeper\":[],\"pages\":[]}"
        }
        return str
    }
}

public enum WalkthroughBoardSupport {
    public static let attachmentsFolderName = ".topograph-attachments"

    public static func isWalkthroughBoard(source: String, fileURL: URL? = nil) -> Bool {
        let fm = MarkdownFrontmatterParser.parse(source)
        let dict = fm.dictionary
        if let typeVal = dict["type"]?.lowercased(), typeVal == "walkthrough" || typeVal == "board" {
            return true
        }
        if let boardVal = dict["board"]?.lowercased(), boardVal == "true" || boardVal == "yes" {
            return true
        }
        let lower = source.lowercased()
        if lower.contains("```code_peek") || lower.contains("```evidence") || lower.contains("```go_deeper") {
            return true
        }
        if let fileURL {
            let sidecar = fileURL.deletingPathExtension().appendingPathExtension("topograph-board.json")
            if FileManager.default.fileExists(atPath: sidecar.path) {
                return true
            }
        }
        return false
    }

    public static func parseAndResolve(
        source: String,
        documentURL: URL?,
        workspaceURL: URL?
    ) -> WalkthroughResolution {
        let fm = MarkdownFrontmatterParser.parse(source)
        let blocks = extractFencedBlocks(from: source)

        let rawPeeks = blocks.filter { $0.language == "code_peek" }
        let rawEvidence = blocks.filter { $0.language == "evidence" }
        let rawGoDeeper = blocks.filter { $0.language == "go_deeper" }

        let config = TopographLintConfig.load(workspaceURL: workspaceURL).config
        let resolvedPeeks = rawPeeks.enumerated().map { idx, blk in
            let parsed = parseCodePeekBlock(blk.body, blockIndex: idx)
            return resolveCodePeek(parsed, workspaceURL: workspaceURL, documentURL: documentURL, config: config)
        }
        let evidence = rawEvidence.enumerated().map { idx, blk in
            parseEvidenceBlock(blk.body, blockIndex: idx)
        }
        let goDeeper = rawGoDeeper.enumerated().map { idx, blk in
            GoDeeperBlock(blockIndex: idx, links: parseGoDeeperLinks(blk.body))
        }

        // Parse optional `pages:` list from frontmatter
        let pages = parsePages(frontmatter: fm, documentURL: documentURL)
        let isWT = isWalkthroughBoard(source: source, fileURL: documentURL)

        return WalkthroughResolution(
            isWalkthrough: isWT,
            codePeeks: resolvedPeeks,
            evidence: evidence,
            goDeeper: goDeeper,
            pages: pages
        )
    }

    // MARK: - Block Extraction

    private struct FencedBlock {
        let language: String
        let body: String
    }

    private static func extractFencedBlocks(from source: String) -> [FencedBlock] {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var blocks: [FencedBlock] = []
        var activeLang: String?
        var fenceLen = 0
        var buffer: [String] = []

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let lang = activeLang {
                if trimmed.hasPrefix(String(repeating: "`", count: fenceLen)) &&
                    trimmed.dropFirst(fenceLen).trimmingCharacters(in: .whitespaces).isEmpty {
                    blocks.append(FencedBlock(language: lang, body: buffer.joined(separator: "\n")))
                    activeLang = nil
                    fenceLen = 0
                    buffer.removeAll()
                } else {
                    buffer.append(line)
                }
            } else if trimmed.hasPrefix("```") {
                var backticks = 0
                for ch in trimmed {
                    if ch == "`" { backticks += 1 } else { break }
                }
                let lang = trimmed.dropFirst(backticks)
                    .trimmingCharacters(in: .whitespaces)
                    .split(separator: " ")
                    .first
                    .map { $0.lowercased() } ?? ""
                if lang == "code_peek" || lang == "evidence" || lang == "go_deeper" {
                    activeLang = lang
                    fenceLen = backticks
                    buffer.removeAll()
                }
            }
        }
        return blocks
    }

    // MARK: - Code Peek Parsing & Resolution

    public static func parseCodePeekBlock(_ body: String, blockIndex: Int) -> CodePeekBlock {
        if let jsonData = body.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] {
            let path = (obj["path"] as? String) ?? ""
            let repo = obj["repo"] as? String ?? obj["repoAlias"] as? String
            let lineRange = parseLineRange(obj["lines"] ?? obj["line"])
            let start = (obj["startLine"] as? Int) ?? lineRange.start
            let end = (obj["endLine"] as? Int) ?? lineRange.end
            let symbol = obj["symbol"] as? String
            let commit = (obj["commit"] as? String) ?? (obj["commitSHA"] as? String)
            let caption = obj["caption"] as? String
            let blockID = obj["id"] as? String
            var pins: [CodePeekPin] = []
            if let pinArr = obj["pins"] as? [[String: Any]] {
                for p in pinArr {
                    if let ln = p["line"] as? Int, let note = p["note"] as? String {
                        pins.append(CodePeekPin(line: ln, note: note))
                    }
                }
            } else if let pinDict = obj["pins"] as? [String: String] {
                for (k, v) in pinDict {
                    if let ln = Int(k) { pins.append(CodePeekPin(line: ln, note: v)) }
                }
            }
            return CodePeekBlock(
                blockIndex: blockIndex,
                blockID: blockID,
                repoAlias: repo,
                path: path,
                startLine: start,
                endLine: end,
                symbol: symbol,
                commitSHA: commit,
                caption: caption,
                pins: pins
            )
        }

        // Simple YAML-style key: value parser
        let kv = parseSimpleKV(body)
        let lineRange = parseLineRange(kv["lines"] ?? kv["line"])
        var pins: [CodePeekPin] = []
        for rawLine in body.components(separatedBy: .newlines) {
            let t = rawLine.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("- ") {
                let item = String(t.dropFirst(2))
                if let colon = item.firstIndex(of: ":") {
                    let lnStr = String(item[..<colon]).trimmingCharacters(in: .whitespaces)
                    let note = stripQuotes(String(item[item.index(after: colon)...]).trimmingCharacters(in: .whitespaces))
                    if let ln = Int(lnStr), !note.isEmpty {
                        pins.append(CodePeekPin(line: ln, note: note))
                    }
                }
            }
        }
        return CodePeekBlock(
            blockIndex: blockIndex,
            blockID: kv["id"],
            repoAlias: kv["repo"] ?? kv["repoAlias"],
            path: kv["path"] ?? "",
            startLine: lineRange.start,
            endLine: lineRange.end,
            symbol: kv["symbol"],
            commitSHA: kv["commit"] ?? kv["commitSHA"],
            caption: kv["caption"],
            pins: pins
        )
    }

    public static func resolveCodePeek(
        _ block: CodePeekBlock,
        workspaceURL: URL?,
        documentURL: URL?,
        config: TopographLintConfig
    ) -> ResolvedCodePeek {
        let baseRoot = workspaceURL ?? documentURL?.deletingLastPathComponent()
        guard let root = baseRoot,
              !block.path.isEmpty,
              let resolved = LinkedRepoResolver.resolveFile(
                spec: block.path,
                explicitRepoAlias: block.repoAlias,
                workspaceURL: root,
                config: config
              ),
              resolved.exists,
              let content = try? String(contentsOf: resolved.fileURL, encoding: .utf8) else {
            return ResolvedCodePeek(
                blockIndex: block.blockIndex,
                blockID: block.blockID,
                repoAlias: block.repoAlias,
                relativePath: block.path,
                absolutePath: nil,
                startLine: block.startLine,
                endLine: block.endLine,
                symbol: block.symbol,
                expectedCommit: block.commitSHA,
                currentCommit: nil,
                caption: block.caption,
                freshness: .missing,
                freshnessMessage: "Target file not found in workspace or linkedRepos.",
                lines: []
            )
        }

        let allLines = content.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        let currentSHA = LinkedRepoResolver.headSHA(for: resolved.repoRootURL)

        var startLine = max(1, min(block.startLine, max(1, allLines.count)))
        var endLine = max(startLine, min(block.endLine, max(1, allLines.count)))
        var freshness: CodePeekFreshness = .fresh
        var freshnessMsg = "Up to date"

        if let symbol = block.symbol?.trimmingCharacters(in: .whitespaces), !symbol.isEmpty {
            let expectedSlice = allLines[(startLine - 1)..<endLine].joined(separator: "\n")
            if !expectedSlice.contains(symbol) {
                if let movedIdx = allLines.firstIndex(where: { $0.contains(symbol) }) {
                    let span = max(1, endLine - startLine)
                    let delta = (movedIdx + 1) - startLine
                    startLine = max(1, movedIdx + 1)
                    endLine = min(allLines.count, startLine + span)
                    freshness = .shifted
                    freshnessMsg = "Symbol '\(symbol)' shifted \(delta > 0 ? "+\(delta)" : "\(delta)") lines."
                } else {
                    freshness = .stale
                    freshnessMsg = "Symbol '\(symbol)' not found in file."
                }
            }
        }

        if freshness == .fresh, let expected = block.commitSHA?.trimmingCharacters(in: .whitespaces), !expected.isEmpty, let current = currentSHA {
            let expLower = expected.lowercased()
            let curLower = current.lowercased()
            if !curLower.hasPrefix(expLower) && !expLower.hasPrefix(curLower) {
                freshness = .stale
                freshnessMsg = "Repo HEAD (\(String(current.prefix(7)))) differs from anchored commit (\(String(expected.prefix(7))))."
            }
        }

        var pinMap: [Int: String] = [:]
        for p in block.pins { pinMap[p.line] = p.note }

        var snippetLines: [CodePeekSnippetLine] = []
        if !allLines.isEmpty {
            for lineNo in startLine...endLine {
                snippetLines.append(CodePeekSnippetLine(
                    lineNumber: lineNo,
                    text: allLines[lineNo - 1],
                    pinNote: pinMap[lineNo]
                ))
            }
        }

        return ResolvedCodePeek(
            blockIndex: block.blockIndex,
            blockID: block.blockID,
            repoAlias: resolved.repoAlias,
            relativePath: resolved.relativePath,
            absolutePath: resolved.fileURL.path,
            startLine: startLine,
            endLine: endLine,
            symbol: block.symbol,
            expectedCommit: block.commitSHA,
            currentCommit: currentSHA,
            caption: block.caption,
            freshness: freshness,
            freshnessMessage: freshnessMsg,
            lines: snippetLines
        )
    }

    // MARK: - Evidence Parsing & Attachment

    public static func parseEvidenceBlock(_ body: String, blockIndex: Int) -> EvidenceBlock {
        if let jsonData = body.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any] {
            let path = obj["path"] as? String
            let kind = (obj["kind"] as? String) ?? inferEvidenceKind(path: path)
            return EvidenceBlock(
                blockIndex: blockIndex,
                kind: kind,
                title: (obj["title"] as? String) ?? (obj["label"] as? String) ?? (path.map { ($0 as NSString).lastPathComponent } ?? "Evidence"),
                path: path,
                caption: (obj["caption"] as? String) ?? (obj["note"] as? String),
                command: obj["command"] as? String,
                exitCode: obj["exit_code"] as? Int ?? obj["exitCode"] as? Int,
                inlineContent: obj["content"] as? String
            )
        }
        let kv = parseSimpleKV(body)
        let path = kv["path"]
        let kind = kv["kind"] ?? inferEvidenceKind(path: path)
        return EvidenceBlock(
            blockIndex: blockIndex,
            kind: kind,
            title: kv["title"] ?? kv["label"] ?? (path.map { ($0 as NSString).lastPathComponent } ?? "Evidence"),
            path: path,
            caption: kv["caption"] ?? kv["note"],
            command: kv["command"],
            exitCode: kv["exit_code"].flatMap { Int($0) } ?? kv["exitCode"].flatMap { Int($0) },
            inlineContent: kv["content"]
        )
    }

    public static func inferEvidenceKind(path: String?) -> String {
        guard let path else { return "log" }
        let ext = (path as NSString).pathExtension.lowercased()
        switch ext {
        case "png", "jpg", "jpeg", "gif", "webp", "svg": return "screenshot"
        case "http", "rest", "har": return "http"
        default: return "log"
        }
    }

    public struct EvidenceAttachResult: Sendable, Equatable {
        public let boardPath: String
        public let attachedPath: String
        public let relativePath: String
        public let kind: String

        public func toDictionary() -> [String: Any] {
            [
                "ok": true,
                "boardPath": boardPath,
                "attachedPath": attachedPath,
                "relativePath": relativePath,
                "kind": kind
            ]
        }
    }

    public static func attachEvidence(
        sourceFileURL: URL,
        toBoardURL boardURL: URL,
        label: String? = nil,
        note: String? = nil,
        kind: String? = nil,
        copyIntoAssets: Bool = true
    ) throws -> EvidenceAttachResult {
        let fm = FileManager.default
        let srcURL = sourceFileURL.standardizedFileURL
        guard fm.fileExists(atPath: srcURL.path) else {
            throw NSError(domain: "TopographWalkthrough", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Evidence file does not exist: \(srcURL.path)"
            ])
        }

        let boardDir = boardURL.deletingLastPathComponent()
        try fm.createDirectory(at: boardDir, withIntermediateDirectories: true)

        let targetURL: URL
        let relPath: String
        if copyIntoAssets {
            let assetsDir = boardDir.appendingPathComponent(attachmentsFolderName, isDirectory: true)
            try fm.createDirectory(at: assetsDir, withIntermediateDirectories: true)
            let stem = srcURL.deletingPathExtension().lastPathComponent
            let ext = srcURL.pathExtension
            var candidate = assetsDir.appendingPathComponent(srcURL.lastPathComponent)
            var counter = 1
            while fm.fileExists(atPath: candidate.path) {
                let name = ext.isEmpty ? "\(stem)-\(counter)" : "\(stem)-\(counter).\(ext)"
                candidate = assetsDir.appendingPathComponent(name)
                counter += 1
            }
            try fm.copyItem(at: srcURL, to: candidate)
            targetURL = candidate
            relPath = "\(attachmentsFolderName)/\(candidate.lastPathComponent)"
        } else {
            targetURL = srcURL
            relPath = srcURL.path
        }

        let resolvedKind = kind ?? inferEvidenceKind(path: targetURL.path)
        let title = label?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? label!.trimmingCharacters(in: .whitespacesAndNewlines)
            : srcURL.lastPathComponent

        var jsonDict: [String: Any] = [
            "kind": resolvedKind,
            "title": title,
            "path": relPath
        ]
        if let note, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            jsonDict["caption"] = SecretRedactor.redact(note.trimmingCharacters(in: .whitespacesAndNewlines)).redacted
        }
        let jsonData = try JSONSerialization.data(withJSONObject: jsonDict, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        let jsonStr = String(data: jsonData, encoding: .utf8) ?? "{}"

        let block = "\n\n```evidence\n\(jsonStr)\n```\n"
        let existing = (try? String(contentsOf: boardURL, encoding: .utf8))
            ?? "---\ntype: walkthrough\ntitle: \(boardURL.deletingPathExtension().lastPathComponent)\n---\n\n# \(boardURL.deletingPathExtension().lastPathComponent)\n"
        let updated = existing + block
        try updated.write(to: boardURL, atomically: true, encoding: .utf8)

        return EvidenceAttachResult(
            boardPath: boardURL.path,
            attachedPath: targetURL.path,
            relativePath: relPath,
            kind: resolvedKind
        )
    }

    // MARK: - Go Deeper & Pages

    public static func parseGoDeeperLinks(_ body: String) -> [GoDeeperLink] {
        if let jsonData = body.data(using: .utf8) {
            if let arr = try? JSONSerialization.jsonObject(with: jsonData) as? [[String: Any]] {
                return arr.compactMap { obj in
                    guard let path = obj["path"] as? String, !path.isEmpty else { return nil }
                    let title = (obj["title"] as? String) ?? (path as NSString).lastPathComponent
                    return GoDeeperLink(
                        title: title,
                        description: obj["description"] as? String,
                        path: path,
                        lensID: (obj["lens"] as? String) ?? (obj["lensId"] as? String)
                    )
                }
            }
            if let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
               let arr = root["links"] as? [[String: Any]] {
                return arr.compactMap { obj in
                    guard let path = obj["path"] as? String, !path.isEmpty else { return nil }
                    let title = (obj["title"] as? String) ?? (path as NSString).lastPathComponent
                    return GoDeeperLink(
                        title: title,
                        description: obj["description"] as? String,
                        path: path,
                        lensID: (obj["lens"] as? String) ?? (obj["lensId"] as? String)
                    )
                }
            }
        }
        return []
    }

    private static func parsePages(frontmatter: ParsedMarkdownFrontmatter, documentURL: URL?) -> [WalkthroughPageEntry] {
        guard let pagesEntry = frontmatter.entries.first(where: { $0.key.lowercased() == "pages" }),
              let list = pagesEntry.listValues, !list.isEmpty else {
            return []
        }
        let currentName = documentURL?.lastPathComponent ?? ""
        return list.enumerated().map { idx, raw in
            let parts = raw.split(separator: "|", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            let path = parts[0]
            let title = parts.count > 1 ? parts[1] : ((path as NSString).lastPathComponent as NSString).deletingPathExtension
            let isCurrent = !currentName.isEmpty && (path == currentName || (path as NSString).lastPathComponent == currentName)
            return WalkthroughPageEntry(index: idx, title: title, path: path, isCurrent: isCurrent)
        }
    }

    // MARK: - Helpers

    private static func parseSimpleKV(_ body: String) -> [String: String] {
        var dict: [String: String] = [:]
        for rawLine in body.components(separatedBy: .newlines) {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix("- ") || rawLine.hasPrefix("  ") {
                continue
            }
            guard let colon = trimmed.firstIndex(of: ":") else { continue }
            let key = String(trimmed[..<colon]).trimmingCharacters(in: .whitespaces)
            let val = stripQuotes(String(trimmed[trimmed.index(after: colon)...]).trimmingCharacters(in: .whitespaces))
            if !key.isEmpty && !val.isEmpty {
                dict[key] = val
            }
        }
        return dict
    }

    private static func parseLineRange(_ raw: Any?) -> (start: Int, end: Int) {
        if let n = raw as? Int {
            return (max(1, n), max(1, n))
        }
        guard let s = raw as? String else { return (1, 40) }
        let cleaned = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.contains("-") {
            let parts = cleaned.split(separator: "-", maxSplits: 1).map { Int($0.trimmingCharacters(in: .whitespaces)) }
            let start = max(1, parts.first.flatMap { $0 } ?? 1)
            let end = max(start, parts.last.flatMap { $0 } ?? start)
            return (start, end)
        }
        if let single = Int(cleaned) {
            return (max(1, single), max(1, single))
        }
        return (1, 40)
    }

    private static func stripQuotes(_ raw: String) -> String {
        if raw.count >= 2 && ((raw.hasPrefix("\"") && raw.hasSuffix("\"")) || (raw.hasPrefix("'") && raw.hasSuffix("'"))) {
            return String(raw.dropFirst().dropLast())
        }
        return raw
    }
}
