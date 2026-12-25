import SwiftUI
import TopographCore

enum AppFileTypeCategory: String, CaseIterable, Identifiable {
    case plantUML
    case bpmn
    case mermaid
    case likeC4
    case whiteboard
    case sql
    case dbml
    case markdown
    case json
    case http

    var id: String { rawValue }

    var title: String {
        switch self {
        case .plantUML: return "PlantUML"
        case .bpmn: return "BPMN 2.0"
        case .mermaid: return "Mermaid"
        case .likeC4: return "LikeC4"
        case .whiteboard: return "Whiteboard"
        case .sql: return "SQL"
        case .dbml: return "DBML"
        case .markdown: return "Markdown"
        case .json: return "JSON / YAML"
        case .http: return "HTTP"
        }
    }

    var extensionLabel: String {
        switch self {
        case .plantUML: return ".puml"
        case .bpmn: return ".bpmn"
        case .mermaid: return ".mmd"
        case .likeC4: return ".c4"
        case .whiteboard: return ".drawio"
        case .sql: return ".sql"
        case .dbml: return ".dbml"
        case .markdown: return ".md"
        case .json: return ".json • .yaml"
        case .http: return ".http"
        }
    }

    var systemImage: String {
        switch self {
        case .plantUML: return "point.3.connected.trianglepath.dotted"
        case .bpmn: return "rectangle.connected.to.line.below"
        case .mermaid: return "waveform.path.ecg"
        case .likeC4: return "cube.transparent"
        case .whiteboard: return "square.on.circle"
        case .sql: return "cylinder.split.1x2"
        case .dbml: return "tablecells.badge.ellipsis"
        case .markdown: return "doc.richtext"
        case .json: return "curlybraces"
        case .http: return "network"
        }
    }

    var blankLabel: String {
        switch self {
        case .plantUML: return "Blank PlantUML (.puml)"
        case .bpmn: return "Blank BPMN 2.0 (.bpmn)"
        case .mermaid: return "Blank Mermaid (.mmd)"
        case .likeC4: return "Blank LikeC4 Model (.c4)"
        case .whiteboard: return "Blank Whiteboard (.drawio)"
        case .sql: return "Blank SQL DDL (.sql)"
        case .dbml: return "Blank DBML (.dbml)"
        case .markdown: return "Blank Markdown (.md)"
        case .json: return "Blank JSON (.json)"
        case .http: return "Blank HTTP Requests (.http)"
        }
    }

    var defaultDiagramKind: DiagramKind {
        switch self {
        case .plantUML: return .sequence
        case .bpmn: return .bpmn
        case .mermaid: return .mermaid
        case .likeC4: return .likeC4
        case .whiteboard: return .whiteboard
        case .sql: return .sqlDDL
        case .dbml: return .dbml
        case .markdown: return .markdown
        case .json: return .jsonData
        case .http: return .httpRequest
        }
    }

    func iconColor(theme: StudioThemeColors) -> Color {
        switch self {
        case .plantUML: return theme.accent
        case .bpmn: return theme.isDark ? theme.accentAmber : .teal
        case .mermaid: return theme.isDark ? .pink : .pink
        case .likeC4: return theme.isDark ? .indigo : .indigo
        case .whiteboard: return theme.isDark ? .orange : .indigo
        case .sql: return theme.isDark ? .cyan : .blue
        case .dbml: return theme.isDark ? .cyan : .blue
        case .markdown: return theme.isDark ? .indigo : .purple
        case .json: return theme.isDark ? .teal : .cyan
        case .http: return theme.isDark ? .mint : .green
        }
    }

    func matches(_ kind: DiagramKind) -> Bool {
        switch self {
        case .plantUML: return kind.documentMode == .plantUML
        case .bpmn: return kind == .bpmn
        case .mermaid: return kind == .mermaid
        case .likeC4: return kind == .likeC4
        case .whiteboard: return kind == .whiteboard
        case .sql: return kind == .sqlDDL
        case .dbml: return kind == .dbml
        case .markdown: return kind == .markdown
        case .json: return kind == .jsonData
        case .http: return kind == .httpRequest
        }
    }

    @MainActor
    func createBlank(using viewModel: StudioViewModel) {
        switch self {
        case .plantUML: viewModel.createBlankDiagram()
        case .bpmn: viewModel.createBlankBPMNDiagram()
        case .mermaid: viewModel.createBlankMermaidDiagram()
        case .likeC4: viewModel.createBlankLikeC4Diagram()
        case .whiteboard: viewModel.createBlankWhiteboardDiagram()
        case .sql: viewModel.createBlankSQLDDLDiagram()
        case .dbml: viewModel.createBlankDBMLDiagram()
        case .markdown: viewModel.createBlankMarkdownDocument()
        case .json: viewModel.createBlankJSONDocument()
        case .http: viewModel.createBlankHTTPDocument()
        }
    }

    static func sampleLabel(for kind: DiagramKind) -> String {
        switch kind {
        case .bpmn: return "Sample BPMN 2.0 XML"
        case .mermaid: return "Sample Mermaid Diagram"
        case .likeC4: return "Sample LikeC4 C4 Architecture"
        case .whiteboard: return "Sample Whiteboard XML (.drawio)"
        case .sqlDDL: return "Sample SQL DDL"
        case .dbml: return "Sample DBML Schema"
        case .markdown: return "Sample Markdown"
        case .jsonData: return "Sample JSON"
        case .httpRequest: return "Sample HTTP Requests"
        default: return "Sample PlantUML Code"
        }
    }
}
