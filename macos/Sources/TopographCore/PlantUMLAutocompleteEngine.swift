import Foundation

public enum CompletionCategory: String, Sendable, Equatable {
    case directive
    case theme
    case skinparam
    case keyword
    case symbol
    case snippet
}

public struct CompletionItem: Sendable, Equatable, Identifiable {
    public let id: String
    public let label: String
    public let insertText: String
    public let category: CompletionCategory
    public let detail: String

    public init(
        id: String? = nil,
        label: String,
        insertText: String,
        category: CompletionCategory,
        detail: String
    ) {
        self.id = id ?? "\(category.rawValue):\(label)"
        self.label = label
        self.insertText = insertText
        self.category = category
        self.detail = detail
    }
}

public enum PlantUMLAutocompleteEngine {
    private static let skinparamNames: [(String, String)] = [
        ("backgroundColor", "Diagram canvas background (#hex)"),
        ("defaultFontName", "Default font family name"),
        ("defaultFontSize", "Default font size (pt)"),
        ("defaultFontColor", "Default font color (#hex)"),
        ("roundCorner", "Corner radius in pixels"),
        ("shadowing", "Drop shadows (true | false)"),
        ("linetype", "Edge routing (ortho | polyline)"),
        ("nodesep", "Horizontal spacing between nodes"),
        ("ranksep", "Vertical spacing between ranks"),
        ("padding", "Inner node padding in pixels"),
        ("ArrowColor", "Connector arrow stroke color"),
        ("ArrowThickness", "Connector stroke width"),
        ("monochrome", "Monochrome grayscale rendering (true | false)"),
        ("PackageStyle", "Package shape (rectangle | folder | frame | cloud | database)"),
        ("dpi", "Rasterization DPI (e.g. 192, 288)"),
        ("maxMessageSize", "Wrap sequence labels after N pixels"),
        ("ParticipantBackgroundColor", "Sequence participant fill"),
        ("ParticipantBorderColor", "Sequence participant border"),
        ("SequenceBoxBorderColor", "Sequence box frame border"),
        ("SequenceLifeLineBorderColor", "Sequence lifeline stroke"),
        ("ClassBackgroundColor", "Class box fill color"),
        ("ClassBorderColor", "Class box border color"),
        ("ComponentBackgroundColor", "Component fill color"),
        ("ComponentBorderColor", "Component border color"),
        ("NoteBackgroundColor", "Note box fill color"),
        ("NoteBorderColor", "Note box border color"),
        ("StateBackgroundColor", "State node fill color"),
        ("ActivityBackgroundColor", "Activity node fill color")
    ]

    private static let startEndDirectives: [(String, String)] = [
        ("@startuml", "Start UML / Sequence / Class / Component diagram"),
        ("@enduml", "End UML diagram block"),
        ("@startmindmap", "Start MindMap diagram"),
        ("@endmindmap", "End MindMap diagram"),
        ("@startwbs", "Start Work Breakdown Structure"),
        ("@endwbs", "End Work Breakdown Structure"),
        ("@startjson", "Start JSON structure diagram"),
        ("@endjson", "End JSON diagram"),
        ("@startgantt", "Start Gantt timeline"),
        ("@endgantt", "End Gantt timeline")
    ]

    private static let preprocessorDirectives: [(String, String)] = [
        ("!theme ", "Apply a built-in PlantUML theme"),
        ("!option handwritten true", "Enable sketchy hand-drawn rendering"),
        ("!option handwritten false", "Disable sketchy hand-drawn rendering"),
        ("!pragma layout smetana", "Use built-in Java layout engine"),
        ("!include ", "Include external .puml / .iuml file"),
        ("!define ", "Define preprocessor constant or macro")
    ]

    private static let standardKeywords: [(String, String)] = [
        ("participant", "Sequence diagram participant"),
        ("actor", "Stick-figure actor"),
        ("boundary", "Boundary / interface actor"),
        ("control", "Control service / handler"),
        ("entity", "Domain entity"),
        ("database", "Database / persistence store"),
        ("collections", "Collection / multi-instance node"),
        ("queue", "Message queue / Kafka topic"),
        ("class", "Class definition"),
        ("interface", "Interface definition"),
        ("abstract", "Abstract class"),
        ("enum", "Enumeration type"),
        ("component", "Architecture component"),
        ("package", "Logical grouping package"),
        ("node", "Deployment / runtime node"),
        ("cloud", "Cloud boundary / external service"),
        ("rectangle", "Generic container / box"),
        ("state", "State machine state"),
        ("object", "Object instance"),
        ("skinparam", "Set diagram styling parameter"),
        ("scale", "Set width, height, or scale factor"),
        ("title", "Set diagram title"),
        ("caption", "Set bottom caption"),
        ("header", "Set page header"),
        ("footer", "Set page footer"),
        ("legend", "Add diagram legend"),
        ("note", "Attach annotation note"),
        ("activate", "Activate sequence lifeline"),
        ("deactivate", "Deactivate sequence lifeline"),
        ("autonumber", "Auto-number sequence messages"),
        ("left to right direction", "Horizontal flow layout"),
        ("top to bottom direction", "Vertical flow layout"),
        ("alt", "Conditional branch block"),
        ("else", "Alternative branch"),
        ("opt", "Optional fragment"),
        ("loop", "Loop fragment"),
        ("group", "Named sequence group"),
        ("box", "Group participants in box"),
        ("hide", "Hide members, footbox, or stereotypes"),
        ("show", "Show hidden elements")
    ]

