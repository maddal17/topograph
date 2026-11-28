import Foundation

public enum BPMNDiffEngine {
    private static let nodeElementTypes: Set<String> = [
        "startEvent", "endEvent", "intermediateCatchEvent", "intermediateThrowEvent", "boundaryEvent",
        "task", "userTask", "serviceTask", "scriptTask", "sendTask", "receiveTask",
        "manualTask", "businessRuleTask", "callActivity", "subProcess", "adHocSubProcess", "transaction",
        "exclusiveGateway", "parallelGateway", "inclusiveGateway", "eventBasedGateway", "complexGateway",
        "participant", "lane", "dataObjectReference", "dataStoreReference", "textAnnotation", "group"
    ]

    private static let edgeElementTypes: Set<String> = [
        "sequenceFlow", "messageFlow", "association"
    ]

    private static let eventDefinitionSuffix = "EventDefinition"

    private struct ParsedElement {
        let id: String
        let elementType: String
        let isEdge: Bool
        let line: Int
        var name: String?
        var calledElement: String?
        var sourceRef: String?
        var targetRef: String?
        var attachedToRef: String?
        var defaultFlow: String?
        var conditionExpression: String?
        var eventDefinition: String?
        var textAnnotationBody: String?
    }

    private struct ParsedModel {
        var nodes: [ParsedElement] = []
        var edges: [ParsedElement] = []
        var boundsByElementId: [String: DiagramRect] = [:]
        var waypointsByElementId: [String: [DiagramPoint]] = [:]
    }

