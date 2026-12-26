import Foundation

public enum CompareLens: String, CaseIterable, Identifiable, Sendable, Codable {
    case diff = "diff"
    case onion = "onion"
    case swipe = "swipe"
    case split = "split"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .diff: return "Diff"
        case .onion: return "Onion"
        case .swipe: return "Swipe"
        case .split: return "Split"
        }
    }
}

public enum CompareStrategy: String, Sendable, Codable, Equatable {
    case bpmnSemanticOverlay = "bpmnSemanticOverlay"
    case plantUmlUnifiedGraph = "plantUmlUnifiedGraph"
    case plantUmlSvgOverlay = "plantUmlSvgOverlay"
    case whiteboardSvgOverlay = "whiteboardSvgOverlay"
    case sqlSchemaDiff = "sqlSchemaDiff"
    case openApiDiff = "openApiDiff"
    case jsonDataDiff = "jsonDataDiff"
    case mermaidStructuralDiff = "mermaidStructuralDiff"
    case likeC4StructuralDiff = "likeC4StructuralDiff"

    public var displayName: String {
        switch self {
        case .bpmnSemanticOverlay: return "BPMN Coordinate Overlay"
        case .plantUmlUnifiedGraph: return "Unified Diff Graph"
        case .plantUmlSvgOverlay: return "Aligned SVG Overlay"
        case .whiteboardSvgOverlay: return "Whiteboard Visual Overlay"
        case .sqlSchemaDiff: return "SQL / DBML Schema Diff"
        case .openApiDiff: return "OpenAPI Contract Diff"
        case .jsonDataDiff: return "Structured Data Diff"
        case .mermaidStructuralDiff: return "Mermaid Structural Diff"
        case .likeC4StructuralDiff: return "LikeC4 Structural Diff"
        }
    }
}

public enum CompareSourceKind: String, Sendable, Codable, Equatable {
    case activeDocument = "activeDocument"
    case file = "file"
    case savedOnDisk = "savedOnDisk"
    case pastedSnapshot = "pastedSnapshot"
    case capturedSnapshot = "capturedSnapshot"
    case gitRevision = "gitRevision"
}

public struct CompareSideDescriptor: Sendable, Equatable {
    public let kind: CompareSourceKind
    public let label: String
    public let fileURL: URL?
    public let canonicalPath: String?

    public init(
        kind: CompareSourceKind,
        label: String,
        fileURL: URL? = nil,
        canonicalPath: String? = nil
    ) {
        self.kind = kind
        self.label = label
        self.fileURL = fileURL
        self.canonicalPath = canonicalPath
    }
}

public enum DiagramDiffKind: String, CaseIterable, Identifiable, Sendable, Codable {
    case added = "added"
    case removed = "removed"
    case modified = "modified"
    case moved = "moved"

    public var id: String { rawValue }

    public var badgeSymbol: String {
        switch self {
        case .added: return "+"
        case .removed: return "−"
        case .modified: return "~"
        case .moved: return "↔"
        }
    }

    public var displayTitle: String {
        switch self {
        case .added: return "Added"
        case .removed: return "Removed"
        case .modified: return "Modified"
        case .moved: return "Moved"
        }
    }
}

public struct DiagramPropertyDiff: Sendable, Equatable, Codable {
    public let field: String
    public let beforeValue: String?
    public let afterValue: String?

    public init(field: String, beforeValue: String?, afterValue: String?) {
        self.field = field
        self.beforeValue = beforeValue
        self.afterValue = afterValue
    }
}

public struct DiagramPoint: Sendable, Equatable, Codable {
    public let x: Double
    public let y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

public struct DiagramRect: Sendable, Equatable, Codable {
    public let x: Double
    public let y: Double
    public let width: Double
    public let height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var center: DiagramPoint {
        DiagramPoint(x: x + width / 2.0, y: y + height / 2.0)
    }
}

public struct DiagramDiffItem: Identifiable, Sendable, Equatable, Codable {
    public let id: String
    public let kind: DiagramDiffKind
    public let elementType: String
    public let label: String
    public let summary: String
    public let baseElementId: String?
    public let targetElementId: String?
    public let propertyDiffs: [DiagramPropertyDiff]
    public let baseLine: Int?
    public let targetLine: Int?
    public let baseBounds: DiagramRect?
    public let targetBounds: DiagramRect?
    public let hasLayoutShift: Bool
    public let shiftDx: Double
    public let shiftDy: Double

