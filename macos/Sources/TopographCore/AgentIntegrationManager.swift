import Foundation

public enum AgentTarget: String, Codable, Sendable, CaseIterable {
    case all
    case antigravity
    case claude
}

public enum AgentHealthStatus: String, Codable, Sendable {
    case ok
    case missing
    case warning
    case error
}

public struct AgentHealthCheckItem: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(scope).\(component)" }
    public let scope: String
    public let component: String
    public let status: AgentHealthStatus
    public let path: String?
    public let detail: String

    public init(
        scope: String,
        component: String,
        status: AgentHealthStatus,
        path: String? = nil,
        detail: String
    ) {
        self.scope = scope
        self.component = component
        self.status = status
        self.path = path
        self.detail = detail
    }

    public func toDictionary() -> [String: Any] {
        var d: [String: Any] = [
            "scope": scope,
            "component": component,
            "status": status.rawValue,
            "detail": detail
        ]
        if let path { d["path"] = path }
        return d
    }
}

public struct AgentDoctorReport: Codable, Sendable, Equatable {
    public let checkedAt: String
    public let binaryPath: String
    public let binaryExists: Bool
    public let appInstalled: Bool
    public let traceDBPath: String
    public let traceSessionCount: Int
    public let recentHookLogs: [String]
    public let checks: [AgentHealthCheckItem]

    public var isHealthy: Bool {
        checks.allSatisfy { $0.status == .ok || $0.status == .warning }
    }

    public func toDictionary() -> [String: Any] {
        [
            "checkedAt": checkedAt,
            "binaryPath": binaryPath,
            "binaryExists": binaryExists,
            "appInstalled": appInstalled,
            "traceDBPath": traceDBPath,
            "traceSessionCount": traceSessionCount,
            "recentHookLogs": recentHookLogs,
            "isHealthy": isHealthy,
            "checks": checks.map { $0.toDictionary() }
        ]
    }
}

public struct AgentSetupOptions: Sendable, Equatable {
    public var target: AgentTarget
    public var installMCP: Bool
    public var installHooks: Bool
    public var installSkills: Bool
    public var dryRun: Bool
    public var force: Bool
    public var homeDirectory: URL
    public var topographBinaryPath: String

    public init(
        target: AgentTarget = .all,
        installMCP: Bool = true,
        installHooks: Bool = true,
        installSkills: Bool = true,
        dryRun: Bool = false,
        force: Bool = false,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        topographBinaryPath: String = AgentIntegrationManager.defaultBinaryPath()
    ) {
        self.target = target
        self.installMCP = installMCP
        self.installHooks = installHooks
        self.installSkills = installSkills
        self.dryRun = dryRun
        self.force = force
        self.homeDirectory = homeDirectory
        self.topographBinaryPath = topographBinaryPath
    }
}

public struct AgentSetupAction: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(agent).\(component).\(path)" }
    public let agent: String
    public let component: String
    public let action: String
    public let path: String
    public let backupPath: String?
    public let detail: String

    public func toDictionary() -> [String: Any] {
        var d: [String: Any] = [
            "agent": agent,
            "component": component,
            "action": action,
            "path": path,
            "detail": detail
        ]
        if let backupPath { d["backupPath"] = backupPath }
        return d
    }
}

public struct AgentSetupReport: Codable, Sendable, Equatable {
    public let dryRun: Bool
    public let target: String
    public let binaryPath: String
    public let actions: [AgentSetupAction]

    public func toDictionary() -> [String: Any] {
        [
            "ok": actions.allSatisfy { $0.action != "error" },
            "dryRun": dryRun,
            "target": target,
            "binaryPath": binaryPath,
            "actions": actions.map { $0.toDictionary() }
        ]
    }
}

public enum AgentIntegrationManager {
    public static let antigravityHookName = "topograph-trace"
    public static let skillFolderName = "topograph-walkthrough"
    public static let antigravityPostToolMatcher = "run_command|write_to_file|replace_file_content|multi_replace_file_content|edit_file|write_file"
    public static let claudePostToolMatcher = "Bash|Edit|Write|MultiEdit"

