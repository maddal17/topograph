import AppKit
import TopographCore
import SwiftUI

private enum WhiteboardFormatTab: String, CaseIterable, Identifiable {
    case style = "Style"
    case text = "Text"
    case arrange = "Arrange"

    var id: String { rawValue }
}

private enum DiagramParamGroup: String, CaseIterable, Identifiable {
    case sequence = "Sequence"
    case erClass = "ER & Class"
    case componentDeployment = "Component & Deployment"
    case activityState = "Activity & State"
    case mindmapWBS = "MindMap & WBS"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .sequence: return "arrow.left.and.right"
        case .erClass: return "tablecells"
        case .componentDeployment: return "shippingbox"
        case .activityState: return "arrow.triangle.branch"
        case .mindmapWBS: return "list.bullet.indent"
        }
    }
}

struct InspectorPanelView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var expandedDiagramGroups: Set<DiagramParamGroup> = []
    @State private var whiteboardFormatTab: WhiteboardFormatTab = .style

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private func paramsBinding<Value>(
        get: @escaping (DiagramParameters) -> Value,
        set: @escaping (inout DiagramParameters, Value) -> Void
    ) -> Binding<Value> {
        Binding<Value>(
            get: { get(viewModel.params) },
            set: { newValue in
                var copy = viewModel.params
                set(&copy, newValue)
                viewModel.updateParamsFromInspector(copy)
            }
        )
    }

    var body: some View {
        Group {
            if viewModel.isCompareModeActive {
                CompareDiffInspectorView(viewModel: viewModel)
            } else {
                VStack(spacing: 0) {
                    HStack(spacing: 6) {
                        Picker("Inspector Tab", selection: $viewModel.inspectorPanelTab) {
                            Text("Inspector").tag(InspectorPanelTab.inspector)
                            let cnt = viewModel.openReviewCountForActiveFile
                            Text(cnt > 0 ? "Comments (\(cnt))" : "Comments").tag(InspectorPanelTab.reviews)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .controlSize(.small)

                        Button {
                            viewModel.toggleParamsPane()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(theme.secondaryText)
                                .frame(width: 22, height: 22)
                                .background(theme.controlBackground.opacity(0.6))
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                        }
                        .buttonStyle(.plain)
                        .help("Close panel (⌘3)")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(theme.toolbarBackground)

                    Rectangle().fill(theme.hairline).frame(height: 1)

                    if viewModel.inspectorPanelTab == .reviews {
                        ReviewAnnotationsPanelView(viewModel: viewModel)
                    } else {
                        switch viewModel.documentMode {
                        case .bpmn:
                            bpmnInspectorView
                        case .whiteboard:
                            whiteboardInspectorView
                        case .sqlDDL:
                            SQLDDLInspectorView(viewModel: viewModel)
                        case .jsonData:
                            jsonDataInspectorView
                        case .plantUML:
                            plantUMLInspectorView
                        case .markdown:
                            MarkdownOutlineInspectorView(viewModel: viewModel)
                        case .swagger, .mermaid, .likeC4:
                            documentSummaryInspectorView
                        }
                        LocalReferencesInspectorSection(viewModel: viewModel)
                    }
                }
            }
        }
        .frame(minWidth: 260, maxWidth: .infinity)
        .background(theme.inspectorBackground)
    }

    private var jsonDataInspectorView: some View {
        let flavor = viewModel.jsonDataFlavor
        return VStack(spacing: 0) {
            HStack {
                Label(
                    theme.isBlueprint ? "\(flavor.badgeLabel) // DATA" : "\(flavor.displayName) Inspector",
                    systemImage: flavor == .http ? "network" : "curlybraces"
                )
                .font(theme.isBlueprint ? .system(size: 12, weight: .bold, design: .monospaced) : .headline)
                .foregroundStyle(theme.primaryText)
                Spacer()
                Text(flavor.badgeLabel)
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(theme.accent.opacity(0.16))
                    .foregroundColor(theme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(theme.toolbarBackground)

            Rectangle().fill(theme.hairline).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if flavor.supportsJSONFormatting || flavor == .yaml {
                        GeneralSubgroupCard(title: "Quick Actions", theme: theme) {
                            VStack(alignment: .leading, spacing: 8) {
                                if flavor.supportsJSONFormatting {
                                    HStack(spacing: 8) {
                                        Button("Pretty Format") { viewModel.runJSONDataAction("format") }
                                            .controlSize(.small)
                                            .frame(maxWidth: .infinity)
                                        Button("Minify") { viewModel.runJSONDataAction("minify") }
                                            .controlSize(.small)
                                            .frame(maxWidth: .infinity)
                                    }
                                }
                                HStack(spacing: 8) {
                                    Button("Sort Keys") { viewModel.runJSONDataAction("sortKeys") }
                                        .controlSize(.small)
                                        .frame(maxWidth: .infinity)
                                    Button(flavor == .yaml ? "Convert → JSON" : "Convert → YAML") {
                                        viewModel.runJSONDataAction("convertFormat")
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                    .frame(maxWidth: .infinity)
                                }
                            }
                        }
                    }

                    GeneralSubgroupCard(title: "Document Status", theme: theme) {
                        VStack(alignment: .leading, spacing: 6) {
                            summaryRow("Format", value: flavor.displayName)
                            summaryRow("File", value: viewModel.currentFileURL?.lastPathComponent ?? viewModel.defaultUntitledFilename)
                            summaryRow("Nodes", value: "\(viewModel.jsonDataNodeCount)")
                            summaryRow("Lines", value: "\(viewModel.lineCount)")
                        }
                    }
                }
                .padding(14)
            }
        }
    }

    private var documentSummaryInspectorView: some View {
        let isSwagger = viewModel.documentMode == .swagger
        let lineCount = viewModel.lineCount
        return VStack(spacing: 0) {
            HStack {
                Label(
                    isSwagger
                        ? (theme.isBlueprint ? "OPENAPI // SPEC" : "Swagger / OpenAPI")
                        : (theme.isBlueprint ? "MARKDOWN // DOC" : "Markdown Document"),
                    systemImage: isSwagger ? "curlybraces.square" : "doc.richtext"
                )
                .font(theme.isBlueprint ? .system(size: 12, weight: .bold, design: .monospaced) : .headline)
                .foregroundStyle(theme.primaryText)
                Spacer()
                Text(isSwagger ? "WEBVIEW" : "READER")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(theme.accent.opacity(0.16))
                    .foregroundColor(theme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(theme.toolbarBackground)

            Rectangle().fill(theme.hairline).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    GeneralSubgroupCard(title: "Document Status", theme: theme) {
                        VStack(alignment: .leading, spacing: 6) {
                            summaryRow("Format", value: isSwagger ? "Swagger / OpenAPI" : "GitHub Markdown")
                            summaryRow("File", value: viewModel.currentFileURL?.lastPathComponent ?? viewModel.defaultUntitledFilename)
                            summaryRow("Lines", value: "\(lineCount)")
                            if isSwagger {
                                if let title = viewModel.swaggerSpecTitle, !title.isEmpty {
                                    summaryRow("API Title", value: title)
                                }
                                summaryRow("Endpoints", value: "\(viewModel.swaggerEndpointCount)")
                            } else {
                                summaryRow("Words", value: "\(viewModel.markdownWordCount)")
                            }
                        }
                    }
                }
                .padding(14)
            }
        }
    }

    private func summaryRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private var whiteboardInspectorView: some View {
        let wb = viewModel.whiteboardInspectorState
        let hasSelection = wb.selectionCount > 0
        return VStack(spacing: 0) {
            HStack {
                Label(hasSelection ? "Format (\(wb.selectionCount))" : "Diagram Format", systemImage: "square.on.circle")
                    .font(.headline)
                    .foregroundStyle(theme.primaryText)
                Spacer()
                Text("DRAW.IO")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(theme.accent.opacity(0.16))
                    .foregroundColor(theme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(theme.toolbarBackground)

            Rectangle().fill(theme.hairline).frame(height: 1)

            if hasSelection {
                Picker("Format Tab", selection: $whiteboardFormatTab) {
                    ForEach(WhiteboardFormatTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(theme.toolbarBackground.opacity(0.6))

                Rectangle().fill(theme.hairline).frame(height: 1)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !hasSelection {
                        whiteboardDiagramOptionsContent(wb)
                    } else {
                        switch whiteboardFormatTab {
                        case .style:
                            whiteboardStyleTabContent(wb)
                        case .text:
                            whiteboardTextTabContent(wb)
                        case .arrange:
                            whiteboardArrangeTabContent(wb)
                        }
                    }
                }
                .padding(14)
            }
        }
    }

    @ViewBuilder
    private func whiteboardDiagramOptionsContent(_ wb: WhiteboardInspectorState) -> some View {
        GeneralSubgroupCard(title: "View & Grid", theme: theme) {
            VStack(alignment: .leading, spacing: 10) {
                Toggle("Show Grid", isOn: Binding(
                    get: { wb.canvas.gridEnabled },
                    set: { viewModel.runWhiteboardAction("setCanvasOption", value: ["gridEnabled": $0]) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)

                HStack {
                    Text("Grid Size")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("Grid Size", selection: Binding(
                        get: { Int(wb.canvas.gridSize) },
                        set: { viewModel.runWhiteboardAction("setCanvasOption", value: ["gridSize": $0]) }
                    )) {
                        Text("10px").tag(10)
                        Text("15px").tag(15)
                        Text("20px").tag(20)
                        Text("25px").tag(25)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 175)
                }

                Toggle("Snap to Grid", isOn: Binding(
                    get: { wb.canvas.snapToGrid },
                    set: { viewModel.runWhiteboardAction("setCanvasOption", value: ["snapToGrid": $0]) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)

                Toggle("Smart Alignment Guides", isOn: Binding(
                    get: { wb.canvas.guidesEnabled },
                    set: { viewModel.runWhiteboardAction("setCanvasOption", value: ["guidesEnabled": $0]) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)

                Toggle("Page View Frame", isOn: Binding(
                    get: { wb.canvas.pageView },
                    set: { viewModel.runWhiteboardAction("setCanvasOption", value: ["pageView": $0]) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)
            }
        }

        GeneralSubgroupCard(title: "Apply Diagram Theme", theme: theme) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                whiteboardThemeButton("Clean Minimal", fill: "#FFFFFF", stroke: "#475569", key: "minimal")
                whiteboardThemeButton("Sky Blueprint", fill: "#EFF6FF", stroke: "#2563EB", key: "sky")
                whiteboardThemeButton("Warm Arch", fill: "#FFFBEB", stroke: "#D97706", key: "warm")
                whiteboardThemeButton("Monochrome", fill: "#F8FAFC", stroke: "#0F172A", key: "monochrome")
            }
        }

        GeneralSubgroupCard(title: "Canvas Actions", theme: theme) {
            HStack(spacing: 8) {
                Button("Fit to View") {
                    viewModel.runWhiteboardAction("fitToView")
                }
                .controlSize(.small)
                Button("Select All") {
                    viewModel.runWhiteboardAction("selectAll")
                }
                .controlSize(.small)
                Spacer()
            }
        }

        GeneralSubgroupCard(title: "Whiteboard Status", theme: theme) {
            VStack(alignment: .leading, spacing: 6) {
                summaryRow("Format", value: "draw.io / Topograph XML")
                summaryRow("Items", value: "\(viewModel.whiteboardElementCount)")
                if viewModel.diagramPixelSize != .zero {
                    summaryRow("Bounds", value: "\(Int(viewModel.diagramPixelSize.width)) × \(Int(viewModel.diagramPixelSize.height)) px")
                }
                summaryRow("Zoom", value: "\(viewModel.zoomPercent)%")
            }
        }
    }

    private func whiteboardThemeButton(_ title: String, fill: String, stroke: String, key: String) -> some View {
        Button {
            viewModel.runWhiteboardAction("applyThemePreset", value: key)
        } label: {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 3)
                    .fill(ColorHelpers.color(fromHex: fill))
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(ColorHelpers.color(fromHex: stroke), lineWidth: 1.5))
                    .frame(width: 14, height: 14)
                Text(title)
                    .font(.caption.weight(.medium))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(theme.controlBackground)
            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius).stroke(theme.hairline, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
    }

    @ViewBuilder
    private func whiteboardStyleTabContent(_ wb: WhiteboardInspectorState) -> some View {
        GeneralSubgroupCard(title: "Quick Styles", theme: theme) {
            WhiteboardQuickStyleStrip(theme: theme) { fill, stroke, font in
                viewModel.applyWhiteboardStyle([
                    "fillColor": fill,
                    "strokeColor": stroke,
                    "fontColor": font
                ])
            }
        }

        if wb.hasVertex {
            GeneralSubgroupCard(title: "Fill & Gradient", theme: theme) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Toggle("Fill", isOn: Binding(
                            get: { wb.hasFill },
                            set: { viewModel.applyWhiteboardStyle(["fillColor": $0 ? (wb.fillColor == "none" ? "#ffffff" : wb.fillColor) : "none"]) }
                        ))
                        .toggleStyle(.checkbox)

                        Spacer()

                        if wb.hasFill {
                            ColorPicker("", selection: Binding(
                                get: { ColorHelpers.color(fromHex: wb.fillColor) },
                                set: { viewModel.applyWhiteboardStyle(["fillColor": ColorHelpers.hexString(from: $0)]) }
                            ), supportsOpacity: false)
                            .labelsHidden()
                        }
                    }

                    if wb.hasFill {
                        WhiteboardColorSwatchGrid(
                            colors: ["#ffffff", "#f8fafc", "#eff6ff", "#ecfdf5", "#fffbeb", "#fef9c3", "#fef2f2", "#f5f3ff", "#e2e8f0", "#1e293b"],
                            selectedHex: wb.fillColor
                        ) { hex in
                            viewModel.applyWhiteboardStyle(["fillColor": hex])
                        }

                        HStack {
                            Toggle("Gradient", isOn: Binding(
                                get: { wb.hasGradient },
                                set: { viewModel.applyWhiteboardStyle(["gradientColor": $0 ? "#dbeafe" : ""]) }
                            ))
                            .toggleStyle(.checkbox)
                            Spacer()
                            if wb.hasGradient {
                                ColorPicker("", selection: Binding(
                                    get: { ColorHelpers.color(fromHex: wb.gradientColor.isEmpty ? "#dbeafe" : wb.gradientColor) },
                                    set: { viewModel.applyWhiteboardStyle(["gradientColor": ColorHelpers.hexString(from: $0)]) }
                                ), supportsOpacity: false)
                                .labelsHidden()
                            }
                        }
                    }

                    HStack {
                        Text("Opacity")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Slider(value: Binding(
                            get: { wb.opacity },
                            set: { viewModel.applyWhiteboardStyle(["opacity": Int($0.rounded())]) }
                        ), in: 10...100, step: 5)
                        .controlSize(.small)
                        Text("\(Int(wb.opacity))%")
                            .font(.caption.monospacedDigit())
                            .frame(width: 36, alignment: .trailing)
                    }
                }
            }
        }

        GeneralSubgroupCard(title: "Line & Border", theme: theme) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Toggle("Line", isOn: Binding(
                        get: { wb.hasStroke },
                        set: { viewModel.applyWhiteboardStyle(["strokeColor": $0 ? (wb.strokeColor == "none" ? "#475569" : wb.strokeColor) : "none"]) }
                    ))
                    .toggleStyle(.checkbox)

                    Spacer()

                    if wb.hasStroke {
                        ColorPicker("", selection: Binding(
                            get: { ColorHelpers.color(fromHex: wb.strokeColor) },
                            set: { viewModel.applyWhiteboardStyle(["strokeColor": ColorHelpers.hexString(from: $0)]) }
                        ), supportsOpacity: false)
                        .labelsHidden()
                    }
                }

                if wb.hasStroke {
                    WhiteboardColorSwatchGrid(
                        colors: ["#0f172a", "#475569", "#94a3b8", "#2563eb", "#16a34a", "#d97706", "#dc2626", "#7c3aed", "#db2777", "#ffffff"],
                        selectedHex: wb.strokeColor
                    ) { hex in
                        viewModel.applyWhiteboardStyle(["strokeColor": hex])
                    }

                    HStack {
                        Text("Width")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("Width", selection: Binding(
                            get: { wb.strokeWidth },
                            set: { viewModel.applyWhiteboardStyle(["strokeWidth": $0]) }
                        )) {
                            Text("1").tag(1.0)
                            Text("1.5").tag(1.5)
                            Text("2").tag(2.0)
                            Text("3").tag(3.0)
                            Text("4").tag(4.0)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 175)
                    }

                    HStack {
                        Text("Pattern")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("Pattern", selection: Binding(
                            get: { wb.dashStyle },
                            set: { viewModel.applyWhiteboardStyle(["dashStyle": $0]) }
                        )) {
                            Text("Solid").tag("solid")
                            Text("Dashed").tag("dashed")
                            Text("Dotted").tag("dotted")
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 175)
                    }
                }
            }
        }

        if wb.hasVertex {
            GeneralSubgroupCard(title: "Shape Effects", theme: theme) {
                VStack(alignment: .leading, spacing: 8) {
                    Toggle("Rounded Corners", isOn: Binding(
                        get: { wb.rounded },
                        set: { viewModel.applyWhiteboardStyle(["rounded": $0]) }
                    ))
                    .toggleStyle(.checkbox)

                    if wb.rounded {
                        HStack {
                            Text("Radius")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Slider(value: Binding(
                                get: { wb.arcSize },
                                set: { viewModel.applyWhiteboardStyle(["arcSize": Int($0.rounded())]) }
                            ), in: 2...50, step: 2)
                            .controlSize(.small)
                            Text("\(Int(wb.arcSize))%")
                                .font(.caption.monospacedDigit())
                                .frame(width: 34, alignment: .trailing)
                        }
                    }

                    Toggle("Drop Shadow", isOn: Binding(
                        get: { wb.shadow },
                        set: { viewModel.applyWhiteboardStyle(["shadow": $0]) }
                    ))
                    .toggleStyle(.checkbox)
                }
            }
        }

        if wb.hasEdge {
            GeneralSubgroupCard(title: "Connector Style", theme: theme) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Waypoints")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("Route", selection: Binding(
                            get: { wb.edgeRoute },
                            set: { viewModel.applyWhiteboardStyle(["edgeRoute": $0]) }
                        )) {
                            Text("Elbow").tag("orthogonal")
                            Text("Straight").tag("straight")
                            Text("Curved").tag("curved")
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 175)
                    }

                    Toggle("Rounded Elbows", isOn: Binding(
                        get: { wb.edgeRounded },
                        set: { viewModel.applyWhiteboardStyle(["edgeRounded": $0]) }
                    ))
                    .toggleStyle(.checkbox)

                    HStack {
                        Text("Line Start")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("Start Arrow", selection: Binding(
                            get: { wb.startArrow },
                            set: { viewModel.applyWhiteboardStyle(["startArrow": $0]) }
                        )) {
                            Text("None").tag("none")
                            Text("Classic").tag("classic")
                            Text("Block").tag("block")
                            Text("Open").tag("open")
                            Text("Diamond").tag("diamond")
                            Text("Circle").tag("oval")
                        }
                        .labelsHidden()
                        .frame(width: 120)
                    }

                    HStack {
                        Text("Line End")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("End Arrow", selection: Binding(
                            get: { wb.endArrow },
                            set: { viewModel.applyWhiteboardStyle(["endArrow": $0]) }
                        )) {
                            Text("Classic").tag("classic")
                            Text("Block").tag("block")
                            Text("Open").tag("open")
                            Text("Diamond").tag("diamond")
                            Text("Circle").tag("oval")
                            Text("None").tag("none")
                        }
                        .labelsHidden()
                        .frame(width: 120)
                    }

                    HStack(spacing: 8) {
                        Button {
                            viewModel.runWhiteboardAction("reverseEdge")
                        } label: {
                            Label("Reverse", systemImage: "arrow.left.arrow.right")
                                .font(.caption)
                        }
                        .controlSize(.small)

                        Button {
                            viewModel.runWhiteboardAction("resetEdgeRoute")
                        } label: {
                            Label("Reset Route", systemImage: "arrow.uturn.backward")
                                .font(.caption)
                        }
                        .controlSize(.small)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func whiteboardTextTabContent(_ wb: WhiteboardInspectorState) -> some View {
        GeneralSubgroupCard(title: "Edit Content", theme: theme) {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    viewModel.runWhiteboardAction("editText")
                } label: {
                    Label("Edit Text on Canvas", systemImage: "character.cursor.ibeam")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)

                Text("Tip: Double-click any item or press Enter to edit directly.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }

        GeneralSubgroupCard(title: "Font & Formatting", theme: theme) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Font")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("Font", selection: Binding(
                        get: { wb.fontFamily },
                        set: { viewModel.applyWhiteboardStyle(["fontFamily": $0]) }
                    )) {
                        Text("System Sans").tag("System")
                        Text("Helvetica").tag("Helvetica")
                        Text("Monospace").tag("Monospace")
                        Text("Georgia Serif").tag("Georgia")
                    }
                    .labelsHidden()
                    .frame(width: 140)
                }

                HStack {
                    Text("Size")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Stepper(value: Binding(
                        get: { Int(wb.fontSize) },
                        set: { viewModel.applyWhiteboardStyle(["fontSize": $0]) }
                    ), in: 8...48) {
                        Text("\(Int(wb.fontSize)) pt")
                            .font(.caption.monospacedDigit())
                    }
                    .controlSize(.small)
                }

                HStack(spacing: 6) {
                    Text("Style")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Toggle(isOn: Binding(
                        get: { wb.bold },
                        set: { viewModel.applyWhiteboardStyle(["bold": $0]) }
                    )) {
                        Text("B").font(.caption.bold())
                    }
                    .toggleStyle(.button)
                    .controlSize(.small)

                    Toggle(isOn: Binding(
                        get: { wb.italic },
                        set: { viewModel.applyWhiteboardStyle(["italic": $0]) }
                    )) {
                        Text("I").font(.caption.italic())
                    }
                    .toggleStyle(.button)
                    .controlSize(.small)

                    Toggle(isOn: Binding(
                        get: { wb.underline },
                        set: { viewModel.applyWhiteboardStyle(["underline": $0]) }
                    )) {
                        Text("U").font(.caption).underline()
                    }
                    .toggleStyle(.button)
                    .controlSize(.small)
                }

                HStack {
                    Text("Font Color")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    ColorPicker("", selection: Binding(
                        get: { ColorHelpers.color(fromHex: wb.fontColor) },
                        set: { viewModel.applyWhiteboardStyle(["fontColor": ColorHelpers.hexString(from: $0)]) }
                    ), supportsOpacity: false)
                    .labelsHidden()
                }

                WhiteboardColorSwatchGrid(
                    colors: ["#0f172a", "#334155", "#64748b", "#1e40af", "#166534", "#92400e", "#991b1b", "#5b21b6", "#9d174d", "#ffffff"],
                    selectedHex: wb.fontColor
                ) { hex in
                    viewModel.applyWhiteboardStyle(["fontColor": hex])
                }
            }
        }

        GeneralSubgroupCard(title: "Alignment & Position", theme: theme) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Horizontal")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("Horizontal", selection: Binding(
                        get: { wb.align },
                        set: { viewModel.applyWhiteboardStyle(["align": $0]) }
                    )) {
                        Text("Left").tag("left")
                        Text("Center").tag("center")
                        Text("Right").tag("right")
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 160)
                }

                if wb.hasVertex {
                    HStack {
                        Text("Vertical")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("Vertical", selection: Binding(
                            get: { wb.verticalAlign },
                            set: { viewModel.applyWhiteboardStyle(["verticalAlign": $0]) }
                        )) {
                            Text("Top").tag("top")
                            Text("Middle").tag("middle")
                            Text("Bottom").tag("bottom")
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 160)
                    }

                    HStack {
                        Text("Placement")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Picker("Placement", selection: Binding(
                            get: { wb.verticalLabelPosition },
                            set: { viewModel.applyWhiteboardStyle(["verticalLabelPosition": $0]) }
                        )) {
                            Text("Above").tag("top")
                            Text("Inside").tag("middle")
                            Text("Below").tag("bottom")
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 160)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func whiteboardArrangeTabContent(_ wb: WhiteboardInspectorState) -> some View {
        GeneralSubgroupCard(title: "Layer Order", theme: theme) {
            HStack(spacing: 6) {
                Button("To Front") { viewModel.runWhiteboardAction("bringToFront") }.controlSize(.small)
                Button("Forward") { viewModel.runWhiteboardAction("bringForward") }.controlSize(.small)
                Button("Backward") { viewModel.runWhiteboardAction("sendBackward") }.controlSize(.small)
                Button("To Back") { viewModel.runWhiteboardAction("sendToBack") }.controlSize(.small)
            }
        }

        if wb.selectionCount == 1 && wb.hasVertex {
            GeneralSubgroupCard(title: "Position & Size", theme: theme) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        WhiteboardGeometryField(title: "X", value: wb.x) { val in
                            viewModel.applyWhiteboardGeometry(["x": val])
                        }
                        WhiteboardGeometryField(title: "Y", value: wb.y) { val in
                            viewModel.applyWhiteboardGeometry(["y": val])
                        }
                    }
                    HStack(spacing: 8) {
                        WhiteboardGeometryField(title: "W", value: wb.width, minValue: 20) { val in
                            viewModel.applyWhiteboardGeometry(["width": val])
                        }
                        WhiteboardGeometryField(title: "H", value: wb.height, minValue: 16) { val in
                            viewModel.applyWhiteboardGeometry(["height": val])
                        }
                    }
                    HStack(spacing: 8) {
                        WhiteboardGeometryField(title: "Angle", value: wb.rotation) { val in
                            viewModel.applyWhiteboardGeometry(["rotation": val])
                        }
                        Button("+90°") {
                            viewModel.applyWhiteboardGeometry(["rotation": (wb.rotation + 90) % 360])
                        }
                        .controlSize(.small)
                    }
                }
            }
        }

        if wb.selectionCount >= 2 && wb.hasVertex {
            GeneralSubgroupCard(title: "Align & Distribute", theme: theme) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Button("Left") { viewModel.runWhiteboardAction("alignLeft") }.controlSize(.small)
                        Button("Center") { viewModel.runWhiteboardAction("alignCenter") }.controlSize(.small)
                        Button("Right") { viewModel.runWhiteboardAction("alignRight") }.controlSize(.small)
                    }
                    HStack(spacing: 6) {
                        Button("Top") { viewModel.runWhiteboardAction("alignTop") }.controlSize(.small)
                        Button("Middle") { viewModel.runWhiteboardAction("alignMiddle") }.controlSize(.small)
                        Button("Bottom") { viewModel.runWhiteboardAction("alignBottom") }.controlSize(.small)
                    }
                    if wb.selectionCount >= 3 {
                        HStack(spacing: 6) {
                            Button("Distribute Horizontally") { viewModel.runWhiteboardAction("distributeH") }.controlSize(.small)
                            Button("Vertically") { viewModel.runWhiteboardAction("distributeV") }.controlSize(.small)
                        }
                    }
                }
            }
        }

        GeneralSubgroupCard(title: "Selection Actions", theme: theme) {
            HStack(spacing: 8) {
                Button {
                    viewModel.runWhiteboardAction("duplicate")
                } label: {
                    Label("Duplicate", systemImage: "plus.square.on.square")
                }
                .controlSize(.small)

                Button(role: .destructive) {
                    viewModel.runWhiteboardAction("delete")
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                .controlSize(.small)
            }
        }
    }

    private var bpmnInspectorView: some View {
        VStack(spacing: 0) {
            HStack {
                Label(theme.isBlueprint ? "BPMN 2.0 // CANVAS" : "BPMN 2.0 Canvas", systemImage: "rectangle.connected.to.line.below")
                    .font(theme.isBlueprint ? .system(size: 12, weight: .bold, design: .monospaced) : .headline)
                    .foregroundStyle(theme.primaryText)
                Spacer()
                Text("TWO-WAY SYNC")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(theme.accent.opacity(0.16))
                    .foregroundColor(theme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(theme.toolbarBackground)

            Rectangle().fill(theme.hairline).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    GeneralSubgroupCard(title: "Document Status", theme: theme) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Format")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("OMG BPMN 2.0 XML")
                                    .font(.caption.monospaced())
                            }
                            if viewModel.diagramPixelSize != .zero {
                                HStack {
                                    Text("Canvas Size")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text("\(Int(viewModel.diagramPixelSize.width)) × \(Int(viewModel.diagramPixelSize.height)) px")
                                        .font(.caption.monospacedDigit())
                                }
                            }
                            HStack {
                                Text("Zoom")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("\(viewModel.zoomPercent)%")
                                    .font(.caption.monospacedDigit())
                            }
                        }
                    }

                    GeneralSubgroupCard(title: "Visual Modeling & Simulation", theme: theme) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("• Drag tasks, gateways, events, or pools from the left canvas palette.")
                            Text("• Select any element to append, connect, or change BPMN type from its context pad.")
                            Text("• Click Simulate (or Token Simulation on the canvas) to run marbles through the process.")
                            Text("• Right-click any element to jump directly to its XML definition.")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    GeneralSubgroupCard(title: "Quick Actions", theme: theme) {
                        VStack(spacing: 8) {
                            HStack(spacing: 8) {
                                Button {
                                    viewModel.toggleBPMNSimulation()
                                } label: {
                                    Label(
                                        viewModel.isBPMNSimulationActive ? "Stop Simulation" : "Run Marbles",
                                        systemImage: viewModel.isBPMNSimulationActive ? "stop.circle.fill" : "play.circle"
                                    )
                                    .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(viewModel.isBPMNSimulationActive ? .orange : .teal)

                                if viewModel.isBPMNSimulationActive {
                                    Button("Reset") {
                                        viewModel.resetBPMNSimulation()
                                    }
                                }
                            }

                            HStack(spacing: 8) {
                                Button("Fit to View") {
                                    viewModel.zoomToFit()
                                }
                                .frame(maxWidth: .infinity)

                                Button("Reset 100%") {
                                    viewModel.resetZoom()
                                }
                                .frame(maxWidth: .infinity)
                            }

                            HStack(spacing: 8) {
                                Button("Export SVG…") {
                                    viewModel.exportSVGPanel()
                                }
                                .frame(maxWidth: .infinity)

                                Button("Export JPEG…") {
                                    viewModel.openExportJPEGSheet()
                                }
                                .buttonStyle(.borderedProminent)
                                .frame(maxWidth: .infinity)
                            }

                            Button("Hide Inspector Panel (⌘3)") {
                                viewModel.toggleParamsPane()
                            }
                            .buttonStyle(.borderless)
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .padding(.top, 2)
                        }
                    }
                }
                .padding(12)
            }
        }
    }

    private var plantUMLInspectorView: some View {
        VStack(spacing: 0) {
            HStack {
                Label(theme.isBlueprint ? "PARAMS // PLANTUML" : "Diagram Parameters", systemImage: "slider.horizontal.3")
                    .font(theme.isBlueprint ? .system(size: 12, weight: .bold, design: .monospaced) : .headline)
                    .foregroundStyle(theme.primaryText)
                Spacer()
                if viewModel.params.hasAnyCustomValue {
                    Button("Reset All") {
                        viewModel.resetAllParameters()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundColor(theme.accent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(theme.toolbarBackground)

            Rectangle().fill(theme.hairline).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // MARK: General Parameters (Always Visible, Sub-Grouped)
                    generalGroupHeader

                    VStack(alignment: .leading, spacing: 10) {
                        GeneralSubgroupCard(title: "Dimensions & Scale", theme: theme) {
                            dimensionsSectionContent
                        }

                        GeneralSubgroupCard(title: "Layout & Routing", theme: theme) {
                            layoutSectionContent
                        }

                        GeneralSubgroupCard(title: "Theme & Effects", theme: theme) {
                            themeSectionContent
                        }

                        GeneralSubgroupCard(title: "Colors", theme: theme) {
                            colorsSectionContent
                        }

                        GeneralSubgroupCard(title: "Typography & Strokes", theme: theme) {
                            typographySectionContent
                        }
                    }

                    Rectangle().fill(theme.hairline).frame(height: 1)
                        .padding(.vertical, 2)

                    // MARK: Diagram-Specific Parameters (Expand on Click)
                    diagramTypesHeader

                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(DiagramParamGroup.allCases) { group in
                            DiagramGroupAccordionRow(
                                group: group,
                                theme: theme,
                                isExpanded: expandedDiagramGroups.contains(group),
                                activeCount: activeCount(for: group),
                                onToggle: {
                                    withAnimation(.easeInOut(duration: 0.16)) {
                                        if expandedDiagramGroups.contains(group) {
                                            expandedDiagramGroups.remove(group)
                                        } else {
                                            expandedDiagramGroups.insert(group)
                                        }
                                    }
                                },
                                onReset: {
                                    resetGroup(group)
                                }
                            ) {
                                diagramGroupContent(for: group)
                            }
                        }
                    }
                }
                .padding(12)
            }
        }
    }

    // MARK: - Top-Level Category Headers

    private var generalGroupHeader: some View {
        HStack {
            Text("GENERAL")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.primary)
            Spacer()
            if viewModel.params.generalActiveCount > 0 {
                Text("\(viewModel.params.generalActiveCount) active")
                    .font(.caption2.monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.16))
                    .foregroundColor(.accentColor)
                    .clipShape(Capsule())
            }
        }
    }

    private var diagramTypesHeader: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("DIAGRAM TYPES")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.primary)
                Spacer()
                let specificTotal = viewModel.params.sequenceActiveCount
                    + viewModel.params.erClassActiveCount
                    + viewModel.params.componentActiveCount
                    + viewModel.params.activityStateActiveCount
                    + viewModel.params.mindmapActiveCount
                if specificTotal > 0 {
                    Text("\(specificTotal) active")
                        .font(.caption2.monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.16))
                        .foregroundColor(.accentColor)
                        .clipShape(Capsule())
                }
            }
            Text("Click a diagram type to configure specific options")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    // MARK: - General Sub-Groups

    private var dimensionsSectionContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            OptionalIntSliderRow(
                title: "Target Width",
                unit: "px",
                value: paramsBinding(get: { $0.targetWidth }, set: { $0.targetWidth = $1; if $1 != nil { $0.scaleFactor = nil } }),
                defaultValue: 1000,
                range: 300...3000,
                step: 50
            )

            OptionalIntSliderRow(
                title: "Target Height",
                unit: "px",
                value: paramsBinding(get: { $0.targetHeight }, set: { $0.targetHeight = $1; if $1 != nil { $0.scaleFactor = nil } }),
                defaultValue: 800,
                range: 300...3000,
                step: 50
            )

            OptionalDoubleSliderRow(
                title: "Scale Factor",
                unit: "×",
                value: paramsBinding(get: { $0.scaleFactor }, set: {
                    $0.scaleFactor = $1
                    if $1 != nil {
                        $0.targetWidth = nil
                        $0.targetHeight = nil
                    }
                }),
                defaultValue: 1.5,
                range: 0.5...4.0,
                step: 0.1
            )
        }
    }

    private var layoutSectionContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Flow Direction")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Direction", selection: paramsBinding(get: { $0.direction }, set: { $0.direction = $1 })) {
                    ForEach(LayoutDirection.allCases) { dir in
                        Text(dir.rawValue).tag(dir)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Connector Line Type")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Line Type", selection: paramsBinding(get: { $0.lineType }, set: { $0.lineType = $1 })) {
                    ForEach(LineRoutingType.allCases) { lt in
                        Text(lt.rawValue).tag(lt)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            OptionalIntSliderRow(
                title: "Node Spacing",
                unit: "px",
                value: paramsBinding(get: { $0.nodeSpacing }, set: { $0.nodeSpacing = $1 }),
                defaultValue: 40,
                range: 10...150,
                step: 5
            )

            OptionalIntSliderRow(
                title: "Rank Spacing",
                unit: "px",
                value: paramsBinding(get: { $0.rankSpacing }, set: { $0.rankSpacing = $1 }),
                defaultValue: 50,
                range: 10...150,
                step: 5
            )

            OptionalIntSliderRow(
                title: "Padding",
                unit: "px",
                value: paramsBinding(get: { $0.padding }, set: { $0.padding = $1 }),
                defaultValue: 8,
                range: 0...32,
                step: 2
            )
        }
    }

    private var themeSectionContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Theme")
                    .font(.subheadline)
                Spacer()
                Picker("Theme", selection: paramsBinding(
                    get: { $0.theme ?? "" },
                    set: { $0.theme = $1.isEmpty ? nil : $1 }
                )) {
                    Text("Default (None)").tag("")
                    Divider()
                    ForEach(PlantUMLCatalog.availableThemes, id: \.self) { t in
                        Text(t).tag(t)
                    }
                }
                .labelsHidden()
                .frame(width: 155)
            }

            TriStateBoolRow(
                title: "Drop Shadows",
                value: paramsBinding(get: { $0.shadowing }, set: { $0.shadowing = $1 })
            )

            TriStateBoolRow(
                title: "Monochrome",
                value: paramsBinding(get: { $0.monochrome }, set: { $0.monochrome = $1 })
            )

            TriStateBoolRow(
                title: "Sketch / Handwritten",
                value: paramsBinding(get: { $0.handwritten }, set: { $0.handwritten = $1 })
            )
        }
    }

    private var colorsSectionContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            OptionalColorRow(
                title: "Canvas Background",
                defaultHex: "#FFFFFF",
                hexValue: paramsBinding(get: { $0.canvasBackgroundColor }, set: { $0.canvasBackgroundColor = $1 })
            )

            OptionalColorRow(
                title: "Element Fill",
                defaultHex: "#EFF6FF",
                hexValue: paramsBinding(get: { $0.elementBackgroundColor }, set: { $0.elementBackgroundColor = $1 })
            )

            OptionalColorRow(
                title: "Element Border",
                defaultHex: "#2563EB",
                hexValue: paramsBinding(get: { $0.elementBorderColor }, set: { $0.elementBorderColor = $1 })
            )

            OptionalColorRow(
                title: "Font / Text Color",
                defaultHex: "#0F172A",
                hexValue: paramsBinding(get: { $0.fontColor }, set: { $0.fontColor = $1 })
            )

            OptionalColorRow(
                title: "Arrow Color",
                defaultHex: "#334155",
                hexValue: paramsBinding(get: { $0.arrowColor }, set: { $0.arrowColor = $1 })
            )
        }
    }

    private var typographySectionContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Font Family")
                    .font(.subheadline)
                Spacer()
                Picker("Font Family", selection: paramsBinding(
                    get: { $0.fontName ?? "" },
                    set: { $0.fontName = $1.isEmpty ? nil : $1 }
                )) {
                    Text("Default").tag("")
                    Divider()
                    ForEach(PlantUMLCatalog.availableFonts, id: \.self) { f in
                        Text(f).tag(f)
                    }
                }
                .labelsHidden()
                .frame(width: 155)
            }

            OptionalIntSliderRow(
                title: "Font Size",
                unit: "pt",
                value: paramsBinding(get: { $0.fontSize }, set: { $0.fontSize = $1 }),
                defaultValue: 13,
                range: 9...28,
                step: 1
            )

            OptionalIntSliderRow(
                title: "Corner Radius",
                unit: "px",
                value: paramsBinding(get: { $0.roundCorner }, set: { $0.roundCorner = $1 }),
                defaultValue: 8,
                range: 0...30,
                step: 2
            )

            OptionalDoubleSliderRow(
                title: "Border Thickness",
                unit: "px",
                value: paramsBinding(get: { $0.elementBorderThickness }, set: { $0.elementBorderThickness = $1 }),
                defaultValue: 1.5,
                range: 0.5...5.0,
                step: 0.5
            )

            OptionalDoubleSliderRow(
                title: "Arrow Thickness",
                unit: "px",
                value: paramsBinding(get: { $0.arrowThickness }, set: { $0.arrowThickness = $1 }),
                defaultValue: 1.5,
                range: 0.5...5.0,
                step: 0.5
            )
        }
    }

    // MARK: - Diagram-Specific Group Content

    private func activeCount(for group: DiagramParamGroup) -> Int {
        switch group {
        case .sequence: return viewModel.params.sequenceActiveCount
        case .erClass: return viewModel.params.erClassActiveCount
        case .componentDeployment: return viewModel.params.componentActiveCount
        case .activityState: return viewModel.params.activityStateActiveCount
        case .mindmapWBS: return viewModel.params.mindmapActiveCount
        }
    }

    private func resetGroup(_ group: DiagramParamGroup) {
        var copy = viewModel.params
        switch group {
        case .sequence: copy.resetSequence()
        case .erClass: copy.resetERClass()
        case .componentDeployment: copy.resetComponentDeployment()
        case .activityState: copy.resetActivityState()
        case .mindmapWBS: copy.resetMindmap()
        }
        viewModel.updateParamsFromInspector(copy)
    }

    @ViewBuilder
    private func diagramGroupContent(for group: DiagramParamGroup) -> some View {
        switch group {
        case .sequence:
            sequenceSpecificSection
        case .erClass:
            erClassSpecificSection
        case .componentDeployment:
            componentSpecificSection
        case .activityState:
            activityStateSpecificSection
        case .mindmapWBS:
            mindmapSpecificSection
        }
    }

    private var sequenceSpecificSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(
                "Auto-Number Messages",
                isOn: paramsBinding(get: { $0.autonumber }, set: { $0.autonumber = $1 })
            )
            .toggleStyle(.checkbox)
            .font(.subheadline)

            Toggle(
                "Hide Footbox Participants",
                isOn: paramsBinding(get: { $0.hideFootbox }, set: { $0.hideFootbox = $1 })
            )
            .toggleStyle(.checkbox)
            .font(.subheadline)

            HStack {
                Text("Message Align")
                    .font(.subheadline)
                Spacer()
                Picker("Message Align", selection: paramsBinding(
                    get: { $0.sequenceMessageAlign },
                    set: { $0.sequenceMessageAlign = $1 }
                )) {
                    ForEach(SequenceMessageAlignment.allCases) { align in
                        Text(align.rawValue).tag(align)
                    }
                }
                .labelsHidden()
                .frame(width: 120)
            }

            TriStateBoolRow(
                title: "Response Below Arrow",
                value: paramsBinding(get: { $0.responseMessageBelowArrow }, set: { $0.responseMessageBelowArrow = $1 })
            )

            VStack(alignment: .leading, spacing: 4) {
                Text("Lifeline Strategy")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Lifeline", selection: paramsBinding(
                    get: { $0.lifelineStrategy },
                    set: { $0.lifelineStrategy = $1 }
                )) {
                    ForEach(SequenceLifelineStrategy.allCases) { st in
                        Text(st.rawValue).tag(st)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            OptionalIntSliderRow(
                title: "Box Padding",
                unit: "px",
                value: paramsBinding(get: { $0.boxPadding }, set: { $0.boxPadding = $1 }),
                defaultValue: 10,
                range: 0...40,
                step: 2
            )

            OptionalIntSliderRow(
                title: "Participant Padding",
                unit: "px",
                value: paramsBinding(get: { $0.participantPadding }, set: { $0.participantPadding = $1 }),
                defaultValue: 20,
                range: 0...60,
                step: 5
            )
        }
    }

    private var erClassSpecificSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(
                "Hide Entity / Class Circle",
                isOn: paramsBinding(get: { $0.hideCircle }, set: { $0.hideCircle = $1 })
            )
            .toggleStyle(.checkbox)
            .font(.subheadline)

            Toggle(
                "Hide Empty Members",
                isOn: paramsBinding(get: { $0.hideEmptyMembers }, set: { $0.hideEmptyMembers = $1 })
            )
            .toggleStyle(.checkbox)
            .font(.subheadline)

            OptionalIntSliderRow(
                title: "Visibility Icon Size",
                unit: "px",
                value: paramsBinding(get: { $0.classAttributeIconSize }, set: { $0.classAttributeIconSize = $1 }),
                defaultValue: 0,
                range: 0...16,
                step: 2
            )

            HStack {
                Text("Package Style")
                    .font(.subheadline)
                Spacer()
                Picker("Package Style", selection: paramsBinding(
                    get: { $0.packageStyle },
                    set: { $0.packageStyle = $1 }
                )) {
                    ForEach(PackageVisualStyle.allCases) { style in
                        Text(style.rawValue).tag(style)
                    }
                }
                .labelsHidden()
                .frame(width: 120)
            }
        }
    }

    private var componentSpecificSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Component Style")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("Component Style", selection: paramsBinding(
                    get: { $0.componentStyle },
                    set: { $0.componentStyle = $1 }
                )) {
                    ForEach(ComponentVisualStyle.allCases) { st in
                        Text(st.rawValue).tag(st)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            HStack {
                Text("Actor Style")
                    .font(.subheadline)
                Spacer()
                Picker("Actor Style", selection: paramsBinding(
                    get: { $0.actorStyle },
                    set: { $0.actorStyle = $1 }
                )) {
                    ForEach(ActorVisualStyle.allCases) { st in
                        Text(st.rawValue).tag(st)
                    }
                }
                .labelsHidden()
                .frame(width: 120)
            }
        }
    }

    private var activityStateSpecificSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(
                "Hide Empty State Description",
                isOn: paramsBinding(get: { $0.hideEmptyDescription }, set: { $0.hideEmptyDescription = $1 })
            )
            .toggleStyle(.checkbox)
            .font(.subheadline)

            HStack {
                Text("Condition Style")
                    .font(.subheadline)
                Spacer()
                Picker("Condition Style", selection: paramsBinding(
                    get: { $0.conditionStyle },
                    set: { $0.conditionStyle = $1 }
                )) {
                    ForEach(ActivityConditionStyle.allCases) { st in
                        Text(st.rawValue).tag(st)
                    }
                }
                .labelsHidden()
                .frame(width: 130)
            }
        }
    }

    private var mindmapSpecificSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            OptionalIntSliderRow(
                title: "Wrap Width",
                unit: "px",
                value: paramsBinding(get: { $0.wrapWidth }, set: { $0.wrapWidth = $1 }),
                defaultValue: 220,
                range: 100...500,
                step: 25
            )

            OptionalIntSliderRow(
                title: "Node Padding",
                unit: "px",
                value: paramsBinding(get: { $0.mindmapNodePadding }, set: { $0.mindmapNodePadding = $1 }),
                defaultValue: 10,
                range: 4...28,
                step: 2
            )

            OptionalIntSliderRow(
                title: "Node Margin",
                unit: "px",
                value: paramsBinding(get: { $0.mindmapNodeMargin }, set: { $0.mindmapNodeMargin = $1 }),
                defaultValue: 8,
                range: 2...24,
                step: 2
            )
        }
    }
}

