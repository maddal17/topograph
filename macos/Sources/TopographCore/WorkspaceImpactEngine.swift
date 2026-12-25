import Foundation

public enum WorkspaceImpactEdgeKind: String, Codable, Sendable, Equatable {
    case markdownLink
    case plantUMLInclude
    case bpmnCallActivity
    case sqlForeignKey
    case codeLensTarget

    public var displayName: String {
        switch self {
        case .markdownLink: return "Markdown Link"
        case .plantUMLInclude: return "PlantUML Include"
        case .bpmnCallActivity: return "BPMN Call Activity"
        case .sqlForeignKey: return "SQL Foreign Key"
        case .codeLensTarget: return "Code Lens Target"
        }
    }
}

public struct WorkspaceImpactNode: Codable, Sendable, Equatable, Identifiable {
    public let id: String          // relative path
    public let label: String       // filename
    public let module: String      // top-level folder or "(root)"
    public let kind: String        // DiagramDocumentMode raw value
    public let role: String        // root / common / sandbox / module
    public let isSandbox: Bool
}

public struct WorkspaceImpactEdge: Codable, Sendable, Equatable {
    public let from: String
    public let to: String
    public let kind: WorkspaceImpactEdgeKind
    public let detail: String?
}

public struct WorkspaceImpactGraph: Codable, Sendable, Equatable {
    public let workspacePath: String
    public let nodes: [WorkspaceImpactNode]
    public let edges: [WorkspaceImpactEdge]
    public let truncated: Bool
    public let totalDiscoveredFiles: Int

    public func upstreamDependents(of relativePath: String) -> [WorkspaceImpactEdge] {
        edges.filter { $0.to == relativePath }
    }

    public func downstreamDependencies(of relativePath: String) -> [WorkspaceImpactEdge] {
        edges.filter { $0.from == relativePath }
    }

    public func neighborhood(around focusPath: String, maxHops: Int = 2) -> WorkspaceImpactGraph {
        var visited: Set<String> = [focusPath]
        var frontier: Set<String> = [focusPath]
        var keptEdges: [WorkspaceImpactEdge] = []
        var edgeSet = Set<String>()

        for _ in 0..<max(1, maxHops) {
            var nextFrontier = Set<String>()
            for edge in edges {
                if frontier.contains(edge.from) || frontier.contains(edge.to) {
                    let key = "\(edge.from)->\(edge.to):\(edge.kind.rawValue)"
                    if edgeSet.insert(key).inserted {
                        keptEdges.append(edge)
                    }
                    if visited.insert(edge.from).inserted { nextFrontier.insert(edge.from) }
                    if visited.insert(edge.to).inserted { nextFrontier.insert(edge.to) }
                }
            }
            if nextFrontier.isEmpty { break }
            frontier = nextFrontier
        }

        let keptNodes = nodes.filter { visited.contains($0.id) }
        return WorkspaceImpactGraph(
            workspacePath: workspacePath,
            nodes: keptNodes,
            edges: keptEdges,
            truncated: truncated,
            totalDiscoveredFiles: totalDiscoveredFiles
        )
    }

    public func toJSONString() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(self), let str = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return str
    }

    public func toDictionary() -> [String: Any] {
        guard let data = try? JSONEncoder().encode(self),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        return obj
    }
}

public enum WorkspaceImpactEngine {
    public static let defaultMaxNodes = 400