    public static func defaultBinaryPath() -> String {
        let fm = FileManager.default
        let candidates = [
            "/opt/homebrew/bin/topograph",
            "/usr/local/bin/topograph",
            "/Applications/Topograph.app/Contents/MacOS/topograph"
        ]
        for path in candidates where fm.isExecutableFile(atPath: path) {
            return path
        }
        return "/opt/homebrew/bin/topograph"
    }

    public static func defaultHookLogURL(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        homeDirectory
            .appendingPathComponent("Library/Logs/Topograph", isDirectory: true)
            .appendingPathComponent("hook.log", isDirectory: false)
    }

    public static func appendHookLog(_ message: String, homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        let logURL = defaultHookLogURL(homeDirectory: homeDirectory)
        let fm = FileManager.default
        let dir = logURL.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let ts = ISO8601DateFormatter().string(from: Date())
        let line = "[\(ts)] \(message)\n"
        guard let data = line.data(using: .utf8) else { return }
        if fm.fileExists(atPath: logURL.path), let handle = try? FileHandle(forWritingTo: logURL) {
            defer { try? handle.close() }
            do {
                try handle.seekToEnd()
                try handle.write(contentsOf: data)
            } catch {}
        } else {
            try? data.write(to: logURL, options: .atomic)
        }
    }

    public static let walkthroughSkillMarkdown = """
    ---
    name: topograph-walkthrough
    description: Create interactive Topograph Walkthrough Boards, live code_peek cards, diagram-to-code Lenses, evidence attachments, and resolve Topograph review annotations.
    ---

    # Topograph Walkthrough & Review Skill

    Use Topograph's local MCP server (`topograph`) to keep architecture diagrams, code reviews, and walkthrough RFCs in sync without modifying raw `.puml`/`.bpmn`/`.sql` syntax with proprietary tags.

    ## Core Workflow (Git Branch Workbench)
    1. **Branches, Not Module Sandboxes**: Keep only the root `sandbox/` folder for unassigned drafts. Feature work lives on Git branches named with Display Title **`[ISSUE ID]: [up to 5 words English summary]`** and ref `<ISSUE-ID>/<slug>` (for example, `MAD-544: OAuth token refresh flow` → `MAD-544/oauth-token-refresh-flow`). Use `topograph_branch_list`, `topograph_branch_create`, `topograph_branch_switch`, `topograph_branch_diff`, and `topograph_branch_merge`.
    2. **Authoritative Project Blueprint & Setup**: Call `topograph_project_blueprint` anytime you initialize or reorganize a workspace — it returns Topograph's canonical folder layout, branching rules, and `.topograph.json` schema directly from the app even if the repo's `README.md` was edited or removed. Call `topograph_project_init` to scaffold a brand-new Git project.
    3. **Catalog & Linked Repos**: Call `topograph_workspace_catalog` to discover modules, common references, and `linkedRepos`.
    4. **Walkthrough Boards**: Use `topograph_walkthrough_upsert` to publish a Markdown Walkthrough Board (`type: walkthrough` in frontmatter) with embedded PlantUML/Mermaid diagrams, live ```` ```code_peek ```` cards, ```` ```evidence ```` blocks, and ```` ```go_deeper ```` links.
    5. **Evidence**: Call `topograph_attach_evidence` (or `topograph attach <file> --board <board.md>`) to embed screenshots, logs, or HTTP captures.
    6. **Code-Linked Lenses**: Call `topograph_lens_upsert` to write `<diagram>.topograph-lenses.json` mapping sequence/BPMN steps to code files and symbols across the workspace or `linkedRepos`.
    7. **Review Loop**: Call `topograph_reviews_list` to read open human review annotations (and propose ghost suggestions with `topograph_review_add` + `is_ghost: true`). Resolve addressed threads with `topograph_review_resolve`.
    8. **Focus in App**: Call `topograph_open_in_app` to open or highlight a board, diagram lens, or session in the running Topograph macOS window.
    """

    // MARK: - Setup

