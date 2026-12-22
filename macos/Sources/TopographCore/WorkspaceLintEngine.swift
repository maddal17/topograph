import Foundation

public enum WorkspaceLintSeverity: String, Codable, Sendable, CaseIterable, Comparable {
    case error
    case warning
    case info

    private var sortRank: Int {
        switch self {
        case .error: return 0
        case .warning: return 1
        case .info: return 2
        }
    }

    public static func < (lhs: WorkspaceLintSeverity, rhs: WorkspaceLintSeverity) -> Bool {
        lhs.sortRank < rhs.sortRank
    }

    public var displayName: String {
        switch self {
        case .error: return "Error"
        case .warning: return "Warning"
        case .info: return "Info"
        }
    }
}

public struct TopographLintConfig: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var checkPlantUMLIncludes: Bool
    public var checkBPMNCallActivities: Bool
    public var checkSQLPrimaryKeys: Bool
    public var checkSQLForeignKeyIndexes: Bool
    public var checkOpenAPIRefs: Bool
    public var plantUMLRequiredFont: String?
    public var plantUMLRequireTitle: Bool
    public var plantUMLDisallowHandwritten: Bool
    public var ignoredPaths: [String]

    public init(
        enabled: Bool = true,
        checkPlantUMLIncludes: Bool = true,
        checkBPMNCallActivities: Bool = true,
        checkSQLPrimaryKeys: Bool = true,
        checkSQLForeignKeyIndexes: Bool = true,
        checkOpenAPIRefs: Bool = true,
        plantUMLRequiredFont: String? = nil,
        plantUMLRequireTitle: Bool = false,
        plantUMLDisallowHandwritten: Bool = false,
        ignoredPaths: [String] = [".git", "node_modules", ".build", "dist", "bin", "obj"]
    ) {
        self.enabled = enabled
        self.checkPlantUMLIncludes = checkPlantUMLIncludes
        self.checkBPMNCallActivities = checkBPMNCallActivities
        self.checkSQLPrimaryKeys = checkSQLPrimaryKeys
        self.checkSQLForeignKeyIndexes = checkSQLForeignKeyIndexes
        self.checkOpenAPIRefs = checkOpenAPIRefs
        self.plantUMLRequiredFont = plantUMLRequiredFont
        self.plantUMLRequireTitle = plantUMLRequireTitle
        self.plantUMLDisallowHandwritten = plantUMLDisallowHandwritten
        self.ignoredPaths = ignoredPaths
    }

    private enum CodingKeys: String, CodingKey {
        case enabled
        case checkPlantUMLIncludes
        case checkBPMNCallActivities
        case checkSQLPrimaryKeys
        case checkSQLForeignKeyIndexes
        case checkOpenAPIRefs
        case plantUMLRequiredFont
        case plantUMLRequireTitle
        case plantUMLDisallowHandwritten
        case ignoredPaths
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        self.checkPlantUMLIncludes = try c.decodeIfPresent(Bool.self, forKey: .checkPlantUMLIncludes) ?? true
        self.checkBPMNCallActivities = try c.decodeIfPresent(Bool.self, forKey: .checkBPMNCallActivities) ?? true
        self.checkSQLPrimaryKeys = try c.decodeIfPresent(Bool.self, forKey: .checkSQLPrimaryKeys) ?? true
        self.checkSQLForeignKeyIndexes = try c.decodeIfPresent(Bool.self, forKey: .checkSQLForeignKeyIndexes) ?? true
        self.checkOpenAPIRefs = try c.decodeIfPresent(Bool.self, forKey: .checkOpenAPIRefs) ?? true
        self.plantUMLRequiredFont = try c.decodeIfPresent(String.self, forKey: .plantUMLRequiredFont)
        self.plantUMLRequireTitle = try c.decodeIfPresent(Bool.self, forKey: .plantUMLRequireTitle) ?? false
        self.plantUMLDisallowHandwritten = try c.decodeIfPresent(Bool.self, forKey: .plantUMLDisallowHandwritten) ?? false
        self.ignoredPaths = try c.decodeIfPresent([String].self, forKey: .ignoredPaths)
            ?? [".git", "node_modules", ".build", "dist", "bin", "obj"]
    }

    public static let configFilename = ".topograph.json"

    public static func load(workspaceURL: URL?) -> (config: TopographLintConfig, configFileURL: URL?) {
        guard let workspaceURL else { return (TopographLintConfig(), nil) }
        let candidate = workspaceURL.appendingPathComponent(configFilename)
        guard FileManager.default.fileExists(atPath: candidate.path),
              let data = try? Data(contentsOf: candidate) else {
            return (TopographLintConfig(), nil)
        }
        if let decoded = try? JSONDecoder().decode(TopographLintConfig.self, from: data) {
            return (decoded, candidate)
        }
        return (TopographLintConfig(), candidate)
    }

    public static let sampleConfigJSON = """
    {
      "enabled": true,
      "checkPlantUMLIncludes": true,
      "checkBPMNCallActivities": true,
      "checkSQLPrimaryKeys": true,
      "checkSQLForeignKeyIndexes": true,
      "checkOpenAPIRefs": true,
      "plantUMLRequiredFont": null,
      "plantUMLRequireTitle": false,
      "plantUMLDisallowHandwritten": false,
      "ignoredPaths": [".git", "node_modules", ".build", "dist", "bin", "obj"]
    }
    """
}