    public init(
        id: String,
        kind: DiagramDiffKind,
        elementType: String,
        label: String,
        summary: String,
        baseElementId: String? = nil,
        targetElementId: String? = nil,
        propertyDiffs: [DiagramPropertyDiff] = [],
        baseLine: Int? = nil,
        targetLine: Int? = nil,
        baseBounds: DiagramRect? = nil,
        targetBounds: DiagramRect? = nil,
        hasLayoutShift: Bool = false,
        shiftDx: Double = 0,
        shiftDy: Double = 0
    ) {
        self.id = id
        self.kind = kind
        self.elementType = elementType
        self.label = label
        self.summary = summary
        self.baseElementId = baseElementId
        self.targetElementId = targetElementId
        self.propertyDiffs = propertyDiffs
        self.baseLine = baseLine
        self.targetLine = targetLine
        self.baseBounds = baseBounds
        self.targetBounds = targetBounds
        self.hasLayoutShift = hasLayoutShift
        self.shiftDx = shiftDx
        self.shiftDy = shiftDy
    }
}

public struct DiagramDiffCounts: Sendable, Equatable, Codable {
    public let added: Int
    public let removed: Int
    public let modified: Int
    public let moved: Int
    public let unchanged: Int

    public init(added: Int, removed: Int, modified: Int, moved: Int, unchanged: Int) {
        self.added = added
        self.removed = removed
        self.modified = modified
        self.moved = moved
        self.unchanged = unchanged
    }

    public var totalChanges: Int {
        added + removed + modified + moved
    }
}

public struct DiagramDiffReport: Sendable, Equatable, Codable {
    public let format: DiagramDocumentMode
    public let strategy: CompareStrategy
    public let alignOffsetX: Double
    public let alignOffsetY: Double
    public let counts: DiagramDiffCounts
    public let items: [DiagramDiffItem]
    public let unchangedBaseIds: [String]
    public let unchangedTargetIds: [String]
    public let matchedIdPairs: [String: String]
    public let warnings: [String]

    public init(
        format: DiagramDocumentMode,
        strategy: CompareStrategy,
        alignOffsetX: Double = 0,
        alignOffsetY: Double = 0,
        counts: DiagramDiffCounts,
        items: [DiagramDiffItem],
        unchangedBaseIds: [String] = [],
        unchangedTargetIds: [String] = [],
        matchedIdPairs: [String: String] = [:],
        warnings: [String] = []
    ) {
        self.format = format
        self.strategy = strategy
        self.alignOffsetX = alignOffsetX
        self.alignOffsetY = alignOffsetY
        self.counts = counts
        self.items = items
        self.unchangedBaseIds = unchangedBaseIds
        self.unchangedTargetIds = unchangedTargetIds
        self.matchedIdPairs = matchedIdPairs
        self.warnings = warnings
    }

    public func withStrategy(_ newStrategy: CompareStrategy, appendingWarning warning: String? = nil) -> DiagramDiffReport {
        var nextWarnings = warnings
        if let warning, !warning.isEmpty, !nextWarnings.contains(warning) {
            nextWarnings.append(warning)
        }
        return DiagramDiffReport(
            format: format,
            strategy: newStrategy,
            alignOffsetX: alignOffsetX,
            alignOffsetY: alignOffsetY,
            counts: counts,
            items: items,
            unchangedBaseIds: unchangedBaseIds,
            unchangedTargetIds: unchangedTargetIds,
            matchedIdPairs: matchedIdPairs,
            warnings: nextWarnings
        )
    }
}

public struct PlantUMLMergeResult: Sendable, Equatable {
    public let report: DiagramDiffReport
    public let mergedSource: String?
    public let canUseUnifiedGraph: Bool
    public let fallbackReason: String?

    public init(
        report: DiagramDiffReport,
        mergedSource: String?,
        canUseUnifiedGraph: Bool,
        fallbackReason: String? = nil
    ) {
        self.report = report
        self.mergedSource = mergedSource
        self.canUseUnifiedGraph = canUseUnifiedGraph
        self.fallbackReason = fallbackReason
    }
}
