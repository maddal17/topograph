import Foundation

public enum PlantUMLDiffEngine {
    private enum MergeDialect {
        case sequence
        case graph
    }

    private struct SequenceParticipant {
        let id: String
        let keyword: String
        let displayName: String?
        let line: Int
        let rawDeclaration: String
    }

    private struct SequenceMessage {
        let source: String
        let arrow: String
        let canonicalArrow: String
        let target: String
        let targetModifier: String
        let label: String
        let line: Int
        let rawLine: String
    }

    private struct SequenceNote {
        let kind: String // note, rnote, hnote
        let header: String
        let placementKey: String
        let bodyLines: [String]
        let isSingleLine: Bool
        let line: Int
    }

    private enum SequenceEvent {
        case message(SequenceMessage)
        case divider(text: String, line: Int, rawLine: String)
        case note(SequenceNote)
        case controlOpen(keyword: String, rawLine: String, line: Int)
        case controlBranch(rawLine: String, line: Int)
        case controlClose(rawLine: String, line: Int)
        case auxiliary(normalized: String, rawLine: String, line: Int)

        var line: Int {
            switch self {
            case .message(let m): return m.line
            case .divider(_, let l, _): return l
            case .note(let n): return n.line
            case .controlOpen(_, _, let l): return l
            case .controlBranch(_, let l): return l
            case .controlClose(_, let l): return l
            case .auxiliary(_, _, let l): return l
            }
        }

        var lcsKey: String {
            switch self {
            case .message(let m):
                return "msg|\(m.source)|\(m.canonicalArrow)|\(m.target)|\(m.label)"
            case .divider(let text, _, _):
                return "div|\(text)"
            case .note(let n):
                return "note|\(n.placementKey)|\(n.bodyLines.joined(separator: "\n"))"
            case .controlOpen(let kw, let raw, _):
                return "copen|\(kw)|\(raw.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression))"
            case .controlBranch(let raw, _):
                return "cbranch|\(raw.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression))"
            case .controlClose:
                return "cclose"
            case .auxiliary(let norm, _, _):
                return "aux|\(norm)"
            }
        }
    }

    private struct GraphNodeDecl {
        let id: String
        let keyword: String
        let displayName: String?
        let line: Int
        let headerLine: String
        let members: [String]
        let hasBody: Bool
    }

    private struct GraphRelation {
        let source: String
        let arrow: String
        let target: String
        let label: String
        let line: Int
        let rawLine: String
    }

    private struct ParsedSequence {
        var directives: [String] = []
        var participants: [SequenceParticipant] = []
        var events: [SequenceEvent] = []
        var hasAutonumber = false
    }

    private struct ParsedGraph {
        var directives: [String] = []
        var nodes: [GraphNodeDecl] = []
        var relations: [GraphRelation] = []
        var hasUnsupportedSyntax = false
    }

    public static func analyzeAndMerge(
        baseSource: String,
        targetSource: String,
        isDarkCanvas: Bool = false
    ) -> PlantUMLMergeResult {
        let baseNorm = normalizeLines(baseSource)
        let targetNorm = normalizeLines(targetSource)

        if let reason = detectNonMergeableReason(base: baseNorm, target: targetNorm) {
            let fallbackReport = buildStructuralFallbackReport(baseLines: baseNorm, targetLines: targetNorm)
            return PlantUMLMergeResult(
                report: fallbackReport,
                mergedSource: nil,
                canUseUnifiedGraph: false,
                fallbackReason: reason
            )
        }

        let dialect = detectDialect(baseLines: baseNorm, targetLines: targetNorm)
        switch dialect {
        case .sequence:
            if let seqResult = tryDiffAndMergeSequence(
                baseLines: baseNorm,
                targetLines: targetNorm,
                isDarkCanvas: isDarkCanvas
            ) {
                return seqResult
            }
        case .graph:
            if let graphResult = tryDiffAndMergeGraph(
                baseLines: baseNorm,
                targetLines: targetNorm,
                isDarkCanvas: isDarkCanvas
            ) {
                return graphResult
            }
        }

        let fallbackReport = buildStructuralFallbackReport(baseLines: baseNorm, targetLines: targetNorm)
        return PlantUMLMergeResult(
            report: fallbackReport,
            mergedSource: nil,
            canUseUnifiedGraph: false,
            fallbackReason: "Diagram uses layout constructs not suited for single-graph merge; using Aligned SVG Overlay."
        )
    }

    // MARK: - Safety Gate & Dialect Detection

    private static func detectNonMergeableReason(base: [String], target: [String]) -> String? {
        let combined = base + target
        for raw in combined {
            let t = raw.trimmingCharacters(in: .whitespaces).lowercased()
            if t.hasPrefix("'") || t.hasPrefix("/'") { continue }

            if t.hasPrefix("!include") || t.hasPrefix("!define") || t.hasPrefix("!procedure")
                || t.hasPrefix("!function") || t.hasPrefix("!if") || t.hasPrefix("!foreach") || t.hasPrefix("!while") {
                return "Preprocessor directives (!include / !define / macros) detected; using Aligned SVG Overlay."
            }

            if t.hasPrefix("@start") && !t.hasPrefix("@startuml") {
                return "Specialized PlantUML dialect (\(t)) detected; using Aligned SVG Overlay."
            }

            if t.hasPrefix("nwdiag") || t.hasPrefix("robust ") || t.hasPrefix("concise ")
                || t.hasPrefix("clock ") || t.hasPrefix("binary ")
                || t.hasPrefix("if (") || t.hasPrefix("elseif (") || t.hasPrefix("while (")
                || t == "fork" || t == "split" || t == "repeat" {
                return "Control-flow / timing / network diagram syntax detected; using Aligned SVG Overlay."
            }

            if t.hasPrefix("package ") || t.hasPrefix("namespace ") || t.hasPrefix("together ") || t.hasPrefix("frame ") {
                if t.contains("{") {
                    return "Nested container blocks detected; using Aligned SVG Overlay."
                }
            }
        }
        return nil
    }

    private static func detectDialect(baseLines: [String], targetLines: [String]) -> MergeDialect {
        let strictGraphKeywords: Set<String> = [
            "class", "interface", "enum", "abstract", "component",
            "node", "usecase", "state", "object", "cloud", "artifact",
            "storage", "rectangle", "card", "agent"
        ]
        let explicitSeqKeywords: Set<String> = [
            "participant", "boundary", "control", "collections", "queue",
            "autonumber", "activate", "deactivate", "return"
        ]

        var hasStrictGraph = false
        var hasExplicitSeq = false
        var hasSeqArrow = false

        for raw in baseLines + targetLines {
            let t = raw.trimmingCharacters(in: .whitespaces).lowercased()
            if t.isEmpty || t.hasPrefix("'") || t.hasPrefix("@start") || t.hasPrefix("@end") { continue }
            let firstWord = t.split(whereSeparator: { $0.isWhitespace || $0 == "{" }).first.map(String.init) ?? ""
            if explicitSeqKeywords.contains(firstWord) { hasExplicitSeq = true }
            if t.hasPrefix("==") && t.hasSuffix("==") && t.count >= 4 { hasExplicitSeq = true }
            if strictGraphKeywords.contains(firstWord) && !t.contains("->") && !t.contains("<-") {
                hasStrictGraph = true
            }
            if firstWord == "entity" && t.contains("{") {
                hasStrictGraph = true
            }
            if t.contains("||--") || t.contains("}o--") || t.contains("o{") || t.contains("<|--") || t.contains("*--") {
                hasStrictGraph = true
            }
            if parseSequenceMessage(raw.trimmingCharacters(in: .whitespaces), line: 1) != nil {
                hasSeqArrow = true
            }
        }
        if hasExplicitSeq && !hasStrictGraph { return .sequence }
        if hasStrictGraph && !hasExplicitSeq { return .graph }
        if hasSeqArrow && !hasStrictGraph { return .sequence }
        return hasStrictGraph ? .graph : .sequence
    }

    // MARK: - Sequence Diagram Diff & Merge

