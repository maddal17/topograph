import Foundation

public enum AgentKind: String, Codable, Sendable, CaseIterable {
    case antigravity
    case claude

    public var displayName: String {
        switch self {
        case .antigravity: return "Antigravity"
        case .claude: return "Claude Code"
        }
    }
}

public struct AgentSessionCommit: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(repoPath)::\(commitSHA)" }
    public let sessionID: String
    public let repoPath: String
    public let commitSHA: String
    public let commitSubject: String?
    public let linkedAt: Double

    public var shortSHA: String { String(commitSHA.prefix(7)) }

    public init(
        sessionID: String,
        repoPath: String,
        commitSHA: String,
        commitSubject: String? = nil,
        linkedAt: Double = Date().timeIntervalSince1970
    ) {
        self.sessionID = sessionID
        self.repoPath = repoPath
        self.commitSHA = commitSHA
        self.commitSubject = commitSubject
        self.linkedAt = linkedAt
    }

    public func toDictionary() -> [String: Any] {
        var d: [String: Any] = [
            "sessionId": sessionID,
            "repoPath": repoPath,
            "commitSha": commitSHA,
            "shortSha": shortSHA,
            "linkedAt": linkedAt
        ]
        if let commitSubject { d["commitSubject"] = commitSubject }
        return d
    }
}

public struct AgentSessionFile: Codable, Sendable, Equatable, Identifiable {
    public var id: String { canonicalPath }
    public let sessionID: String
    public let repoPath: String
    public let relativePath: String
    public let canonicalPath: String

    public init(sessionID: String, repoPath: String, relativePath: String, canonicalPath: String) {
        self.sessionID = sessionID
        self.repoPath = repoPath
        self.relativePath = relativePath
        self.canonicalPath = canonicalPath
    }

    public func toDictionary() -> [String: Any] {
        [
            "sessionId": sessionID,
            "repoPath": repoPath,
            "relativePath": relativePath,
            "canonicalPath": canonicalPath
        ]
    }
}

public struct AgentSessionRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String { sessionID }
    public let sessionID: String
    public let agent: AgentKind
    public let title: String
    public let modelName: String?
    public let startedAt: Double
    public let updatedAt: Double
    public let cwd: String?
    public let workspacePaths: [String]
    public let transcriptPath: String?
    public let artifactDir: String?
    public let subagentCount: Int
    public var commits: [AgentSessionCommit]
    public var files: [AgentSessionFile]

    public init(
        sessionID: String,
        agent: AgentKind,
        title: String,
        modelName: String? = nil,
        startedAt: Double = Date().timeIntervalSince1970,
        updatedAt: Double = Date().timeIntervalSince1970,
        cwd: String? = nil,
        workspacePaths: [String] = [],
        transcriptPath: String? = nil,
        artifactDir: String? = nil,
        subagentCount: Int = 0,
        commits: [AgentSessionCommit] = [],
        files: [AgentSessionFile] = []
    ) {
        self.sessionID = sessionID
        self.agent = agent
        self.title = title
        self.modelName = modelName
        self.startedAt = startedAt
        self.updatedAt = updatedAt
        self.cwd = cwd
        self.workspacePaths = workspacePaths
        self.transcriptPath = transcriptPath
        self.artifactDir = artifactDir
        self.subagentCount = subagentCount
        self.commits = commits
        self.files = files
    }

    public func toDictionary() -> [String: Any] {
        var d: [String: Any] = [
            "sessionId": sessionID,
            "agent": agent.rawValue,
            "title": title,
            "startedAt": startedAt,
            "updatedAt": updatedAt,
            "workspacePaths": workspacePaths,
            "subagentCount": subagentCount,
            "commits": commits.map { $0.toDictionary() },
            "files": files.map { $0.toDictionary() }
        ]
        if let modelName { d["modelName"] = modelName }
        if let cwd { d["cwd"] = cwd }
        if let transcriptPath { d["transcriptPath"] = transcriptPath }
        if let artifactDir { d["artifactDir"] = artifactDir }
        return d
    }
}