    private final class ParserDelegate: NSObject, XMLParserDelegate {
        var model = ParsedModel()
        private var elementStack: [(localName: String, id: String?)] = []
        private var activeElementIndex: (isEdge: Bool, index: Int)?
        private var currentShapeElementId: String?
        private var currentEdgeElementId: String?
        private var capturingCondition = false
        private var conditionBuffer = ""
        private var capturingAnnotationText = false
        private var annotationTextBuffer = ""

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?,
            attributes attributeDict: [String: String] = [:]
        ) {
            let local = Self.localName(qName ?? elementName)
            let id = attributeDict["id"]?.trimmingCharacters(in: .whitespacesAndNewlines)
            let line = max(1, parser.lineNumber)

            elementStack.append((local, id))

            if nodeElementTypes.contains(local), let id, !id.isEmpty {
                let el = ParsedElement(
                    id: id,
                    elementType: local,
                    isEdge: false,
                    line: line,
                    name: Self.cleanOptional(attributeDict["name"]),
                    calledElement: Self.cleanOptional(attributeDict["calledElement"]),
                    sourceRef: nil,
                    targetRef: nil,
                    attachedToRef: Self.cleanOptional(attributeDict["attachedToRef"]),
                    defaultFlow: Self.cleanOptional(attributeDict["default"]),
                    conditionExpression: nil,
                    eventDefinition: nil,
                    textAnnotationBody: nil
                )
                model.nodes.append(el)
                activeElementIndex = (false, model.nodes.count - 1)
                return
            }

            if edgeElementTypes.contains(local), let id, !id.isEmpty {
                let el = ParsedElement(
                    id: id,
                    elementType: local,
                    isEdge: true,
                    line: line,
                    name: Self.cleanOptional(attributeDict["name"]),
                    calledElement: nil,
                    sourceRef: Self.cleanOptional(attributeDict["sourceRef"]),
                    targetRef: Self.cleanOptional(attributeDict["targetRef"]),
                    attachedToRef: nil,
                    defaultFlow: nil,
                    conditionExpression: nil,
                    eventDefinition: nil,
                    textAnnotationBody: nil
                )
                model.edges.append(el)
                activeElementIndex = (true, model.edges.count - 1)
                return
            }

            if let active = activeElementIndex {
                if local == "conditionExpression" && active.isEdge {
                    capturingCondition = true
                    conditionBuffer = ""
                } else if local == "text" && !active.isEdge && model.nodes[active.index].elementType == "textAnnotation" {
                    capturingAnnotationText = true
                    annotationTextBuffer = ""
                } else if !active.isEdge && local.hasSuffix(eventDefinitionSuffix) {
                    let existing = model.nodes[active.index].eventDefinition
                    let defName = String(local.dropLast(eventDefinitionSuffix.count))
                    model.nodes[active.index].eventDefinition = existing == nil ? defName : "\(existing!),\(defName)"
                }
            }

            if local == "BPMNShape" {
                currentShapeElementId = Self.cleanOptional(attributeDict["bpmnElement"])
            } else if local == "BPMNEdge" {
                currentEdgeElementId = Self.cleanOptional(attributeDict["bpmnElement"])
            } else if local == "Bounds", let shapeId = currentShapeElementId {
                if let x = Double(attributeDict["x"] ?? ""),
                   let y = Double(attributeDict["y"] ?? ""),
                   let w = Double(attributeDict["width"] ?? ""),
                   let h = Double(attributeDict["height"] ?? "") {
                    model.boundsByElementId[shapeId] = DiagramRect(x: x, y: y, width: w, height: h)
                }
            } else if local == "waypoint", let edgeId = currentEdgeElementId {
                if let x = Double(attributeDict["x"] ?? ""),
                   let y = Double(attributeDict["y"] ?? "") {
                    model.waypointsByElementId[edgeId, default: []].append(DiagramPoint(x: x, y: y))
                }
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if capturingCondition {
                conditionBuffer += string
            } else if capturingAnnotationText {
                annotationTextBuffer += string
            }
        }

        func parser(
            _ parser: XMLParser,
            didEndElement elementName: String,
            namespaceURI: String?,
            qualifiedName qName: String?
        ) {
            let local = Self.localName(qName ?? elementName)
            if capturingCondition && local == "conditionExpression" {
                if let active = activeElementIndex, active.isEdge {
                    model.edges[active.index].conditionExpression = Self.cleanOptional(conditionBuffer)
                }
                capturingCondition = false
                conditionBuffer = ""
            } else if capturingAnnotationText && local == "text" {
                if let active = activeElementIndex, !active.isEdge {
                    model.nodes[active.index].textAnnotationBody = Self.cleanOptional(annotationTextBuffer)
                }
                capturingAnnotationText = false
                annotationTextBuffer = ""
            }

            if let active = activeElementIndex {
                let currentName = active.isEdge ? model.edges[active.index].elementType : model.nodes[active.index].elementType
                if local == currentName {
                    activeElementIndex = nil
                }
            }

            if local == "BPMNShape" {
                currentShapeElementId = nil
            } else if local == "BPMNEdge" {
                currentEdgeElementId = nil
            }

            if !elementStack.isEmpty {
                elementStack.removeLast()
            }
        }

        private static func localName(_ raw: String) -> String {
            if let colon = raw.lastIndex(of: ":") {
                return String(raw[raw.index(after: colon)...])
            }
            return raw
        }

        private static func cleanOptional(_ raw: String?) -> String? {
            guard let raw else { return nil }
            let trimmed = raw
                .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
    }

    public static func diff(baseXML: String, targetXML: String) -> DiagramDiffReport {
        let baseModel = parse(xml: baseXML)
        let targetModel = parse(xml: targetXML)

        var matchedNodePairs: [(base: ParsedElement, target: ParsedElement)] = []
        var matchedBaseNodeIds = Set<String>()
        var matchedTargetNodeIds = Set<String>()
        var baseToTargetId: [String: String] = [:]

        let targetNodesById = Dictionary(uniqueKeysWithValues: targetModel.nodes.map { ($0.id, $0) })

        // Pass 1: exact element ID match for nodes
        for bNode in baseModel.nodes {
            if let tNode = targetNodesById[bNode.id] {
                matchedNodePairs.append((bNode, tNode))
                matchedBaseNodeIds.insert(bNode.id)
                matchedTargetNodeIds.insert(tNode.id)
                baseToTargetId[bNode.id] = tNode.id
            }
        }

        // Pass 2: structural match for unmatched nodes (type family + normalized name + spatial proximity)
        let unmatchedBaseNodes = baseModel.nodes.filter { !matchedBaseNodeIds.contains($0.id) }
        var remainingTargetNodes = targetModel.nodes.filter { !matchedTargetNodeIds.contains($0.id) }

        struct CandidateNodeMatch {
            let baseIndex: Int
            let targetId: String
            let score: Double
        }

        var nodeCandidates: [CandidateNodeMatch] = []
        for (bIdx, bNode) in unmatchedBaseNodes.enumerated() {
            let bName = normalizedText(effectiveLabel(for: bNode))
            let bFamily = typeFamily(bNode.elementType)
            let bBounds = baseModel.boundsByElementId[bNode.id]

            for tNode in remainingTargetNodes {
                let tFamily = typeFamily(tNode.elementType)
                guard bFamily == tFamily else { continue }

                var score = (bNode.elementType == tNode.elementType) ? 35.0 : 15.0
                let tName = normalizedText(effectiveLabel(for: tNode))

                if let bName, let tName {
                    if bName == tName {
                        score += 120.0
                    } else {
                        continue
                    }
                } else if bName != nil || tName != nil {
                    // One named and one unnamed of same family — only match if very close geometrically
                    score -= 10.0
                } else {
                    // Both unnamed (e.g. startEvent / gateway): rely on proximity
                    score += 20.0
                }

                if let bb = bBounds, let tb = targetModel.boundsByElementId[tNode.id] {
                    let dist = hypot(tb.center.x - bb.center.x, tb.center.y - bb.center.y)
                    score += max(0.0, 40.0 - dist / 15.0)
                }

                if score >= 55.0 {
                    nodeCandidates.append(CandidateNodeMatch(baseIndex: bIdx, targetId: tNode.id, score: score))
                }
            }
        }

        nodeCandidates.sort { $0.score > $1.score }
        var usedBaseIndices = Set<Int>()
        for cand in nodeCandidates {
            guard !usedBaseIndices.contains(cand.baseIndex), !matchedTargetNodeIds.contains(cand.targetId) else {
                continue
            }
            let bNode = unmatchedBaseNodes[cand.baseIndex]
            guard let tNode = remainingTargetNodes.first(where: { $0.id == cand.targetId }) else { continue }
            usedBaseIndices.insert(cand.baseIndex)
            matchedBaseNodeIds.insert(bNode.id)
            matchedTargetNodeIds.insert(tNode.id)
            matchedNodePairs.append((bNode, tNode))
            baseToTargetId[bNode.id] = tNode.id
        }
        remainingTargetNodes.removeAll { matchedTargetNodeIds.contains($0.id) }

        // Edge matching: Pass 1 by ID, Pass 2 by mapped (sourceRef, targetRef) + type
        var matchedEdgePairs: [(base: ParsedElement, target: ParsedElement)] = []
        var matchedBaseEdgeIds = Set<String>()
        var matchedTargetEdgeIds = Set<String>()
        let targetEdgesById = Dictionary(uniqueKeysWithValues: targetModel.edges.map { ($0.id, $0) })

        for bEdge in baseModel.edges {
            if let tEdge = targetEdgesById[bEdge.id] {
                matchedEdgePairs.append((bEdge, tEdge))
                matchedBaseEdgeIds.insert(bEdge.id)
                matchedTargetEdgeIds.insert(tEdge.id)
                baseToTargetId[bEdge.id] = tEdge.id
            }
        }

        let unmatchedBaseEdges = baseModel.edges.filter { !matchedBaseEdgeIds.contains($0.id) }
        for bEdge in unmatchedBaseEdges {
            guard let bSrc = bEdge.sourceRef, let bDst = bEdge.targetRef else { continue }
            let mappedSrc = baseToTargetId[bSrc] ?? bSrc
            let mappedDst = baseToTargetId[bDst] ?? bDst
            let bLabel = normalizedText(bEdge.name)

            let candidates = targetModel.edges.filter { tEdge in
                !matchedTargetEdgeIds.contains(tEdge.id)
                    && tEdge.elementType == bEdge.elementType
                    && tEdge.sourceRef == mappedSrc
                    && tEdge.targetRef == mappedDst
            }
            guard !candidates.isEmpty else { continue }
            let best = candidates.first(where: { normalizedText($0.name) == bLabel }) ?? candidates[0]
            matchedBaseEdgeIds.insert(bEdge.id)
            matchedTargetEdgeIds.insert(best.id)
            matchedEdgePairs.append((bEdge, best))
            baseToTargetId[bEdge.id] = best.id
        }

        // Compute global auto-alignment median (dx, dy) from matched nodes with DI bounds
        var dxs: [Double] = []
        var dys: [Double] = []
        for pair in matchedNodePairs {
            if let bb = baseModel.boundsByElementId[pair.base.id],
               let tb = targetModel.boundsByElementId[pair.target.id] {
                dxs.append(tb.x - bb.x)
                dys.append(tb.y - bb.y)
            }
        }
        let alignOffsetX = median(dxs)
        let alignOffsetY = median(dys)

        var items: [DiagramDiffItem] = []
        var unchangedBaseIds: [String] = []
        var unchangedTargetIds: [String] = []
        var addedCount = 0
        var removedCount = 0
        var modifiedCount = 0
        var movedCount = 0

        // Unmatched Target -> Added
        for tEl in targetModel.nodes + targetModel.edges where !matchedTargetNodeIds.contains(tEl.id) {
            addedCount += 1
            let bounds = elementBounds(tEl, in: targetModel)
            let label = displayLabel(for: tEl)
            items.append(DiagramDiffItem(
                id: "add:\(tEl.id)",
                kind: .added,
                elementType: humanReadableType(tEl.elementType),
                label: label,
                summary: "Added \(humanReadableType(tEl.elementType))",
                baseElementId: nil,
                targetElementId: tEl.id,
                propertyDiffs: [],
                baseLine: nil,
                targetLine: tEl.line,
                baseBounds: nil,
                targetBounds: bounds
            ))
        }

        // Unmatched Base -> Removed
        for bEl in baseModel.nodes + baseModel.edges where !matchedBaseNodeIds.contains(bEl.id) {
            removedCount += 1
            let bounds = elementBounds(bEl, in: baseModel)
            let label = displayLabel(for: bEl)
            items.append(DiagramDiffItem(
                id: "rem:\(bEl.id)",
                kind: .removed,
                elementType: humanReadableType(bEl.elementType),
                label: label,
                summary: "Removed \(humanReadableType(bEl.elementType))",
                baseElementId: bEl.id,
                targetElementId: nil,
                propertyDiffs: [],
                baseLine: bEl.line,
                targetLine: nil,
                baseBounds: bounds,
                targetBounds: nil
            ))
        }

        // Matched Nodes -> Modified / Moved / Unchanged
        for (bNode, tNode) in matchedNodePairs {
            var propDiffs: [DiagramPropertyDiff] = []
            if bNode.elementType != tNode.elementType {
                propDiffs.append(DiagramPropertyDiff(
                    field: "Type",
                    beforeValue: humanReadableType(bNode.elementType),
                    afterValue: humanReadableType(tNode.elementType)
                ))
            }
            if bNode.name != tNode.name {
                propDiffs.append(DiagramPropertyDiff(field: "Name", beforeValue: bNode.name ?? "—", afterValue: tNode.name ?? "—"))
            }
            if bNode.calledElement != tNode.calledElement {
                propDiffs.append(DiagramPropertyDiff(field: "Called Process", beforeValue: bNode.calledElement ?? "—", afterValue: tNode.calledElement ?? "—"))
            }
            if bNode.eventDefinition != tNode.eventDefinition {
                propDiffs.append(DiagramPropertyDiff(field: "Event Trigger", beforeValue: bNode.eventDefinition ?? "none", afterValue: tNode.eventDefinition ?? "none"))
            }
            if bNode.textAnnotationBody != tNode.textAnnotationBody {
                propDiffs.append(DiagramPropertyDiff(field: "Annotation", beforeValue: bNode.textAnnotationBody ?? "—", afterValue: tNode.textAnnotationBody ?? "—"))
            }
            if let bAtt = bNode.attachedToRef, let tAtt = tNode.attachedToRef {
                let mappedBAtt = baseToTargetId[bAtt] ?? bAtt
                if mappedBAtt != tAtt {
                    propDiffs.append(DiagramPropertyDiff(field: "Attached To", beforeValue: bAtt, afterValue: tAtt))
                }
            } else if bNode.attachedToRef != tNode.attachedToRef {
                propDiffs.append(DiagramPropertyDiff(field: "Attached To", beforeValue: bNode.attachedToRef ?? "—", afterValue: tNode.attachedToRef ?? "—"))
            }

            let bb = baseModel.boundsByElementId[bNode.id]
            let tb = targetModel.boundsByElementId[tNode.id]
            var shiftDx = 0.0
            var shiftDy = 0.0
            var layoutMoved = false
            if let bb, let tb {
                shiftDx = tb.x - (bb.x + alignOffsetX)
                shiftDy = tb.y - (bb.y + alignOffsetY)
                let posShift = hypot(shiftDx, shiftDy)
                let sizeShift = max(abs(tb.width - bb.width), abs(tb.height - bb.height))
                layoutMoved = posShift > 4.0 || sizeShift > 4.0
            }

            if !propDiffs.isEmpty {
                modifiedCount += 1
                let fields = propDiffs.map(\.field).joined(separator: ", ")
                items.append(DiagramDiffItem(
                    id: "mod:\(tNode.id)",
                    kind: .modified,
                    elementType: humanReadableType(tNode.elementType),
                    label: displayLabel(for: tNode),
                    summary: "Updated \(fields)",
                    baseElementId: bNode.id,
                    targetElementId: tNode.id,
                    propertyDiffs: propDiffs,
                    baseLine: bNode.line,
                    targetLine: tNode.line,
                    baseBounds: bb,
                    targetBounds: tb,
                    hasLayoutShift: layoutMoved,
                    shiftDx: shiftDx,
                    shiftDy: shiftDy
                ))
            } else if layoutMoved {
                movedCount += 1
                items.append(DiagramDiffItem(
                    id: "mov:\(tNode.id)",
                    kind: .moved,
                    elementType: humanReadableType(tNode.elementType),
                    label: displayLabel(for: tNode),
                    summary: String(format: "Moved (%+.0f, %+.0f px)", shiftDx, shiftDy),
                    baseElementId: bNode.id,
                    targetElementId: tNode.id,
                    propertyDiffs: [],
                    baseLine: bNode.line,
                    targetLine: tNode.line,
                    baseBounds: bb,
                    targetBounds: tb,
                    hasLayoutShift: true,
                    shiftDx: shiftDx,
                    shiftDy: shiftDy
                ))
            } else {
                unchangedBaseIds.append(bNode.id)
                unchangedTargetIds.append(tNode.id)
            }
        }

        // Matched Edges -> Modified / Moved / Unchanged
        for (bEdge, tEdge) in matchedEdgePairs {
            var propDiffs: [DiagramPropertyDiff] = []
            if bEdge.elementType != tEdge.elementType {
                propDiffs.append(DiagramPropertyDiff(
                    field: "Flow Type",
                    beforeValue: humanReadableType(bEdge.elementType),
                    afterValue: humanReadableType(tEdge.elementType)
                ))
            }
            if bEdge.name != tEdge.name {
                propDiffs.append(DiagramPropertyDiff(field: "Label", beforeValue: bEdge.name ?? "—", afterValue: tEdge.name ?? "—"))
            }
            if bEdge.conditionExpression != tEdge.conditionExpression {
                propDiffs.append(DiagramPropertyDiff(field: "Condition", beforeValue: bEdge.conditionExpression ?? "—", afterValue: tEdge.conditionExpression ?? "—"))
            }
            let mappedSrc = bEdge.sourceRef.map { baseToTargetId[$0] ?? $0 }
            if mappedSrc != tEdge.sourceRef {
                propDiffs.append(DiagramPropertyDiff(field: "Source", beforeValue: bEdge.sourceRef ?? "—", afterValue: tEdge.sourceRef ?? "—"))
            }
            let mappedDst = bEdge.targetRef.map { baseToTargetId[$0] ?? $0 }
            if mappedDst != tEdge.targetRef {
                propDiffs.append(DiagramPropertyDiff(field: "Target", beforeValue: bEdge.targetRef ?? "—", afterValue: tEdge.targetRef ?? "—"))
            }

            let bWaypoints = baseModel.waypointsByElementId[bEdge.id] ?? []
            let tWaypoints = targetModel.waypointsByElementId[tEdge.id] ?? []
            let bb = boundsFromWaypoints(bWaypoints)
            let tb = boundsFromWaypoints(tWaypoints)

            var shiftDx = 0.0
            var shiftDy = 0.0
            var layoutMoved = false
            if !bWaypoints.isEmpty && !tWaypoints.isEmpty {
                let maxDist = maxWaypointDistance(
                    baseWaypoints: bWaypoints,
                    targetWaypoints: tWaypoints,
                    alignOffsetX: alignOffsetX,
                    alignOffsetY: alignOffsetY
                )
                layoutMoved = maxDist > 6.0 || bWaypoints.count != tWaypoints.count
                if let bf = bWaypoints.first, let tf = tWaypoints.first {
                    shiftDx = tf.x - (bf.x + alignOffsetX)
                    shiftDy = tf.y - (bf.y + alignOffsetY)
                }
            }

            if !propDiffs.isEmpty {
                modifiedCount += 1
                let fields = propDiffs.map(\.field).joined(separator: ", ")
                items.append(DiagramDiffItem(
                    id: "mod:\(tEdge.id)",
                    kind: .modified,
                    elementType: humanReadableType(tEdge.elementType),
                    label: displayLabel(for: tEdge),
                    summary: "Updated \(fields)",
                    baseElementId: bEdge.id,
                    targetElementId: tEdge.id,
                    propertyDiffs: propDiffs,
                    baseLine: bEdge.line,
                    targetLine: tEdge.line,
                    baseBounds: bb,
                    targetBounds: tb,
                    hasLayoutShift: layoutMoved,
                    shiftDx: shiftDx,
                    shiftDy: shiftDy
                ))
            } else if layoutMoved {
                movedCount += 1
                items.append(DiagramDiffItem(
                    id: "mov:\(tEdge.id)",
                    kind: .moved,
                    elementType: humanReadableType(tEdge.elementType),
                    label: displayLabel(for: tEdge),
                    summary: "Rerouted flow path",
                    baseElementId: bEdge.id,
                    targetElementId: tEdge.id,
                    propertyDiffs: [],
                    baseLine: bEdge.line,
                    targetLine: tEdge.line,
                    baseBounds: bb,
                    targetBounds: tb,
                    hasLayoutShift: true,
                    shiftDx: shiftDx,
                    shiftDy: shiftDy
                ))
            } else {
                unchangedBaseIds.append(bEdge.id)
                unchangedTargetIds.append(tEdge.id)
            }
        }

        let orderRank: [DiagramDiffKind: Int] = [.added: 0, .removed: 1, .modified: 2, .moved: 3]
        items.sort { lhs, rhs in
            let lr = orderRank[lhs.kind] ?? 9
            let rr = orderRank[rhs.kind] ?? 9
            if lr != rr { return lr < rr }
            return lhs.label.localizedCaseInsensitiveCompare(rhs.label) == .orderedAscending
        }

        return DiagramDiffReport(
            format: .bpmn,
            strategy: .bpmnSemanticOverlay,
            alignOffsetX: alignOffsetX,
            alignOffsetY: alignOffsetY,
            counts: DiagramDiffCounts(
                added: addedCount,
                removed: removedCount,
                modified: modifiedCount,
                moved: movedCount,
                unchanged: unchangedTargetIds.count
            ),
            items: items,
            unchangedBaseIds: unchangedBaseIds,
            unchangedTargetIds: unchangedTargetIds,
            matchedIdPairs: baseToTargetId,
            warnings: []
        )
    }

    private static func parse(xml: String) -> ParsedModel {
        guard let data = xml.data(using: .utf8) else { return ParsedModel() }
        let parser = XMLParser(data: data)
        let delegate = ParserDelegate()
        parser.delegate = delegate
        parser.shouldProcessNamespaces = false
        _ = parser.parse()
        return delegate.model
    }

    private static func effectiveLabel(for el: ParsedElement) -> String? {
        el.name ?? el.textAnnotationBody ?? el.calledElement
    }

    private static func displayLabel(for el: ParsedElement) -> String {
        if let name = el.name, !name.isEmpty {
            return name
        }
        if let body = el.textAnnotationBody, !body.isEmpty {
            return body
        }
        if let called = el.calledElement, !called.isEmpty {
            return "Call \(called)"
        }
        if el.isEdge {
            let src = el.sourceRef ?? "?"
            let dst = el.targetRef ?? "?"
            return "\(src) → \(dst)"
        }
        return el.id
    }

    private static func normalizedText(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let cleaned = raw
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        return cleaned.isEmpty ? nil : cleaned
    }

    private static func typeFamily(_ elementType: String) -> String {
        let lower = elementType.lowercased()
        if lower.contains("event") { return "event" }
        if lower.contains("gateway") { return "gateway" }
        if lower.contains("task") || lower == "callactivity" || lower == "subprocess" || lower == "transaction" || lower == "adhocsubprocess" {
            return "activity"
        }
        if lower == "participant" || lower == "lane" { return lower }
        return lower
    }

    private static func humanReadableType(_ elementType: String) -> String {
        switch elementType {
        case "startEvent": return "Start Event"
        case "endEvent": return "End Event"
        case "intermediateCatchEvent": return "Catch Event"
        case "intermediateThrowEvent": return "Throw Event"
        case "boundaryEvent": return "Boundary Event"
        case "userTask": return "User Task"
        case "serviceTask": return "Service Task"
        case "scriptTask": return "Script Task"
        case "sendTask": return "Send Task"
        case "receiveTask": return "Receive Task"
        case "manualTask": return "Manual Task"
        case "businessRuleTask": return "Business Rule Task"
        case "task": return "Task"
        case "callActivity": return "Call Activity"
        case "subProcess": return "Sub-Process"
        case "exclusiveGateway": return "Exclusive Gateway"
        case "parallelGateway": return "Parallel Gateway"
        case "inclusiveGateway": return "Inclusive Gateway"
        case "eventBasedGateway": return "Event Gateway"
        case "complexGateway": return "Complex Gateway"
        case "sequenceFlow": return "Sequence Flow"
        case "messageFlow": return "Message Flow"
        case "association": return "Association"
        case "participant": return "Pool / Participant"
        case "lane": return "Lane"
        case "dataObjectReference": return "Data Object"
        case "dataStoreReference": return "Data Store"
        case "textAnnotation": return "Annotation"
        case "group": return "Group"
        default: return elementType
        }
    }

    private static func elementBounds(_ el: ParsedElement, in model: ParsedModel) -> DiagramRect? {
        if !el.isEdge {
            return model.boundsByElementId[el.id]
        }
        return boundsFromWaypoints(model.waypointsByElementId[el.id] ?? [])
    }

    private static func boundsFromWaypoints(_ points: [DiagramPoint]) -> DiagramRect? {
        guard let first = points.first else { return nil }
        var minX = first.x
        var maxX = first.x
        var minY = first.y
        var maxY = first.y
        for pt in points.dropFirst() {
            minX = min(minX, pt.x)
            maxX = max(maxX, pt.x)
            minY = min(minY, pt.y)
            maxY = max(maxY, pt.y)
        }
        return DiagramRect(x: minX, y: minY, width: max(1, maxX - minX), height: max(1, maxY - minY))
    }

    private static func maxWaypointDistance(
        baseWaypoints: [DiagramPoint],
        targetWaypoints: [DiagramPoint],
        alignOffsetX: Double,
        alignOffsetY: Double
    ) -> Double {
        let count = min(baseWaypoints.count, targetWaypoints.count)
        guard count > 0 else { return 0 }
        var maxDist = 0.0
        for idx in 0..<count {
            let b = baseWaypoints[idx]
            let t = targetWaypoints[idx]
            let d = hypot(t.x - (b.x + alignOffsetX), t.y - (b.y + alignOffsetY))
            if d > maxDist { maxDist = d }
        }
        return maxDist
    }

    private static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        if sorted.count % 2 == 1 {
            return sorted[mid]
        }
        return (sorted[mid - 1] + sorted[mid]) / 2.0
    }
}