// MARK: - Section & Accordion Containers

private struct GeneralSubgroupCard<Content: View>: View {
    let title: String
    let theme: StudioThemeColors
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title.uppercased())
                .font(theme.isBlueprint ? .system(size: 10, weight: .bold, design: .monospaced) : .system(size: 10, weight: .semibold))
                .foregroundStyle(theme.isBlueprint ? theme.accent.opacity(0.85) : theme.secondaryText)

            content
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius + 2))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius + 2)
                .stroke(theme.hairline, lineWidth: 1)
        )
    }
}

private struct DiagramGroupAccordionRow<Content: View>: View {
    let group: DiagramParamGroup
    let theme: StudioThemeColors
    let isExpanded: Bool
    let activeCount: Int
    let onToggle: () -> Void
    let onReset: () -> Void
    @ViewBuilder let content: Content

    @State private var isHovering = false

    var body: some View {
        VStack(spacing: 0) {
            Button(action: onToggle) {
                HStack(spacing: 8) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 12)

                    Image(systemName: group.systemImage)
                        .font(.system(size: 12))
                        .foregroundColor(activeCount > 0 ? theme.accent : theme.secondaryText)
                        .frame(width: 16)

                    Text(group.rawValue)
                        .font(theme.isBlueprint ? .system(size: 12, weight: isExpanded ? .bold : .medium, design: .monospaced) : .subheadline.weight(isExpanded ? .semibold : .medium))
                        .foregroundStyle(theme.primaryText)

                    Spacer(minLength: 4)

                    if activeCount > 0 {
                        Text("\(activeCount)")
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(theme.accent.opacity(0.20))
                            .foregroundColor(theme.accent)
                            .clipShape(Capsule())
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(headerBackground)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hovering in
                isHovering = hovering
            }

            if isExpanded {
                Rectangle().fill(theme.hairline).frame(height: 1)
                VStack(alignment: .leading, spacing: 10) {
                    content

                    if activeCount > 0 {
                        HStack {
                            Spacer()
                            Button("Reset \(group.rawValue)") {
                                onReset()
                            }
                            .buttonStyle(.borderless)
                            .font(.caption2)
                            .foregroundColor(theme.accent)
                        }
                    }
                }
                .padding(10)
                .background(theme.cardBackground)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius + 2))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius + 2)
                .stroke(
                    isExpanded ? theme.accent.opacity(0.35) : theme.hairline,
                    lineWidth: 1
                )
        )
    }

    private var headerBackground: Color {
        if isExpanded {
            return theme.cardHeaderBackground
        }
        if isHovering {
            return Color.primary.opacity(0.05)
        }
        return theme.cardBackground
    }
}