public struct AgentTranscriptTurn: Codable, Sendable, Equatable, Identifiable {
    public var id: Int { index }
    public let index: Int
    public let role: String
    public let timestamp: String?
    public let text: String
    public let toolName: String?
    public let toolSummary: String?
    public let subagentID: String?
    public let rawLineNumber: Int

    public init(
        index: Int,
        role: String,
        timestamp: String? = nil,
        text: String,
        toolName: String? = nil,
        toolSummary: String? = nil,
        subagentID: String? = nil,
        rawLineNumber: Int
    ) {
        self.index = index
        self.role = role
        self.timestamp = timestamp
        self.text = text
        self.toolName = toolName
        self.toolSummary = toolSummary
        self.subagentID = subagentID
        self.rawLineNumber = rawLineNumber
    }

    public func toDictionary() -> [String: Any] {
        var d: [String: Any] = [
            "index": index,
            "role": role,
            "text": text,
            "rawLineNumber": rawLineNumber
        ]
        if let timestamp { d["timestamp"] = timestamp }
        if let toolName { d["toolName"] = toolName }
        if let toolSummary { d["toolSummary"] = toolSummary }
        if let subagentID { d["subagentId"] = subagentID }
        return d
    }
}

public struct AgentTranscriptPage: Sendable, Equatable {
    public let sessionID: String
    public let agent: AgentKind
    public let totalTurns: Int
    public let offset: Int
    public let turns: [AgentTranscriptTurn]
    public let redactionCount: Int

    public init(
        sessionID: String,
        agent: AgentKind,
        totalTurns: Int,
        offset: Int,
        turns: [AgentTranscriptTurn],
        redactionCount: Int
    ) {
        self.sessionID = sessionID
        self.agent = agent
        self.totalTurns = totalTurns
        self.offset = offset
        self.turns = turns
        self.redactionCount = redactionCount
    }

    public func toDictionary() -> [String: Any] {
        [
            "sessionId": sessionID,
            "agent": agent.rawValue,
            "totalTurns": totalTurns,
            "offset": offset,
            "redactionCount": redactionCount,
            "turns": turns.map { $0.toDictionary() }
        ]
    }
}

public enum AgentTranscriptParser {
    /// Parses a normalized page of turns from an Antigravity or Claude Code JSONL transcript file.
    public static func readTurns(
        from transcriptURL: URL,
        agent: AgentKind,
        sessionID: String,
        offset: Int = 0,
        limit: Int = 50,
        redact: Bool = true
    ) -> AgentTranscriptPage {
        guard let content = try? String(contentsOf: transcriptURL, encoding: .utf8) else {
            return AgentTranscriptPage(sessionID: sessionID, agent: agent, totalTurns: 0, offset: offset, turns: [], redactionCount: 0)
        }
        let lines = content.components(separatedBy: .newlines)
        var allTurns: [AgentTranscriptTurn] = []
        var totalRedactions = 0

        for (lineIdx, rawLine) in lines.enumerated() {
            let trimmed = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  let data = trimmed.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                continue
            }

            let parsed: [AgentTranscriptTurn]
            switch agent {
            case .antigravity:
                parsed = parseAntigravityLine(obj, rawLineNumber: lineIdx + 1, startIndex: allTurns.count)
            case .claude:
                parsed = parseClaudeLine(obj, rawLineNumber: lineIdx + 1, startIndex: allTurns.count)
            }

            for turn in parsed {
                if redact {
                    let redText = SecretRedactor.redact(turn.text)
                    totalRedactions += redText.redactionCount
                    let redSummary = turn.toolSummary.map { s -> String in
                        let r = SecretRedactor.redact(s)
                        totalRedactions += r.redactionCount
                        return r.redacted
                    }
                    allTurns.append(AgentTranscriptTurn(
                        index: turn.index,
                        role: turn.role,
                        timestamp: turn.timestamp,
                        text: redText.redacted,
                        toolName: turn.toolName,
                        toolSummary: redSummary,
                        subagentID: turn.subagentID,
                        rawLineNumber: turn.rawLineNumber
                    ))
                } else {
                    allTurns.append(turn)
                }
            }
        }

