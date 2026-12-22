import Foundation

public enum StructuredDataFlavor: String, CaseIterable, Codable, Identifiable, Sendable {
    case json
    case jsonc
    case json5
    case jsonl
    case yaml
    case http
    case toml
    case ini

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .json: return "JSON"
        case .jsonc: return "JSONC"
        case .json5: return "JSON5"
        case .jsonl: return "JSON Lines"
        case .yaml: return "YAML"
        case .http: return "HTTP / REST"
        case .toml: return "TOML"
        case .ini: return "INI / Config"
        }
    }

    public var badgeLabel: String {
        switch self {
        case .json: return "JSON"
        case .jsonc: return "JSONC"
        case .json5: return "JSON5"
        case .jsonl: return "JSONL"
        case .yaml: return "YAML"
        case .http: return "HTTP"
        case .toml: return "TOML"
        case .ini: return "INI"
        }
    }

    public var defaultExtension: String {
        switch self {
        case .json: return "json"
        case .jsonc: return "jsonc"
        case .json5: return "json5"
        case .jsonl: return "jsonl"
        case .yaml: return "yaml"
        case .http: return "http"
        case .toml: return "toml"
        case .ini: return "ini"
        }
    }

    public var supportsJSONFormatting: Bool {
        self == .json || self == .jsonc || self == .json5
    }
}

/// Format detection, starters, and extension catalog for JSON & JSON-adjacent structured data formats.
public enum JSONDataSupport {
    public static let strictJSONExtensions: Set<String> = [
        "json", "geojson", "har", "avsc", "arb", "webmanifest", "ipynb", "mcmeta", "lottie"
    ]
    public static let relaxedJSONExtensions: Set<String> = [
        "jsonc", "json5", "code-workspace", "eslintrc", "babelrc", "prettierrc"
    ]
    public static let jsonlExtensions: Set<String> = ["jsonl", "ndjson"]
    public static let yamlExtensions: Set<String> = ["yaml", "yml"]
    public static let httpExtensions: Set<String> = ["http", "rest"]
    public static let configExtensions: Set<String> = ["toml", "ini", "env", "conf", "cfg", "properties"]

    public static let allExtensions: Set<String> = strictJSONExtensions
        .union(relaxedJSONExtensions)
        .union(jsonlExtensions)
        .union(yamlExtensions)
        .union(httpExtensions)
        .union(configExtensions)

    private static let httpVerbRegex = try! NSRegularExpression(
        pattern: #"(?m)^(?:GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS)\s+(?:https?://|/|\{\{)"#,
        options: []
    )
    private static let yamlKeyLineRegex = try! NSRegularExpression(
        pattern: #"(?m)^[A-Za-z_][A-Za-z0-9_.-]*\s*:(?:\s|$)"#,
        options: []
    )
    private static let tomlSectionRegex = try! NSRegularExpression(
        pattern: #"(?m)^\s*\[{1,2}[A-Za-z0-9_."'-]+\]{1,2}\s*$"#,
        options: []
    )
    private static let kvEqualsRegex = try! NSRegularExpression(
        pattern: #"(?m)^[A-Za-z_][A-Za-z0-9_.-]*\s*=\s*\S+"#,
        options: []
    )

    public static func isJSONLineLogContent(_ content: String) -> Bool {
        let lines = content.prefix(16_384).components(separatedBy: .newlines)
        var jsonLineCount = 0
        var checked = 0
        for raw in lines {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            checked += 1
            if trimmed.hasPrefix("{") && trimmed.hasSuffix("}"),
               let data = trimmed.data(using: .utf8),
               (try? JSONSerialization.jsonObject(with: data)) != nil {
                jsonLineCount += 1
                if jsonLineCount >= 2 { return true }
            }
            if checked >= 12 { break }
        }
        return jsonLineCount >= 1 && checked == jsonLineCount
    }