    private static func tryDiffAndMergeSequence(
        baseLines: [String],
        targetLines: [String],
        isDarkCanvas: Bool
    ) -> PlantUMLMergeResult? {
        let baseSeq = parseSequence(lines: baseLines)
        let targetSeq = parseSequence(lines: targetLines)

        if baseSeq.participants.isEmpty && baseSeq.events.isEmpty && targetSeq.participants.isEmpty && targetSeq.events.isEmpty {
            return nil
        }

        // Verify all message arrows can safely receive inline color
        for ev in baseSeq.events + targetSeq.events {
            if case .message(let msg) = ev, colorizeSequenceArrow(msg.canonicalArrow, colorSpec: "#16A34A,bold") == nil {
                return nil
            }
        }

        var items: [DiagramDiffItem] = []
        var unchangedBaseIds: [String] = []
        var unchangedTargetIds: [String] = []
        var matchedPairs: [String: String] = [:]
        var addedCount = 0
        var removedCount = 0
        var modifiedCount = 0

        let basePById = Dictionary(uniqueKeysWithValues: baseSeq.participants.map { ($0.id, $0) })
        let targetPById = Dictionary(uniqueKeysWithValues: targetSeq.participants.map { ($0.id, $0) })

        var participantStatusById: [String: DiagramDiffKind] = [:]
        let orderedTargetParticipants = targetSeq.participants
        for tp in orderedTargetParticipants {
            if let bp = basePById[tp.id] {
                matchedPairs["p:\(bp.id)"] = "p:\(tp.id)"
                if bp.keyword != tp.keyword || bp.displayName != tp.displayName {
                    participantStatusById[tp.id] = .modified
                    modifiedCount += 1
                    var diffs: [DiagramPropertyDiff] = []
                    if bp.keyword != tp.keyword {
                        diffs.append(DiagramPropertyDiff(field: "Role", beforeValue: bp.keyword, afterValue: tp.keyword))
                    }
                    if bp.displayName != tp.displayName {
                        diffs.append(DiagramPropertyDiff(field: "Label", beforeValue: bp.displayName ?? bp.id, afterValue: tp.displayName ?? tp.id))
                    }
                    items.append(DiagramDiffItem(
                        id: "p:mod:\(tp.id)",
                        kind: .modified,
                        elementType: "Participant",
                        label: tp.displayName ?? tp.id,
                        summary: "Updated \(diffs.map(\.field).joined(separator: ", "))",
                        baseElementId: bp.id,
                        targetElementId: tp.id,
                        propertyDiffs: diffs,
                        baseLine: bp.line,
                        targetLine: tp.line
                    ))
                } else {
                    unchangedBaseIds.append(bp.id)
                    unchangedTargetIds.append(tp.id)
                }
            } else {
                participantStatusById[tp.id] = .added
                addedCount += 1
                items.append(DiagramDiffItem(
                    id: "p:add:\(tp.id)",
                    kind: .added,
                    elementType: "Participant",
                    label: tp.displayName ?? tp.id,
                    summary: "Added \(tp.keyword)",
                    baseElementId: nil,
                    targetElementId: tp.id,
                    baseLine: nil,
                    targetLine: tp.line
                ))
            }
        }

        var removedParticipants: [SequenceParticipant] = []
        for bp in baseSeq.participants where targetPById[bp.id] == nil {
            removedParticipants.append(bp)
            removedCount += 1
            items.append(DiagramDiffItem(
                id: "p:rem:\(bp.id)",
                kind: .removed,
                elementType: "Participant",
                label: bp.displayName ?? bp.id,
                summary: "Removed \(bp.keyword)",
                baseElementId: bp.id,
                targetElementId: nil,
                baseLine: bp.line,
                targetLine: nil
            ))
        }

        // LCS across ordered sequence timeline (messages, dividers, notes, control blocks, auxiliary)
        let baseKeys = baseSeq.events.map(\.lcsKey)
        let targetKeys = targetSeq.events.map(\.lcsKey)
        let lcsPairs = lcsIndices(baseKeys, targetKeys)
        let matchedBaseEvIdx = Set(lcsPairs.map(\.0))
        let matchedTargetEvIdx = Set(lcsPairs.map(\.1))

        // Match unmatched events inside gaps between LCS anchors as .modified when semantically paired
        var modifiedTargetToBaseEv: [Int: Int] = [:]
        var secondaryMatchedBaseEv = Set<Int>()

        var prevB = -1
        var prevT = -1
        let gapAnchors = lcsPairs + [(baseSeq.events.count, targetSeq.events.count)]
        for (bAnchor, tAnchor) in gapAnchors {
            let bStart = prevB + 1
            let tStart = prevT + 1
            if tStart < tAnchor && bStart < bAnchor {
                for tIdx in tStart..<tAnchor where !matchedTargetEvIdx.contains(tIdx) {
                    let tev = targetSeq.events[tIdx]
                    if let bIdx = (bStart..<bAnchor).first(where: { idx in
                        !matchedBaseEvIdx.contains(idx)
                            && !secondaryMatchedBaseEv.contains(idx)
                            && canPairAsModified(baseSeq.events[idx], tev)
                    }) {
                        modifiedTargetToBaseEv[tIdx] = bIdx
                        secondaryMatchedBaseEv.insert(bIdx)
                    }
                }
            }
            prevB = bAnchor
            prevT = tAnchor
        }

        enum MergedSequenceEntry {
            case unchanged(base: SequenceEvent, target: SequenceEvent)
            case added(SequenceEvent)
            case removed(SequenceEvent)
            case modified(base: SequenceEvent, target: SequenceEvent)
        }

        var mergedEntries: [MergedSequenceEntry] = []
        var bCursor = 0
        var tCursor = 0
        for (bAnchor, tAnchor) in gapAnchors {
            while bCursor < bAnchor {
                if !secondaryMatchedBaseEv.contains(bCursor) {
                    let bev = baseSeq.events[bCursor]
                    mergedEntries.append(.removed(bev))
                    if let diffItem = makeRemovedSequenceItem(bev) {
                        removedCount += 1
                        items.append(diffItem)
                    }
                }
                bCursor += 1
            }
            while tCursor < tAnchor {
                let tev = targetSeq.events[tCursor]
                if let bIdx = modifiedTargetToBaseEv[tCursor] {
                    let bev = baseSeq.events[bIdx]
                    mergedEntries.append(.modified(base: bev, target: tev))
                    if let diffItem = makeModifiedSequenceItem(base: bev, target: tev) {
                        modifiedCount += 1
                        items.append(diffItem)
                    }
                } else {
                    mergedEntries.append(.added(tev))
                    if let diffItem = makeAddedSequenceItem(tev) {
                        addedCount += 1
                        items.append(diffItem)
                    }
                }
                tCursor += 1
            }
            if bAnchor < baseSeq.events.count && tAnchor < targetSeq.events.count {
                let bev = baseSeq.events[bAnchor]
                let tev = targetSeq.events[tAnchor]
                mergedEntries.append(.unchanged(base: bev, target: tev))
                unchangedBaseIds.append("e:\(bev.line)")
                unchangedTargetIds.append("e:\(tev.line)")
                bCursor += 1
                tCursor += 1
            }
        }

        // Validate control block nesting across merged timeline before emitting PlantUML
        var controlDepth = 0
        for entry in mergedEntries {
            let ev: SequenceEvent
            switch entry {
            case .unchanged(_, let t): ev = t
            case .added(let t): ev = t
            case .removed(let b): ev = b
            case .modified(_, let t): ev = t
            }
            switch ev {
            case .controlOpen:
                controlDepth += 1
            case .controlBranch:
                if controlDepth <= 0 { return nil }
            case .controlClose:
                controlDepth -= 1
                if controlDepth < 0 { return nil }
            default:
                break
            }
        }
        if controlDepth != 0 {
            return nil
        }

        // Synthesize Unified Sequence PlantUML
        let hasAutonumber = baseSeq.hasAutonumber || targetSeq.hasAutonumber
        let mutedStroke = isDarkCanvas ? "#64748B" : "#94A3B8"
        let mutedText = isDarkCanvas ? "#94A3B8" : "#64748B"
        let mutedFill = isDarkCanvas ? "#1E293B" : "#F8FAFC"
        let mutedBorder = isDarkCanvas ? "#475569" : "#CBD5E1"
        let dividerBg = isDarkCanvas ? "#1E293B" : "#F1F5F9"
        let dividerBorder = isDarkCanvas ? "#475569" : "#CBD5E1"

        var out: [String] = ["@startuml"]
        for dir in targetSeq.directives {
            out.append(dir)
        }
        out.append("hide stereotype")
        out.append("skinparam sequence {")
        out.append("  LifeLineBorderColor \(mutedBorder)")
        out.append("  DividerBackgroundColor \(dividerBg)")
        out.append("  DividerBorderColor \(dividerBorder)")
        out.append("  DividerFontColor \(mutedText)")
        out.append("}")
        for kindName in ["participant", "actor", "database", "boundary", "control", "entity", "collections", "queue"] {
            out.append("skinparam \(kindName) {")
            out.append("  BackgroundColor<<diff_unchanged>> \(mutedFill)")
            out.append("  BorderColor<<diff_unchanged>> \(mutedBorder)")
            out.append("  FontColor<<diff_unchanged>> \(mutedText)")
            out.append("  BackgroundColor<<diff_added>> #DCFCE7")
            out.append("  BorderColor<<diff_added>> #16A34A")
            out.append("  FontColor<<diff_added>> #14532D")
            out.append("  BackgroundColor<<diff_removed>> #FEE2E2")
            out.append("  BorderColor<<diff_removed>> #DC2626")
            out.append("  FontColor<<diff_removed>> #7F1D1D")
            out.append("  BackgroundColor<<diff_modified>> #FEF3C7")
            out.append("  BorderColor<<diff_modified>> #D97706")
            out.append("  FontColor<<diff_modified>> #78350F")
            out.append("}")
        }

        for p in orderedTargetParticipants {
            let stereo: String
            switch participantStatusById[p.id] {
            case .added: stereo = " <<diff_added>>"
            case .modified: stereo = " <<diff_modified>>"
            default: stereo = " <<diff_unchanged>>"
            }
            out.append(applyParticipantStereotype(to: p.rawDeclaration, stereotype: stereo))
        }
        for p in removedParticipants {
            out.append(applyParticipantStereotype(to: p.rawDeclaration, stereotype: " <<diff_removed>>"))
        }

        var autonumberPaused = false
        func setAutonumberPaused(_ paused: Bool) {
            guard hasAutonumber, autonumberPaused != paused else { return }
            out.append(paused ? "autonumber stop" : "autonumber resume")
            autonumberPaused = paused
        }

        for entry in mergedEntries {
            switch entry {
            case .unchanged(_, let tev):
                setAutonumberPaused(false)
                emitUnchangedSequenceEvent(tev, mutedStroke: mutedStroke, mutedText: mutedText, mutedFill: mutedFill, into: &out)

            case .added(let tev):
                setAutonumberPaused(false)
                emitAddedSequenceEvent(tev, into: &out)

            case .removed(let bev):
                if case .message = bev {
                    setAutonumberPaused(true)
                }
                emitRemovedSequenceEvent(bev, into: &out)

            case .modified(let bev, let tev):
                setAutonumberPaused(false)
                emitModifiedSequenceEvent(base: bev, target: tev, mutedText: mutedText, into: &out)
            }
        }
        setAutonumberPaused(false)
        out.append("@enduml")

        items.sort { diffSortRank($0.kind) < diffSortRank($1.kind) }

        let report = DiagramDiffReport(
            format: .plantUML,
            strategy: .plantUmlUnifiedGraph,
            counts: DiagramDiffCounts(
                added: addedCount,
                removed: removedCount,
                modified: modifiedCount,
                moved: 0,
                unchanged: unchangedTargetIds.count
            ),
            items: items,
            unchangedBaseIds: unchangedBaseIds,
            unchangedTargetIds: unchangedTargetIds,
            matchedIdPairs: matchedPairs
        )

        return PlantUMLMergeResult(
            report: report,
            mergedSource: out.joined(separator: "\n"),
            canUseUnifiedGraph: true
        )
    }