        let safeOffset = max(0, min(offset, allTurns.count))
        let safeLimit = max(1, min(limit, 500))
        let slice = Array(allTurns.dropFirst(safeOffset).prefix(safeLimit))
        return AgentTranscriptPage(
            sessionID: sessionID,
            agent: agent,
            totalTurns: allTurns.count,
            offset: safeOffset,
            turns: slice,
            redactionCount: totalRedactions
        )
    }

    private static func parseAntigravityLine(
        _ obj: [String: Any],
        rawLineNumber: Int,
        startIndex: Int
    ) -> [AgentTranscriptTurn] {
        var turns: [AgentTranscriptTurn] = []
        let ts = (obj["timestamp"] as? String) ?? (obj["createdAt"] as? String) ?? (obj["created_at"] as? String)
        let subagent = (obj["subagentId"] as? String) ?? (obj["subagent_id"] as? String)
        let rawRole = ((obj["role"] as? String) ?? (obj["type"] as? String) ?? (obj["source"] as? String) ?? "assistant").lowercased()

        let role: String
        if rawRole.contains("user") {
            role = "user"
        } else if rawRole.contains("system") {
            role = "system"
        } else if rawRole.contains("tool") {
            role = "tool"
        } else {
            role = "assistant"
        }

        var text = extractString(obj["text"])
            ?? extractString(obj["content"])
            ?? extractString(obj["message"])
            ?? extractString(obj["userInput"])
            ?? ""

        // Nested message.content support
        if text.isEmpty, let msgObj = obj["message"] as? [String: Any] {
            text = extractString(msgObj["content"]) ?? extractContentBlocksText(msgObj["content"])
        } else if text.isEmpty {
            text = extractContentBlocksText(obj["content"])
        }

        var toolName: String? = (obj["toolName"] as? String) ?? (obj["tool_name"] as? String)
        var toolSummary: String? = (obj["toolSummary"] as? String)

        if let toolCall = obj["toolCall"] as? [String: Any] {
            toolName = toolName ?? (toolCall["name"] as? String)
            if toolSummary == nil, let args = toolCall["args"] as? [String: Any] {
                toolSummary = (args["toolSummary"] as? String) ?? (args["Path"] as? String) ?? (args["CommandLine"] as? String)
            }
        }

        if let toolCalls = obj["tool_calls"] as? [[String: Any]], !toolCalls.isEmpty {
            for (i, tc) in toolCalls.enumerated() {
                let tn = (tc["name"] as? String) ?? "tool"
                let tsumm = (tc["args"] as? [String: Any]).flatMap { a in
                    (a["toolSummary"] as? String) ?? (a["Path"] as? String) ?? (a["CommandLine"] as? String)
                }
                turns.append(AgentTranscriptTurn(
                    index: startIndex + i,
                    role: "tool",
                    timestamp: ts,
                    text: i == 0 ? text : "",
                    toolName: tn,
                    toolSummary: tsumm,
                    subagentID: subagent,
                    rawLineNumber: rawLineNumber
                ))
            }
            return turns
        }

        let cleanText = cleanDisplayText(text)
        if !cleanText.isEmpty || toolName != nil {
            turns.append(AgentTranscriptTurn(
                index: startIndex,
                role: role,
                timestamp: ts,
                text: truncateIfNeeded(cleanText, maxLength: 4000),
                toolName: toolName,
                toolSummary: toolSummary.map { truncateIfNeeded($0, maxLength: 240) },
                subagentID: subagent,
                rawLineNumber: rawLineNumber
            ))
        }
        return turns
    }

    private static func parseClaudeLine(
        _ obj: [String: Any],
        rawLineNumber: Int,
        startIndex: Int
    ) -> [AgentTranscriptTurn] {
        let typeStr = ((obj["type"] as? String) ?? "").lowercased()
        let ts = obj["timestamp"] as? String
        let subagent = obj["agentId"] as? String

        if typeStr == "file-history-snapshot" || typeStr == "queue-operation" || typeStr == "summary" {
            return []
        }

        guard let message = obj["message"] as? [String: Any] else {
            return []
        }
        let roleRaw = ((message["role"] as? String) ?? typeStr).lowercased()
        let role = (roleRaw == "user" || roleRaw == "assistant" || roleRaw == "system") ? roleRaw : "assistant"

        var turns: [AgentTranscriptTurn] = []
        if let str = message["content"] as? String {
            let trimmed = cleanDisplayText(str)
            if !trimmed.isEmpty {
                turns.append(AgentTranscriptTurn(
                    index: startIndex,
                    role: role,
                    timestamp: ts,
                    text: truncateIfNeeded(trimmed, maxLength: 4000),
                    subagentID: subagent,
                    rawLineNumber: rawLineNumber
                ))
            }
        } else if let blocks = message["content"] as? [[String: Any]] {
            var collectedText: [String] = []
            for block in blocks {
                let bType = ((block["type"] as? String) ?? "").lowercased()
                if bType == "text", let t = block["text"] as? String {
                    let trimmed = cleanDisplayText(t)
                    if !trimmed.isEmpty { collectedText.append(trimmed) }
                } else if bType == "tool_use" {
                    let name = (block["name"] as? String) ?? "tool"
                    let input = block["input"] as? [String: Any]
                    let summary = input.flatMap { inp in
                        (inp["file_path"] as? String) ?? (inp["command"] as? String) ?? (inp["pattern"] as? String)
                    }
                    turns.append(AgentTranscriptTurn(
                        index: startIndex + turns.count,
                        role: "tool",
                        timestamp: ts,
                        text: "",
                        toolName: name,
                        toolSummary: summary.map { truncateIfNeeded($0, maxLength: 240) },
                        subagentID: subagent,
                        rawLineNumber: rawLineNumber
                    ))
                }
            }
            if !collectedText.isEmpty {
                let joined = collectedText.joined(separator: "\n")
                turns.insert(AgentTranscriptTurn(
                    index: startIndex,
                    role: role,
                    timestamp: ts,
                    text: truncateIfNeeded(joined, maxLength: 4000),
                    subagentID: subagent,
                    rawLineNumber: rawLineNumber
                ), at: 0)
                // Reindex cleanly
                turns = turns.enumerated().map { idx, t in
                    AgentTranscriptTurn(
                        index: startIndex + idx,
                        role: t.role,
                        timestamp: t.timestamp,
                        text: t.text,
                        toolName: t.toolName,
                        toolSummary: t.toolSummary,
                        subagentID: t.subagentID,
                        rawLineNumber: t.rawLineNumber
                    )
                }
            }
        }
        return turns
    }

    // MARK: - Local Session Discovery

    public static func discoverLocalSessions(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        matchingRepoPaths: [String] = [],
        limit: Int = 50
    ) -> [AgentSessionRecord] {
        var found: [AgentSessionRecord] = []
        let normalizedTargets = matchingRepoPaths.map { normalizePath($0) }.filter { !$0.isEmpty }

        found.append(contentsOf: discoverAntigravitySessions(homeDirectory: homeDirectory, targets: normalizedTargets))
        found.append(contentsOf: discoverClaudeSessions(homeDirectory: homeDirectory, targets: normalizedTargets))

        found.sort { $0.updatedAt > $1.updatedAt }
        return Array(found.prefix(max(1, limit)))
    }

    private static func discoverAntigravitySessions(homeDirectory: URL, targets: [String]) -> [AgentSessionRecord] {
        let fm = FileManager.default
        let brainURL = homeDirectory.appendingPathComponent(".gemini/antigravity/brain", isDirectory: true)
        guard let dirs = try? fm.contentsOfDirectory(at: brainURL, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) else {
            return []
        }

        var results: [AgentSessionRecord] = []
        for dir in dirs {
            let transcriptURL = dir.appendingPathComponent(".system_generated/logs/transcript.jsonl")
            guard fm.fileExists(atPath: transcriptURL.path) else { continue }
            let attrs = try? fm.attributesOfItem(atPath: transcriptURL.path)
            let mtime = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            let ctime = (attrs?[.creationDate] as? Date)?.timeIntervalSince1970 ?? mtime

            // Read first ~64KB to extract title and workspace hint without loading huge logs
            let head = readPrefix(of: transcriptURL, maxBytes: 65_536)
            var title = "Antigravity Session \(dir.lastPathComponent.prefix(8))"
            var matched = targets.isEmpty
            var matchedPaths: [String] = []
            var cwd: String?

            if !head.isEmpty {
                for line in head.components(separatedBy: .newlines).prefix(80) {
                    guard let data = line.data(using: .utf8),
                          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                    if title.hasPrefix("Antigravity Session") {
                        let role = ((obj["role"] as? String) ?? (obj["type"] as? String) ?? "").lowercased()
                        if role.contains("user") {
                            let rawText = extractString(obj["text"]) ?? extractString(obj["content"]) ?? extractString(obj["userInput"]) ?? ""
                            let cleaned = cleanTitle(rawText)
                            if !cleaned.isEmpty { title = cleaned }
                        }
                    }
                    if let wsList = obj["workspacePaths"] as? [String] {
                        for wp in wsList {
                            if cwd == nil { cwd = wp }
                            if pathMatchesTargets(wp, targets: targets) {
                                matched = true
                                if !matchedPaths.contains(wp) { matchedPaths.append(wp) }
                            }
                        }
                    }
                    if let lineCwd = obj["cwd"] as? String {
                        if cwd == nil { cwd = lineCwd }
                        if pathMatchesTargets(lineCwd, targets: targets) {
                            matched = true
                            if !matchedPaths.contains(lineCwd) { matchedPaths.append(lineCwd) }
                        }
                    }
                }
                if !matched {
                    for target in targets where head.contains(target) {
                        matched = true
                        if !matchedPaths.contains(target) { matchedPaths.append(target) }
                    }
                }
            }

            if !matched { continue }
            let redactedTitle = SecretRedactor.redact(title).redacted
            results.append(AgentSessionRecord(
                sessionID: dir.lastPathComponent,
                agent: .antigravity,
                title: redactedTitle,
                modelName: nil,
                startedAt: ctime,
                updatedAt: mtime,
                cwd: cwd,
                workspacePaths: matchedPaths,
                transcriptPath: transcriptURL.path,
                artifactDir: dir.path,
                subagentCount: 0
            ))
        }
        return results
    }

    private static func discoverClaudeSessions(homeDirectory: URL, targets: [String]) -> [AgentSessionRecord] {
        let fm = FileManager.default
        let projectsURL = homeDirectory.appendingPathComponent(".claude/projects", isDirectory: true)
        guard let projectDirs = try? fm.contentsOfDirectory(at: projectsURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
            return []
        }

        var results: [AgentSessionRecord] = []
        for pDir in projectDirs {
            guard let files = try? fm.contentsOfDirectory(at: pDir, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]) else { continue }
            for file in files where file.pathExtension.lowercased() == "jsonl" {
                let attrs = try? fm.attributesOfItem(atPath: file.path)
                let mtime = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
                let ctime = (attrs?[.creationDate] as? Date)?.timeIntervalSince1970 ?? mtime

                let head = readPrefix(of: file, maxBytes: 65_536)
                var sessionID = file.deletingPathExtension().lastPathComponent
                var cwd: String?
                var title = "Claude Session \(sessionID.prefix(8))"
                var modelName: String?

                for line in head.components(separatedBy: .newlines).prefix(60) {
                    guard let data = line.data(using: .utf8),
                          let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                    if let sid = obj["sessionId"] as? String, !sid.isEmpty {
                        sessionID = sid
                    }
                    if cwd == nil, let c = obj["cwd"] as? String, !c.isEmpty {
                        cwd = c
                    }
                    if modelName == nil, let msg = obj["message"] as? [String: Any], let m = msg["model"] as? String {
                        modelName = m
                    }
                    if title.hasPrefix("Claude Session"), (obj["type"] as? String) == "user",
                       let msg = obj["message"] as? [String: Any] {
                        let raw = extractString(msg["content"]) ?? extractContentBlocksText(msg["content"])
                        let cleaned = cleanTitle(raw)
                        if !cleaned.isEmpty { title = cleaned }
                    }
                }

                let matched = targets.isEmpty || (cwd.map { pathMatchesTargets($0, targets: targets) } ?? false)
                if !matched { continue }

                let redactedTitle = SecretRedactor.redact(title).redacted
                results.append(AgentSessionRecord(
                    sessionID: sessionID,
                    agent: .claude,
                    title: redactedTitle,
                    modelName: modelName,
                    startedAt: ctime,
                    updatedAt: mtime,
                    cwd: cwd,
                    workspacePaths: cwd.map { [$0] } ?? [],
                    transcriptPath: file.path,
                    artifactDir: nil,
                    subagentCount: 0
                ))
            }
        }
        return results
    }

    // MARK: - Helpers

    private static func extractString(_ val: Any?) -> String? {
        guard let s = val as? String else { return nil }
        return s.isEmpty ? nil : s
    }

    private static func extractContentBlocksText(_ val: Any?) -> String {
        guard let arr = val as? [[String: Any]] else { return "" }
        return arr.compactMap { b in
            if let t = b["text"] as? String { return t }
            return nil
        }.joined(separator: "\n")
    }

    private static func truncateIfNeeded(_ s: String, maxLength: Int) -> String {
        guard s.count > maxLength else { return s }
        return String(s.prefix(maxLength)) + "…"
    }

    /// Strips internal agent XML metadata wrappers while preserving the user's actual request text.
    public static func cleanDisplayText(_ raw: String) -> String {
        var result = raw
        let blockPatterns = [
            "<ADDITIONAL_METADATA>[\\s\\S]*?</ADDITIONAL_METADATA>",
            "<USER_SETTINGS_CHANGE>[\\s\\S]*?</USER_SETTINGS_CHANGE>",
            "<SKILL>[\\s\\S]*?</SKILL>",
            "<SYSTEM_MESSAGE>[\\s\\S]*?</SYSTEM_MESSAGE>"
        ]
        for pattern in blockPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let ns = result as NSString
                result = regex.stringByReplacingMatches(in: result, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: "")
            }
        }
        result = result
            .replacingOccurrences(of: "<USER_REQUEST>", with: "")
            .replacingOccurrences(of: "</USER_REQUEST>", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
        if let nlRegex = try? NSRegularExpression(pattern: "\\n{3,}") {
            let ns = result as NSString
            result = nlRegex.stringByReplacingMatches(in: result, options: [], range: NSRange(location: 0, length: ns.length), withTemplate: "\n\n")
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func cleanTitle(_ raw: String) -> String {
        let stripped = cleanDisplayText(raw)
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !stripped.isEmpty else { return "" }
        let collapsed = stripped.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return collapsed.count > 110 ? String(collapsed.prefix(110)) + "…" : collapsed
    }

    private static func readPrefix(of url: URL, maxBytes: Int) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: maxBytes) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    private static func normalizePath(_ raw: String) -> String {
        URL(fileURLWithPath: raw).resolvingSymlinksInPath().standardizedFileURL.path
    }

    private static func pathMatchesTargets(_ path: String, targets: [String]) -> Bool {
        let norm = normalizePath(path)
        for target in targets {
            if norm == target || norm.hasPrefix(target + "/") || target.hasPrefix(norm + "/") {
                return true
            }
        }
        return false
    }
}
