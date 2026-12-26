import Foundation

public enum ChatContextStorageMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case topographLocal = "local"
    case agentNative = "native"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .topographLocal: return "Topograph Local (Isolated)"
        case .agentNative: return "Agent Native Session"
        }
    }
}

public enum BranchChatMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case edit
    case plan

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .edit: return "Edit"
        case .plan: return "Plan"
        }
    }
}

public struct BranchChatToolEvent: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(stepIndex):\(toolName):\(summary.prefix(24))" }
    public let stepIndex: Int
    public let toolName: String
    public let summary: String
    public let isError: Bool

    public init(stepIndex: Int, toolName: String, summary: String, isError: Bool = false) {
        self.stepIndex = stepIndex
        self.toolName = toolName
        self.summary = summary
        self.isError = isError
    }
}

public struct AgentModelOption: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let displayName: String

    public init(id: String, displayName: String) {
        self.id = id
        self.displayName = displayName
    }
}

public struct BranchChatThread: Codable, Sendable, Equatable, Identifiable {
    public static let detachedBranchKey = "__detached__"

    public var id: String { chatID }
    public let chatID: String
    public let repoPath: String
    public let branchName: String
    public var title: String
    public var agent: AgentKind
    public var model: String?
    public var externalSessionID: String?
    public var isPrimary: Bool
    public var mode: BranchChatMode
    public var contextSummary: String?
    public let createdAt: Double
    public var updatedAt: Double

    public var isDetached: Bool { branchName == Self.detachedBranchKey }

