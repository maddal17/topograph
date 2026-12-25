import Foundation

// MARK: - Code Diff Models

public enum CodeDiffScope: Equatable, Sendable {
    case workingTree
    case staged
    case commit(sha: String)
    case range(baseRef: String, headRef: String)

    public var displayName: String {
        switch self {
        case .workingTree: return "Working Tree"
        case .staged: return "Staged"
        case .commit(let sha): return "Commit \(String(sha.prefix(7)))"
        case .range(let base, let head): return "\(base)..\(head)"
        }
    }
}

public enum CodeDiffLineKind: String, Codable, Sendable {
    case context
    case addition
    case deletion
}

public struct CodeDiffLine: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(kind.rawValue):\(oldLineNumber ?? -1):\(newLineNumber ?? -1):\(content.prefix(24))" }
    public let kind: CodeDiffLineKind
    public let oldLineNumber: Int?
    public let newLineNumber: Int?
    public let content: String

    public func toDictionary() -> [String: Any] {
        var d: [String: Any] = ["kind": kind.rawValue, "content": content]
        if let oldLineNumber { d["oldLine"] = oldLineNumber }
        if let newLineNumber { d["newLine"] = newLineNumber }
        return d
    }
}

public struct CodeDiffHunk: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(oldStart):\(newStart):\(header)" }
    public let header: String
    public let enclosingSymbol: String?
    public let oldStart: Int
    public let newStart: Int
    public let lines: [CodeDiffLine]

    public func toDictionary() -> [String: Any] {
        var d: [String: Any] = [
            "header": header,
            "oldStart": oldStart,
            "newStart": newStart,
            "lines": lines.map { $0.toDictionary() }
        ]
        if let enclosingSymbol { d["enclosingSymbol"] = enclosingSymbol }
        return d
    }
}

public struct CodeDiffFile: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(repoAlias ?? "workspace"):\(relativePath)" }
    public let repoAlias: String?
    public let relativePath: String
    public let status: String
    public let additions: Int
    public let deletions: Int
    public let isBinary: Bool
    public let hunks: [CodeDiffHunk]

    public func toDictionary() -> [String: Any] {
        var d: [String: Any] = [
            "relativePath": relativePath,
            "status": status,
            "additions": additions,
            "deletions": deletions,
            "isBinary": isBinary,
            "hunks": hunks.map { $0.toDictionary() }
        ]
        if let repoAlias { d["repoAlias"] = repoAlias }
        return d
    }
}

public struct CodeDiffResult: Sendable, Equatable {
    public let repoRootPath: String
    public let repoAlias: String?
    public let scopeLabel: String
    public let difftAvailable: Bool
    public let files: [CodeDiffFile]
    public let uncategorizedPaths: [String]

    public func toDictionary() -> [String: Any] {
        var d: [String: Any] = [
            "repoRootPath": repoRootPath,
            "scope": scopeLabel,
            "difftAvailable": difftAvailable,
            "fileCount": files.count,
            "files": files.map { $0.toDictionary() },
            "uncategorizedPaths": uncategorizedPaths
        ]
        if let repoAlias { d["repoAlias"] = repoAlias }
        return d
    }
}

// MARK: - Diagram Steps

public struct DiagramStepItem: Codable, Sendable, Equatable, Identifiable {
    public var id: Int { index }
    public let index: Int
    public let label: String
    public let sourceLine: Int?
    public let elementID: String?
    public let actorFrom: String?
    public let actorTo: String?

    public init(
        index: Int,
        label: String,
        sourceLine: Int? = nil,
        elementID: String? = nil,
        actorFrom: String? = nil,
        actorTo: String? = nil
    ) {
        self.index = index
        self.label = label
        self.sourceLine = sourceLine
        self.elementID = elementID
        self.actorFrom = actorFrom
        self.actorTo = actorTo
    }
}

