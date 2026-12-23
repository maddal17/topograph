import Foundation

public enum DiagramParamsSyncEngine {
    public static let startMarker = "' === Topograph Parameters ==="
    public static let endMarker = "' === End Topograph Parameters ==="
    public static let legacyStartMarker = "' === PlantUML Studio Parameters ==="
    public static let legacyEndMarker = "' === End PlantUML Studio Parameters ==="

    public static func isManagedStartMarker(_ trimmedLine: String) -> Bool {
        trimmedLine == startMarker || trimmedLine == legacyStartMarker
    }

    public static func isManagedEndMarker(_ trimmedLine: String) -> Bool {
        trimmedLine == endMarker || trimmedLine == legacyEndMarker
    }

    private enum StyleContext {
        case root
        case document
        case element
        case arrow
        case sequenceDiagram
        case participant
        case mindmapDiagram
        case mindmapNode
        case other
    }

    public static func parse(from source: String) -> DiagramParameters {
        var params = DiagramParameters()
        let lines = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        var contextStack: [StyleContext] = []

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("'") { continue }

            let lower = trimmed.lowercased()
            let collapsedLower = collapsedWhitespaceLower(trimmed)

            if collapsedLower == "<style>" {
                contextStack = [.root]
                continue
            }
            if collapsedLower == "</style>" {
                contextStack.removeAll()
                continue
            }

            if !contextStack.isEmpty {
                let current = contextStack.last ?? .root
                if trimmed.contains("{") && !trimmed.contains("}") {
                    let header = collapsedLower.replacingOccurrences(of: "{", with: "").trimmingCharacters(in: .whitespaces)
                    let childContext: StyleContext
                    switch (current, header) {
                    case (.root, "document"): childContext = .document
                    case (.root, "element"): childContext = .element
                    case (.root, "arrow"): childContext = .arrow
                    case (.root, "sequencediagram"): childContext = .sequenceDiagram
                    case (.root, "participant"), (.sequenceDiagram, "participant"): childContext = .participant
                    case (.root, "mindmapdiagram"), (.root, "wbsdiagram"): childContext = .mindmapDiagram
                    case (.mindmapDiagram, "node"): childContext = .mindmapNode
                    default: childContext = .other
                    }
                    contextStack.append(childContext)
                    continue
                }
                if trimmed.contains("}") && !trimmed.contains("{") {
                    if contextStack.count > 1 {
                        contextStack.removeLast()
                    }
                    continue
                }
                parseStyleProperty(trimmed, context: current, into: &params)
                continue
            }

            // Top-level directives outside <style>
            if let pair = matchIntPair(trimmed, pattern: #"^scale\s+(\d+)\*(\d+)\b"#) {
                params.targetWidth = pair.0
                params.targetHeight = pair.1
            } else if let width = matchInt(trimmed, pattern: #"^scale\s+(\d+)\s+width\b"#) {
                params.targetWidth = width
            } else if let height = matchInt(trimmed, pattern: #"^scale\s+(\d+)\s+height\b"#) {
                params.targetHeight = height
            } else if let factor = matchDouble(trimmed, pattern: #"^scale\s+(\d+(?:\.\d+)?)\s*$"#) {
                params.scaleFactor = factor
            } else if collapsedLower == "left to right direction" {
                params.direction = .leftToRight
            } else if collapsedLower == "top to bottom direction" {
                params.direction = .topToBottom
            } else if let themeName = matchString(trimmed, pattern: #"^!theme\s+([A-Za-z0-9_-]+)"#) {
                params.theme = themeName
            } else if let hwVal = matchString(trimmed, pattern: #"^!option\s+handwritten\s+(true|false|yes|no)\b"#),
                      let hwBool = parseBool(hwVal) {
                params.handwritten = hwBool
            } else if collapsedLower == "autonumber" {
                params.autonumber = true
            } else if collapsedLower == "hide footbox" {
                params.hideFootbox = true
            } else if collapsedLower == "hide circle" {
                params.hideCircle = true
            } else if collapsedLower == "hide empty members" {
                params.hideEmptyMembers = true
            } else if collapsedLower == "hide empty description" {
                params.hideEmptyDescription = true
            } else if lower.hasPrefix("skinparam ") || lower.hasPrefix("skinparam\t") {
                parseSkinparamLine(trimmed, into: &params)
            }
        }

        return params
    }

