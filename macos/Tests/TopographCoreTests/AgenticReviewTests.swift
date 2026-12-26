import Foundation
import TopographCore

extension TestRunner {
    static func testPhase1AgentSetupDoctorHooksAndDeepLinks() async throws {
        print("Running testPhase1AgentSetupDoctorHooksAndDeepLinks...")
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("TopographPhase1-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }

        let wsURL = root.appendingPathComponent("diagrams-ws", isDirectory: true)
        let svcURL = root.appendingPathComponent("backend-svc", isDirectory: true)
        let fakeHome = root.appendingPathComponent("home", isDirectory: true)
        try fm.createDirectory(at: wsURL, withIntermediateDirectories: true)
        try fm.createDirectory(at: svcURL, withIntermediateDirectories: true)
        try fm.createDirectory(at: fakeHome, withIntermediateDirectories: true)

        // 1. linkedRepos config decoding + traversal containment
        let cfgJSON = """
        {
          "enabled": true,
          "linkedRepos": {
            "backend": "../backend-svc"
          }
        }
        """
        try cfgJSON.write(to: wsURL.appendingPathComponent(".topograph.json"), atomically: true, encoding: .utf8)
        let targetCode = svcURL.appendingPathComponent("src/Payment.swift")
        try fm.createDirectory(at: targetCode.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "func charge() {}\n".write(to: targetCode, atomically: true, encoding: .utf8)

        let cfg = TopographLintConfig.load(workspaceURL: wsURL).config
        try assertEqual(cfg.linkedRepos["backend"], "../backend-svc", "linkedRepos must decode from .topograph.json")
        let resolved = LinkedRepoResolver.resolveFile(spec: "backend:src/Payment.swift", workspaceURL: wsURL, config: cfg)
        try assertTrue(resolved?.exists == true, "Linked repo file must resolve cleanly")
        let traversal = LinkedRepoResolver.resolveFile(spec: "backend:../../etc/passwd", workspaceURL: wsURL, config: cfg)
        try assertTrue(traversal == nil, "Path traversal outside linked repo must be rejected")

        // 2. Agent setup preserves existing configs and symlinks, and dry-run makes zero edits
        let agyConfigDir = fakeHome.appendingPathComponent(".gemini/config", isDirectory: true)
        try fm.createDirectory(at: agyConfigDir.appendingPathComponent("skills/topograph-walkthrough"), withIntermediateDirectories: true)
        let existingMCP: [String: Any] = ["mcpServers": ["custom": ["command": "/bin/echo", "args": []]]]
        try JSONSerialization.data(withJSONObject: existingMCP, options: [.prettyPrinted]).write(to: agyConfigDir.appendingPathComponent("mcp_config.json"))

        // Create a symlinked SKILL.md to verify preservation
        let extSkill = root.appendingPathComponent("external-skill.md")
        try "MY CUSTOM SKILL".write(to: extSkill, atomically: true, encoding: .utf8)
        let symlinkSkill = agyConfigDir.appendingPathComponent("skills/topograph-walkthrough/SKILL.md")
        try fm.createSymbolicLink(at: symlinkSkill, withDestinationURL: extSkill)

        let dryReport = AgentIntegrationManager.setup(options: AgentSetupOptions(
            target: .all,
            dryRun: true,
            homeDirectory: fakeHome,
            topographBinaryPath: "/opt/homebrew/bin/topograph"
        ))
        try assertTrue(dryReport.dryRun, "Dry run flag must be true")
        try assertTrue(!fm.fileExists(atPath: fakeHome.appendingPathComponent(".claude.json").path), "Dry run must not create ~/.claude.json")

        let applyReport = AgentIntegrationManager.setup(options: AgentSetupOptions(
            target: .all,
            dryRun: false,
            homeDirectory: fakeHome,
            topographBinaryPath: "/bin/echo"
        ))
        let agySkillAction = applyReport.actions.first { $0.agent == "antigravity" && $0.component == "skill" }
        try assertEqual(agySkillAction?.action, "preserved_symlink", "Symlinked skill must be preserved")
        let symContent = try String(contentsOf: extSkill, encoding: .utf8)
        try assertEqual(symContent, "MY CUSTOM SKILL", "Symlink target must remain untouched")

        let mergedMCPData = try Data(contentsOf: agyConfigDir.appendingPathComponent("mcp_config.json"))
        let mergedMCP = try JSONSerialization.jsonObject(with: mergedMCPData) as? [String: Any]
        let servers = mergedMCP?["mcpServers"] as? [String: Any]
        try assertTrue(servers?["custom"] != nil && servers?["topograph"] != nil, "Existing MCP server must be preserved alongside topograph")

        // Second setup run must be idempotent
        let secondRun = AgentIntegrationManager.setup(options: AgentSetupOptions(
            target: .all,
            dryRun: false,
            homeDirectory: fakeHome,
            topographBinaryPath: "/bin/echo"
        ))
        let nonIdempotent = secondRun.actions.filter { $0.action != "unchanged" && $0.action != "preserved_symlink" }
        try assertTrue(nonIdempotent.isEmpty, "Second setup must be idempotent, got: \(nonIdempotent.map { "\($0.agent)/\($0.component)=\($0.action)" }.joined(separator: ", "))")

        let doc = AgentIntegrationManager.doctor(homeDirectory: fakeHome, topographBinaryPath: "/bin/echo")
        try assertTrue(doc.checks.contains { $0.scope == "antigravity" && $0.component == "mcp" && $0.status == .ok }, "Doctor must report antigravity MCP ok")
        try assertTrue(doc.checks.contains { $0.scope == "claude" && $0.component == "hooks" && $0.status == .ok }, "Doctor must report claude hooks ok")

        // 3. Uninstall removes only topograph entries
        _ = AgentIntegrationManager.uninstall(target: .all, homeDirectory: fakeHome, dryRun: false)
        let afterMCPData = try Data(contentsOf: agyConfigDir.appendingPathComponent("mcp_config.json"))
        let afterMCP = try JSONSerialization.jsonObject(with: afterMCPData) as? [String: Any]
        let afterServers = afterMCP?["mcpServers"] as? [String: Any]
        try assertTrue(afterServers?["custom"] != nil && afterServers?["topograph"] == nil, "Uninstall must keep custom MCP server")
        try assertTrue(fm.fileExists(atPath: extSkill.path), "Uninstall must preserve symlink target")

        // 4. Fail-open hook contract (Antigravity + Claude + malformed stdin)
        let traceDB = root.appendingPathComponent("traces.db")
        let store = AgentTraceStore(databaseURL: traceDB)
        let agyPayload = """
        {"conversationId":"conv-agy-1","workspacePaths":["\(wsURL.path)"],"lastUserInput":"Design auth flow","hookEventName":"PostToolUse","cwd":"\(wsURL.path)","toolCall":{"name":"write_file","args":{"Path":"\(wsURL.appendingPathComponent("auth.puml").path)"}}}
        """
        let rc1 = TopographCLI.executeHookFailOpen(agent: .antigravity, stdinData: agyPayload.data(using: .utf8), store: store, homeDirectory: fakeHome, postNotification: false)
        try assertEqual(rc1, 0, "Antigravity hook must exit 0")

        let claudePayload = """
        {"session_id":"sess-claude-1","cwd":"\(svcURL.path)","hook_event_name":"PostToolUse","tool_input":{"file_path":"\(targetCode.path)"}}
        """
        let rc2 = TopographCLI.executeHookFailOpen(agent: .claude, stdinData: claudePayload.data(using: .utf8), store: store, homeDirectory: fakeHome, postNotification: false)
        try assertEqual(rc2, 0, "Claude hook must exit 0")

        let rcBad = TopographCLI.executeHookFailOpen(agent: .antigravity, stdinData: "not json {{{".data(using: .utf8), store: store, homeDirectory: fakeHome, postNotification: false)
        try assertEqual(rcBad, 0, "Malformed hook input must fail open with exit 0")
        try assertEqual(store.sessionCount(), 2, "Both valid hook payloads must be indexed")

        // 5. Deep-link round-trip
        let link = TopographDeepLink.open(path: "/tmp/a.md", workspace: "/tmp/ws", line: 12, mode: "board", lensID: "auth")
        let url = link.makeURL()!
        let parsed = TopographDeepLink.parse(url)
        try assertEqual(parsed, link, "Deep link must round-trip cleanly")
        print("  PASS testPhase1AgentSetupDoctorHooksAndDeepLinks")
    }

    static func testPhase2RedactorTranscriptParserAndTraceStore() throws {
        print("Running testPhase2RedactorTranscriptParserAndTraceStore...")
        let raw = """
        OPENAI=sk-1234567890abcdefghijklmnop
        ANTHROPIC=sk-ant-api03-1234567890abcdef
        Authorization: Bearer my_secret_token_999999
        DB=postgres://admin:supersecretpw@localhost:5432/app
        """
        let res = SecretRedactor.redact(raw)
        try assertTrue(res.redactionCount >= 4, "SecretRedactor must catch all 4 secret types, got \(res.redactionCount)")
        try assertTrue(!res.redacted.contains("supersecretpw"), "Postgres password must be redacted")
        try assertTrue(!res.redacted.contains("my_secret_token_999999"), "Bearer token must be redacted")
        try assertTrue(!res.redacted.contains("sk-ant-api03-"), "Anthropic key must be redacted")

        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("TopographPhase2-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)

        let agyLog = root.appendingPathComponent("agy.jsonl")
        try """
        {"role":"user","text":"Add token sk-1234567890abcdefghij"}
        {"role":"assistant","text":"Done!"}
        """.write(to: agyLog, atomically: true, encoding: .utf8)

        let page = AgentTranscriptParser.readTurns(from: agyLog, agent: .antigravity, sessionID: "s1", redact: true)
        try assertEqual(page.totalTurns, 2, "Must parse 2 Antigravity turns")
        try assertTrue(!page.turns[0].text.contains("sk-1234567890"), "Transcript parser must redact secrets")

        let claudeLog = root.appendingPathComponent("claude.jsonl")
        try """
        {"type":"user","sessionId":"c1","cwd":"/tmp/repo","message":{"role":"user","content":"Review ER schema"}}
        {"type":"assistant","sessionId":"c1","cwd":"/tmp/repo","message":{"role":"assistant","content":[{"type":"text","text":"Checking"},{"type":"tool_use","name":"Read","input":{"file_path":"schema.sql"}}]}}
        """.write(to: claudeLog, atomically: true, encoding: .utf8)

        let cPage = AgentTranscriptParser.readTurns(from: claudeLog, agent: .claude, sessionID: "c1", redact: true)
        try assertEqual(cPage.totalTurns, 3, "Claude line with text + tool_use must normalize cleanly")

        let store = AgentTraceStore(databaseURL: root.appendingPathComponent("traces.db"))
        var rec = AgentSessionRecord(sessionID: "c1", agent: .claude, title: "Review ER", cwd: "/tmp/repo", transcriptPath: claudeLog.path)
        rec.commits.append(AgentSessionCommit(sessionID: "c1", repoPath: "/tmp/repo", commitSHA: "abcdef1234567890", commitSubject: "feat: schema"))
        rec.files.append(AgentSessionFile(sessionID: "c1", repoPath: "/tmp/repo", relativePath: "schema.sql", canonicalPath: "/tmp/repo/schema.sql"))
        store.upsertSession(rec)

        let byCommit = store.sessions(forCommitSHA: "abcdef1")
        try assertEqual(byCommit.count, 1, "Must find session by commit SHA prefix")
        let bundle = store.exportRedactedBundle(sessionID: "c1")
        try assertTrue(bundle != nil && (bundle?["redacted"] as? Bool) == true, "Redacted bundle export must succeed")
        print("  PASS testPhase2RedactorTranscriptParserAndTraceStore")
    }

    static func testPhase3WalkthroughBoardsEvidenceAndReviews() throws {
        print("Running testPhase3WalkthroughBoardsEvidenceAndReviews...")
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("TopographPhase3-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)

        let codeFile = root.appendingPathComponent("service.swift")
        try "line1\nfunc processPayment() {\n  return\n}\n".write(to: codeFile, atomically: true, encoding: .utf8)

        let boardURL = root.appendingPathComponent("review-board.md")
        let boardContent = """
        ---
        type: walkthrough
        title: Payment Walkthrough
        pages:
          - review-board.md|Overview
        ---

        # Payment Review

        ```code_peek
        path: service.swift
        lines: 2-4
        symbol: processPayment
        caption: Entry point
        ```

        ```go_deeper
        [{"title": "Diff Lens", "path": "auth.puml", "lens": "payment"}]
        ```
        """
        try boardContent.write(to: boardURL, atomically: true, encoding: .utf8)

        let res = WalkthroughBoardSupport.parseAndResolve(source: boardContent, documentURL: boardURL, workspaceURL: root)
        try assertTrue(res.isWalkthrough, "Must detect walkthrough board")
        try assertEqual(res.codePeeks.count, 1, "Must parse 1 code_peek block")
        try assertEqual(res.codePeeks[0].freshness, .fresh, "Matching symbol must be fresh")
        try assertEqual(res.goDeeper.count, 1, "Must parse go_deeper block")

        let evFile = root.appendingPathComponent("capture.log")
        try "HTTP 200 OK".write(to: evFile, atomically: true, encoding: .utf8)
        let attached = try WalkthroughBoardSupport.attachEvidence(sourceFileURL: evFile, toBoardURL: boardURL, label: "API Log", note: "Verified")
        try assertTrue(fm.fileExists(atPath: attached.attachedPath), "Evidence must be copied into .topograph-attachments")
        let updatedBoard = try String(contentsOf: boardURL, encoding: .utf8)
        try assertTrue(updatedBoard.contains("```evidence"), "Evidence block must be appended to board")

        let revStore = ReviewAnnotationStore(workspaceURL: root)
        let ghost = try revStore.addThread(filePath: "review-board.md", targetKind: .codePeek, targetAnchor: "service.swift:2-4", body: "Check timeout?", author: "agent", isGhost: true)
        try assertEqual(revStore.threads(status: .open).count, 1, "Ghost thread should appear as open")
        let accepted = try revStore.acceptGhost(threadID: ghost.id)
        try assertEqual(accepted?.isGhostSuggestion, false, "Accepted ghost must become regular thread")
        let replied = try revStore.addReply(threadID: ghost.id, author: "reviewer", body: "Added 5s timeout")
        try assertEqual(replied?.messages.count, 2, "Reply must append message")
        let resolved = try revStore.resolveThread(threadID: ghost.id, resolutionNote: "Done", commitSHA: "abc1234")
        try assertEqual(resolved?.status, .resolved, "Resolved thread must update status")
        print("  PASS testPhase3WalkthroughBoardsEvidenceAndReviews")
    }

    static func testPhase4CodeDiffLensesStepExtractorAndNewMCPTools() async throws {
        print("Running testPhase4CodeDiffLensesStepExtractorAndNewMCPTools...")
        let puml = """
        @startuml
        Alice -> Bob : Request Token
        Bob --> Alice : Token Issued
        @enduml
        """
        let pSteps = DiagramStepExtractor.extract(source: puml, mode: .plantUML)
        try assertEqual(pSteps.count, 2, "Must extract 2 PlantUML sequence steps")
        try assertEqual(pSteps[0].sourceLine, 2, "First step line must match")

        let bpmn = """
        <bpmn:definitions xmlns:bpmn="http://www.omg.org/spec/BPMN/20100524/MODEL">
          <bpmn:process id="p1">
            <bpmn:startEvent id="start" name="Start"/>
            <bpmn:serviceTask id="task1" name="Charge Card"/>
            <bpmn:endEvent id="end" name="Done"/>
            <bpmn:sequenceFlow id="f1" sourceRef="start" targetRef="task1"/>
            <bpmn:sequenceFlow id="f2" sourceRef="task1" targetRef="end"/>
          </bpmn:process>
        </bpmn:definitions>
        """
        let bSteps = DiagramStepExtractor.extract(source: bpmn, mode: .bpmn)
        try assertEqual(bSteps.count, 3, "Must extract 3 ordered BPMN steps")
        try assertEqual(bSteps[1].elementID, "task1", "Second BPMN step must follow sequenceFlow")

        // Real temp Git repo for code diff + lens filtering
        let fm = FileManager.default
        let repo = fm.temporaryDirectory.appendingPathComponent("TopographPhase4-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: repo) }
        try fm.createDirectory(at: repo, withIntermediateDirectories: true)

        _ = GitService.runGit(arguments: ["init"], in: repo)
        _ = GitService.runGit(arguments: ["config", "user.email", "test@example.com"], in: repo)
        _ = GitService.runGit(arguments: ["config", "user.name", "Test"], in: repo)
        try "func charge() { return 1 }\n".write(to: repo.appendingPathComponent("pay.swift"), atomically: true, encoding: .utf8)
        try "func log() { return }\n".write(to: repo.appendingPathComponent("other.swift"), atomically: true, encoding: .utf8)
        _ = GitService.runGit(arguments: ["add", "."], in: repo)
        _ = GitService.runGit(arguments: ["commit", "-m", "init"], in: repo)

        try "func charge() { return 2 }\n".write(to: repo.appendingPathComponent("pay.swift"), atomically: true, encoding: .utf8)
        try "func log() { return 9 }\n".write(to: repo.appendingPathComponent("other.swift"), atomically: true, encoding: .utf8)

        let diagURL = repo.appendingPathComponent("flow.puml")
        try puml.write(to: diagURL, atomically: true, encoding: .utf8)
        let manifest = DiagramLensManifest(diagramPath: "flow.puml", lenses: [
            DiagramLens(id: "payment", title: "Payment", steps: [
                DiagramLensStep(stepIndex: 0, label: "Charge", sourceLine: 2, codeTargets: [
                    LensCodeTarget(filePath: "pay.swift")
                ])
            ])
        ])
        try DiagramLensStore.save(manifest, for: diagURL)

        let diffRes = CodeDiffLensEngine.loadDiff(workspaceURL: repo, manifest: manifest, lensID: "payment")
        try assertEqual(diffRes.files.count, 1, "Lens must filter diff to pay.swift only")
        try assertEqual(diffRes.files[0].relativePath, "pay.swift", "Filtered file must be pay.swift")
        try assertEqual(diffRes.uncategorizedPaths, ["other.swift"], "Unclaimed file must appear in uncategorized")

        // Verify all 26 MCP tools are registered and topograph_promote_sandbox is removed
        let tools = TopographMCPServer.toolDefinitions()
        let toolNames = Set(tools.compactMap { $0["name"] as? String })
        try assertEqual(tools.count, 26, "MCP server must expose all 26 tools, got \(tools.count)")
        try assertTrue(!toolNames.contains("topograph_promote_sandbox"), "topograph_promote_sandbox must be removed")
        try assertTrue(toolNames.contains("topograph_branch_create") && toolNames.contains("topograph_branch_merge"), "Branch MCP tools must be exposed")
        try assertTrue(toolNames.contains("topograph_project_blueprint") && toolNames.contains("topograph_project_init"), "Project blueprint/init MCP tools must be exposed")

        // Seed an isolated AgentTraceStore + transcript for MCP session tool tests
        let tempTraceStore = AgentTraceStore(databaseURL: repo.appendingPathComponent("mcp-traces.db"))
        let tempTranscript = repo.appendingPathComponent("sess.jsonl")
        try """
        {"role":"user","text":"Explain payment retry with sk-1234567890abcdefghij"}
        {"role":"assistant","text":"Retries use exponential backoff."}
        """.write(to: tempTranscript, atomically: true, encoding: .utf8)
        tempTraceStore.upsertSession(AgentSessionRecord(
            sessionID: "mcp-sess-1",
            agent: .antigravity,
            title: "Payment retry design",
            cwd: repo.path,
            workspacePaths: [repo.path],
            transcriptPath: tempTranscript.path
        ))

        let server = TopographMCPServer(traceStore: tempTraceStore)
        func callMCP(id: Int, name: String, args: [String: Any]) async throws -> String {
            let req = try JSONSerialization.data(withJSONObject: [
                "jsonrpc": "2.0",
                "id": id,
                "method": "tools/call",
                "params": ["name": name, "arguments": args]
            ])
            let resp = await server.handleJSONLine(req)
            return String(data: resp ?? Data(), encoding: .utf8) ?? ""
        }

        // 1. topograph_sessions_list
        let sList = try await callMCP(id: 1, name: "topograph_sessions_list", args: ["workspace_path": repo.path])
        try assertTrue(sList.contains("mcp-sess-1"), "topograph_sessions_list must return seeded session")

        // 2. topograph_session_detail (verifies secret redaction)
        let sDet = try await callMCP(id: 2, name: "topograph_session_detail", args: ["session_id": "mcp-sess-1"])
        try assertTrue(sDet.contains("exponential backoff") && !sDet.contains("sk-1234567890"), "topograph_session_detail must return redacted turns")

        // 3. topograph_open_in_app
        let openResp = try await callMCP(id: 3, name: "topograph_open_in_app", args: ["workspace_path": repo.path, "file_path": "flow.puml", "line": 2, "mode": "lens", "lens_id": "payment"])
        let openEnv = try JSONSerialization.jsonObject(with: Data(openResp.utf8)) as? [String: Any]
        let openText = ((openEnv?["result"] as? [String: Any])?["content"] as? [[String: Any]])?.first?["text"] as? String ?? ""
        try assertTrue(openText.contains("topograph://open"), "topograph_open_in_app must return deep link, got: \(openText)")

        // 4. topograph_walkthrough_upsert
        let wtContent = """
        ---
        type: walkthrough
        title: MCP Walkthrough
        ---
        # Overview
        ```code_peek
        path: pay.swift
        lines: 1-1
        ```
        """
        let wtResp = try await callMCP(id: 4, name: "topograph_walkthrough_upsert", args: ["workspace_path": repo.path, "board_path": "mcp-board.md", "content": wtContent, "open_in_app": false])
        try assertTrue(wtResp.contains("codePeekCount"), "topograph_walkthrough_upsert must resolve code_peek blocks")

        // 5. topograph_attach_evidence
        let evFile = repo.appendingPathComponent("ev.txt")
        try "ok".write(to: evFile, atomically: true, encoding: .utf8)
        let attResp = try await callMCP(id: 5, name: "topograph_attach_evidence", args: ["board_path": repo.appendingPathComponent("mcp-board.md").path, "file_path": evFile.path, "label": "Check"])
        try assertTrue(attResp.contains(".topograph-attachments"), "topograph_attach_evidence must attach evidence file")

        // 6. topograph_review_add
        let addRevResp = try await callMCP(id: 6, name: "topograph_review_add", args: [
            "workspace_path": repo.path,
            "file_path": "flow.puml",
            "target_kind": "diagram_element",
            "target_anchor": "Alice",
            "body": "Add retry policy"
        ])
        try assertTrue(addRevResp.contains("Add retry policy"), "MCP topograph_review_add must persist and return thread")

        // 7. topograph_reviews_list
        let listRevResp = try await callMCP(id: 7, name: "topograph_reviews_list", args: ["workspace_path": repo.path, "status": "open"])
        try assertTrue(listRevResp.contains("Add retry policy"), "topograph_reviews_list must list open thread")

        // 8. topograph_review_resolve
        let threadID = ReviewAnnotationStore(workspaceURL: repo).loadAll().first?.id ?? ""
        try assertTrue(!threadID.isEmpty, "Created review thread ID must exist")
        let resRevResp = try await callMCP(id: 8, name: "topograph_review_resolve", args: ["workspace_path": repo.path, "thread_id": threadID, "resolution_note": "Added retry"])
        try assertTrue(resRevResp.contains("resolved"), "topograph_review_resolve must resolve thread")

        // 9. topograph_lens_upsert
        let lensResp = try await callMCP(id: 9, name: "topograph_lens_upsert", args: [
            "workspace_path": repo.path,
            "diagram_path": "flow.puml",
            "lenses": [[
                "id": "payment",
                "title": "Payment",
                "steps": [[
                    "stepIndex": 0,
                    "label": "Charge",
                    "sourceLine": 2,
                    "codeTargets": [["filePath": "pay.swift"]]
                ]]
            ]]
        ])
        try assertTrue(lensResp.contains(".topograph-lenses.json"), "topograph_lens_upsert must write sidecar")

        // 10. topograph_code_diff
        let listText = try await callMCP(id: 10, name: "topograph_code_diff", args: [
            "workspace_path": repo.path,
            "diagram_path": "flow.puml",
            "lens_id": "payment"
        ])
        try assertTrue(listText.contains("pay.swift"), "MCP topograph_code_diff must return lens-filtered diff")

        // 11. Branch Naming Rules & Git Branch Lifecycle
        if case .failure(let err) = BranchNamingHelper.validateAndFormat(issueID: "", summary: "OAuth token refresh flow") {
            let msg = err.localizedDescription
            try assertTrue(msg.contains("Issue ID") && msg.contains("MAD-544") && !msg.localizedCaseInsensitiveContains("jira"), "BranchNamingError must use generic Issue ID / MAD-544, got: \(msg)")
        } else {
            throw TestFailure.assertion("Empty Issue ID must be rejected")
        }
        if case .failure = BranchNamingHelper.validateAndFormat(issueID: "MAD-544", summary: "one two three four five six") {
            // expected (>5 words rejected)
        } else {
            throw TestFailure.assertion("Branch summary > 5 words must be rejected")
        }
        if case .success(let f) = BranchNamingHelper.validateAndFormat(issueID: "mad-544", summary: "OAuth token refresh flow") {
            try assertEqual(f.displayTitle, "MAD-544: OAuth token refresh flow", "Display title format mismatch")
            try assertEqual(f.refName, "MAD-544/oauth-token-refresh-flow", "Git ref format mismatch")
        } else {
            throw TestFailure.assertion("Valid issue ID + <=5 words must succeed")
        }

        // Branch MCP create / list / diff / merge
        _ = GitService.runGit(arguments: ["commit", "-am", "pre-branch"], in: repo)
        let bcResp = try await callMCP(id: 11, name: "topograph_branch_create", args: [
            "workspace_path": repo.path,
            "issue_id": "MAD-544",
            "summary": "OAuth token refresh flow"
        ])
        try assertTrue(bcResp.contains("MAD-544: OAuth token refresh flow"), "topograph_branch_create must store display title")
        try "func charge() { return 42 }\n".write(to: repo.appendingPathComponent("pay.swift"), atomically: true, encoding: .utf8)
        _ = GitService.runGit(arguments: ["commit", "-am", "update charge"], in: repo)
        let blResp = try await callMCP(id: 12, name: "topograph_branch_list", args: ["workspace_path": repo.path])
        let blEnv = try JSONSerialization.jsonObject(with: Data(blResp.utf8)) as? [String: Any]
        let blText = ((blEnv?["result"] as? [String: Any])?["content"] as? [[String: Any]])?.first?["text"] as? String ?? ""
        let blPayload = try JSONSerialization.jsonObject(with: Data(blText.utf8)) as? [String: Any]
        let blBranches = (blPayload?["branches"] as? [[String: Any]]) ?? []
        guard let featureBranch = blBranches.first(where: { ($0["name"] as? String) == "MAD-544/oauth-token-refresh-flow" }) else {
            throw TestFailure.assertion("topograph_branch_list must return exact branch name, got: \(blText)")
        }
        try assertEqual(featureBranch["displayTitle"] as? String ?? "", "MAD-544: OAuth token refresh flow", "Feature branch displayTitle must match")
        try assertEqual(featureBranch["issueID"] as? String ?? "", "MAD-544", "Feature branch issueID must match")
        try assertEqual(featureBranch["isCurrent"] as? Bool ?? false, true, "Feature branch must be marked current")
        try assertEqual(featureBranch["aheadOfBase"] as? Int ?? 0, 1, "Feature branch must be 1 commit ahead of base")
        try assertTrue(!((featureBranch["lastCommitShortHash"] as? String) ?? "").isEmpty, "Feature branch must include commit hash")
        let bdResp = try await callMCP(id: 13, name: "topograph_branch_diff", args: ["workspace_path": repo.path])
        try assertTrue(bdResp.contains("pay.swift"), "topograph_branch_diff must show changed file vs main")

        let baseBranch = GitService.detectBaseBranch(repoRootURL: repo)
        let refuseMainDel = GitService.deleteBranch(baseBranch, repoRootURL: repo)
        try assertTrue(!refuseMainDel.succeeded, "Refuse deleting base branch")

        let bmResp = try await callMCP(id: 14, name: "topograph_branch_merge", args: [
            "workspace_path": repo.path,
            "source_branch": "MAD-544/oauth-token-refresh-flow",
            "target_branch": baseBranch,
            "squash": true,
            "delete_source": true
        ])
        try assertTrue(bmResp.contains("MAD-544/oauth-token-refresh-flow"), "topograph_branch_merge must succeed")

        // 12. Transcript XML sanitizer (strips <USER_REQUEST>, <ADDITIONAL_METADATA>, <SKILL>, <USER_SETTINGS_CHANGE>)
        let noisy = """
        <USER_REQUEST>
        Explain payment flow
        </USER_REQUEST>
        <ADDITIONAL_METADATA>
        time: 2026-12-25
        </ADDITIONAL_METADATA>
        <USER_SETTINGS_CHANGE>model changed</USER_SETTINGS_CHANGE>
        """
        let cleaned = AgentTranscriptParser.cleanDisplayText(noisy)
        try assertEqual(cleaned, "Explain payment flow", "cleanDisplayText must strip XML metadata wrappers")

        // 13. BranchChat 1-branch-1-primary-chat SQLite persistence & isolation
        let chat1 = tempTraceStore.primaryOrCreateChat(repoPath: repo.path, branchName: "main", defaultAgent: .antigravity)
        let chat1Again = tempTraceStore.primaryOrCreateChat(repoPath: repo.path, branchName: "main", defaultAgent: .claude)
        try assertEqual(chat1.chatID, chat1Again.chatID, "Same branch must reuse its single primary chat")
        let chat2 = tempTraceStore.primaryOrCreateChat(repoPath: repo.path, branchName: "MAD-544/oauth-token-refresh-flow", defaultAgent: .antigravity)
        try assertTrue(chat1.chatID != chat2.chatID, "Different branches must have distinct primary chats")
        let sec = tempTraceStore.createSecondaryChat(repoPath: repo.path, branchName: "main", agent: .claude, title: "Side thread")
        try assertTrue(tempTraceStore.chats(repoPath: repo.path, branchName: "main").count == 2, "Secondary chat must coexist on branch")
        tempTraceStore.upsertMessage(BranchChatMessage(chatID: sec.chatID, role: "user", text: "Hello"))
        try assertEqual(tempTraceStore.messages(forChatID: sec.chatID).count, 1, "Message must persist in branch_chat_messages")

        // 14. BranchChatEngine NDJSON stream parsing & CLI arg order
        let agyLine = #"{"event":"step_update","step_update":{"conversation_id":"c-99","step_index":1,"state":"ACTIVE","step_type":"agent_response","text_delta":"Hi "}}"#
        let agyEvs = BranchChatEngine.parseStreamJSONLine(agyLine, agent: .antigravity)
        try assertTrue(agyEvs.contains(.sessionIdentified("c-99")) && agyEvs.contains(.textDelta("Hi ")), "Must parse Antigravity stream-json")
        let claudeLine = #"{"type":"assistant","session_id":"s-42","message":{"content":[{"type":"text","text":"Hello"}]}}"#
        let claudeEvs = BranchChatEngine.parseStreamJSONLine(claudeLine, agent: .claude)
        try assertTrue(claudeEvs.contains(.sessionIdentified("s-42")) && claudeEvs.contains(.textDelta("Hello")), "Must parse Claude stream-json")
        let agyArgs = BranchChatEngine.buildCommandArguments(agent: .antigravity, mode: .edit, prompt: "test", externalSessionID: "c-1", linkedRepoPaths: [])
        try assertEqual(Array(agyArgs.suffix(2)), ["-p", "test"], "agy -p must immediately precede prompt")

        // 15. Integrated Workspace Lint rules for Walkthrough & Lens drift
        let staleBoard = repo.appendingPathComponent("stale-wt.md")
        try """
        ---
        type: walkthrough
        ---
        ```code_peek
        path: missing-file.swift
        lines: 1-5
        ```
        ```evidence
        kind: screenshot
        path: missing.png
        ```
        """.write(to: staleBoard, atomically: true, encoding: .utf8)
        let wtIssues = WorkspaceLintEngine.lintFile(url: staleBoard, content: try String(contentsOf: staleBoard, encoding: .utf8), workspaceRoot: repo, config: TopographLintConfig())
        try assertTrue(wtIssues.contains(where: { $0.ruleID == "walkthrough-stale-code-peek" }), "Lint must flag missing code_peek")
        try assertTrue(wtIssues.contains(where: { $0.ruleID == "walkthrough-missing-evidence" }), "Lint must flag missing evidence")

        // 16. Project Blueprint & New Git Project Scaffolder
        let parentTemp = FileManager.default.temporaryDirectory
            .appendingPathComponent("TopographInitTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: parentTemp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: parentTemp) }

        let randDefaults = WorkspaceProjectBlueprint.randomDefaults(parentDirectoryURL: parentTemp)
        try assertTrue(!randDefaults.projectName.isEmpty && !randDefaults.folderName.isEmpty && !randDefaults.issueIDPrefix.isEmpty, "randomDefaults must populate valid defaults")

        var scaffoldOpts = randDefaults
        scaffoldOpts.projectName = "Demo Platform"
        scaffoldOpts.folderName = "demo-platform"
        scaffoldOpts.issueIDPrefix = "MAD"
        scaffoldOpts.initialModules = ["identity", "billing"]
        let created = try WorkspaceProjectScaffolder.createProject(scaffoldOpts)
        try assertTrue(FileManager.default.fileExists(atPath: created.readmeURL.path), "Scaffold must create README.md")
        try assertTrue(FileManager.default.fileExists(atPath: created.projectURL.appendingPathComponent(".topograph.json").path), "Scaffold must create .topograph.json")
        try assertTrue(FileManager.default.fileExists(atPath: created.projectURL.appendingPathComponent("common/system-context.puml").path), "Scaffold must create starter diagram")
        try assertTrue(FileManager.default.fileExists(atPath: created.projectURL.appendingPathComponent("sandbox/README.md").path), "Scaffold must create single root sandbox/")
        try assertTrue(created.initialCommitHash != nil, "Scaffold must create initial git commit")

        let initScan = WorkspaceScanner.scan(rootURL: created.projectURL)
        let (initCfg, _) = TopographLintConfig.load(workspaceURL: created.projectURL)
        let initFiles = WorkspaceLintEngine.collectFiles(from: initScan.rootNode, ignoredPaths: initCfg.ignoredPaths)
        let initReport = WorkspaceLintEngine.lintWorkspace(rootURL: created.projectURL, files: initFiles, config: initCfg)
        try assertEqual(initReport.errorCount, 0, "Scaffolded project must lint with 0 errors")
        try assertEqual(initReport.warningCount, 0, "Scaffolded project must lint with 0 warnings, got: \(initReport.issues)")

        // Verify topograph_project_blueprint returns authoritative rules before and after README removal
        func unwrapMCPJSON(_ raw: String) throws -> [String: Any] {
            let env = try JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [String: Any]
            let text = ((env?["result"] as? [String: Any])?["content"] as? [[String: Any]])?.first?["text"] as? String ?? "{}"
            return (try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any]) ?? [:]
        }
        let bpBeforeObj = try unwrapMCPJSON(try await callMCP(id: 15, name: "topograph_project_blueprint", args: ["workspace_path": created.projectURL.path]))
        try assertEqual(bpBeforeObj["source"] as? String ?? "", "topograph-embedded-blueprint", "Blueprint must return embedded source")
        try assertEqual(bpBeforeObj["readmeExists"] as? Bool ?? false, true, "Blueprint must report readmeExists=true before removal")
        try FileManager.default.removeItem(at: created.readmeURL)
        let bpAfterObj = try unwrapMCPJSON(try await callMCP(id: 16, name: "topograph_project_blueprint", args: ["workspace_path": created.projectURL.path]))
        try assertEqual(bpAfterObj["readmeExists"] as? Bool ?? true, false, "Blueprint must report readmeExists=false after README deletion")
        try assertEqual(bpAfterObj["source"] as? String ?? "", "topograph-embedded-blueprint", "Blueprint must still work when README.md is deleted")

        // Verify MCP topograph_project_init creates a second Git project
        let mcpInitObj = try unwrapMCPJSON(try await callMCP(id: 17, name: "topograph_project_init", args: [
            "parent_dir": parentTemp.path,
            "project_name": "Edge Gateway",
            "open_in_app": false
        ]))
        try assertEqual(mcpInitObj["ok"] as? Bool ?? false, true, "topograph_project_init must return ok=true")
        try assertTrue(((mcpInitObj["projectPath"] as? String) ?? "").hasSuffix("/edge-gateway"), "topograph_project_init must create edge-gateway folder")

        // Verify onboarding preamble directs AI to read README.md AND call topograph_project_blueprint
        let onbPreamble = BranchChatEngine.buildContextPreamble(
            branchName: "main",
            branchDisplayTitle: "main",
            baseBranch: "main",
            changedFiles: [],
            activeFile: "README.md",
            linkedRepos: [:],
            openReviewSummary: [],
            projectOnboardingMode: true
        )
        try assertTrue(onbPreamble.contains("Topograph Project Onboarding Mode") && onbPreamble.contains("topograph_project_blueprint"), "Onboarding preamble must reference app blueprint")

        // 17. Pending Inline Comment Batch Formatting
        let sampleComments = [
            ReviewAnnotationThread(
                id: "cmt-1",
                filePath: "common/system-context.puml",
                targetKind: .diagramElement,
                targetAnchor: "Gateway (Line 6)",
                title: "Gateway",
                messages: [ReviewAnnotationMessage(author: "reviewer", body: "Add rate limiting note")]
            ),
            ReviewAnnotationThread(
                id: "cmt-2",
                filePath: "auth/login.puml",
                targetKind: .diffLine,
                targetAnchor: "modified: TokenService",
                title: "TokenService",
                messages: [ReviewAnnotationMessage(author: "reviewer", body: "Show refresh TTL")]
            )
        ]
        let withNote = BranchChatEngine.formatCommentBatch(userText: "Please apply both updates", comments: sampleComments, hasWorkspace: true)
        try assertEqual(withNote.contextBadge, "2 comments", "Batch context badge mismatch")
        try assertTrue(withNote.wirePrompt.contains("[cmt-1]") && withNote.wirePrompt.contains("[cmt-2]") && withNote.wirePrompt.contains("topograph_review_resolve"), "Wire prompt must include IDs and resolve instruction")
        try assertTrue(withNote.displayText.contains("Please apply both updates") && withNote.displayText.contains("[Gateway (Line 6)]") && !withNote.displayText.contains("topograph_review_resolve"), "Display text must stay clean for chat bubble")

        let withoutNote = BranchChatEngine.formatCommentBatch(userText: "   ", comments: [sampleComments[0]], hasWorkspace: false)
        try assertEqual(withoutNote.contextBadge, "1 comment", "Single comment context badge mismatch")
        try assertTrue(!withoutNote.wirePrompt.hasPrefix("\n") && !withoutNote.displayText.hasPrefix("\n"), "Batch without user text must not start with blank line")
        try assertTrue(!withoutNote.wirePrompt.contains("topograph_review_resolve"), "Standalone batch without workspace must skip MCP resolve instruction")

        // 18. Branch-scoped PinnedFilesStore (files + folders)
        let suiteName = "Topograph.PinTest.\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)!
        defer { testDefaults.removePersistentDomain(forName: suiteName) }
        let pinWS = fm.temporaryDirectory.appendingPathComponent("TopographPinWS-\(UUID().uuidString)", isDirectory: true)
        let pinSubDir = pinWS.appendingPathComponent("credits", isDirectory: true)
        let pinFileA = pinWS.appendingPathComponent("README.md")
        let pinFileB = pinSubDir.appendingPathComponent("flow.puml")
        defer { try? fm.removeItem(at: pinWS) }
        try fm.createDirectory(at: pinSubDir, withIntermediateDirectories: true)
        try "# Pin test".write(to: pinFileA, atomically: true, encoding: .utf8)
        try "@startuml\n@enduml".write(to: pinFileB, atomically: true, encoding: .utf8)
        let canonDir = WorkspaceScanner.canonicalPath(for: pinSubDir)
        let canonFileA = WorkspaceScanner.canonicalPath(for: pinFileA)
        let canonFileB = WorkspaceScanner.canonicalPath(for: pinFileB)
        PinnedFilesStore.togglePin(canonicalPath: canonDir, for: pinWS, branchName: "main", userDefaults: testDefaults)
        PinnedFilesStore.togglePin(canonicalPath: canonFileA, for: pinWS, branchName: "main", userDefaults: testDefaults)
        PinnedFilesStore.togglePin(canonicalPath: canonFileB, for: pinWS, branchName: "MAD-10/draft", userDefaults: testDefaults)
        let mainPins = PinnedFilesStore.loadPinnedPaths(for: pinWS, branchName: "main", userDefaults: testDefaults)
        let featPins = PinnedFilesStore.loadPinnedPaths(for: pinWS, branchName: "MAD-10/draft", userDefaults: testDefaults)
        try assertEqual(mainPins.count, 2, "main branch should keep file + folder pins")
        try assertTrue(mainPins.contains(canonDir) && mainPins.contains(canonFileA), "main pins must contain folder and README")
        try assertEqual(featPins, [canonFileB], "feature branch pins must be isolated from main")

        // 19. ReviewAnnotationStore pruneResolvedThreads() removes empty .topograph/reviews.json cleanly
        let cleanStore = ReviewAnnotationStore(workspaceURL: pinWS)
        let t1 = try cleanStore.addThread(filePath: "README.md", targetKind: .file, targetAnchor: "README.md", body: "Whole doc note")
        try assertTrue(fm.fileExists(atPath: cleanStore.storageURL.path), "reviews.json must exist when thread is open")
        _ = try cleanStore.resolveThread(threadID: t1.id, resolutionNote: "Fixed")
        let pruned = try cleanStore.pruneResolvedThreads()
        try assertEqual(pruned, 1, "Must prune 1 resolved thread")
        try assertTrue(!fm.fileExists(atPath: cleanStore.storageURL.path), "reviews.json must be removed when empty so Git stays clean")

        // 20. GitRepositorySnapshot.changedFilesVsBaseCanonicalPaths
        let snapRepo = fm.temporaryDirectory.appendingPathComponent("TopographSnapDiff-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: snapRepo) }
        try fm.createDirectory(at: snapRepo, withIntermediateDirectories: true)
        _ = GitService.runGit(arguments: ["init", "-b", "main"], in: snapRepo)
        _ = GitService.runGit(arguments: ["config", "user.email", "test@example.com"], in: snapRepo)
        _ = GitService.runGit(arguments: ["config", "user.name", "Test"], in: snapRepo)
        let baseFile = snapRepo.appendingPathComponent("base.md")
        let unchangedFile = snapRepo.appendingPathComponent("same.md")
        try "v1\n".write(to: baseFile, atomically: true, encoding: .utf8)
        try "same\n".write(to: unchangedFile, atomically: true, encoding: .utf8)
        _ = GitService.runGit(arguments: ["add", "."], in: snapRepo)
        _ = GitService.runGit(arguments: ["commit", "-m", "initial"], in: snapRepo)
        _ = try GitService.createFeatureBranch(issueID: "MAD-77", summary: "Filter changed files", baseBranch: "main", checkout: true, repoRootURL: snapRepo)
        try "v2\n".write(to: baseFile, atomically: true, encoding: .utf8)
        _ = GitService.runGit(arguments: ["add", "."], in: snapRepo)
        _ = GitService.runGit(arguments: ["commit", "-m", "edit base"], in: snapRepo)
        let snap = GitService.inspectRepository(workspaceURL: snapRepo)
        let expectedCanon = WorkspaceScanner.canonicalPath(for: baseFile)
        let unchangedCanon = WorkspaceScanner.canonicalPath(for: unchangedFile)
        try assertTrue(snap.changedFilesVsBaseCanonicalPaths.contains(expectedCanon), "Changed file vs base must be included")
        try assertTrue(!snap.changedFilesVsBaseCanonicalPaths.contains(unchangedCanon), "Unchanged file must not be included")

        // 21. Branch Chat model discovery parser, --model CLI args & SQLite persistence
        let rawAgyModels = "\r⠋ Fetching available models...\r⠙ Fetching available models...\rgemini-4-neon-high            Gemini Neon (High)\n\u{001b}[32mclaude-sonnet-5-5-high        Claude Sonnet 5.5 (High)\u{001b}[0m\n"
        let parsedModels = BranchChatEngine.parseAntigravityModelsOutput(rawAgyModels)
        try assertEqual(parsedModels.count, 3, "Must prepend Default + parse 2 models despite spinner CR prefix")
        try assertEqual(parsedModels[0].id, "", "First model option must be Default")
        try assertEqual(parsedModels[1].id, "gemini-4-neon-high", "Spinner prefix must not corrupt first model ID")
        try assertEqual(parsedModels[1].displayName, "Gemini Neon (High)", "First model label mismatch")
        try assertEqual(parsedModels[2].id, "claude-sonnet-5-5-high", "ANSI sequence must be stripped from model ID")

        let agyWithModel = BranchChatEngine.buildCommandArguments(agent: .antigravity, mode: .edit, prompt: "hi", externalSessionID: nil, linkedRepoPaths: [], model: "gemini-4-neon-high")
        if let mIdx = agyWithModel.firstIndex(of: "--model"), let pIdx = agyWithModel.firstIndex(of: "-p") {
            try assertEqual(agyWithModel[mIdx + 1], "gemini-4-neon-high", "AGY --model value mismatch")
            try assertTrue(mIdx < pIdx, "AGY --model must appear before -p")
        } else {
            throw NSError(domain: "TestFail", code: 1, userInfo: [NSLocalizedDescriptionKey: "AGY args missing --model or -p"])
        }
        let agyNoModel = BranchChatEngine.buildCommandArguments(agent: .antigravity, mode: .plan, prompt: "hi", externalSessionID: nil, linkedRepoPaths: [], model: "")
        try assertTrue(!agyNoModel.contains("--model"), "Empty model must omit --model flag for AGY")

        let claudeWithModel = BranchChatEngine.buildCommandArguments(agent: .claude, mode: .edit, prompt: "hi", externalSessionID: nil, linkedRepoPaths: [], model: "opus")
        if let mIdx = claudeWithModel.firstIndex(of: "--model"), let pIdx = claudeWithModel.firstIndex(of: "-p") {
            try assertEqual(claudeWithModel[mIdx + 1], "opus", "Claude --model value mismatch")
            try assertTrue(mIdx < pIdx, "Claude --model must appear before -p")
        } else {
            throw NSError(domain: "TestFail", code: 1, userInfo: [NSLocalizedDescriptionKey: "Claude args missing --model or -p"])
        }
        let claudeNoModel = BranchChatEngine.buildCommandArguments(agent: .claude, mode: .plan, prompt: "hi", externalSessionID: nil, linkedRepoPaths: [], model: nil)
        try assertTrue(!claudeNoModel.contains("--model"), "nil model must omit --model flag for Claude")

        let modelDBURL = fm.temporaryDirectory.appendingPathComponent("TopographModelTest-\(UUID().uuidString).sqlite")
        defer { try? fm.removeItem(at: modelDBURL) }
        let modelStore = AgentTraceStore(databaseURL: modelDBURL)
        let createdChat = modelStore.primaryOrCreateChat(repoPath: snapRepo.path, branchName: "main", defaultAgent: .antigravity, defaultModel: "gemini-4-neon-high", title: "main")
        try assertEqual(createdChat.model, "gemini-4-neon-high", "Primary chat must persist initial model")
        modelStore.updateChatMetadata(chatID: createdChat.chatID, model: "claude-opus-5-5-high")
        let updatedChat = modelStore.chats(repoPath: snapRepo.path, branchName: "main").first
        try assertEqual(updatedChat?.model, "claude-opus-5-5-high", "Updated model must persist in SQLite")
        modelStore.updateChatMetadata(chatID: createdChat.chatID, model: "")
        let clearedChat = modelStore.chats(repoPath: snapRepo.path, branchName: "main").first
        try assertEqual(clearedChat?.model, nil, "Updating model to empty string must clear back to Default (nil)")

        // 22. Hybrid PlantUMLSVGCache (LRU memory + disk persistence + version-key isolation)
        let cacheDir = fm.temporaryDirectory.appendingPathComponent("TopographSVGCache-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: cacheDir) }
        let memCache = PlantUMLSVGCache(diskCacheDirectory: cacheDir, maxMemoryEntries: 2, maxMemoryBytes: 64 * 1024, maxDiskFiles: 10, maxDiskBytes: 64 * 1024)
        let k1 = memCache.cacheKey(versionKey: "v1", source: "@startuml\nA->B\n@enduml")
        let k2 = memCache.cacheKey(versionKey: "v1", source: "@startuml\nB->C\n@enduml")
        let k3 = memCache.cacheKey(versionKey: "v1", source: "@startuml\nC->D\n@enduml")
        let k1v2 = memCache.cacheKey(versionKey: "v2", source: "@startuml\nA->B\n@enduml")
        try assertTrue(k1 != k1v2, "Cache key must change when runtime versionKey changes")
        memCache.store(key: k1, svg: "<svg id=\"1\"></svg>")
        memCache.store(key: k2, svg: "<svg id=\"2\"></svg>")
        _ = memCache.lookup(key: k1) // refresh k1 as MRU
        memCache.store(key: k3, svg: "<svg id=\"3\"></svg>") // evicts k2 from memory
        try assertEqual(memCache.lookup(key: k1), "<svg id=\"1\"></svg>", "k1 must hit cache")
        // Verify disk fallback on fresh instance (after async write settles briefly)
        try? await Task.sleep(nanoseconds: 150_000_000)
        let coldCache = PlantUMLSVGCache(diskCacheDirectory: cacheDir)
        try assertEqual(coldCache.lookup(key: k3), "<svg id=\"3\"></svg>", "Disk SVG cache must survive fresh instance")

        // 23. PlantUMLIncludeInliner (recursive local include, include_once, stdlib pass-through, cycle & subsection fallback)
        let incDir = fm.temporaryDirectory.appendingPathComponent("TopographInc-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: incDir) }
        try fm.createDirectory(at: incDir, withIntermediateDirectories: true)
        let rootDiag = incDir.appendingPathComponent("main.puml")
        let leafDiag = incDir.appendingPathComponent("leaf.puml")
        let midDiag = incDir.appendingPathComponent("mid.puml")
        try "@startuml\nskinparam shadowing false\n@enduml\n".write(to: leafDiag, atomically: true, encoding: .utf8)
        try "@startuml\n!include leaf.puml\nA -> B\n@enduml\n".write(to: midDiag, atomically: true, encoding: .utf8)
        let rootSrc = "@startuml\n!include <C4/C4_Container>\n!include mid.puml\n!include_once leaf.puml\n@enduml"
        try rootSrc.write(to: rootDiag, atomically: true, encoding: .utf8)
        let inlined = PlantUMLIncludeInliner.inlineLocalIncludes(source: rootSrc, documentURL: rootDiag)
        try assertTrue(inlined.didInline && !inlined.requiresPipeFallback, "Valid recursive local includes must inline cleanly")
        try assertTrue(inlined.source.contains("skinparam shadowing false") && inlined.source.contains("A -> B"), "Expanded source must contain nested includes")
        try assertTrue(inlined.source.contains("!include <C4/C4_Container>"), "Stdlib angle-bracket includes must pass through")
        try assertEqual(inlined.source.components(separatedBy: "skinparam shadowing false").count - 1, 1, "Duplicate !include_once must not inline twice")
        let subInlined = PlantUMLIncludeInliner.inlineLocalIncludes(source: "@startuml\n!include mid.puml!MySub\n@enduml", documentURL: rootDiag)
        try assertTrue(subInlined.requiresPipeFallback, "Sub-section include syntax must fall back to pipe mode")
        let missingInlined = PlantUMLIncludeInliner.inlineLocalIncludes(source: "@startuml\n!include does-not-exist.puml\n@enduml", documentURL: rootDiag)
        try assertTrue(missingInlined.requiresPipeFallback, "Missing local include must fall back to pipe mode")

        // 24. Circular include protection
        let cycA = incDir.appendingPathComponent("cycA.puml")
        let cycB = incDir.appendingPathComponent("cycB.puml")
        try "!include cycB.puml".write(to: cycA, atomically: true, encoding: .utf8)
        try "!include cycA.puml".write(to: cycB, atomically: true, encoding: .utf8)
        let cycRes = PlantUMLIncludeInliner.inlineLocalIncludes(source: "!include cycB.puml", documentURL: cycA)
        try assertTrue(cycRes.requiresPipeFallback, "Circular include must safely trigger fallback instead of infinite recursion")

        // 25. GitService single-pass ahead/behind & repoStateFingerprint
        let branches = GitService.listBranches(repoRootURL: snapRepo, baseBranch: "main")
        if let feat = branches.first(where: { $0.name == "MAD-77/filter-changed-files" }) {
            try assertEqual(feat.aheadOfBase, 1, "Single-pass ahead count mismatch")
            try assertEqual(feat.behindBase, 0, "Single-pass behind count mismatch")
        } else {
            throw NSError(domain: "TestFail", code: 1, userInfo: [NSLocalizedDescriptionKey: "Expected MAD-77 branch in listBranches"])
        }
        let fp1 = GitService.repoStateFingerprint(repoRootURL: snapRepo)
        try assertTrue(!fp1.isEmpty && fp1.contains("|"), "repoStateFingerprint must produce non-empty composite fingerprint")

        // 26. ChatMarkdownParser blocks (including streaming unclosed fence)
        let mdSample = "# Summary\n\nUpdated **auth** logic.\n\n- Added token refresh\n- Updated `credits/flow.puml`\n\n1. First step\n2. Second step\n\n> Keep timeout low\n\n```plantuml\n@startuml\nA -> B : Refresh\n"
        let blocks = ChatMarkdownParser.parse(mdSample)
        try assertTrue(blocks.contains(where: { if case .heading(_, 1, "Summary") = $0 { return true }; return false }), "Must parse h1 heading")
        try assertTrue(blocks.contains(where: { if case .bulletList(_, let items) = $0 { return items.count == 2 }; return false }), "Must parse 2 bullet items")
        try assertTrue(blocks.contains(where: { if case .numberedList(_, let items) = $0 { return items.count == 2 }; return false }), "Must parse 2 numbered items")
        try assertTrue(blocks.contains(where: { if case .blockquote(_, let t) = $0 { return t.contains("timeout") }; return false }), "Must parse blockquote")
        try assertTrue(blocks.contains(where: { if case .codeBlock(_, "plantuml", let c) = $0 { return c.contains("A -> B : Refresh") }; return false }), "Streaming unclosed code fence must render as codeBlock")

        // 27. ChatMarkdownParser referenced workspace files extraction
        let validSet: Set<String> = ["credits/flow.puml", "auth/login.md", "README.md"]
        let extracted = ChatMarkdownParser.extractReferencedWorkspaceFiles(
            text: "See `credits/flow.puml:12` and `missing/file.puml` plus auth/login.md.",
            toolSummaries: ["/Users/demo/repo/README.md"],
            validRelativePaths: validSet
        )
        try assertEqual(extracted, ["README.md", "credits/flow.puml", "auth/login.md"], "Must extract valid relative/suffix-matched workspace files in priority order")

        // 28. AgentTraceStore.clearMessages resets messages and externalSessionID
        let clearChat = modelStore.createSecondaryChat(repoPath: snapRepo.path, branchName: "main", agent: .antigravity, title: "Temp")
        modelStore.updateChatMetadata(chatID: clearChat.chatID, externalSessionID: "ext-123")
        modelStore.upsertMessage(BranchChatMessage(chatID: clearChat.chatID, role: "user", text: "Hello"))
        try assertEqual(modelStore.messages(forChatID: clearChat.chatID).count, 1, "Message must exist before clear")
        modelStore.clearMessages(forChatID: clearChat.chatID)
        try assertEqual(modelStore.messages(forChatID: clearChat.chatID).count, 0, "clearMessages must delete all messages")
        let afterClear = modelStore.chats(repoPath: snapRepo.path, branchName: "main").first(where: { $0.chatID == clearChat.chatID })
        try assertEqual(afterClear?.externalSessionID, nil, "clearMessages must reset externalSessionID")

        // 29. GitService.currentUserName reads local repo user.name
        let authorRepo = fm.temporaryDirectory.appendingPathComponent("TopographAuthorTest-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: authorRepo, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: authorRepo) }
        _ = GitService.runGit(arguments: ["init", "-b", "main"], in: authorRepo)
        _ = GitService.runGit(arguments: ["config", "user.name", "Alice Systems"], in: authorRepo)
        _ = GitService.runGit(arguments: ["config", "user.email", "alice@example.com"], in: authorRepo)
        try assertEqual(GitService.currentUserName(repoRootURL: authorRepo), "Alice Systems", "Must resolve Git user.name from local repo config")

        // 30. ReadingPositionStore persistence & 500-entry LRU cap
        let rpURL = fm.temporaryDirectory.appendingPathComponent("TopographRP-\(UUID().uuidString).json")
        defer { try? fm.removeItem(at: rpURL) }
        let rpStore1 = ReadingPositionStore(storageURL: rpURL)
        rpStore1.savePosition(forCanonicalPath: "/tmp/doc.md", scrollY: 420.5, scrollRatio: 0.45, codeLine: 33)
        rpStore1.flushNow()
        let rpStore2 = ReadingPositionStore(storageURL: rpURL)
        let loadedPos = rpStore2.position(forCanonicalPath: "/tmp/doc.md")
        try assertEqual(loadedPos?.scrollY, 420.5, "ReadingPositionStore must persist scrollY across instances")
        try assertEqual(loadedPos?.codeLine, 33, "ReadingPositionStore must persist codeLine across instances")
        for i in 0..<520 {
            rpStore2.savePosition(forCanonicalPath: "/tmp/f-\(i).md", scrollY: Double(i), scrollRatio: 0.1)
        }
        rpStore2.flushNow()
        let rpData = try Data(contentsOf: rpURL)
        let rpDict = try JSONDecoder().decode([String: ReadingPositionEntry].self, from: rpData)
        try assertEqual(rpDict.count, ReadingPositionStore.maxEntries, "ReadingPositionStore must cap persisted entries at maxEntries")

        // 31. WhiteboardDiffEngine detects added, removed, modified, and moved Draw.io cells
        let wbBase = """
        <mxfile host="Topograph"><diagram id="d1" name="Page-1"><mxGraphModel><root>
          <mxCell id="0"/>
          <mxCell id="1" parent="0"/>
          <mxCell id="a" value="Alpha" vertex="1" style="rounded=0;" parent="1"><mxGeometry x="10" y="20" width="100" height="50" as="geometry"/></mxCell>
          <mxCell id="b" value="Beta" vertex="1" style="rounded=0;" parent="1"><mxGeometry x="200" y="20" width="100" height="50" as="geometry"/></mxCell>
          <mxCell id="c" value="Gamma" vertex="1" style="rounded=0;" parent="1"><mxGeometry x="10" y="120" width="100" height="50" as="geometry"/></mxCell>
        </root></mxGraphModel></diagram></mxfile>
        """
        let wbTarget = """
        <mxfile host="Topograph"><diagram id="d1" name="Page-1"><mxGraphModel><root>
          <mxCell id="0"/>
          <mxCell id="1" parent="0"/>
          <mxCell id="a" value="Alpha v2" vertex="1" style="rounded=0;" parent="1"><mxGeometry x="10" y="20" width="100" height="50" as="geometry"/></mxCell>
          <mxCell id="c" value="Gamma" vertex="1" style="rounded=0;" parent="1"><mxGeometry x="60" y="140" width="100" height="50" as="geometry"/></mxCell>
          <mxCell id="d" value="Delta" vertex="1" style="rounded=0;" parent="1"><mxGeometry x="300" y="120" width="100" height="50" as="geometry"/></mxCell>
        </root></mxGraphModel></diagram></mxfile>
        """
        let wbReport = WhiteboardDiffEngine.diff(baseXML: wbBase, targetXML: wbTarget)
        try assertEqual(wbReport.strategy, .whiteboardSvgOverlay, "Whiteboard diff strategy mismatch")
        try assertEqual(wbReport.counts.added, 1, "Must detect 1 added cell")
        try assertEqual(wbReport.counts.removed, 1, "Must detect 1 removed cell")
        try assertEqual(wbReport.counts.modified, 1, "Must detect 1 modified cell")
        try assertEqual(wbReport.counts.moved, 1, "Must detect 1 moved cell")

        // 32. GitService.restoreFileToBranch restores modified file and removes branch-only file
        let rebaseRepo = fm.temporaryDirectory.appendingPathComponent("TopographRebaseTest-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: rebaseRepo, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: rebaseRepo) }
        _ = GitService.runGit(arguments: ["init", "-b", "main"], in: rebaseRepo)
        _ = GitService.runGit(arguments: ["config", "user.name", "Tester"], in: rebaseRepo)
        _ = GitService.runGit(arguments: ["config", "user.email", "tester@example.com"], in: rebaseRepo)
        let sharedFile = rebaseRepo.appendingPathComponent("shared.txt")
        let cleanFile = rebaseRepo.appendingPathComponent("clean.txt")
        try "base\n".write(to: sharedFile, atomically: true, encoding: .utf8)
        try "clean-base\n".write(to: cleanFile, atomically: true, encoding: .utf8)
        _ = GitService.runGit(arguments: ["add", "."], in: rebaseRepo)
        _ = GitService.runGit(arguments: ["commit", "-m", "init"], in: rebaseRepo)

        // Create feature branch with modified shared.txt and new extra.txt
        _ = GitService.runGit(arguments: ["checkout", "-b", "MAD-1/test-rebase"], in: rebaseRepo)
        let extraFile = rebaseRepo.appendingPathComponent("extra.txt")
        try "branch-version\n".write(to: sharedFile, atomically: true, encoding: .utf8)
        try "branch-only\n".write(to: extraFile, atomically: true, encoding: .utf8)
        _ = GitService.runGit(arguments: ["add", "."], in: rebaseRepo)
        _ = GitService.runGit(arguments: ["commit", "-m", "branch edits"], in: rebaseRepo)

        // Restore extra.txt (removed) & shared.txt (reverted to main)
        let restoreExtra = GitService.restoreFileToBranch(relativePath: "extra.txt", baseBranch: "main", repoRootURL: rebaseRepo)
        try assertTrue(restoreExtra.succeeded && !fm.fileExists(atPath: extraFile.path), "restoreFileToBranch must remove branch-only file")
        let restoreShared = GitService.restoreFileToBranch(relativePath: "shared.txt", baseBranch: "main", repoRootURL: rebaseRepo)
        try assertTrue(restoreShared.succeeded, "restoreFileToBranch must succeed for modified file")
        try assertEqual(try String(contentsOf: sharedFile, encoding: .utf8), "base\n", "restoreFileToBranch must restore base branch content")
        // Reset feature branch back to committed state for rebase test
        _ = GitService.runGit(arguments: ["reset", "--hard", "HEAD"], in: rebaseRepo)

        // 33. Rebase wizard: conflict direction (--theirs = Keep Branch, --ours = Use Base), continue, and abort
        _ = GitService.runGit(arguments: ["checkout", "main"], in: rebaseRepo)
        try "main-version\n".write(to: sharedFile, atomically: true, encoding: .utf8)
        _ = GitService.runGit(arguments: ["add", "shared.txt"], in: rebaseRepo)
        _ = GitService.runGit(arguments: ["commit", "-m", "main edit"], in: rebaseRepo)
        _ = GitService.runGit(arguments: ["checkout", "MAD-1/test-rebase"], in: rebaseRepo)

        let preflight = GitService.rebasePreflight(baseBranch: "main", repoRootURL: rebaseRepo)
        try assertTrue(preflight.overlappingFiles.contains("shared.txt"), "Preflight must detect overlapping file")

        // Conflict -> Keep Branch (--theirs) -> Continue
        let startKeep = GitService.startRebaseOnBase(baseBranch: "main", dropBranchFiles: [], autoStash: false, repoRootURL: rebaseRepo)
        try assertEqual(startKeep.status, .conflicts, "Rebase must pause on conflict")
        try assertTrue(startKeep.conflictedFiles.contains("shared.txt"), "shared.txt must be reported conflicted")
        let keepRes = GitService.resolveRebaseConflict(relativePath: "shared.txt", choice: .keepBranch, repoRootURL: rebaseRepo)
        try assertTrue(keepRes.succeeded, "keepBranch conflict resolution must succeed")
        let contKeep = GitService.continueRebase(baseBranch: "main", repoRootURL: rebaseRepo)
        try assertEqual(contKeep.status, .completed, "continueRebase must complete after resolving conflict")
        try assertEqual(try String(contentsOf: sharedFile, encoding: .utf8), "branch-version\n", "keepBranch must preserve branch content (--theirs)")

        // Reset branch before main edit (HEAD~2 == init) to test Use Base (--ours) and Abort
        _ = GitService.runGit(arguments: ["checkout", "-B", "MAD-2/use-base", "HEAD~2"], in: rebaseRepo)
        try "branch2-version\n".write(to: sharedFile, atomically: true, encoding: .utf8)
        _ = GitService.runGit(arguments: ["add", "shared.txt"], in: rebaseRepo)
        _ = GitService.runGit(arguments: ["commit", "-m", "branch2 edit"], in: rebaseRepo)
        let startBase = GitService.startRebaseOnBase(baseBranch: "main", dropBranchFiles: [], autoStash: false, repoRootURL: rebaseRepo)
        try assertEqual(startBase.status, .conflicts, "Second rebase must pause on conflict")
        let abortRes = GitService.abortRebase(repoRootURL: rebaseRepo)
        try assertTrue(abortRes.succeeded && !GitService.isRebaseInProgress(repoRootURL: rebaseRepo), "abortRebase must cleanly exit rebase")

        let startBase2 = GitService.startRebaseOnBase(baseBranch: "main", dropBranchFiles: [], autoStash: false, repoRootURL: rebaseRepo)
        try assertEqual(startBase2.status, .conflicts, "Third rebase must pause on conflict")
        let useBaseRes = GitService.resolveRebaseConflict(relativePath: "shared.txt", choice: .useBase, repoRootURL: rebaseRepo)
        try assertTrue(useBaseRes.succeeded, "useBase conflict resolution must succeed")
        let contBase = GitService.continueRebase(baseBranch: "main", repoRootURL: rebaseRepo)
        try assertEqual(contBase.status, .completed, "continueRebase after useBase must complete")
        try assertEqual(try String(contentsOf: sharedFile, encoding: .utf8), "main-version\n", "useBase must take base branch content (--ours)")

        // 34. ChatAttachmentStore saves, copies, and deletes images strictly outside any repo
        let attachRoot = fm.temporaryDirectory.appendingPathComponent("TopographAttachTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: attachRoot) }
        let attachStore = ChatAttachmentStore(rootDirectoryURL: attachRoot)
        let savedImg = try attachStore.saveImageData(Data([0x89, 0x50, 0x4E, 0x47]), preferredExtension: "png", chatID: "chat-abc")
        try assertTrue(fm.fileExists(atPath: savedImg.path) && savedImg.path.hasPrefix(attachRoot.path), "Saved image must live inside ChatAttachmentStore root")
        let srcImg = fm.temporaryDirectory.appendingPathComponent("TopographSrcImg-\(UUID().uuidString).jpg")
        try Data([0xFF, 0xD8, 0xFF]).write(to: srcImg)
        defer { try? fm.removeItem(at: srcImg) }
        let copiedImg = try attachStore.copyImageFile(from: srcImg, chatID: "chat-abc")
        try assertTrue(fm.fileExists(atPath: copiedImg.path) && copiedImg.pathExtension == "jpg", "Copied image must preserve extension")
        attachStore.deleteAttachments(forChatID: "chat-abc")
        try assertTrue(!fm.fileExists(atPath: attachStore.chatDirectoryURL(forChatID: "chat-abc").path), "deleteAttachments must remove chat attachment folder")

        // 35. AgentTraceStore detached chats & imagePaths persistence round-trip
        let detached = modelStore.createDetachedChat(repoPath: snapRepo.path, agent: .antigravity, model: "gemini-4-neon-high", title: "Cross-branch planning")
        try assertTrue(detached.isDetached && !detached.isPrimary, "Detached chat must have isDetached==true and isPrimary==false")
        let detachedList = modelStore.detachedChats(repoPath: snapRepo.path)
        try assertTrue(detachedList.contains(where: { $0.chatID == detached.chatID }), "detachedChats must return created detached chat")
        try assertTrue(!modelStore.chats(repoPath: snapRepo.path, branchName: "main").contains(where: { $0.chatID == detached.chatID }), "Detached chat must be isolated from branch chats")
        let imgMsg = BranchChatMessage(
            chatID: detached.chatID,
            role: "user",
            text: "Check this screenshot",
            imagePaths: ["/tmp/mock-a.png", "/tmp/mock-b.jpg"],
            status: "done"
        )
        modelStore.upsertMessage(imgMsg)
        let fetchedImgMsg = modelStore.messages(forChatID: detached.chatID).first(where: { $0.messageID == imgMsg.messageID })
        try assertEqual(fetchedImgMsg?.imagePaths, ["/tmp/mock-a.png", "/tmp/mock-b.jpg"], "AgentTraceStore must round-trip message imagePaths")

        // 36. BranchChatEngine.buildDetachedContextPreamble includes branches, tagged files, and images
        let detachedPreamble = BranchChatEngine.buildDetachedContextPreamble(
            workspacePath: "/tmp/ws",
            currentBranch: "main",
            baseBranch: "main",
            allBranches: [(ref: "main", title: "main"), (ref: "MAD-9/auth", title: "MAD-9: Auth flow")],
            activeFile: "README.md",
            attachedBranchFiles: ["MAD-9/auth:auth/login.puml"],
            attachedImagePaths: ["/tmp/mock-a.png"],
            linkedRepos: [:],
            openReviewSummary: []
        )
        try assertTrue(detachedPreamble.contains("MAD-9/auth"), "Detached preamble must list local branches")
        try assertTrue(detachedPreamble.contains("MAD-9/auth:auth/login.puml"), "Detached preamble must list cross-branch tagged files")
        try assertTrue(detachedPreamble.contains("/tmp/mock-a.png"), "Detached preamble must list attached image paths")

        // 37. GitService.listFiles(atBranch:) lists files from a non-checked-out branch
        _ = GitService.runGit(arguments: ["checkout", "main"], in: rebaseRepo)
        let branchOnlyFiles = GitService.listFiles(atBranch: "MAD-1/test-rebase", repoRootURL: rebaseRepo)
        try assertTrue(branchOnlyFiles.contains("extra.txt"), "listFiles(atBranch:) must list files from non-checked-out branch")

        // 38. Isolated agy flags & Topograph-owned rolling conversation context
        let isolatedArgs = BranchChatEngine.buildCommandArguments(agent: .antigravity, mode: .plan, prompt: "hi", externalSessionID: nil, linkedRepoPaths: [])
        try assertTrue(isolatedArgs.contains("--no-server"), "agy args must include --no-server")
        try assertTrue(isolatedArgs.contains("--log-file"), "agy args must include --log-file")
        try assertTrue(!isolatedArgs.contains("--conversation"), "agy args must omit --conversation in isolated local mode")
        try assertEqual(Array(isolatedArgs.suffix(2)), ["-p", "hi"], "agy -p must remain last")
        let nativeArgs = BranchChatEngine.buildCommandArguments(agent: .antigravity, mode: .plan, prompt: "hi", externalSessionID: "conv-77", linkedRepoPaths: [])
        try assertTrue(nativeArgs.contains("--conversation") && nativeArgs.contains("conv-77"), "agy args must include --conversation when externalSessionID provided")

        let rollingMsgs = [
            BranchChatMessage(chatID: "c1", role: "user", text: "First question", status: "done"),
            BranchChatMessage(chatID: "c1", role: "assistant", text: String(repeating: "a", count: 3000), status: "done"),
            BranchChatMessage(chatID: "c1", role: "user", text: "Latest follow-up", status: "done")
        ]
        let rollingCtx = BranchChatEngine.buildRollingConversationContext(messages: rollingMsgs, summary: "Decided on Kafka", maxChars: 2500) ?? ""
        try assertTrue(rollingCtx.contains("Decided on Kafka"), "Rolling context must include compacted summary")
        try assertTrue(rollingCtx.contains("Latest follow-up"), "Rolling context must include newest turns")

        // 39. AgentTraceStore contextSummary persistence
        let summaryChat = modelStore.createDetachedChat(repoPath: snapRepo.path, agent: .antigravity, title: "Compacted")
        modelStore.updateChatMetadata(chatID: summaryChat.chatID, contextSummary: "Key decision: use isolated worktrees")
        let loadedSummaryChat = modelStore.detachedChats(repoPath: snapRepo.path).first(where: { $0.chatID == summaryChat.chatID })
        try assertEqual(loadedSummaryChat?.contextSummary, "Key decision: use isolated worktrees", "AgentTraceStore must persist contextSummary")

        // 40. ReviewAnnotationStore quote anchor fields + legacy JSON backward compatibility
        let quoteWS = fm.temporaryDirectory.appendingPathComponent("TopographQuoteTest-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: quoteWS, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: quoteWS) }
        let quoteStore = ReviewAnnotationStore(workspaceURL: quoteWS)
        let savedQ = try quoteStore.addThread(
            filePath: "spec.md",
            targetKind: .markdownSection,
            targetAnchor: "3.1 TRD 018 — Draft — \"short…\"",
            body: "Clarify rule",
            author: "Alice",
            quoteText: "Full quoted sentence spanning more than seventy two characters in the document body.",
            quotePrefix: "before ",
            quoteSuffix: " after"
        )
        let reloadedQ = quoteStore.loadAll().first(where: { $0.id == savedQ.id })
        try assertEqual(reloadedQ?.quoteText, savedQ.quoteText, "quoteText must persist")
        try assertEqual(reloadedQ?.quotePrefix, "before ", "quotePrefix must persist")
        try assertEqual(reloadedQ?.quoteSuffix, " after", "quoteSuffix must persist")

        let legacyJSON = """
        [{"id":"legacy-1","filePath":"old.md","targetKind":"markdown_section","targetAnchor":"Intro — \\"hi\\"","title":"Intro","status":"open","isGhostSuggestion":false,"messages":[],"createdAt":1,"updatedAt":1}]
        """
        let decodedLegacy = try JSONDecoder().decode([ReviewAnnotationThread].self, from: Data(legacyJSON.utf8))
        try assertEqual(decodedLegacy.first?.id, "legacy-1", "Legacy reviews.json without quote fields must decode")
        try assertEqual(decodedLegacy.first?.quoteText, nil, "Missing quoteText must decode as nil")

        // 41. CrossArtifactDriftEngine catches missing OpenAPI endpoints, SQL tables, and artifact filenames
        let driftWS = fm.temporaryDirectory.appendingPathComponent("TopographDriftTest-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: driftWS, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: driftWS) }
        try """
        openapi: 3.0.3
        info:
          title: Demo
          version: "1.0"
        paths:
          /api/v1/credits/{id}:
            get:
              summary: ok
        """.write(to: driftWS.appendingPathComponent("api.yaml"), atomically: true, encoding: .utf8)
        try """
        CREATE TABLE public.credits_apps (
          id UUID PRIMARY KEY
        );
        """.write(to: driftWS.appendingPathComponent("schema.sql"), atomically: true, encoding: .utf8)
        try """
        # Credits Spec
        Valid call: GET /api/v1/credits/123
        Missing call: POST /api/v1/missing-endpoint
        Valid table: public.credits_apps
        Missing table: public.ghost_table
        Valid artifact: `api.yaml`
        Missing artifact: `nonexistent-flow.puml`
        """.write(to: driftWS.appendingPathComponent("spec.md"), atomically: true, encoding: .utf8)
        let driftIssues = CrossArtifactDriftEngine.detectDrift(workspaceURL: driftWS, config: TopographLintConfig())
        try assertTrue(driftIssues.contains(where: { $0.ruleID == "drift.openapi-endpoint-missing" && $0.message.contains("missing-endpoint") }), "Must flag missing OpenAPI endpoint")
        try assertTrue(!driftIssues.contains(where: { $0.message.contains("/api/v1/credits/123") }), "Must NOT flag declared OpenAPI endpoint")
        try assertTrue(driftIssues.contains(where: { $0.ruleID == "drift.sql-table-missing" && $0.message.contains("ghost_table") }), "Must flag missing SQL table")
        try assertTrue(!driftIssues.contains(where: { $0.message.contains("credits_apps") }), "Must NOT flag declared SQL table")
        try assertTrue(driftIssues.contains(where: { $0.ruleID == "drift.artifact-ref-missing" && $0.message.contains("nonexistent-flow.puml") }), "Must flag missing artifact filename")
        try assertTrue(!driftIssues.contains(where: { $0.message.contains("`api.yaml`") }), "Must NOT flag existing artifact filename")

        // 42. Temporary worktree isolation without disturbing dirty main working tree
        try "dirty-uncommitted\n".write(to: cleanFile, atomically: true, encoding: .utf8)
        try assertTrue(GitService.isWorkingTreeDirty(repoRootURL: rebaseRepo), "Main working tree should be dirty")
        let wtRes = GitService.createTemporaryWorktree(branch: "MAD-1/test-rebase", repoRootURL: rebaseRepo)
        guard case .success(let wtHandle) = wtRes else {
            throw NSError(domain: "TestFail", code: 2, userInfo: [NSLocalizedDescriptionKey: "createTemporaryWorktree failed: \(wtRes)"])
        }
        try assertTrue(fm.fileExists(atPath: wtHandle.path), "Temporary worktree path must exist")
        GitService.removeTemporaryWorktree(wtHandle, repoRootURL: rebaseRepo)
        try assertTrue(!fm.fileExists(atPath: wtHandle.path), "removeTemporaryWorktree must delete folder")
        try assertEqual(try String(contentsOf: cleanFile, encoding: .utf8), "dirty-uncommitted\n", "Dirty main working tree file must remain untouched")
        _ = GitService.runGit(arguments: ["checkout", "--", "clean.txt"], in: rebaseRepo)

        // 43. BranchHandoffExporter builds readiness report, PR markdown, and standalone HTML
        let readiness = BranchHandoffExporter.buildReadinessReport(
            repoRootURL: driftWS,
            branchName: "MAD-10/drift-check",
            displayTitle: "MAD-10: Drift check",
            baseBranch: "main",
            ahead: 2,
            behind: 0,
            config: TopographLintConfig()
        )
        try assertTrue(readiness.driftIssueCount >= 3, "Readiness report must include cross-artifact drift count")
        let prMD = BranchHandoffExporter.generatePRSummaryMarkdown(report: readiness)
        try assertTrue(prMD.contains("MAD-10: Drift check") && prMD.contains("Readiness Checklist"), "PR summary must include title and checklist")
        let handoffHTML = BranchHandoffExporter.generateHandoffHTML(report: readiness, repoRootURL: driftWS)
        try assertTrue(handoffHTML.contains("<!DOCTYPE html>") && handoffHTML.contains("MAD-10: Drift check"), "Handoff HTML must render valid standalone document")

        // 44. ChatMarkdownParser GFM pipe tables & plainTextForQuote
        let tableMD = """
        | Approach | File | Notes |
        | --- | --- | --- |
        | 1 table | [schema.sql](schema.sql) | Fast |
        | 2 tables | [ADR-014](ADR-014.md) | Normalized |
        """
        let tableBlocks = ChatMarkdownParser.parse(tableMD)
        guard case .table(_, let tblHeaders, let tblRows) = tableBlocks.first else {
            throw NSError(domain: "TestFail", code: 3, userInfo: [NSLocalizedDescriptionKey: "Expected .table block, got \(tableBlocks)"])
        }
        try assertEqual(tblHeaders, ["Approach", "File", "Notes"], "Table headers mismatch")
        try assertEqual(tblRows.count, 2, "Table row count mismatch")
        try assertTrue(tblRows[0][1].contains("schema.sql"), "Table cell must preserve inline markdown link")
        try assertTrue(tableBlocks[0].plainTextForQuote.contains("| Approach | File | Notes |"), "plainTextForQuote must render Markdown table")

        // 45. ChatMarkdownParser.resolveChatLink handles file://, relative, basename, line anchors, topograph://, and https://
        let linkWS = fm.temporaryDirectory.appendingPathComponent("TopographChatLink-\(UUID().uuidString)", isDirectory: true)
        let otpDir = linkWS.appendingPathComponent("otp", isDirectory: true)
        try fm.createDirectory(at: otpDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: linkWS) }
        let schemaFile = otpDir.appendingPathComponent("schema.sql")
        try "CREATE TABLE otp_sessions (id INT);".write(to: schemaFile, atomically: true, encoding: .utf8)
        let validLinkPaths: Set<String> = ["otp/schema.sql"]

        let webResolved = ChatMarkdownParser.resolveChatLink(URL(string: "https://example.com/docs")!, workspaceURL: linkWS, repoRootURL: linkWS, activeFileURL: nil, validRelativePaths: validLinkPaths)
        if case .externalWeb(let u) = webResolved.destination {
            try assertEqual(u.host, "example.com", "External web URL must resolve as .externalWeb")
        } else {
            throw NSError(domain: "TestFail", code: 4, userInfo: [NSLocalizedDescriptionKey: "Expected externalWeb"])
        }

        let deepResolved = ChatMarkdownParser.resolveChatLink(URL(string: "topograph://open?path=x")!, workspaceURL: linkWS, repoRootURL: linkWS, activeFileURL: nil, validRelativePaths: validLinkPaths)
        if case .topographDeepLink = deepResolved.destination { } else {
            throw NSError(domain: "TestFail", code: 5, userInfo: [NSLocalizedDescriptionKey: "Expected topographDeepLink"])
        }

        let fileAnchorURL = URL(string: "file://\(schemaFile.path)#L10-L20")!
        let fileResolved = ChatMarkdownParser.resolveChatLink(fileAnchorURL, workspaceURL: linkWS, repoRootURL: linkWS, activeFileURL: nil, validRelativePaths: validLinkPaths)
        if case .localFile(let resolvedURL, let line, _) = fileResolved.destination {
            try assertEqual(resolvedURL.standardizedFileURL.path, schemaFile.standardizedFileURL.path, "file:// URL must match schema.sql")
            try assertEqual(line, 10, "Line fragment #L10-L20 must parse as line 10")
        } else {
            throw NSError(domain: "TestFail", code: 6, userInfo: [NSLocalizedDescriptionKey: "Expected localFile for file:// URL"])
        }

        let basenameResolved = ChatMarkdownParser.resolveChatLink(URL(string: "schema.sql")!, workspaceURL: linkWS, repoRootURL: linkWS, activeFileURL: nil, validRelativePaths: validLinkPaths)
        if case .localFile(let resolvedURL, _, _) = basenameResolved.destination {
            try assertEqual(resolvedURL.standardizedFileURL.path, schemaFile.standardizedFileURL.path, "Basename schema.sql must resolve to otp/schema.sql")
        } else {
            throw NSError(domain: "TestFail", code: 7, userInfo: [NSLocalizedDescriptionKey: "Expected localFile for basename schema.sql"])
        }

        // 46. Inline quote token expansion (short inline + multiline appendix)
        let qMap: [String: String] = [
            "abc123": "ests & inst",
            "long99": "Line one of a longer quote\nLine two of the quote"
        ]
        let expandedShort = ChatMarkdownParser.expandInlineQuotes(
            in: "just like \(ChatMarkdownParser.makeInlineQuoteToken(id: "abc123")) this.",
            quotesByID: qMap
        )
        try assertEqual(expandedShort.quoteCount, 1, "Must count 1 expanded inline quote")
        try assertEqual(expandedShort.displayText, "just like «Q:ests & inst» this.", "Display text must preserve inline pill marker")
        try assertTrue(expandedShort.wirePrompt.contains("[Quote: ests & inst]"), "Short inline quote must expand inline for AI")

        let expandedLong = ChatMarkdownParser.expandInlineQuotes(
            in: "Regarding \(ChatMarkdownParser.makeInlineQuoteToken(id: "long99")), please simplify.",
            quotesByID: qMap
        )
        try assertEqual(expandedLong.quoteCount, 1, "Must count 1 expanded multiline quote")
        try assertTrue(expandedLong.wirePrompt.contains("[Quote #1]") && expandedLong.wirePrompt.contains("Referenced Quotes:") && expandedLong.wirePrompt.contains("> Line two of the quote"), "Multiline quote must expand to Referenced Quotes appendix")

        await server.shutdown()
        print("  PASS testPhase4CodeDiffLensesStepExtractorAndNewMCPTools")
    }
}
