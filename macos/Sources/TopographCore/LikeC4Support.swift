import Foundation

public struct LikeC4ProjectFile: Codable, Sendable, Equatable {
    public let path: String
    public let content: String

    public init(path: String, content: String) {
        self.path = path
        self.content = content
    }
}

public enum LikeC4Support {
    public static let extensions: Set<String> = ["c4", "likec4"]

    public static let blankModel = """
    specification {
      element person {
        style {
          shape person
          color indigo
        }
      }
      element system {
        style {
          color blue
        }
      }
      element container {
        style {
          color sky
        }
      }
      element database {
        style {
          shape storage
          color slate
        }
      }
      tag ToBe
    }

    model {
      user = person 'Client' 'Digital banking user'
      platform = system 'Platform' 'Core application platform' {
        api = container 'API Service' 'Handles client requests' 'HTTPS / JSON'
        db = database 'PostgreSQL' 'Primary relational database' 'PostgreSQL 16'
        api -> db 'Reads & writes' 'SQL'
      }
      user -> platform.api 'Uses' 'HTTPS'
    }

    views {
      view index {
        title 'System Context'
        include *
      }
      view containers of platform {
        title 'Platform Containers'
        include *
      }
    }
    """

    public static let systemLandscapeTemplate = """
    specification {
      element person {
        style {
          shape person
          color indigo
        }
      }
      element system {
        style {
          color blue
        }
      }
      element external {
        style {
          color muted
        }
      }
      tag ToBe
    }

    model {
      customer = person 'Business Client' 'Uses web and mobile channels'
      core = system 'Core System' 'Main business platform'
      gateway = system 'API Gateway' 'Unified entry point' {
        #ToBe
      }
      ext = external 'External Provider' 'Third-party integration'

      customer -> core 'Current direct access' 'HTTPS'
      customer -> gateway 'Target routed access' 'HTTPS' {
        #ToBe
      }
      gateway -> core 'Proxies' 'HTTPS' {
        #ToBe
      }
      core -> ext 'Calls' 'REST'
    }

    views {
      view landscape_asis {
        title 'Landscape (As-Is)'
        include *
        exclude * where tag is #ToBe
      }
      view landscape_tobe {
        title 'Landscape (To-Be)'
        include *
      }
    }
    """

    private static let topLevelKeywords: [String] = [
        "specification", "model", "views", "deployment", "global", "import "
    ]

    public static func isLikeC4Content(_ content: String) -> Bool {
        let lines = content.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var inBlockComment = false
        for raw in lines {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if inBlockComment {
                if let r = trimmed.range(of: "*/") {
                    inBlockComment = false
                    let rest = trimmed[r.upperBound...].trimmingCharacters(in: .whitespaces)
                    if rest.isEmpty { continue }
                    return topLevelKeywords.contains { rest.hasPrefix($0) }
                }
                continue
            }
            if trimmed.isEmpty || trimmed.hasPrefix("//") { continue }
            if trimmed.hasPrefix("/*") {
                if !trimmed.contains("*/") { inBlockComment = true }
                continue
            }
            return topLevelKeywords.contains { kw in
                trimmed == kw || trimmed.hasPrefix(kw + " ") || trimmed.hasPrefix(kw + "{") || trimmed.hasPrefix(kw)
            }
        }
        return false
    }

    public static func findProjectRoot(for fileURL: URL) -> URL {
        let fm = FileManager.default
        var current = fileURL.deletingLastPathComponent().standardizedFileURL
        for _ in 0..<3 {
            let cfg = current.appendingPathComponent("likec4.config.json")
            if fm.fileExists(atPath: cfg.path) {
                return current
            }
            let parent = current.deletingLastPathComponent().standardizedFileURL
            if parent.path == current.path { break }
            current = parent
        }
        return fileURL.deletingLastPathComponent().standardizedFileURL
    }