    public static func detectFlavor(for url: URL?, content: String) -> StructuredDataFlavor {
        let ext = url?.pathExtension.lowercased() ?? ""
        if !ext.isEmpty {
            if strictJSONExtensions.contains(ext) { return .json }
            if ext == "json5" { return .json5 }
            if relaxedJSONExtensions.contains(ext) { return .jsonc }
            if jsonlExtensions.contains(ext) { return .jsonl }
            if yamlExtensions.contains(ext) { return .yaml }
            if httpExtensions.contains(ext) { return .http }
            if ext == "toml" { return .toml }
            if configExtensions.contains(ext) { return .ini }
            if ext == "log" && isJSONLineLogContent(content) { return .jsonl }
        }

        // Handle dotfiles like .eslintrc / .prettierrc / .env without pathExtension
        if let name = url?.lastPathComponent.lowercased() {
            if name == ".eslintrc" || name == ".babelrc" || name == ".prettierrc" {
                return .jsonc
            }
            if name == ".env" || name.hasPrefix(".env.") {
                return .ini
            }
        }

        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .json }

        let sample = String(trimmed.prefix(8192))
        let range = NSRange(location: 0, length: (sample as NSString).length)

        if httpVerbRegex.firstMatch(in: sample, range: range) != nil || sample.hasPrefix("###") {
            return .http
        }
        if isJSONLineLogContent(sample) {
            let nonEmpty = sample.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            if nonEmpty.count >= 2 {
                return .jsonl
            }
        }
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            if sample.contains("//") || sample.contains("/*") {
                return .jsonc
            }
            return .json
        }
        if tomlSectionRegex.firstMatch(in: sample, range: range) != nil && kvEqualsRegex.firstMatch(in: sample, range: range) != nil {
            return .toml
        }
        if kvEqualsRegex.firstMatch(in: sample, range: range) != nil && yamlKeyLineRegex.firstMatch(in: sample, range: range) == nil {
            return .ini
        }
        if yamlKeyLineRegex.firstMatch(in: sample, range: range) != nil || trimmed.hasPrefix("---") {
            return .yaml
        }
        return .json
    }

    public static func isJSONOrAdjacentContent(_ content: String) -> Bool {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        let lowerPrefix = trimmed.prefix(1024).lowercased()
        if lowerPrefix.hasPrefix("@start") || lowerPrefix.hasPrefix("<") || lowerPrefix.hasPrefix("#") {
            if !trimmed.hasPrefix("###") {
                return false
            }
        }
        if SQLDDLSupport.isSQLDDLContent(content) {
            return false
        }

        let sample = String(trimmed.prefix(8192))
        let range = NSRange(location: 0, length: (sample as NSString).length)

        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            return true
        }
        if httpVerbRegex.firstMatch(in: sample, range: range) != nil || sample.hasPrefix("###") {
            return true
        }
        if isJSONLineLogContent(sample) {
            return true
        }
        if tomlSectionRegex.firstMatch(in: sample, range: range) != nil && kvEqualsRegex.firstMatch(in: sample, range: range) != nil {
            return true
        }
        if trimmed.hasPrefix("---") || yamlKeyLineRegex.numberOfMatches(in: sample, range: range) >= 2 {
            return true
        }
        return false
    }

    public static let blankJSON = """
    {
      "name": "untitled",
      "version": "1.0.0",
      "enabled": true,
      "items": []
    }
    """

    public static let starterJSON = """
    {
      "service": "orders-api",
      "version": "2.1.0",
      "environment": "local",
      "features": {
        "idempotency": true,
        "retryCount": 3
      },
      "endpoints": [
        { "method": "POST", "path": "/api/v1/orders", "timeoutMs": 5000 },
        { "method": "GET", "path": "/api/v1/orders/{id}", "timeoutMs": 2000 }
      ]
    }
    """

    public static let starterHTTPRequests = """
    @baseUrl = http://localhost:8080

    ### Create Order
    POST {{baseUrl}}/api/v1/orders
    Content-Type: application/json
    X-Request-Id: 7b9f9f60-2a44-4c6e-9173-9b8d1d4e6f11

    {
      "customerId": 1042,
      "currency": "USD",
      "amount": 125.50,
      "items": [
        { "sku": "ITEM-01", "quantity": 2 }
      ]
    }

    ### Get Order Status
    GET {{baseUrl}}/api/v1/orders/1001
    Accept: application/json
    """
}

