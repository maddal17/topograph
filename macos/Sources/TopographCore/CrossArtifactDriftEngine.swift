import Foundation

/// Detects cross-artifact "living spec" drift between Markdown/PlantUML docs and
/// declared OpenAPI endpoints, SQL DDL tables, and workspace file references.
public enum CrossArtifactDriftEngine {
    private static let httpEndpointRegex = try! NSRegularExpression(
        pattern: #"\b(GET|POST|PUT|PATCH|DELETE)\s+(/[A-Za-z0-9_./{}:-]+)"#
    )
    private static let sqlQualifiedTableRegex = try! NSRegularExpression(
        pattern: #"(?i)\b(public|dbo|credits|payments|accounts|auth|billing|core|audit)\.([a-z][a-z0-9_]{1,})\b"#
    )
    private static let sqlClauseTableRegex = try! NSRegularExpression(
        pattern: #"(?i)\b(?:FROM|INTO|JOIN|UPDATE)\s+(?:public\.|dbo\.)?([a-z][a-z0-9_]{2,})\b"#
    )
    private static let artifactBacktickRegex = try! NSRegularExpression(
        pattern: #"`([A-Za-z0-9_./-]+\.(?:puml|pu|mmd|mermaid|bpmn|drawio|sql|dbml|yaml|yml|json|likec4))`"#
    )

    private static let sqlStopwords: Set<String> = [
        "select", "where", "values", "set", "table", "index", "null", "true", "false",
        "each", "row", "the", "and", "not", "this", "that", "here", "there", "disk",
        "cache", "queue", "topic", "main", "base", "head", "file", "line", "step",
        "status", "error", "data", "body", "json", "http", "kafka", "api", "user"
    ]

    private struct NormalizedEndpoint: Hashable {
        let method: String
        let path: String
    }