    public static func setup(options: AgentSetupOptions) -> AgentSetupReport {
        var actions: [AgentSetupAction] = []
        let targets: [AgentTarget] = options.target == .all ? [.antigravity, .claude] : [options.target]

        for target in targets {
            switch target {
            case .antigravity:
                if options.installMCP {
                    actions.append(mergeAntigravityMCP(options: options))
                }
                if options.installHooks {
                    actions.append(mergeAntigravityHooks(options: options))
                }
                if options.installSkills {
                    actions.append(installSkill(agent: "antigravity", skillsRoot: options.homeDirectory.appendingPathComponent(".gemini/config/skills", isDirectory: true), options: options))
                }
            case .claude:
                if options.installMCP {
                    actions.append(mergeClaudeMCP(options: options))
                }
                if options.installHooks {
                    actions.append(mergeClaudeHooks(options: options))
                }
                if options.installSkills {
                    actions.append(installSkill(agent: "claude", skillsRoot: options.homeDirectory.appendingPathComponent(".claude/skills", isDirectory: true), options: options))
                }
            case .all:
                break
            }
        }

        return AgentSetupReport(
            dryRun: options.dryRun,
            target: options.target.rawValue,
            binaryPath: options.topographBinaryPath,
            actions: actions
        )
    }

    // MARK: - Uninstall

    public static func uninstall(
        target: AgentTarget = .all,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        dryRun: Bool = false
    ) -> AgentSetupReport {
        var actions: [AgentSetupAction] = []
        let targets: [AgentTarget] = target == .all ? [.antigravity, .claude] : [target]

        for t in targets {
            switch t {
            case .antigravity:
                actions.append(removeAntigravityMCP(home: homeDirectory, dryRun: dryRun))
                actions.append(removeAntigravityHooks(home: homeDirectory, dryRun: dryRun))
                actions.append(removeSkill(agent: "antigravity", skillsRoot: homeDirectory.appendingPathComponent(".gemini/config/skills", isDirectory: true), dryRun: dryRun))
            case .claude:
                actions.append(removeClaudeMCP(home: homeDirectory, dryRun: dryRun))
                actions.append(removeClaudeHooks(home: homeDirectory, dryRun: dryRun))
                actions.append(removeSkill(agent: "claude", skillsRoot: homeDirectory.appendingPathComponent(".claude/skills", isDirectory: true), dryRun: dryRun))
            case .all:
                break
            }
        }

        return AgentSetupReport(
            dryRun: dryRun,
            target: target.rawValue,
            binaryPath: defaultBinaryPath(),
            actions: actions
        )
    }

    // MARK: - Doctor

