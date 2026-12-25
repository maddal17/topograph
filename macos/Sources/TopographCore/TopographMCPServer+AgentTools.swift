import Foundation

extension TopographMCPServer {
    static func agentAndReviewToolDefinitions() -> [[String: Any]] {
        [
            [
                "name": "topograph_sessions_list",
                "description": "List indexed Antigravity and Claude Code agent sessions linked to a Topograph workspace (and its linkedRepos), a specific commit SHA, or a file path.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "workspace_path": ["type": "string", "description": "Absolute path to workspace root."],
                        "commit_sha": ["type": "string", "description": "Optional commit SHA prefix filter."],
                        "file_path": ["type": "string", "description": "Optional file path filter."],
                        "agent": ["type": "string", "enum": ["antigravity", "claude"], "description": "Optional agent filter."],
                        "scan_local": ["type": "boolean", "description": "Scan local Antigravity & Claude transcripts to backfill index (default false)."],
                        "limit": ["type": "integer", "description": "Maximum sessions to return (default 30)."]
                    ],
                    "required": ["workspace_path"]
                ]
            ],
            [
                "name": "topograph_session_detail",
                "description": "Fetch metadata, linked commits, touched files, and a paginated redacted transcript excerpt for a specific agent session.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "session_id": ["type": "string", "description": "Session/conversation ID."],
                        "offset": ["type": "integer", "description": "Turn offset (default 0)."],
                        "limit": ["type": "integer", "description": "Max turns to return (default 50)."],
                        "redact": ["type": "boolean", "description": "Apply secret redaction (default true)."]
                    ],
                    "required": ["session_id"]
                ]
            ],
            [
                "name": "topograph_open_in_app",
                "description": "Send a live deep-link/focus event to the running Topograph macOS app to open a file, board, diagram lens, or session.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "workspace_path": ["type": "string", "description": "Workspace root path."],
                        "file_path": ["type": "string", "description": "Optional file path to open."],
                        "line": ["type": "integer", "description": "Optional 1-based line number."],
                        "mode": ["type": "string", "description": "Optional mode (board | diff | lens)."],
                        "lens_id": ["type": "string", "description": "Optional lens ID to activate."],
                        "session_id": ["type": "string", "description": "Optional session ID to open."],
                        "agent": ["type": "string", "description": "Agent name (antigravity | claude)."],
                        "summary": ["type": "string", "description": "Optional short banner message."]
                    ],
                    "required": ["workspace_path"]
                ]
            ],
            [
                "name": "topograph_walkthrough_upsert",
                "description": "Create or update a Markdown Walkthrough Board (with embedded PlantUML/Mermaid, code_peek, evidence, and go_deeper blocks) and optionally focus it in Topograph.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "workspace_path": ["type": "string", "description": "Workspace root path."],
                        "board_path": ["type": "string", "description": "Absolute or workspace-relative path to the Walkthrough .md file."],
                        "content": ["type": "string", "description": "Full Markdown content of the walkthrough board."],
                        "lenses_json": ["type": "string", "description": "Optional companion JSON manifest string to save alongside a diagram."],
                        "open_in_app": ["type": "boolean", "description": "Notify running Topograph.app to focus this board (default true)."]
                    ],
                    "required": ["workspace_path", "board_path", "content"]
                ]
            ],
            [
                "name": "topograph_attach_evidence",
                "description": "Copy a screenshot, HTTP capture, or log file into .topograph-attachments/ and append a structured evidence block to a Walkthrough Board.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "board_path": ["type": "string", "description": "Absolute path to the Walkthrough .md file."],
                        "file_path": ["type": "string", "description": "Absolute path to the evidence file to attach."],
                        "label": ["type": "string", "description": "Optional human-readable title."],
                        "note": ["type": "string", "description": "Optional caption or note."],
                        "kind": ["type": "string", "enum": ["screenshot", "image", "http", "log", "command"], "description": "Optional explicit kind."]
                    ],
                    "required": ["board_path", "file_path"]
                ]
            ],
            [
                "name": "topograph_reviews_list",
                "description": "List local Topograph review annotations and optional ghost suggestions stored in <workspace>/.topograph/reviews.json.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "workspace_path": ["type": "string", "description": "Absolute path to workspace root."],
                        "file_path": ["type": "string", "description": "Optional workspace-relative or absolute file filter."],
                        "status": ["type": "string", "enum": ["open", "resolved", "dismissed", "all"], "description": "Filter by thread status (default open)."],
                        "include_ghosts": ["type": "boolean", "description": "Include AI ghost suggestions (default true)."]
                    ],
                    "required": ["workspace_path"]
                ]
            ],
            [
                "name": "topograph_review_add",
                "description": "Create a review annotation thread (or ghost suggestion) on a diagram element/step, walkthrough section, code_peek, or diff line — or reply to an existing thread_id.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "workspace_path": ["type": "string", "description": "Absolute path to workspace root."],
                        "file_path": ["type": "string", "description": "Target file path."],
                        "target_kind": ["type": "string", "enum": ["diagram_element", "diagram_step", "markdown_section", "code_peek", "diff_line", "file"]],
                        "target_anchor": ["type": "string", "description": "Anchor label, element ID, step number, or line range."],
                        "body": ["type": "string", "description": "Comment body."],
                        "title": ["type": "string", "description": "Optional short thread title."],
                        "author": ["type": "string", "description": "Author name (default agent)."],
                        "is_ghost": ["type": "boolean", "description": "Mark as an AI ghost review suggestion (default false)."],
                        "thread_id": ["type": "string", "description": "If set, appends a reply to this existing thread instead of creating a new one."],
                        "session_id": ["type": "string", "description": "Optional originating agent session ID."]
                    ],
                    "required": ["workspace_path", "body"]
                ]
            ],
            [
                "name": "topograph_review_resolve",
                "description": "Resolve an open Topograph review annotation thread with an optional resolution note and commit SHA.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "workspace_path": ["type": "string", "description": "Absolute path to workspace root."],
                        "thread_id": ["type": "string", "description": "Thread ID to resolve."],
                        "resolution_note": ["type": "string", "description": "Optional summary of how it was addressed."],
                        "commit_sha": ["type": "string", "description": "Optional resolving commit SHA."],
                        "session_id": ["type": "string", "description": "Optional resolving agent session ID."]
                    ],
                    "required": ["workspace_path", "thread_id"]
                ]
            ],
            [
                "name": "topograph_lens_upsert",
                "description": "Write a zero-pollution <diagram>.topograph-lenses.json sidecar mapping diagram steps/elements to code files and symbols across workspace or linkedRepos.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "workspace_path": ["type": "string", "description": "Absolute path to workspace root."],
                        "diagram_path": ["type": "string", "description": "Absolute or workspace-relative path to the diagram (.puml / .bpmn)."],
                        "lenses": [
                            "type": "array",
                            "description": "Array of lens objects with id, title, description, and steps[{stepIndex, label, sourceLine, bpmnElementID, codeTargets[{repoAlias, filePath, symbol, startLine, endLine, note}]}].",
                            "items": ["type": "object"]
                        ]
                    ],
                    "required": ["workspace_path", "diagram_path", "lenses"]
                ]
            ],
            [
                "name": "topograph_branch_list",
                "description": "List Git branches in a Topograph workspace with display titles ([EPIC]: summary), ahead/behind counts relative to base branch, and last commit.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "workspace_path": ["type": "string", "description": "Absolute path to workspace root."],
                        "base_branch": ["type": "string", "description": "Optional base branch override (default main)."]
                    ],
                    "required": ["workspace_path"]
                ]
            ],
            [
                "name": "topograph_project_blueprint",
                "description": "Return the authoritative Topograph workspace project blueprint (folder layout, Git branch naming rules, .topograph.json schema, and AI project setup instructions) directly from the app — works even if a project's README.md was edited or removed.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "workspace_path": ["type": "string", "description": "Optional workspace root path to inspect existing .topograph.json and README presence."],
                        "project_name": ["type": "string", "description": "Optional project name for the generated blueprint markdown."],
                        "issue_prefix": ["type": "string", "description": "Optional issue ID prefix for examples (default MAD)."],
                        "base_branch": ["type": "string", "description": "Optional base branch name (default main)."],
                        "format": ["type": "string", "description": "Output format: 'json' (default) or 'markdown'."]
                    ]
                ]
            ],
            [
                "name": "topograph_project_init",
                "description": "Create and initialize a new Topograph Git workspace project with tailored README.md, .topograph.json, common/, single root sandbox/, optional modules/linkedRepos, and initial Git commit.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "parent_dir": ["type": "string", "description": "Absolute path to parent directory where the new project folder will be created."],
                        "project_name": ["type": "string", "description": "Optional human-readable project name (random default used if omitted)."],
                        "folder_name": ["type": "string", "description": "Optional folder slug (derived from project_name if omitted)."],
                        "issue_prefix": ["type": "string", "description": "Optional issue ID prefix (default MAD)."],
                        "base_branch": ["type": "string", "description": "Optional default base branch (default main)."],
                        "goal": ["type": "string", "description": "Optional short description of what this project covers."],
                        "modules": ["type": "array", "items": ["type": "string"], "description": "Optional initial module folder names."],
                        "linked_repos": ["type": "object", "description": "Optional alias-to-path map for .topograph.json linkedRepos."],
                        "open_in_app": ["type": "boolean", "description": "Open the created project in Topograph (default true)."]
                    ],
                    "required": ["parent_dir"]
                ]
            ],
            [
                "name": "topograph_branch_create",
                "description": "Create a feature branch following the workbench naming rule: display title '[ISSUE ID]: [up to 5 words English summary]' and Git ref '<ISSUE-ID>/<slug>'.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "workspace_path": ["type": "string", "description": "Absolute path to workspace root."],
                        "issue_id": ["type": "string", "description": "Issue ID, e.g. MAD-544."],
                        "summary": ["type": "string", "description": "English summary of 1 to 5 words."],
                        "base_branch": ["type": "string", "description": "Optional base branch (default main)."],
                        "checkout": ["type": "boolean", "description": "Checkout the new branch immediately (default true)."]
                    ],
                    "required": ["workspace_path", "issue_id", "summary"]
                ]
            ],
            [
                "name": "topograph_branch_switch",
                "description": "Checkout an existing Git branch in the Topograph workspace.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "workspace_path": ["type": "string", "description": "Absolute path to workspace root."],
                        "branch": ["type": "string", "description": "Target branch name to switch to."]
                    ],
                    "required": ["workspace_path", "branch"]
                ]
            ],
            [
                "name": "topograph_branch_merge",
                "description": "Merge a feature branch into the target base branch (default main), optionally squashing and deleting the source branch.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "workspace_path": ["type": "string", "description": "Absolute path to workspace root."],
                        "source_branch": ["type": "string", "description": "Feature branch to merge."],
                        "target_branch": ["type": "string", "description": "Target branch (default main)."],
                        "squash": ["type": "boolean", "description": "Squash merge into one commit (default false)."],
                        "delete_source": ["type": "boolean", "description": "Delete source branch after merge (default false)."],
                        "commit_message": ["type": "string", "description": "Optional merge commit message."]
                    ],
                    "required": ["workspace_path", "source_branch"]
                ]
            ],
            [
                "name": "topograph_branch_diff",
                "description": "List changed files on the current branch relative to base branch (default main), optionally returning a structured diff for one diagram/schema file.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "workspace_path": ["type": "string", "description": "Absolute path to workspace root."],
                        "base_branch": ["type": "string", "description": "Optional base branch (default main)."],
                        "file_path": ["type": "string", "description": "Optional file path for structured diff against base_branch."]
                    ],
                    "required": ["workspace_path"]
                ]
            ],
            [
                "name": "topograph_code_diff",
                "description": "Return a function-context Git code diff for the workspace or a linkedRepo, optionally filtered by a diagram lens sidecar.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "workspace_path": ["type": "string", "description": "Absolute path to workspace root."],
                        "repo_alias": ["type": "string", "description": "Optional alias from .topograph.json linkedRepos."],
                        "staged": ["type": "boolean", "description": "Diff staged changes instead of working tree (default false)."],
                        "commit_sha": ["type": "string", "description": "Optional single commit SHA to inspect."],
                        "ref_base": ["type": "string", "description": "Optional base ref for ref_base..ref_head."],
                        "ref_head": ["type": "string", "description": "Optional head ref for ref_base..ref_head."],
                        "diagram_path": ["type": "string", "description": "Optional diagram path whose sidecar lenses should filter the diff."],
                        "lens_id": ["type": "string", "description": "Optional lens ID (or __uncategorized__) to filter the diff."]
                    ],
                    "required": ["workspace_path"]
                ]
            ]
        ]
    }

    func callAgentAndReviewTool(name: String, arguments: [String: Any]) -> [String: Any]? {
        switch name {
        case "topograph_sessions_list":
            guard let wsPath = arguments["workspace_path"] as? String, !wsPath.isEmpty else {
                return toolError("Missing required argument 'workspace_path'.")
            }
            let wsURL = expandURL(wsPath)
            let limit = (arguments["limit"] as? Int) ?? 30
            let agentFilter = (arguments["agent"] as? String).flatMap { AgentKind(rawValue: $0.lowercased()) }
            let scanLocal = (arguments["scan_local"] as? Bool) ?? false
            let store = self.traceStore
            let repoPaths = LinkedRepoResolver.allCanonicalRepoPaths(workspaceURL: wsURL)

            if scanLocal {
                _ = store.scanAndIndexLocalSessions(matchingRepos: repoPaths, limit: limit)
            }

            let sessions: [AgentSessionRecord]
            if let sha = arguments["commit_sha"] as? String, !sha.isEmpty {
                sessions = store.sessions(forCommitSHA: sha, limit: limit)
            } else if let filePath = arguments["file_path"] as? String, !filePath.isEmpty {
                sessions = store.sessions(forFilePath: expandURL(filePath).path, limit: limit)
            } else {
                sessions = store.sessions(matchingRepos: repoPaths, agent: agentFilter, limit: limit)
            }
            return toolJSON([
                "ok": true,
                "count": sessions.count,
                "sessions": sessions.map { $0.toDictionary() }
            ])

        case "topograph_session_detail":
            guard let sessionID = arguments["session_id"] as? String, !sessionID.isEmpty else {
                return toolError("Missing required argument 'session_id'.")
            }
            let offset = (arguments["offset"] as? Int) ?? 0
            let limit = (arguments["limit"] as? Int) ?? 50
            let redact = (arguments["redact"] as? Bool) ?? true
            let store = self.traceStore
            guard let rec = store.session(id: sessionID) else {
                return toolError("Session '\(sessionID)' not found in trace index.")
            }
            var payload = rec.toDictionary()
            if let path = rec.transcriptPath, FileManager.default.fileExists(atPath: path) {
                let page = AgentTranscriptParser.readTurns(
                    from: URL(fileURLWithPath: path),
                    agent: rec.agent,
                    sessionID: rec.sessionID,
                    offset: offset,
                    limit: limit,
                    redact: redact
                )
                payload["transcript"] = page.toDictionary()
            } else {
                payload["transcript"] = ["totalTurns": 0, "offset": offset, "turns": [], "redactionCount": 0]
            }
            return toolJSON(payload)

        case "topograph_open_in_app":
            guard let wsPath = arguments["workspace_path"] as? String, !wsPath.isEmpty else {
                return toolError("Missing required argument 'workspace_path'.")
            }
            let wsURL = expandURL(wsPath)
            let filePath = (arguments["file_path"] as? String).map { resolveRelativeOrAbsolute($0, workspaceURL: wsURL).path }
            let line = arguments["line"] as? Int
            let mode = arguments["mode"] as? String
            let lensID = arguments["lens_id"] as? String
            let sessionID = arguments["session_id"] as? String
            let agent = arguments["agent"] as? String
            let summary = arguments["summary"] as? String

            let event = TopographAgentEvent(
                action: sessionID != nil ? "session" : "open",
                workspacePath: wsURL.path,
                filePath: filePath,
                line: line,
                mode: mode,
                lensID: lensID,
                sessionID: sessionID,
                agent: agent,
                summary: summary
            )
            TopographAppBridge.post(event)
            let deepLink: String?
            if let sessionID {
                deepLink = TopographDeepLink.session(id: sessionID, workspace: wsURL.path).makeURL()?.absoluteString
            } else {
                deepLink = TopographDeepLink.open(path: filePath, workspace: wsURL.path, line: line, mode: mode, lensID: lensID).makeURL()?.absoluteString
            }
            var out: [String: Any] = ["ok": true, "dispatched": true]
            if let deepLink { out["deepLink"] = deepLink }
            return toolJSON(out)

        case "topograph_walkthrough_upsert":
            guard let wsPath = arguments["workspace_path"] as? String,
                  let boardPath = arguments["board_path"] as? String,
                  let content = arguments["content"] as? String else {
                return toolError("Missing required arguments 'workspace_path', 'board_path', or 'content'.")
            }
            let wsURL = expandURL(wsPath)
            let boardURL = resolveRelativeOrAbsolute(boardPath, workspaceURL: wsURL)
            do {
                try FileManager.default.createDirectory(at: boardURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try content.write(to: boardURL, atomically: true, encoding: .utf8)
                let openInApp = (arguments["open_in_app"] as? Bool) ?? true
                if openInApp {
                    TopographAppBridge.post(TopographAgentEvent(
                        action: "open",
                        workspacePath: wsURL.path,
                        filePath: boardURL.path,
                        mode: "board",
                        summary: "Updated walkthrough \(boardURL.lastPathComponent)"
                    ))
                }
                let res = WalkthroughBoardSupport.parseAndResolve(source: content, documentURL: boardURL, workspaceURL: wsURL)
                return toolJSON([
                    "ok": true,
                    "boardPath": boardURL.path,
                    "isWalkthrough": res.isWalkthrough,
                    "codePeekCount": res.codePeeks.count,
                    "evidenceCount": res.evidence.count,
                    "staleCodePeeks": res.codePeeks.filter { $0.freshness == .stale || $0.freshness == .missing }.count
                ])
            } catch {
                return toolError("Failed to write walkthrough board: \(error.localizedDescription)")
            }

        case "topograph_attach_evidence":
            guard let boardPath = arguments["board_path"] as? String,
                  let filePath = arguments["file_path"] as? String else {
                return toolError("Missing required arguments 'board_path' or 'file_path'.")
            }
            do {
                let res = try WalkthroughBoardSupport.attachEvidence(
                    sourceFileURL: expandURL(filePath),
                    toBoardURL: expandURL(boardPath),
                    label: arguments["label"] as? String,
                    note: arguments["note"] as? String,
                    kind: arguments["kind"] as? String
                )
                return toolJSON(res.toDictionary())
            } catch {
                return toolError(error.localizedDescription)
            }

        case "topograph_reviews_list":
            guard let wsPath = arguments["workspace_path"] as? String, !wsPath.isEmpty else {
                return toolError("Missing required argument 'workspace_path'.")
            }
            let wsURL = expandURL(wsPath)
            let store = ReviewAnnotationStore(workspaceURL: wsURL)
            let statusStr = ((arguments["status"] as? String) ?? "open").lowercased()
            let statusFilter: ReviewThreadStatus? = (statusStr == "all") ? nil : ReviewThreadStatus(rawValue: statusStr)
            let includeGhosts = (arguments["include_ghosts"] as? Bool) ?? true
            let fileFilter = arguments["file_path"] as? String
            let threads = store.threads(forFile: fileFilter, status: statusFilter, includeGhosts: includeGhosts)
            return toolJSON([
                "ok": true,
                "count": threads.count,
                "threads": threads.map { $0.toDictionary() }
            ])

        case "topograph_review_add":
            guard let wsPath = arguments["workspace_path"] as? String,
                  let body = arguments["body"] as? String, !body.isEmpty else {
                return toolError("Missing required arguments 'workspace_path' or 'body'.")
            }
            let wsURL = expandURL(wsPath)
            let store = ReviewAnnotationStore(workspaceURL: wsURL)
            let author = (arguments["author"] as? String) ?? "agent"
            let sessionID = arguments["session_id"] as? String
            do {
                if let threadID = arguments["thread_id"] as? String, !threadID.isEmpty {
                    guard let updated = try store.addReply(threadID: threadID, author: author, body: body, sessionID: sessionID) else {
                        return toolError("Thread '\(threadID)' not found.")
                    }
                    TopographAppBridge.post(TopographAgentEvent(action: "refresh", workspacePath: wsURL.path, filePath: wsURL.appendingPathComponent(updated.filePath).path, summary: "New reply on review thread"))
                    return toolJSON(["ok": true, "thread": updated.toDictionary()])
                }

                guard let filePath = arguments["file_path"] as? String, !filePath.isEmpty else {
                    return toolError("Missing required argument 'file_path' when creating a new review thread.")
                }
                let kindRaw = (arguments["target_kind"] as? String) ?? ReviewTargetKind.file.rawValue
                let targetKind = ReviewTargetKind(rawValue: kindRaw) ?? .file
                let anchor = (arguments["target_anchor"] as? String) ?? ""
                let isGhost = (arguments["is_ghost"] as? Bool) ?? false
                let thread = try store.addThread(
                    filePath: filePath,
                    targetKind: targetKind,
                    targetAnchor: anchor,
                    body: body,
                    author: author,
                    title: arguments["title"] as? String,
                    isGhost: isGhost,
                    sessionID: sessionID
                )
                TopographAppBridge.post(TopographAgentEvent(action: "refresh", workspacePath: wsURL.path, filePath: wsURL.appendingPathComponent(thread.filePath).path, summary: isGhost ? "New ghost suggestion" : "New review comment"))
                return toolJSON(["ok": true, "thread": thread.toDictionary()])
            } catch {
                return toolError(error.localizedDescription)
            }

        case "topograph_review_resolve":
            guard let wsPath = arguments["workspace_path"] as? String,
                  let threadID = arguments["thread_id"] as? String else {
                return toolError("Missing required arguments 'workspace_path' or 'thread_id'.")
            }
            let wsURL = expandURL(wsPath)
            let store = ReviewAnnotationStore(workspaceURL: wsURL)
            do {
                guard let updated = try store.resolveThread(
                    threadID: threadID,
                    resolutionNote: arguments["resolution_note"] as? String,
                    commitSHA: arguments["commit_sha"] as? String,
                    sessionID: arguments["session_id"] as? String
                ) else {
                    return toolError("Thread '\(threadID)' not found.")
                }
                TopographAppBridge.post(TopographAgentEvent(action: "refresh", workspacePath: wsURL.path, filePath: wsURL.appendingPathComponent(updated.filePath).path, summary: "Resolved review thread"))
                return toolJSON(["ok": true, "thread": updated.toDictionary()])
            } catch {
                return toolError(error.localizedDescription)
            }

        case "topograph_lens_upsert":
            guard let wsPath = arguments["workspace_path"] as? String,
                  let diagPath = arguments["diagram_path"] as? String,
                  let rawLenses = arguments["lenses"] as? [[String: Any]] else {
                return toolError("Missing required arguments 'workspace_path', 'diagram_path', or 'lenses'.")
            }
            let wsURL = expandURL(wsPath)
            let diagURL = resolveRelativeOrAbsolute(diagPath, workspaceURL: wsURL)
            let config = TopographLintConfig.load(workspaceURL: wsURL).config

            var warnings: [String] = []
            var lenses: [DiagramLens] = []
            for rawLens in rawLenses {
                let id = (rawLens["id"] as? String) ?? UUID().uuidString
                let title = (rawLens["title"] as? String) ?? id
                let desc = rawLens["description"] as? String
                var steps: [DiagramLensStep] = []
                if let rawSteps = rawLens["steps"] as? [[String: Any]] {
                    for s in rawSteps {
                        let sIdx = (s["stepIndex"] as? Int) ?? steps.count
                        let sLabel = (s["label"] as? String) ?? "Step \(sIdx + 1)"
                        var targets: [LensCodeTarget] = []
                        if let rawTargets = s["codeTargets"] as? [[String: Any]] {
                            for t in rawTargets {
                                guard let fp = t["filePath"] as? String, !fp.isEmpty else { continue }
                                let alias = t["repoAlias"] as? String
                                if LinkedRepoResolver.resolveFile(spec: fp, explicitRepoAlias: alias, workspaceURL: wsURL, config: config)?.exists != true {
                                    warnings.append("Unresolved code target: \(alias.map { "\($0):" } ?? "")\(fp)")
                                }
                                targets.append(LensCodeTarget(
                                    repoAlias: alias,
                                    filePath: fp,
                                    symbol: t["symbol"] as? String,
                                    startLine: t["startLine"] as? Int,
                                    endLine: t["endLine"] as? Int,
                                    note: t["note"] as? String
                                ))
                            }
                        }
                        steps.append(DiagramLensStep(
                            stepIndex: sIdx,
                            label: sLabel,
                            diagramAnchor: s["diagramAnchor"] as? String,
                            sourceLine: s["sourceLine"] as? Int,
                            bpmnElementID: s["bpmnElementID"] as? String ?? s["bpmnElementId"] as? String,
                            codeTargets: targets
                        ))
                    }
                }
                lenses.append(DiagramLens(id: id, title: title, description: desc, steps: steps))
            }

            let manifest = DiagramLensManifest(diagramPath: diagURL.lastPathComponent, lenses: lenses)
            do {
                try DiagramLensStore.save(manifest, for: diagURL)
                let sidecar = DiagramLensStore.sidecarURL(for: diagURL)
                TopographAppBridge.post(TopographAgentEvent(
                    action: "refresh",
                    workspacePath: wsURL.path,
                    filePath: diagURL.path,
                    summary: "Updated \(lenses.count) diagram lens(es)"
                ))
                return toolJSON([
                    "ok": true,
                    "sidecarPath": sidecar.path,
                    "lensCount": lenses.count,
                    "warnings": warnings
                ])
            } catch {
                return toolError("Failed to save lens sidecar: \(error.localizedDescription)")
            }

        case "topograph_branch_list":
            guard let wsPath = arguments["workspace_path"] as? String, !wsPath.isEmpty else {
                return toolError("Missing required argument 'workspace_path'.")
            }
            let wsURL = expandURL(wsPath)
            let branches = GitService.listBranches(repoRootURL: wsURL, baseBranch: arguments["base_branch"] as? String)
            return toolJSON(["ok": true, "count": branches.count, "branches": branches.map { $0.toDictionary() }])

        case "topograph_project_blueprint":
            let wsURL = (arguments["workspace_path"] as? String).flatMap { $0.isEmpty ? nil : expandURL($0) }
            let cfg = wsURL.map { TopographLintConfig.load(workspaceURL: $0).config }
            let projectName = (arguments["project_name"] as? String).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
                ?? wsURL?.lastPathComponent
                ?? "Topograph Workspace"
            let prefix = (arguments["issue_prefix"] as? String) ?? "MAD"
            let base = (arguments["base_branch"] as? String) ?? cfg?.defaultBaseBranch ?? "main"
            let format = ((arguments["format"] as? String) ?? "json").lowercased()
            let readmeExists = wsURL.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent("README.md").path) }
            if format == "markdown" {
                let md = WorkspaceProjectBlueprint.canonicalBlueprintMarkdown(
                    projectName: projectName,
                    issueIDPrefix: prefix,
                    baseBranch: base,
                    linkedRepos: cfg?.linkedRepos ?? [:]
                )
                return toolText(md)
            }
            var payload = WorkspaceProjectBlueprint.canonicalBlueprintDictionary(
                projectName: projectName,
                issueIDPrefix: prefix,
                baseBranch: base,
                linkedRepos: cfg?.linkedRepos ?? [:],
                workspacePath: wsURL?.path,
                readmeExists: readmeExists
            )
            if let wsURL {
                payload["readmePath"] = wsURL.appendingPathComponent("README.md").path
            }
            return toolJSON(payload)

        case "topograph_project_init":
            guard let parentDir = arguments["parent_dir"] as? String, !parentDir.isEmpty else {
                return toolError("Missing required argument 'parent_dir'.")
            }
            let parentURL = expandURL(parentDir)
            let defaults = WorkspaceProjectBlueprint.randomDefaults(parentDirectoryURL: parentURL)
            let rawName = (arguments["project_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let projectName = (rawName?.isEmpty == false) ? rawName! : defaults.projectName
            let rawFolder = (arguments["folder_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let folderName = (rawFolder?.isEmpty == false) ? rawFolder! : WorkspaceProjectBlueprint.slugifyFolderName(projectName)
            let prefix = (arguments["issue_prefix"] as? String) ?? defaults.issueIDPrefix
            let base = (arguments["base_branch"] as? String) ?? "main"
            let goal = (arguments["goal"] as? String) ?? ""
            let modules = (arguments["modules"] as? [String]) ?? []
            let linkedRepos = (arguments["linked_repos"] as? [String: String]) ?? [:]
            let opts = WorkspaceProjectOptions(
                projectName: projectName,
                folderName: folderName,
                parentDirectoryURL: parentURL,
                issueIDPrefix: prefix,
                defaultBaseBranch: base,
                projectGoal: goal,
                initialModules: modules,
                linkedRepos: linkedRepos
            )
            do {
                let result = try WorkspaceProjectScaffolder.createProject(opts)
                let openInApp = (arguments["open_in_app"] as? Bool) ?? true
                if openInApp {
                    TopographAppBridge.post(TopographAgentEvent(
                        action: "open",
                        workspacePath: result.projectURL.path,
                        filePath: result.readmeURL.path,
                        summary: "Initialized project \(projectName)"
                    ))
                }
                var out = result.toDictionary()
                out["ok"] = true
                return toolJSON(out)
            } catch {
                return toolError(error.localizedDescription)
            }

        case "topograph_branch_create":
            guard let wsPath = arguments["workspace_path"] as? String,
                  let issueID = (arguments["issue_id"] as? String) ?? (arguments["epic_key"] as? String),
                  let summary = arguments["summary"] as? String else {
                return toolError("Missing required arguments 'workspace_path', 'issue_id', or 'summary'.")
            }
            let wsURL = expandURL(wsPath)
            do {
                let created = try GitService.createFeatureBranch(
                    issueID: issueID,
                    summary: summary,
                    baseBranch: arguments["base_branch"] as? String,
                    checkout: (arguments["checkout"] as? Bool) ?? true,
                    repoRootURL: wsURL
                )
                TopographAppBridge.post(TopographAgentEvent(action: "refresh", workspacePath: wsURL.path, summary: "Created branch \(created.displayTitle)"))
                return toolJSON(["ok": true, "branch": created.toDictionary()])
            } catch {
                return toolError(error.localizedDescription)
            }

        case "topograph_branch_switch":
            guard let wsPath = arguments["workspace_path"] as? String,
                  let branch = arguments["branch"] as? String else {
                return toolError("Missing required arguments 'workspace_path' or 'branch'.")
            }
            let wsURL = expandURL(wsPath)
            let res = GitService.checkoutBranch(branch, createNew: false, repoRootURL: wsURL)
            if !res.succeeded { return toolError(res.displayMessage) }
            TopographAppBridge.post(TopographAgentEvent(action: "refresh", workspacePath: wsURL.path, summary: "Switched to branch \(branch)"))
            return toolJSON(["ok": true, "branch": branch])

        case "topograph_branch_merge":
            guard let wsPath = arguments["workspace_path"] as? String,
                  let source = arguments["source_branch"] as? String else {
                return toolError("Missing required arguments 'workspace_path' or 'source_branch'.")
            }
            let wsURL = expandURL(wsPath)
            let res = GitService.mergeBranch(
                sourceBranch: source,
                into: arguments["target_branch"] as? String,
                squash: (arguments["squash"] as? Bool) ?? false,
                deleteSource: (arguments["delete_source"] as? Bool) ?? false,
                commitMessage: arguments["commit_message"] as? String,
                repoRootURL: wsURL
            )
            if !res.succeeded { return toolError(res.displayMessage) }
            TopographAppBridge.post(TopographAgentEvent(action: "refresh", workspacePath: wsURL.path, summary: "Merged \(source)"))
            return toolJSON(["ok": true, "merged": source, "output": res.displayMessage])

        case "topograph_branch_diff":
            guard let wsPath = arguments["workspace_path"] as? String, !wsPath.isEmpty else {
                return toolError("Missing required argument 'workspace_path'.")
            }
            let wsURL = expandURL(wsPath)
            let base = GitService.detectBaseBranch(repoRootURL: wsURL, preferred: arguments["base_branch"] as? String)
            if let fp = arguments["file_path"] as? String, !fp.isEmpty {
                let fileURL = resolveRelativeOrAbsolute(fp, workspaceURL: wsURL)
                let rel = GitService.relativePath(for: fileURL, repoRootURL: wsURL) ?? fp
                let baseSrc = GitService.fileContentAtRevision(revision: base, relativePath: rel, repoRootURL: wsURL) ?? ""
                let curSrc = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
                let mode = BPMNSupport.detectMode(for: fileURL, content: curSrc)
                let diff = TopographDiffRunner.diffSources(baseSource: baseSrc, targetSource: curSrc, baseLabel: "\(rel) (\(base))", targetLabel: "\(rel) (HEAD)", mode: mode)
                return toolJSON(diff.toDictionary())
            }
            let changed = GitService.changedFilesAgainstBase(baseBranch: base, repoRootURL: wsURL)
            return toolJSON([
                "ok": true,
                "baseBranch": base,
                "count": changed.count,
                "files": changed.map { ["path": $0.relativePath, "status": $0.status.rawValue] }
            ])

        case "topograph_code_diff":
            guard let wsPath = arguments["workspace_path"] as? String, !wsPath.isEmpty else {
                return toolError("Missing required argument 'workspace_path'.")
            }
            let wsURL = expandURL(wsPath)
            let repoAlias = arguments["repo_alias"] as? String
            let scope: CodeDiffScope
            if let sha = arguments["commit_sha"] as? String, !sha.isEmpty {
                scope = .commit(sha: sha)
            } else if let base = arguments["ref_base"] as? String, let head = arguments["ref_head"] as? String {
                scope = .range(baseRef: base, headRef: head)
            } else if (arguments["staged"] as? Bool) == true {
                scope = .staged
            } else {
                scope = .workingTree
            }

            var manifest: DiagramLensManifest?
            if let diagPath = arguments["diagram_path"] as? String, !diagPath.isEmpty {
                let diagURL = resolveRelativeOrAbsolute(diagPath, workspaceURL: wsURL)
                manifest = DiagramLensStore.load(for: diagURL)
            }
            let result = CodeDiffLensEngine.loadDiff(
                workspaceURL: wsURL,
                repoAlias: repoAlias,
                scope: scope,
                manifest: manifest,
                lensID: arguments["lens_id"] as? String
            )
            return toolJSON(result.toDictionary())

        default:
            return nil
        }
    }

    private func resolveRelativeOrAbsolute(_ path: String, workspaceURL: URL) -> URL {
        let expanded = (path as NSString).expandingTildeInPath
        if expanded.hasPrefix("/") {
            return URL(fileURLWithPath: expanded).standardizedFileURL
        }
        return workspaceURL.appendingPathComponent(expanded).standardizedFileURL
    }
}