    public static func collectProjectFiles(for activeFileURL: URL?, activeSource: String) -> (rootURL: URL?, files: [LikeC4ProjectFile]) {
        guard let activeFileURL else {
            return (nil, [LikeC4ProjectFile(path: "architecture.c4", content: activeSource)])
        }
        let fm = FileManager.default
        let stdActive = activeFileURL.resolvingSymlinksInPath().standardizedFileURL
        let rootURL = findProjectRoot(for: stdActive)
        let rootPath = rootURL.resolvingSymlinksInPath().standardizedFileURL.path
        let skipDirs: Set<String> = [".git", "node_modules", "dist", "rendered"]

        var collected: [LikeC4ProjectFile] = []
        var sawActive = false

        if let enumerator = fm.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) {
            for case let itemURL as URL in enumerator {
                let name = itemURL.lastPathComponent
                let isDir = ((try? itemURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true)
                if isDir {
                    if skipDirs.contains(name) { enumerator.skipDescendants() }
                    continue
                }
                let ext = itemURL.pathExtension.lowercased()
                guard extensions.contains(ext) else { continue }
                let stdItem = itemURL.resolvingSymlinksInPath().standardizedFileURL
                let rel: String
                if stdItem.path.hasPrefix(rootPath + "/") {
                    rel = String(stdItem.path.dropFirst(rootPath.count + 1))
                } else {
                    rel = stdItem.lastPathComponent
                }
                if stdItem.path == stdActive.path {
                    sawActive = true
                    collected.append(LikeC4ProjectFile(path: rel, content: activeSource))
                } else if let text = try? String(contentsOf: stdItem, encoding: .utf8) {
                    collected.append(LikeC4ProjectFile(path: rel, content: text))
                }
            }
        }

        if !sawActive {
            collected.append(LikeC4ProjectFile(path: stdActive.lastPathComponent, content: activeSource))
        }

        collected.sort { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        return (rootURL, collected)
    }

    public static func locateCLIRenderScript() -> URL? {
        let fm = FileManager.default
        if let resURL = Bundle.main.resourceURL {
            let bundled = resURL.appendingPathComponent("likec4/likec4-cli-render.mjs")
            if fm.fileExists(atPath: bundled.path) { return bundled }
        }
        let execDir = URL(fileURLWithPath: CommandLine.arguments.first ?? "").deletingLastPathComponent()
        let candidates = [
            execDir.deletingLastPathComponent().appendingPathComponent("Resources/likec4/likec4-cli-render.mjs"),
            URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("shared/likec4/likec4-cli-render.mjs"),
            URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("../shared/likec4/likec4-cli-render.mjs"),
            URL(fileURLWithPath: "/Applications/Topograph.app/Contents/Resources/likec4/likec4-cli-render.mjs"),
        ]
        return candidates.first { fm.fileExists(atPath: $0.path) }
    }
}

public enum LikeC4Validator {
    private static let blockKeywords: Set<String> = [
        "specification", "model", "views", "deployment", "global", "import", "extend"
    ]

    public static func validate(_ source: String) -> DiagramSyntaxError? {
        let normalized = source.replacingOccurrences(of: "\r\n", with: "\n")
        let trimmed = normalized.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return DiagramSyntaxError(line: 1, message: "LikeC4 document is empty.")
        }

        var line = 1
        var braceDepth = 0
        var braceStack: [Int] = []
        var inLineComment = false
        var inBlockComment = false
        var inStringQuote: Character? = nil
        var inTripleQuote = false
        var stringStartLine = 1
        var hasTopLevelBlock = false

        let chars = Array(normalized)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            let next: Character? = (i + 1 < chars.count) ? chars[i + 1] : nil
            let next2: Character? = (i + 2 < chars.count) ? chars[i + 2] : nil

            if inLineComment {
                if c == "\n" {
                    inLineComment = false
                    line += 1
                }
                i += 1
                continue
            }
            if inBlockComment {
                if c == "\n" { line += 1 }
                if c == "*" && next == "/" {
                    inBlockComment = false
                    i += 2
                    continue
                }
                i += 1
                continue
            }
            if let q = inStringQuote {
                if c == "\n" { line += 1 }
                if c == "\\" && next != nil {
                    if next == "\n" { line += 1 }
                    i += 2
                    continue
                }
                if inTripleQuote {
                    if c == q && next == q && next2 == q {
                        inStringQuote = nil
                        inTripleQuote = false
                        i += 3
                        continue
                    }
                } else if c == q {
                    inStringQuote = nil
                }
                i += 1
                continue
            }