// MARK: - Reusable Inspector Controls

private struct OptionalIntSliderRow: View {
    let title: String
    let unit: String
    @Binding var value: Int?
    let defaultValue: Int
    let range: ClosedRange<Int>
    let step: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Toggle(isOn: Binding(
                    get: { value != nil },
                    set: { enabled in value = enabled ? defaultValue : nil }
                )) {
                    Text(title).font(.subheadline)
                }
                .toggleStyle(.checkbox)

                Spacer()

                if let current = value {
                    Text("\(current) \(unit)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.primary)
                } else {
                    Text("Auto")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }

            if let current = value {
                Slider(
                    value: Binding(
                        get: { Double(current) },
                        set: { value = Int($0.rounded()) }
                    ),
                    in: Double(range.lowerBound)...Double(range.upperBound),
                    step: Double(step)
                )
                .controlSize(.small)
            }
        }
    }
}

private struct OptionalDoubleSliderRow: View {
    let title: String
    let unit: String
    @Binding var value: Double?
    let defaultValue: Double
    let range: ClosedRange<Double>
    let step: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Toggle(isOn: Binding(
                    get: { value != nil },
                    set: { enabled in value = enabled ? defaultValue : nil }
                )) {
                    Text(title).font(.subheadline)
                }
                .toggleStyle(.checkbox)

