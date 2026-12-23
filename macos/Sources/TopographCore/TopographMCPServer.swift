import Darwin
import Foundation

public struct TopographStructuredDiffResult: Sendable, Equatable {
    public let mode: DiagramDocumentMode
    public let baseLabel: String
    public let targetLabel: String
    public let report: DiagramDiffReport
    public let migrationSQL: String?

    public func toDictionary() -> [String: Any] {
        var dict: [String: Any] = [
            "format": mode.rawValue,
            "strategy": report.strategy.rawValue,
            "baseLabel": baseLabel,
            "targetLabel": targetLabel,
            "counts": [
                "added": report.counts.added,
                "removed": report.counts.removed,
                "modified": report.counts.modified,
                "moved": report.counts.moved,
                "unchanged": report.counts.unchanged,
                "totalChanges": report.counts.totalChanges
            ],
            "warnings": report.warnings,
            "items": report.items.map { item -> [String: Any] in
                var itemDict: [String: Any] = [
                    "id": item.id,
                    "kind": item.kind.rawValue,
                    "elementType": item.elementType,
                    "label": item.label,
                    "summary": item.summary
                ]
                if let baseLine = item.baseLine { itemDict["baseLine"] = baseLine }
                if let targetLine = item.targetLine { itemDict["targetLine"] = targetLine }
                if !item.propertyDiffs.isEmpty {
                    itemDict["propertyDiffs"] = item.propertyDiffs.map { pd in
                        var p: [String: Any] = ["field": pd.field]
                        if let b = pd.beforeValue { p["before"] = b }
                        if let a = pd.afterValue { p["after"] = a }
                        return p
                    }
                }
                return itemDict
            }
        ]
        if let migrationSQL, !migrationSQL.isEmpty {
            dict["migrationSQL"] = migrationSQL
        }
        return dict
    }

    public func toMarkdown() -> String {
        CompareReportExporter.toMarkdown(
            report: report,
            baseLabel: baseLabel,
            targetLabel: targetLabel,
            migrationSQL: migrationSQL
        )
    }
}

public enum TopographDiffRunner {
    public static func diffFiles(baseURL: URL, targetURL: URL) throws -> TopographStructuredDiffResult {
        let baseSource = try String(contentsOf: baseURL, encoding: .utf8)
        let targetSource = try String(contentsOf: targetURL, encoding: .utf8)
        let mode = BPMNSupport.detectMode(for: targetURL, content: targetSource)
        return diffSources(
            baseSource: baseSource,
            targetSource: targetSource,
            baseLabel: baseURL.lastPathComponent,
            targetLabel: targetURL.lastPathComponent,
            mode: mode
        )
    }

    public static func diffSources(
        baseSource: String,
        targetSource: String,
        baseLabel: String,
        targetLabel: String,
        mode: DiagramDocumentMode
    ) -> TopographStructuredDiffResult {
        switch mode {
        case .plantUML:
            let merged = PlantUMLDiffEngine.analyzeAndMerge(baseSource: baseSource, targetSource: targetSource)
            return TopographStructuredDiffResult(mode: mode, baseLabel: baseLabel, targetLabel: targetLabel, report: merged.report, migrationSQL: nil)
        case .bpmn:
            let report = BPMNDiffEngine.diff(baseXML: baseSource, targetXML: targetSource)
            return TopographStructuredDiffResult(mode: mode, baseLabel: baseLabel, targetLabel: targetLabel, report: report, migrationSQL: nil)
        case .mermaid:
            let report = MermaidDiffEngine.diff(baseSource: baseSource, targetSource: targetSource)
            return TopographStructuredDiffResult(mode: mode, baseLabel: baseLabel, targetLabel: targetLabel, report: report, migrationSQL: nil)
        case .sqlDDL:
            let res = SQLSchemaDiffEngine.diff(baseSource: baseSource, targetSource: targetSource)
            return TopographStructuredDiffResult(mode: mode, baseLabel: baseLabel, targetLabel: targetLabel, report: res.report, migrationSQL: res.migrationSQL)
        case .swagger:
            let report = OpenAPIDiffEngine.diff(baseSource: baseSource, targetSource: targetSource)
            return TopographStructuredDiffResult(mode: mode, baseLabel: baseLabel, targetLabel: targetLabel, report: report, migrationSQL: nil)
        case .jsonData:
            let report = StructuredDataDiffEngine.diff(baseSource: baseSource, targetSource: targetSource)
            return TopographStructuredDiffResult(mode: mode, baseLabel: baseLabel, targetLabel: targetLabel, report: report, migrationSQL: nil)
        default:
            // Line-based diff summary for Markdown / Whiteboard
            let report = buildLineDiffReport(baseSource: baseSource, targetSource: targetSource, mode: mode)
            return TopographStructuredDiffResult(mode: mode, baseLabel: baseLabel, targetLabel: targetLabel, report: report, migrationSQL: nil)
        }
    }