            if c == "\n" {
                line += 1
                i += 1
                continue
            }
            if c == "/" && next == "/" {
                inLineComment = true
                i += 2
                continue
            }
            if c == "/" && next == "*" {
                inBlockComment = true
                i += 2
                continue
            }
            if c == "\"" || c == "'" {
                inStringQuote = c
                stringStartLine = line
                if next == c && next2 == c {
                    inTripleQuote = true
                    i += 3
                } else {
                    inTripleQuote = false
                    i += 1
                }
                continue
            }
            if c == "{" {
                braceDepth += 1
                braceStack.append(line)
                i += 1
                continue
            }
            if c == "}" {
                braceDepth -= 1
                if braceDepth < 0 {
                    return DiagramSyntaxError(line: line, message: "Unmatched closing brace '}' in LikeC4 file.")
                }
                _ = braceStack.popLast()
                i += 1
                continue
            }
            i += 1
        }

        if inBlockComment {
            return DiagramSyntaxError(line: line, message: "Unclosed block comment '/*' in LikeC4 file.")
        }
        if inStringQuote != nil {
            return DiagramSyntaxError(line: stringStartLine, message: "Unclosed string literal in LikeC4 file.")
        }
        if braceDepth > 0 {
            return DiagramSyntaxError(line: braceStack.last ?? 1, message: "Unclosed '{' block (missing '}') in LikeC4 file.")
        }

        for raw in normalized.components(separatedBy: "\n") {
            let t = raw.trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t.hasPrefix("//") || t.hasPrefix("/*") { continue }
            let token = t.split(whereSeparator: { $0.isWhitespace || $0 == "{" }).first.map { String($0) } ?? ""
            if blockKeywords.contains(token) || t.contains("->") || t.contains("=") {
                hasTopLevelBlock = true
                break
            }
        }
        if !hasTopLevelBlock {
            return DiagramSyntaxError(
                line: 1,
                message: "Expected a LikeC4 block (specification, model, views, deployment, extend, or import)."
            )
        }
        return nil
    }
}