    public init(
        chatID: String = UUID().uuidString,
        repoPath: String,
        branchName: String,
        title: String,
        agent: AgentKind = .antigravity,
        model: String? = nil,
        externalSessionID: String? = nil,
        isPrimary: Bool = true,
        mode: BranchChatMode = .edit,
        contextSummary: String? = nil,
        createdAt: Double = Date().timeIntervalSince1970,
        updatedAt: Double = Date().timeIntervalSince1970
    ) {
        self.chatID = chatID
        self.repoPath = repoPath
        self.branchName = branchName
        self.title = title
        self.agent = agent
        self.model = model
        self.externalSessionID = externalSessionID
        self.isPrimary = isPrimary
        self.mode = mode
        self.contextSummary = contextSummary
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct BranchChatMessage: Codable, Sendable, Equatable, Identifiable {
    public var id: String { messageID }
    public let messageID: String
    public let chatID: String
    public let role: String
    public var text: String
    public var toolEvents: [BranchChatToolEvent]
    public var attachedContext: String?
    public var imagePaths: [String]
    public var status: String
    public var durationMs: Int?
    public let createdAt: Double

    public init(
        messageID: String = UUID().uuidString,
        chatID: String,
        role: String,
        text: String,
        toolEvents: [BranchChatToolEvent] = [],
        attachedContext: String? = nil,
        imagePaths: [String] = [],
        status: String = "done",
        durationMs: Int? = nil,
        createdAt: Double = Date().timeIntervalSince1970
    ) {
        self.messageID = messageID
        self.chatID = chatID
        self.role = role
        self.text = text
        self.toolEvents = toolEvents
        self.attachedContext = attachedContext
        self.imagePaths = imagePaths
        self.status = status
        self.durationMs = durationMs
        self.createdAt = createdAt
    }
}

public enum BranchChatStreamEvent: Sendable, Equatable {
    case sessionIdentified(String)
    case textDelta(String)
    case toolEvent(BranchChatToolEvent)
    case completed(finalText: String?, durationMs: Int, errorMessage: String?)
}

/// Live streaming runner for Antigravity (`agy`) and Claude Code (`claude`), supporting
/// concurrent independent chats keyed by `chatID`.
public final class BranchChatEngine: @unchecked Sendable {
    private let lock = NSLock()
    private var activeProcesses: [String: Process] = [:]
    private var cancelledChatIDs: Set<String> = []

    public init() {}

    public static func resolveAgentBinary(for agent: AgentKind) -> String? {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser.path
        let candidates: [String]
        switch agent {
        case .antigravity:
            candidates = [
                "/Applications/Gemini.app/Contents/Helpers/agy",
                "/Applications/Antigravity.app/Contents/Resources/app/bin/antigravity",
                "\(home)/.local/bin/agy",
                "/opt/homebrew/bin/agy",
                "/usr/local/bin/agy"
            ]
        case .claude:
            candidates = [
                "/opt/homebrew/bin/claude",
                "/usr/local/bin/claude",
                "\(home)/.local/bin/claude"
            ]
        }

        for path in candidates {
            guard fm.isExecutableFile(atPath: path) else { continue }
            // Validate wrapper scripts so broken symlinks/exec targets (e.g. stale /opt/homebrew/bin/agy) are skipped
            if let content = try? String(contentsOfFile: path, encoding: .utf8),
               content.hasPrefix("#!/bin/sh"),
               content.contains("exec ") {
                let targetPath = content
                    .components(separatedBy: .newlines)
                    .first { $0.contains("exec ") }
                    .flatMap { line -> String? in
                        if let q1 = line.firstIndex(of: "'"),
                           let q2 = line[line.index(after: q1)...].firstIndex(of: "'") {
                            return String(line[line.index(after: q1)..<q2])
                        }
                        return nil
                    }
                if let targetPath, !fm.isExecutableFile(atPath: targetPath) {
                    continue
                }
            }
            return path
        }
        return nil
    }

    public static func defaultModelOptions(for agent: AgentKind) -> [AgentModelOption] {
        switch agent {
        case .antigravity:
            return [
                AgentModelOption(id: "", displayName: "Default"),
                AgentModelOption(id: "gemini-4-neon-high", displayName: "Gemini Neon (High)"),
                AgentModelOption(id: "gemini-4-neon-xhigh", displayName: "Gemini Neon (XHigh)"),
                AgentModelOption(id: "gemini-4-neon-medium", displayName: "Gemini Neon (Medium)"),
                AgentModelOption(id: "gemini-helium-high", displayName: "Gemini Helium (High)"),
                AgentModelOption(id: "gemini-helium-medium", displayName: "Gemini Helium (Medium)"),
                AgentModelOption(id: "claude-opus-5-5-high", displayName: "Claude Opus 5.5 (High)"),
                AgentModelOption(id: "claude-sonnet-5-5-high", displayName: "Claude Sonnet 5.5 (High)")
            ]
        case .claude:
            return [
                AgentModelOption(id: "", displayName: "Default"),
                AgentModelOption(id: "sonnet", displayName: "Claude Sonnet (Latest)"),
                AgentModelOption(id: "opus", displayName: "Claude Opus (Latest)"),
                AgentModelOption(id: "haiku", displayName: "Claude Haiku (Latest)")
            ]
        }
    }

    public static func parseAntigravityModelsOutput(_ raw: String) -> [AgentModelOption] {
        let ansiRegex = try? NSRegularExpression(pattern: "\u{001b}\\[[0-9;?]*[ -/]*[@-~]")
        let rowRegex = try? NSRegularExpression(pattern: #"^([A-Za-z0-9._:-]+)\s{2,}(.+)$"#)
        var seen = Set<String>()
        var parsed: [AgentModelOption] = []

        for rawLine in raw.components(separatedBy: "\n") {
            let afterCR: String
            if let lastCR = rawLine.unicodeScalars.lastIndex(of: "\r") {
                let nextIdx = rawLine.unicodeScalars.index(after: lastCR)
                afterCR = String(rawLine.unicodeScalars[nextIdx...])
            } else {
                afterCR = rawLine
            }

            let stripped: String
            if let ansiRegex {
                let range = NSRange(location: 0, length: (afterCR as NSString).length)
                stripped = ansiRegex.stringByReplacingMatches(in: afterCR, options: [], range: range, withTemplate: "")
            } else {
                stripped = afterCR
            }

            let trimmed = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let rowRegex else { continue }
            let ns = trimmed as NSString
            guard let match = rowRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)),
                  match.numberOfRanges >= 3 else { continue }
            let id = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
            let label = ns.substring(with: match.range(at: 2)).trimmingCharacters(in: .whitespaces)
            guard !id.isEmpty, !label.isEmpty, seen.insert(id).inserted else { continue }
            parsed.append(AgentModelOption(id: id, displayName: label))
        }

        if parsed.isEmpty {
            return defaultModelOptions(for: .antigravity)
        }
        return [AgentModelOption(id: "", displayName: "Default")] + parsed
    }

    public static func agyLogFileURL() -> URL {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/Topograph", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("agy-cli.log", isDirectory: false)
    }

    public static func buildRollingConversationContext(
        messages: [BranchChatMessage],
        summary: String?,
        maxChars: Int = 24_000
    ) -> String? {
        let cleanSummary = summary?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let completed = messages.filter { $0.status != "streaming" && (!$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !$0.toolEvents.isEmpty) }
        guard !cleanSummary.isEmpty || !completed.isEmpty else { return nil }

        var budget = max(2_000, maxChars)
        var sections: [String] = []
        if !cleanSummary.isEmpty {
            let trimmedSummary = cleanSummary.count > budget / 2 ? String(cleanSummary.prefix(budget / 2)) + "\n…(truncated)" : cleanSummary
            sections.append("[Compacted Conversation Summary]\n\(trimmedSummary)\n[/Compacted Conversation Summary]")
            budget = max(500, budget - trimmedSummary.count)
        }

        var turnBlocks: [String] = []
        var used = 0
        for msg in completed.reversed() {
            let roleLabel = msg.role == "user" ? "User" : "Assistant"
            var body = msg.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if msg.role == "assistant" && !msg.toolEvents.isEmpty {
                let toolNames = msg.toolEvents.prefix(8).map { te in
                    te.summary.isEmpty ? te.toolName : "\(te.toolName)(\(String(te.summary.prefix(60))))"
                }.joined(separator: ", ")
                let extra = msg.toolEvents.count > 8 ? " +\(msg.toolEvents.count - 8) more" : ""
                if body.isEmpty {
                    body = "[Tools: \(toolNames)\(extra)]"
                } else {
                    body = "[Tools: \(toolNames)\(extra)]\n\(body)"
                }
            }
            if body.count > 4_000 {
                body = String(body.prefix(4_000)) + "\n…(truncated)"
            }
            let block = "\(roleLabel): \(body)"
            if used + block.count > budget && !turnBlocks.isEmpty {
                break
            }
            turnBlocks.append(block)
            used += block.count + 2
        }

        if !turnBlocks.isEmpty {
            let ordered = turnBlocks.reversed().joined(separator: "\n\n")
            sections.append("[Prior Conversation History — Owned Locally by Topograph]\n\(ordered)\n[/Prior Conversation History]")
        }

        return sections.isEmpty ? nil : sections.joined(separator: "\n\n")
    }

    public static func buildCompactionSummaryPrompt(
        messages: [BranchChatMessage],
        existingSummary: String?
    ) -> String {
        let context = buildRollingConversationContext(messages: messages, summary: existingSummary, maxChars: 28_000) ?? "(no prior messages)"
        return """
        Summarize the conversation below into a concise, structured handoff memo so future turns can continue without losing context. Include ONLY:
        - Key architectural/design decisions made
        - Files, branches, or artifacts created/modified
        - Constraints & explicit user preferences
        - Open questions or pending next steps

        Keep it under 300 words. Do NOT modify any files.

        \(context)
        """
    }

    public static func fetchAvailableModels(for agent: AgentKind) -> [AgentModelOption] {
        guard agent == .antigravity else {
            return defaultModelOptions(for: agent)
        }
        guard let binary = resolveAgentBinary(for: .antigravity) else {
            return defaultModelOptions(for: .antigravity)
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: binary)
        proc.arguments = ["--no-server", "--log-file", Self.agyLogFileURL().path, "models"]
        var env = ProcessInfo.processInfo.environment
        let extraPaths = ["/opt/homebrew/bin", "/usr/local/bin", "/Applications/Gemini.app/Contents/Helpers"]
        let currentPath = env["PATH"] ?? "/usr/bin:/bin"
        env["PATH"] = (extraPaths + [currentPath]).joined(separator: ":")
        env["AGY_CLI_DISABLE_AUTO_UPDATE"] = "true"
        proc.environment = env

        let outPipe = Pipe()
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice

        let done = DispatchSemaphore(value: 0)
        proc.terminationHandler = { _ in done.signal() }

        do {
            try proc.run()
        } catch {
            return defaultModelOptions(for: .antigravity)
        }

        if done.wait(timeout: .now() + 5.0) == .timedOut {
            proc.terminate()
            return defaultModelOptions(for: .antigravity)
        }

        guard proc.terminationStatus == 0 else {
            return defaultModelOptions(for: .antigravity)
        }

        let data = outPipe.fileHandleForReading.readDataToEndOfFile()
        guard let text = String(data: data, encoding: .utf8), !text.isEmpty else {
            return defaultModelOptions(for: .antigravity)
        }
        return parseAntigravityModelsOutput(text)
    }

    public static func buildCommandArguments(
        agent: AgentKind,
        mode: BranchChatMode,
        prompt: String,
        externalSessionID: String?,
        linkedRepoPaths: [String],
        model: String? = nil
    ) -> [String] {
        let cleanModel = model?.trimmingCharacters(in: .whitespacesAndNewlines)
        var args: [String] = []
        switch agent {
        case .antigravity:
            args.append("--no-server")
            args.append(contentsOf: ["--log-file", Self.agyLogFileURL().path])
            args.append(contentsOf: ["--output-format", "stream-json"])
            args.append(contentsOf: ["--mode", mode == .plan ? "plan" : "auto"])
            if let cleanModel, !cleanModel.isEmpty {
                args.append(contentsOf: ["--model", cleanModel])
            }
            if mode == .edit {
                args.append("--dangerously-skip-permissions")
            }
            if let sid = externalSessionID?.trimmingCharacters(in: .whitespacesAndNewlines), !sid.isEmpty {
                args.append(contentsOf: ["--conversation", sid])
            }
            for repo in linkedRepoPaths where FileManager.default.fileExists(atPath: repo) {
                args.append(contentsOf: ["--add-dir", repo])
            }
            // CRITICAL: `-p` must immediately precede the prompt string
            args.append(contentsOf: ["-p", prompt])

        case .claude:
            args.append(contentsOf: ["--output-format", "stream-json", "--verbose"])
            args.append(contentsOf: ["--permission-mode", mode == .plan ? "plan" : "acceptEdits"])
            if let cleanModel, !cleanModel.isEmpty {
                args.append(contentsOf: ["--model", cleanModel])
            }
            if let sid = externalSessionID?.trimmingCharacters(in: .whitespacesAndNewlines), !sid.isEmpty {
                args.append(contentsOf: ["--resume", sid])
            }
            for repo in linkedRepoPaths where FileManager.default.fileExists(atPath: repo) {
                args.append(contentsOf: ["--add-dir", repo])
            }
            args.append(contentsOf: ["-p", prompt])
        }
        return args
    }

    public static func buildContextPreamble(
        branchName: String,
        branchDisplayTitle: String,
        baseBranch: String,
        changedFiles: [String],
        activeFile: String?,
        linkedRepos: [String: String],
        openReviewSummary: [String],
        projectOnboardingMode: Bool = false
    ) -> String {
        var lines: [String] = [
            "[Topograph Branch Context]",
            "Workspace Branch: \(branchDisplayTitle) (ref: \(branchName), base: \(baseBranch))"
        ]
        if !changedFiles.isEmpty {
            lines.append("Changed Files vs \(baseBranch): \(changedFiles.prefix(15).joined(separator: ", "))")
        }
        if let activeFile, !activeFile.isEmpty {
            lines.append("Active File: \(activeFile)")
        }
        if !linkedRepos.isEmpty {
            let pairs = linkedRepos.keys.sorted().map { "\($0)=\(linkedRepos[$0] ?? "")" }
            lines.append("Linked Repos: \(pairs.joined(separator: ", "))")
        }
        if !openReviewSummary.isEmpty {
            lines.append("Open Review Threads (\(openReviewSummary.count)):")
            for item in openReviewSummary.prefix(8) {
                lines.append("  - \(item)")
            }
        }
        lines.append("Keep edits inside this branch; use Topograph MCP tools (`topograph_project_blueprint`, `topograph_validate`, `topograph_branch_diff`, `topograph_reviews_list`, `topograph_review_resolve`, `topograph_lens_upsert`, `topograph_walkthrough_upsert`) when helpful.")
        if projectOnboardingMode {
            lines.append("[Topograph Project Onboarding Mode]")
            lines.append("The user wants to set up this Topograph Git workspace project. First read the workspace `README.md` AND call `topograph_project_blueprint` so that even if `README.md` was modified or replaced, you follow the authoritative Topograph workspace rules directly from the app.")
            lines.append("Based on the user's description of what they will be working on and how: create tailored module folders (`<module>/README.md` with YAML frontmatter), update `.topograph.json` (including `linkedRepos` if mentioned), update `common/system-context.puml` and `README.md` (preserving the Workspace Layout and Git Branching Rules sections), create starter diagrams/walkthroughs without polluting diagram syntax, and run `topograph_validate` to confirm 0 errors.")
            lines.append("[/Topograph Project Onboarding Mode]")
        }
        lines.append("[/Topograph Branch Context]")
        return lines.joined(separator: "\n")
    }

    public static func buildDetachedContextPreamble(
        workspacePath: String,
        currentBranch: String,
        baseBranch: String,
        allBranches: [(ref: String, title: String)],
        activeFile: String?,
        attachedBranchFiles: [String],
        attachedImagePaths: [String],
        linkedRepos: [String: String],
        openReviewSummary: [String],
        targetWorktreeBranch: String? = nil
    ) -> String {
        var lines: [String] = [
            "[Topograph Local Workspace Chat — Detached Multi-Branch Mode]",
            "This chat is stored locally on the user's computer (never inside the repo) and is NOT locked to a single branch.",
            "Workspace: \(workspacePath)"
        ]
        if let targetWorktreeBranch, !targetWorktreeBranch.isEmpty {
            lines.append("Isolated Worktree Active: You are running inside a temporary Git worktree checked out on branch '\(targetWorktreeBranch)'. Edit files directly here without disturbing the user's open working tree or switching branches.")
        }
        if !currentBranch.isEmpty {
            lines.append("Currently Checked-Out Branch (Main Window): \(currentBranch) (base: \(baseBranch))")
        }
        if !allBranches.isEmpty {
            lines.append("Available Local Branches (\(allBranches.count)):")
            for b in allBranches.prefix(25) {
                if b.title == b.ref || b.title.isEmpty {
                    lines.append("  - \(b.ref)")
                } else {
                    lines.append("  - \(b.ref) (\(b.title))")
                }
            }
        }
        if let activeFile, !activeFile.isEmpty {
            lines.append("Currently Open File: \(activeFile)")
        }
        if !attachedBranchFiles.isEmpty {
            lines.append("Tagged Files (may use <branch>:<path> syntax):")
            for f in attachedBranchFiles {
                lines.append("  - \(f)")
            }
            lines.append("To inspect a file from another branch without switching, use `git show <branch>:<path>`.")
        }
        if !attachedImagePaths.isEmpty {
            lines.append("Attached Local Images (\(attachedImagePaths.count)):")
            for path in attachedImagePaths {
                lines.append("  - \(path)")
            }
            lines.append("Inspect these attached image files directly when answering.")
        }
        if !linkedRepos.isEmpty {
            let pairs = linkedRepos.keys.sorted().map { "\($0)=\(linkedRepos[$0] ?? "")" }
            lines.append("Linked Repos: \(pairs.joined(separator: ", "))")
        }
        if !openReviewSummary.isEmpty {
            lines.append("Open Review Threads (\(openReviewSummary.count)):")
            for item in openReviewSummary.prefix(8) {
                lines.append("  - \(item)")
            }
        }
        if let targetWorktreeBranch, !targetWorktreeBranch.isEmpty {
            lines.append("Multi-branch editing rules: keep edits inside this isolated worktree for '\(targetWorktreeBranch)', commit only if the user asks, and NEVER push to remote unless explicitly asked.")
        } else {
            lines.append("Multi-branch editing rules: NEVER run `git checkout` or `git switch` in a dirty working tree. Inspect other branches with `git show <branch>:<path>`. To edit a non-active branch safely, ask the user to select it in the Target Branch menu (isolated worktree) or use a temporary `git worktree`. Never push to remote unless explicitly asked.")
        }
        lines.append("[/Topograph Local Workspace Chat]")
        return lines.joined(separator: "\n")
    }

    public struct FormattedCommentBatch: Sendable, Equatable {
        public let wirePrompt: String
        public let displayText: String
        public let contextBadge: String?
    }

    /// Bundles an optional user message with one or more pending inline comments
    /// into a clean chat-bubble display string and a structured agent wire prompt.
    public static func formatCommentBatch(
        userText: String,
        comments: [ReviewAnnotationThread],
        hasWorkspace: Bool
    ) -> FormattedCommentBatch {
        let trimmedUser = userText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !comments.isEmpty else {
            return FormattedCommentBatch(wirePrompt: trimmedUser, displayText: trimmedUser, contextBadge: nil)
        }

        let badge = comments.count == 1 ? "1 comment" : "\(comments.count) comments"
        var wireLines: [String] = []
        var displayLines: [String] = []

        if !trimmedUser.isEmpty {
            wireLines.append(trimmedUser)
            wireLines.append("")
            displayLines.append(trimmedUser)
            displayLines.append("")
        } else {
            wireLines.append("Please address the following inline review comment\(comments.count == 1 ? "" : "s"):")
        }

        wireLines.append("Pending Inline Comments (\(comments.count)):")
        for c in comments {
            let body = c.messages.first?.body.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let anchorPart = c.targetAnchor.isEmpty ? c.filePath : "\(c.filePath) (\(c.targetKind.rawValue): \(c.targetAnchor))"
            wireLines.append("- [\(c.id)] \(anchorPart): \(body)")

            let shortAnchor = c.targetAnchor.isEmpty ? c.filePath : c.targetAnchor
            displayLines.append("• [\(shortAnchor)] \(body)")
        }

        if hasWorkspace {
            wireLines.append("")
            wireLines.append("After updating the files, call `topograph_validate` and `topograph_review_resolve` for each addressed comment ID.")
        }

        return FormattedCommentBatch(
            wirePrompt: wireLines.joined(separator: "\n"),
            displayText: displayLines.joined(separator: "\n"),
            contextBadge: badge
        )
    }

    /// Parses one NDJSON line emitted by either `agy` or `claude` in `--output-format stream-json` mode.
    public static func parseStreamJSONLine(_ line: String, agent: AgentKind) -> [BranchChatStreamEvent] {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = trimmed.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }

        switch agent {
        case .antigravity:
            return parseAntigravityEvent(obj)
        case .claude:
            return parseClaudeEvent(obj)
        }
    }