                Spacer()

                if let current = value {
                    Text(String(format: "%.1f %@", current, unit))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.primary)
                } else {
                    Text("Auto")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }

            if let current = value {
                Slider(
                    value: Binding(
                        get: { current },
                        set: { value = ($0 * 10).rounded() / 10 }
                    ),
                    in: range,
                    step: step
                )
                .controlSize(.small)
            }
        }
    }
}

private struct TriStateBoolRow: View {
    let title: String
    @Binding var value: Bool?

    var body: some View {
        HStack {
            Text(title).font(.subheadline)
            Spacer()
            Picker(title, selection: Binding(
                get: {
                    switch value {
                    case .none: return 0
                    case .some(true): return 1
                    case .some(false): return 2
                    }
                },
                set: { idx in
                    switch idx {
                    case 1: value = true
                    case 2: value = false
                    default: value = nil
                    }
                }
            )) {
                Text("Auto").tag(0)
                Text("On").tag(1)
                Text("Off").tag(2)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 122)
        }
    }
}

private struct OptionalColorRow: View {
    let title: String
    let defaultHex: String
    @Binding var hexValue: String?

    var body: some View {
        HStack(spacing: 8) {
            Toggle(isOn: Binding(
                get: { hexValue != nil },
                set: { enabled in hexValue = enabled ? defaultHex : nil }
            )) {
                Text(title).font(.subheadline)
            }
            .toggleStyle(.checkbox)

            Spacer()

            if let currentHex = hexValue {
                Text(currentHex)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)

                ColorPicker("", selection: Binding(
                    get: { ColorHelpers.color(fromHex: currentHex) },
                    set: { hexValue = ColorHelpers.hexString(from: $0) }
                ), supportsOpacity: false)
                .labelsHidden()
            } else {
                Text("Theme")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

enum ColorHelpers {
    static func color(fromHex hex: String) -> Color {
        guard let norm = DiagramParamsSyncEngine.normalizeHex(hex),
              let val = UInt32(norm.dropFirst(), radix: 16) else {
            return .white
        }
        let r = Double((val >> 16) & 0xFF) / 255.0
        let g = Double((val >> 8) & 0xFF) / 255.0
        let b = Double(val & 0xFF) / 255.0
        return Color(red: r, green: g, blue: b)
    }

    static func hexString(from color: Color) -> String {
        let nsColor = NSColor(color).usingColorSpace(.sRGB) ?? NSColor.white
        let r = Int((nsColor.redComponent * 255.0).rounded())
        let g = Int((nsColor.greenComponent * 255.0).rounded())
        let b = Int((nsColor.blueComponent * 255.0).rounded())
        return String(format: "#%02X%02X%02X", max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))
    }
}

private struct WhiteboardQuickStyleStrip: View {
    let theme: StudioThemeColors
    let onApply: (String, String, String) -> Void

    private let presets: [(fill: String, stroke: String, font: String)] = [
        ("#ffffff", "#475569", "#0f172a"),
        ("#eff6ff", "#2563eb", "#1e3a8a"),
        ("#ecfdf5", "#16a34a", "#065f46"),
        ("#fffbeb", "#d97706", "#78350f"),
        ("#fef2f2", "#dc2626", "#7f1d1d"),
        ("#f5f3ff", "#7c3aed", "#4c1d95")
    ]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<presets.count, id: \.self) { idx in
                let p = presets[idx]
                Button {
                    onApply(p.fill, p.stroke, p.font)
                } label: {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(ColorHelpers.color(fromHex: p.fill))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(ColorHelpers.color(fromHex: p.stroke), lineWidth: 1.5)
                        )
                        .overlay(
                            Text("Aa")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(ColorHelpers.color(fromHex: p.font))
                        )
                        .frame(maxWidth: .infinity)
                        .frame(height: 24)
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
            }
        }
    }
}