/// Validates JSON and JSON-adjacent formats with 1-based line numbers.
public enum JSONDataValidator {
    private static let trailingCommaRegex = try! NSRegularExpression(pattern: #",(\s*[}\]])"#, options: [])

    private static let nsDebugLineRegex = try! NSRegularExpression(pattern: #"line\s+(\d+)"#, options: [.caseInsensitive])
    private static let nsDebugCharRegex = try! NSRegularExpression(pattern: #"character\s+(\d+)"#, options: [.caseInsensitive])

    public static func validate(_ content: String, url: URL? = nil, flavor: StructuredDataFlavor? = nil) -> DiagramSyntaxError? {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return DiagramSyntaxError(line: 1, message: "Document is empty.")
        }

        let resolved = flavor ?? JSONDataSupport.detectFlavor(for: url, content: content)
        switch resolved {
        case .json:
            return validateStrictJSON(content, lineOffset: 0)
        case .jsonc, .json5:
            return validateRelaxedJSON(content, allowJSON5: resolved == .json5)
        case .jsonl:
            return validateJSONLines(content)
        case .http:
            return validateHTTPRequests(content)
        case .yaml, .toml, .ini:
            return validateBalancedStructure(content, flavor: resolved)
        }
    }

    private static func validateStrictJSON(_ text: String, lineOffset: Int) -> DiagramSyntaxError? {
        if let trailingLine = findTrailingCommaLine(in: text) {
            return DiagramSyntaxError(
                line: max(1, trailingLine + lineOffset),
                message: "Trailing comma is not allowed in strict JSON (use .jsonc or .json5)."
            )
        }
        guard let data = text.data(using: .utf8) else {
            return DiagramSyntaxError(line: 1 + lineOffset, message: "Invalid UTF-8 encoding.")
        }
        do {
            _ = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
            return nil
        } catch {
            let nsErr = error as NSError
            let desc = (nsErr.userInfo["NSDebugDescription"] as? String) ?? error.localizedDescription
            let relLine = extractLineNumber(from: desc, in: text)
            let cleaned = desc
                .replacingOccurrences(of: " around character ", with: " near character ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return DiagramSyntaxError(
                line: max(1, relLine + lineOffset),
                message: cleaned.isEmpty ? "Malformed JSON." : cleaned
            )
        }
    }

    private static func findTrailingCommaLine(in text: String) -> Int? {
        let chars = Array(text)
        var i = 0
        var line = 1
        var inString = false
        while i < chars.count {
            let ch = chars[i]
            if ch == "\n" {
                line += 1
                i += 1
                continue
            }
            if inString {
                if ch == "\\" && i + 1 < chars.count {
                    if chars[i + 1] == "\n" { line += 1 }
                    i += 2
                    continue
                }
                if ch == "\"" { inString = false }
                i += 1
                continue
            }
            if ch == "\"" {
                inString = true
                i += 1
                continue
            }
            if ch == "," {
                var j = i + 1
                while j < chars.count && chars[j].isWhitespace { j += 1 }
                if j < chars.count && (chars[j] == "}" || chars[j] == "]") {
                    return line
                }
            }
            i += 1
        }
        return nil
    }

    private static func validateRelaxedJSON(_ text: String, allowJSON5: Bool) -> DiagramSyntaxError? {
        if let balanceErr = checkBalancedJSONBrackets(text, allowComments: true, allowSingleQuotes: allowJSON5) {
            return balanceErr
        }
        let cleaned = stripJSONCommentsAndTrailingCommas(text, preserveNewlines: true)
        if !allowJSON5 {
            return validateStrictJSON(cleaned, lineOffset: 0)
        }
        return nil
    }

    private static func validateJSONLines(_ text: String) -> DiagramSyntaxError? {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        for (idx, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            guard trimmed.hasPrefix("{") || trimmed.hasPrefix("[") else { continue }
            if let err = validateStrictJSON(trimmed, lineOffset: idx) {
                return DiagramSyntaxError(line: idx + 1, message: "JSON line error: \(err.message)")
            }
        }
        return nil
    }

    private static func validateHTTPRequests(_ text: String) -> DiagramSyntaxError? {
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
                let prevIsBlank = (i == 0) || lines[i - 1].trimmingCharacters(in: .whitespaces).isEmpty
                if prevIsBlank {
                    let startIdx = i
                    var blockLines: [String] = []
                    while i < lines.count {
                        let curTrim = lines[i].trimmingCharacters(in: .whitespaces)
                        if curTrim.hasPrefix("###") {
                            break
                        }
                        blockLines.append(lines[i])
                        i += 1
                    }
                    // Trim trailing blank lines from block
                    while let last = blockLines.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
                        blockLines.removeLast()
                    }
                    let block = blockLines.joined(separator: "\n")
                    // Only validate if it looks like a JSON body (not template variable-only block)
                    let stripped = block.replacingOccurrences(of: #"\{\{[^}]+\}\}"#, with: "0", options: .regularExpression)
                    if let err = validateStrictJSON(stripped, lineOffset: startIdx) {
                        return DiagramSyntaxError(line: err.line, message: "Embedded HTTP JSON body error: \(err.message)")
                    }
                    continue
                }
            }
            i += 1
        }
        return nil
    }