    private static func parseAntigravityEvent(_ obj: [String: Any]) -> [BranchChatStreamEvent] {
        var events: [BranchChatStreamEvent] = []
        let eventName = (obj["event"] as? String) ?? ""

        if eventName == "init" {
            if let cid = obj["conversation_id"] as? String, !cid.isEmpty {
                events.append(.sessionIdentified(cid))
            }
            return events
        }

        if eventName == "step_update", let su = obj["step_update"] as? [String: Any] {
            if let cid = su["conversation_id"] as? String, !cid.isEmpty {
                events.append(.sessionIdentified(cid))
            }
            let stepType = (su["step_type"] as? String) ?? ""
            let stepIdx = (su["step_index"] as? Int) ?? 0
            if stepType == "agent_response", let delta = su["text_delta"] as? String, !delta.isEmpty {
                events.append(.textDelta(delta))
            } else if stepType == "tool", let tInfo = su["tool_info"] as? [String: Any] {
                let name = (tInfo["name"] as? String) ?? (su["tool_name"] as? String) ?? "tool"
                let params = tInfo["parameters"] as? [String: Any]
                let summary = params.flatMap { p in
                    (p["toolSummary"] as? String) ?? (p["Path"] as? String) ?? (p["CommandLine"] as? String) ?? (p["TargetFile"] as? String)
                } ?? ""
                let isErr = tInfo["error"] != nil
                events.append(.toolEvent(BranchChatToolEvent(stepIndex: stepIdx, toolName: name, summary: String(summary.prefix(120)), isError: isErr)))
            }
            return events
        }

        if eventName == "result", let res = obj["result"] as? [String: Any] {
            if let cid = res["conversation_id"] as? String, !cid.isEmpty {
                events.append(.sessionIdentified(cid))
            }
            let status = (res["status"] as? String) ?? "SUCCESS"
            let finalText = res["response"] as? String
            let durSec = (res["duration_seconds"] as? Double) ?? 0
            let errMsg = (status.uppercased() != "SUCCESS") ? ((res["error"] as? String) ?? status) : nil
            events.append(.completed(finalText: finalText, durationMs: Int(durSec * 1000), errorMessage: errMsg))
            return events
        }

        return events
    }