    private static func buildLineDiffReport(baseSource: String, targetSource: String, mode: DiagramDocumentMode) -> DiagramDiffReport {
        let baseLines = baseSource.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        let targetLines = targetSource.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        let diff = targetLines.difference(from: baseLines)
        var items: [DiagramDiffItem] = []
        var added = 0
        var removed = 0
        for change in diff {
            switch change {
            case .insert(let offset, let line, _):
                added += 1
                if items.count < 200 {
                    items.append(DiagramDiffItem(
                        id: "add:\(offset)",
                        kind: .added,
                        elementType: "line",
                        label: "Line \(offset + 1)",
                        summary: line.trimmingCharacters(in: .whitespaces),
                        targetLine: offset + 1
                    ))
                }
            case .remove(let offset, let line, _):
                removed += 1
                if items.count < 200 {
                    items.append(DiagramDiffItem(
                        id: "rem:\(offset)",
                        kind: .removed,
                        elementType: "line",
                        label: "Line \(offset + 1)",
                        summary: line.trimmingCharacters(in: .whitespaces),
                        baseLine: offset + 1
                    ))
                }
            }
        }
        let unchanged = max(0, targetLines.count - added)
        return DiagramDiffReport(
            format: mode,
            strategy: .plantUmlSvgOverlay,
            alignOffsetX: 0,
            alignOffsetY: 0,
            counts: DiagramDiffCounts(added: added, removed: removed, modified: 0, moved: 0, unchanged: unchanged),
            items: items,
            unchangedBaseIds: [],
            unchangedTargetIds: [],
            matchedIdPairs: [:],
            warnings: items.count >= 200 ? ["Diff truncated to first 200 line changes."] : []
        )
    }
}

/// Local stdio JSON-RPC 2.0 MCP server for Topograph (`topograph mcp`).
public final class TopographMCPServer: @unchecked Sendable {
    private let renderService = PlantUMLRenderService()
    private let protocolVersion = "2024-11-05"

    public init() {}

    public func runStdio() async -> Int32 {
        defer {
            renderService.terminateSynchronously()
        }

        // Ignore SIGPIPE so closed client pipes terminate cleanly
        signal(SIGPIPE, SIG_IGN)

        let stdinHandle = FileHandle.standardInput
        var buffer = Data()

        while true {
            let chunk = stdinHandle.availableData
            if chunk.isEmpty {
                break
            }
            buffer.append(chunk)

            while let nlIndex = buffer.firstIndex(of: 0x0A) {
                let lineData = buffer[buffer.startIndex..<nlIndex]
                buffer.removeSubrange(buffer.startIndex...nlIndex)
                let trimmed = lineData.filter { $0 != 0x0D }
                guard !trimmed.isEmpty else { continue }
                if let responseData = await handleJSONLine(Data(trimmed)) {
                    if !writeResponseLine(responseData) {
                        await renderService.shutdown()
                        return 0
                    }
                }
            }
        }

        await renderService.shutdown()
        return 0
    }

