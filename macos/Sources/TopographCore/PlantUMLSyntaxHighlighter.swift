import Foundation

public enum PlantUMLTokenKind: Sendable, Equatable {
    case directive
    case preprocessor
    case typeKeyword
    case keyword
    case skinparam
    case arrow
    case string
    case comment
    case colorHex
}

public struct HighlightToken: Sendable, Equatable {
    public let range: NSRange
    public let kind: PlantUMLTokenKind

    public init(range: NSRange, kind: PlantUMLTokenKind) {
        self.range = range
        self.kind = kind
    }
}

public enum PlantUMLSyntaxHighlighter {
    private static let blockCommentRegex = try! NSRegularExpression(pattern: #"/\'[\s\S]*?\'/"#, options: [])
    private static let singleLineCommentRegex = try! NSRegularExpression(pattern: #"(?m)^\s*'.*$"#, options: [])
    private static let stringRegex = try! NSRegularExpression(pattern: #""[^"\n]*""#, options: [])
    private static let directiveRegex = try! NSRegularExpression(pattern: #"@(?:start|end)[A-Za-z0-9_]+"#, options: [.caseInsensitive])
    private static let preprocessorRegex = try! NSRegularExpression(pattern: #"(?m)^\s*![A-Za-z_][A-Za-z0-9_]*|</?style>"#, options: [.caseInsensitive])
    private static let colorHexRegex = try! NSRegularExpression(pattern: #"#[0-9A-Fa-f]{6}\b|#[0-9A-Fa-f]{3}\b"#, options: [])
    private static let arrowRegex = try! NSRegularExpression(pattern: #"<\|--|--\|>|\*--|o--|o\.\.|\*\.\.|<\.\.|\.\.>|<-->|<->|-->|<--|->|<-|--|\.\."#, options: [])
    private static let typeKeywordRegex = try! NSRegularExpression(
        pattern: #"\b(?:actor|participant|boundary|control|entity|database|collections|queue|class|interface|abstract|enum|annotation|struct|package|namespace|node|cloud|component|artifact|folder|frame|rectangle|card|storage|usecase|state|object|map)\b"#,
        options: [.caseInsensitive]
    )
    private static let controlKeywordRegex = try! NSRegularExpression(
        pattern: #"\b(?:scale|title|caption|header|footer|legend|note|as|over|left|right|top|bottom|of|on|activate|deactivate|destroy|create|return|autonumber|newpage|box|group|alt|else|opt|loop|par|break|critical|ref|end|hide|show|remove|together|direction|to|if|then|endif|fork|again|while|endwhile|repeat|start|stop|detach|width|height)\b"#,
        options: [.caseInsensitive]
    )
    private static let skinparamRegex = try! NSRegularExpression(pattern: #"\bskinparam\b"#, options: [.caseInsensitive])

    public static func tokenize(_ text: String) -> [HighlightToken] {
        let nsText = text as NSString
        let fullLength = nsText.length
        guard fullLength > 0 else { return [] }

        let fullRange = NSRange(location: 0, length: fullLength)
        var occupied = IndexSet()
        var tokens: [HighlightToken] = []

        func claimMatches(_ regex: NSRegularExpression, kind: PlantUMLTokenKind, allowOverlapWithOccupied: Bool = false) {
            let matches = regex.matches(in: text, range: fullRange)
            for m in matches {
                let r = m.range
                guard r.location != NSNotFound, r.length > 0 else { continue }
                if !allowOverlapWithOccupied {
                    let rangeSet = IndexSet(integersIn: r.location..<(r.location + r.length))
                    if !occupied.intersection(rangeSet).isEmpty {
                        continue
                    }
                    occupied.formUnion(rangeSet)
                }
                tokens.append(HighlightToken(range: r, kind: kind))
            }
        }

        // Priority order: block comments, line comments, strings, directives, preprocessor, hex colors, arrows, keywords.
        claimMatches(blockCommentRegex, kind: .comment)
        claimMatches(singleLineCommentRegex, kind: .comment)
        claimMatches(stringRegex, kind: .string)
        claimMatches(directiveRegex, kind: .directive)
        claimMatches(preprocessorRegex, kind: .preprocessor)
        claimMatches(colorHexRegex, kind: .colorHex)
        claimMatches(arrowRegex, kind: .arrow)
        claimMatches(skinparamRegex, kind: .skinparam)
        claimMatches(typeKeywordRegex, kind: .typeKeyword)
        claimMatches(controlKeywordRegex, kind: .keyword)

        return tokens
    }
}
