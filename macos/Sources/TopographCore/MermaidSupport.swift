import Foundation

public enum MermaidSupport {
    public static let extensions: Set<String> = ["mmd", "mermaid"]

    public static let blankFlowchart = """
    flowchart LR
      A[Client] --> B[API Gateway]
      B --> C[Service]
      C --> D[(Database)]
    """

    public static let sequenceTemplate = """
    sequenceDiagram
      autonumber
      actor Client
      participant API as API Gateway
      participant Svc as Service
      database DB as PostgreSQL
      Client->>API: POST /v2/orders
      API->>Svc: Create Order
      Svc->>DB: INSERT order
      DB-->>Svc: OK
      Svc-->>API: 201 Created
      API-->>Client: Order Created
    """

    public static let stateTemplate = """
    stateDiagram-v2
      [*] --> Draft
      Draft --> Pending : Submit
      Pending --> Approved : Approve
      Pending --> Rejected : Reject
      Approved --> [*]
      Rejected --> [*]
    """

    public static let erTemplate = """
    erDiagram
      CUSTOMER ||--o{ ORDER : places
      ORDER ||--|{ LINE_ITEM : contains
      CUSTOMER {
        uuid id PK
        string email
      }
      ORDER {
        uuid id PK
        uuid customer_id FK
        string status
      }
      LINE_ITEM {
        uuid id PK
        uuid order_id FK
        decimal amount
      }
    """

    private static let headerKeywords: [String] = [
        "flowchart", "graph ", "graph\n", "sequenceDiagram", "stateDiagram", "stateDiagram-v2",
        "erDiagram", "classDiagram", "gantt", "journey", "mindmap", "pie", "gitGraph", "C4Context", "C4Container", "C4Component", "timeline", "quadrantChart", "xychart-beta"
    ]

    public static func isMermaidContent(_ content: String) -> Bool {
        let lines = content.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("%%") { continue }
            return headerKeywords.contains { kw in
                trimmed.lowercased().hasPrefix(kw.lowercased())
            }
        }
        return false
    }

    public static func detectDiagramType(_ content: String) -> String? {
        let lines = content.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("%%") { continue }
            let token = trimmed.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
            return token.isEmpty ? nil : token
        }
        return nil
    }
}

public enum MermaidValidator {
    private static let knownHeaders: Set<String> = [
        "flowchart", "graph", "sequencediagram", "statediagram", "statediagram-v2",
        "erdiagram", "classdiagram", "gantt", "journey", "mindmap", "pie", "gitgraph",
        "c4context", "c4container", "c4component", "c4dynamic", "c4deployment",
        "timeline", "quadrantchart", "xychart-beta", "zenuml", "sankey-beta", "block-beta"
    ]

    public static func validate(_ source: String) -> DiagramSyntaxError? {
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var headerFound = false
        var headerLine = 1
        var subgraphDepth = 0
        var blockDepth = 0
        var braceDepth = 0
        var headerToken = ""

        for (idx, raw) in lines.enumerated() {
            let lineNum = idx + 1
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("%%") { continue }

            if !headerFound {
                let firstWord = trimmed.split(whereSeparator: { $0.isWhitespace }).first.map { String($0).lowercased() } ?? ""
                if !knownHeaders.contains(firstWord) {
                    return DiagramSyntaxError(
                        line: lineNum,
                        message: "Unknown or missing Mermaid diagram header '\(firstWord)'. Expected e.g. flowchart, sequenceDiagram, stateDiagram-v2, erDiagram."
                    )
                }
                headerFound = true
                headerLine = lineNum
                headerToken = firstWord
                continue
            }

            let lower = trimmed.lowercased()
            if lower.hasPrefix("subgraph ") || lower == "subgraph" {
                subgraphDepth += 1
            } else if headerToken == "sequencediagram" &&
                        (lower.hasPrefix("alt ") || lower.hasPrefix("opt ") || lower.hasPrefix("loop ") || lower.hasPrefix("par ") || lower.hasPrefix("critical ") || lower.hasPrefix("break ") || lower.hasPrefix("rect ")) {
                blockDepth += 1
            } else if lower == "end" {
                if blockDepth > 0 {
                    blockDepth -= 1
                } else if subgraphDepth > 0 {
                    subgraphDepth -= 1
                } else {
                    return DiagramSyntaxError(line: lineNum, message: "Unexpected 'end' without a matching subgraph or control block.")
                }
            }

            if headerToken != "erdiagram" || !trimmed.contains("--") {
                for ch in trimmed {
                    if ch == "{" { braceDepth += 1 }
                    else if ch == "}" { braceDepth -= 1 }
                }
                if braceDepth < 0 {
                    return DiagramSyntaxError(line: lineNum, message: "Unmatched closing brace '}'.")
                }
            }
        }

        if !headerFound {
            return DiagramSyntaxError(line: 1, message: "Mermaid diagram is empty.")
        }
        if subgraphDepth > 0 {
            return DiagramSyntaxError(line: headerLine, message: "Unclosed 'subgraph' block (missing 'end').")
        }
        if blockDepth > 0 {
            return DiagramSyntaxError(line: headerLine, message: "Unclosed sequence control block (missing 'end').")
        }
        if braceDepth != 0 {
            return DiagramSyntaxError(line: headerLine, message: "Unbalanced curly braces '{' / '}' in Mermaid diagram.")
        }
        return nil
    }
}

