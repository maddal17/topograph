import AppKit
import PlantUMLStudioCore
import SwiftUI
import UniformTypeIdentifiers

struct StudioMainWindowView: View {
    @ObservedObject var viewModel: StudioViewModel

    @State private var sidebarWidth: CGFloat = 264
    @State private var textSplitRatio: CGFloat = 0.44
    @State private var inspectorWidth: CGFloat = 290
    @State private var dragStartSidebarWidth: CGFloat?
    @State private var dragStartRatio: CGFloat?
    @State private var dragStartInspectorWidth: CGFloat?

    var body: some View {
        VStack(spacing: 0) {
            topToolbar
            Divider()

            GeometryReader { geo in
                splitContent(totalWidth: geo.size.width)
            }
        }
        .frame(minWidth: 1140, minHeight: 680)
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            handleFileDrop(providers: providers)
        }
        .sheet(isPresented: $viewModel.isExportSheetPresented) {
            ExportJPEGSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isTemplateManagerPresented) {
            TemplateManagerSheetView(viewModel: viewModel)
        }
    }

    // MARK: - Dynamic 4-Pane Split Layout

    @ViewBuilder
    private func splitContent(totalWidth: CGFloat) -> some View {
        let dividerWidth: CGFloat = 7
        if viewModel.isSidebarVisible {
            let maxSidebar = max(252, min(380, totalWidth * 0.32))
            let clampedSidebar = min(max(252, sidebarWidth), maxSidebar)
            let contentWidth = max(320, totalWidth - clampedSidebar - dividerWidth)

            HStack(spacing: 0) {
                FolderSidebarView(viewModel: viewModel)
                    .frame(width: clampedSidebar)

                PaneSplitDivider(
                    onChanged: { delta in
                        if dragStartSidebarWidth == nil {
                            dragStartSidebarWidth = clampedSidebar
                        }
                        let base = dragStartSidebarWidth ?? clampedSidebar
                        sidebarWidth = min(max(base + delta, 252), maxSidebar)
                    },
                    onEnded: {
                        dragStartSidebarWidth = nil
                    }
                )

                workspacePanes(totalWidth: contentWidth)
            }
        } else {
            workspacePanes(totalWidth: totalWidth)
        }
    }

    @ViewBuilder
    private func workspacePanes(totalWidth: CGFloat) -> some View {
        let showText = viewModel.isTextVisible
        let showDiagram = viewModel.isDiagramVisible
        let showParams = viewModel.isInspectorVisible
        let dividerWidth: CGFloat = 7
        let minInspectorW: CGFloat = 250
        let minTextW: CGFloat = 220

        switch (showText, showDiagram, showParams) {
        case (true, true, true):
            let maxInspector = max(minInspectorW, totalWidth - 460)
            let clampedInspector = min(max(minInspectorW, inspectorWidth), maxInspector)
            let remaining = max(280, totalWidth - clampedInspector - dividerWidth * 2)
            let maxTextW = max(minTextW, remaining - minTextW)
            let textW = min(max(remaining * textSplitRatio, minTextW), maxTextW)
            let diagramW = max(180, remaining - textW)

            HStack(spacing: 0) {
                editorPane
                    .frame(width: textW)

                PaneSplitDivider(
                    onChanged: { delta in
                        if dragStartRatio == nil {
                            dragStartRatio = textSplitRatio
                        }
                        let base = dragStartRatio ?? textSplitRatio
                        let next = (base * remaining + delta) / max(1, remaining)
                        textSplitRatio = min(max(next, minTextW / remaining), maxTextW / remaining)
                    },
                    onEnded: {
                        dragStartRatio = nil
                    }
                )

                previewPane
                    .frame(width: diagramW)

                PaneSplitDivider(
                    onChanged: { delta in
                        if dragStartInspectorWidth == nil {
                            dragStartInspectorWidth = clampedInspector
                        }
                        let base = dragStartInspectorWidth ?? clampedInspector
                        inspectorWidth = min(max(base - delta, minInspectorW), maxInspector)
                    },
                    onEnded: {
                        dragStartInspectorWidth = nil
                    }
                )

                InspectorPanelView(viewModel: viewModel)
                    .frame(width: clampedInspector)
            }

        case (true, true, false):
            let remaining = max(280, totalWidth - dividerWidth)
            let maxTextW = max(minTextW, remaining - minTextW)
            let textW = min(max(remaining * textSplitRatio, minTextW), maxTextW)

            HStack(spacing: 0) {
                editorPane
                    .frame(width: textW)

                PaneSplitDivider(
                    onChanged: { delta in
                        if dragStartRatio == nil {
                            dragStartRatio = textSplitRatio
                        }
                        let base = dragStartRatio ?? textSplitRatio
                        let next = (base * remaining + delta) / max(1, remaining)
                        textSplitRatio = min(max(next, minTextW / remaining), maxTextW / remaining)
                    },
                    onEnded: {
                        dragStartRatio = nil
                    }
                )

                previewPane
                    .frame(maxWidth: .infinity)
            }

        case (true, false, true):
            let maxInspector = max(minInspectorW, totalWidth - 300)
            let clampedInspector = min(max(minInspectorW, inspectorWidth), maxInspector)
            HStack(spacing: 0) {
                editorPane
                    .frame(maxWidth: .infinity)

                PaneSplitDivider(
                    onChanged: { delta in
                        if dragStartInspectorWidth == nil {
                            dragStartInspectorWidth = clampedInspector
                        }
                        let base = dragStartInspectorWidth ?? clampedInspector
                        inspectorWidth = min(max(base - delta, minInspectorW), maxInspector)
                    },
                    onEnded: {
                        dragStartInspectorWidth = nil
                    }
                )

                InspectorPanelView(viewModel: viewModel)
                    .frame(width: clampedInspector)
            }

        case (false, true, true):
            let maxInspector = max(minInspectorW, totalWidth - 300)
            let clampedInspector = min(max(minInspectorW, inspectorWidth), maxInspector)
            HStack(spacing: 0) {
                previewPane
                    .frame(maxWidth: .infinity)

                PaneSplitDivider(
                    onChanged: { delta in
                        if dragStartInspectorWidth == nil {
                            dragStartInspectorWidth = clampedInspector
                        }
                        let base = dragStartInspectorWidth ?? clampedInspector
                        inspectorWidth = min(max(base - delta, minInspectorW), maxInspector)
                    },
                    onEnded: {
                        dragStartInspectorWidth = nil
                    }
                )

                InspectorPanelView(viewModel: viewModel)
                    .frame(width: clampedInspector)
            }

        case (true, false, false):
            editorPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case (false, true, false):
            previewPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case (false, false, true):
            InspectorPanelView(viewModel: viewModel)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case (false, false, false):
            editorPane
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Top Toolbar

    private var topToolbar: some View {
        HStack(spacing: 10) {
            // Active Document Indicator (+ compact quick save if Explorer is hidden)
            HStack(spacing: 6) {
                Image(systemName: "doc.plaintext")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Text(viewModel.currentFileURL?.lastPathComponent ?? "Untitled.puml")
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)

                if viewModel.isDirty {
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 7, height: 7)
                        .help("Unsaved changes (⌘S)")
                }

                if !viewModel.isSidebarVisible && viewModel.hasAnyUnsavedChanges {
                    Button {
                        if viewModel.unsavedBuffers.count > 1 {
                            viewModel.saveAllDocuments()
                        } else {
                            viewModel.saveDocument()
                        }
                    } label: {
                        Image(systemName: "square.and.arrow.down")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    .buttonStyle(.borderless)
                    .help("Save changes (⌘S)")
                }
            }
            .fixedSize()

            Divider()
                .frame(height: 16)

            // Live Render Status Pill
            renderStatusBadge
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(-1)

            Spacer(minLength: 10)

            if viewModel.isDiagramVisible {
                // Preview Zoom & Backdrop Controls
                HStack(spacing: 4) {
                    Button {
                        viewModel.zoomOut()
                    } label: {
                        Image(systemName: "minus.magnifyingglass")
                    }
                    .help("Zoom Out")

                    Button {
                        viewModel.resetZoom()
                    } label: {
                        Text("\(viewModel.zoomPercent)%")
                            .font(.caption.monospacedDigit())
                            .frame(minWidth: 36)
                    }
                    .help("Reset Zoom to 100%")

                    Button {
                        viewModel.zoomIn()
                    } label: {
                        Image(systemName: "plus.magnifyingglass")
                    }
                    .help("Zoom In")

                    Button("Fit") {
                        viewModel.zoomToFit()
                    }
                    .help("Fit diagram in viewport")

                    Picker("Backdrop", selection: $viewModel.canvasBackdrop) {
                        ForEach(CanvasBackdrop.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 128)
                }
                .fixedSize()

                Divider()
                    .frame(height: 16)
            }

            // Compact Export Action + Format Menu
            HStack(spacing: 2) {
                Button {
                    viewModel.openExportJPEGSheet()
                } label: {
                    Label("Export JPEG…", systemImage: "photo")
                }
                .buttonStyle(.borderedProminent)
                .help("Export crisp high-resolution JPEG (⇧⌘E)")

                Menu {
                    Button("Copy High-Res JPEG to Clipboard") {
                        viewModel.copyJPEGToClipboard()
                    }
                    Divider()
                    Button("Export High-Res JPEG…") {
                        viewModel.openExportJPEGSheet()
                    }
                    Button("Export PNG (2×)…") {
                        viewModel.exportPNGPanel()
                    }
                    Button("Export Vector SVG…") {
                        viewModel.exportSVGPanel()
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 20, height: 22)
                        .contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("More export formats (PNG / SVG)")
            }
            .fixedSize()

            Divider()
                .frame(height: 16)

            // Modern Top-Right Window Layout Controls (Explorer | Editor | Diagram | Inspector)
            HStack(spacing: 2) {
                ModernPaneIconToggle(
                    title: "Explorer Sidebar",
                    systemImage: "sidebar.left",
                    isOn: viewModel.isSidebarVisible,
                    shortcutHint: "⌘B"
                ) {
                    viewModel.toggleSidebarPane()
                }

                ModernPaneIconToggle(
                    title: "Code Editor",
                    systemImage: "chevron.left.forwardslash.chevron.right",
                    isOn: viewModel.isTextVisible,
                    shortcutHint: "⌘1"
                ) {
                    viewModel.toggleTextPane()
                }

                ModernPaneIconToggle(
                    title: "Diagram Preview",
                    systemImage: "rectangle.connected.to.line.below",
                    isOn: viewModel.isDiagramVisible,
                    shortcutHint: "⌘2"
                ) {
                    viewModel.toggleDiagramPane()
                }

                ModernPaneIconToggle(
                    title: "Parameters Inspector",
                    systemImage: "sidebar.right",
                    isOn: viewModel.isInspectorVisible,
                    shortcutHint: "⌘3"
                ) {
                    viewModel.toggleParamsPane()
                }
            }
            .padding(2)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .stroke(Color.primary.opacity(0.09), lineWidth: 1)
            )
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var renderStatusBadge: some View {
        Group {
            if viewModel.isRendering {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Rendering…")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else if let engineErr = viewModel.engineErrorMessage {
                Label(engineErr, systemImage: "exclamationmark.octagon.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(1)
            } else if let err = viewModel.syntaxError {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("Syntax Error (Line \(err.line))")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.orange)
                }
            } else if let transient = viewModel.statusMessage {
                Label(transient, systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
            } else {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 7, height: 7)
                    Text("Live • \(viewModel.renderDurationMs) ms")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if viewModel.diagramPixelSize != .zero {
                        Text("(\(Int(viewModel.diagramPixelSize.width))×\(Int(viewModel.diagramPixelSize.height)))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
    }

    // MARK: - Left Code Editor Pane

    private var editorPane: some View {
        VStack(spacing: 0) {
            if let err = viewModel.syntaxError {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Line \(err.line): \(err.message)")
                            .font(.caption.weight(.medium))
                            .lineLimit(2)
                        Text("Showing last valid diagram while you edit")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Jump") {
                        viewModel.jumpToSyntaxErrorLine()
                    }
                    .controlSize(.small)
                    Button(viewModel.showRawErrorDiagram ? "Last Valid" : "Error View") {
                        viewModel.showRawErrorDiagram.toggle()
                    }
                    .controlSize(.small)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.14))

                Divider()
            }

            CodeEditorView(
                text: viewModel.sourceCode,
                documentIdentity: viewModel.activeDocumentIdentity,
                errorLine: viewModel.syntaxError?.line,
                jumpToLineTrigger: viewModel.jumpToLineTrigger,
                onTextEdited: { newText in
                    viewModel.updateCodeFromEditor(newText)
                }
            )

            Divider()

            HStack(spacing: 12) {
                Text(viewModel.currentFileURL?.path ?? "Unsaved Buffer")
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Text("Autocomplete: ⌃Space / Tab")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Text("\(lineCount) lines")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    private var lineCount: Int {
        max(1, viewModel.sourceCode.components(separatedBy: "\n").count)
    }

    // MARK: - Center Live Preview Pane

    private var previewPane: some View {
        DiagramPreviewWebView(
            svgString: viewModel.displayedSVG,
            zoomPercent: viewModel.zoomPercent,
            backdrop: viewModel.canvasBackdrop,
            zoomFitNonce: viewModel.zoomFitNonce,
            reloadNonce: viewModel.previewReloadNonce,
            resolveHit: { hit in
                viewModel.resolveDiagramHit(hit)
            },
            onNavigateToLocation: { location in
                viewModel.navigateToDiagramSource(location)
            },
            onReloadRequested: {
                viewModel.reloadDiagramPreview()
            },
            onZoomToFitRequested: {
                viewModel.zoomToFit()
            },
            onResetZoomRequested: {
                viewModel.resetZoom()
            },
            onCopyJPEGRequested: {
                viewModel.copyJPEGToClipboard()
            },
            onExportJPEGRequested: {
                viewModel.openExportJPEGSheet()
            },
            onZoomChangedFromViewport: { newZoom in
                viewModel.zoomPercent = newZoom
            }
        )
    }

    // MARK: - Drag and Drop

    private func handleFileDrop(providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else {
            return false
        }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
            guard let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil) else { return }

            let isDir = ((try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true) || url.hasDirectoryPath
            if isDir {
                Task { @MainActor in
                    viewModel.openFolder(at: url)
                }
                return
            }

            let ext = url.pathExtension.lowercased()
            let supported = WorkspaceScanner.plantUMLExtensions.union(["txt", "md", "markdown"])
            guard supported.contains(ext) else { return }
            Task { @MainActor in
                if viewModel.confirmDiscardIfDirty() {
                    viewModel.openFile(at: url)
                }
            }
        }
        return true
    }
}

// MARK: - Modern Pane Icon Toggle & Interactive Split Divider

private struct ModernPaneIconToggle: View {
    let title: String
    let systemImage: String
    let isOn: Bool
    let shortcutHint: String
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: isOn ? .semibold : .regular))
                .frame(width: 28, height: 22)
                .background(
                    isOn
                        ? Color.accentColor.opacity(0.20)
                        : (isHovering ? Color.primary.opacity(0.06) : Color.clear)
                )
                .foregroundColor(isOn ? .accentColor : .secondary)
                .clipShape(RoundedRectangle(cornerRadius: 5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
        }
        .accessibilityLabel(title)
        .help("Toggle \(title) (\(shortcutHint))")
    }
}

private struct PaneSplitDivider: View {
    let onChanged: (CGFloat) -> Void
    let onEnded: () -> Void

    @State private var isHovering = false

    var body: some View {
        ZStack {
            Color.clear
            Rectangle()
                .fill(isHovering ? Color.accentColor.opacity(0.65) : Color(nsColor: .separatorColor))
                .frame(width: isHovering ? 2 : 1)
        }
        .frame(width: 7)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovering = hovering
            if hovering {
                NSCursor.resizeLeftRight.push()
            } else {
                NSCursor.pop()
            }
        }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    onChanged(value.translation.width)
                }
                .onEnded { _ in
                    onEnded()
                }
        )
    }
}