public enum LikeC4SyntaxHighlighter {
    private static let blockCommentRegex = try! NSRegularExpression(pattern: #"/\*[\s\S]*?\*/"#)
    private static let lineCommentRegex = try! NSRegularExpression(pattern: #"(?m)//.*$"#)
    private static let tripleStringRegex = try! NSRegularExpression(pattern: #"'''[\s\S]*?'''|"""[\s\S]*?""""#)
    private static let stringRegex = try! NSRegularExpression(pattern: #""(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'"#)
    private static let tagRegex = try! NSRegularExpression(pattern: #"#[A-Za-z_][A-Za-z0-9_\-]*"#)
    private static let arrowRegex = try! NSRegularExpression(pattern: #"-\[[^\]]*\]->|->|<->"#)
    private static let keywordRegex = try! NSRegularExpression(
        pattern: #"\b(?:specification|element|relationship|tag|color|model|extend|views|view|deployment|node|instanceOf|global|style|shape|border|opacity|icon|title|description|technology|link|metadata|include|exclude|where|is|not|and|or|kind|autoLayout|TopBottom|BottomTop|LeftRight|RightLeft|dynamic|parallel|of|with|group|dashed|solid|dotted|primary|secondary|muted|slate|gray|blue|sky|indigo|green|amber|red|person|browser|mobile|storage|cylinder|queue|rectangle|component|import|from)\b"#
    )

    public static func tokenize(_ text: String) -> [HighlightToken] {
        let nsText = text as NSString
        guard nsText.length > 0 else { return [] }
        let full = NSRange(location: 0, length: nsText.length)
        var occupied = IndexSet()
        var tokens: [HighlightToken] = []
        let rules: [(NSRegularExpression, PlantUMLTokenKind)] = [
            (blockCommentRegex, .comment),
            (lineCommentRegex, .comment),
            (tripleStringRegex, .string),
            (stringRegex, .string),
            (tagRegex, .colorHex),
            (arrowRegex, .arrow),
            (keywordRegex, .keyword)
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

public enum LikeC4DiffEngine {
    private static let elementRegex = try! NSRegularExpression(
        pattern: #"^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*([A-Za-z_][A-Za-z0-9_]*)\s+(?:'([^']*)'|"([^"]*)")"#
    )
    private static let viewRegex = try! NSRegularExpression(
        pattern: #"^\s*view\s+([A-Za-z_][A-Za-z0-9_\-]*)(?:\s+of\s+([A-Za-z_][A-Za-z0-9_.]*))?"#
    )
    private static let relRegex = try! NSRegularExpression(
        pattern: #"^\s*([A-Za-z_][A-Za-z0-9_.]*)\s*->\s*([A-Za-z_][A-Za-z0-9_.]*)(?:\s+(?:'([^']*)'|"([^"]*)"))?"#
    )

    private struct Elem {
        let kind: String
        let label: String
        let detail: String
        let line: Int
    }

    public static func diff(baseSource: String, targetSource: String) -> DiagramDiffReport {
        let b = extract(baseSource)
        let t = extract(targetSource)
        var items: [DiagramDiffItem] = []
        var added = 0, removed = 0, modified = 0, unchanged = 0

        for key in Set(b.keys).union(t.keys).sorted() {
            switch (b[key], t[key]) {
            case (nil, let tv?):
                added += 1
                items.append(DiagramDiffItem(id: "lc4:add:\(key)", kind: .added, elementType: tv.kind, label: tv.label, summary: "Added \(tv.kind): \(tv.detail)", targetLine: tv.line))
            case (let bv?, nil):
                removed += 1
                items.append(DiagramDiffItem(id: "lc4:rem:\(key)", kind: .removed, elementType: bv.kind, label: bv.label, summary: "Removed \(bv.kind): \(bv.detail)", baseLine: bv.line))
            case (let bv?, let tv?):
                if bv.detail != tv.detail {
                    modified += 1
                    items.append(DiagramDiffItem(
                        id: "lc4:mod:\(key)",
                        kind: .modified,
                        elementType: tv.kind,
                        label: tv.label,
                        summary: "\(bv.detail) → \(tv.detail)",
                        propertyDiffs: [DiagramPropertyDiff(field: "detail", beforeValue: bv.detail, afterValue: tv.detail)],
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
            format: .likeC4,
            strategy: .likeC4StructuralDiff,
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

    private static func extract(_ source: String) -> [String: Elem] {
        var map: [String: Elem] = [:]
        let lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        for (idx, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("//") { continue }
            let ns = line as NSString
            let range = NSRange(location: 0, length: ns.length)
            if let m = elementRegex.firstMatch(in: line, range: range) {
                let id = ns.substring(with: m.range(at: 1))
                let kind = ns.substring(with: m.range(at: 2))
                let title = m.range(at: 3).location != NSNotFound ? ns.substring(with: m.range(at: 3)) : (m.range(at: 4).location != NSNotFound ? ns.substring(with: m.range(at: 4)) : id)
                map["el:\(id)"] = Elem(kind: kind, label: id, detail: "\(kind) \"\(title)\"", line: idx + 1)
            } else if let m = viewRegex.firstMatch(in: line, range: range) {
                let id = ns.substring(with: m.range(at: 1))
                let scope = m.range(at: 2).location != NSNotFound ? ns.substring(with: m.range(at: 2)) : ""
                map["view:\(id)"] = Elem(kind: "view", label: id, detail: scope.isEmpty ? "landscape" : "of \(scope)", line: idx + 1)
            } else if let m = relRegex.firstMatch(in: line, range: range) {
                let from = ns.substring(with: m.range(at: 1))
                let to = ns.substring(with: m.range(at: 2))
                let lbl = m.range(at: 3).location != NSNotFound ? ns.substring(with: m.range(at: 3)) : (m.range(at: 4).location != NSNotFound ? ns.substring(with: m.range(at: 4)) : "")
                let baseKey = "rel:\(from)->\(to)"
                let key = map[baseKey] == nil ? baseKey : "\(baseKey)#\(idx)"
                map[key] = Elem(kind: "relationship", label: "\(from) → \(to)", detail: lbl, line: idx + 1)
            }
        }
        return map
    }
}