private struct WhiteboardColorSwatchGrid: View {
    let colors: [String]
    let selectedHex: String
    let onSelect: (String) -> Void

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 5), spacing: 5) {
            ForEach(colors, id: \.self) { hex in
                let isSelected = selectedHex.caseInsensitiveCompare(hex) == .orderedSame
                Button {
                    onSelect(hex)
                } label: {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(ColorHelpers.color(fromHex: hex))
                        .frame(height: 18)
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(Color.primary.opacity(0.20), lineWidth: 1)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 4)
                                .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
                        )
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
            }
        }
    }
}

private struct WhiteboardGeometryField: View {
    let title: String
    let value: Int
    var minValue: Int? = nil
    let onCommit: (Int) -> Void

    @State private var draft: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .leading)
            TextField(title, text: $draft)
                .textFieldStyle(.roundedBorder)
                .font(.caption.monospacedDigit())
                .focused($isFocused)
                .onSubmit { commit() }
                .onChange(of: isFocused) { _, focused in
                    if !focused { commit() }
                }
        }
        .onAppear {
            draft = "\(value)"
        }
        .onChange(of: value) { _, next in
            if !isFocused {
                draft = "\(next)"
            }
        }
    }

    private func commit() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsed = Int(trimmed) else {
            draft = "\(value)"
            return
        }
        let clamped = minValue.map { max($0, parsed) } ?? parsed
        if clamped != value {
            onCommit(clamped)
        } else {
            draft = "\(value)"
        }
    }
}
