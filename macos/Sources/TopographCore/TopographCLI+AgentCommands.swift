import Foundation

public enum AgentCLICommand: Sendable, Equatable {
    case setup(AgentSetupCLIFlags)
    case doctor(jsonOutput: Bool)
    case uninstall(target: AgentTarget, dryRun: Bool, jsonOutput: Bool)
    case hook(agent: AgentKind)
    case open(path: String, workspace: String?, line: Int?, mode: String?, lensID: String?)
    case traces(TracesCLIFlags)
    case attach(AttachCLIFlags)
}

public struct AgentSetupCLIFlags: Sendable, Equatable {
    public var target: AgentTarget
    public var installMCP: Bool
    public var installHooks: Bool
    public var installSkills: Bool
    public var dryRun: Bool
    public var force: Bool
    public var binaryPath: String?
    public var jsonOutput: Bool

    public init(
        target: AgentTarget = .all,
        installMCP: Bool = true,
        installHooks: Bool = true,
        installSkills: Bool = true,
        dryRun: Bool = false,
        force: Bool = false,
        binaryPath: String? = nil,
        jsonOutput: Bool = false
    ) {
        self.target = target
        self.installMCP = installMCP
        self.installHooks = installHooks
        self.installSkills = installSkills
        self.dryRun = dryRun
        self.force = force
        self.binaryPath = binaryPath
        self.jsonOutput = jsonOutput
    }
}

public struct TracesCLIFlags: Sendable, Equatable {
    public var workspacePath: String?
    public var agent: AgentKind?
    public var commitSHA: String?
    public var scanLocal: Bool
    public var exportSessionID: String?
    public var limit: Int
    public var jsonOutput: Bool
}

public struct AttachCLIFlags: Sendable, Equatable {
    public var filePath: String
    public var boardPath: String
    public var label: String?
    public var note: String?
    public var kind: String?
    public var jsonOutput: Bool
}