    public static func doctor(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        topographBinaryPath: String = defaultBinaryPath(),
        traceDBURL: URL? = nil
    ) -> AgentDoctorReport {
        let fm = FileManager.default
        var checks: [AgentHealthCheckItem] = []

        let binaryExists = fm.isExecutableFile(atPath: topographBinaryPath)
        checks.append(AgentHealthCheckItem(
            scope: "topograph",
            component: "cli",
            status: binaryExists ? .ok : .missing,
            path: topographBinaryPath,
            detail: binaryExists ? "Executable CLI found." : "CLI binary not found or not executable."
        ))

        let appPaths = [
            "/Applications/Topograph.app",
            homeDirectory.appendingPathComponent("Applications/Topograph.app").path
        ]
        let installedAppPath = appPaths.first { fm.fileExists(atPath: $0) }
        checks.append(AgentHealthCheckItem(
            scope: "topograph",
            component: "app",
            status: installedAppPath != nil ? .ok : .warning,
            path: installedAppPath ?? appPaths[0],
            detail: installedAppPath != nil ? "Topograph.app bundle installed." : "Topograph.app not found in Applications."
        ))

        // Antigravity checks
        let agyMCPURL = homeDirectory.appendingPathComponent(".gemini/config/mcp_config.json")
        checks.append(checkMCPConfig(scope: "antigravity", url: agyMCPURL))

        let agyHooksURL = homeDirectory.appendingPathComponent(".gemini/config/hooks.json")
        checks.append(checkAntigravityHooks(url: agyHooksURL))

        let agySkillURL = homeDirectory.appendingPathComponent(".gemini/config/skills/\(skillFolderName)/SKILL.md")
        let agyWorkbenchURL = homeDirectory.appendingPathComponent(".gemini/config/skills/topograph-workbench/SKILL.md")
        checks.append(checkSkill(scope: "antigravity", primaryURL: agySkillURL, alternateURL: agyWorkbenchURL))

        // Claude checks
        let claudeMCPURL = homeDirectory.appendingPathComponent(".claude.json")
        checks.append(checkMCPConfig(scope: "claude", url: claudeMCPURL))

        let claudeHooksURL = homeDirectory.appendingPathComponent(".claude/settings.json")
        checks.append(checkClaudeHooks(url: claudeHooksURL))

        let claudeSkillURL = homeDirectory.appendingPathComponent(".claude/skills/\(skillFolderName)/SKILL.md")
        checks.append(checkSkill(scope: "claude", primaryURL: claudeSkillURL, alternateURL: nil))

        // Trace DB check
        let dbURL = traceDBURL ?? AgentTraceStore.defaultDatabaseURL(homeDirectory: homeDirectory)
        let store = AgentTraceStore(databaseURL: dbURL)
        let count = store.sessionCount()
        let dbExists = fm.fileExists(atPath: dbURL.path)
        checks.append(AgentHealthCheckItem(
            scope: "traces",
            component: "sqlite_index",
            status: dbExists ? .ok : .warning,
            path: dbURL.path,
            detail: dbExists ? "\(count) indexed agent session(s)." : "Trace database not yet created (will initialize on first hook or scan)."
        ))

        let logURL = defaultHookLogURL(homeDirectory: homeDirectory)
        var recentLogs: [String] = []
        if let content = try? String(contentsOf: logURL, encoding: .utf8) {
            let lines = content.components(separatedBy: .newlines).filter { !$0.isEmpty }
            recentLogs = Array(lines.suffix(10))
        }

        return AgentDoctorReport(
            checkedAt: ISO8601DateFormatter().string(from: Date()),
            binaryPath: topographBinaryPath,
            binaryExists: binaryExists,
            appInstalled: installedAppPath != nil,
            traceDBPath: dbURL.path,
            traceSessionCount: count,
            recentHookLogs: recentLogs,
            checks: checks
        )
    }

    // MARK: - Antigravity Helpers

    private static func mergeAntigravityMCP(options: AgentSetupOptions) -> AgentSetupAction {
        let url = options.homeDirectory.appendingPathComponent(".gemini/config/mcp_config.json")
        var root = readJSONObject(at: url)
        var servers = (root["mcpServers"] as? [String: Any]) ?? [:]
        let desired: [String: Any] = [
            "command": options.topographBinaryPath,
            "args": ["mcp"]
        ]
        if let existing = servers["topograph"] as? [String: Any],
           (existing["command"] as? String) == options.topographBinaryPath,
           (existing["args"] as? [String]) == ["mcp"],
           !options.force {
            return AgentSetupAction(agent: "antigravity", component: "mcp", action: "unchanged", path: url.path, backupPath: nil, detail: "mcpServers.topograph already configured.")
        }
        servers["topograph"] = desired
        root["mcpServers"] = servers
        return writeJSONObject(root, to: url, agent: "antigravity", component: "mcp", dryRun: options.dryRun, detail: "Registered mcpServers.topograph in mcp_config.json.")
    }

    private static func mergeAntigravityHooks(options: AgentSetupOptions) -> AgentSetupAction {
        let url = options.homeDirectory.appendingPathComponent(".gemini/config/hooks.json")
        var root = readJSONObject(at: url)
        let cmd = "\"\(options.topographBinaryPath)\" hook --agent antigravity"
        let desired: [String: Any] = [
            "PostToolUse": [
                [
                    "matcher": antigravityPostToolMatcher,
                    "hooks": [
                        [
                            "type": "command",
                            "command": cmd,
                            "timeout": 5
                        ]
                    ]
                ]
            ],
            "Stop": [
                [
                    "type": "command",
                    "command": cmd,
                    "timeout": 5
                ]
            ]
        ]

        if let existing = root[antigravityHookName] as? [String: Any], !options.force,
           jsonEquals(existing, desired) {
            return AgentSetupAction(agent: "antigravity", component: "hooks", action: "unchanged", path: url.path, backupPath: nil, detail: "Hook '\(antigravityHookName)' already configured.")
        }

        root[antigravityHookName] = desired
        return writeJSONObject(root, to: url, agent: "antigravity", component: "hooks", dryRun: options.dryRun, detail: "Merged '\(antigravityHookName)' PostToolUse & Stop hooks.")
    }

