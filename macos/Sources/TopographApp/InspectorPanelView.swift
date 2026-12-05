import AppKit
import TopographCore
import SwiftUI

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
                switch viewModel.documentMode {
                case .bpmn:
                    bpmnInspectorView
                case .whiteboard:
                    whiteboardInspectorView
                case .plantUML:
                    plantUMLInspectorView
                case .markdown, .swagger:
                    documentSummaryInspectorView
                }
            }
        }
        .frame(minWidth: 260, maxWidth: .infinity)
        .background(theme.inspectorBackground)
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
        VStack(spacing: 0) {
            HStack {
                Label("Whiteboard", systemImage: "square.on.circle")
                    .font(.headline)
                    .foregroundStyle(theme.primaryText)
                Spacer()
                Text("DRAW.IO XML")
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

                    GeneralSubgroupCard(title: "Canvas Preferences", theme: theme) {
                        Toggle("Snap items to 20px grid", isOn: $viewModel.whiteboardSnapToGrid)
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                }
                .padding(14)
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
