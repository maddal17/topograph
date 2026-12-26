import Foundation

/// Parses Draw.io / Whiteboard XML `<mxCell>` elements (including `<object>` / `<UserObject>`
/// wrappers) and computes Added, Removed, Modified, and Moved cell diffs with line numbers.
public enum WhiteboardDiffEngine {
    private struct CellInfo {
        let id: String
        let label: String
        let isVertex: Bool
        let isEdge: Bool
        let source: String?
        let target: String?
        let style: String
        let bounds: DiagramRect?
        let line: Int

        var elementType: String {
            if isEdge { return "Edge" }
            if isVertex { return "Shape" }
            return "Cell"
        }
    }

    public static func diff(baseXML: String, targetXML: String) -> DiagramDiffReport {
        let baseCells = parseCells(from: baseXML)
        let targetCells = parseCells(from: targetXML)

        let baseByID = Dictionary(uniqueKeysWithValues: baseCells.map { ($0.id, $0) })
        let targetByID = Dictionary(uniqueKeysWithValues: targetCells.map { ($0.id, $0) })

        var items: [DiagramDiffItem] = []
        var unchangedBaseIds: [String] = []
        var unchangedTargetIds: [String] = []
        var matchedPairs: [String: String] = [:]

        var added = 0
        var removed = 0
        var modified = 0
        var moved = 0
        var unchanged = 0

        for bCell in baseCells {
            guard let tCell = targetByID[bCell.id] else {
                removed += 1
                let label = displayLabel(for: bCell)
                items.append(DiagramDiffItem(
                    id: "wb-rem-\(bCell.id)",
                    kind: .removed,
                    elementType: bCell.elementType,
                    label: label,
                    summary: "Removed \(bCell.elementType.lowercased()) \"\(label)\"",
                    baseElementId: bCell.id,
                    targetElementId: nil,
                    baseLine: bCell.line,
                    baseBounds: bCell.bounds
                ))
                continue
            }

            matchedPairs[bCell.id] = tCell.id
            var propDiffs: [DiagramPropertyDiff] = []

            if bCell.label != tCell.label {
                propDiffs.append(DiagramPropertyDiff(field: "Label", beforeValue: bCell.label, afterValue: tCell.label))
            }
            if bCell.style != tCell.style {
                propDiffs.append(DiagramPropertyDiff(field: "Style", beforeValue: summarizeStyle(bCell.style), afterValue: summarizeStyle(tCell.style)))
            }
            if bCell.source != tCell.source {
                propDiffs.append(DiagramPropertyDiff(field: "Source", beforeValue: bCell.source, afterValue: tCell.source))
            }
            if bCell.target != tCell.target {
                propDiffs.append(DiagramPropertyDiff(field: "Target", beforeValue: bCell.target, afterValue: tCell.target))
            }

            var hasShift = false
            var shiftDx: Double = 0
            var shiftDy: Double = 0
            var resized = false
            if let bb = bCell.bounds, let tb = tCell.bounds {
                shiftDx = tb.x - bb.x
                shiftDy = tb.y - bb.y
                let dw = abs(tb.width - bb.width)
                let dh = abs(tb.height - bb.height)
                if abs(shiftDx) > 2 || abs(shiftDy) > 2 {
                    hasShift = true
                }
                if dw > 2 || dh > 2 {
                    resized = true
                    propDiffs.append(DiagramPropertyDiff(
                        field: "Size",
                        beforeValue: "\(Int(bb.width.rounded()))×\(Int(bb.height.rounded()))",
                        afterValue: "\(Int(tb.width.rounded()))×\(Int(tb.height.rounded()))"
                    ))
                }
            }

            if !propDiffs.isEmpty || resized {
                modified += 1
                let fields = propDiffs.map(\.field).joined(separator: ", ")
                let label = displayLabel(for: tCell)
                items.append(DiagramDiffItem(
                    id: "wb-mod-\(tCell.id)",
                    kind: .modified,
                    elementType: tCell.elementType,
                    label: label,
                    summary: "Changed \(fields)",
                    baseElementId: bCell.id,
                    targetElementId: tCell.id,
                    propertyDiffs: propDiffs,
                    baseLine: bCell.line,
                    targetLine: tCell.line,
                    baseBounds: bCell.bounds,
                    targetBounds: tCell.bounds,
                    hasLayoutShift: hasShift,
                    shiftDx: shiftDx,
                    shiftDy: shiftDy
                ))
            } else if hasShift {
                moved += 1
                let label = displayLabel(for: tCell)
                items.append(DiagramDiffItem(
                    id: "wb-mov-\(tCell.id)",
                    kind: .moved,
                    elementType: tCell.elementType,
                    label: label,
                    summary: String(format: "Moved (%+.0f, %+.0f px)", shiftDx, shiftDy),
                    baseElementId: bCell.id,
                    targetElementId: tCell.id,
                    baseLine: bCell.line,
                    targetLine: tCell.line,
                    baseBounds: bCell.bounds,
                    targetBounds: tCell.bounds,
                    hasLayoutShift: true,
                    shiftDx: shiftDx,
                    shiftDy: shiftDy
                ))
            } else {
                unchanged += 1
                unchangedBaseIds.append(bCell.id)
                unchangedTargetIds.append(tCell.id)
            }
        }

        for tCell in targetCells where baseByID[tCell.id] == nil {
            added += 1
            let label = displayLabel(for: tCell)
            items.append(DiagramDiffItem(
                id: "wb-add-\(tCell.id)",
                kind: .added,
                elementType: tCell.elementType,
                label: label,
                summary: "Added \(tCell.elementType.lowercased()) \"\(label)\"",
                baseElementId: nil,
                targetElementId: tCell.id,
                targetLine: tCell.line,
                targetBounds: tCell.bounds
            ))
        }

        return DiagramDiffReport(
            format: .whiteboard,
            strategy: .whiteboardSvgOverlay,
            counts: DiagramDiffCounts(
                added: added,
                removed: removed,
                modified: modified,
                moved: moved,
                unchanged: unchanged
            ),
            items: items,
            unchangedBaseIds: unchangedBaseIds,
            unchangedTargetIds: unchangedTargetIds,
            matchedIdPairs: matchedPairs
        )
    }