    private static func removeAntigravityMCP(home: URL, dryRun: Bool) -> AgentSetupAction {
        let url = home.appendingPathComponent(".gemini/config/mcp_config.json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            return AgentSetupAction(agent: "antigravity", component: "mcp", action: "unchanged", path: url.path, backupPath: nil, detail: "Config file not present.")
        }
        var root = readJSONObject(at: url)
        guard var servers = root["mcpServers"] as? [String: Any], servers["topograph"] != nil else {
            return AgentSetupAction(agent: "antigravity", component: "mcp", action: "unchanged", path: url.path, backupPath: nil, detail: "mcpServers.topograph not present.")
        }
        servers.removeValue(forKey: "topograph")
        root["mcpServers"] = servers
        return writeJSONObject(root, to: url, agent: "antigravity", component: "mcp", dryRun: dryRun, detail: "Removed mcpServers.topograph.")
    }

    private static func removeAntigravityHooks(home: URL, dryRun: Bool) -> AgentSetupAction {
        let url = home.appendingPathComponent(".gemini/config/hooks.json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            return AgentSetupAction(agent: "antigravity", component: "hooks", action: "unchanged", path: url.path, backupPath: nil, detail: "Hooks file not present.")
        }
        var root = readJSONObject(at: url)
        guard root[antigravityHookName] != nil else {
            return AgentSetupAction(agent: "antigravity", component: "hooks", action: "unchanged", path: url.path, backupPath: nil, detail: "Hook '\(antigravityHookName)' not present.")
        }
        root.removeValue(forKey: antigravityHookName)
        return writeJSONObject(root, to: url, agent: "antigravity", component: "hooks", dryRun: dryRun, detail: "Removed '\(antigravityHookName)' hook entry.")
    }

    // MARK: - Claude Code Helpers

    private static func mergeClaudeMCP(options: AgentSetupOptions) -> AgentSetupAction {
        let url = options.homeDirectory.appendingPathComponent(".claude.json")
        var root = readJSONObject(at: url)
        var servers = (root["mcpServers"] as? [String: Any]) ?? [:]
        let desired: [String: Any] = [
            "type": "stdio",
            "command": options.topographBinaryPath,
            "args": ["mcp"]
        ]
        if let existing = servers["topograph"] as? [String: Any],
           (existing["command"] as? String) == options.topographBinaryPath,
           (existing["args"] as? [String]) == ["mcp"],
           !options.force {
            return AgentSetupAction(agent: "claude", component: "mcp", action: "unchanged", path: url.path, backupPath: nil, detail: "mcpServers.topograph already configured.")
        }
        servers["topograph"] = desired
        root["mcpServers"] = servers
        return writeJSONObject(root, to: url, agent: "claude", component: "mcp", dryRun: options.dryRun, detail: "Registered mcpServers.topograph in ~/.claude.json.")
    }

    private static func mergeClaudeHooks(options: AgentSetupOptions) -> AgentSetupAction {
        let url = options.homeDirectory.appendingPathComponent(".claude/settings.json")
        var root = readJSONObject(at: url)
        var hooks = (root["hooks"] as? [String: Any]) ?? [:]
        let cmd = "\"\(options.topographBinaryPath)\" hook --agent claude"

        let desiredPostGroup: [String: Any] = [
            "matcher": claudePostToolMatcher,
            "hooks": [
                [
                    "type": "command",
                    "command": cmd,
                    "timeout": 5
                ]
            ]
        ]
        let desiredStopGroup: [String: Any] = [
            "hooks": [
                [
                    "type": "command",
                    "command": cmd,
                    "timeout": 5
                ]
            ]
        ]

        var changed = false
        for (eventName, desiredGroup) in [("PostToolUse", desiredPostGroup), ("Stop", desiredStopGroup)] {
            var groups = (hooks[eventName] as? [[String: Any]]) ?? []
            let filtered = groups.filter { !claudeHookGroupContainsTopograph($0) }
            let alreadyExact = groups.count == filtered.count + 1 && groups.contains { jsonEquals($0, desiredGroup) }
            if !alreadyExact || options.force {
                groups = filtered
                groups.append(desiredGroup)
                hooks[eventName] = groups
                changed = true
            }
        }

        if !changed {
            return AgentSetupAction(agent: "claude", component: "hooks", action: "unchanged", path: url.path, backupPath: nil, detail: "Topograph Claude Code hooks already configured.")
        }

        root["hooks"] = hooks
        return writeJSONObject(root, to: url, agent: "claude", component: "hooks", dryRun: options.dryRun, detail: "Merged Topograph PostToolUse & Stop hooks into settings.json.")
    }