    private static func validateBalancedStructure(_ text: String, flavor: StructuredDataFlavor) -> DiagramSyntaxError? {
        let chars = Array(text)
        var line = 1
        var i = 0
        var stack: [(Character, Int)] = []

        while i < chars.count {
            let ch = chars[i]
            if ch == "\n" { line += 1; i += 1; continue }
            if ch == "#" || (flavor == .ini && ch == ";") {
                while i < chars.count && chars[i] != "\n" { i += 1 }
                continue
            }
            if ch == "\"" {
                let startLine = line
                i += 1
                var closed = false
                // Triple quote in TOML
                if flavor == .toml && i + 1 < chars.count && chars[i] == "\"" && chars[i + 1] == "\"" {
                    i += 2
                    while i + 2 < chars.count {
                        if chars[i] == "\n" { line += 1 }
                        if chars[i] == "\"" && chars[i + 1] == "\"" && chars[i + 2] == "\"" {
                            i += 3
                            closed = true
                            break
                        }
                        i += 1
                    }
                } else {
                    while i < chars.count {
                        if chars[i] == "\n" { break }
                        if chars[i] == "\\" && i + 1 < chars.count { i += 2; continue }
                        if chars[i] == "\"" { i += 1; closed = true; break }
                        i += 1
                    }
                }
                if !closed {
                    return DiagramSyntaxError(line: startLine, message: "Unclosed double-quoted string.")
                }
                continue
            }
            if ch == "[" || ch == "{" {
                stack.append((ch, line))
            } else if ch == "]" || ch == "}" {
                let expected: Character = ch == "]" ? "[" : "{"
                guard let top = stack.popLast() else {
                    return DiagramSyntaxError(line: line, message: "Unexpected '\(ch)' without matching '\(expected)'.")
                }
                if top.0 != expected {
                    return DiagramSyntaxError(line: line, message: "Mismatched '\(ch)' (expected close for '\(top.0)' opened at line \(top.1)).")
                }
            }
            i += 1
        }
        if let unclosed = stack.last {
            return DiagramSyntaxError(line: unclosed.1, message: "Unclosed '\(unclosed.0)' opened at line \(unclosed.1).")
        }
        return nil
    }