    private static func parseClaudeEvent(_ obj: [String: Any]) -> [BranchChatStreamEvent] {
        var events: [BranchChatStreamEvent] = []
        let typeStr = (obj["type"] as? String) ?? ""

        if let sid = obj["session_id"] as? String, !sid.isEmpty {
            events.append(.sessionIdentified(sid))
        }

        if typeStr == "assistant", let msg = obj["message"] as? [String: Any] {
            if let blocks = msg["content"] as? [[String: Any]] {
                for (idx, b) in blocks.enumerated() {
                    let bType = (b["type"] as? String) ?? ""
                    if bType == "text", let t = b["text"] as? String, !t.isEmpty {
                        events.append(.textDelta(t))
                    } else if bType == "tool_use" {
                        let name = (b["name"] as? String) ?? "tool"
                        let input = b["input"] as? [String: Any]
                        let summary = input.flatMap { inp in
                            (inp["file_path"] as? String) ?? (inp["command"] as? String) ?? (inp["pattern"] as? String)
                        } ?? ""
                        events.append(.toolEvent(BranchChatToolEvent(stepIndex: idx, toolName: name, summary: String(summary.prefix(120)))))
                    }
                }
            }
            return events
        }

        if typeStr == "result" {
            let isErr = (obj["is_error"] as? Bool) ?? false
            let resultText = obj["result"] as? String
            let durMs = (obj["duration_ms"] as? Int) ?? 0
            events.append(.completed(
                finalText: isErr ? nil : resultText,
                durationMs: durMs,
                errorMessage: isErr ? (resultText ?? "Claude returned an error.") : nil
            ))
            return events
        }

        return events
    }