public enum DiagramStepExtractor {
    public static func extract(source: String, mode: DiagramDocumentMode) -> [DiagramStepItem] {
        switch mode {
        case .plantUML:
            return extractPlantUMLSteps(source)
        case .bpmn:
            return extractBPMNSteps(source)
        default:
            return []
        }
    }

    public static func extractPlantUMLSteps(_ source: String) -> [DiagramStepItem] {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var steps: [DiagramStepItem] = []

        // Sequence message regex: ParticipantA -> ParticipantB : message label
        let seqPattern = "^\\s*\"?([A-Za-z0-9_.-]+)\"?\\s*(<?[-.]+>>?|<-+|->+|o->|->o|x->|->x)\\s*\"?([A-Za-z0-9_.-]+)\"?\\s*(?::\\s*(.*))?$"
        let seqRegex = try? NSRegularExpression(pattern: seqPattern)

        for (idx, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("'") || trimmed.hasPrefix("note ") {
                continue
            }
            if let seqRegex {
                let ns = line as NSString
                if let match = seqRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                    let from = ns.substring(with: match.range(at: 1))
                    let to = ns.substring(with: match.range(at: 3))
                    let msgRange = match.range(at: 4)
                    let msg = msgRange.location != NSNotFound ? ns.substring(with: msgRange).trimmingCharacters(in: .whitespaces) : ""
                    let label = msg.isEmpty ? "\(from) → \(to)" : "\(from) → \(to): \(msg)"
                    steps.append(DiagramStepItem(
                        index: steps.count,
                        label: label,
                        sourceLine: idx + 1,
                        elementID: nil,
                        actorFrom: from,
                        actorTo: to
                    ))
                }
            }
        }

        // Fallback for Activity / State diagrams (`:Action;`)
        if steps.isEmpty {
            let actRegex = try? NSRegularExpression(pattern: "^\\s*:([^;]+);")
            for (idx, line) in lines.enumerated() {
                let ns = line as NSString
                if let actRegex, let match = actRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                    let label = ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespaces)
                    if !label.isEmpty {
                        steps.append(DiagramStepItem(
                            index: steps.count,
                            label: label,
                            sourceLine: idx + 1
                        ))
                    }
                }
            }
        }

        return steps
    }

    public static func extractBPMNSteps(_ xml: String) -> [DiagramStepItem] {
        guard let data = xml.data(using: .utf8) else { return [] }
        let parser = BPMNStepXMLParser()
        let xmlParser = XMLParser(data: data)
        xmlParser.delegate = parser
        xmlParser.parse()

        let nodes = parser.nodes
        let edges = parser.edges
        guard !nodes.isEmpty else { return [] }

        // Topological BFS starting from startEvents
        var orderedIDs: [String] = []
        var visited = Set<String>()
        var queue = nodes.filter { $0.tag.lowercased().contains("startevent") }.map(\.id)
        if queue.isEmpty, let first = nodes.first {
            queue.append(first.id)
        }

        let adjacency = Dictionary(grouping: edges, by: \.sourceRef)
        while !queue.isEmpty {
            let current = queue.removeFirst()
            guard !visited.contains(current) else { continue }
            visited.insert(current)
            orderedIDs.append(current)
            for edge in adjacency[current] ?? [] {
                if !visited.contains(edge.targetRef) {
                    queue.append(edge.targetRef)
                }
            }
        }

        // Include any disconnected nodes
        for node in nodes where !visited.contains(node.id) {
            orderedIDs.append(node.id)
        }

        let nodeByID = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
        return orderedIDs.enumerated().compactMap { idx, id in
            guard let node = nodeByID[id] else { return nil }
            let cleanLabel = node.name.isEmpty ? "\(node.tag) (\(node.id))" : node.name
            return DiagramStepItem(
                index: idx,
                label: cleanLabel,
                sourceLine: nil,
                elementID: node.id
            )
        }
    }
}