    private static func removeClaudeMCP(home: URL, dryRun: Bool) -> AgentSetupAction {
        let url = home.appendingPathComponent(".claude.json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            return AgentSetupAction(agent: "claude", component: "mcp", action: "unchanged", path: url.path, backupPath: nil, detail: "Config file not present.")
        }
        var root = readJSONObject(at: url)
        guard var servers = root["mcpServers"] as? [String: Any], servers["topograph"] != nil else {
            return AgentSetupAction(agent: "claude", component: "mcp", action: "unchanged", path: url.path, backupPath: nil, detail: "mcpServers.topograph not present.")
        }
        servers.removeValue(forKey: "topograph")
        root["mcpServers"] = servers
        return writeJSONObject(root, to: url, agent: "claude", component: "mcp", dryRun: dryRun, detail: "Removed mcpServers.topograph.")
    }

    private static func removeClaudeHooks(home: URL, dryRun: Bool) -> AgentSetupAction {
        let url = home.appendingPathComponent(".claude/settings.json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            return AgentSetupAction(agent: "claude", component: "hooks", action: "unchanged", path: url.path, backupPath: nil, detail: "settings.json not present.")
        }
        var root = readJSONObject(at: url)
        guard var hooks = root["hooks"] as? [String: Any] else {
            return AgentSetupAction(agent: "claude", component: "hooks", action: "unchanged", path: url.path, backupPath: nil, detail: "No hooks configured.")
        }
        var changed = false
        for eventName in ["PostToolUse", "Stop"] {
            if let groups = hooks[eventName] as? [[String: Any]] {
                let filtered = groups.filter { !claudeHookGroupContainsTopograph($0) }
                if filtered.count != groups.count {
                    if filtered.isEmpty {
                        hooks.removeValue(forKey: eventName)
                    } else {
                        hooks[eventName] = filtered
                    }
                    changed = true
                }
            }
        }
        guard changed else {
            return AgentSetupAction(agent: "claude", component: "hooks", action: "unchanged", path: url.path, backupPath: nil, detail: "No Topograph hooks found.")
        }
        root["hooks"] = hooks
        return writeJSONObject(root, to: url, agent: "claude", component: "hooks", dryRun: dryRun, detail: "Removed Topograph hooks from settings.json.")
    }

    private static func claudeHookGroupContainsTopograph(_ group: [String: Any]) -> Bool {
        guard let inner = group["hooks"] as? [[String: Any]] else { return false }
        return inner.contains { h in
            let cmd = (h["command"] as? String) ?? ""
            return cmd.contains("hook --agent claude")
        }
    }

    // MARK: - Skill Install / Remove (Symlink-Safe)