    public func cancelRun(forChatID chatID: String) {
        lock.lock()
        let proc = activeProcesses.removeValue(forKey: chatID)
        cancelledChatIDs.insert(chatID)
        lock.unlock()
        if let proc, proc.isRunning {
            proc.terminate()
        }
    }

    public func cancelAllRuns() {
        lock.lock()
        let procs = Array(activeProcesses.values)
        for id in activeProcesses.keys {
            cancelledChatIDs.insert(id)
        }
        activeProcesses.removeAll()
        lock.unlock()
        for proc in procs where proc.isRunning {
            proc.terminate()
        }
    }

    public func cancelActiveRun() {
        cancelAllRuns()
    }

    public func sendTurn(
        chatID: String = "default",
        agent: AgentKind,
        mode: BranchChatMode,
        prompt: String,
        contextPreamble: String?,
        externalSessionID: String?,
        workspaceURL: URL,
        linkedRepoPaths: [String],
        model: String? = nil,
        onEvent: @escaping @Sendable (BranchChatStreamEvent) -> Void
    ) async {
        guard let binary = Self.resolveAgentBinary(for: agent) else {
            onEvent(.completed(
                finalText: nil,
                durationMs: 0,
                errorMessage: "\(agent.displayName) CLI not found. Install it or switch agent in the chat header."
            ))
            return
        }

        let fullPrompt: String
        if let preamble = contextPreamble, !preamble.isEmpty {
            fullPrompt = "\(preamble)\n\n\(prompt)"
        } else {
            fullPrompt = prompt
        }

        let args = Self.buildCommandArguments(
            agent: agent,
            mode: mode,
            prompt: fullPrompt,
            externalSessionID: externalSessionID,
            linkedRepoPaths: linkedRepoPaths,
            model: model
        )

        let started = DispatchTime.now().uptimeNanoseconds
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: binary)
        proc.arguments = args
        proc.currentDirectoryURL = workspaceURL