    private static func displayLabel(for cell: CellInfo) -> String {
        let trimmed = cell.label.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed.count > 64 ? String(trimmed.prefix(64)) + "…" : trimmed
        }
        if cell.isEdge {
            let s = cell.source ?? "?"
            let t = cell.target ?? "?"
            return "\(s) → \(t)"
        }
        return cell.id
    }

    private static func summarizeStyle(_ style: String) -> String {
        let cleaned = style.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.isEmpty { return "(default)" }
        return cleaned.count > 60 ? String(cleaned.prefix(60)) + "…" : cleaned
    }

    private static func parseCells(from xml: String) -> [CellInfo] {
        guard let data = xml.data(using: .utf8), !data.isEmpty else { return [] }
        let lineLookup = buildElementLineLookup(for: xml)
        let delegate = WhiteboardXMLCellParser(lineLookup: lineLookup)
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.cells
    }

    private static func buildElementLineLookup(for xml: String) -> [String: Int] {
        var map: [String: Int] = [:]
        guard let regex = try? NSRegularExpression(pattern: #"<(?:mxCell|object|UserObject)\b[^>]*\bid="([^"]+)"#) else {
            return map
        }
        let lines = xml.components(separatedBy: "\n")
        for (idx, line) in lines.enumerated() {
            let ns = line as NSString
            let matches = regex.matches(in: line, range: NSRange(location: 0, length: ns.length))
            for m in matches where m.numberOfRanges >= 2 {
                let id = ns.substring(with: m.range(at: 1))
                if map[id] == nil {
                    map[id] = idx + 1
                }
            }
        }
        return map
    }

    private static func stripHTML(_ raw: String) -> String {
        var s = raw
            .replacingOccurrences(of: #"<br\s*/?>"#, with: " ", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
        s = s.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private final class WhiteboardXMLCellParser: NSObject, XMLParserDelegate {
        let lineLookup: [String: Int]
        var cells: [CellInfo] = []

        private var pendingWrapperID: String?
        private var pendingWrapperLabel: String?

        private var activeID: String?
        private var activeLabel: String = ""
        private var activeIsVertex = false
        private var activeIsEdge = false
        private var activeSource: String?
        private var activeTarget: String?
        private var activeStyle: String = ""
        private var activeBounds: DiagramRect?
        private var activeLine = 1

        init(lineLookup: [String: Int]) {
            self.lineLookup = lineLookup
        }

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            if elementName == "object" || elementName == "UserObject" {
                pendingWrapperID = attributeDict["id"]
                pendingWrapperLabel = attributeDict["label"]
                return
            }

            if elementName == "mxCell" {
                let id = attributeDict["id"] ?? pendingWrapperID ?? ""
                guard !id.isEmpty, id != "0", id != "1" else { return }
                let rawLabel = pendingWrapperLabel ?? attributeDict["value"] ?? ""
                activeID = id
                activeLabel = WhiteboardDiffEngine.stripHTML(rawLabel)
                activeIsVertex = (attributeDict["vertex"] == "1")
                activeIsEdge = (attributeDict["edge"] == "1")
                activeSource = attributeDict["source"]
                activeTarget = attributeDict["target"]
                activeStyle = attributeDict["style"] ?? ""
                activeBounds = nil
                activeLine = lineLookup[id] ?? max(1, parser.lineNumber)
                return
            }

            if elementName == "mxGeometry", activeID != nil {
                let x = Double(attributeDict["x"] ?? "") ?? 0
                let y = Double(attributeDict["y"] ?? "") ?? 0
                let w = Double(attributeDict["width"] ?? "") ?? 0
                let h = Double(attributeDict["height"] ?? "") ?? 0
                if w > 0 || h > 0 || attributeDict["x"] != nil || attributeDict["y"] != nil {
                    activeBounds = DiagramRect(x: x, y: y, width: max(0, w), height: max(0, h))
                }
            }
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            if elementName == "mxCell", let id = activeID {
                cells.append(CellInfo(
                    id: id,
                    label: activeLabel,
                    isVertex: activeIsVertex,
                    isEdge: activeIsEdge,
                    source: activeSource,
                    target: activeTarget,
                    style: activeStyle,
                    bounds: activeBounds,
                    line: activeLine
                ))
                activeID = nil
            } else if elementName == "object" || elementName == "UserObject" {
                pendingWrapperID = nil
                pendingWrapperLabel = nil
            }
        }
    }
}
