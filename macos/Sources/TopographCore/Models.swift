import Foundation

public enum DiagramDocumentMode: String, Codable, Sendable, Equatable {
    case plantUML
    case bpmn
    case mermaid
    case likeC4
    case whiteboard
    case sqlDDL
    case markdown
    case swagger
    case jsonData

    public var isDiagramFormat: Bool {
        self == .plantUML || self == .bpmn || self == .mermaid || self == .likeC4 || self == .whiteboard || self == .sqlDDL
    }

    public var supportsCompareMode: Bool {
        self == .plantUML || self == .bpmn || self == .mermaid || self == .likeC4 || self == .whiteboard || self == .sqlDDL || self == .swagger || self == .jsonData
    }

    public var isStructuredCompareMode: Bool {
        self == .sqlDDL || self == .swagger || self == .jsonData || self == .mermaid || self == .likeC4
    }

    public var displayName: String {
        switch self {
        case .plantUML: return "PlantUML"
        case .bpmn: return "BPMN 2.0"
        case .mermaid: return "Mermaid"
        case .likeC4: return "LikeC4"
        case .whiteboard: return "Whiteboard"
        case .sqlDDL: return "SQL / DBML"
        case .markdown: return "Markdown"
        case .swagger: return "OpenAPI / Swagger"
        case .jsonData: return "JSON / Data"
        }
    }
}

public enum LayoutDirection: String, CaseIterable, Sendable, Equatable, Identifiable {
    case defaultDirection = "Default"
    case topToBottom = "Top → Bottom"
    case leftToRight = "Left → Right"

    public var id: String { rawValue }
}

public enum LineRoutingType: String, CaseIterable, Sendable, Equatable, Identifiable {
    case curvedDefault = "Curved"
    case orthogonal = "Orthogonal"
    case polyline = "Polyline"

    public var id: String { rawValue }
}

public enum SequenceMessageAlignment: String, CaseIterable, Sendable, Equatable, Identifiable {
    case defaultAlign = "Auto"
    case left = "Left"
    case center = "Center"
    case right = "Right"
    case direction = "Direction"

    public var id: String { rawValue }
}

public enum SequenceLifelineStrategy: String, CaseIterable, Sendable, Equatable, Identifiable {
    case defaultStrategy = "Auto"
    case nosolid = "Dashed"
    case solid = "Solid"

    public var id: String { rawValue }
}

public enum PackageVisualStyle: String, CaseIterable, Sendable, Equatable, Identifiable {
    case defaultStyle = "Auto"
    case rectangle = "Rectangle"
    case folder = "Folder"
    case frame = "Frame"
    case node = "Node"
    case cloud = "Cloud"
    case database = "Database"

    public var id: String { rawValue }
}

public enum ComponentVisualStyle: String, CaseIterable, Sendable, Equatable, Identifiable {
    case defaultStyle = "Auto"
    case uml2 = "UML 2"
    case uml1 = "UML 1"
    case rectangle = "Rectangle"

    public var id: String { rawValue }
}

public enum ActorVisualStyle: String, CaseIterable, Sendable, Equatable, Identifiable {
    case defaultStyle = "Auto"
    case stickman = "Stickman"
    case awesome = "Awesome"
    case hollow = "Hollow"

    public var id: String { rawValue }
}

public enum ActivityConditionStyle: String, CaseIterable, Sendable, Equatable, Identifiable {
    case defaultStyle = "Auto"
    case inside = "Inside"
    case diamond = "Diamond"
    case insideDiamond = "Inside + Diamond"

    public var id: String { rawValue }
}

public struct DiagramParameters: Sendable, Equatable {
    // General — Dimensions & Scale
    public var targetWidth: Int?
    public var targetHeight: Int?
    public var scaleFactor: Double?

    // General — Layout & Routing
    public var direction: LayoutDirection = .defaultDirection
    public var lineType: LineRoutingType = .curvedDefault
    public var nodeSpacing: Int?
    public var rankSpacing: Int?
    public var padding: Int?

    // General — Theme & Effects
    public var theme: String?
    public var shadowing: Bool?
    public var monochrome: Bool?
    public var handwritten: Bool?