    public static func apply(_ params: DiagramParameters, to source: String) -> String {
        let normalized = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let isUMLDiagram = detectIsUMLDiagram(in: normalized)
        let isWBSDiagram = detectIsWBSDiagram(in: normalized)

        var lines = normalized.components(separatedBy: "\n")
        lines = stripManagedBlock(from: lines)
        lines = stripStandaloneManagedDirectives(from: lines)

        guard params.hasAnyCustomValue else {
            return cleanupExcessBlankLines(lines).joined(separator: "\n")
        }

        let blockLines = renderManagedBlock(for: params, isUMLDiagram: isUMLDiagram, isWBSDiagram: isWBSDiagram)
        guard blockLines.count > 2 else {
            return cleanupExcessBlankLines(lines).joined(separator: "\n")
        }

        if let startIdx = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("@start") }) {
            let insertIdx = startIdx + 1
            lines.insert(contentsOf: blockLines, at: insertIdx)
        } else {
            lines = ["@startuml"] + blockLines + lines + ["@enduml"]
        }

        return cleanupExcessBlankLines(lines).joined(separator: "\n")
    }

    public static let overridesStartMarker = "' === Design Code Overrides ==="
    public static let overridesEndMarker = "' === End Design Code Overrides ==="

    /// Applies `' === Topograph Parameters ===` and `' === Design Code Overrides ===` blocks from a
    /// design-code template into a target diagram while preserving traceability comments, `title`, and body.
    public static func applyDesignCode(from templateSource: String, to targetSource: String) -> String {
        let tplLines = templateSource
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        let extractedParams = extractBlock(
            from: tplLines,
            startCheck: { isManagedStartMarker($0) },
            endCheck: { isManagedEndMarker($0) }
        )
        let extractedOverrides = extractBlock(
            from: tplLines,
            startCheck: { $0 == overridesStartMarker },
            endCheck: { $0 == overridesEndMarker }
        )

        var combinedBlock: [String] = []
        if let extractedParams {
            combinedBlock.append(contentsOf: extractedParams)
        }
        if let extractedOverrides {
            combinedBlock.append(contentsOf: extractedOverrides)
        }
        guard !combinedBlock.isEmpty else {
            return targetSource
        }

        let targetNorm = targetSource
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines = targetNorm.components(separatedBy: "\n")
        lines = stripManagedBlock(from: lines)
        if extractedOverrides != nil {
            lines = stripBlock(
                from: lines,
                startCheck: { $0 == overridesStartMarker },
                endCheck: { $0 == overridesEndMarker }
            )
        }
        lines = stripStandaloneManagedDirectives(from: lines)

        if let startIdx = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("@start") }) {
            lines.insert(contentsOf: combinedBlock, at: startIdx + 1)
        } else {
            lines = ["@startuml"] + combinedBlock + lines + ["@enduml"]
        }

        return cleanupExcessBlankLines(lines).joined(separator: "\n")
    }

    private static func extractBlock(
        from lines: [String],
        startCheck: (String) -> Bool,
        endCheck: (String) -> Bool
    ) -> [String]? {
        var capturing = false
        var out: [String] = []
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !capturing && startCheck(trimmed) {
                capturing = true
                out.append(line)
                continue
            }
            if capturing {
                out.append(line)
                if endCheck(trimmed) {
                    return out
                }
            }
        }
        return nil
    }

    private static func stripBlock(
        from lines: [String],
        startCheck: (String) -> Bool,
        endCheck: (String) -> Bool
    ) -> [String] {
        var out: [String] = []
        var skipping = false
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !skipping && startCheck(trimmed) {
                skipping = true
                continue
            }
            if skipping {
                if endCheck(trimmed) {
                    skipping = false
                }
                continue
            }
            out.append(line)
        }
        return out
    }

    public static func normalizeHex(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleaned.hasPrefix("#") {
            cleaned = "#" + cleaned
        }
        let hexPart = String(cleaned.dropFirst())
        if hexPart.count == 3, hexPart.allSatisfy({ $0.isHexDigit }) {
            let expanded = hexPart.map { "\($0)\($0)" }.joined().uppercased()
            return "#\(expanded)"
        }
        if hexPart.count == 6, hexPart.allSatisfy({ $0.isHexDigit }) {
            return "#\(hexPart.uppercased())"
        }
        return nil
    }

    // MARK: - Private Parsing Helpers

    private static func detectIsUMLDiagram(in normalizedSource: String) -> Bool {
        for rawLine in normalizedSource.components(separatedBy: "\n") {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces).lowercased()
            if trimmed.isEmpty || trimmed.hasPrefix("'") { continue }
            if trimmed.hasPrefix("@startmindmap") || trimmed.hasPrefix("@startwbs") || trimmed.hasPrefix("@startgantt") || trimmed.hasPrefix("@startjson") || trimmed.hasPrefix("@startyaml") {
                return false
            }
            if trimmed.hasPrefix("@start") {
                return true
            }
            return true
        }
        return true
    }

    private static func detectIsWBSDiagram(in normalizedSource: String) -> Bool {
        for rawLine in normalizedSource.components(separatedBy: "\n") {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces).lowercased()
            if trimmed.isEmpty || trimmed.hasPrefix("'") { continue }
            return trimmed.hasPrefix("@startwbs")
        }
        return false
    }

    private static func collapsedWhitespaceLower(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").lowercased()
    }

    private static func parseStyleProperty(_ line: String, context: StyleContext, into params: inout DiagramParameters) {
        let parts = line.split(maxSplits: 1, whereSeparator: { $0 == " " || $0 == "\t" })
        guard parts.count == 2 else { return }
        let key = parts[0].lowercased()
        let val = String(parts[1]).trimmingCharacters(in: .whitespaces)

        switch context {
        case .document:
            if key == "backgroundcolor", let hex = normalizeHex(val) {
                params.canvasBackgroundColor = hex
            }
        case .element:
            switch key {
            case "backgroundcolor":
                if let hex = normalizeHex(val) { params.elementBackgroundColor = hex }
            case "linecolor":
                if let hex = normalizeHex(val) { params.elementBorderColor = hex }
            case "linethickness":
                if let v = Double(val) { params.elementBorderThickness = v }
            case "fontcolor":
                if let hex = normalizeHex(val) { params.fontColor = hex }
            case "fontname":
                params.fontName = val.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            case "fontsize":
                if let v = Int(val) { params.fontSize = v }
            case "roundcorner":
                if let v = Int(val) { params.roundCorner = v }
            default:
                break
            }
        case .arrow:
            switch key {
            case "linecolor":
                if let hex = normalizeHex(val) { params.arrowColor = hex }
            case "linethickness":
                if let v = Double(val) { params.arrowThickness = v }
            default:
                break
            }
        case .participant:
            if key == "padding", let v = Int(val) {
                params.participantPadding = v
            }
        case .mindmapNode:
            switch key {
            case "padding":
                if let v = Int(val) { params.mindmapNodePadding = v }
            case "margin":
                if let v = Int(val) { params.mindmapNodeMargin = v }
            default:
                break
            }
        case .root, .sequenceDiagram, .mindmapDiagram, .other:
            break
        }
    }

    private static func parseSkinparamLine(_ line: String, into params: inout DiagramParameters) {
        let pattern = #"^skinparam\s+([A-Za-z0-9_]+)\s+(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              match.numberOfRanges >= 3,
              let keyRange = Range(match.range(at: 1), in: line),
              let valRange = Range(match.range(at: 2), in: line) else {
            return
        }

        let key = String(line[keyRange]).lowercased()
        let val = String(line[valRange]).trimmingCharacters(in: .whitespaces)
        let valLower = val.lowercased()

        switch key {
        case "linetype":
            if valLower == "ortho" { params.lineType = .orthogonal }
            else if valLower == "polyline" { params.lineType = .polyline }
        case "nodesep":
            if let v = Int(val) { params.nodeSpacing = v }
        case "ranksep":
            if let v = Int(val) { params.rankSpacing = v }
        case "padding":
            if let v = Int(val) { params.padding = v }
        case "shadowing":
            if let b = parseBool(val) { params.shadowing = b }
        case "monochrome":
            if let b = parseBool(val) { params.monochrome = b }
        case "handwritten":
            if let b = parseBool(val) { params.handwritten = b }
        case "backgroundcolor":
            if let hex = normalizeHex(val) { params.canvasBackgroundColor = hex }
        case "defaultfontname":
            params.fontName = val.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        case "defaultfontsize":
            if let v = Int(val) { params.fontSize = v }
        case "defaultfontcolor":
            if let hex = normalizeHex(val) { params.fontColor = hex }
        case "roundcorner":
            if let v = Int(val) { params.roundCorner = v }
        case "arrowcolor":
            if let hex = normalizeHex(val) { params.arrowColor = hex }
        case "arrowthickness":
            if let v = Double(val) { params.arrowThickness = v }
        case "sequencemessagealign":
            switch valLower {
            case "left": params.sequenceMessageAlign = .left
            case "center": params.sequenceMessageAlign = .center
            case "right": params.sequenceMessageAlign = .right
            case "direction": params.sequenceMessageAlign = .direction
            default: break
            }
        case "responsemessagebelowarrow":
            if let b = parseBool(val) { params.responseMessageBelowArrow = b }
        case "lifelinestrategy":
            switch valLower {
            case "nosolid": params.lifelineStrategy = .nosolid
            case "solid": params.lifelineStrategy = .solid
            default: break
            }
        case "boxpadding":
            if let v = Int(val) { params.boxPadding = v }
        case "participantpadding":
            if let v = Int(val) { params.participantPadding = v }
        case "classattributeiconsize":
            if let v = Int(val) { params.classAttributeIconSize = v }
        case "packagestyle":
            switch valLower {
            case "rectangle": params.packageStyle = .rectangle
            case "folder": params.packageStyle = .folder
            case "frame": params.packageStyle = .frame
            case "node": params.packageStyle = .node
            case "cloud": params.packageStyle = .cloud
            case "database": params.packageStyle = .database
            default: break
            }
        case "componentstyle":
            switch valLower {
            case "uml2": params.componentStyle = .uml2
            case "uml1": params.componentStyle = .uml1
            case "rectangle": params.componentStyle = .rectangle
            default: break
            }
        case "actorstyle":
            switch valLower {
            case "stickman": params.actorStyle = .stickman
            case "awesome": params.actorStyle = .awesome
            case "hollow": params.actorStyle = .hollow
            default: break
            }
        case "conditionstyle":
            switch valLower {
            case "inside": params.conditionStyle = .inside
            case "diamond": params.conditionStyle = .diamond
            case "insidediamond": params.conditionStyle = .insideDiamond
            default: break
            }
        case "wrapwidth":
            if let v = Int(val) { params.wrapWidth = v }
        default:
            break
        }
    }

    private static func stripManagedBlock(from lines: [String]) -> [String] {
        var result: [String] = []
        var inside = false
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if isManagedStartMarker(trimmed) {
                inside = true
                continue
            }
            if isManagedEndMarker(trimmed) {
                inside = false
                continue
            }
            if !inside {
                result.append(line)
            }
        }
        return result
    }

    private static func stripStandaloneManagedDirectives(from lines: [String]) -> [String] {
        let managedSkinparamKeys: Set<String> = [
            "linetype", "nodesep", "ranksep", "padding",
            "shadowing", "monochrome", "handwritten",
            "backgroundcolor", "defaultfontname", "defaultfontsize",
            "defaultfontcolor", "roundcorner", "arrowcolor", "arrowthickness",
            "sequencemessagealign", "responsemessagebelowarrow", "lifelinestrategy",
            "boxpadding", "participantpadding",
            "classattributeiconsize", "packagestyle",
            "componentstyle", "actorstyle",
            "conditionstyle", "wrapwidth"
        ]

        let managedStandaloneDirectives: Set<String> = [
            "left to right direction",
            "top to bottom direction",
            "autonumber",
            "hide footbox",
            "hide circle",
            "hide empty members",
            "hide empty description"
        ]

        var result: [String] = []
        var insideStyle = false

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let lower = trimmed.lowercased()
            let collapsedLower = collapsedWhitespaceLower(trimmed)

            if collapsedLower == "<style>" {
                // Keep user custom <style> blocks untouched if they aren't inside the managed block
                insideStyle = true
                result.append(line)
                continue
            }
            if collapsedLower == "</style>" {
                insideStyle = false
                result.append(line)
                continue
            }
            if insideStyle {
                result.append(line)
                continue
            }

            if matchIntPair(trimmed, pattern: #"^scale\s+(\d+)\*(\d+)\b"#) != nil
                || matchInt(trimmed, pattern: #"^scale\s+\d+\s+width\b"#) != nil
                || matchInt(trimmed, pattern: #"^scale\s+\d+\s+height\b"#) != nil
                || matchDouble(trimmed, pattern: #"^scale\s+\d+(?:\.\d+)?\s*$"#) != nil
                || managedStandaloneDirectives.contains(collapsedLower)
                || matchString(trimmed, pattern: #"^!theme\s+[A-Za-z0-9_-]+"#) != nil
                || matchString(trimmed, pattern: #"^!option\s+handwritten\s+(true|false|yes|no)\b"#) != nil {
                continue
            }

            if lower.hasPrefix("skinparam ") || lower.hasPrefix("skinparam\t") {
                let parts = lower.split(whereSeparator: { $0 == " " || $0 == "\t" })
                if parts.count >= 2, managedSkinparamKeys.contains(String(parts[1])) {
                    continue
                }
            }

            result.append(line)
        }
        return result
    }

    private static func renderManagedBlock(for params: DiagramParameters, isUMLDiagram: Bool, isWBSDiagram: Bool) -> [String] {
        var out: [String] = [startMarker]

        if let theme = params.theme, !theme.isEmpty {
            out.append("!theme \(theme)")
        }

        if let w = params.targetWidth, let h = params.targetHeight {
            out.append("scale \(w)*\(h)")
        } else if let w = params.targetWidth {
            out.append("scale \(w) width")
        } else if let h = params.targetHeight {
            out.append("scale \(h) height")
        } else if let factor = params.scaleFactor {
            out.append(String(format: "scale %.2f", factor))
        }

        if isUMLDiagram {
            switch params.direction {
            case .defaultDirection: break
            case .leftToRight: out.append("left to right direction")
            case .topToBottom: out.append("top to bottom direction")
            }
        }

        switch params.lineType {
        case .curvedDefault: break
        case .orthogonal: out.append("skinparam linetype ortho")
        case .polyline: out.append("skinparam linetype polyline")
        }

        if let nodesep = params.nodeSpacing { out.append("skinparam nodesep \(nodesep)") }
        if let ranksep = params.rankSpacing { out.append("skinparam ranksep \(ranksep)") }
        if let padding = params.padding { out.append("skinparam padding \(padding)") }

        if let shadowing = params.shadowing { out.append("skinparam shadowing \(shadowing ? "true" : "false")") }
        if let monochrome = params.monochrome { out.append("skinparam monochrome \(monochrome ? "true" : "false")") }
        if let handwritten = params.handwritten { out.append("!option handwritten \(handwritten ? "true" : "false")") }

        // Diagram-Specific UML directives & skinparams
        if isUMLDiagram {
            if params.autonumber { out.append("autonumber") }
            if params.hideFootbox { out.append("hide footbox") }
            if params.hideCircle { out.append("hide circle") }
            if params.hideEmptyMembers { out.append("hide empty members") }
            if params.hideEmptyDescription { out.append("hide empty description") }
        }

        switch params.sequenceMessageAlign {
        case .defaultAlign: break
        case .left: out.append("skinparam sequenceMessageAlign left")
        case .center: out.append("skinparam sequenceMessageAlign center")
        case .right: out.append("skinparam sequenceMessageAlign right")
        case .direction: out.append("skinparam sequenceMessageAlign direction")
        }
        if let responseBelow = params.responseMessageBelowArrow {
            out.append("skinparam responseMessageBelowArrow \(responseBelow ? "true" : "false")")
        }
        switch params.lifelineStrategy {
        case .defaultStrategy: break
        case .nosolid: out.append("skinparam lifelineStrategy nosolid")
        case .solid: out.append("skinparam lifelineStrategy solid")
        }
        if let boxPadding = params.boxPadding { out.append("skinparam BoxPadding \(boxPadding)") }

        if let iconSize = params.classAttributeIconSize {
            out.append("skinparam classAttributeIconSize \(iconSize)")
        }
        switch params.packageStyle {
        case .defaultStyle: break
        case .rectangle: out.append("skinparam packageStyle rectangle")
        case .folder: out.append("skinparam packageStyle folder")
        case .frame: out.append("skinparam packageStyle frame")
        case .node: out.append("skinparam packageStyle node")
        case .cloud: out.append("skinparam packageStyle cloud")
        case .database: out.append("skinparam packageStyle database")
        }

        switch params.componentStyle {
        case .defaultStyle: break
        case .uml2: out.append("skinparam componentStyle uml2")
        case .uml1: out.append("skinparam componentStyle uml1")
        case .rectangle: out.append("skinparam componentStyle rectangle")
        }
        switch params.actorStyle {
        case .defaultStyle: break
        case .stickman: out.append("skinparam actorStyle stickman")
        case .awesome: out.append("skinparam actorStyle awesome")
        case .hollow: out.append("skinparam actorStyle hollow")
        }

        switch params.conditionStyle {
        case .defaultStyle: break
        case .inside: out.append("skinparam ConditionStyle inside")
        case .diamond: out.append("skinparam ConditionStyle diamond")
        case .insideDiamond: out.append("skinparam ConditionStyle InsideDiamond")
        }

        if let wrapWidth = params.wrapWidth {
            out.append("skinparam wrapWidth \(wrapWidth)")
        }

        var documentStyle: [String] = []
        if let bg = normalizeHex(params.canvasBackgroundColor) {
            documentStyle.append("    BackgroundColor \(bg)")
        }

        var elementStyle: [String] = []
        if let elBg = normalizeHex(params.elementBackgroundColor) {
            elementStyle.append("    BackgroundColor \(elBg)")
        }
        if let elBorder = normalizeHex(params.elementBorderColor) {
            elementStyle.append("    LineColor \(elBorder)")
        }
        if let thickness = params.elementBorderThickness {
            elementStyle.append(String(format: "    LineThickness %.1f", thickness))
        }
        if let fontColor = normalizeHex(params.fontColor) {
            elementStyle.append("    FontColor \(fontColor)")
        }
        if let fontName = params.fontName, !fontName.isEmpty {
            elementStyle.append("    FontName \(fontName)")
        }
        if let fontSize = params.fontSize {
            elementStyle.append("    FontSize \(fontSize)")
        }
        if let corner = params.roundCorner {
            elementStyle.append("    RoundCorner \(corner)")
        }

        var arrowStyle: [String] = []
        if let arrowColor = normalizeHex(params.arrowColor) {
            arrowStyle.append("    LineColor \(arrowColor)")
        }
        if let arrowThickness = params.arrowThickness {
            arrowStyle.append(String(format: "    LineThickness %.1f", arrowThickness))
        }

        var participantStyle: [String] = []
        if let participantPadding = params.participantPadding {
            participantStyle.append("    Padding \(participantPadding)")
        }

        var mindmapNodeStyle: [String] = []
        if let mmPad = params.mindmapNodePadding {
            mindmapNodeStyle.append("      Padding \(mmPad)")
        }
        if let mmMargin = params.mindmapNodeMargin {
            mindmapNodeStyle.append("      Margin \(mmMargin)")
        }

        if !documentStyle.isEmpty || !elementStyle.isEmpty || !arrowStyle.isEmpty || !participantStyle.isEmpty || !mindmapNodeStyle.isEmpty {
            out.append("<style>")
            if !documentStyle.isEmpty {
                out.append("  document {")
                out.append(contentsOf: documentStyle)
                out.append("  }")
            }
            if !elementStyle.isEmpty {
                out.append("  element {")
                out.append(contentsOf: elementStyle)
                out.append("  }")
            }
            if !arrowStyle.isEmpty {
                out.append("  arrow {")
                out.append(contentsOf: arrowStyle)
                out.append("  }")
            }
            if !participantStyle.isEmpty {
                out.append("  participant {")
                out.append(contentsOf: participantStyle)
                out.append("  }")
            }
            if !mindmapNodeStyle.isEmpty {
                out.append(isWBSDiagram ? "  wbsDiagram {" : "  mindmapDiagram {")
                out.append("    node {")
                out.append(contentsOf: mindmapNodeStyle)
                out.append("    }")
                out.append("  }")
            }
            out.append("</style>")
        }

        out.append(endMarker)
        return out
    }

    private static func cleanupExcessBlankLines(_ lines: [String]) -> [String] {
        var result: [String] = []
        var prevBlank = false
        for line in lines {
            let isBlank = line.trimmingCharacters(in: .whitespaces).isEmpty
            if isBlank && prevBlank {
                continue
            }
            result.append(line)
            prevBlank = isBlank
        }
        return result
    }

    private static func parseBool(_ s: String) -> Bool? {
        switch s.lowercased() {
        case "true", "yes": return true
        case "false", "no": return false
        default: return nil
        }
    }

    private static func matchIntPair(_ line: String, pattern: String) -> (Int, Int)? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              match.numberOfRanges >= 3,
              let r1 = Range(match.range(at: 1), in: line),
              let r2 = Range(match.range(at: 2), in: line),
              let first = Int(line[r1]),
              let second = Int(line[r2]) else {
            return nil
        }
        return (first, second)
    }

    private static func matchInt(_ line: String, pattern: String) -> Int? {
        guard let str = matchString(line, pattern: pattern) else { return nil }
        return Int(str)
    }

    private static func matchDouble(_ line: String, pattern: String) -> Double? {
        guard let str = matchString(line, pattern: pattern) else { return nil }
        return Double(str)
    }

    private static func matchString(_ line: String, pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              match.numberOfRanges >= 2,
              let range = Range(match.range(at: 1), in: line) else {
            return nil
        }
        return String(line[range])
    }
}