    private static func installSkill(agent: String, skillsRoot: URL, options: AgentSetupOptions) -> AgentSetupAction {
        let skillDir = skillsRoot.appendingPathComponent(skillFolderName, isDirectory: true)
        let skillFile = skillDir.appendingPathComponent("SKILL.md", isDirectory: false)

        if isSymlink(skillsRoot) || isSymlink(skillDir) || isSymlink(skillFile) {
            return AgentSetupAction(
                agent: agent,
                component: "skill",
                action: "preserved_symlink",
                path: skillFile.path,
                backupPath: nil,
                detail: "Existing symlink detected; preserved untouched."
            )
        }

        let fm = FileManager.default
        if let existing = try? String(contentsOf: skillFile, encoding: .utf8),
           existing == walkthroughSkillMarkdown && !options.force {
            return AgentSetupAction(agent: agent, component: "skill", action: "unchanged", path: skillFile.path, backupPath: nil, detail: "Walkthrough skill is up to date.")
        }

        if options.dryRun {
            let action = fm.fileExists(atPath: skillFile.path) ? "would_update" : "would_create"
            return AgentSetupAction(agent: agent, component: "skill", action: action, path: skillFile.path, backupPath: nil, detail: "Would write \(skillFolderName)/SKILL.md.")
        }

        do {
            try fm.createDirectory(at: skillDir, withIntermediateDirectories: true)
            let existed = fm.fileExists(atPath: skillFile.path)
            try walkthroughSkillMarkdown.write(to: skillFile, atomically: true, encoding: .utf8)
            return AgentSetupAction(agent: agent, component: "skill", action: existed ? "updated" : "created", path: skillFile.path, backupPath: nil, detail: "Installed \(skillFolderName)/SKILL.md.")
        } catch {
            return AgentSetupAction(agent: agent, component: "skill", action: "error", path: skillFile.path, backupPath: nil, detail: error.localizedDescription)
        }
    }

    private static func removeSkill(agent: String, skillsRoot: URL, dryRun: Bool) -> AgentSetupAction {
        let skillDir = skillsRoot.appendingPathComponent(skillFolderName, isDirectory: true)
        let skillFile = skillDir.appendingPathComponent("SKILL.md", isDirectory: false)
        if isSymlink(skillsRoot) || isSymlink(skillDir) || isSymlink(skillFile) {
            return AgentSetupAction(agent: agent, component: "skill", action: "preserved_symlink", path: skillFile.path, backupPath: nil, detail: "Symlinked skill preserved untouched.")
        }
        let fm = FileManager.default
        guard fm.fileExists(atPath: skillDir.path) else {
            return AgentSetupAction(agent: agent, component: "skill", action: "unchanged", path: skillFile.path, backupPath: nil, detail: "Skill directory not present.")
        }
        if dryRun {
            return AgentSetupAction(agent: agent, component: "skill", action: "would_remove", path: skillDir.path, backupPath: nil, detail: "Would remove \(skillFolderName) skill.")
        }
        do {
            try fm.removeItem(at: skillDir)
            return AgentSetupAction(agent: agent, component: "skill", action: "removed", path: skillDir.path, backupPath: nil, detail: "Removed \(skillFolderName) skill.")
        } catch {
            return AgentSetupAction(agent: agent, component: "skill", action: "error", path: skillDir.path, backupPath: nil, detail: error.localizedDescription)
        }
    }