    /// Processes a single JSON-RPC 2.0 line and returns the response JSON bytes (or nil for notifications).
    public func handleJSONLine(_ data: Data) async -> Data? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return makeErrorResponse(id: NSNull(), code: -32700, message: "Parse error: invalid JSON")
        }

        let method = obj["method"] as? String ?? ""
        let id = obj["id"]
        let params = obj["params"] as? [String: Any] ?? [:]

        // Notifications have no `id` and expect no response
        if id == nil {
            return nil
        }

        let reqID: Any = id ?? NSNull()

        switch method {
        case "initialize":
            let clientProto = params["protocolVersion"] as? String
            let negotiated = (clientProto?.isEmpty == false) ? clientProto! : protocolVersion
            return makeResultResponse(id: reqID, result: [
                "protocolVersion": negotiated,
                "capabilities": [
                    "tools": ["listChanged": false]
                ],
                "serverInfo": [
                    "name": "topograph",
                    "version": TopographCLI.version
                ]
            ])

        case "ping":
            return makeResultResponse(id: reqID, result: [:])

        case "tools/list":
            return makeResultResponse(id: reqID, result: [
                "tools": Self.toolDefinitions()
            ])

        case "tools/call":
            guard let toolName = params["name"] as? String, !toolName.isEmpty else {
                return makeErrorResponse(id: reqID, code: -32602, message: "Missing tool name in tools/call")
            }
            let args = params["arguments"] as? [String: Any] ?? [:]
            let result = await callTool(name: toolName, arguments: args)
            return makeResultResponse(id: reqID, result: result)

        case "resources/list":
            return makeResultResponse(id: reqID, result: ["resources": []])

        case "prompts/list":
            return makeResultResponse(id: reqID, result: ["prompts": []])

        default:
            return makeErrorResponse(id: reqID, code: -32601, message: "Method not found: \(method)")
        }
    }

    public func shutdown() async {
        await renderService.shutdown()
    }

    // MARK: - Tool Catalog

    public static func toolDefinitions() -> [[String: Any]] {
        [
            [
                "name": "topograph_workspace_catalog",
                "description": "Scan a Topograph workspace folder and return common/, root sandbox/, and module canonical vs sandbox files, optional README frontmatter, paired baselines, and Git provenance.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "workspace_path": ["type": "string", "description": "Absolute path to the workspace folder."],
                        "module": ["type": "string", "description": "Optional module folder name filter."],
                        "include_git": ["type": "boolean", "description": "Include latest Git commit & promotion flags (default true)."]
                    ],
                    "required": ["workspace_path"]
                ]
            ],
            [
                "name": "topograph_git_provenance",
                "description": "Inspect exact Git commit provenance for a file (latest commit SHA, author, ISO date, subject, body, latest sandbox promote commit, and whether the file is promoted ahead of code).",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "file_path": ["type": "string", "description": "Absolute path to the tracked file."],
                        "workspace_path": ["type": "string", "description": "Optional workspace/repository root path."],
                        "limit": ["type": "integer", "description": "Max recent commits to return (default 15)."]
                    ],
                    "required": ["file_path"]
                ]
            ],
            [
                "name": "topograph_validate",
                "description": "Validate a single diagram/spec file or lint an entire workspace directory (syntax, design-code, standalone/smetana rules, SQL PK/FK, OpenAPI $ref, broken Markdown links).",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "path": ["type": "string", "description": "Absolute path to a file or workspace directory."],
                        "lint": ["type": "boolean", "description": "Run workspace lint rules on a single file (default true)."],
                        "strict": ["type": "boolean", "description": "Treat warnings as failures (default false)."]
                    ],
                    "required": ["path"]
                ]
            ],
            [
                "name": "topograph_render",
                "description": "Render a PlantUML diagram to SVG, PNG, or JPEG file (or inline SVG string) using Topograph's bundled offline engine.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "input_path": ["type": "string", "description": "Absolute path to a .puml file."],
                        "code": ["type": "string", "description": "Inline PlantUML source (alternative to input_path)."],
                        "output_path": ["type": "string", "description": "Optional output file path. Required for png/jpeg unless return_svg is true."],
                        "format": ["type": "string", "enum": ["svg", "png", "jpeg"], "description": "Output format (default svg)."],
                        "scale": ["type": "number", "description": "Scale multiplier 1.0-8.0 (default 2.0)."]
                    ]
                ]
            ],
            [
                "name": "topograph_diff",
                "description": "Run Topograph's structured diff engine on two files, OR pass sandbox_path + workspace_path to auto-compare against the parent module baseline.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "base_path": ["type": "string", "description": "Absolute path to base/old file."],
                        "target_path": ["type": "string", "description": "Absolute path to target/new file."],
                        "sandbox_path": ["type": "string", "description": "Absolute path to a file inside <module>/<sandbox>/ to auto-pair against <module>/<file>."],
                        "workspace_path": ["type": "string", "description": "Workspace root path (used with sandbox_path)."],
                        "format": ["type": "string", "enum": ["json", "markdown"], "description": "Summary format (default json)."]
                    ]
                ]
            ],
            [
                "name": "topograph_promote_sandbox",
                "description": "Promote one or more files from <module>/<sandbox>/ into <module>/ (preserving the sandbox folder) and optionally create an atomic Git commit promote(<module>): ... with Promoted-From trailer.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "workspace_path": ["type": "string", "description": "Absolute path to workspace root."],
                        "paths": [
                            "type": "array",
                            "items": ["type": "string"],
                            "description": "Absolute paths to sandbox files or directories to promote."
                        ],
                        "summary": ["type": "string", "description": "Short commit summary without promote() prefix."],
                        "create_commit": ["type": "boolean", "description": "Create atomic Git promotion commit (default true)."]
                    ],
                    "required": ["workspace_path", "paths"]
                ]
            ],
            [
                "name": "topograph_impact_map",
                "description": "Return cross-file and cross-module dependency edges (Markdown links, PlantUML includes, BPMN CallActivities, SQL FKs, sandbox overrides) for a workspace or single file.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "workspace_path": ["type": "string", "description": "Absolute path to workspace root."],
                        "file_path": ["type": "string", "description": "Optional absolute or relative path to focus dependencies/dependents on."]
                    ],
                    "required": ["workspace_path"]
                ]
            ],
            [
                "name": "topograph_extract_ddl",
                "description": "Extract PostgreSQL DDL from an EF Core *ModelSnapshot.cs file or migrations directory.",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "input_path": ["type": "string", "description": "Absolute path to snapshot file or migrations directory."],
                        "output_path": ["type": "string", "description": "Optional output .sql path."],
                        "idempotent": ["type": "boolean", "description": "Emit idempotent SQL guards (default true)."]
                    ],
                    "required": ["input_path"]
                ]
            ],
            [
                "name": "topograph_openapi_to_puml",
                "description": "Convert an OpenAPI 3.x / Swagger 2.0 JSON or YAML specification into a standalone PlantUML overview diagram (endpoints grouped by tag + schema entities).",
                "inputSchema": [
                    "type": "object",
                    "properties": [
                        "input_path": ["type": "string", "description": "Absolute path to OpenAPI JSON or YAML file."],
                        "workspace_path": ["type": "string", "description": "Optional workspace root to apply matching design-code template."],
                        "include_smetana": ["type": "boolean", "description": "Include !pragma layout smetana (default true)."]
                    ],
                    "required": ["input_path"]
                ]
            ],
            [
                "name": "topograph_templates",
                "description": "List all built-in and custom Topograph starter templates.",
                "inputSchema": [
                    "type": "object",
                    "properties": [:]
                ]
            ]
        ]
    }

    // MARK: - Tool Dispatch

    private func callTool(name: String, arguments: [String: Any]) async -> [String: Any] {
        do {
            switch name {
            case "topograph_workspace_catalog":
                guard let wsPath = arguments["workspace_path"] as? String, !wsPath.isEmpty else {
                    return toolError("Missing required argument 'workspace_path'.")
                }
                let wsURL = expandURL(wsPath)
                let modFilter = arguments["module"] as? String
                let includeGit = (arguments["include_git"] as? Bool) ?? true
                let catalog = WorkspaceTopology.catalog(workspaceURL: wsURL, moduleFilter: modFilter, includeGit: includeGit)
                return toolJSON(catalog.toDictionary())

            case "topograph_git_provenance":
                guard let filePath = arguments["file_path"] as? String, !filePath.isEmpty else {
                    return toolError("Missing required argument 'file_path'.")
                }
                let fileURL = expandURL(filePath)
                let wsURL = (arguments["workspace_path"] as? String).map(expandURL) ?? fileURL.deletingLastPathComponent()
                let limit = (arguments["limit"] as? Int) ?? 15
                let snap = GitService.inspectRepository(workspaceURL: wsURL, maxCommits: 5)
                guard snap.isGitRepo, let repoRoot = snap.repoRootURL else {
                    return toolError("'\(wsURL.path)' is not inside a Git repository.")
                }
                guard let prov = GitService.fileProvenance(fileURL: fileURL, repoRootURL: repoRoot, maxCommits: limit) else {
                    return toolError("Could not resolve Git provenance for '\(fileURL.path)'.")
                }
                let mapCommit: (GitDetailedCommit) -> [String: Any] = { c in
                    [
                        "hash": c.hash,
                        "shortHash": c.shortHash,
                        "authorName": c.authorName,
                        "isoDate": c.isoDate,
                        "relativeDate": c.relativeDate,
                        "subject": c.subject,
                        "body": c.body,
                        "isPromoteCommit": c.isPromoteCommit,
                        "promotedFrom": c.promotedFrom as Any
                    ]
                }
                var payload: [String: Any] = [
                    "ok": true,
                    "relativePath": prov.relativePath,
                    "branch": snap.branchName,
                    "isPromotedAhead": prov.isPromotedAhead,
                    "recentCommits": prov.recentCommits.map(mapCommit)
                ]
                if let ws = prov.workingStatus { payload["workingStatus"] = ws.rawValue }
                if let latest = prov.latestCommit { payload["latestCommit"] = mapCommit(latest) }
                if let promote = prov.latestPromoteCommit { payload["latestPromoteCommit"] = mapCommit(promote) }
                return toolJSON(payload)

            case "topograph_validate":
                guard let path = arguments["path"] as? String, !path.isEmpty else {
                    return toolError("Missing required argument 'path'.")
                }
                let url = expandURL(path)
                let runLint = (arguments["lint"] as? Bool) ?? true
                let strict = (arguments["strict"] as? Bool) ?? false
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else {
                    return toolError("Path does not exist: \(url.path)")
                }
                if isDir.boolValue {
                    let scan = WorkspaceScanner.scan(rootURL: url)
                    let (cfg, _) = TopographLintConfig.load(workspaceURL: url)
                    let files = WorkspaceLintEngine.collectFiles(from: scan.rootNode, ignoredPaths: cfg.ignoredPaths)
                    let report = WorkspaceLintEngine.lintWorkspace(rootURL: url, files: files, config: cfg)
                    let failed = report.errorCount > 0 || (strict && report.warningCount > 0)
                    return toolJSON([
                        "ok": !failed,
                        "mode": "workspace-lint",
                        "workspacePath": report.workspacePath,
                        "scannedFiles": report.scannedFileCount,
                        "errorCount": report.errorCount,
                        "warningCount": report.warningCount,
                        "infoCount": report.infoCount,
                        "durationMs": report.durationMs,
                        "issues": report.issues.map { issue -> [String: Any] in
                            var d: [String: Any] = [
                                "ruleID": issue.ruleID,
                                "severity": issue.severity.rawValue,
                                "file": issue.relativePath,
                                "line": issue.line,
                                "message": issue.message
                            ]
                            if let s = issue.suggestion { d["suggestion"] = s }
                            return d
                        }
                    ], isError: false)
                }

                let content = try String(contentsOf: url, encoding: .utf8)
                let mode = BPMNSupport.detectMode(for: url, content: content)
                var syntaxError: DiagramSyntaxError?
                var width = 0
                var height = 0

                switch mode {
                case .plantUML:
                    let res = try await renderService.renderSVG(source: content, documentURL: url)
                    syntaxError = res.syntaxError
                    width = res.diagramWidth
                    height = res.diagramHeight
                case .bpmn:
                    syntaxError = BPMNXMLValidator.validate(content)
                case .mermaid:
                    syntaxError = MermaidValidator.validate(content)
                case .whiteboard:
                    syntaxError = WhiteboardXMLValidator.validate(content)
                case .sqlDDL:
                    syntaxError = SQLDDLValidator.validate(content)
                case .swagger:
                    syntaxError = SwaggerValidator.validate(content)
                case .jsonData:
                    let flavor = JSONDataSupport.detectFlavor(for: url, content: content)
                    syntaxError = JSONDataValidator.validate(content, url: url, flavor: flavor)
                case .markdown:
                    syntaxError = nil
                }

                var payload: [String: Any] = [
                    "ok": syntaxError == nil,
                    "valid": syntaxError == nil,
                    "mode": mode.rawValue,
                    "file": url.path,
                    "diagramWidth": width,
                    "diagramHeight": height
                ]
                if let err = syntaxError {
                    payload["syntaxError"] = ["line": err.line, "message": err.message]
                }
                if runLint {
                    let wsRoot = findWorkspaceRoot(startingFrom: url.deletingLastPathComponent())
                    let (cfg, _) = TopographLintConfig.load(workspaceURL: wsRoot)
                    let lintIssues = WorkspaceLintEngine.lintFile(url: url, content: content, workspaceRoot: wsRoot, config: cfg, detectedMode: mode)
                    let errs = lintIssues.filter { $0.severity == .error }.count
                    let warns = lintIssues.filter { $0.severity == .warning }.count
                    payload["lintErrorCount"] = errs
                    payload["lintWarningCount"] = warns
                    payload["lintIssues"] = lintIssues.map { issue -> [String: Any] in
                        var d: [String: Any] = [
                            "ruleID": issue.ruleID,
                            "severity": issue.severity.rawValue,
                            "line": issue.line,
                            "message": issue.message
                        ]
                        if let s = issue.suggestion { d["suggestion"] = s }
                        return d
                    }
                    if errs > 0 || (strict && warns > 0) {
                        payload["ok"] = false
                    }
                }
                return toolJSON(payload)

            case "topograph_render":
                let inputPath = arguments["input_path"] as? String
                let code = arguments["code"] as? String
                guard inputPath != nil || code != nil else {
                    return toolError("Provide either 'input_path' or 'code'.")
                }
                let docURL = inputPath.map(expandURL)
                let source = try code ?? String(contentsOf: docURL!, encoding: .utf8)
                let format = (arguments["format"] as? String ?? "svg").lowercased()
                let scale = (arguments["scale"] as? Double) ?? 2.0
                let outputPath = arguments["output_path"] as? String

                if format == "svg" {
                    let res = try await renderService.renderSVG(source: source, documentURL: docURL)
                    if let err = res.syntaxError {
                        return toolJSON(["ok": false, "syntaxError": ["line": err.line, "message": err.message]], isError: true)
                    }
                    if let outputPath, !outputPath.isEmpty {
                        let outURL = expandURL(outputPath)
                        try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try res.svgData.write(to: outURL, options: .atomic)
                        return toolJSON([
                            "ok": true,
                            "format": "svg",
                            "outputPath": outURL.path,
                            "diagramWidth": res.diagramWidth,
                            "diagramHeight": res.diagramHeight,
                            "bytes": res.svgData.count
                        ])
                    }
                    return toolJSON([
                        "ok": true,
                        "format": "svg",
                        "diagramWidth": res.diagramWidth,
                        "diagramHeight": res.diagramHeight,
                        "svg": res.svgString
                    ])
                } else if format == "png" || format == "jpeg" {
                    guard let outputPath, !outputPath.isEmpty else {
                        return toolError("'output_path' is required when format is '\(format)'.")
                    }
                    let outURL = expandURL(outputPath)
                    try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                    if format == "png" {
                        let res = try await renderService.exportHighResPNG(source: source, baseWidth: 0, sizingMode: .scaleMultiplier(scale), documentURL: docURL)
                        try res.pngData.write(to: outURL, options: .atomic)
                        return toolJSON(["ok": true, "format": "png", "outputPath": outURL.path, "pixelWidth": res.pixelWidth, "pixelHeight": res.pixelHeight, "bytes": res.pngData.count])
                    } else {
                        let bgHex = DiagramParamsSyncEngine.parse(from: source).canvasBackgroundColor ?? "#FFFFFF"
                        let res = try await renderService.exportHighResJPEG(source: source, baseWidth: 0, options: JPEGExportOptions(sizingMode: .scaleMultiplier(scale), quality: 0.95, backgroundColorHex: bgHex), documentURL: docURL)
                        try res.jpegData.write(to: outURL, options: .atomic)
                        return toolJSON(["ok": true, "format": "jpeg", "outputPath": outURL.path, "pixelWidth": res.pixelWidth, "pixelHeight": res.pixelHeight, "bytes": res.jpegData.count])
                    }
                } else {
                    return toolError("Unsupported format '\(format)'. Expected svg, png, or jpeg.")
                }

            case "topograph_diff":
                let outFormat = (arguments["format"] as? String ?? "json").lowercased()
                let baseURL: URL
                let targetURL: URL
                if let sandboxPath = arguments["sandbox_path"] as? String, !sandboxPath.isEmpty {
                    let sURL = expandURL(sandboxPath)
                    let wsURL = (arguments["workspace_path"] as? String).map(expandURL)
                        ?? findWorkspaceRoot(startingFrom: sURL.deletingLastPathComponent())
                    let (cfg, _) = TopographLintConfig.load(workspaceURL: wsURL)
                    guard let counterpart = WorkspaceTopology.counterpartURL(for: sURL, workspaceURL: wsURL, config: cfg),
                          counterpart.isSandboxToCanonical else {
                        return toolError("'\(sandboxPath)' is not inside a module sandbox folder (<module>/\(cfg.sandboxFolderName)/<file>).")
                    }
                    guard counterpart.exists else {
                        let targetSource = try String(contentsOf: sURL, encoding: .utf8)
                        let mode = BPMNSupport.detectMode(for: sURL, content: targetSource)
                        let res = TopographDiffRunner.diffSources(
                            baseSource: "",
                            targetSource: targetSource,
                            baseLabel: "\(counterpart.relativePath) (new — no baseline)",
                            targetLabel: sURL.lastPathComponent,
                            mode: mode
                        )
                        return outFormat == "markdown" ? toolText(res.toMarkdown()) : toolJSON(res.toDictionary())
                    }
                    baseURL = counterpart.url
                    targetURL = sURL
                } else if let bp = arguments["base_path"] as? String, let tp = arguments["target_path"] as? String {
                    baseURL = expandURL(bp)
                    targetURL = expandURL(tp)
                } else {
                    return toolError("Provide either ('base_path' and 'target_path') or 'sandbox_path'.")
                }
                let res = try TopographDiffRunner.diffFiles(baseURL: baseURL, targetURL: targetURL)
                return outFormat == "markdown" ? toolText(res.toMarkdown()) : toolJSON(res.toDictionary())

            case "topograph_promote_sandbox":
                guard let wsPath = arguments["workspace_path"] as? String, !wsPath.isEmpty,
                      let paths = arguments["paths"] as? [String], !paths.isEmpty else {
                    return toolError("Missing required arguments 'workspace_path' and 'paths'.")
                }
                let wsURL = expandURL(wsPath)
                let (cfg, _) = TopographLintConfig.load(workspaceURL: wsURL)
                let urls = paths.map { p -> URL in
                    let expanded = (p as NSString).expandingTildeInPath
                    return expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded).standardizedFileURL : wsURL.appendingPathComponent(expanded).standardizedFileURL
                }
                let summary = arguments["summary"] as? String
                let createCommit = (arguments["create_commit"] as? Bool) ?? true
                let result = try GitService.promoteSandboxFiles(
                    sandboxFileURLs: urls,
                    workspaceRoot: wsURL,
                    sandboxFolderName: cfg.sandboxFolderName,
                    summary: summary,
                    createCommit: createCommit
                )
                var payload: [String: Any] = [
                    "ok": true,
                    "promotedCount": result.promotedFiles.count,
                    "promotedFiles": result.promotedFiles.map { pair in
                        [
                            "from": pair.sourceRelativePath,
                            "to": pair.destinationRelativePath,
                            "module": pair.moduleName,
                            "replacedExistingBaseline": pair.replacedExistingBaseline
                        ]
                    },
                    "warnings": result.warnings
                ]
                if let h = result.commitHash { payload["commitHash"] = h }
                if let sh = result.commitShortHash { payload["commitShortHash"] = sh }
                if let s = result.commitSubject { payload["commitSubject"] = s }
                return toolJSON(payload)

            case "topograph_impact_map":
                guard let wsPath = arguments["workspace_path"] as? String, !wsPath.isEmpty else {
                    return toolError("Missing required argument 'workspace_path'.")
                }
                let wsURL = expandURL(wsPath)
                let graph = WorkspaceImpactEngine.buildGraph(workspaceURL: wsURL)
                if let focusPath = arguments["file_path"] as? String, !focusPath.isEmpty {
                    let trimmedFocus = focusPath.trimmingCharacters(in: .whitespaces)
                    let wsPrefix = wsURL.path.hasSuffix("/") ? wsURL.path : wsURL.path + "/"
                    let relFocus = trimmedFocus.hasPrefix(wsPrefix) ? String(trimmedFocus.dropFirst(wsPrefix.count)) : trimmedFocus
                    let sub = graph.neighborhood(around: relFocus, maxHops: 2)
                    var dict = sub.toDictionary()
                    dict["ok"] = true
                    dict["focusFile"] = relFocus
                    dict["upstreamCount"] = graph.upstreamDependents(of: relFocus).count
                    dict["downstreamCount"] = graph.downstreamDependencies(of: relFocus).count
                    return toolJSON(dict)
                }
                var dict = graph.toDictionary()
                dict["ok"] = true
                return toolJSON(dict)

            case "topograph_openapi_to_puml":
                guard let inputPath = arguments["input_path"] as? String, !inputPath.isEmpty else {
                    return toolError("Missing required argument 'input_path'.")
                }
                let inputURL = expandURL(inputPath)
                let specSource = try String(contentsOf: inputURL, encoding: .utf8)
                let includeSmetana = (arguments["include_smetana"] as? Bool) ?? true
                var designTpl: String?
                if let wsPath = arguments["workspace_path"] as? String, !wsPath.isEmpty {
                    let wsURL = expandURL(wsPath)
                    let (cfg, _) = TopographLintConfig.load(workspaceURL: wsURL)
                    if let tplURL = WorkspaceTopology.resolveDesignCodeTemplate(forPlantUMLSource: "class Endpoint", workspaceURL: wsURL, config: cfg) {
                        designTpl = try? String(contentsOf: tplURL, encoding: .utf8)
                    }
                }
                let puml = try OpenAPIToPlantUMLConverter.convert(
                    specSource: specSource,
                    designCodeTemplateSource: designTpl,
                    includeSmetana: includeSmetana
                )
                return toolText(puml)

            case "topograph_extract_ddl":
                guard let inputPath = arguments["input_path"] as? String, !inputPath.isEmpty else {
                    return toolError("Missing required argument 'input_path'.")
                }
                let inputURL = expandURL(inputPath)
                let idempotent = (arguments["idempotent"] as? Bool) ?? true
                let res = try EFMigrationExtractor.extract(from: inputURL, idempotent: idempotent)
                if let outPath = arguments["output_path"] as? String, !outPath.isEmpty {
                    let outURL = expandURL(outPath)
                    try FileManager.default.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try res.sql.write(to: outURL, atomically: true, encoding: .utf8)
                    return toolJSON([
                        "ok": true,
                        "outputPath": outURL.path,
                        "tableCount": res.tableCount,
                        "relationCount": res.relationCount,
                        "enumCount": res.enumCount
                    ])
                }
                return toolJSON([
                    "ok": true,
                    "tableCount": res.tableCount,
                    "relationCount": res.relationCount,
                    "enumCount": res.enumCount,
                    "sql": res.sql
                ])

            case "topograph_templates":
                let store = TemplateStore()
                let list = store.loadTemplates().map { tpl in
                    [
                        "id": tpl.id,
                        "name": tpl.name,
                        "kind": tpl.kind.rawValue,
                        "isBuiltIn": tpl.isBuiltIn
                    ]
                }
                return toolJSON(["ok": true, "count": list.count, "templates": list])

            default:
                return toolError("Unknown tool '\(name)'.")
            }
        } catch {
            return toolError(error.localizedDescription)
        }
    }

    // MARK: - Helpers

    private func expandURL(_ path: String) -> URL {
        URL(fileURLWithPath: (path as NSString).expandingTildeInPath).standardizedFileURL
    }

    private func findWorkspaceRoot(startingFrom dir: URL) -> URL {
        let fm = FileManager.default
        var cur = dir.standardizedFileURL
        for _ in 0..<8 {
            if fm.fileExists(atPath: cur.appendingPathComponent(TopographLintConfig.configFilename).path)
                || fm.fileExists(atPath: cur.appendingPathComponent(".git").path) {
                return cur
            }
            let parent = cur.deletingLastPathComponent()
            if parent.path == cur.path { break }
            cur = parent
        }
        return dir.standardizedFileURL
    }

    private func toolJSON(_ object: [String: Any], isError: Bool = false) -> [String: Any] {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])) ?? Data("{}".utf8)
        let text = String(data: data, encoding: .utf8) ?? "{}"
        return [
            "content": [["type": "text", "text": text]],
            "isError": isError
        ]
    }

    private func toolText(_ text: String, isError: Bool = false) -> [String: Any] {
        [
            "content": [["type": "text", "text": text]],
            "isError": isError
        ]
    }

    private func toolError(_ message: String) -> [String: Any] {
        toolText("Error: \(message)", isError: true)
    }

    private func makeResultResponse(id: Any, result: [String: Any]) -> Data {
        let payload: [String: Any] = ["jsonrpc": "2.0", "id": id, "result": result]
        return (try? JSONSerialization.data(withJSONObject: payload, options: [])) ?? Data()
    }

    private func makeErrorResponse(id: Any, code: Int, message: String) -> Data {
        let payload: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id,
            "error": ["code": code, "message": message]
        ]
        return (try? JSONSerialization.data(withJSONObject: payload, options: [])) ?? Data()
    }

    private func writeResponseLine(_ data: Data) -> Bool {
        var line = data
        line.append(0x0A)
        do {
            try FileHandle.standardOutput.write(contentsOf: line)
            return true
        } catch {
            return false
        }
    }
}
