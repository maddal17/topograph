import Foundation

/// Format detection and structural validation for Swagger / OpenAPI specifications.
public enum SwaggerValidator {
    private static let jsonSpecRegex = try! NSRegularExpression(
        pattern: #""(?:openapi|swagger)"\s*:\s*""#,
        options: [.caseInsensitive]
    )
    private static let yamlSpecRegex = try! NSRegularExpression(
        pattern: #"(?m)^(?:openapi|swagger)\s*:"#,
        options: [.caseInsensitive]
    )
    private static let nsDebugLineRegex = try! NSRegularExpression(
        pattern: #"line\s+(\d+)"#,
        options: [.caseInsensitive]
    )
    private static let nsDebugCharRegex = try! NSRegularExpression(
        pattern: #"character\s+(\d+)"#,
        options: [.caseInsensitive]
    )

    /// Quickly inspects content prefix to decide whether a JSON or YAML file is a Swagger/OpenAPI spec.
    public static func isSwaggerContent(_ content: String) -> Bool {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        let sample = String(trimmed.prefix(8192))
        let range = NSRange(location: 0, length: (sample as NSString).length)
        if trimmed.hasPrefix("{") {
            return jsonSpecRegex.firstMatch(in: sample, range: range) != nil
        }
        return yamlSpecRegex.firstMatch(in: sample, range: range) != nil
    }

    /// Validates Swagger/OpenAPI JSON or YAML structure and returns a line-numbered syntax error if invalid.
    public static func validate(_ content: String) -> DiagramSyntaxError? {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return DiagramSyntaxError(line: 1, message: "Swagger/OpenAPI document is empty.")
        }

        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            guard let data = content.data(using: .utf8) else {
                return DiagramSyntaxError(line: 1, message: "Document is not valid UTF-8 JSON.")
            }
            do {
                let obj = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
                guard let dict = obj as? [String: Any],
                      dict["openapi"] != nil || dict["swagger"] != nil else {
                    return DiagramSyntaxError(
                        line: 1,
                        message: "JSON document is missing top-level \"openapi\" or \"swagger\" field."
                    )
                }
                return nil
            } catch {
                let nsErr = error as NSError
                let debugDesc = (nsErr.userInfo["NSDebugDescription"] as? String) ?? error.localizedDescription
                let line = extractErrorLine(from: debugDesc, in: content)
                let cleaned = debugDesc
                    .replacingOccurrences(of: " around character ", with: " near character ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return DiagramSyntaxError(
                    line: line,
                    message: cleaned.isEmpty ? "Malformed JSON specification." : cleaned
                )
            }
        }

        let range = NSRange(location: 0, length: (content as NSString).length)
        if yamlSpecRegex.firstMatch(in: content, range: range) == nil {
            return DiagramSyntaxError(
                line: 1,
                message: "YAML document is missing top-level \"openapi:\" or \"swagger:\" field."
            )
        }
        return nil
    }

    private static func extractErrorLine(from debugDescription: String, in content: String) -> Int {
        let nsDesc = debugDescription as NSString
        let fullRange = NSRange(location: 0, length: nsDesc.length)

        if let match = nsDebugLineRegex.firstMatch(in: debugDescription, range: fullRange),
           match.numberOfRanges > 1,
           let lineNum = Int(nsDesc.substring(with: match.range(at: 1))) {
            return max(1, lineNum)
        }

        if let match = nsDebugCharRegex.firstMatch(in: debugDescription, range: fullRange),
           match.numberOfRanges > 1,
           let charOffset = Int(nsDesc.substring(with: match.range(at: 1))) {
            let prefix = String(content.prefix(max(0, charOffset)))
            return max(1, prefix.components(separatedBy: .newlines).count)
        }

        return 1
    }
}

private enum RegexTokenCollector {
    static func collect(
        in text: String,
        rules: [(regex: NSRegularExpression, kind: PlantUMLTokenKind)]
    ) -> [HighlightToken] {
        let nsText = text as NSString
        let fullLength = nsText.length
        guard fullLength > 0 else { return [] }

        let fullRange = NSRange(location: 0, length: fullLength)
        var occupied = IndexSet()
        var tokens: [HighlightToken] = []

        for rule in rules {
            let matches = rule.regex.matches(in: text, range: fullRange)
            for m in matches {
                let r = m.range
                guard r.location != NSNotFound, r.length > 0 else { continue }
                let rangeSet = IndexSet(integersIn: r.location..<(r.location + r.length))
                if !occupied.intersection(rangeSet).isEmpty {
                    continue
                }
                occupied.formUnion(rangeSet)
                tokens.append(HighlightToken(range: r, kind: rule.kind))
            }
        }

        return tokens
    }
}

/// Lightweight regex tokenizer for Markdown source editing.
public enum MarkdownSyntaxHighlighter {
    private static let fencedCodeRegex = try! NSRegularExpression(pattern: #"```[\s\S]*?```"#, options: [])
    private static let inlineCodeRegex = try! NSRegularExpression(pattern: #"`[^`\n]+`"#, options: [])
    private static let headingRegex = try! NSRegularExpression(pattern: #"(?m)^#{1,6}\s+.*$"#, options: [])
    private static let linkRegex = try! NSRegularExpression(pattern: #"!?\[[^\]]*\]\([^\)\n]+\)"#, options: [])
    private static let blockquoteRegex = try! NSRegularExpression(pattern: #"(?m)^\s*>.*$"#, options: [])
    private static let emphasisRegex = try! NSRegularExpression(pattern: #"\*\*[^*\n]+\*\*|__[^_\n]+__|\*[^*\n]+\*"#, options: [])

    public static func tokenize(_ text: String) -> [HighlightToken] {
        RegexTokenCollector.collect(in: text, rules: [
            (fencedCodeRegex, .preprocessor),
            (inlineCodeRegex, .skinparam),
            (headingRegex, .directive),
            (linkRegex, .string),
            (blockquoteRegex, .comment),
            (emphasisRegex, .keyword)
        ])
    }
}

/// Lightweight regex tokenizer for JSON / Swagger OpenAPI source editing.
public enum JSONSyntaxHighlighter {
    private static let keyRegex = try! NSRegularExpression(pattern: #""(?:\\.|[^"\\\n])*"(?=\s*:)"#, options: [])
    private static let stringRegex = try! NSRegularExpression(pattern: #""(?:\\.|[^"\\\n])*""#, options: [])
    private static let boolNullRegex = try! NSRegularExpression(pattern: #"\b(?:true|false|null)\b"#, options: [])
    private static let numberRegex = try! NSRegularExpression(pattern: #"-?\b\d+(?:\.\d+)?(?:[eE][+-]?\d+)?\b"#, options: [])

    public static func tokenize(_ text: String) -> [HighlightToken] {
        RegexTokenCollector.collect(in: text, rules: [
            (keyRegex, .typeKeyword),
            (stringRegex, .string),
            (boolNullRegex, .keyword),
            (numberRegex, .colorHex)
        ])
    }
}