    // General — Colors & Typography (uppercase #RRGGBB)
    public var canvasBackgroundColor: String?
    public var elementBackgroundColor: String?
    public var elementBorderColor: String?
    public var elementBorderThickness: Double?
    public var roundCorner: Int?
    public var fontName: String?
    public var fontSize: Int?
    public var fontColor: String?
    public var arrowColor: String?
    public var arrowThickness: Double?

    // Diagram-Specific — Sequence
    public var autonumber: Bool = false
    public var hideFootbox: Bool = false
    public var sequenceMessageAlign: SequenceMessageAlignment = .defaultAlign
    public var responseMessageBelowArrow: Bool?
    public var lifelineStrategy: SequenceLifelineStrategy = .defaultStrategy
    public var boxPadding: Int?
    public var participantPadding: Int?

    // Diagram-Specific — ER & Class
    public var hideCircle: Bool = false
    public var hideEmptyMembers: Bool = false
    public var classAttributeIconSize: Int?
    public var packageStyle: PackageVisualStyle = .defaultStyle

    // Diagram-Specific — Component, Deployment & Use Case
    public var componentStyle: ComponentVisualStyle = .defaultStyle
    public var actorStyle: ActorVisualStyle = .defaultStyle

    // Diagram-Specific — Activity & State
    public var hideEmptyDescription: Bool = false
    public var conditionStyle: ActivityConditionStyle = .defaultStyle

    // Diagram-Specific — MindMap & WBS
    public var wrapWidth: Int?
    public var mindmapNodePadding: Int?
    public var mindmapNodeMargin: Int?

    public init() {}

    public var generalActiveCount: Int {
        var count = 0
        if targetWidth != nil { count += 1 }
        if targetHeight != nil { count += 1 }
        if scaleFactor != nil { count += 1 }
        if direction != .defaultDirection { count += 1 }
        if lineType != .curvedDefault { count += 1 }
        if nodeSpacing != nil { count += 1 }
        if rankSpacing != nil { count += 1 }
        if padding != nil { count += 1 }
        if let theme, !theme.isEmpty { count += 1 }
        if shadowing != nil { count += 1 }
        if monochrome != nil { count += 1 }
        if handwritten != nil { count += 1 }
        if canvasBackgroundColor != nil { count += 1 }
        if elementBackgroundColor != nil { count += 1 }
        if elementBorderColor != nil { count += 1 }
        if elementBorderThickness != nil { count += 1 }
        if roundCorner != nil { count += 1 }
        if let fontName, !fontName.isEmpty { count += 1 }
        if fontSize != nil { count += 1 }
        if fontColor != nil { count += 1 }
        if arrowColor != nil { count += 1 }
        if arrowThickness != nil { count += 1 }
        return count
    }

    public var sequenceActiveCount: Int {
        var count = 0
        if autonumber { count += 1 }
        if hideFootbox { count += 1 }
        if sequenceMessageAlign != .defaultAlign { count += 1 }
        if responseMessageBelowArrow != nil { count += 1 }
        if lifelineStrategy != .defaultStrategy { count += 1 }
        if boxPadding != nil { count += 1 }
        if participantPadding != nil { count += 1 }
        return count
    }

    public var erClassActiveCount: Int {
        var count = 0
        if hideCircle { count += 1 }
        if hideEmptyMembers { count += 1 }
        if classAttributeIconSize != nil { count += 1 }
        if packageStyle != .defaultStyle { count += 1 }
        return count
    }

    public var componentActiveCount: Int {
        var count = 0
        if componentStyle != .defaultStyle { count += 1 }
        if actorStyle != .defaultStyle { count += 1 }
        return count
    }

    public var activityStateActiveCount: Int {
        var count = 0
        if hideEmptyDescription { count += 1 }
        if conditionStyle != .defaultStyle { count += 1 }
        return count
    }

    public var mindmapActiveCount: Int {
        var count = 0
        if wrapWidth != nil { count += 1 }
        if mindmapNodePadding != nil { count += 1 }
        if mindmapNodeMargin != nil { count += 1 }
        return count
    }

    public mutating func resetSequence() {
        autonumber = false
        hideFootbox = false
        sequenceMessageAlign = .defaultAlign
        responseMessageBelowArrow = nil
        lifelineStrategy = .defaultStrategy
        boxPadding = nil
        participantPadding = nil
    }

    public mutating func resetERClass() {
        hideCircle = false
        hideEmptyMembers = false
        classAttributeIconSize = nil
        packageStyle = .defaultStyle
    }