    // MARK: - Graph Diagram Diff & Merge (Class / ER / Component / State)

    private static func tryDiffAndMergeGraph(
        baseLines: [String],
        targetLines: [String],
        isDarkCanvas: Bool
    ) -> PlantUMLMergeResult? {
        let baseGraph = parseGraph(lines: baseLines)
        let targetGraph = parseGraph(lines: targetLines)

        if baseGraph.hasUnsupportedSyntax || targetGraph.hasUnsupportedSyntax {
            return nil
        }

        if baseGraph.nodes.isEmpty && baseGraph.relations.isEmpty && targetGraph.nodes.isEmpty && targetGraph.relations.isEmpty {
            return nil
        }

        for rel in baseGraph.relations + targetGraph.relations {
            if colorizeGraphArrow(rel.arrow, colorSpec: "#16A34A,bold") == nil {
                return nil
            }
        }

        var items: [DiagramDiffItem] = []
        var unchangedBaseIds: [String] = []
        var unchangedTargetIds: [String] = []
        var matchedPairs: [String: String] = [:]
        var addedCount = 0
        var removedCount = 0
        var modifiedCount = 0

        let baseNodesById = Dictionary(uniqueKeysWithValues: baseGraph.nodes.map { ($0.id, $0) })
        let targetNodesById = Dictionary(uniqueKeysWithValues: targetGraph.nodes.map { ($0.id, $0) })

        var emittedNodeLines: [String] = []

        for tn in targetGraph.nodes {
            if let bn = baseNodesById[tn.id] {
                matchedPairs[bn.id] = tn.id
                let baseMemberSet = Set(bn.members)
                let targetMemberSet = Set(tn.members)
                let addedMembers = tn.members.filter { !baseMemberSet.contains($0) }
                let removedMembers = bn.members.filter { !targetMemberSet.contains($0) }
                let typeChanged = bn.keyword != tn.keyword
                let nameChanged = bn.displayName != tn.displayName

                if typeChanged || nameChanged || !addedMembers.isEmpty || !removedMembers.isEmpty {
                    modifiedCount += 1
                    var propDiffs: [DiagramPropertyDiff] = []
                    if typeChanged {
                        propDiffs.append(DiagramPropertyDiff(field: "Type", beforeValue: bn.keyword, afterValue: tn.keyword))
                    }
                    if nameChanged {
                        propDiffs.append(DiagramPropertyDiff(field: "Name", beforeValue: bn.displayName ?? bn.id, afterValue: tn.displayName ?? tn.id))
                    }
                    if !addedMembers.isEmpty || !removedMembers.isEmpty {
                        propDiffs.append(DiagramPropertyDiff(
                            field: "Members",
                            beforeValue: removedMembers.isEmpty ? nil : removedMembers.joined(separator: ", "),
                            afterValue: addedMembers.isEmpty ? nil : addedMembers.joined(separator: ", ")
                        ))
                    }
                    items.append(DiagramDiffItem(
                        id: "n:mod:\(tn.id)",
                        kind: .modified,
                        elementType: tn.keyword.capitalized,
                        label: tn.displayName ?? tn.id,
                        summary: "Updated \(propDiffs.map(\.field).joined(separator: ", "))",
                        baseElementId: bn.id,
                        targetElementId: tn.id,
                        propertyDiffs: propDiffs,
                        baseLine: bn.line,
                        targetLine: tn.line
                    ))

                    let headerWithStereo = injectGraphStereotype(header: tn.headerLine, stereotype: "<<diff_modified>>")
                    if tn.hasBody || !removedMembers.isEmpty {
                        emittedNodeLines.append(headerWithStereo.hasSuffix("{") ? headerWithStereo : "\(headerWithStereo) {")
                        for member in tn.members {
                            if baseMemberSet.contains(member) {
                                emittedNodeLines.append("  \(member)")
                            } else {
                                emittedNodeLines.append("  <color:#16A34A><b>+ \(member)</b></color>")
                            }
                        }
                        for rem in removedMembers {
                            emittedNodeLines.append("  <color:#DC2626><s>- \(rem)</s></color>")
                        }
                        emittedNodeLines.append("}")
                    } else {
                        emittedNodeLines.append(headerWithStereo)
                    }
                } else {
                    unchangedBaseIds.append(bn.id)
                    unchangedTargetIds.append(tn.id)
                    let headerWithStereo = injectGraphStereotype(header: tn.headerLine, stereotype: "<<diff_unchanged>>")
                    if tn.hasBody {
                        emittedNodeLines.append(headerWithStereo.hasSuffix("{") ? headerWithStereo : "\(headerWithStereo) {")
                        for member in tn.members {
                            emittedNodeLines.append("  \(member)")
                        }
                        emittedNodeLines.append("}")
                    } else {
                        emittedNodeLines.append(headerWithStereo)
                    }
                }
            } else {
                addedCount += 1
                items.append(DiagramDiffItem(
                    id: "n:add:\(tn.id)",
                    kind: .added,
                    elementType: tn.keyword.capitalized,
                    label: tn.displayName ?? tn.id,
                    summary: "Added \(tn.keyword)",
                    targetElementId: tn.id,
                    targetLine: tn.line
                ))
                let headerWithStereo = injectGraphStereotype(header: tn.headerLine, stereotype: "<<diff_added>>")
                if tn.hasBody {
                    emittedNodeLines.append(headerWithStereo.hasSuffix("{") ? headerWithStereo : "\(headerWithStereo) {")
                    for member in tn.members {
                        emittedNodeLines.append("  \(member)")
                    }
                    emittedNodeLines.append("}")
                } else {
                    emittedNodeLines.append(headerWithStereo)
                }
            }
        }

        for bn in baseGraph.nodes where targetNodesById[bn.id] == nil {
            removedCount += 1
            items.append(DiagramDiffItem(
                id: "n:rem:\(bn.id)",
                kind: .removed,
                elementType: bn.keyword.capitalized,
                label: bn.displayName ?? bn.id,
                summary: "Removed \(bn.keyword)",
                baseElementId: bn.id,
                baseLine: bn.line
            ))
            let headerWithStereo = injectGraphStereotype(header: bn.headerLine, stereotype: "<<diff_removed>>")
            if bn.hasBody {
                emittedNodeLines.append(headerWithStereo.hasSuffix("{") ? headerWithStereo : "\(headerWithStereo) {")
                for member in bn.members {
                    emittedNodeLines.append("  \(member)")
                }
                emittedNodeLines.append("}")
            } else {
                emittedNodeLines.append(headerWithStereo)
            }
        }

        // Diff Relations
        let baseRelKeys = baseGraph.relations.map { "\($0.source)|\($0.arrow)|\($0.target)|\($0.label)" }
        let targetRelKeys = targetGraph.relations.map { "\($0.source)|\($0.arrow)|\($0.target)|\($0.label)" }
        let relLCS = lcsIndices(baseRelKeys, targetRelKeys)
        let matchedBaseRels = Set(relLCS.map(\.0))
        let matchedTargetRels = Set(relLCS.map(\.1))

        var modifiedRelMap: [Int: Int] = [:]
        var secondaryMatchedBaseRels = Set<Int>()
        for tIdx in 0..<targetGraph.relations.count where !matchedTargetRels.contains(tIdx) {
            let tr = targetGraph.relations[tIdx]
            if let bIdx = (0..<baseGraph.relations.count).first(where: { idx in
                !matchedBaseRels.contains(idx)
                    && !secondaryMatchedBaseRels.contains(idx)
                    && baseGraph.relations[idx].source == tr.source
                    && baseGraph.relations[idx].target == tr.target
            }) {
                modifiedRelMap[tIdx] = bIdx
                secondaryMatchedBaseRels.insert(bIdx)
            }
        }

        let mutedStroke = isDarkCanvas ? "#64748B" : "#94A3B8"
        let mutedText = isDarkCanvas ? "#94A3B8" : "#64748B"
        var emittedRelationLines: [String] = []

        for (tIdx, tr) in targetGraph.relations.enumerated() {
            if matchedTargetRels.contains(tIdx) {
                unchangedTargetIds.append("r:\(tr.line)")
                let styled = colorizeGraphArrow(tr.arrow, colorSpec: mutedStroke) ?? tr.arrow
                let suffix = tr.label.isEmpty ? "" : " : <color:\(mutedText)>\(escapePlantUmlLabel(tr.label))</color>"
                emittedRelationLines.append("\(tr.source) \(styled) \(tr.target)\(suffix)")
            } else if let bIdx = modifiedRelMap[tIdx] {
                let br = baseGraph.relations[bIdx]
                modifiedCount += 1
                var propDiffs: [DiagramPropertyDiff] = []
                if br.label != tr.label {
                    propDiffs.append(DiagramPropertyDiff(field: "Label", beforeValue: br.label, afterValue: tr.label))
                }
                if br.arrow != tr.arrow {
                    propDiffs.append(DiagramPropertyDiff(field: "Link", beforeValue: br.arrow, afterValue: tr.arrow))
                }
                items.append(DiagramDiffItem(
                    id: "r:mod:\(tr.line):\(tr.source)->\(tr.target)",
                    kind: .modified,
                    elementType: "Relation",
                    label: "\(tr.source) → \(tr.target)",
                    summary: "Updated \(propDiffs.map(\.field).joined(separator: ", "))",
                    propertyDiffs: propDiffs,
                    baseLine: br.line,
                    targetLine: tr.line
                ))
                let styled = colorizeGraphArrow(tr.arrow, colorSpec: "#D97706,bold") ?? tr.arrow
                let lbl = br.label == tr.label
                    ? "[~] \(escapePlantUmlLabel(tr.label))"
                    : "[~] \(escapePlantUmlLabel(br.label)) → \(escapePlantUmlLabel(tr.label))"
                emittedRelationLines.append("\(tr.source) \(styled) \(tr.target) : <color:#D97706><b>\(lbl)</b></color>")
            } else {
                addedCount += 1
                items.append(DiagramDiffItem(
                    id: "r:add:\(tr.line):\(tr.source)->\(tr.target)",
                    kind: .added,
                    elementType: "Relation",
                    label: "\(tr.source) → \(tr.target)\(tr.label.isEmpty ? "" : ": \(tr.label)")",
                    summary: "Added relation",
                    targetLine: tr.line
                ))
                let styled = colorizeGraphArrow(tr.arrow, colorSpec: "#16A34A,bold") ?? tr.arrow
                let lbl = tr.label.isEmpty ? "[+]" : "[+] \(escapePlantUmlLabel(tr.label))"
                emittedRelationLines.append("\(tr.source) \(styled) \(tr.target) : <color:#16A34A><b>\(lbl)</b></color>")
            }
        }

        for (bIdx, br) in baseGraph.relations.enumerated() where !matchedBaseRels.contains(bIdx) && !secondaryMatchedBaseRels.contains(bIdx) {
            removedCount += 1
            items.append(DiagramDiffItem(
                id: "r:rem:\(br.line):\(br.source)->\(br.target)",
                kind: .removed,
                elementType: "Relation",
                label: "\(br.source) → \(br.target)\(br.label.isEmpty ? "" : ": \(br.label)")",
                summary: "Removed relation",
                baseLine: br.line
            ))
            let styled = colorizeGraphArrow(br.arrow, colorSpec: "#DC2626,dashed") ?? br.arrow
            let lbl = br.label.isEmpty ? "[-]" : "[-] \(escapePlantUmlLabel(br.label))"
            emittedRelationLines.append("\(br.source) \(styled) \(br.target) : <color:#DC2626><s>\(lbl)</s></color>")
        }

        var out: [String] = ["@startuml"]
        for dir in targetGraph.directives {
            let lower = dir.trimmingCharacters(in: .whitespaces).lowercased()
            if lower.contains("monochrome") { continue }
            out.append(dir)
        }
        out.append("hide stereotype")
        out.append("skinparam class {")
        out.append("  BackgroundColor<<diff_added>> #DCFCE7")
        out.append("  BorderColor<<diff_added>> #16A34A")
        out.append("  BackgroundColor<<diff_removed>> #FEE2E2")
        out.append("  BorderColor<<diff_removed>> #DC2626")
        out.append("  BackgroundColor<<diff_modified>> #FEF3C7")
        out.append("  BorderColor<<diff_modified>> #D97706")
        out.append("  BackgroundColor<<diff_unchanged>> \(isDarkCanvas ? "#1E293B" : "#F8FAFC")")
        out.append("  BorderColor<<diff_unchanged>> \(mutedStroke)")
        out.append("}")
        for compType in ["entity", "component", "node", "database", "rectangle", "state", "interface", "enum", "usecase", "actor"] {
            out.append("skinparam \(compType) {")
            out.append("  BackgroundColor<<diff_added>> #DCFCE7")
            out.append("  BorderColor<<diff_added>> #16A34A")
            out.append("  BackgroundColor<<diff_removed>> #FEE2E2")
            out.append("  BorderColor<<diff_removed>> #DC2626")
            out.append("  BackgroundColor<<diff_modified>> #FEF3C7")
            out.append("  BorderColor<<diff_modified>> #D97706")
            out.append("}")
        }
        out.append(contentsOf: emittedNodeLines)
        out.append(contentsOf: emittedRelationLines)
        out.append("@enduml")

        items.sort { diffSortRank($0.kind) < diffSortRank($1.kind) }

        let report = DiagramDiffReport(
            format: .plantUML,
            strategy: .plantUmlUnifiedGraph,
            counts: DiagramDiffCounts(
                added: addedCount,
                removed: removedCount,
                modified: modifiedCount,
                moved: 0,
                unchanged: unchangedTargetIds.count
            ),
            items: items,
            unchangedBaseIds: unchangedBaseIds,
            unchangedTargetIds: unchangedTargetIds,
            matchedIdPairs: matchedPairs
        )

        return PlantUMLMergeResult(
            report: report,
            mergedSource: out.joined(separator: "\n"),
            canUseUnifiedGraph: true
        )
    }

    // MARK: - Fallback Structural Report (Used for SVG Overlay Mode)

    public static func buildStructuralFallbackReport(baseSource: String, targetSource: String) -> DiagramDiffReport {
        buildStructuralFallbackReport(baseLines: normalizeLines(baseSource), targetLines: normalizeLines(targetSource))
    }

    private static func buildStructuralFallbackReport(baseLines: [String], targetLines: [String]) -> DiagramDiffReport {
        let baseSemantic = extractSemanticLines(baseLines)
        let targetSemantic = extractSemanticLines(targetLines)

        let baseTexts = baseSemantic.map(\.normalized)
        let targetTexts = targetSemantic.map(\.normalized)
        let lcs = lcsIndices(baseTexts, targetTexts)
        let matchedBase = Set(lcs.map(\.0))
        let matchedTarget = Set(lcs.map(\.1))

        var items: [DiagramDiffItem] = []
        var added = 0
        var removed = 0
        for (idx, item) in targetSemantic.enumerated() where !matchedTarget.contains(idx) {
            added += 1
            items.append(DiagramDiffItem(
                id: "l:add:\(item.line)",
                kind: .added,
                elementType: "Statement",
                label: item.raw,
                summary: "Added in Target (Line \(item.line))",
                targetLine: item.line
            ))
        }
        for (idx, item) in baseSemantic.enumerated() where !matchedBase.contains(idx) {
            removed += 1
            items.append(DiagramDiffItem(
                id: "l:rem:\(item.line)",
                kind: .removed,
                elementType: "Statement",
                label: item.raw,
                summary: "Removed from Base (Line \(item.line))",
                baseLine: item.line
            ))
        }

        items.sort { diffSortRank($0.kind) < diffSortRank($1.kind) }

        return DiagramDiffReport(
            format: .plantUML,
            strategy: .plantUmlSvgOverlay,
            counts: DiagramDiffCounts(
                added: added,
                removed: removed,
                modified: 0,
                moved: 0,
                unchanged: lcs.count
            ),
            items: items
        )
    }

    private static func extractSemanticLines(_ lines: [String]) -> [(line: Int, raw: String, normalized: String)] {
        var out: [(Int, String, String)] = []
        for (idx, raw) in lines.enumerated() {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            let lower = trimmed.lowercased()
            if trimmed.isEmpty || lower.hasPrefix("'") || lower.hasPrefix("@start") || lower.hasPrefix("@end") {
                continue
            }
            let normalized = trimmed.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            out.append((idx + 1, trimmed, normalized))
        }
        return out
    }

    // MARK: - Parsers

    private static func parseSequence(lines: [String]) -> ParsedSequence {
        var parsed = ParsedSequence()
        let participantKeywords: Set<String> = [
            "participant", "actor", "boundary", "control", "entity", "database", "collections", "queue"
        ]
        let controlOpenKeywords: Set<String> = ["alt", "opt", "loop", "par", "break", "critical", "group"]
        let multiLineDirectiveStarts: [(open: String, close: String)] = [
            ("title", "end title"),
            ("header", "end header"),
            ("footer", "end footer"),
            ("legend", "end legend")
        ]
        let participantRegex = participantDeclRegex

        var seenPIds = Set<String>()
        func registerImplicitParticipant(_ rawId: String, line: Int) {
            let id = stripQuotes(rawId)
            guard !id.isEmpty, seenPIds.insert(id).inserted else { return }
            parsed.participants.append(SequenceParticipant(
                id: id,
                keyword: "participant",
                displayName: nil,
                line: line,
                rawDeclaration: "participant \(rawId)"
            ))
        }

        var idx = 0
        var inBlockComment = false
        while idx < lines.count {
            let lineNum = idx + 1
            let rawLine = lines[idx]
            idx += 1
            let trimmed = rawLine.trimmingCharacters(in: .whitespaces)
            let lower = trimmed.lowercased()

            if inBlockComment {
                if trimmed.contains("'/") {
                    inBlockComment = false
                }
                continue
            }
            if lower.hasPrefix("/'") {
                if !lower.dropFirst(2).contains("'/") {
                    inBlockComment = true
                }
                continue
            }
            if trimmed.isEmpty || lower.hasPrefix("'") || lower.hasPrefix("@start") || lower.hasPrefix("@end") {
                continue
            }

            // Multi-line skinparam { ... } or style <style> ... </style>
            if (lower.hasPrefix("skinparam") && trimmed.hasSuffix("{")) || lower.hasPrefix("<style>") {
                let isStyleTag = lower.hasPrefix("<style>")
                var blockLines: [String] = [trimmed]
                var depth = isStyleTag ? 1 : 1
                while idx < lines.count && depth > 0 {
                    let inner = lines[idx]
                    let innerTrimmed = inner.trimmingCharacters(in: .whitespaces)
                    let innerLower = innerTrimmed.lowercased()
                    idx += 1
                    if innerLower.contains("monochrome") { continue }
                    blockLines.append(inner)
                    if isStyleTag {
                        if innerLower.contains("</style>") { depth = 0 }
                    } else {
                        for ch in innerTrimmed {
                            if ch == "{" { depth += 1 }
                            else if ch == "}" { depth -= 1 }
                        }
                    }
                }
                parsed.directives.append(blockLines.joined(separator: "\n"))
                continue
            }

            // Multi-line title / header / footer / legend
            let firstWord = lower.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
            if let ml = multiLineDirectiveStarts.first(where: { lower == $0.open }),
               ml.open == firstWord {
                var blockLines = [trimmed]
                while idx < lines.count {
                    let inner = lines[idx]
                    let innerLower = inner.trimmingCharacters(in: .whitespaces).lowercased()
                    idx += 1
                    blockLines.append(inner)
                    if innerLower == ml.close { break }
                }
                parsed.directives.append(blockLines.joined(separator: "\n"))
                continue
            }

            if lower == "autonumber" || lower.hasPrefix("autonumber ") {
                parsed.hasAutonumber = true
                if parsed.events.isEmpty {
                    parsed.directives.append(trimmed)
                } else {
                    parsed.events.append(.auxiliary(
                        normalized: lower.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression),
                        rawLine: trimmed,
                        line: lineNum
                    ))
                }
                continue
            }

            if isDirectiveLine(lower) {
                if !lower.contains("monochrome") {
                    parsed.directives.append(trimmed)
                }
                continue
            }

            // Dividers: == section ==
            if trimmed.hasPrefix("==") && trimmed.hasSuffix("==") && trimmed.count >= 4 {
                let innerText = String(trimmed.dropFirst(2).dropLast(2)).trimmingCharacters(in: .whitespaces)
                parsed.events.append(.divider(text: innerText, line: lineNum, rawLine: trimmed))
                continue
            }

            // Notes (note / rnote / hnote)
            if firstWord == "note" || firstWord == "rnote" || firstWord == "hnote" {
                let kind = firstWord
                if let colonIdx = findNoteColonIndex(trimmed) {
                    let header = String(trimmed[..<colonIdx]).trimmingCharacters(in: .whitespaces)
                    let body = String(trimmed[trimmed.index(after: colonIdx)...]).trimmingCharacters(in: .whitespaces)
                    parsed.events.append(.note(SequenceNote(
                        kind: kind,
                        header: header,
                        placementKey: normalizeNotePlacement(header),
                        bodyLines: [body],
                        isSingleLine: true,
                        line: lineNum
                    )))
                } else {
                    var bodyLines: [String] = []
                    let endMarker = "end \(kind)"
                    while idx < lines.count {
                        let inner = lines[idx]
                        let innerTrimmed = inner.trimmingCharacters(in: .whitespaces)
                        let innerLower = innerTrimmed.lowercased()
                        idx += 1
                        if innerLower == endMarker || innerLower == "end note" { break }
                        bodyLines.append(innerTrimmed)
                    }
                    parsed.events.append(.note(SequenceNote(
                        kind: kind,
                        header: trimmed,
                        placementKey: normalizeNotePlacement(trimmed),
                        bodyLines: bodyLines,
                        isSingleLine: false,
                        line: lineNum
                    )))
                }
                continue
            }

            // Control blocks: alt / opt / loop / par / break / critical / group / else / end
            if controlOpenKeywords.contains(firstWord) {
                parsed.events.append(.controlOpen(keyword: firstWord, rawLine: trimmed, line: lineNum))
                continue
            }
            if firstWord == "else" {
                parsed.events.append(.controlBranch(rawLine: trimmed, line: lineNum))
                continue
            }
            if lower == "end" {
                parsed.events.append(.controlClose(rawLine: trimmed, line: lineNum))
                continue
            }

            // Participants
            let nsLine = trimmed as NSString
            let range = NSRange(location: 0, length: nsLine.length)
            if participantKeywords.contains(firstWord),
               let m = participantRegex.firstMatch(in: trimmed, range: range) {
                let kw = nsLine.substring(with: m.range(at: 1)).lowercased()
                let rest = nsLine.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
                let (id, display) = parseAliasAndDisplay(rest)
                if seenPIds.insert(id).inserted {
                    parsed.participants.append(SequenceParticipant(
                        id: id,
                        keyword: kw,
                        displayName: display,
                        line: lineNum,
                        rawDeclaration: trimmed
                    ))
                }
                continue
            }

            // Sequence messages (clean structural parser supporting inline arrow colors & activations)
            if let msg = parseSequenceMessage(trimmed, line: lineNum) {
                registerImplicitParticipant(msg.source.contains(" ") ? "\"\(msg.source)\"" : msg.source, line: lineNum)
                registerImplicitParticipant(msg.target.contains(" ") ? "\"\(msg.target)\"" : msg.target, line: lineNum)
                parsed.events.append(.message(msg))
                continue
            }

            // Auxiliary sequence statements (activate, deactivate, return, ..., |||, ref, destroy)
            if firstWord == "activate" || firstWord == "deactivate" || firstWord == "destroy"
                || firstWord == "return" || firstWord == "ref" || trimmed == "..." || trimmed == "|||" {
                parsed.events.append(.auxiliary(
                    normalized: lower.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression),
                    rawLine: trimmed,
                    line: lineNum
                ))
                continue
            }

            if parsed.events.isEmpty && !lower.contains("->") && !lower.contains("<-") {
                parsed.directives.append(trimmed)
            } else {
                parsed.events.append(.auxiliary(
                    normalized: lower.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression),
                    rawLine: trimmed,
                    line: lineNum
                ))
            }
        }
        return parsed
    }

    private static func parseSequenceMessage(_ trimmed: String, line: Int) -> SequenceMessage? {
        guard !trimmed.isEmpty else { return nil }
        let chars = Array(trimmed)
        let n = chars.count
        var i = 0

        func skipSpaces() {
            while i < n && (chars[i] == " " || chars[i] == "\t") { i += 1 }
        }

        func readParticipant() -> String? {
            skipSpaces()
            guard i < n else { return nil }
            if chars[i] == "\"" {
                i += 1
                let start = i
                while i < n && chars[i] != "\"" { i += 1 }
                guard i < n else { return nil }
                let token = String(chars[start..<i])
                i += 1
                return token
            }
            let start = i
            while i < n {
                let c = chars[i]
                if c == " " || c == "\t" || c == ":" || c == "[" { break }
                if c == "-" || c == "<" || c == ">" || c == "\\" || c == "/" { break }
                if c == "o" || c == "x" {
                    // Stop if followed immediately by '-' (e.g. o-> or x->)
                    if i + 1 < n && chars[i + 1] == "-" { break }
                }
                i += 1
            }
            guard i > start else { return nil }
            return String(chars[start..<i])
        }

        guard let src = readParticipant(), !src.isEmpty else { return nil }
        skipSpaces()
        guard i < n else { return nil }

        let arrowStart = i
        var bracketDepth = 0
        while i < n {
            let c = chars[i]
            if c == "[" { bracketDepth += 1; i += 1; continue }
            if c == "]" { bracketDepth = max(0, bracketDepth - 1); i += 1; continue }
            if bracketDepth > 0 { i += 1; continue }
            if c == " " || c == "\t" || c == ":" || c == "\"" { break }
            if c == "<" || c == ">" || c == "-" || c == "\\" || c == "/" || c == "o" || c == "x" {
                i += 1
            } else {
                break
            }
        }
        let arrow = String(chars[arrowStart..<i])
        let canonicalArrow = stripArrowBracketStyle(arrow)
        guard !arrow.isEmpty,
              canonicalArrow.contains("-"),
              (canonicalArrow.contains(">") || canonicalArrow.contains("<")),
              !canonicalArrow.contains("|"),
              !canonicalArrow.contains("}"),
              !canonicalArrow.contains("{") else {
            return nil
        }

        guard let dst = readParticipant(), !dst.isEmpty else { return nil }

        skipSpaces()
        var targetMod = ""
        if i + 1 < n {
            let two = String([chars[i], chars[i + 1]])
            if two == "++" || two == "--" || two == "**" || two == "!!" {
                targetMod = two
                i += 2
                skipSpaces()
                // Optional activation color (e.g., ++ #FFBBCC)
                if i < n && chars[i] == "#" {
                    let modColorStart = i
                    while i < n && chars[i] != " " && chars[i] != "\t" && chars[i] != ":" { i += 1 }
                    targetMod += " " + String(chars[modColorStart..<i])
                    skipSpaces()
                }
            }
        }

        var label = ""
        if i < n {
            guard chars[i] == ":" else { return nil }
            i += 1
            if i < n {
                label = String(chars[i...]).trimmingCharacters(in: .whitespaces)
            }
        }

        return SequenceMessage(
            source: src,
            arrow: arrow,
            canonicalArrow: canonicalArrow,
            target: dst,
            targetModifier: targetMod,
            label: label,
            line: line,
            rawLine: trimmed
        )
    }

    private static func stripArrowBracketStyle(_ arrow: String) -> String {
        arrow
            .replacingOccurrences(of: #"-\[[^\]]+\]-"#, with: "-", options: .regularExpression)
            .replacingOccurrences(of: #"\[[^\]]+\]"#, with: "", options: .regularExpression)
    }

    // MARK: - Sequence Timeline Helpers

    private static func canPairAsModified(_ base: SequenceEvent, _ target: SequenceEvent) -> Bool {
        switch (base, target) {
        case (.message(let bm), .message(let tm)):
            return bm.source == tm.source && bm.target == tm.target
        case (.note(let bn), .note(let tn)):
            return bn.placementKey == tn.placementKey
        case (.divider, .divider):
            return true
        default:
            return false
        }
    }

    private static func makeRemovedSequenceItem(_ ev: SequenceEvent) -> DiagramDiffItem? {
        switch ev {
        case .message(let bm):
            return DiagramDiffItem(
                id: "m:rem:\(bm.line):\(bm.source)->\(bm.target)",
                kind: .removed,
                elementType: "Message",
                label: "\(bm.source) → \(bm.target): \(bm.label)",
                summary: "Removed message",
                baseLine: bm.line
            )
        case .note(let bn):
            return DiagramDiffItem(
                id: "note:rem:\(bn.line)",
                kind: .removed,
                elementType: "Note",
                label: bn.bodyLines.first ?? bn.header,
                summary: "Removed note",
                baseLine: bn.line
            )
        case .divider(let text, let line, _):
            return DiagramDiffItem(
                id: "div:rem:\(line)",
                kind: .removed,
                elementType: "Divider",
                label: text,
                summary: "Removed section divider",
                baseLine: line
            )
        default:
            return nil
        }
    }

    private static func makeAddedSequenceItem(_ ev: SequenceEvent) -> DiagramDiffItem? {
        switch ev {
        case .message(let tm):
            return DiagramDiffItem(
                id: "m:add:\(tm.line):\(tm.source)->\(tm.target)",
                kind: .added,
                elementType: "Message",
                label: "\(tm.source) → \(tm.target): \(tm.label)",
                summary: "Added message",
                targetLine: tm.line
            )
        case .note(let tn):
            return DiagramDiffItem(
                id: "note:add:\(tn.line)",
                kind: .added,
                elementType: "Note",
                label: tn.bodyLines.first ?? tn.header,
                summary: "Added note",
                targetLine: tn.line
            )
        case .divider(let text, let line, _):
            return DiagramDiffItem(
                id: "div:add:\(line)",
                kind: .added,
                elementType: "Divider",
                label: text,
                summary: "Added section divider",
                targetLine: line
            )
        default:
            return nil
        }
    }

    private static func makeModifiedSequenceItem(base: SequenceEvent, target: SequenceEvent) -> DiagramDiffItem? {
        switch (base, target) {
        case (.message(let bm), .message(let tm)):
            var propDiffs: [DiagramPropertyDiff] = []
            if bm.label != tm.label {
                propDiffs.append(DiagramPropertyDiff(field: "Message", beforeValue: bm.label, afterValue: tm.label))
            }
            if bm.canonicalArrow != tm.canonicalArrow {
                propDiffs.append(DiagramPropertyDiff(field: "Arrow", beforeValue: bm.canonicalArrow, afterValue: tm.canonicalArrow))
            }
            return DiagramDiffItem(
                id: "m:mod:\(tm.line):\(tm.source)->\(tm.target)",
                kind: .modified,
                elementType: "Message",
                label: "\(tm.source) → \(tm.target): \(tm.label)",
                summary: "Updated \(propDiffs.map(\.field).joined(separator: ", "))",
                propertyDiffs: propDiffs,
                baseLine: bm.line,
                targetLine: tm.line
            )
        case (.note(let bn), .note(let tn)):
            let prop = DiagramPropertyDiff(
                field: "Content",
                beforeValue: bn.bodyLines.joined(separator: "\n"),
                afterValue: tn.bodyLines.joined(separator: "\n")
            )
            return DiagramDiffItem(
                id: "note:mod:\(tn.line)",
                kind: .modified,
                elementType: "Note",
                label: tn.bodyLines.first ?? tn.header,
                summary: "Updated note body",
                propertyDiffs: [prop],
                baseLine: bn.line,
                targetLine: tn.line
            )
        case (.divider(let bt, let bl, _), .divider(let tt, let tl, _)):
            let prop = DiagramPropertyDiff(field: "Section", beforeValue: bt, afterValue: tt)
            return DiagramDiffItem(
                id: "div:mod:\(tl)",
                kind: .modified,
                elementType: "Divider",
                label: tt,
                summary: "Renamed section divider",
                propertyDiffs: [prop],
                baseLine: bl,
                targetLine: tl
            )
        default:
            return nil
        }
    }

    private static func emitUnchangedSequenceEvent(
        _ ev: SequenceEvent,
        mutedStroke: String,
        mutedText: String,
        mutedFill: String,
        into out: inout [String]
    ) {
        switch ev {
        case .message(let m):
            let styledArrow = colorizeSequenceArrow(m.canonicalArrow, colorSpec: mutedStroke) ?? m.canonicalArrow
            let mod = m.targetModifier.isEmpty ? "" : " \(m.targetModifier)"
            if m.label.isEmpty {
                out.append("\(formatSeqParticipantRef(m.source)) \(styledArrow) \(formatSeqParticipantRef(m.target))\(mod)")
            } else {
                let wrapped = wrapPlantUmlLabelLines(m.label, openTag: "<color:\(mutedText)>", closeTag: "</color>")
                out.append("\(formatSeqParticipantRef(m.source)) \(styledArrow) \(formatSeqParticipantRef(m.target))\(mod) : \(wrapped)")
            }
        case .divider(let text, _, _):
            out.append("== \(wrapPlainLine(text, openTag: "<color:\(mutedText)>", closeTag: "</color>")) ==")
        case .note(let n):
            let styledHeader = applyNoteColor(header: n.header, hexColor: mutedFill)
            if n.isSingleLine {
                let body = n.bodyLines.first ?? ""
                let wrapped = wrapPlantUmlLabelLines(body, openTag: "<color:\(mutedText)>", closeTag: "</color>")
                out.append("\(styledHeader) : \(wrapped)")
            } else {
                out.append(styledHeader)
                for line in n.bodyLines {
                    out.append("  " + wrapPlainLine(line, openTag: "<color:\(mutedText)>", closeTag: "</color>"))
                }
                out.append("end \(n.kind)")
            }
        case .controlOpen(_, let raw, _), .controlBranch(let raw, _), .controlClose(let raw, _), .auxiliary(_, let raw, _):
            out.append(raw)
        }
    }

    private static func emitAddedSequenceEvent(_ ev: SequenceEvent, into out: inout [String]) {
        switch ev {
        case .message(let m):
            let styledArrow = colorizeSequenceArrow(m.canonicalArrow, colorSpec: "#16A34A,bold") ?? m.canonicalArrow
            let mod = m.targetModifier.isEmpty ? "" : " \(m.targetModifier)"
            let rawText = m.label.isEmpty ? "[+]" : "[+] \(m.label)"
            let wrapped = wrapPlantUmlLabelLines(rawText, openTag: "<color:#16A34A><b>", closeTag: "</b></color>")
            out.append("\(formatSeqParticipantRef(m.source)) \(styledArrow) \(formatSeqParticipantRef(m.target))\(mod) : \(wrapped)")
        case .divider(let text, _, _):
            out.append("== \(wrapPlainLine("[+] \(text)", openTag: "<color:#16A34A><b>", closeTag: "</b></color>")) ==")
        case .note(let n):
            let styledHeader = applyNoteColor(header: n.header, hexColor: "#DCFCE7")
            if n.isSingleLine {
                let body = n.bodyLines.first ?? ""
                let wrapped = wrapPlantUmlLabelLines("[+] \(body)", openTag: "<color:#14532D><b>", closeTag: "</b></color>")
                out.append("\(styledHeader) : \(wrapped)")
            } else {
                out.append(styledHeader)
                for line in n.bodyLines {
                    out.append("  " + wrapPlainLine(line, openTag: "<color:#14532D><b>", closeTag: "</b></color>"))
                }
                out.append("end \(n.kind)")
            }
        case .controlOpen(_, let raw, _), .controlBranch(let raw, _), .controlClose(let raw, _), .auxiliary(_, let raw, _):
            out.append(raw)
        }
    }

    private static func emitRemovedSequenceEvent(_ ev: SequenceEvent, into out: inout [String]) {
        switch ev {
        case .message(let m):
            let styledArrow = colorizeSequenceArrow(m.canonicalArrow, colorSpec: "#DC2626,dashed") ?? m.canonicalArrow
            let rawText = m.label.isEmpty ? "[-]" : "[-] \(m.label)"
            let wrapped = wrapPlantUmlLabelLines(rawText, openTag: "<color:#DC2626><s>", closeTag: "</s></color>")
            // Deliberately omit activation modifiers on removed messages so Target lifelines stay clean
            out.append("\(formatSeqParticipantRef(m.source)) \(styledArrow) \(formatSeqParticipantRef(m.target)) : \(wrapped)")
        case .divider(let text, _, _):
            out.append("== \(wrapPlainLine("[-] \(text)", openTag: "<color:#DC2626><s>", closeTag: "</s></color>")) ==")
        case .note(let n):
            let styledHeader = applyNoteColor(header: n.header, hexColor: "#FEE2E2")
            if n.isSingleLine {
                let body = n.bodyLines.first ?? ""
                let wrapped = wrapPlantUmlLabelLines("[-] \(body)", openTag: "<color:#7F1D1D><s>", closeTag: "</s></color>")
                out.append("\(styledHeader) : \(wrapped)")
            } else {
                out.append(styledHeader)
                for line in n.bodyLines {
                    out.append("  " + wrapPlainLine(line, openTag: "<color:#7F1D1D><s>", closeTag: "</s></color>"))
                }
                out.append("end \(n.kind)")
            }
        case .controlOpen(_, let raw, _), .controlBranch(let raw, _), .controlClose(let raw, _), .auxiliary(_, let raw, _):
            out.append(raw)
        }
    }

    private static func emitModifiedSequenceEvent(
        base: SequenceEvent,
        target: SequenceEvent,
        mutedText: String,
        into out: inout [String]
    ) {
        switch (base, target) {
        case (.message(let bm), .message(let tm)):
            let styledArrow = colorizeSequenceArrow(tm.canonicalArrow, colorSpec: "#D97706,bold") ?? tm.canonicalArrow
            let mod = tm.targetModifier.isEmpty ? "" : " \(tm.targetModifier)"
            let lbl: String
            if bm.label == tm.label {
                lbl = wrapPlantUmlLabelLines("[~] \(tm.label)", openTag: "<color:#D97706><b>", closeTag: "</b></color>")
            } else if bm.label.isEmpty {
                lbl = wrapPlantUmlLabelLines("[~] \(tm.label)", openTag: "<color:#D97706><b>", closeTag: "</b></color>")
            } else {
                let oldPart = wrapPlantUmlLabelLines(bm.label, openTag: "<color:#DC2626><s>", closeTag: "</s></color>")
                let newPart = wrapPlantUmlLabelLines("[~] \(tm.label)", openTag: "<color:#D97706><b>", closeTag: "</b></color>")
                lbl = "\(oldPart)\\n\(newPart)"
            }
            out.append("\(formatSeqParticipantRef(tm.source)) \(styledArrow) \(formatSeqParticipantRef(tm.target))\(mod) : \(lbl)")

        case (.note(let bn), .note(let tn)):
            let styledHeader = applyNoteColor(header: tn.header, hexColor: "#FEF3C7")
            if tn.isSingleLine {
                let oldBody = bn.bodyLines.first ?? ""
                let newBody = tn.bodyLines.first ?? ""
                let combined = "\(wrapPlantUmlLabelLines(oldBody, openTag: "<color:#DC2626><s>", closeTag: "</s></color>"))\\n\(wrapPlantUmlLabelLines("[~] \(newBody)", openTag: "<color:#78350F><b>", closeTag: "</b></color>"))"
                out.append("\(styledHeader) : \(combined)")
            } else {
                out.append(styledHeader)
                let lcs = lcsIndices(bn.bodyLines, tn.bodyLines)
                let baseMatched = Set(lcs.map(\.0))
                let targetMatched = Set(lcs.map(\.1))
                var bCur = 0
                var tCur = 0
                for (bA, tA) in lcs + [(bn.bodyLines.count, tn.bodyLines.count)] {
                    while bCur < bA {
                        if !baseMatched.contains(bCur) {
                            out.append("  " + wrapPlainLine("- \(bn.bodyLines[bCur])", openTag: "<color:#DC2626><s>", closeTag: "</s></color>"))
                        }
                        bCur += 1
                    }
                    while tCur < tA {
                        if !targetMatched.contains(tCur) {
                            out.append("  " + wrapPlainLine("+ \(tn.bodyLines[tCur])", openTag: "<color:#16A34A><b>", closeTag: "</b></color>"))
                        }
                        tCur += 1
                    }
                    if bA < bn.bodyLines.count && tA < tn.bodyLines.count {
                        out.append("  " + wrapPlainLine(tn.bodyLines[tA], openTag: "<color:\(mutedText)>", closeTag: "</color>"))
                        bCur += 1
                        tCur += 1
                    }
                }
                out.append("end \(tn.kind)")
            }

        case (.divider(let bt, _, _), .divider(let tt, _, _)):
            let lbl = "\(wrapPlainLine(bt, openTag: "<color:#DC2626><s>", closeTag: "</s></color>")) → \(wrapPlainLine(tt, openTag: "<color:#D97706><b>", closeTag: "</b></color>"))"
            out.append("== \(lbl) ==")

        default:
            emitAddedSequenceEvent(target, into: &out)
        }
    }

    private static func formatSeqParticipantRef(_ id: String) -> String {
        if id.contains(where: { $0.isWhitespace }) {
            return "\"\(id)\""
        }
        return id
    }

    private static func findNoteColonIndex(_ line: String) -> String.Index? {
        var inQuotes = false
        for idx in line.indices {
            let ch = line[idx]
            if ch == "\"" {
                inQuotes.toggle()
            } else if ch == ":" && !inQuotes {
                return idx
            }
        }
        return nil
    }

    private static func normalizeNotePlacement(_ header: String) -> String {
        header
            .replacingOccurrences(of: #"\s+#[^\s:]+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
            .lowercased()
    }

    private static func applyNoteColor(header: String, hexColor: String) -> String {
        let stripped = header
            .replacingOccurrences(of: #"\s+#[A-Za-z0-9_]+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return "\(stripped) \(hexColor)"
    }

    private static func applyParticipantStereotype(to declaration: String, stereotype: String) -> String {
        let cleaned = declaration
            .replacingOccurrences(of: #"<<[^>]+>>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+#[A-Za-z0-9_]+\s*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        return cleaned + stereotype
    }

    private static func wrapPlantUmlLabelLines(_ text: String, openTag: String, closeTag: String) -> String {
        let parts = text.components(separatedBy: "\\n")
        return parts
            .map { wrapPlainLine($0, openTag: openTag, closeTag: closeTag) }
            .joined(separator: "\\n")
    }

    private static func wrapPlainLine(_ line: String, openTag: String, closeTag: String) -> String {
        let t = line.trimmingCharacters(in: .newlines)
        if t.isEmpty { return "" }
        let clean = escapePlantUmlLabel(t)
        return "\(openTag)\(clean)\(closeTag)"
    }

    private static let participantDeclRegex = try! NSRegularExpression(
        pattern: #"^(participant|actor|boundary|control|entity|database|collections|queue)\s+(.+)$"#,
        options: [.caseInsensitive]
    )
    private static let graphNodeDeclRegex = try! NSRegularExpression(
        pattern: #"^((?:abstract\s+)?(?:class|interface|enum|entity|component|node|database|actor|usecase|rectangle|state|object|cloud|artifact|queue|storage|card|agent))\s+(.+)$"#,
        options: [.caseInsensitive]
    )
    private static let graphRelDeclRegex = try! NSRegularExpression(
        pattern: #"^([A-Za-z0-9_."]+)\s*(?:\[[^\]]*\]\s*)?([|<>*o}\]{.\/\\-]+)\s*([A-Za-z0-9_."]+)(?:\s*:\s*(.*))?$"#
    )

    private static func parseGraph(lines: [String]) -> ParsedGraph {
        var parsed = ParsedGraph()
        let nodeRegex = graphNodeDeclRegex
        let relRegex = graphRelDeclRegex

        var idx = 0
        while idx < lines.count {
            let lineNum = idx + 1
            let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)
            let lower = trimmed.lowercased()
            idx += 1

            if trimmed.isEmpty || lower.hasPrefix("'") || lower.hasPrefix("@start") || lower.hasPrefix("@end") {
                continue
            }
            if isDirectiveLine(lower) {
                parsed.directives.append(trimmed)
                continue
            }

            let nsLine = trimmed as NSString
            let fullRange = NSRange(location: 0, length: nsLine.length)

            if let m = nodeRegex.firstMatch(in: trimmed, range: fullRange), !trimmed.contains("->"), !trimmed.contains("--") {
                let kw = nsLine.substring(with: m.range(at: 1)).lowercased()
                var rest = nsLine.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
                var hasBody = false
                if rest.hasSuffix("{") {
                    hasBody = true
                    rest = String(rest.dropLast()).trimmingCharacters(in: .whitespaces)
                }
                let (id, display) = parseAliasAndDisplay(rest)
                var members: [String] = []
                if hasBody {
                    while idx < lines.count {
                        let innerTrimmed = lines[idx].trimmingCharacters(in: .whitespaces)
                        idx += 1
                        if innerTrimmed == "}" { break }
                        if !innerTrimmed.isEmpty && !innerTrimmed.hasPrefix("'") {
                            members.append(innerTrimmed)
                        }
                    }
                }
                parsed.nodes.append(GraphNodeDecl(
                    id: id,
                    keyword: kw,
                    displayName: display,
                    line: lineNum,
                    headerLine: "\(kw) \(rest)",
                    members: members,
                    hasBody: hasBody
                ))
                continue
            }

            if let m = relRegex.firstMatch(in: trimmed, range: fullRange) {
                let src = stripQuotes(nsLine.substring(with: m.range(at: 1)))
                let arrow = nsLine.substring(with: m.range(at: 2))
                let dst = stripQuotes(nsLine.substring(with: m.range(at: 3)))
                let label = (m.numberOfRanges >= 5 && m.range(at: 4).location != NSNotFound)
                    ? nsLine.substring(with: m.range(at: 4)).trimmingCharacters(in: .whitespaces)
                    : ""
                if arrow.contains("-") || arrow.contains(".") {
                    parsed.relations.append(GraphRelation(
                        source: src,
                        arrow: arrow,
                        target: dst,
                        label: label,
                        line: lineNum,
                        rawLine: trimmed
                    ))
                    continue
                }
            }

            if trimmed.contains("-->") || trimmed.contains("->") || trimmed.contains("--") || trimmed.contains("..") {
                parsed.hasUnsupportedSyntax = true
            }
            parsed.directives.append(trimmed)
        }
        return parsed
    }

    // MARK: - Helpers

    private static func isDirectiveLine(_ lowerTrimmed: String) -> Bool {
        lowerTrimmed.hasPrefix("skinparam")
            || lowerTrimmed.hasPrefix("!theme")
            || lowerTrimmed.hasPrefix("left to right")
            || lowerTrimmed.hasPrefix("top to bottom")
            || lowerTrimmed.hasPrefix("hide ")
            || lowerTrimmed.hasPrefix("show ")
            || lowerTrimmed == "autonumber"
            || lowerTrimmed.hasPrefix("autonumber ")
            || lowerTrimmed.hasPrefix("title ")
            || lowerTrimmed.hasPrefix("scale ")
    }

    private static func parseAliasAndDisplay(_ raw: String) -> (id: String, display: String?) {
        // Strip trailing stereotype <<...>> or color #...
        let cleaned = raw
            .replacingOccurrences(of: #"<<[^>]+>>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+#[0-9A-Fa-f]{3,8}\b"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)

        if let asRange = cleaned.range(of: #"\s+as\s+"#, options: [.regularExpression, .caseInsensitive]) {
            let lhs = String(cleaned[..<asRange.lowerBound]).trimmingCharacters(in: .whitespaces)
            let rhs = String(cleaned[asRange.upperBound...]).trimmingCharacters(in: .whitespaces)
            if lhs.hasPrefix("\"") {
                return (stripQuotes(rhs), stripQuotes(lhs))
            } else {
                return (stripQuotes(lhs), stripQuotes(rhs))
            }
        }
        let stripped = stripQuotes(cleaned)
        return (stripped, stripped)
    }

    private static func stripQuotes(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespaces)
        if t.count >= 2 && t.hasPrefix("\"") && t.hasSuffix("\"") {
            return String(t.dropFirst().dropLast())
        }
        return t
    }

    private static func appendStereotype(to declaration: String, stereotype: String) -> String {
        guard !stereotype.isEmpty else { return declaration }
        if declaration.contains("<<") { return declaration }
        return declaration + stereotype
    }

    private static func injectGraphStereotype(header: String, stereotype: String) -> String {
        guard !stereotype.isEmpty else { return header }
        if header.contains("<<") { return header }
        return "\(header) \(stereotype)"
    }

    private static func colorizeSequenceArrow(_ arrow: String, colorSpec: String) -> String? {
        switch arrow {
        case "->": return "-[\(colorSpec)]->"
        case "-->": return "--[\(colorSpec)]->"
        case "<-": return "<-[\(colorSpec)]-"
        case "<--": return "<--[\(colorSpec)]-"
        case "->>": return "-[\(colorSpec)]->>"
        case "-->>": return "--[\(colorSpec)]->>"
        case "<<-": return "<<-[\(colorSpec)]-"
        case "<<--": return "<<--[\(colorSpec)]-"
        default:
            if arrow.contains("--") {
                return arrow.replacingOccurrences(of: "--", with: "--[\(colorSpec)]-", options: [], range: arrow.range(of: "--"))
            }
            if arrow.contains("-") {
                return arrow.replacingOccurrences(of: "-", with: "-[\(colorSpec)]-", options: [], range: arrow.range(of: "-"))
            }
            return nil
        }
    }

    private static func colorizeGraphArrow(_ arrow: String, colorSpec: String) -> String? {
        if arrow.contains("[") { return nil }
        if let dashRange = arrow.range(of: "--") {
            var copy = arrow
            copy.replaceSubrange(dashRange, with: "-[\(colorSpec)]-")
            return copy
        }
        if let dotRange = arrow.range(of: "..") {
            var copy = arrow
            copy.replaceSubrange(dotRange, with: ".[\(colorSpec)].")
            return copy
        }
        if let singleDash = arrow.range(of: "-") {
            var copy = arrow
            copy.replaceSubrange(singleDash, with: "-[\(colorSpec)]-")
            return copy
        }
        return nil
    }

    private static func escapePlantUmlLabel(_ text: String) -> String {
        text.replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }

    private static func normalizeLines(_ source: String) -> [String] {
        source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
    }

    private static func diffSortRank(_ kind: DiagramDiffKind) -> Int {
        switch kind {
        case .added: return 0
        case .removed: return 1
        case .modified: return 2
        case .moved: return 3
        }
    }

    private static func lcsIndices(_ a: [String], _ b: [String]) -> [(Int, Int)] {
        let m = a.count
        let n = b.count
        guard m > 0 && n > 0 else { return [] }
        var dp = Array(repeating: Array(repeating: 0, count: n + 1), count: m + 1)
        for i in stride(from: m - 1, through: 0, by: -1) {
            for j in stride(from: n - 1, through: 0, by: -1) {
                if a[i] == b[j] {
                    dp[i][j] = dp[i + 1][j + 1] + 1
                } else {
                    dp[i][j] = max(dp[i + 1][j], dp[i][j + 1])
                }
            }
        }
        var pairs: [(Int, Int)] = []
        var i = 0
        var j = 0
        while i < m && j < n {
            if a[i] == b[j] {
                pairs.append((i, j))
                i += 1
                j += 1
            } else if dp[i + 1][j] >= dp[i][j + 1] {
                i += 1
            } else {
                j += 1
            }
        }
        return pairs
    }
}