extension TopographCLI {
    static func parseAgentSubcommand(_ subcommand: String, args: [String]) throws -> CLICommand {
        switch subcommand {
        case "setup":
            var flags = AgentSetupCLIFlags()
            var idx = 0
            while idx < args.count {
                let arg = args[idx]
                switch arg {
                case "-h", "--help": return .help
                case "--agent", "-a":
                    let val = try requireAgentValue(for: arg, args: args, idx: &idx).lowercased()
                    guard let t = AgentTarget(rawValue: val) else {
                        throw CLIParseError.invalidArguments("Invalid --agent '\(val)'. Expected all|antigravity|claude.")
                    }
                    flags.target = t
                case "--no-mcp": flags.installMCP = false
                case "--no-hooks": flags.installHooks = false
                case "--no-skills": flags.installSkills = false
                case "--dry-run": flags.dryRun = true
                case "--force": flags.force = true
                case "--binary":
                    flags.binaryPath = try requireAgentValue(for: arg, args: args, idx: &idx)
                case "--json": flags.jsonOutput = true
                default:
                    throw CLIParseError.invalidArguments("Unknown flag '\(arg)' for `setup`.")
                }
                idx += 1
            }
            return .agentCommand(.setup(flags))

        case "doctor", "status":
            var jsonOutput = false
            for arg in args {
                if arg == "-h" || arg == "--help" { return .help }
                if arg == "--json" { jsonOutput = true }
                else { throw CLIParseError.invalidArguments("Unknown flag '\(arg)' for `\(subcommand)`.") }
            }
            return .agentCommand(.doctor(jsonOutput: jsonOutput))

        case "uninstall-agent":
            var target: AgentTarget = .all
            var dryRun = false
            var jsonOutput = false
            var idx = 0
            while idx < args.count {
                let arg = args[idx]
                switch arg {
                case "-h", "--help": return .help
                case "--agent", "-a":
                    let val = try requireAgentValue(for: arg, args: args, idx: &idx).lowercased()
                    guard let t = AgentTarget(rawValue: val) else {
                        throw CLIParseError.invalidArguments("Invalid --agent '\(val)'. Expected all|antigravity|claude.")
                    }
                    target = t
                case "--dry-run": dryRun = true
                case "--json": jsonOutput = true
                default:
                    throw CLIParseError.invalidArguments("Unknown flag '\(arg)' for `uninstall-agent`.")
                }
                idx += 1
            }
            return .agentCommand(.uninstall(target: target, dryRun: dryRun, jsonOutput: jsonOutput))

        case "hook":
            var agent: AgentKind = .antigravity
            var idx = 0
            while idx < args.count {
                let arg = args[idx]
                if arg == "--agent" || arg == "-a" {
                    let val = (try? requireAgentValue(for: arg, args: args, idx: &idx))?.lowercased() ?? "antigravity"
                    agent = AgentKind(rawValue: val) ?? .antigravity
                }
                idx += 1
            }
            return .agentCommand(.hook(agent: agent))

        case "open":
            var path: String?
            var workspace: String?
            var line: Int?
            var mode: String?
            var lensID: String?
            var idx = 0
            while idx < args.count {
                let arg = args[idx]
                switch arg {
                case "-h", "--help": return .help
                case "--workspace", "-w": workspace = try requireAgentValue(for: arg, args: args, idx: &idx)
                case "--line", "-l": line = Int(try requireAgentValue(for: arg, args: args, idx: &idx))
                case "--mode", "-m": mode = try requireAgentValue(for: arg, args: args, idx: &idx)
                case "--lens": lensID = try requireAgentValue(for: arg, args: args, idx: &idx)
                default:
                    if arg.hasPrefix("-") { throw CLIParseError.invalidArguments("Unknown flag '\(arg)' for `open`.") }
                    path = arg
                }
                idx += 1
            }
            guard let path else {
                throw CLIParseError.invalidArguments("Usage: topograph open <file-or-dir> [--workspace <dir>] [--line N] [--mode board|diff] [--lens <id>]")
            }
            return .agentCommand(.open(path: path, workspace: workspace, line: line, mode: mode, lensID: lensID))

        case "traces":
            var workspacePath: String?
            var agent: AgentKind?
            var commitSHA: String?
            var scanLocal = false
            var exportSessionID: String?
            var limit = 30
            var jsonOutput = false
            var idx = 0
            while idx < args.count {
                let arg = args[idx]
                switch arg {
                case "-h", "--help": return .help
                case "--workspace", "-w": workspacePath = try requireAgentValue(for: arg, args: args, idx: &idx)
                case "--agent", "-a":
                    let val = try requireAgentValue(for: arg, args: args, idx: &idx).lowercased()
                    agent = AgentKind(rawValue: val)
                case "--commit", "-c": commitSHA = try requireAgentValue(for: arg, args: args, idx: &idx)
                case "--scan": scanLocal = true
                case "--export": exportSessionID = try requireAgentValue(for: arg, args: args, idx: &idx)
                case "--limit", "-n": limit = max(1, Int(try requireAgentValue(for: arg, args: args, idx: &idx)) ?? 30)
                case "--json": jsonOutput = true
                default:
                    throw CLIParseError.invalidArguments("Unknown flag '\(arg)' for `traces`.")
                }
                idx += 1
            }
            return .agentCommand(.traces(TracesCLIFlags(
                workspacePath: workspacePath,
                agent: agent,
                commitSHA: commitSHA,
                scanLocal: scanLocal,
                exportSessionID: exportSessionID,
                limit: limit,
                jsonOutput: jsonOutput
            )))

        case "attach":
            var filePath: String?
            var boardPath: String?
            var label: String?
            var note: String?
            var kind: String?
            var jsonOutput = false
            var idx = 0
            while idx < args.count {
                let arg = args[idx]
                switch arg {
                case "-h", "--help": return .help
                case "--board", "-b": boardPath = try requireAgentValue(for: arg, args: args, idx: &idx)
                case "--label": label = try requireAgentValue(for: arg, args: args, idx: &idx)
                case "--note": note = try requireAgentValue(for: arg, args: args, idx: &idx)
                case "--kind": kind = try requireAgentValue(for: arg, args: args, idx: &idx)
                case "--json": jsonOutput = true
                default:
                    if arg.hasPrefix("-") { throw CLIParseError.invalidArguments("Unknown flag '\(arg)' for `attach`.") }
                    filePath = arg
                }
                idx += 1
            }
            guard let filePath, let boardPath else {
                throw CLIParseError.invalidArguments("Usage: topograph attach <file> --board <board.md> [--label <title>] [--note <caption|text>] [--kind <type>] [--json]")
            }
            return .agentCommand(.attach(AttachCLIFlags(
                filePath: filePath,
                boardPath: boardPath,
                label: label,
                note: note,
                kind: kind,
                jsonOutput: jsonOutput
            )))

        default:
            throw CLIParseError.invalidArguments("Unknown agent subcommand '\(subcommand)'.")
        }
    }