    private static let markdownLinkRegex = try! NSRegularExpression(
        pattern: #"!?\[[^\]]*\]\(([^)\s]+)(?:\s+["'][^"']*["'])?\)"#
    )
    private static let plantUMLIncludeRegex = try! NSRegularExpression(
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

    public static func buildGraph(
        workspaceURL: URL,
        maxNodes: Int = defaultMaxNodes,
        config overrideConfig: TopographLintConfig? = nil
    ) -> WorkspaceImpactGraph {
        let wsRoot = workspaceURL.standardizedFileURL
        let loaded = TopographLintConfig.load(workspaceURL: wsRoot)
        let config = overrideConfig ?? loaded.config
        let scan = WorkspaceScanner.scan(rootURL: wsRoot)
        let allFiles = WorkspaceLintEngine.collectFiles(from: scan.rootNode, ignoredPaths: config.ignoredPaths)
        let ignoredSet = Set(config.ignoredPaths)
        let wsCanon = WorkspaceScanner.canonicalPath(for: wsRoot)
        let wsPrefix = wsCanon.hasSuffix("/") ? wsCanon : wsCanon + "/"

        var entries: [(url: URL, rel: String, mode: DiagramDocumentMode, content: String, role: WorkspaceRole)] = []
        var pathSet = Set<String>()
        var bpmnProcessOwner: [String: String] = [:]
        var sqlTableOwner: [String: String] = [:]

        var truncated = false
        for url in allFiles {
            let canon = WorkspaceScanner.canonicalPath(for: url)
            guard canon.hasPrefix(wsPrefix) else { continue }
            let rel = String(canon.dropFirst(wsPrefix.count))
            let parts = rel.split(separator: "/").map(String.init)
            if parts.contains(where: { ignoredSet.contains($0) }) { continue }
            if config.ignoredPaths.contains(where: { pattern in
                let norm = pattern.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                return norm.contains("/") && (rel == norm || rel.hasPrefix(norm + "/"))
            }) { continue }

            if entries.count >= maxNodes {
                truncated = true
                break
            }

            let content = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            let mode = BPMNSupport.detectMode(for: url, content: content)
            let role = WorkspaceTopology.role(forRelativePath: rel, config: config)
            entries.append((url, rel, mode, content, role))
            pathSet.insert(rel)

            if mode == .bpmn {
                let ns = content as NSString
                for m in bpmnProcessIDRegex.matches(in: content, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges >= 2 {
                    bpmnProcessOwner[ns.substring(with: m.range(at: 1))] = rel
                }
            } else if mode == .sqlDDL {
                let model = SQLSchemaParser.parse(content)
                for table in model.tables {
                    sqlTableOwner[table.name.lowercased()] = rel
                    sqlTableOwner[table.displayName.lowercased()] = rel
                }
            }
        }

        var nodes: [WorkspaceImpactNode] = entries.map { e in
            let parts = e.rel.split(separator: "/").map(String.init)
            let mod = parts.count >= 2 ? parts[0] : "(root)"
            return WorkspaceImpactNode(
                id: e.rel,
                label: e.url.lastPathComponent,
                module: mod,
                kind: e.mode.rawValue,
                role: e.role.label,
                isSandbox: e.role.isCommonSandbox
            )
        }
        var nodeIDs = Set(nodes.map(\.id))

        var edges: [WorkspaceImpactEdge] = []
        var seenEdges = Set<String>()
        func addEdge(from: String, to: String, kind: WorkspaceImpactEdgeKind, detail: String? = nil) {
            guard from != to, pathSet.contains(from), pathSet.contains(to) else { return }
            let key = "\(from)->\(to):\(kind.rawValue):\(detail ?? "")"
            guard seenEdges.insert(key).inserted else { return }
            edges.append(WorkspaceImpactEdge(from: from, to: to, kind: kind, detail: detail))
        }
        func addExternalCodeEdge(from: String, repoAlias: String?, targetFile: String, detail: String?) {
            let extID = repoAlias.map { "\($0):\(targetFile)" } ?? targetFile
            if nodeIDs.insert(extID).inserted {
                nodes.append(WorkspaceImpactNode(
                    id: extID,
                    label: (targetFile as NSString).lastPathComponent,
                    module: repoAlias ?? "code",
                    kind: "code",
                    role: "linked-code",
                    isSandbox: false
                ))
            }
            let key = "\(from)->\(extID):\(WorkspaceImpactEdgeKind.codeLensTarget.rawValue):\(detail ?? "")"
            guard seenEdges.insert(key).inserted else { return }
            edges.append(WorkspaceImpactEdge(from: from, to: extID, kind: .codeLensTarget, detail: detail))
        }

        for e in entries {
            let fileDir = e.url.deletingLastPathComponent()

            // 1. Code Lens sidecar targets (Diagram -> Linked Code Repo)
            if let manifest = DiagramLensStore.load(for: e.url) {
                for lens in manifest.lenses {
                    for step in lens.steps {
                        for target in step.codeTargets {
                            addExternalCodeEdge(from: e.rel, repoAlias: target.repoAlias, targetFile: target.filePath, detail: lens.title)
                        }
                    }
                }
            }
            if e.mode == .markdown && WalkthroughBoardSupport.isWalkthroughBoard(source: e.content, fileURL: e.url) {
                let wt = WalkthroughBoardSupport.parseAndResolve(source: e.content, documentURL: e.url, workspaceURL: wsRoot)
                for peek in wt.codePeeks where !peek.relativePath.isEmpty {
                    addExternalCodeEdge(from: e.rel, repoAlias: peek.repoAlias, targetFile: peek.relativePath, detail: "code_peek")
                }
            }

            // 2. Markdown relative links
            if e.mode == .markdown {
                let lines = e.content.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
                var inFence = false
                for line in lines {
                    let t = line.trimmingCharacters(in: .whitespaces)
                    if t.hasPrefix("```") || t.hasPrefix("~~~") { inFence.toggle(); continue }
                    if inFence { continue }
                    let ns = line as NSString
                    for m in markdownLinkRegex.matches(in: line, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges >= 2 {
                        var raw = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
                        if raw.isEmpty || raw.hasPrefix("#") { continue }
                        let lower = raw.lowercased()
                        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("mailto:") || lower.hasPrefix("file://") { continue }
                        if let hashIdx = raw.firstIndex(of: "#") { raw = String(raw[..<hashIdx]) }
                        if let qIdx = raw.firstIndex(of: "?") { raw = String(raw[..<qIdx]) }
                        if raw.isEmpty { continue }
                        let decoded = raw.removingPercentEncoding ?? raw
                        let resolved = decoded.hasPrefix("/")
                            ? wsRoot.appendingPathComponent(String(decoded.dropFirst())).standardizedFileURL
                            : fileDir.appendingPathComponent(decoded).standardizedFileURL
                        let canonTarget = WorkspaceScanner.canonicalPath(for: resolved)
                        if canonTarget.hasPrefix(wsPrefix) {
                            let targetRel = String(canonTarget.dropFirst(wsPrefix.count))
                            addEdge(from: e.rel, to: targetRel, kind: .markdownLink, detail: nil)
                        }
                    }
                }
            }

            // 3. PlantUML !include
            if e.mode == .plantUML {
                for line in e.content.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
                    let ns = line as NSString
                    guard let m = plantUMLIncludeRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
                          m.numberOfRanges >= 2 else { continue }
                    var raw = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespaces)
                    if raw.hasPrefix("<") || raw.lowercased().hasPrefix("http") { continue }
                    if raw.hasPrefix("\""), let end = raw.dropFirst().firstIndex(of: "\"") {
                        raw = String(raw[raw.index(after: raw.startIndex)..<end])
                    }
                    if let bang = raw.firstIndex(of: "!") { raw = String(raw[..<bang]) }
                    let candidate = fileDir.appendingPathComponent(raw).standardizedFileURL
                    let canonTarget = WorkspaceScanner.canonicalPath(for: candidate)
                    if canonTarget.hasPrefix(wsPrefix) {
                        addEdge(from: e.rel, to: String(canonTarget.dropFirst(wsPrefix.count)), kind: .plantUMLInclude, detail: raw)
                    }
                }
            }

            // 4. BPMN Call Activities
            if e.mode == .bpmn {
                let ns = e.content as NSString
                for m in bpmnCallActivityRegex.matches(in: e.content, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges >= 2 {
                    let called = ns.substring(with: m.range(at: 1))
                    if let ownerRel = bpmnProcessOwner[called] {
                        addEdge(from: e.rel, to: ownerRel, kind: .bpmnCallActivity, detail: called)
                    }
                }
            }

            // 5. Cross-file SQL FK references
            if e.mode == .sqlDDL {
                let model = SQLSchemaParser.parse(e.content)
                for table in model.tables {
                    for fk in table.foreignKeys {
                        let key1 = fk.targetTable.lowercased()
                        if let ownerRel = sqlTableOwner[key1], ownerRel != e.rel {
                            addEdge(from: e.rel, to: ownerRel, kind: .sqlForeignKey, detail: "\(table.name).\(fk.sourceColumn) → \(fk.targetTable)")
                        }
                    }
                }
            }
        }

        return WorkspaceImpactGraph(
            workspacePath: wsRoot.path,
            nodes: nodes.sorted { $0.id < $1.id },
            edges: edges,
            truncated: truncated,
            totalDiscoveredFiles: allFiles.count
        )
    }
}