        var env = ProcessInfo.processInfo.environment
        let extraPaths = ["/opt/homebrew/bin", "/usr/local/bin", "/Applications/Gemini.app/Contents/Helpers"]
        let currentPath = env["PATH"] ?? "/usr/bin:/bin"
        env["PATH"] = (extraPaths + [currentPath]).joined(separator: ":")
        env["AGY_CLI_DISABLE_AUTO_UPDATE"] = "true"
        proc.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe

        final class LockedData: @unchecked Sendable {
            private let lock = NSLock()
            private var storage = Data()
            func append(_ data: Data) {
                guard !data.isEmpty else { return }
                lock.lock()
                storage.append(data)
                lock.unlock()
            }
            func snapshot() -> Data {
                lock.lock()
                defer { lock.unlock() }
                return storage
            }
        }

        let stderrBuffer = LockedData()

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                defer { continuation.resume() }
                guard let self else { return }

                stderrPipe.fileHandleForReading.readabilityHandler = { handle in
                    let chunk = handle.availableData
                    if chunk.isEmpty {
                        handle.readabilityHandler = nil
                        return
                    }
                    stderrBuffer.append(chunk)
                }

                self.lock.lock()
                self.cancelledChatIDs.remove(chatID)
                self.activeProcesses[chatID] = proc
                self.lock.unlock()