    private static func requireAgentValue(for flag: String, args: [String], idx: inout Int) throws -> String {
        let nextIdx = idx + 1
        guard nextIdx < args.count else {
            throw CLIParseError.invalidArguments("Flag '\(flag)' requires a value.")
        }
        idx = nextIdx
        return args[nextIdx]
    }

    static func executeAgentCommand(_ command: AgentCLICommand, stdinData: Data?) -> Int32 {
        switch command {
        case .setup(let flags):
            let opts = AgentSetupOptions(
                target: flags.target,
                installMCP: flags.installMCP,
                installHooks: flags.installHooks,
                installSkills: flags.installSkills,
                dryRun: flags.dryRun,
                force: flags.force,
                topographBinaryPath: flags.binaryPath ?? AgentIntegrationManager.defaultBinaryPath()
            )
            let report = AgentIntegrationManager.setup(options: opts)
            if flags.jsonOutput {
                printAgentJSON(report.toDictionary())
            } else {
                print("Topograph agent setup (\(report.dryRun ? "dry-run" : "applied")) — target: \(report.target)")
                for a in report.actions {
                    print("  [\(a.action)] \(a.agent)/\(a.component): \(a.path) — \(a.detail)")
                }
            }
            return report.actions.contains(where: { $0.action == "error" }) ? 1 : 0

        case .doctor(let jsonOutput):
            let report = AgentIntegrationManager.doctor()
            if jsonOutput {
                printAgentJSON(report.toDictionary())
            } else {
                print("Topograph Doctor — \(report.isHealthy ? "HEALTHY" : "NEEDS SETUP")")
                print("  CLI: \(report.binaryPath) (\(report.binaryExists ? "ok" : "missing"))")
                print("  Traces DB: \(report.traceDBPath) (\(report.traceSessionCount) sessions)")
                for c in report.checks {
                    print("  [\(c.status.rawValue.uppercased())] \(c.scope).\(c.component): \(c.detail)")
                }
            }
            return 0

        case .uninstall(let target, let dryRun, let jsonOutput):
            let report = AgentIntegrationManager.uninstall(target: target, dryRun: dryRun)
            if jsonOutput {
                printAgentJSON(report.toDictionary())
            } else {
                for a in report.actions {
                    print("  [\(a.action)] \(a.agent)/\(a.component): \(a.path) — \(a.detail)")
                }
            }
            return 0

        case .hook(let agent):
            return executeHookFailOpen(agent: agent, stdinData: stdinData)

        case .open(let path, let workspace, let line, let mode, let lensID):
            let expanded = URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
            let wsExpanded = workspace.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath).standardizedFileURL.path }
            let event = TopographAgentEvent(
                action: "open",
                workspacePath: wsExpanded,
                filePath: expanded.path,
                line: line,
                mode: mode,
                lensID: lensID
            )
            TopographAppBridge.post(event)
            if let deepURL = TopographDeepLink.open(
                path: expanded.path,
                workspace: wsExpanded,
                line: line,
                mode: mode,
                lensID: lensID
            ).makeURL() {
                print(deepURL.absoluteString)
            }
            return 0

        case .traces(let flags):
            let store = AgentTraceStore()
            if let exportID = flags.exportSessionID {
                guard let bundle = store.exportRedactedBundle(sessionID: exportID) else {
                    if flags.jsonOutput {
                        printAgentJSON(["ok": false, "message": "Session '\(exportID)' not found."])
                    } else {
                        fputs("Session '\(exportID)' not found.\n", stderr)
                    }
                    return 1
                }
                printAgentJSON(bundle)
                return 0
            }