    private static let snippets: [(String, String, String)] = [
        ("participant \"Name\" as Alias", "participant \"Service Name\" as Svc", "Participant with display label & alias"),
        ("class Name { ... }", "class ClassName {\n  +id: UUID\n  +execute(): void\n}", "Class block with fields & methods"),
        ("alt / else / end", "alt condition\n  \nelse fallback\n  \nend", "Sequence conditional block"),
        ("note right of", "note right of ", "Inline note attached to participant/node"),
        ("package \"Name\" { ... }", "package \"Layer Name\" {\n  \n}", "Component / Class package container")
    ]

    private static let aliasRegex = try! NSRegularExpression(pattern: #"\bas\s+([A-Za-z_][A-Za-z0-9_]*)"#, options: [.caseInsensitive])
    private static let declRegex = try! NSRegularExpression(
        pattern: #"(?m)^\s*(?:actor|participant|boundary|control|entity|database|collections|queue|class|interface|abstract|enum|component|node|cloud|state|object|rectangle)\s+"?([A-Za-z_][A-Za-z0-9_]*)"?"#,
        options: [.caseInsensitive]
    )

    public static func complete(
        in text: String,
        cursorUTF16Offset: Int,
        forceTrigger: Bool = false
    ) -> (replacementRange: NSRange, items: [CompletionItem]) {
        let nsText = text as NSString
        let clampedOffset = max(0, min(cursorUTF16Offset, nsText.length))

        let lineRange = nsText.lineRange(for: NSRange(location: clampedOffset, length: 0))
        let linePrefixLength = clampedOffset - lineRange.location
        let lineUpToCursor = nsText.substring(with: NSRange(location: lineRange.location, length: linePrefixLength))
        let trimmedLine = lineUpToCursor.trimmingCharacters(in: .whitespaces)

        // Suppress inside single-line comments
        if trimmedLine.hasPrefix("'") {
            return (NSRange(location: clampedOffset, length: 0), [])
        }

        // Tokenize trailing word including @, !, #
        let tokenRange = trailingTokenRange(in: lineUpToCursor, lineStartOffset: lineRange.location)
        let prefix = nsText.substring(with: tokenRange)
        let lowerLine = trimmedLine.lowercased()

        // 1. After `!theme `
        if lowerLine.hasPrefix("!theme ") {
            let afterTheme = String(trimmedLine.dropFirst("!theme ".count)).trimmingCharacters(in: .whitespaces)
            let themeTokenRange: NSRange
            if afterTheme.isEmpty && lineUpToCursor.hasSuffix(" ") {
                themeTokenRange = NSRange(location: clampedOffset, length: 0)
            } else {
                themeTokenRange = tokenRange
            }
            let candidates = PlantUMLCatalog.availableThemes.map {
                CompletionItem(label: $0, insertText: $0, category: .theme, detail: "Built-in PlantUML theme")
            }
            return (themeTokenRange, filterAndRank(candidates, prefix: afterTheme))
        }

        // 2. After `skinparam <Param> `
        if let skinparamValueMatch = matchSkinparamValueContext(trimmedLine) {
            let valuePrefix = skinparamValueMatch.valuePrefix
            let replaceRange = valuePrefix.isEmpty
                ? NSRange(location: clampedOffset, length: 0)
                : tokenRange
            let values = valueSuggestions(forSkinparam: skinparamValueMatch.name)
            if !values.isEmpty {
                return (replaceRange, filterAndRank(values, prefix: valuePrefix))
            }
        }

        // 3. After `skinparam `
        if lowerLine == "skinparam" || lowerLine.hasPrefix("skinparam ") {
            let afterSkinparam = String(trimmedLine.dropFirst("skinparam".count)).trimmingCharacters(in: .whitespaces)
            let replaceRange = afterSkinparam.isEmpty && lineUpToCursor.hasSuffix(" ")
                ? NSRange(location: clampedOffset, length: 0)
                : tokenRange
            let items = skinparamNames.map {
                CompletionItem(label: $0.0, insertText: "\($0.0) ", category: .skinparam, detail: $0.1)
            }
            return (replaceRange, filterAndRank(items, prefix: afterSkinparam))
        }

        // 4. Directives (@start... / !theme...)
        if prefix.hasPrefix("@") {
            let items = startEndDirectives.map {
                CompletionItem(label: $0.0, insertText: $0.0, category: .directive, detail: $0.1)
            }
            return (tokenRange, filterAndRank(items, prefix: prefix))
        }

        if prefix.hasPrefix("!") {
            let items = preprocessorDirectives.map {
                CompletionItem(label: $0.0.trimmingCharacters(in: .whitespaces), insertText: $0.0, category: .directive, detail: $0.1)
            }
            return (tokenRange, filterAndRank(items, prefix: prefix))
        }

        if !forceTrigger && prefix.count < 2 {
            return (NSRange(location: clampedOffset, length: 0), [])
        }

        // 5. General context: declared document symbols + keywords + snippets
        var pool: [CompletionItem] = []

        for sym in extractDocumentSymbols(from: text) {
            if sym != prefix {
                pool.append(CompletionItem(label: sym, insertText: sym, category: .symbol, detail: "Declared in diagram"))
            }
        }

        for kw in standardKeywords {
            pool.append(CompletionItem(label: kw.0, insertText: kw.0, category: .keyword, detail: kw.1))
        }

        for snip in snippets {
            pool.append(CompletionItem(label: snip.0, insertText: snip.1, category: .snippet, detail: snip.2))
        }

        let ranked = filterAndRank(pool, prefix: prefix)
        return (tokenRange, Array(ranked.prefix(20)))
    }

    public static func extractDocumentSymbols(from text: String) -> [String] {
        let fullRange = NSRange(location: 0, length: (text as NSString).length)
        var seen = Set<String>()
        var ordered: [String] = []

        func collect(_ regex: NSRegularExpression) {
            for match in regex.matches(in: text, range: fullRange) {
                guard match.numberOfRanges >= 2 else { continue }
                let r = match.range(at: 1)
                if r.location != NSNotFound, let swiftRange = Range(r, in: text) {
                    let sym = String(text[swiftRange])
                    if !seen.contains(sym) {
                        seen.insert(sym)
                        ordered.append(sym)
                    }
                }
            }
        }

        collect(aliasRegex)
        collect(declRegex)
        return ordered
    }

    // MARK: - Helpers

    private static func trailingTokenRange(in lineUpToCursor: String, lineStartOffset: Int) -> NSRange {
        let nsLine = lineUpToCursor as NSString
        let len = nsLine.length
        var start = len
        while start > 0 {
            let ch = nsLine.character(at: start - 1)
            guard let scalar = UnicodeScalar(ch) else { break }
            let isTokenChar = CharacterSet.alphanumerics.contains(scalar)
                || scalar == "_" || scalar == "-" || scalar == "@" || scalar == "!" || scalar == "#"
            if !isTokenChar { break }
            start -= 1
        }
        return NSRange(location: lineStartOffset + start, length: len - start)
    }

    private static func matchSkinparamValueContext(_ trimmedLine: String) -> (name: String, valuePrefix: String)? {
        let parts = trimmedLine.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 3, parts[0].lowercased() == "skinparam" else { return nil }
        let name = parts[1]
        let valuePrefix = parts[2...].joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return (name, valuePrefix)
    }

    private static func valueSuggestions(forSkinparam name: String) -> [CompletionItem] {
        let lower = name.lowercased()
        if lower == "linetype" {
            return [
                CompletionItem(label: "ortho", insertText: "ortho", category: .keyword, detail: "Orthogonal right-angle edges"),
                CompletionItem(label: "polyline", insertText: "polyline", category: .keyword, detail: "Straight polyline edges")
            ]
        }
        if lower == "shadowing" || lower == "monochrome" {
            return [
                CompletionItem(label: "true", insertText: "true", category: .keyword, detail: "Enable \(name)"),
                CompletionItem(label: "false", insertText: "false", category: .keyword, detail: "Disable \(name)")
            ]
        }
        if lower == "packagestyle" {
            return ["rectangle", "folder", "frame", "cloud", "database", "node"].map {
                CompletionItem(label: $0, insertText: $0, category: .keyword, detail: "Package border style")
            }
        }
        if lower.contains("color") {
            return [
                ("#FFFFFF", "Pure White"),
                ("#F8FAFC", "Slate 50"),
                ("#EFF6FF", "Blue 50"),
                ("#DBEAFE", "Blue 100"),
                ("#2563EB", "Blue 600"),
                ("#0F172A", "Slate 900"),
                ("#1E293B", "Slate 800"),
                ("#10B981", "Emerald 500"),
                ("#F59E0B", "Amber 500")
            ].map {
                CompletionItem(label: "\($0.0) (\($0.1))", insertText: $0.0, category: .keyword, detail: "Hex color preset")
            }
        }
        return []
    }

    private static func filterAndRank(_ items: [CompletionItem], prefix: String) -> [CompletionItem] {
        let cleanPrefix = prefix.trimmingCharacters(in: .whitespaces).lowercased()
        if cleanPrefix.isEmpty {
            return items
        }

        let prefixMatches = items.filter { $0.label.lowercased().hasPrefix(cleanPrefix) }
        let substringMatches = items.filter {
            !$0.label.lowercased().hasPrefix(cleanPrefix) && $0.label.lowercased().contains(cleanPrefix)
        }
        return prefixMatches + substringMatches
    }
}