                do {
                    try proc.run()
                } catch {
                    stderrPipe.fileHandleForReading.readabilityHandler = nil
                    self.lock.lock()
                    self.activeProcesses.removeValue(forKey: chatID)
                    self.cancelledChatIDs.remove(chatID)
                    self.lock.unlock()
                    onEvent(.completed(finalText: nil, durationMs: 0, errorMessage: "Failed to launch \(agent.displayName): \(error.localizedDescription)"))
                    return
                }

                var buffer = Data()
                var sawCompleted = false
                let outHandle = stdoutPipe.fileHandleForReading

                while true {
                    let chunk = outHandle.availableData
                    if chunk.isEmpty { break }
                    buffer.append(chunk)
                    while let nl = buffer.firstIndex(of: 0x0A) {
                        let lineData = buffer[buffer.startIndex..<nl]
                        buffer.removeSubrange(buffer.startIndex...nl)
                        if let lineStr = String(data: lineData, encoding: .utf8) {
                            let parsed = Self.parseStreamJSONLine(lineStr, agent: agent)
                            for ev in parsed {
                                if case .completed = ev { sawCompleted = true }
                                onEvent(ev)
                            }
                        }
                    }
                }

                // Flush trailing partial line
                if !buffer.isEmpty, let lineStr = String(data: buffer, encoding: .utf8) {
                    for ev in Self.parseStreamJSONLine(lineStr, agent: agent) {
                        if case .completed = ev { sawCompleted = true }
                        onEvent(ev)
                    }
                }

                proc.waitUntilExit()
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                stderrBuffer.append(stderrPipe.fileHandleForReading.readDataToEndOfFile())
                let elapsedMs = Int((DispatchTime.now().uptimeNanoseconds - started) / 1_000_000)

                self.lock.lock()
                let wasCancelled = self.cancelledChatIDs.remove(chatID) != nil
                self.activeProcesses.removeValue(forKey: chatID)
                self.lock.unlock()

                if !sawCompleted {
                    if wasCancelled {
                        onEvent(.completed(finalText: nil, durationMs: elapsedMs, errorMessage: "Stopped by user."))
                    } else if proc.terminationStatus != 0 {
                        let errText = String(data: stderrBuffer.snapshot(), encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        onEvent(.completed(
                            finalText: nil,
                            durationMs: elapsedMs,
                            errorMessage: errText.isEmpty ? "\(agent.displayName) exited with code \(proc.terminationStatus)." : errText
                        ))
                    } else {
                        onEvent(.completed(finalText: nil, durationMs: elapsedMs, errorMessage: nil))
                    }
                }
            }
        }
    }
}