    public static func detectDrift(
        workspaceURL: URL,
        config: TopographLintConfig,
        onlyRelativePaths: Set<String>? = nil
    ) -> [WorkspaceLintIssue] {
        let wsRoot = workspaceURL.standardizedFileURL
        let scan = WorkspaceScanner.scan(rootURL: wsRoot)
        let files = WorkspaceLintEngine.collectFiles(from: scan.rootNode, ignoredPaths: config.ignoredPaths)
        let ignoredSet = Set(config.ignoredPaths)
        let wsCanon = WorkspaceScanner.canonicalPath(for: wsRoot)
        let wsPrefix = wsCanon.hasSuffix("/") ? wsCanon : wsCanon + "/"

        var allRelativePaths = Set<String>()
        var allBasenames = Set<String>()
        var declaredEndpoints = Set<NormalizedEndpoint>()
        var declaredEndpointPaths = Set<String>()
        var hasOpenAPISpecs = false
        var declaredSQLTables = Set<String>()
        var hasSQLSchemas = false

        var docsToScan: [(url: URL, rel: String, content: String, mode: DiagramDocumentMode)] = []

        for url in files {
            let canon = WorkspaceScanner.canonicalPath(for: url)
            guard canon.hasPrefix(wsPrefix) else { continue }
            let rel = String(canon.dropFirst(wsPrefix.count))
            let parts = rel.split(separator: "/").map(String.init)
            if parts.contains(where: { ignoredSet.contains($0) }) { continue }
            if config.ignoredPaths.contains(where: { pattern in
                let norm = pattern.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                return norm.contains("/") && (rel == norm || rel.hasPrefix(norm + "/"))
            }) { continue }

            allRelativePaths.insert(rel.lowercased())
            allBasenames.insert(url.lastPathComponent.lowercased())

            guard let content = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let mode = BPMNSupport.detectMode(for: url, content: content)
            let ext = url.pathExtension.lowercased()

            if mode == .swagger || ((ext == "yaml" || ext == "yml" || ext == "json") && (content.contains("\"paths\"") || content.contains("\npaths:") || content.hasPrefix("paths:"))) {
                let endpoints = extractOpenAPIEndpoints(from: content, ext: ext)
                if !endpoints.isEmpty {
                    hasOpenAPISpecs = true
                    for ep in endpoints {
                        declaredEndpoints.insert(ep)
                        declaredEndpointPaths.insert(ep.path)
                    }
                }
            } else if mode == .sqlDDL {
                let model = SQLSchemaParser.parse(content)
                if !model.tables.isEmpty {
                    hasSQLSchemas = true
                    for table in model.tables {
                        declaredSQLTables.insert(table.name.lowercased())
                        declaredSQLTables.insert(table.displayName.lowercased())
                    }
                }
            }

            if mode == .markdown || mode == .plantUML {
                if let onlyRelativePaths, !onlyRelativePaths.contains(rel) {
                    continue
                }
                docsToScan.append((url, rel, content, mode))
            }
        }

        var issues: [WorkspaceLintIssue] = []
        var seenIDs = Set<String>()

        func appendIssue(_ issue: WorkspaceLintIssue) {
            if seenIDs.insert(issue.id).inserted {
                issues.append(issue)
            }
        }

        for doc in docsToScan {
            let lines = doc.content.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
            var inCodeFence = false
            var fenceLang = ""

            for (idx, line) in lines.enumerated() {
                let lineNum = idx + 1
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                    if inCodeFence {
                        inCodeFence = false
                        fenceLang = ""
                    } else {
                        inCodeFence = true
                        fenceLang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces).lowercased()
                    }
                    continue
                }

                // Skip PlantUML comment lines and style blocks
                if doc.mode == .plantUML && trimmed.hasPrefix("'") {
                    continue
                }

                let ns = line as NSString
                let fullRange = NSRange(location: 0, length: ns.length)

                // 1. OpenAPI endpoint drift
                if hasOpenAPISpecs && (!inCodeFence || fenceLang == "http" || fenceLang == "puml" || fenceLang == "plantuml") {
                    for m in httpEndpointRegex.matches(in: line, range: fullRange) where m.numberOfRanges >= 3 {
                        let method = ns.substring(with: m.range(at: 1)).uppercased()
                        var rawPath = ns.substring(with: m.range(at: 2))
                        while rawPath.hasSuffix(".") || rawPath.hasSuffix(",") || rawPath.hasSuffix(")") || rawPath.hasSuffix("`") || rawPath.hasSuffix("\"") || rawPath.hasSuffix("'") {
                            rawPath.removeLast()
                        }
                        if let qIdx = rawPath.firstIndex(of: "?") {
                            rawPath = String(rawPath[..<qIdx])
                        }
                        guard rawPath.contains("/api/") || rawPath.range(of: #"/v\d+/"#, options: .regularExpression) != nil else {
                            continue
                        }
                        let normPath = normalizePath(rawPath)
                        let ep = NormalizedEndpoint(method: method, path: normPath)
                        let isDeclared = declaredEndpoints.contains(ep)
                            || declaredEndpointPaths.contains(normPath)
                            || declaredEndpointPaths.contains(where: { pathMatchesTemplate(actual: normPath, template: $0) })
                        if !isDeclared {
                            appendIssue(WorkspaceLintIssue(
                                id: "drift-openapi:\(doc.rel):\(lineNum):\(method):\(normPath)",
                                ruleID: "drift.openapi-endpoint-missing",
                                severity: .warning,
                                filePath: doc.url.path,
                                relativePath: doc.rel,
                                line: lineNum,
                                message: "Endpoint `\(method) \(rawPath)` is referenced here but not declared in any workspace OpenAPI spec.",
                                suggestion: "Update the OpenAPI contract or align the endpoint path/method in this document."
                            ))
                        }
                    }
                }

                // 2. SQL table drift
                if hasSQLSchemas && (!inCodeFence || fenceLang == "sql" || fenceLang == "puml" || fenceLang == "plantuml") {
                    var matchedTables: [String] = []
                    for m in sqlQualifiedTableRegex.matches(in: line, range: fullRange) where m.numberOfRanges >= 3 {
                        let schema = ns.substring(with: m.range(at: 1)).lowercased()
                        let table = ns.substring(with: m.range(at: 2)).lowercased()
                        matchedTables.append("\(schema).\(table)")
                    }
                    if inCodeFence && fenceLang == "sql" {
                        for m in sqlClauseTableRegex.matches(in: line, range: fullRange) where m.numberOfRanges >= 2 {
                            let table = ns.substring(with: m.range(at: 1)).lowercased()
                            matchedTables.append(table)
                        }
                    }
                    for ref in matchedTables {
                        let baseName = ref.split(separator: ".").last.map(String.init) ?? ref
                        guard !sqlStopwords.contains(baseName), baseName.count >= 3 else { continue }
                        if !declaredSQLTables.contains(ref) && !declaredSQLTables.contains(baseName) {
                            appendIssue(WorkspaceLintIssue(
                                id: "drift-sql:\(doc.rel):\(lineNum):\(ref)",
                                ruleID: "drift.sql-table-missing",
                                severity: .warning,
                                filePath: doc.url.path,
                                relativePath: doc.rel,
                                line: lineNum,
                                message: "Table `\(ref)` is referenced here but not declared in any workspace SQL/DBML file.",
                                suggestion: "Check the table name or add its DDL definition to the workspace."
                            ))
                        }
                    }
                }

                // 3. Missing artifact filename references in Markdown prose
                if doc.mode == .markdown && !inCodeFence {
                    for m in artifactBacktickRegex.matches(in: line, range: fullRange) where m.numberOfRanges >= 2 {
                        let ref = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
                        if ref.hasPrefix(".") || ref.contains("*") || ref.contains("<") || ref.contains(">") { continue }
                        // Skip Topograph metadata, sidecars, config files & template placeholders
                        let lower = ref.lowercased()
                        let base = (ref as NSString).lastPathComponent.lowercased()
                        let ignoredMetadataFiles: Set<String> = [
                            "reviews.json", "settings.json", "hooks.json", "mcp_config.json",
                            "package.json", "tsconfig.json", "docker-compose.yml", "docker-compose.yaml",
                            "config.json", "appsettings.json", "manifest.json", "composer.json"
                        ]
                        if lower.hasPrefix(".topograph") || lower.hasSuffix(".topograph-lenses.json") || ignoredMetadataFiles.contains(base) {
                            continue
                        }
                        if allRelativePaths.contains(lower) || allBasenames.contains(base) {
                            continue
                        }
                        appendIssue(WorkspaceLintIssue(
                            id: "drift-artifact:\(doc.rel):\(lineNum):\(lower)",
                            ruleID: "drift.artifact-ref-missing",
                            severity: .warning,
                            filePath: doc.url.path,
                            relativePath: doc.rel,
                            line: lineNum,
                            message: "Referenced artifact `\(ref)` was not found anywhere in this workspace.",
                            suggestion: "Create the file, rename the reference, or verify it lives on another branch."
                        ))
                    }
                }
            }
        }

        return issues
    }

    private static func pathMatchesTemplate(actual: String, template: String) -> Bool {
        let aSegs = actual.split(separator: "/", omittingEmptySubsequences: true)
        let tSegs = template.split(separator: "/", omittingEmptySubsequences: true)
        guard aSegs.count == tSegs.count else { return false }
        for (a, t) in zip(aSegs, tSegs) {
            if a == t || t == "{param}" || a == "{param}" {
                continue
            }
            return false
        }
        return true
    }

    private static func normalizePath(_ raw: String) -> String {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.count > 1 && cleaned.hasSuffix("/") {
            cleaned.removeLast()
        }
        // Normalize {id}, :id, and <id> path parameters to {param}
        if let braceRegex = try? NSRegularExpression(pattern: #"\{[^}]+\}|<[^>]+>|:[A-Za-z_][A-Za-z0-9_]*"#) {
            let range = NSRange(location: 0, length: (cleaned as NSString).length)
            cleaned = braceRegex.stringByReplacingMatches(in: cleaned, options: [], range: range, withTemplate: "{param}")
        }
        return cleaned.lowercased()
    }

    private static func extractOpenAPIEndpoints(from content: String, ext: String) -> [NormalizedEndpoint] {
        let rootObj: Any?
        if ext == "json" {
            rootObj = content.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) }
        } else {
            rootObj = SimpleYAMLParser.parse(content)
        }
        guard let root = rootObj as? [String: Any],
              let paths = root["paths"] as? [String: Any] else {
            return []
        }

        let httpMethods: Set<String> = ["get", "post", "put", "patch", "delete", "head", "options"]
        var endpoints: [NormalizedEndpoint] = []
        for (rawPath, value) in paths {
            guard rawPath.hasPrefix("/"), let methodsDict = value as? [String: Any] else { continue }
            let normPath = normalizePath(rawPath)
            for key in methodsDict.keys where httpMethods.contains(key.lowercased()) {
                endpoints.append(NormalizedEndpoint(method: key.uppercased(), path: normPath))
            }
        }
        return endpoints
    }
}