    public mutating func resetComponentDeployment() {
        componentStyle = .defaultStyle
        actorStyle = .defaultStyle
    }

    public mutating func resetActivityState() {
        hideEmptyDescription = false
        conditionStyle = .defaultStyle
    }

    public mutating func resetMindmap() {
        wrapWidth = nil
        mindmapNodePadding = nil
        mindmapNodeMargin = nil
    }

    public var hasAnyCustomValue: Bool {
        generalActiveCount > 0
            || sequenceActiveCount > 0
            || erClassActiveCount > 0
            || componentActiveCount > 0
            || activityStateActiveCount > 0
            || mindmapActiveCount > 0
    }
}

public struct DiagramSyntaxError: Sendable, Equatable {
    public let line: Int
    public let message: String

    public init(line: Int, message: String) {
        self.line = line
        self.message = message
    }
}

public struct RenderResult: Sendable, Equatable {
    public let svgData: Data
    public let svgString: String
    public let diagramWidth: Int
    public let diagramHeight: Int
    public let diagramDescription: String?
    public let syntaxError: DiagramSyntaxError?
    public let renderDurationMs: Int
    public let sourceLineOffset: Int

    public init(
        svgData: Data,
        svgString: String,
        diagramWidth: Int,
        diagramHeight: Int,
        diagramDescription: String?,
        syntaxError: DiagramSyntaxError?,
        renderDurationMs: Int,
        sourceLineOffset: Int = 0
    ) {
        self.svgData = svgData
        self.svgString = svgString
        self.diagramWidth = diagramWidth
        self.diagramHeight = diagramHeight
        self.diagramDescription = diagramDescription
        self.syntaxError = syntaxError
        self.renderDurationMs = renderDurationMs
        self.sourceLineOffset = sourceLineOffset
    }
}

public enum JPEGSizingMode: Sendable, Equatable {
    case scaleMultiplier(Double)
    case customPixelWidth(Int)
}

public struct JPEGExportOptions: Sendable, Equatable {
    public var sizingMode: JPEGSizingMode
    public var quality: Double
    public var backgroundColorHex: String

    public init(
        sizingMode: JPEGSizingMode = .scaleMultiplier(3.0),
        quality: Double = 0.95,
        backgroundColorHex: String = "#FFFFFF"
    ) {
        self.sizingMode = sizingMode
        self.quality = quality
        self.backgroundColorHex = backgroundColorHex
    }
}

public struct JPEGExportResult: Sendable, Equatable {
    public let jpegData: Data
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let effectiveDPI: Int

    public init(jpegData: Data, pixelWidth: Int, pixelHeight: Int, effectiveDPI: Int) {
        self.jpegData = jpegData
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.effectiveDPI = effectiveDPI
    }
}

public struct PNGExportResult: Sendable, Equatable {
    public let pngData: Data
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let effectiveDPI: Int

    public init(pngData: Data, pixelWidth: Int, pixelHeight: Int, effectiveDPI: Int) {
        self.pngData = pngData
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.effectiveDPI = effectiveDPI
    }
}

public enum PlantUMLCatalog {
    public static let availableThemes: [String] = [
        "plain", "cerulean", "cerulean-outline", "blueprint", "carbon-gray",
        "aws-orange", "black-knight", "bluegray", "cloudscape-design",
        "crt-amber", "crt-green", "cyborg", "hacker", "lightgray", "mars",
        "materia", "metal", "mimeograph", "minty", "mono",
        "reddress-darkblue", "sandstone", "silver", "sketchy",
        "sketchy-outline", "spacelab", "superhero", "toy", "united", "vibrant"
    ]

    public static let availableFonts: [String] = [
        "Helvetica Neue",
        "SF Pro Display",
        "Menlo",
        "Georgia",
        "Arial",
        "Courier New",
        "Avenir Next"
    ]
}

public struct StarterTemplate: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let subtitle: String
    public let code: String

    public init(id: String, name: String, subtitle: String, code: String) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.code = code
    }

    public static let all: [StarterTemplate] = TemplateStore.factoryBuiltIns.map { tpl in
        StarterTemplate(id: tpl.id, name: tpl.name, subtitle: tpl.kind.rawValue, code: tpl.code)
    }
}