public struct WorkspaceLintIssue: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let ruleID: String
    public let severity: WorkspaceLintSeverity
    public let filePath: String
    public let relativePath: String
    public let line: Int
    public let message: String
    public let suggestion: String?

    public init(
        id: String,
        ruleID: String,
        severity: WorkspaceLintSeverity,
        filePath: String,
        relativePath: String,
        line: Int,
        message: String,
        suggestion: String? = nil
    ) {
        self.id = id
        self.ruleID = ruleID
        self.severity = severity
        self.filePath = filePath
        self.relativePath = relativePath
        self.line = line
        self.message = message
        self.suggestion = suggestion
    }
}

public struct WorkspaceLintReport: Codable, Sendable, Equatable {
    public let workspacePath: String
    public let configPath: String?
    public let scannedFileCount: Int
    public let issues: [WorkspaceLintIssue]
    public let errorCount: Int
    public let warningCount: Int
    public let infoCount: Int
    public let durationMs: Int

    public init(
        workspacePath: String,
        configPath: String?,
        scannedFileCount: Int,
        issues: [WorkspaceLintIssue],
        durationMs: Int
    ) {
        self.workspacePath = workspacePath
        self.configPath = configPath
        self.scannedFileCount = scannedFileCount
        self.issues = issues
        self.errorCount = issues.filter { $0.severity == .error }.count
        self.warningCount = issues.filter { $0.severity == .warning }.count
        self.infoCount = issues.filter { $0.severity == .info }.count
        self.durationMs = durationMs
    }
}

public enum WorkspaceLintEngine {
    private static let includeDirectiveRegex = try! NSRegularExpression(
        pattern: #"^\s*!(?:include|include_once|include_many)\s+(.+?)\s*$"#,
        options: [.caseInsensitive]
    )
    private static let bpmnProcessIDRegex = try! NSRegularExpression(
        pattern: #"<(?:[A-Za-z0-9_]+:)?process\b[^>]*\bid\s*=\s*["']([^"']+)["']"#,
        options: [.caseInsensitive]
    )
    private static let bpmnCallActivityRegex = try! NSRegularExpression(
        pattern: #"<(?:[A-Za-z0-9_]+:)?callActivity\b[^>]*\bcalledElement\s*=\s*["']([^"']+)["']"#,
        options: [.caseInsensitive]
    )
    private static let plantUMLFontRegex = try! NSRegularExpression(
        pattern: #"(?im)^\s*skinparam\s+defaultFontName\s+["']?([^"'\r\n]+)["']?"#
    )
    private static let plantUMLTitleRegex = try! NSRegularExpression(
        pattern: #"(?im)^\s*title\s+.+$"#
    )
    private static let plantUMLHandwrittenRegex = try! NSRegularExpression(
        pattern: #"(?im)^\s*skinparam\s+handwritten\s+true\b"#
    )

