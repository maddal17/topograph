import Foundation

public enum DiagramParamsSyncEngine {
    public static let startMarker = "' === PlantUML Studio Parameters ==="
    public static let endMarker = "' === End PlantUML Studio Parameters ==="

    private enum StyleContext {
        case none
        case root
        case document
        case element
        case arrow
        case other
    }

    public static func parse(from source: String) -> DiagramParameters {
        var params = DiagramParameters()
        let lines = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        var styleContext: StyleContext = .none
        var styleBraceDepth = 0

        for rawLine in lines {
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("'") { continue }

            let lower = trimmed.lowercased()

            if lower == "<style>" {
                styleContext = .root
                styleBraceDepth = 0
                continue
            }
            if lower == "</style>" {
                styleContext = .none
                styleBraceDepth = 0
                continue
            }

            if styleContext != .none {
                if styleBraceDepth == 0 {
                    if lower.hasPrefix("document") && lower.contains("{") {
                        styleContext = .document
                        styleBraceDepth = 1
                        continue
                    } else if lower.hasPrefix("element") && lower.contains("{") {
                        styleContext = .element
                        styleBraceDepth = 1
                        continue
                    } else if lower.hasPrefix("arrow") && lower.contains("{") {
                        styleContext = .arrow
                        styleBraceDepth = 1
                        continue
                    } else if lower.contains("{") {
                        styleContext = .other
                        styleBraceDepth = 1
                        continue
                    }
                } else {
                    if trimmed.contains("}") {
                        styleBraceDepth = max(0, styleBraceDepth - 1)
                        if styleBraceDepth == 0 {
                            styleContext = .root
                        }
                        continue
                    }
                    if trimmed.contains("{") {
                        styleBraceDepth += 1
                        continue
                    }

                    parseStyleProperty(trimmed, context: styleContext, into: &params)
                }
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
            } else if lower == "left to right direction" {
                params.direction = .leftToRight
            } else if lower == "top to bottom direction" {
                params.direction = .topToBottom
            } else if let themeName = matchString(trimmed, pattern: #"^!theme\s+([A-Za-z0-9_-]+)"#) {
                params.theme = themeName
            } else if lower.hasPrefix("skinparam ") {
                parseSkinparamLine(trimmed, into: &params)
            }
        }

        return params
    }

    public static func apply(_ params: DiagramParameters, to source: String) -> String {
        let normalized = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        var lines = normalized.components(separatedBy: "\n")
        lines = stripManagedBlock(from: lines)
        lines = stripStandaloneManagedDirectives(from: lines)

        guard params.hasAnyCustomValue else {
            return cleanupExcessBlankLines(lines).joined(separator: "\n")
        }

        let blockLines = renderManagedBlock(for: params)

        if let startIdx = lines.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("@start") }) {
            let insertIdx = startIdx + 1
            lines.insert(contentsOf: blockLines, at: insertIdx)
        } else {
            lines = ["@startuml"] + blockLines + lines + ["@enduml"]
        }

        return cleanupExcessBlankLines(lines).joined(separator: "\n")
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
        case .none, .root, .other:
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

        switch key {
        case "linetype":
            if val.lowercased() == "ortho" { params.lineType = .orthogonal }
            else if val.lowercased() == "polyline" { params.lineType = .polyline }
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
        default:
            break
        }
    }

    private static func stripManagedBlock(from lines: [String]) -> [String] {
        var result: [String] = []
        var inside = false
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == startMarker {
                inside = true
                continue
            }
            if trimmed == endMarker {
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
            "defaultfontcolor", "roundcorner", "arrowcolor", "arrowthickness"
        ]

        var result: [String] = []
        var insideStyle = false

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let lower = trimmed.lowercased()

            if lower == "<style>" {
                // Keep user custom <style> blocks untouched if they aren't inside the managed block
                insideStyle = true
                result.append(line)
                continue
            }
            if lower == "</style>" {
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
                || lower == "left to right direction"
                || lower == "top to bottom direction"
                || matchString(trimmed, pattern: #"^!theme\s+[A-Za-z0-9_-]+"#) != nil {
                continue
            }

            if lower.hasPrefix("skinparam ") {
                let parts = lower.split(whereSeparator: { $0 == " " || $0 == "\t" })
                if parts.count >= 2, managedSkinparamKeys.contains(String(parts[1])) {
                    continue
                }
            }

            result.append(line)
        }
        return result
    }

    private static func renderManagedBlock(for params: DiagramParameters) -> [String] {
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

        switch params.direction {
        case .defaultDirection: break
        case .leftToRight: out.append("left to right direction")
        case .topToBottom: out.append("top to bottom direction")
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
        if let handwritten = params.handwritten { out.append("skinparam handwritten \(handwritten ? "true" : "false")") }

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

        if !documentStyle.isEmpty || !elementStyle.isEmpty || !arrowStyle.isEmpty {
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
