import AppKit
import PlantUMLStudioCore
import SwiftUI

struct FolderSidebarView: View {
    @ObservedObject var viewModel: StudioViewModel

    var body: some View {
        VStack(spacing: 0) {
            explorerActionBar
            Divider()

            if viewModel.workspaceFolderURL != nil {
                workspaceFolderHeader
                Divider()
                filterBar
                Divider()
                treeContent
                Divider()
                sidebarFooter
            } else {
                emptyWorkspaceState
            }
        }
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.65))
    }

    // MARK: - Top Explorer Action Bar (File & Template Actions)

    private var explorerActionBar: some View {
        HStack(spacing: 3) {
            // Create New dropdown with templates + custom template management
            Menu {
                Section("Basic Templates") {
                    ForEach(viewModel.builtInTemplates) { template in
                        Button {
                            viewModel.createFromTemplate(template)
                        } label: {
                            Label(template.name, systemImage: template.kind.systemImage)
                        }
                    }
                }

                if !viewModel.customTemplates.isEmpty {
                    Section("Custom Templates") {
                        ForEach(viewModel.customTemplates) { template in
                            Button {
                                viewModel.createFromTemplate(template)
                            } label: {
                                Label(template.name, systemImage: template.kind.systemImage)
                            }
                        }
                    }
                }

                Divider()

                Button {
                    viewModel.createBlankDiagram()
                } label: {
                    Label("Blank Diagram", systemImage: "doc")
                }

                if viewModel.workspaceFolderURL != nil {
                    Menu("New File in Folder…") {
                        ForEach(viewModel.templates) { template in
                            Button {
                                viewModel.createNewDiagramInFolder(template: template)
                            } label: {
                                Label(template.name, systemImage: template.kind.systemImage)
                            }
                        }
                    }
                }

                Divider()

                Button {
                    viewModel.createNewTemplateInManager(fromCurrentEditor: false)
                } label: {
                    Label("New Template…", systemImage: "plus.rectangle.on.rectangle")
                }

                Button {
                    viewModel.createNewTemplateInManager(fromCurrentEditor: true)
                } label: {
                    Label("Save Current as Template…", systemImage: "doc.on.doc")
                }

                Button {
                    viewModel.openTemplateManager()
                } label: {
                    Label("Edit Templates…", systemImage: "slider.horizontal.3")
                }
            } label: {
                HStack(spacing: 2.5) {
                    Image(systemName: "doc.badge.plus")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text("New")
                        .font(.system(size: 11, weight: .semibold))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 5)
                .background(Color.accentColor.opacity(0.16))
                .foregroundColor(.accentColor)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(Color.accentColor.opacity(0.35), lineWidth: 1)
                )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Create a new diagram from a template or manage templates (⌘N)")

            ExplorerCompactActionButton(
                title: "Open",
                systemImage: "doc.text",
                isHighlighted: false,
                helpText: "Open PlantUML file (⌘O)"
            ) {
                viewModel.openDocumentPanel()
            }

            ExplorerCompactActionButton(
                title: "Folder",
                systemImage: "folder",
                isHighlighted: false,
                helpText: "Open workspace folder (⇧⌘O)"
            ) {
                viewModel.openFolderPanel()
            }

            ExplorerCompactActionButton(
                title: "Save",
                systemImage: "square.and.arrow.down",
                isHighlighted: viewModel.isDirty,
                helpText: "Save active file (⌘S)"
            ) {
                viewModel.saveDocument()
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 7)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Workspace Folder Header

    private var workspaceFolderHeader: some View {
        HStack(spacing: 6) {
            Image(systemName: "folder.fill")
                .font(.caption)
                .foregroundStyle(.secondary)

            Text(viewModel.workspaceFolderURL?.lastPathComponent ?? "Explorer")
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 4)

            HStack(spacing: 5) {
                if !viewModel.unsavedBuffers.isEmpty {
                    Button {
                        viewModel.saveAllDocuments()
                    } label: {
                        Image(systemName: "square.and.arrow.down.on.square")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                    .buttonStyle(.borderless)
                    .help("Save All Unsaved Files (\(viewModel.unsavedBuffers.count)) — ⌥⌘S")
                }

                Button {
                    viewModel.refreshWorkspaceTree()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("Refresh Folder Tree")

                Button {
                    viewModel.collapseAllFolders()
                } label: {
                    Image(systemName: "rectangle.compress.vertical")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .help("Collapse All Folders")

                Menu {
                    if let rootURL = viewModel.workspaceFolderURL {
                        Button("Reveal Folder in Finder") {
                            viewModel.revealInFinder(rootURL)
                        }
                        Button("Copy Folder Path") {
                            copyToPasteboard(rootURL.path)
                        }
                        Divider()
                    }
                    Button("Close Folder") {
                        viewModel.closeWorkspaceFolder()
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.caption)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Folder Options")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.9))
    }

    // MARK: - Filter Bar

    private var filterBar: some View {
        HStack(spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "magnifyingglass")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)

                TextField("Filter files…", text: $viewModel.sidebarSearchQuery)
                    .textFieldStyle(.plain)
                    .font(.caption)

                if !viewModel.sidebarSearchQuery.isEmpty {
                    Button {
                        viewModel.sidebarSearchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                    .help("Clear filter")
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )

            Button {
                viewModel.filterPlantUMLOnly.toggle()
            } label: {
                Text("PUML")
                    .font(.system(size: 10, weight: viewModel.filterPlantUMLOnly ? .semibold : .medium, design: .monospaced))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(viewModel.filterPlantUMLOnly ? Color.accentColor.opacity(0.22) : Color(nsColor: .textBackgroundColor))
                    .foregroundColor(viewModel.filterPlantUMLOnly ? .accentColor : .secondary)
                    .clipShape(RoundedRectangle(cornerRadius: 5))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5)
                            .stroke(viewModel.filterPlantUMLOnly ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .help("Show only PlantUML files (.puml, .iuml, .plantuml, .wsd, .pu)")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    // MARK: - Tree & States

    @ViewBuilder
    private var treeContent: some View {
        let entries = viewModel.visibleWorkspaceEntries
        if viewModel.isScanningWorkspace && viewModel.workspaceScanResult == nil {
            VStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text("Scanning folder…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if entries.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.title2)
                    .foregroundStyle(.tertiary)

                if !viewModel.sidebarSearchQuery.isEmpty || viewModel.filterPlantUMLOnly {
                    Text("No matching files")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Button("Reset Filters") {
                        viewModel.sidebarSearchQuery = ""
                        viewModel.filterPlantUMLOnly = false
                    }
                    .controlSize(.small)
                } else {
                    Text("Folder is empty")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Button("New Diagram…") {
                        viewModel.createNewDiagramInFolder()
                    }
                    .controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(entries) { entry in
                        let rowUnsaved = entry.node.isDirectory
                            ? (!entry.isExpanded && viewModel.directoryHasUnsavedChanges(entry.node))
                            : viewModel.hasUnsavedChanges(forCanonicalPath: entry.id)

                        FileTreeRowView(
                            entry: entry,
                            templates: viewModel.templates,
                            isSelected: !entry.node.isDirectory && entry.id == viewModel.activeCanonicalFilePath,
                            hasUnsavedChanges: rowUnsaved,
                            onSelect: {
                                viewModel.selectTreeNode(entry.node)
                            },
                            onDoubleClickNonEditable: {
                                viewModel.openNodeInDefaultApp(entry.node)
                            },
                            onNewDiagramHere: { chosenTemplate in
                                viewModel.createNewDiagramInFolder(targetDirectory: entry.node.url, template: chosenTemplate)
                            },
                            onSaveFile: {
                                viewModel.saveBuffer(forCanonicalPath: entry.id)
                            },
                            onDiscardChanges: {
                                viewModel.discardUnsavedChanges(for: entry.node)
                            },
                            onRevealInFinder: {
                                viewModel.revealInFinder(entry.node.url)
                            },
                            onOpenDefaultApp: {
                                viewModel.openNodeInDefaultApp(entry.node)
                            },
                            onCopyPath: {
                                copyToPasteboard(entry.node.url.path)
                            },
                            onCopyInclude: {
                                let rel = viewModel.relativeWorkspacePath(for: entry.node.url)
                                copyToPasteboard("!include \(rel)")
                            }
                        )
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    private var emptyWorkspaceState: some View {
        VStack(spacing: 12) {
            Image(systemName: "folder.badge.plus")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(.secondary)

            Text("No Folder Open")
                .font(.subheadline.weight(.semibold))

            Text("Open a project folder to browse and edit PlantUML diagrams like an IDE, or drop a folder onto this window.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)

            Button {
                viewModel.openFolderPanel()
            } label: {
                Label("Open Folder…", systemImage: "folder")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private var sidebarFooter: some View {
        HStack(spacing: 6) {
            if let res = viewModel.workspaceScanResult {
                Text("\(res.plantUMLFiles) diagrams • \(res.totalFiles) files\(res.isTruncated ? " (limit)" : "")")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if !viewModel.unsavedBuffers.isEmpty {
                Text("• \(viewModel.unsavedBuffers.count) unsaved")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            }
            if viewModel.isScanningWorkspace {
                ProgressView()
                    .controlSize(.mini)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

private struct ExplorerCompactActionButton: View {
    let title: String
    let systemImage: String
    let isHighlighted: Bool
    let helpText: String
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 2.5) {
                Image(systemName: systemImage)
                    .font(.system(size: 10.5))
                Text(title)
                    .font(.system(size: 11, weight: isHighlighted ? .semibold : .medium))
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 5)
            .background(background)
            .foregroundColor(foreground)
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .stroke(borderColor, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { hovering in
            isHovering = hovering
        }
        .help(helpText)
    }

    private var background: Color {
        if isHighlighted {
            return Color.orange.opacity(0.16)
        }
        if isHovering {
            return Color.primary.opacity(0.08)
        }
        return Color(nsColor: .controlBackgroundColor)
    }

    private var foreground: Color {
        isHighlighted ? .orange : .primary
    }

    private var borderColor: Color {
        isHighlighted ? Color.orange.opacity(0.40) : Color.primary.opacity(0.10)
    }
}

private struct FileTreeRowView: View {
    let entry: FlatTreeEntry
    let templates: [DiagramTemplate]
    let isSelected: Bool
    let hasUnsavedChanges: Bool
    let onSelect: () -> Void
    let onDoubleClickNonEditable: () -> Void
    let onNewDiagramHere: (DiagramTemplate?) -> Void
    let onSaveFile: () -> Void
    let onDiscardChanges: () -> Void
    let onRevealInFinder: () -> Void
    let onOpenDefaultApp: () -> Void
    let onCopyPath: () -> Void
    let onCopyInclude: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 5) {
            if entry.node.isDirectory {
                Image(systemName: entry.isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 11, height: 11)
            } else {
                Spacer()
                    .frame(width: 11)
            }

            Image(systemName: iconName)
                .font(.system(size: 12))
                .foregroundStyle(iconColor)
                .frame(width: 14)

            Text(entry.node.name)
                .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                .foregroundStyle(rowTextColor)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 4)

            if entry.node.isDirectory {
                HStack(spacing: 5) {
                    if hasUnsavedChanges {
                        Circle()
                            .fill(Color.orange)
                            .frame(width: 6, height: 6)
                            .help("Contains files with unsaved edits")
                    }
                    if !entry.isExpanded && entry.node.plantUMLDescendantCount > 0 {
                        Text("\(entry.node.plantUMLDescendantCount)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }
            } else if hasUnsavedChanges {
                Circle()
                    .fill(Color.orange)
                    .frame(width: 7, height: 7)
                    .help("Unsaved changes — press ⌘S or right-click to save")
            }
        }
        .padding(.leading, CGFloat(entry.depth) * 14 + 8)
        .padding(.trailing, 8)
        .padding(.vertical, 4)
        .background(rowBackground)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovering = hovering
        }
        .onTapGesture(count: 2) {
            if !entry.node.isDirectory && !entry.node.isEditableText {
                onDoubleClickNonEditable()
            } else {
                onSelect()
            }
        }
        .onTapGesture(count: 1) {
            onSelect()
        }
        .contextMenu {
            if entry.node.isDirectory {
                Menu("New Diagram Here…") {
                    ForEach(templates) { template in
                        Button(template.name) {
                            onNewDiagramHere(template)
                        }
                    }
                }
                Divider()
                Button("Reveal in Finder") {
                    onRevealInFinder()
                }
                Button("Copy Path") {
                    onCopyPath()
                }
            } else {
                if hasUnsavedChanges {
                    Button("Save \"\(entry.node.name)\"") {
                        onSaveFile()
                    }
                    Button("Discard Unsaved Changes…") {
                        onDiscardChanges()
                    }
                    Divider()
                }
                if entry.node.isEditableText {
                    Button("Open in Editor") {
                        onSelect()
                    }
                }
                Button("Open with Default App") {
                    onOpenDefaultApp()
                }
                if entry.node.isPlantUMLFile {
                    Button("Copy !include Directive") {
                        onCopyInclude()
                    }
                }
                Divider()
                Button("Reveal in Finder") {
                    onRevealInFinder()
                }
                Button("Copy Path") {
                    onCopyPath()
                }
            }
        }
    }

    private var iconName: String {
        switch entry.node.kind {
        case .directory:
            return entry.isExpanded ? "folder.fill" : "folder"
        case .plantUML:
            return "point.3.connected.trianglepath.dotted"
        case .textDocument:
            return "doc.plaintext"
        case .other:
            return "doc"
        }
    }

    private var iconColor: Color {
        switch entry.node.kind {
        case .directory:
            return entry.node.plantUMLDescendantCount > 0 ? .accentColor : .secondary
        case .plantUML:
            return .accentColor
        case .textDocument:
            return .secondary
        case .other:
            return .secondary.opacity(0.6)
        }
    }

    private var rowTextColor: Color {
        if isSelected {
            return .primary
        }
        if entry.node.kind == .other {
            return .secondary
        }
        return .primary
    }

    private var rowBackground: Color {
        if isSelected {
            return Color.accentColor.opacity(0.20)
        }
        if isHovering {
            return Color.primary.opacity(0.06)
        }
        return Color.clear
    }
}