private final class BPMNStepXMLParser: NSObject, XMLParserDelegate {
    struct NodeInfo {
        let id: String
        let tag: String
        let name: String
    }
    struct EdgeInfo {
        let sourceRef: String
        let targetRef: String
    }

    var nodes: [NodeInfo] = []
    var edges: [EdgeInfo] = []

    private static let stepTags: Set<String> = [
        "startevent", "endevent", "task", "servicetask", "usertask", "scripttask",
        "manualtask", "businessruletask", "sendtask", "receivetask", "callactivity",
        "subprocess", "exclusivegateway", "parallelgateway", "inclusivegateway",
        "intermediatecatchevent", "intermediatethrowevent", "boundaryevent"
    ]

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        let localName = elementName.components(separatedBy: ":").last ?? elementName
        let lower = localName.lowercased()

        if lower == "sequenceflow",
           let src = attributeDict["sourceRef"],
           let tgt = attributeDict["targetRef"] {
            edges.append(EdgeInfo(sourceRef: src, targetRef: tgt))
            return
        }

        if Self.stepTags.contains(lower), let id = attributeDict["id"], !id.isEmpty {
            let name = (attributeDict["name"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            nodes.append(NodeInfo(id: id, tag: localName, name: name))
        }
    }
}

// MARK: - Diagram Lens Sidecar Store

public struct LensCodeTarget: Codable, Sendable, Equatable, Identifiable {
    public var id: String { "\(repoAlias ?? "workspace"):\(filePath):\(startLine ?? 0)" }
    public let repoAlias: String?
    public let filePath: String
    public let symbol: String?
    public let startLine: Int?
    public let endLine: Int?
    public let note: String?

    public init(
        repoAlias: String? = nil,
        filePath: String,
        symbol: String? = nil,
        startLine: Int? = nil,
        endLine: Int? = nil,
        note: String? = nil
    ) {
        self.repoAlias = repoAlias
        self.filePath = filePath
        self.symbol = symbol
        self.startLine = startLine
        self.endLine = endLine
        self.note = note
    }
}

public struct DiagramLensStep: Codable, Sendable, Equatable, Identifiable {
    public var id: Int { stepIndex }
    public let stepIndex: Int
    public let label: String
    public let diagramAnchor: String?
    public let sourceLine: Int?
    public let bpmnElementID: String?
    public let codeTargets: [LensCodeTarget]

    public init(
        stepIndex: Int,
        label: String,
        diagramAnchor: String? = nil,
        sourceLine: Int? = nil,
        bpmnElementID: String? = nil,
        codeTargets: [LensCodeTarget] = []
    ) {
        self.stepIndex = stepIndex
        self.label = label
        self.diagramAnchor = diagramAnchor
        self.sourceLine = sourceLine
        self.bpmnElementID = bpmnElementID
        self.codeTargets = codeTargets
    }
}

public struct DiagramLens: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let description: String?
    public let steps: [DiagramLensStep]

    public init(id: String, title: String, description: String? = nil, steps: [DiagramLensStep] = []) {
        self.id = id
        self.title = title
        self.description = description
        self.steps = steps
    }

    public var allTargetPaths: Set<String> {
        var set = Set<String>()
        for step in steps {
            for t in step.codeTargets {
                set.insert(normalizeLensPath(t.filePath))
            }
        }
        return set
    }
}

public struct DiagramLensManifest: Codable, Sendable, Equatable {
    public var version: Int
    public var diagramPath: String
    public var updatedAt: Double
    public var lenses: [DiagramLens]

    public init(version: Int = 1, diagramPath: String, updatedAt: Double = Date().timeIntervalSince1970, lenses: [DiagramLens]) {
        self.version = version
        self.diagramPath = diagramPath
        self.updatedAt = updatedAt
        self.lenses = lenses
    }
}

private func normalizeLensPath(_ p: String) -> String {
    var rel = p.trimmingCharacters(in: .whitespacesAndNewlines)
    while rel.hasPrefix("./") { rel = String(rel.dropFirst(2)) }
    while rel.hasPrefix("/") { rel.removeFirst() }
    return rel
}