            var repoPaths: [String] = []
            if let ws = flags.workspacePath {
                let wsURL = URL(fileURLWithPath: (ws as NSString).expandingTildeInPath).standardizedFileURL
                repoPaths = LinkedRepoResolver.allCanonicalRepoPaths(workspaceURL: wsURL)
            }
            if flags.scanLocal {
                _ = store.scanAndIndexLocalSessions(matchingRepos: repoPaths, limit: flags.limit)
            }

            let list: [AgentSessionRecord]
            if let sha = flags.commitSHA {
                list = store.sessions(forCommitSHA: sha, limit: flags.limit)
            } else {
                list = store.sessions(matchingRepos: repoPaths, agent: flags.agent, limit: flags.limit)
            }

            if flags.jsonOutput {
                printAgentJSON([
                    "ok": true,
                    "count": list.count,
                    "sessions": list.map { $0.toDictionary() }
                ])
            } else {
                for s in list {
                    print("[\(s.agent.rawValue)] \(s.sessionID)  \(s.title) (\(s.commits.count) commits, \(s.files.count) files)")
                }
            }
            return 0

        case .attach(let flags):
            let fileURL = URL(fileURLWithPath: (flags.filePath as NSString).expandingTildeInPath).standardizedFileURL
            let boardURL = URL(fileURLWithPath: (flags.boardPath as NSString).expandingTildeInPath).standardizedFileURL
            do {
                let result = try WalkthroughBoardSupport.attachEvidence(
                    sourceFileURL: fileURL,
                    toBoardURL: boardURL,
                    label: flags.label,
                    note: flags.note,
                    kind: flags.kind
                )
                if flags.jsonOutput {
                    printAgentJSON(result.toDictionary())
                } else {
                    print("Attached \(result.relativePath) to \(result.boardPath)")
                }
                TopographAppBridge.post(TopographAgentEvent(
                    action: "refresh",
                    workspacePath: boardURL.deletingLastPathComponent().path,
                    filePath: boardURL.path,
                    summary: "Attached evidence \(result.relativePath)"
                ))
                return 0
            } catch {
                if flags.jsonOutput {
                    printAgentJSON(["ok": false, "message": error.localizedDescription])
                } else {
                    fputs("Error: \(error.localizedDescription)\n", stderr)
                }
                return 1
            }
        }
    }

    /// Strict fail-open hook contract: ALWAYS emit `{}` on stdout and exit 0.
    /// Logs diagnostics exclusively to `~/Library/Logs/Topograph/hook.log`.
    public static func executeHookFailOpen(
        agent: AgentKind,
        stdinData: Data?,
        store: AgentTraceStore = AgentTraceStore(),
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        postNotification: Bool = true
    ) -> Int32 {
        defer {
            print("{}")
        }

        let rawData: Data
        if let stdinData {
            rawData = stdinData
        } else {
            rawData = FileHandle.standardInput.readDataToEndOfFile()
        }

        guard !rawData.isEmpty,
              let obj = try? JSONSerialization.jsonObject(with: rawData) as? [String: Any] else {
            AgentIntegrationManager.appendHookLog("hook(\(agent.rawValue)): empty or invalid JSON stdin", homeDirectory: homeDirectory)
            return 0
        }

        let sessionID: String
        let cwd: String?
        var workspacePaths: [String] = []
        let transcriptPath: String?
        let artifactDir: String?
        let modelName: String?
        let rawTitle: String
        var touchedFilePath: String?
        let eventName: String

        switch agent {
        case .antigravity:
            sessionID = (obj["conversationId"] as? String) ?? ""
            cwd = obj["cwd"] as? String
            workspacePaths = (obj["workspacePaths"] as? [String]) ?? []
            transcriptPath = obj["transcriptPath"] as? String
            artifactDir = obj["artifactDirectoryPath"] as? String
            modelName = obj["modelName"] as? String
            rawTitle = (obj["lastUserInput"] as? String) ?? ""
            eventName = (obj["hookEventName"] as? String) ?? "PostToolUse"
            if let tc = obj["toolCall"] as? [String: Any], let args = tc["args"] as? [String: Any] {
                touchedFilePath = (args["Path"] as? String)
                    ?? (args["TargetFile"] as? String)
                    ?? (args["path"] as? String)
            }

        case .claude:
            sessionID = (obj["session_id"] as? String) ?? ""
            cwd = obj["cwd"] as? String
            if let cwd { workspacePaths = [cwd] }
            transcriptPath = obj["transcript_path"] as? String
            artifactDir = nil
            modelName = obj["model"] as? String
            rawTitle = (obj["prompt"] as? String) ?? ""
            eventName = (obj["hook_event_name"] as? String) ?? "PostToolUse"
            if let input = obj["tool_input"] as? [String: Any] {
                touchedFilePath = (input["file_path"] as? String) ?? (input["path"] as? String)
            }
        }

        guard !sessionID.isEmpty else {
            AgentIntegrationManager.appendHookLog("hook(\(agent.rawValue)): missing session ID for \(eventName)", homeDirectory: homeDirectory)
            return 0
        }

        let cleanTitle = AgentTranscriptParser.cleanTitle(rawTitle)
        let title = cleanTitle.isEmpty ? "\(agent.displayName) \(sessionID.prefix(8))" : cleanTitle
        let now = Date().timeIntervalSince1970

        var record = AgentSessionRecord(
            sessionID: sessionID,
            agent: agent,
            title: SecretRedactor.redact(title).redacted,
            modelName: modelName,
            startedAt: now,
            updatedAt: now,
            cwd: cwd,
            workspacePaths: workspacePaths,
            transcriptPath: transcriptPath,
            artifactDir: artifactDir,
            subagentCount: 0
        )

        // Link latest HEAD commit in cwd if it's a Git repository
        if let cwd, !cwd.isEmpty {
            let repoURL = URL(fileURLWithPath: cwd, isDirectory: true).standardizedFileURL
            if let sha = LinkedRepoResolver.headSHA(for: repoURL) {
                let subjRes = GitService.runGit(arguments: ["log", "-1", "--format=%s"], in: repoURL)
                let subject = subjRes.succeeded ? subjRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : nil
                record.commits.append(AgentSessionCommit(
                    sessionID: sessionID,
                    repoPath: WorkspaceScanner.canonicalPath(for: repoURL),
                    commitSHA: sha,
                    commitSubject: subject,
                    linkedAt: now
                ))
            }
        }

        if let touched = touchedFilePath, !touched.isEmpty {
            let fileURL = URL(fileURLWithPath: touched).standardizedFileURL
            let repoPath = cwd ?? fileURL.deletingLastPathComponent().path
            let rel: String
            if let cwd, touched.hasPrefix(cwd) {
                rel = String(touched.dropFirst(cwd.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            } else {
                rel = fileURL.lastPathComponent
            }
            record.files.append(AgentSessionFile(
                sessionID: sessionID,
                repoPath: WorkspaceScanner.canonicalPath(for: URL(fileURLWithPath: repoPath)),
                relativePath: rel,
                canonicalPath: WorkspaceScanner.canonicalPath(for: fileURL)
            ))

            if postNotification {
                let ext = fileURL.pathExtension.lowercased()
                if ["puml", "plantuml", "mmd", "mermaid", "bpmn", "bpmn2", "md", "markdown", "sql", "dbml", "json", "yaml", "yml"].contains(ext) {
                    TopographAppBridge.post(TopographAgentEvent(
                        action: "fileUpdated",
                        workspacePath: workspacePaths.first ?? cwd,
                        filePath: fileURL.path,
                        sessionID: sessionID,
                        agent: agent.rawValue,
                        summary: "\(agent.displayName) updated \(fileURL.lastPathComponent)"
                    ))
                }
            }
        }

        store.upsertSession(record)
        AgentIntegrationManager.appendHookLog("hook(\(agent.rawValue)): indexed \(sessionID.prefix(8)) event=\(eventName)", homeDirectory: homeDirectory)
        return 0
    }

    private static func printAgentJSON(_ object: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let str = String(data: data, encoding: .utf8) else {
            return
        }
        print(str)
    }
}