    public static func isSymlink(_ url: URL) -> Bool {
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return false }
        return (st.st_mode & S_IFMT) == S_IFLNK
    }

    // MARK: - Doctor Check Helpers

    private static func checkMCPConfig(scope: String, url: URL) -> AgentHealthCheckItem {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else {
            return AgentHealthCheckItem(scope: scope, component: "mcp", status: .missing, path: url.path, detail: "MCP config file does not exist.")
        }
        let root = readJSONObject(at: url)
        guard let servers = root["mcpServers"] as? [String: Any],
              let topo = servers["topograph"] as? [String: Any],
              let cmd = topo["command"] as? String, !cmd.isEmpty else {
            return AgentHealthCheckItem(scope: scope, component: "mcp", status: .missing, path: url.path, detail: "mcpServers.topograph is not registered.")
        }
        if !fm.isExecutableFile(atPath: cmd) {
            return AgentHealthCheckItem(scope: scope, component: "mcp", status: .warning, path: url.path, detail: "Registered command '\(cmd)' is not executable.")
        }
        return AgentHealthCheckItem(scope: scope, component: "mcp", status: .ok, path: url.path, detail: "Registered -> \(cmd)")
    }

    private static func checkAntigravityHooks(url: URL) -> AgentHealthCheckItem {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return AgentHealthCheckItem(scope: "antigravity", component: "hooks", status: .missing, path: url.path, detail: "hooks.json does not exist.")
        }
        let root = readJSONObject(at: url)
        guard root[antigravityHookName] != nil else {
            return AgentHealthCheckItem(scope: "antigravity", component: "hooks", status: .missing, path: url.path, detail: "'\(antigravityHookName)' hook is not configured.")
        }
        return AgentHealthCheckItem(scope: "antigravity", component: "hooks", status: .ok, path: url.path, detail: "'\(antigravityHookName)' hook active.")
    }

    private static func checkClaudeHooks(url: URL) -> AgentHealthCheckItem {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return AgentHealthCheckItem(scope: "claude", component: "hooks", status: .missing, path: url.path, detail: "settings.json does not exist.")
        }
        let root = readJSONObject(at: url)
        guard let hooks = root["hooks"] as? [String: Any] else {
            return AgentHealthCheckItem(scope: "claude", component: "hooks", status: .missing, path: url.path, detail: "No hooks block in settings.json.")
        }
        let hasPost = (hooks["PostToolUse"] as? [[String: Any]])?.contains(where: claudeHookGroupContainsTopograph) ?? false
        let hasStop = (hooks["Stop"] as? [[String: Any]])?.contains(where: claudeHookGroupContainsTopograph) ?? false
        if hasPost && hasStop {
            return AgentHealthCheckItem(scope: "claude", component: "hooks", status: .ok, path: url.path, detail: "PostToolUse & Stop hooks active.")
        } else if hasPost || hasStop {
            return AgentHealthCheckItem(scope: "claude", component: "hooks", status: .warning, path: url.path, detail: "Partial hook configuration (PostToolUse: \(hasPost), Stop: \(hasStop)).")
        }
        return AgentHealthCheckItem(scope: "claude", component: "hooks", status: .missing, path: url.path, detail: "Topograph hooks not found in settings.json.")
    }

    private static func checkSkill(scope: String, primaryURL: URL, alternateURL: URL?) -> AgentHealthCheckItem {
        let fm = FileManager.default
        if fm.fileExists(atPath: primaryURL.path) {
            let sym = isSymlink(primaryURL) || isSymlink(primaryURL.deletingLastPathComponent())
            return AgentHealthCheckItem(
                scope: scope,
                component: "skill",
                status: .ok,
                path: primaryURL.path,
                detail: sym ? "\(skillFolderName) installed (symlink preserved)." : "\(skillFolderName) installed."
            )
        }
        if let alt = alternateURL, fm.fileExists(atPath: alt.path) {
            return AgentHealthCheckItem(
                scope: scope,
                component: "skill",
                status: .warning,
                path: alt.path,
                detail: "Found topograph-workbench skill; run setup to add \(skillFolderName)."
            )
        }
        return AgentHealthCheckItem(scope: scope, component: "skill", status: .missing, path: primaryURL.path, detail: "\(skillFolderName) skill not installed.")
    }

    // MARK: - JSON File Helpers

    private static func readJSONObject(at url: URL) -> [String: Any] {
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return obj
    }

    private static func writeJSONObject(
        _ object: [String: Any],
        to url: URL,
        agent: String,
        component: String,
        dryRun: Bool,
        detail: String
    ) -> AgentSetupAction {
        let fm = FileManager.default
        let existed = fm.fileExists(atPath: url.path)
        if dryRun {
            return AgentSetupAction(
                agent: agent,
                component: component,
                action: existed ? "would_update" : "would_create",
                path: url.path,
                backupPath: nil,
                detail: "Dry run: \(detail)"
            )
        }

        do {
            try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            var backupPath: String?
            if existed {
                let bakURL = URL(fileURLWithPath: url.path + ".topograph.bak")
                if !fm.fileExists(atPath: bakURL.path) {
                    try? fm.copyItem(at: url, to: bakURL)
                    backupPath = bakURL.path
                }
            }
            let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            try data.write(to: url, options: .atomic)
            return AgentSetupAction(
                agent: agent,
                component: component,
                action: existed ? "updated" : "created",
                path: url.path,
                backupPath: backupPath,
                detail: detail
            )
        } catch {
            return AgentSetupAction(
                agent: agent,
                component: component,
                action: "error",
                path: url.path,
                backupPath: nil,
                detail: error.localizedDescription
            )
        }
    }

    private static func jsonEquals(_ lhs: [String: Any], _ rhs: [String: Any]) -> Bool {
        (lhs as NSDictionary).isEqual(to: rhs)
    }
}