public enum DiagramLensStore {
    public static let sidecarSuffix = ".topograph-lenses.json"

    public static func sidecarURL(for diagramURL: URL) -> URL {
        URL(fileURLWithPath: diagramURL.path + sidecarSuffix, isDirectory: false)
    }

    public static func load(for diagramURL: URL) -> DiagramLensManifest? {
        let url = sidecarURL(for: diagramURL)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(DiagramLensManifest.self, from: data)
    }

    public static func save(_ manifest: DiagramLensManifest, for diagramURL: URL) throws {
        let url = sidecarURL(for: diagramURL)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(manifest)
        try data.write(to: url, options: .atomic)
    }
}

// MARK: - Git Code Diff Runner

public enum CodeDiffLensEngine {
    public static func isDifftasticAvailable() -> Bool {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/which")
        proc.arguments = ["difft"]
        proc.standardOutput = Pipe()
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus == 0
        } catch {
            return false
        }
    }

    public static func loadDiff(
        workspaceURL: URL,
        repoAlias: String? = nil,
        scope: CodeDiffScope = .workingTree,
        manifest: DiagramLensManifest? = nil,
        lensID: String? = nil,
        stepIndex: Int? = nil
    ) -> CodeDiffResult {
        let config = TopographLintConfig.load(workspaceURL: workspaceURL).config
        let repoRoot = LinkedRepoResolver.resolveRepoRoot(alias: repoAlias, workspaceURL: workspaceURL, config: config) ?? workspaceURL
        let difftAvailable = isDifftasticAvailable()

        let args: [String]
        switch scope {
        case .workingTree:
            args = ["diff", "--unified=3", "--function-context"]
        case .staged:
            args = ["diff", "--cached", "--unified=3", "--function-context"]
        case .commit(let sha):
            args = ["show", "--format=", "--unified=3", "--function-context", sha]
        case .range(let base, let head):
            args = ["diff", "--unified=3", "--function-context", "\(base)..\(head)"]
        }

        var res = GitService.runGit(arguments: args, in: repoRoot)
        if !res.succeeded {
            let fallback = args.filter { $0 != "--function-context" }
            res = GitService.runGit(arguments: fallback, in: repoRoot)
        }

        let allFiles = parseUnifiedDiff(res.stdout, repoAlias: repoAlias)
        let claimed = Set((manifest?.lenses ?? []).flatMap { Array($0.allTargetPaths) })
        let uncategorized = allFiles.map { $0.relativePath }.filter { !claimed.contains(normalizeLensPath($0)) }

        let filtered: [CodeDiffFile]
        if let lensID, !lensID.isEmpty {
            if lensID == "__uncategorized__" {
                let uncatSet = Set(uncategorized.map(normalizeLensPath))
                filtered = allFiles.filter { uncatSet.contains(normalizeLensPath($0.relativePath)) }
            } else if let lens = manifest?.lenses.first(where: { $0.id == lensID }) {
                let allowedPaths: Set<String>
                if let stepIndex, let step = lens.steps.first(where: { $0.stepIndex == stepIndex }) {
                    allowedPaths = Set(step.codeTargets.map { normalizeLensPath($0.filePath) })
                } else {
                    allowedPaths = lens.allTargetPaths
                }
                filtered = allFiles.filter { allowedPaths.contains(normalizeLensPath($0.relativePath)) }
            } else {
                filtered = allFiles
            }
        } else {
            filtered = allFiles
        }

        return CodeDiffResult(
            repoRootPath: repoRoot.path,
            repoAlias: repoAlias,
            scopeLabel: scope.displayName,
            difftAvailable: difftAvailable,
            files: filtered,
            uncategorizedPaths: uncategorized
        )
    }

    public static func parseUnifiedDiff(_ text: String, repoAlias: String? = nil) -> [CodeDiffFile] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var files: [CodeDiffFile] = []

        var currentPath: String?
        var currentStatus = "modified"
        var currentIsBinary = false
        var currentHunks: [CodeDiffHunk] = []
        var additions = 0
        var deletions = 0

        var hunkHeader: String?
        var hunkSymbol: String?
        var hunkOldStart = 0
        var hunkNewStart = 0
        var oldLine = 0
        var newLine = 0
        var hunkLines: [CodeDiffLine] = []

        func flushHunk() {
            guard let hdr = hunkHeader else { return }
            currentHunks.append(CodeDiffHunk(
                header: hdr,
                enclosingSymbol: hunkSymbol,
                oldStart: hunkOldStart,
                newStart: hunkNewStart,
                lines: hunkLines
            ))
            hunkHeader = nil
            hunkSymbol = nil
            hunkLines = []
        }

        func flushFile() {
            flushHunk()
            guard let path = currentPath else { return }
            files.append(CodeDiffFile(
                repoAlias: repoAlias,
                relativePath: path,
                status: currentStatus,
                additions: additions,
                deletions: deletions,
                isBinary: currentIsBinary,
                hunks: currentHunks
            ))
            currentPath = nil
            currentStatus = "modified"
            currentIsBinary = false
            currentHunks = []
            additions = 0
            deletions = 0
        }

        let hunkRegex = try? NSRegularExpression(pattern: "^@@\\s+-(\\d+)(?:,\\d+)?\\s+\\+(\\d+)(?:,\\d+)?\\s+@@(.*)$")

        for line in lines {
            if line.hasPrefix("diff --git ") {
                flushFile()
                let parts = line.split(separator: " ")
                if let bPart = parts.last {
                    let s = String(bPart)
                    currentPath = s.hasPrefix("b/") ? String(s.dropFirst(2)) : s
                }
                continue
            }

            guard currentPath != nil else { continue }

            if line.hasPrefix("new file mode") {
                currentStatus = "added"
                continue
            }
            if line.hasPrefix("deleted file mode") {
                currentStatus = "deleted"
                continue
            }
            if line.hasPrefix("Binary files ") {
                currentIsBinary = true
                continue
            }
            if line.hasPrefix("+++ b/") {
                currentPath = String(line.dropFirst(6))
                continue
            }
            if line.hasPrefix("--- ") || line.hasPrefix("index ") || line.hasPrefix("+++ /dev/null") {
                continue
            }

            if line.hasPrefix("@@"), let hunkRegex {
                flushHunk()
                let ns = line as NSString
                if let match = hunkRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                    hunkOldStart = Int(ns.substring(with: match.range(at: 1))) ?? 1
                    hunkNewStart = Int(ns.substring(with: match.range(at: 2))) ?? 1
                    let sym = ns.substring(with: match.range(at: 3)).trimmingCharacters(in: .whitespaces)
                    hunkSymbol = sym.isEmpty ? nil : sym
                    oldLine = hunkOldStart
                    newLine = hunkNewStart
                    hunkHeader = line
                }
                continue
            }

            if hunkHeader != nil {
                if line.hasPrefix("+") {
                    additions += 1
                    hunkLines.append(CodeDiffLine(kind: .addition, oldLineNumber: nil, newLineNumber: newLine, content: String(line.dropFirst())))
                    newLine += 1
                } else if line.hasPrefix("-") {
                    deletions += 1
                    hunkLines.append(CodeDiffLine(kind: .deletion, oldLineNumber: oldLine, newLineNumber: nil, content: String(line.dropFirst())))
                    oldLine += 1
                } else if line.hasPrefix(" ") {
                    hunkLines.append(CodeDiffLine(kind: .context, oldLineNumber: oldLine, newLineNumber: newLine, content: String(line.dropFirst())))
                    oldLine += 1
                    newLine += 1
                }
            }
        }

        flushFile()
        return files
    }
}