    public static func collectFiles(from rootNode: FileTreeNode, ignoredPaths: [String] = []) -> [URL] {
        var urls: [URL] = []
        let ignoredSet = Set(ignoredPaths)
        func walk(_ node: FileTreeNode) {
            if ignoredSet.contains(node.name) { return }
            if node.isDirectory {
                for child in node.children {
                    walk(child)
                }
            } else if node.isEditableText {
                urls.append(node.url)
            }
        }
        walk(rootNode)
        return urls
    }

    public static func lintWorkspace(
        rootURL: URL,
        files: [URL],
        unsavedOverrides: [String: String] = [:],
        config overrideConfig: TopographLintConfig? = nil
    ) -> WorkspaceLintReport {
        let start = DispatchTime.now()
        let loaded = TopographLintConfig.load(workspaceURL: rootURL)
        let config = overrideConfig ?? loaded.config

        guard config.enabled else {
            let elapsed = Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
            return WorkspaceLintReport(
                workspacePath: rootURL.path,
                configPath: loaded.configFileURL?.path,
                scannedFileCount: 0,
                issues: [],
                durationMs: elapsed
            )
        }

        // Load file contents once (respecting unsaved buffers)
        var fileEntries: [(url: URL, content: String, mode: DiagramDocumentMode)] = []
        var knownBPMNProcessIDs = Set<String>()
        let ignoredSet = Set(config.ignoredPaths)
        let rootPath = rootURL.standardizedFileURL.path

        for url in files {
            let standardized = url.standardizedFileURL
            let rel = relativePath(for: standardized, rootPath: rootPath)
            let parts = rel.split(separator: "/").map(String.init)
            if parts.contains(where: { ignoredSet.contains($0) }) { continue }

            let canonical = WorkspaceScanner.canonicalPath(for: standardized)
            let content: String
            if let override = unsavedOverrides[canonical] {
                content = override
            } else if let disk = try? String(contentsOf: standardized, encoding: .utf8) {
                content = disk
            } else {
                continue
            }

            let mode = BPMNSupport.detectMode(for: standardized, content: content)
            guard mode == .plantUML || mode == .bpmn || mode == .sqlDDL || mode == .swagger else {
                continue
            }
            if mode == .bpmn {
                for pid in extractBPMNProcessIDs(from: content) {
                    knownBPMNProcessIDs.insert(pid)
                }
            }
            fileEntries.append((standardized, content, mode))
        }

        var allIssues: [WorkspaceLintIssue] = []
        for entry in fileEntries {
            let fileIssues = lintFile(
                url: entry.url,
                content: entry.content,
                workspaceRoot: rootURL,
                knownBPMNProcessIDs: knownBPMNProcessIDs,
                config: config,
                detectedMode: entry.mode
            )
            allIssues.append(contentsOf: fileIssues)
        }

        allIssues.sort { lhs, rhs in
            if lhs.severity != rhs.severity { return lhs.severity < rhs.severity }
            if lhs.relativePath != rhs.relativePath {
                return lhs.relativePath.localizedStandardCompare(rhs.relativePath) == .orderedAscending
            }
            return lhs.line < rhs.line
        }

        let elapsed = Int((DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000)
        return WorkspaceLintReport(
            workspacePath: rootURL.path,
            configPath: loaded.configFileURL?.path,
            scannedFileCount: fileEntries.count,
            issues: allIssues,
            durationMs: elapsed
        )
    }

    public static func lintFile(
        url: URL,
        content: String,
        workspaceRoot: URL?,
        knownBPMNProcessIDs: Set<String> = [],
        config: TopographLintConfig = TopographLintConfig(),
        detectedMode: DiagramDocumentMode? = nil
    ) -> [WorkspaceLintIssue] {
        guard config.enabled else { return [] }
        let standardized = url.standardizedFileURL
        let rootPath = workspaceRoot?.standardizedFileURL.path
        let rel = rootPath.map { relativePath(for: standardized, rootPath: $0) } ?? standardized.lastPathComponent
        let mode = detectedMode ?? BPMNSupport.detectMode(for: standardized, content: content)

        switch mode {
        case .plantUML:
            return lintPlantUML(url: standardized, rel: rel, content: content, workspaceRoot: workspaceRoot, config: config)
        case .bpmn:
            guard config.checkBPMNCallActivities else { return [] }
            let localIDs = knownBPMNProcessIDs.union(extractBPMNProcessIDs(from: content))
            return lintBPMN(url: standardized, rel: rel, content: content, knownProcessIDs: localIDs)
        case .sqlDDL:
            return lintSQL(url: standardized, rel: rel, content: content, config: config)
        case .swagger:
            guard config.checkOpenAPIRefs else { return [] }
            return lintOpenAPI(url: standardized, rel: rel, content: content)
        default:
            return []
        }
    }

    // MARK: - PlantUML Rules

    private static func lintPlantUML(
        url: URL,
        rel: String,
        content: String,
        workspaceRoot: URL?,
        config: TopographLintConfig
    ) -> [WorkspaceLintIssue] {
        var issues: [WorkspaceLintIssue] = []
        let lines = content.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        let fileDir = url.deletingLastPathComponent()

        if config.checkPlantUMLIncludes {
            for (idx, line) in lines.enumerated() {
                let ns = line as NSString
                let range = NSRange(location: 0, length: ns.length)
                guard let m = includeDirectiveRegex.firstMatch(in: line, range: range),
                      m.numberOfRanges >= 2 else { continue }
                var rawTarget = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
                if rawTarget.isEmpty { continue }

                // Skip PlantUML stdlib (<...>) and remote URLs
                if rawTarget.hasPrefix("<") && rawTarget.contains(">") { continue }
                let lower = rawTarget.lowercased()
                if lower.hasPrefix("http://") || lower.hasPrefix("https://") { continue }

                // Strip quotes and trailing inline comment if present
                if rawTarget.hasPrefix("\"") {
                    if let closeQuote = rawTarget.dropFirst().firstIndex(of: "\"") {
                        rawTarget = String(rawTarget[rawTarget.index(after: rawTarget.startIndex)..<closeQuote])
                    }
                } else if let commentIdx = rawTarget.range(of: " '") {
                    rawTarget = String(rawTarget[..<commentIdx.lowerBound]).trimmingCharacters(in: .whitespaces)
                }

                // Strip PlantUML section/sub-id suffix (`path/to/file.puml!SectionName`)
                if let bangIdx = rawTarget.firstIndex(of: "!") {
                    rawTarget = String(rawTarget[..<bangIdx])
                }
                if rawTarget.isEmpty || rawTarget.contains("$") { continue }

                let relativeCandidate = fileDir.appendingPathComponent(rawTarget).standardizedFileURL
                let rootCandidate = workspaceRoot?.appendingPathComponent(rawTarget).standardizedFileURL
                let exists = FileManager.default.fileExists(atPath: relativeCandidate.path)
                    || (rootCandidate.map { FileManager.default.fileExists(atPath: $0.path) } ?? false)
                if !exists {
                    issues.append(WorkspaceLintIssue(
                        id: "puml-inc:\(rel):\(idx + 1):\(rawTarget)",
                        ruleID: "puml-broken-include",
                        severity: .error,
                        filePath: url.path,
                        relativePath: rel,
                        line: idx + 1,
                        message: "Cannot resolve !include target '\(rawTarget)'.",
                        suggestion: "Verify the path relative to \(fileDir.lastPathComponent)/ or the workspace root."
                    ))
                }
            }
        }

        // Opt-in design-code rules from .topograph.json
        let fullRange = NSRange(location: 0, length: (content as NSString).length)
        if let requiredFont = config.plantUMLRequiredFont?.trimmingCharacters(in: .whitespacesAndNewlines),
           !requiredFont.isEmpty {
            let matches = plantUMLFontRegex.matches(in: content, range: fullRange)
            let ns = content as NSString
            let hasMatchingFont = matches.contains { m in
                guard m.numberOfRanges >= 2 else { return false }
                let font = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
                return font.caseInsensitiveCompare(requiredFont) == .orderedSame
            }
            if !hasMatchingFont {
                issues.append(WorkspaceLintIssue(
                    id: "puml-font:\(rel)",
                    ruleID: "puml-design-code",
                    severity: .warning,
                    filePath: url.path,
                    relativePath: rel,
                    line: 1,
                    message: "Missing required font 'skinparam defaultFontName \(requiredFont)'.",
                    suggestion: "Add `skinparam defaultFontName \(requiredFont)` to match your workspace design code."
                ))
            }
        }

        if config.plantUMLRequireTitle {
            if plantUMLTitleRegex.firstMatch(in: content, range: fullRange) == nil {
                issues.append(WorkspaceLintIssue(
                    id: "puml-title:\(rel)",
                    ruleID: "puml-design-code",
                    severity: .warning,
                    filePath: url.path,
                    relativePath: rel,
                    line: 1,
                    message: "Diagram is missing a 'title' directive.",
                    suggestion: "Add a descriptive `title ...` line near the top of the diagram."
                ))
            }
        }

        if config.plantUMLDisallowHandwritten {
            if let m = plantUMLHandwrittenRegex.firstMatch(in: content, range: fullRange) {
                let lineNum = lineNumber(atUTF16Offset: m.range.location, in: content)
                issues.append(WorkspaceLintIssue(
                    id: "puml-hand:\(rel):\(lineNum)",
                    ruleID: "puml-design-code",
                    severity: .warning,
                    filePath: url.path,
                    relativePath: rel,
                    line: lineNum,
                    message: "Handwritten style is disallowed by workspace design code.",
                    suggestion: "Remove `skinparam handwritten true`."
                ))
            }
        }

        return issues
    }

    // MARK: - BPMN Rules

    private static func extractBPMNProcessIDs(from xml: String) -> Set<String> {
        let ns = xml as NSString
        let matches = bpmnProcessIDRegex.matches(in: xml, range: NSRange(location: 0, length: ns.length))
        var ids = Set<String>()
        for m in matches where m.numberOfRanges >= 2 {
            ids.insert(ns.substring(with: m.range(at: 1)))
        }
        return ids
    }

    private static func lintBPMN(
        url: URL,
        rel: String,
        content: String,
        knownProcessIDs: Set<String>
    ) -> [WorkspaceLintIssue] {
        var issues: [WorkspaceLintIssue] = []
        let ns = content as NSString
        let matches = bpmnCallActivityRegex.matches(in: content, range: NSRange(location: 0, length: ns.length))
        for m in matches where m.numberOfRanges >= 2 {
            let called = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
            if called.isEmpty || called.contains("${") || called.contains("#{") { continue }
            if !knownProcessIDs.contains(called) {
                let lineNum = lineNumber(atUTF16Offset: m.range.location, in: content)
                issues.append(WorkspaceLintIssue(
                    id: "bpmn-call:\(rel):\(lineNum):\(called)",
                    ruleID: "bpmn-unresolved-call-activity",
                    severity: .warning,
                    filePath: url.path,
                    relativePath: rel,
                    line: lineNum,
                    message: "CallActivity target process '\(called)' was not found in the workspace.",
                    suggestion: "Ensure a BPMN file in this workspace defines `<bpmn:process id=\"\(called)\">`."
                ))
            }
        }
        return issues
    }

    // MARK: - SQL / DBML Rules

    private static func lintSQL(
        url: URL,
        rel: String,
        content: String,
        config: TopographLintConfig
    ) -> [WorkspaceLintIssue] {
        guard config.checkSQLPrimaryKeys || config.checkSQLForeignKeyIndexes else { return [] }
        let model = SQLSchemaParser.parse(content)
        guard !model.tables.isEmpty else { return [] }

        var issues: [WorkspaceLintIssue] = []
        for table in model.tables {
            let pkCols = Set(table.columns.filter(\.isPrimaryKey).map { $0.name.lowercased() })
            if config.checkSQLPrimaryKeys && pkCols.isEmpty {
                issues.append(WorkspaceLintIssue(
                    id: "sql-pk:\(rel):\(table.displayName)",
                    ruleID: "sql-missing-pk",
                    severity: .warning,
                    filePath: url.path,
                    relativePath: rel,
                    line: table.line,
                    message: "Table '\(table.displayName)' does not define a primary key.",
                    suggestion: "Add a `PRIMARY KEY` column or composite primary key constraint."
                ))
            }

            if config.checkSQLForeignKeyIndexes {
                let leadingIndexedCols = Set(table.indexes.compactMap { $0.columns.first?.lowercased() })
                for fk in table.foreignKeys {
                    let src = fk.sourceColumn.lowercased()
                    if !pkCols.contains(src) && !leadingIndexedCols.contains(src) {
                        issues.append(WorkspaceLintIssue(
                            id: "sql-fk-idx:\(rel):\(table.displayName).\(fk.sourceColumn)",
                            ruleID: "sql-unindexed-fk",
                            severity: .warning,
                            filePath: url.path,
                            relativePath: rel,
                            line: fk.line,
                            message: "Foreign key '\(table.displayName).\(fk.sourceColumn)' is not indexed.",
                            suggestion: "Add `CREATE INDEX idx_\(table.name)_\(fk.sourceColumn) ON \(table.displayName) (\(fk.sourceColumn));`."
                        ))
                    }
                }
            }
        }
        return issues
    }

    // MARK: - OpenAPI / Swagger Rules

    private static func lintOpenAPI(
        url: URL,
        rel: String,
        content: String
    ) -> [WorkspaceLintIssue] {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let rootObj: Any?
        if trimmed.hasPrefix("{") {
            let cleaned = JSONDataValidator.stripJSONCommentsAndTrailingCommas(trimmed)
            if let data = cleaned.data(using: .utf8) {
                rootObj = try? JSONSerialization.jsonObject(with: data)
            } else {
                rootObj = nil
            }
        } else {
            rootObj = SimpleYAMLParser.parse(trimmed)
        }

        guard let rootDict = rootObj as? [String: Any] else { return [] }

        var refs: [String] = []
        collectLocalRefs(in: rootDict, out: &refs)

        var seen = Set<String>()
        var issues: [WorkspaceLintIssue] = []
        for ref in refs where ref.hasPrefix("#/") {
            guard seen.insert(ref).inserted else { continue }
            if !resolveJSONPointer(ref, in: rootDict) {
                let lineNum = approxLine(for: ref, in: content)
                issues.append(WorkspaceLintIssue(
                    id: "openapi-ref:\(rel):\(ref)",
                    ruleID: "openapi-broken-ref",
                    severity: .error,
                    filePath: url.path,
                    relativePath: rel,
                    line: lineNum,
                    message: "Unresolved OpenAPI $ref pointer '\(ref)'.",
                    suggestion: "Check the component/definition path spelling in this specification."
                ))
            }
        }
        return issues
    }

    private static func collectLocalRefs(in node: Any, out: inout [String]) {
        if let dict = node as? [String: Any] {
            if let ref = dict["$ref"] as? String {
                out.append(ref)
            }
            for (_, v) in dict {
                collectLocalRefs(in: v, out: &out)
            }
        } else if let arr = node as? [Any] {
            for item in arr {
                collectLocalRefs(in: item, out: &out)
            }
        }
    }

    public static func resolveJSONPointer(_ pointer: String, in root: Any) -> Bool {
        guard pointer.hasPrefix("#/") else { return false }
        let rawTokens = pointer.dropFirst(2).split(separator: "/", omittingEmptySubsequences: false)
        var current: Any = root
        for raw in rawTokens {
            let token = String(raw)
                .replacingOccurrences(of: "~1", with: "/")
                .replacingOccurrences(of: "~0", with: "~")
            if let dict = current as? [String: Any] {
                guard let next = dict[token] else { return false }
                current = next
            } else if let arr = current as? [Any], let idx = Int(token), idx >= 0, idx < arr.count {
                current = arr[idx]
            } else {
                return false
            }
        }
        return true
    }

    // MARK: - Helpers

    private static func relativePath(for url: URL, rootPath: String) -> String {
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        if url.path.hasPrefix(prefix) {
            return String(url.path.dropFirst(prefix.count))
        }
        return url.lastPathComponent
    }

    private static func lineNumber(atUTF16Offset offset: Int, in text: String) -> Int {
        let ns = text as NSString
        let clamped = max(0, min(offset, ns.length))
        var line = 1
        for i in 0..<clamped where ns.character(at: i) == 10 {
            line += 1
        }
        return line
    }

    private static func approxLine(for token: String, in text: String) -> Int {
        let lines = text.components(separatedBy: "\n")
        for (idx, line) in lines.enumerated() where line.contains(token) {
            return idx + 1
        }
        return 1
    }
}