    private static func checkBalancedJSONBrackets(_ text: String, allowComments: Bool, allowSingleQuotes: Bool) -> DiagramSyntaxError? {
        let chars = Array(text)
        var i = 0
        var line = 1
        var stack: [(Character, Int)] = []

        while i < chars.count {
            let ch = chars[i]
            let next: Character? = i + 1 < chars.count ? chars[i + 1] : nil
            if ch == "\n" { line += 1; i += 1; continue }
            if allowComments && ch == "/" && next == "/" {
                while i < chars.count && chars[i] != "\n" { i += 1 }
                continue
            }
            if allowComments && ch == "/" && next == "*" {
                let startLine = line
                i += 2
                var closed = false
                while i < chars.count {
                    if chars[i] == "\n" { line += 1 }
                    if chars[i] == "*" && i + 1 < chars.count && chars[i + 1] == "/" {
                        i += 2; closed = true; break
                    }
                    i += 1
                }
                if !closed {
                    return DiagramSyntaxError(line: startLine, message: "Unclosed block comment /* ... */.")
                }
                continue
            }
            if ch == "\"" || (allowSingleQuotes && ch == "'") {
                let q = ch
                let startLine = line
                i += 1
                var closed = false
                while i < chars.count {
                    if chars[i] == "\n" && !allowSingleQuotes { break }
                    if chars[i] == "\n" { line += 1 }
                    if chars[i] == "\\" && i + 1 < chars.count { i += 2; continue }
                    if chars[i] == q { i += 1; closed = true; break }
                    i += 1
                }
                if !closed {
                    return DiagramSyntaxError(line: startLine, message: "Unclosed string literal.")
                }
                continue
            }
            if ch == "{" || ch == "[" {
                stack.append((ch, line))
            } else if ch == "}" || ch == "]" {
                let expected: Character = ch == "}" ? "{" : "["
                guard let top = stack.popLast() else {
                    return DiagramSyntaxError(line: line, message: "Unexpected '\(ch)' without matching '\(expected)'.")
                }
                if top.0 != expected {
                    return DiagramSyntaxError(line: line, message: "Mismatched '\(ch)' (expected close for '\(top.0)' opened at line \(top.1)).")
                }
            }
            i += 1
        }
        if let unclosed = stack.last {
            return DiagramSyntaxError(line: unclosed.1, message: "Unclosed '\(unclosed.0)' opened at line \(unclosed.1).")
        }
        return nil
    }

    /// Strips `//` and `/* ... */` comments plus trailing commas while optionally keeping newline offsets intact.
    public static func stripJSONCommentsAndTrailingCommas(_ text: String, preserveNewlines: Bool = true) -> String {
        let chars = Array(text)
        var out: [Character] = []
        out.reserveCapacity(chars.count)
        var i = 0
        var inString = false

        while i < chars.count {
            let ch = chars[i]
            let next: Character? = i + 1 < chars.count ? chars[i + 1] : nil
            if inString {
                out.append(ch)
                if ch == "\\" && i + 1 < chars.count {
                    out.append(chars[i + 1])
                    i += 2
                    continue
                }
                if ch == "\"" { inString = false }
                i += 1
                continue
            }
            if ch == "\"" {
                inString = true
                out.append(ch)
                i += 1
                continue
            }
            if ch == "/" && next == "/" {
                while i < chars.count && chars[i] != "\n" { i += 1 }
                continue
            }
            if ch == "/" && next == "*" {
                i += 2
                while i < chars.count {
                    if chars[i] == "\n" && preserveNewlines { out.append("\n") }
                    if chars[i] == "*" && i + 1 < chars.count && chars[i + 1] == "/" {
                        i += 2
                        break
                    }
                    i += 1
                }
                continue
            }
            out.append(ch)
            i += 1
        }

        let noComments = String(out)
        let ns = noComments as NSString
        return trailingCommaRegex.stringByReplacingMatches(
            in: noComments,
            options: [],
            range: NSRange(location: 0, length: ns.length),
            withTemplate: "$1"
        )
    }

    private static func extractLineNumber(from debugDescription: String, in content: String) -> Int {
        let nsDesc = debugDescription as NSString
        let fullRange = NSRange(location: 0, length: nsDesc.length)

        if let m = nsDebugLineRegex.firstMatch(in: debugDescription, range: fullRange),
           m.numberOfRanges > 1,
           let lineNum = Int(nsDesc.substring(with: m.range(at: 1))) {
            return max(1, lineNum)
        }
        if let m = nsDebugCharRegex.firstMatch(in: debugDescription, range: fullRange),
           m.numberOfRanges > 1,
           let charOffset = Int(nsDesc.substring(with: m.range(at: 1))) {
            let prefix = String(content.prefix(max(0, charOffset)))
            return max(1, prefix.components(separatedBy: .newlines).count)
        }
        return 1
    }
}