public enum MermaidSyntaxHighlighter {
    private static let commentRegex = try! NSRegularExpression(pattern: #"(?m)^\s*%%.*$"#)
    private static let keywordRegex = try! NSRegularExpression(
        pattern: #"\b(?:flowchart|graph|sequenceDiagram|stateDiagram|stateDiagram-v2|erDiagram|classDiagram|subgraph|end|participant|actor|database|alt|else|opt|loop|par|and|rect|autonumber|Note|over|right of|left of|state|class|as|TB|TD|BT|RL|LR)\b"#
    )
    private static let arrowRegex = try! NSRegularExpression(pattern: #"-->>|->>|-->|---|-\.-|==>|\|\|--o\{|\|\|--\|\{|\}o--\|\||-->|\.\.>"#)
    private static let stringRegex = try! NSRegularExpression(pattern: #""(?:\\.|[^"\\\n])*""#)

    public static func tokenize(_ text: String) -> [HighlightToken] {
        let nsText = text as NSString
        guard nsText.length > 0 else { return [] }
        let full = NSRange(location: 0, length: nsText.length)
        var occupied = IndexSet()
        var tokens: [HighlightToken] = []
        let rules: [(NSRegularExpression, PlantUMLTokenKind)] = [
            (commentRegex, .comment),
            (stringRegex, .string),
            (keywordRegex, .keyword),
            (arrowRegex, .arrow)
        ]
        for (regex, kind) in rules {
            for m in regex.matches(in: text, range: full) {
                let r = m.range
                guard r.location != NSNotFound, r.length > 0 else { continue }
                let set = IndexSet(integersIn: r.location..<(r.location + r.length))
                if !occupied.intersection(set).isEmpty { continue }
                occupied.formUnion(set)
                tokens.append(HighlightToken(range: r, kind: kind))
            }
        }
        return tokens
    }
}

public enum MermaidDiffEngine {
    private static let edgeRegex = try! NSRegularExpression(
        pattern: #"^\s*([A-Za-z0-9_.\-]+)\s*(?:-->>|->>|-->|---|-\.->|==>|\|\|--o\{|\|\|--\|\{|\}o--o\{|->)\s*([A-Za-z0-9_.\-]+)(?:\s*[:|]\s*(.*))?$"#
    )
    private static let declRegex = try! NSRegularExpression(
        pattern: #"^\s*(?:participant|actor|database|state|class|entity|subgraph)\s+([A-Za-z0-9_.\-]+)(?:\s+as\s+(.+))?$"#,
        options: [.caseInsensitive]
    )

    public static func diff(baseSource: String, targetSource: String) -> DiagramDiffReport {
        let baseElems = extractElements(baseSource)
        let targetElems = extractElements(targetSource)
        var items: [DiagramDiffItem] = []
        var added = 0, removed = 0, modified = 0, unchanged = 0

        if baseElems.type != targetElems.type && (!baseElems.type.isEmpty || !targetElems.type.isEmpty) {
            modified += 1
            items.append(DiagramDiffItem(
                id: "mmd:type",
                kind: .modified,
                elementType: "header",
                label: "Diagram Type",
                summary: "\(baseElems.type) → \(targetElems.type)",
                propertyDiffs: [DiagramPropertyDiff(field: "type", beforeValue: baseElems.type, afterValue: targetElems.type)],
                baseLine: 1,
                targetLine: 1
            ))
        }

        let allKeys = Set(baseElems.entries.keys).union(targetElems.entries.keys).sorted()
        for key in allKeys {
            let b = baseElems.entries[key]
            let t = targetElems.entries[key]
            switch (b, t) {
            case (nil, let tv?):
                added += 1
                items.append(DiagramDiffItem(id: "mmd:add:\(key)", kind: .added, elementType: tv.kind, label: tv.label, summary: "Added \(tv.kind): \(tv.label)", targetLine: tv.line))
            case (let bv?, nil):
                removed += 1
                items.append(DiagramDiffItem(id: "mmd:rem:\(key)", kind: .removed, elementType: bv.kind, label: bv.label, summary: "Removed \(bv.kind): \(bv.label)", baseLine: bv.line))
            case (let bv?, let tv?):
                if bv.detail != tv.detail {
                    modified += 1
                    items.append(DiagramDiffItem(
                        id: "mmd:mod:\(key)",
                        kind: .modified,
                        elementType: tv.kind,
                        label: tv.label,
                        summary: "\(bv.detail) → \(tv.detail)",
                        propertyDiffs: [DiagramPropertyDiff(field: "label", beforeValue: bv.detail, afterValue: tv.detail)],
                        baseLine: bv.line,
                        targetLine: tv.line
                    ))
                } else {
                    unchanged += 1
                }
            default:
                break
            }
        }

        return DiagramDiffReport(
            format: .mermaid,
            strategy: .mermaidStructuralDiff,
            alignOffsetX: 0,
            alignOffsetY: 0,
            counts: DiagramDiffCounts(added: added, removed: removed, modified: modified, moved: 0, unchanged: unchanged),
            items: items,
            unchangedBaseIds: [],
            unchangedTargetIds: [],
            matchedIdPairs: [:],
            warnings: []
        )
    }

    private struct Elem {
        let kind: String
        let label: String
        let detail: String
        let line: Int
    }

    private static func extractElements(_ source: String) -> (type: String, entries: [String: Elem]) {
        let type = MermaidSupport.detectDiagramType(source) ?? ""
        var entries: [String: Elem] = [:]
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        for (idx, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("%%") { continue }
            let ns = line as NSString
            let range = NSRange(location: 0, length: ns.length)
            if let m = declRegex.firstMatch(in: line, range: range), m.numberOfRanges >= 2 {
                let id = ns.substring(with: m.range(at: 1))
                let alias = m.numberOfRanges >= 3 && m.range(at: 2).location != NSNotFound
                    ? ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
                    : id
                entries["node:\(id)"] = Elem(kind: "node", label: id, detail: alias, line: idx + 1)
            } else if let m = edgeRegex.firstMatch(in: line, range: range), m.numberOfRanges >= 3 {
                let from = ns.substring(with: m.range(at: 1))
                let to = ns.substring(with: m.range(at: 2))
                let lbl = m.numberOfRanges >= 4 && m.range(at: 3).location != NSNotFound
                    ? ns.substring(with: m.range(at: 3)).trimmingCharacters(in: .whitespaces)
                    : ""
                let key = "edge:\(from)->\(to)#\(idx)"
                let baseEdgeKey = "edge:\(from)->\(to)"
                let finalKey = entries[baseEdgeKey] == nil ? baseEdgeKey : key
                entries[finalKey] = Elem(kind: "edge", label: "\(from) → \(to)", detail: lbl, line: idx + 1)
            }
        }
        return (type, entries)
    }
}