/// Regex tokenizer for JSON and JSON-adjacent source files reusing `HighlightToken` / `PlantUMLTokenKind`.
public enum StructuredDataSyntaxHighlighter {
    private static let blockCommentRegex = try! NSRegularExpression(pattern: #"/\*[\s\S]*?\*/"#, options: [])
    private static let slashLineCommentRegex = try! NSRegularExpression(pattern: #"//.*$"#, options: [.anchorsMatchLines])
    private static let hashLineCommentRegex = try! NSRegularExpression(pattern: #"(?:^|\s)#.*$"#, options: [.anchorsMatchLines])
    private static let iniCommentRegex = try! NSRegularExpression(pattern: #"^\s*[#;].*$"#, options: [.anchorsMatchLines])

    private static let jsonKeyRegex = try! NSRegularExpression(pattern: #""(?:\\.|[^"\\\n])*"(?=\s*:)"#, options: [])
    private static let doubleStringRegex = try! NSRegularExpression(pattern: #""(?:\\.|[^"\\\n])*""#, options: [])
    private static let singleStringRegex = try! NSRegularExpression(pattern: #"'(?:\\.|[^'\\\n])*'"#, options: [])
    private static let boolNullRegex = try! NSRegularExpression(pattern: #"\b(?:true|false|null|True|False|NULL|None|yes|no)\b"#, options: [])
    private static let numberRegex = try! NSRegularExpression(pattern: #"-?\b\d+(?:\.\d+)?(?:[eE][+-]?\d+)?\b"#, options: [])

    private static let yamlDocMarkerRegex = try! NSRegularExpression(pattern: #"^(?:---|\.\.\.)\s*$"#, options: [.anchorsMatchLines])
    private static let yamlKeyRegex = try! NSRegularExpression(pattern: #"^\s*(?:-\s+)?[A-Za-z_][A-Za-z0-9_./-]*(?=\s*:)"#, options: [.anchorsMatchLines])

    private static let httpSeparatorRegex = try! NSRegularExpression(pattern: #"^###.*$"#, options: [.anchorsMatchLines])
    private static let httpVerbRegex = try! NSRegularExpression(pattern: #"^(?:GET|POST|PUT|PATCH|DELETE|HEAD|OPTIONS)\b"#, options: [.anchorsMatchLines])
    private static let httpVarCleanRegex = try! NSRegularExpression(pattern: #"\{\{[A-Za-z0-9_.-]+\}\}|^@[A-Za-z_][A-Za-z0-9_]*"#, options: [.anchorsMatchLines])
    private static let httpHeaderRegex = try! NSRegularExpression(pattern: #"^[A-Za-z][A-Za-z0-9-]*(?=\s*:)"#, options: [.anchorsMatchLines])
    private static let httpURLRegex = try! NSRegularExpression(pattern: #"https?://[^\s]+"#, options: [])

    private static let tomlSectionRegex = try! NSRegularExpression(pattern: #"^\s*\[{1,2}[^\]\n]+\]{1,2}\s*$"#, options: [.anchorsMatchLines])
    private static let tomlKeyRegex = try! NSRegularExpression(pattern: #"^\s*[A-Za-z0-9_."'-]+(?=\s*=)"#, options: [.anchorsMatchLines])

    public static func tokenize(_ text: String, flavor: StructuredDataFlavor) -> [HighlightToken] {
        let nsText = text as NSString
        let fullLength = nsText.length
        guard fullLength > 0 else { return [] }
        let fullRange = NSRange(location: 0, length: fullLength)
        var occupied = IndexSet()
        var tokens: [HighlightToken] = []

        func claim(_ regex: NSRegularExpression, kind: PlantUMLTokenKind) {
            for m in regex.matches(in: text, range: fullRange) {
                let r = m.range
                guard r.location != NSNotFound, r.length > 0 else { continue }
                let set = IndexSet(integersIn: r.location..<(r.location + r.length))
                if !occupied.intersection(set).isEmpty { continue }
                occupied.formUnion(set)
                tokens.append(HighlightToken(range: r, kind: kind))
            }
        }

        switch flavor {
        case .json, .jsonl:
            claim(jsonKeyRegex, kind: .typeKeyword)
            claim(doubleStringRegex, kind: .string)
            claim(boolNullRegex, kind: .keyword)
            claim(numberRegex, kind: .colorHex)

        case .jsonc, .json5:
            claim(blockCommentRegex, kind: .comment)
            claim(slashLineCommentRegex, kind: .comment)
            claim(jsonKeyRegex, kind: .typeKeyword)
            claim(doubleStringRegex, kind: .string)
            claim(singleStringRegex, kind: .string)
            claim(boolNullRegex, kind: .keyword)
            claim(numberRegex, kind: .colorHex)

        case .yaml:
            claim(hashLineCommentRegex, kind: .comment)
            claim(yamlDocMarkerRegex, kind: .directive)
            claim(yamlKeyRegex, kind: .typeKeyword)
            claim(doubleStringRegex, kind: .string)
            claim(singleStringRegex, kind: .string)
            claim(boolNullRegex, kind: .keyword)
            claim(numberRegex, kind: .colorHex)

        case .http:
            claim(httpSeparatorRegex, kind: .preprocessor)
            claim(slashLineCommentRegex, kind: .comment)
            claim(httpVerbRegex, kind: .directive)
            claim(httpVarCleanRegex, kind: .skinparam)
            claim(httpURLRegex, kind: .string)
            claim(jsonKeyRegex, kind: .typeKeyword)
            claim(httpHeaderRegex, kind: .typeKeyword)
            claim(doubleStringRegex, kind: .string)
            claim(boolNullRegex, kind: .keyword)
            claim(numberRegex, kind: .colorHex)

        case .toml, .ini:
            claim(iniCommentRegex, kind: .comment)
            claim(tomlSectionRegex, kind: .directive)
            claim(tomlKeyRegex, kind: .typeKeyword)
            claim(doubleStringRegex, kind: .string)
            claim(singleStringRegex, kind: .string)
            claim(boolNullRegex, kind: .keyword)
            claim(numberRegex, kind: .colorHex)
        }

        return tokens
    }
}

/// Formatting helpers for JSON & JSONC documents.
public enum JSONDataFormatter {
    public static func prettyPrintJSON(_ text: String, sortedKeys: Bool = false) throws -> String {
        let cleaned = JSONDataValidator.stripJSONCommentsAndTrailingCommas(text, preserveNewlines: true)
        guard let data = cleaned.data(using: .utf8) else {
            throw NSError(domain: "JSONDataFormatter", code: 1, userInfo: [NSLocalizedDescriptionKey: "Input is not valid UTF-8."])
        }
        let obj = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        var options: JSONSerialization.WritingOptions = [.prettyPrinted, .withoutEscapingSlashes]
        if sortedKeys { options.insert(.sortedKeys) }
        let out = try JSONSerialization.data(withJSONObject: obj, options: options)
        guard let str = String(data: out, encoding: .utf8) else {
            throw NSError(domain: "JSONDataFormatter", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed encoding formatted JSON."])
        }
        return str + "\n"
    }

    public static func minifyJSON(_ text: String) throws -> String {
        let cleaned = JSONDataValidator.stripJSONCommentsAndTrailingCommas(text, preserveNewlines: true)
        guard let data = cleaned.data(using: .utf8) else {
            throw NSError(domain: "JSONDataFormatter", code: 1, userInfo: [NSLocalizedDescriptionKey: "Input is not valid UTF-8."])
        }
        let obj = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        let out = try JSONSerialization.data(withJSONObject: obj, options: [.withoutEscapingSlashes])
        guard let str = String(data: out, encoding: .utf8) else {
            throw NSError(domain: "JSONDataFormatter", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed encoding minified JSON."])
        }
        return str
    }
}
