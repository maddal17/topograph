import SwiftUI
import TopographCore

struct StudioPaletteCommand: Identifiable {
    let id: String
    let title: String
    let category: String
    let subtitle: String?
    let shortcut: String?
    let systemImage: String
    let isEnabled: Bool
    let perform: () -> Void

    init(
        id: String,
        title: String,
        category: String,
        subtitle: String? = nil,
        shortcut: String? = nil,
        systemImage: String,
        isEnabled: Bool = true,
        perform: @escaping () -> Void
    ) {
        self.id = id
        self.title = title
        self.category = category
        self.subtitle = subtitle
        self.shortcut = shortcut
        self.systemImage = systemImage
        self.isEnabled = isEnabled
        self.perform = perform
    }
}

struct CommandPaletteSheetView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var query: String = ""
    @State private var selectedIndex: Int = 0
    @FocusState private var isSearchFocused: Bool

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private var allCommands: [StudioPaletteCommand] {
        var cmds: [StudioPaletteCommand] = []

        // Markdown Formatting (prioritized when actively editing Markdown)
        if viewModel.hasActiveDocument && viewModel.documentMode == .markdown {
            cmds.append(StudioPaletteCommand(id: "md.exportPDF", title: "Markdown: Export as PDF…", category: "Markdown", systemImage: "doc.richtext") { viewModel.exportMarkdownPDFPanel() })
            cmds.append(StudioPaletteCommand(id: "md.exportHTML", title: "Markdown: Export as Standalone HTML…", category: "Markdown", systemImage: "globe") { viewModel.exportMarkdownHTMLPanel() })
            for action in MarkdownFormatAction.allCases {
                cmds.append(StudioPaletteCommand(
                    id: "md.\(action.rawValue)",
                    title: "Markdown: \(action.title)",
                    category: "Markdown",
                    subtitle: "Format selection or insert at cursor",
                    shortcut: action.shortcutHint,
                    systemImage: action.systemImage
                ) {
                    viewModel.applyMarkdownFormat(action)
                })
            }
        }

        // File & New
        cmds.append(contentsOf: [
            StudioPaletteCommand(id: "file.new.puml", title: "New Blank PlantUML Diagram", category: "File", shortcut: "⌘N", systemImage: "point.3.connected.trianglepath.dotted") { viewModel.createBlankDiagram() },
            StudioPaletteCommand(id: "file.new.bpmn", title: "New Blank BPMN 2.0 Process", category: "File", systemImage: "rectangle.connected.to.line.below") { viewModel.createBlankBPMNDiagram() },
            StudioPaletteCommand(id: "file.new.mermaid", title: "New Blank Mermaid Diagram (.mmd)", category: "File", systemImage: "waveform.path.ecg") { viewModel.createBlankMermaidDiagram() },
            StudioPaletteCommand(id: "file.new.likec4", title: "New Blank LikeC4 Architecture (.c4)", category: "File", systemImage: "cube.transparent") { viewModel.createBlankLikeC4Diagram() },
            StudioPaletteCommand(id: "file.new.whiteboard", title: "New Blank Whiteboard (.drawio)", category: "File", systemImage: "square.on.circle") { viewModel.createBlankWhiteboardDiagram() },
            StudioPaletteCommand(id: "file.new.sql", title: "New Blank SQL DDL (.sql)", category: "File", systemImage: "cylinder") { viewModel.createBlankSQLDDLDiagram() },
            StudioPaletteCommand(id: "file.new.sqlconsole", title: "New SQL Query Console", category: "File", systemImage: "terminal") { viewModel.createBlankSQLConsole() },
            StudioPaletteCommand(id: "file.new.dbml", title: "New Blank DBML Schema (.dbml)", category: "File", systemImage: "tablecells") { viewModel.createBlankDBMLDiagram() },
            StudioPaletteCommand(id: "file.new.md", title: "New Blank Markdown Document (.md)", category: "File", systemImage: "doc.richtext") { viewModel.createBlankMarkdownDocument() },
            StudioPaletteCommand(id: "file.new.json", title: "New Blank JSON Document (.json)", category: "File", systemImage: "curlybraces") { viewModel.createBlankJSONDocument() },
            StudioPaletteCommand(id: "file.new.http", title: "New HTTP Requests File (.http)", category: "File", systemImage: "network") { viewModel.createBlankHTTPDocument() },
            StudioPaletteCommand(id: "file.new.window", title: "New Window", category: "File", shortcut: "⇧⌘N", systemImage: "macwindow.badge.plus") { viewModel.onRequestNewWindow?() },
            StudioPaletteCommand(id: "file.newGitProject", title: "New Git Project…", category: "File", shortcut: "⌃⌘N", systemImage: "folder.badge.plus") { viewModel.openNewProjectSheet() },
            StudioPaletteCommand(id: "file.open", title: "Open File…", category: "File", shortcut: "⌘O", systemImage: "doc") { viewModel.openDocumentPanel() },
            StudioPaletteCommand(id: "file.openFolder", title: "Open Folder…", category: "File", shortcut: "⇧⌘O", systemImage: "folder") { viewModel.openFolderPanel() },
            StudioPaletteCommand(id: "file.openFolderNewWin", title: "Open Folder in New Window…", category: "File", shortcut: "⌥⇧⌘O", systemImage: "folder.badge.plus") { viewModel.onRequestOpenFolderInNewWindow?(nil) },
            StudioPaletteCommand(id: "file.quickOpen", title: "Quick Open File…", category: "File", shortcut: "⌘P", systemImage: "magnifyingglass", isEnabled: viewModel.workspaceFolderURL != nil) { viewModel.openQuickOpen() },
            StudioPaletteCommand(id: "file.save", title: "Save Active File", category: "File", shortcut: "⌘S", systemImage: "square.and.arrow.down", isEnabled: viewModel.hasActiveDocument) { viewModel.saveDocument() },
            StudioPaletteCommand(id: "file.saveAs", title: "Save As…", category: "File", shortcut: "⇧⌘S", systemImage: "square.and.arrow.down.on.square", isEnabled: viewModel.hasActiveDocument) { viewModel.saveDocumentAs() },
            StudioPaletteCommand(id: "file.saveAll", title: "Save All Open Files", category: "File", shortcut: "⌥⌘S", systemImage: "tray.full", isEnabled: viewModel.hasAnyUnsavedChanges) { viewModel.saveAllDocuments() },
            StudioPaletteCommand(id: "file.closeTab", title: "Close Active Tab", category: "File", shortcut: "⌘W", systemImage: "xmark.square", isEnabled: viewModel.hasActiveDocument) { viewModel.closeActiveTab() },
            StudioPaletteCommand(id: "file.templates", title: "Manage Templates…", category: "File", shortcut: "⇧⌘T", systemImage: "square.grid.2x2") { viewModel.openTemplateManager() }
        ])

        // Search & Editing Utilities
        cmds.append(contentsOf: [
            StudioPaletteCommand(id: "edit.comment", title: "Toggle Line Comment", category: "Edit", shortcut: "⌥⌘/", systemImage: "text.line.first.and.arrowtriangle.forward", isEnabled: viewModel.hasActiveDocument) { viewModel.applyEditorUtility(.toggleComment) },
            StudioPaletteCommand(id: "edit.duplicate", title: "Duplicate Line / Selection", category: "Edit", shortcut: "⌘D", systemImage: "plus.square.on.square", isEnabled: viewModel.hasActiveDocument) { viewModel.applyEditorUtility(.duplicateLine) },
            StudioPaletteCommand(id: "edit.moveUp", title: "Move Line Up", category: "Edit", shortcut: "⌥↑", systemImage: "arrow.up", isEnabled: viewModel.hasActiveDocument) { viewModel.applyEditorUtility(.moveLineUp) },
            StudioPaletteCommand(id: "edit.moveDown", title: "Move Line Down", category: "Edit", shortcut: "⌥↓", systemImage: "arrow.down", isEnabled: viewModel.hasActiveDocument) { viewModel.applyEditorUtility(.moveLineDown) },
            StudioPaletteCommand(id: "search.workspace", title: "Search in Workspace", category: "Search", shortcut: "⇧⌘F", systemImage: "text.magnifyingglass", isEnabled: viewModel.workspaceFolderURL != nil) { viewModel.openWorkspaceSearch() },
            StudioPaletteCommand(id: "search.locate", title: "Locate Active File in Sidebar", category: "Search", shortcut: "⇧⌘L", systemImage: "scope", isEnabled: viewModel.workspaceFolderURL != nil && viewModel.currentFileURL != nil) { viewModel.locateActiveFileInSidebar() }
        ])

        // View & Layout
        cmds.append(contentsOf: [
            StudioPaletteCommand(id: "view.sidebar.files", title: "Toggle Files Sidebar", category: "View", shortcut: "⌘B", systemImage: "doc.on.doc") { viewModel.toggleActivityTab(.files) },
            StudioPaletteCommand(id: "view.sidebar.search", title: "Toggle Search Sidebar", category: "View", shortcut: "⇧⌘F", systemImage: "text.magnifyingglass") { viewModel.toggleActivityTab(.search) },
            StudioPaletteCommand(id: "view.sidebar.git", title: "Toggle Source Control Sidebar", category: "View", shortcut: "⇧⌘G", systemImage: "arrow.triangle.branch") { viewModel.toggleActivityTab(.git) },
            StudioPaletteCommand(id: "view.sidebar.db", title: "Toggle Database Navigator", category: "View", shortcut: "⇧⌘D", systemImage: "cylinder.split.1x2") { viewModel.toggleActivityTab(.database) },
            StudioPaletteCommand(id: "view.pane.text", title: "Toggle Code Editor Pane", category: "View", shortcut: "⌘1", systemImage: "rectangle.leadinghalf.inset.filled") { viewModel.toggleTextPane() },
            StudioPaletteCommand(id: "view.pane.preview", title: "Toggle Preview Pane", category: "View", shortcut: "⌘2", systemImage: "rectangle.inset.filled") { viewModel.toggleDiagramPane() },
            StudioPaletteCommand(id: "view.pane.inspector", title: "Toggle Inspector Pane", category: "View", shortcut: "⌘3", systemImage: "sidebar.right") { viewModel.toggleParamsPane() },
            StudioPaletteCommand(id: "view.fullscreen", title: "Toggle Whole Screen Diagram", category: "View", shortcut: "⇧⌘M", systemImage: "arrow.up.left.and.arrow.down.right", isEnabled: viewModel.hasActiveDocument) { viewModel.toggleDiagramFullScreen() },
            StudioPaletteCommand(id: "view.placement", title: "Toggle Preview Beside / Below", category: "View", systemImage: "rectangle.split.1x2") { viewModel.toggleDiagramPlacement() },
            StudioPaletteCommand(id: "view.theme.cycle", title: "Cycle Appearance Theme", category: "View", shortcut: "⌥⌘T", systemImage: viewModel.appearanceTheme.iconName) { viewModel.toggleAppearanceTheme() },
            StudioPaletteCommand(id: "view.theme.light", title: "Set Theme: Light", category: "View", systemImage: "sun.max") { viewModel.setAppearanceTheme(.light) },
            StudioPaletteCommand(id: "view.theme.dark", title: "Set Theme: Dark", category: "View", systemImage: "moon") { viewModel.setAppearanceTheme(.dark) },
            StudioPaletteCommand(id: "view.theme.system", title: "Set Theme: System", category: "View", systemImage: "circle.lefthalf.filled") { viewModel.setAppearanceTheme(.system) }
        ])

        // Compare & Git
        cmds.append(contentsOf: [
            StudioPaletteCommand(id: "compare.file", title: "Compare with File…", category: "Compare", shortcut: "⌥⇧⌘D", systemImage: "square.on.square.dashed", isEnabled: viewModel.hasActiveDocument && viewModel.documentMode.supportsCompareMode) { viewModel.openCompareFilePanel() },
            StudioPaletteCommand(id: "compare.gitHead", title: "Compare with Git HEAD", category: "Compare", shortcut: "⌥⌘D", systemImage: "arrow.triangle.branch", isEnabled: viewModel.canCompareActiveWithGitHead) { viewModel.compareActiveWithGitHead() },
            StudioPaletteCommand(id: "compare.saved", title: "Compare Unsaved vs. Saved on Disk", category: "Compare", systemImage: "doc.badge.clock", isEnabled: viewModel.hasActiveDocument && viewModel.documentMode.supportsCompareMode && viewModel.canCompareSavedOnDisk) { viewModel.startCompareWithSavedOnDisk() },
            StudioPaletteCommand(id: "compare.paste", title: "Compare with Pasted Code…", category: "Compare", systemImage: "doc.on.clipboard", isEnabled: viewModel.hasActiveDocument && viewModel.documentMode.supportsCompareMode) { viewModel.openCompareSnapshotSheet() },
            StudioPaletteCommand(id: "compare.snapshot", title: "Capture Snapshot as Base", category: "Compare", systemImage: "camera", isEnabled: viewModel.hasActiveDocument && viewModel.documentMode.supportsCompareMode) { viewModel.captureSnapshotAndCompare() }
        ])
        if viewModel.isCompareModeActive {
            cmds.append(StudioPaletteCommand(id: "compare.swap", title: "Swap Compare Base ↔ Target", category: "Compare", systemImage: "arrow.left.arrow.right") { viewModel.swapCompareSides() })
            cmds.append(StudioPaletteCommand(id: "compare.exit", title: "Exit Compare Mode", category: "Compare", systemImage: "xmark.circle") { viewModel.exitCompareMode() })
            if viewModel.compareDocumentMode == .sqlDDL && viewModel.compareGeneratedMigrationSQL != nil {
                cmds.append(StudioPaletteCommand(id: "compare.migrationSQL", title: "Open Generated ALTER Migration SQL", category: "Compare", systemImage: "arrow.up.right.square") { viewModel.openCompareMigrationSQL() })
            }
        }
        cmds.append(contentsOf: [
            StudioPaletteCommand(id: "git.refresh", title: "Git: Refresh Status", category: "Git", systemImage: "arrow.clockwise", isEnabled: viewModel.isGitRepository) { viewModel.refreshGitStatus() },
            StudioPaletteCommand(id: "git.stageAll", title: "Git: Stage All Changes", category: "Git", systemImage: "plus.circle", isEnabled: viewModel.isGitRepository) { viewModel.gitStageAll() },
            StudioPaletteCommand(id: "git.push", title: "Git: Push to Remote", category: "Git", shortcut: "⇧⌘U", systemImage: "arrow.up.circle", isEnabled: viewModel.canGitPush) { viewModel.gitPush() },
            StudioPaletteCommand(id: "git.pull", title: "Git: Pull from Remote", category: "Git", systemImage: "arrow.down.circle", isEnabled: viewModel.isGitRepository && viewModel.gitSnapshot.hasRemote) { viewModel.gitPull() },
            StudioPaletteCommand(id: "git.branch", title: "Git: New Branch…", category: "Git", systemImage: "arrow.triangle.branch", isEnabled: viewModel.isGitRepository) { viewModel.promptGitNewBranch() }
        ])

        // Database Workbench
        cmds.append(contentsOf: [
            StudioPaletteCommand(id: "db.importEF", title: "Import EF Core Migrations to SQL…", category: "Database", systemImage: "arrow.down.doc") { viewModel.importEFMigrationsPanel() },
            StudioPaletteCommand(id: "db.diffPG", title: "Diff Active SQL vs. Live PostgreSQL DB", category: "Database", systemImage: "arrow.left.arrow.right", isEnabled: viewModel.documentMode == .sqlDDL) { viewModel.diffActiveSQLAgainstPGDatabase() },
            StudioPaletteCommand(id: "db.erPG", title: "Visualize Active PostgreSQL DB as ER Diagram", category: "Database", systemImage: "tablecells", isEnabled: viewModel.pgDockerStatus.containerRunning) { viewModel.visualizePGSchemaAsER(database: viewModel.pgSelectedDatabase) },
            StudioPaletteCommand(id: "db.startPG", title: "Start Local PostgreSQL Docker Container", category: "Database", systemImage: "play.fill") { viewModel.startPGDocker() },
            StudioPaletteCommand(id: "db.stopPG", title: "Stop Local PostgreSQL Docker Container", category: "Database", systemImage: "stop.fill", isEnabled: viewModel.pgDockerStatus.containerRunning) { viewModel.stopPGDocker() }
        ])

        // Workbench / PlantUML Design Code & Branch Management
        if viewModel.hasActiveDocument && viewModel.documentMode == .plantUML {
            cmds.append(StudioPaletteCommand(id: "puml.applyDesignCode", title: "PlantUML: Apply Workspace Design Code", category: "PlantUML", systemImage: "paintbrush") { viewModel.applyWorkspaceDesignCodeToActive() })
            cmds.append(StudioPaletteCommand(id: "puml.copyStandalone", title: "PlantUML: Copy Standalone Source", category: "PlantUML", systemImage: "doc.on.doc") { viewModel.copyStandalonePlantUML() })
        }
        // Branch Workbench, Branch Chat & AI Review Controls
        if viewModel.isGitRepository {
            cmds.append(StudioPaletteCommand(id: "branch.quickSwitch", title: "Branch: Switch Branch…", category: "Branch", shortcut: "⇧⌘B", systemImage: "arrow.triangle.branch") { viewModel.isQuickBranchSwitcherPresented = true })
            cmds.append(StudioPaletteCommand(id: "branch.reviewAll", title: "Branch: Review Changed Files vs \(viewModel.gitSnapshot.baseBranchName)", category: "Branch", systemImage: "checklist") { viewModel.startBranchDiffReview() })
            cmds.append(StudioPaletteCommand(id: "branch.new", title: "Branch: New Feature Branch…", category: "Branch", systemImage: "plus.circle.fill") { viewModel.openBranchManager(focusCreate: true) })
            cmds.append(StudioPaletteCommand(id: "branch.manage", title: "Branch: Manage & Switch Branches…", category: "Branch", systemImage: "arrow.triangle.branch") { viewModel.openBranchManager(focusCreate: false) })
            if viewModel.canCompareActiveFileWithBaseBranch {
                cmds.append(StudioPaletteCommand(id: "branch.compareBase", title: "Branch: Compare Active File with \(viewModel.gitSnapshot.baseBranchName)", category: "Branch", systemImage: "square.on.square.dashed") { viewModel.compareActiveFileWithBaseBranch() })
            }
            if !viewModel.isOnBaseBranch, let cur = viewModel.gitSnapshot.branchInfoList.first(where: { $0.isCurrent }) {
                cmds.append(StudioPaletteCommand(id: "branch.merge", title: "Branch: Merge into \(viewModel.gitSnapshot.baseBranchName)…", category: "Branch", systemImage: "arrow.triangle.merge") {
                    viewModel.pendingMergeBranch = cur
                    viewModel.isBranchManagerPresented = true
                })
            }
        }
        cmds.append(StudioPaletteCommand(id: "ai.branchChat", title: "AI: Toggle Branch Chat", category: "AI", shortcut: "⌘L", systemImage: "bubble.left.and.text.bubble.right.fill") { viewModel.toggleBranchChat() })
        cmds.append(StudioPaletteCommand(id: "ai.branchChatFull", title: viewModel.isBranchChatFullScreen ? "AI: Dock Branch Chat to Side" : "AI: Expand Branch Chat Full-Screen (with Sidebar)", category: "AI", systemImage: viewModel.isBranchChatFullScreen ? "sidebar.right" : "arrow.up.left.and.arrow.down.right") { viewModel.toggleBranchChatFullScreen() })
        cmds.append(StudioPaletteCommand(id: "ai.setupProject", title: "Branch Chat: Set Up Project with AI", category: "AI", systemImage: "wand.and.stars") { viewModel.activateProjectOnboardingInChat() })
        cmds.append(StudioPaletteCommand(id: "ai.newChat", title: "AI: New Chat Thread on Current Branch", category: "AI", systemImage: "plus.bubble") {
            viewModel.isBranchChatVisible = true
            viewModel.createNewSecondaryBranchChat()
        })
        cmds.append(StudioPaletteCommand(id: "ai.resolveReviews", title: "AI: Resolve Open Comments in Branch Chat", category: "AI", systemImage: "checkmark.bubble.fill") { viewModel.resolveAllOpenReviewsInBranchChat() })
        cmds.append(StudioPaletteCommand(id: "ai.codeLens", title: "AI: Toggle Code Lens & Step-Scrubbing Drawer", category: "AI", systemImage: "scope") { viewModel.toggleCodeLensDrawer() })
        cmds.append(StudioPaletteCommand(id: "ai.sessions", title: "AI: Open Agent Sessions Sidebar", category: "AI", systemImage: "clock.arrow.circlepath") { viewModel.toggleActivityTab(.sessions) })
        if viewModel.workspaceFolderURL != nil, let fileURL = viewModel.currentFileURL {
            let isPinned = viewModel.isPinned(canonicalPath: WorkspaceScanner.canonicalPath(for: fileURL))
            cmds.append(StudioPaletteCommand(id: "workbench.pin", title: isPinned ? "Workbench: Unpin Active File" : "Workbench: Pin Active File", category: "Workbench", systemImage: isPinned ? "pin.slash" : "pin") { viewModel.togglePinned(url: fileURL) })
        }
        if viewModel.isGitRepository, viewModel.currentFileURL != nil {
            cmds.append(StudioPaletteCommand(id: "git.provenance", title: "Git: Inspect Exact File Provenance", category: "Git", systemImage: "clock.arrow.circlepath") { viewModel.openProvenancePopover() })
        }
        if viewModel.workspaceFolderURL != nil {
            cmds.append(StudioPaletteCommand(id: "workbench.impactMap", title: "Workspace: Open Impact Map…", category: "Workbench", systemImage: "point.3.filled.connected.trianglepath.dotted") { viewModel.openImpactMap() })
        }
        if viewModel.hasActiveDocument && viewModel.documentMode == .swagger {
            cmds.append(StudioPaletteCommand(id: "bridge.openapiToPuml", title: "OpenAPI: Generate PlantUML Overview", category: "Bridge", systemImage: "arrow.triangle.2.circlepath") { viewModel.convertActiveOpenAPIToPlantUML() })
        }
        if viewModel.isCompareModeActive {
            cmds.append(StudioPaletteCommand(id: "compare.exportMD", title: "Compare: Export Report as Markdown…", category: "Compare", systemImage: "square.and.arrow.up") { viewModel.exportCompareReportPanel(asHTML: false) })
            cmds.append(StudioPaletteCommand(id: "compare.exportHTML", title: "Compare: Export Report as HTML…", category: "Compare", systemImage: "globe") { viewModel.exportCompareReportPanel(asHTML: true) })
        }

        // Diagnostics & Lint
        cmds.append(contentsOf: [
            StudioPaletteCommand(id: "lint.open", title: "Open Workspace Lint Diagnostics…", category: "Diagnostics", shortcut: "⇧⌘I", systemImage: "checklist.checked", isEnabled: viewModel.workspaceFolderURL != nil) { viewModel.openLintDiagnostics() },
            StudioPaletteCommand(id: "lint.run", title: "Run Workspace Lint Now", category: "Diagnostics", systemImage: "arrow.triangle.2.circlepath", isEnabled: viewModel.workspaceFolderURL != nil) { viewModel.runWorkspaceLint() },
            StudioPaletteCommand(id: "lint.config", title: "Create / Open .topograph.json Config", category: "Diagnostics", systemImage: "gearshape.2", isEnabled: viewModel.workspaceFolderURL != nil) { viewModel.createOrOpenTopographConfig() }
        ])

        // Export & Help
        cmds.append(contentsOf: [
            StudioPaletteCommand(id: "export.copyJPEG", title: "Copy Diagram as High-Res JPEG", category: "Export", shortcut: "⇧⌘C", systemImage: "doc.on.doc", isEnabled: viewModel.hasActiveDocument && viewModel.documentMode.isDiagramFormat) { viewModel.copyJPEGToClipboard() },
            StudioPaletteCommand(id: "export.jpeg", title: "Export High-Res JPEG…", category: "Export", shortcut: "⇧⌘E", systemImage: "photo", isEnabled: viewModel.hasActiveDocument && viewModel.documentMode.isDiagramFormat) { viewModel.openExportJPEGSheet() },
            StudioPaletteCommand(id: "export.png", title: "Export PNG (2×)…", category: "Export", systemImage: "photo.on.rectangle", isEnabled: viewModel.hasActiveDocument && viewModel.documentMode.isDiagramFormat) { viewModel.exportPNGPanel() },
            StudioPaletteCommand(id: "export.svg", title: "Export Vector SVG…", category: "Export", systemImage: "square.and.arrow.up", isEnabled: viewModel.hasActiveDocument && viewModel.documentMode.isDiagramFormat) { viewModel.exportSVGPanel() },
            StudioPaletteCommand(id: "help.manual", title: "Open Topograph Manual", category: "Help", shortcut: "⇧⌘/", systemImage: "book.closed") { viewModel.onRequestOpenManual?(nil) },
            StudioPaletteCommand(id: "help.shortcuts", title: "Show Keyboard Shortcuts", category: "Help", shortcut: "⌘/", systemImage: "keyboard") { viewModel.isShortcutsSheetPresented = true },
            StudioPaletteCommand(id: "help.settings", title: "Open Settings…", category: "Help", shortcut: "⌘,", systemImage: "gearshape") { viewModel.isSettingsPresented = true }
        ])

        return cmds
    }

    private var filteredCommands: [StudioPaletteCommand] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = allCommands.filter(\.isEnabled)
        guard !needle.isEmpty else { return base }
        let scored: [(cmd: StudioPaletteCommand, score: Int)] = base.compactMap { cmd in
            let hayTitle = cmd.title.lowercased()
            let hayCat = cmd.category.lowercased()
            let haySub = (cmd.subtitle ?? "").lowercased()
            if hayTitle == needle { return (cmd, 1000) }
            if hayTitle.hasPrefix(needle) { return (cmd, 600) }
            if hayTitle.contains(needle) { return (cmd, 350) }
            if hayCat.contains(needle) || haySub.contains(needle) { return (cmd, 180) }
            let fuzzy = fuzzyScore(needle: needle, haystack: hayTitle)
            if fuzzy > 0 { return (cmd, fuzzy) }
            return nil
        }
        return scored.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.cmd.title < rhs.cmd.title
        }.map(\.cmd)
    }

    private func fuzzyScore(needle: String, haystack: String) -> Int {
        var idx = haystack.startIndex
        var score = 0
        for ch in needle {
            guard let found = haystack[idx...].firstIndex(of: ch) else { return 0 }
            score += (found == idx) ? 6 : 2
            idx = haystack.index(after: found)
        }
        return score
    }

    private func execute(_ cmd: StudioPaletteCommand) {
        dismiss()
        DispatchQueue.main.async {
            cmd.perform()
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "command")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.accent)
                TextField("Type a command…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13.5))
                    .focused($isSearchFocused)
                    .onKeyPress(.downArrow) {
                        let count = filteredCommands.count
                        if count > 0 { selectedIndex = min(selectedIndex + 1, count - 1) }
                        return .handled
                    }
                    .onKeyPress(.upArrow) {
                        if selectedIndex > 0 { selectedIndex -= 1 }
                        return .handled
                    }
                    .onSubmit {
                        let list = filteredCommands
                        if selectedIndex >= 0 && selectedIndex < list.count {
                            execute(list[selectedIndex])
                        }
                    }

                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                }

                Text("ESC")
                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(theme.tertiaryText)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(theme.controlBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(theme.toolbarBackground)

            Rectangle().fill(theme.hairline).frame(height: 1)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        let list = filteredCommands
                        if list.isEmpty {
                            Text("No matching commands")
                                .font(.caption)
                                .foregroundStyle(theme.secondaryText)
                                .frame(maxWidth: .infinity)
                                .padding(24)
                        } else {
                            ForEach(Array(list.enumerated()), id: \.element.id) { idx, cmd in
                                let isSelected = idx == selectedIndex
                                HStack(spacing: 10) {
                                    Image(systemName: cmd.systemImage)
                                        .font(.system(size: 12))
                                        .foregroundStyle(isSelected ? theme.accent : theme.secondaryText)
                                        .frame(width: 18)

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(cmd.title)
                                            .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                                            .foregroundStyle(theme.primaryText)
                                        if let sub = cmd.subtitle {
                                            Text(sub)
                                                .font(.system(size: 10))
                                                .foregroundStyle(theme.tertiaryText)
                                        }
                                    }

                                    Spacer(minLength: 8)

                                    Text(cmd.category.uppercased())
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .foregroundStyle(theme.tertiaryText)

                                    if let shortcut = cmd.shortcut {
                                        Text(shortcut)
                                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(theme.secondaryText)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(theme.controlBackground)
                                            .clipShape(RoundedRectangle(cornerRadius: 3))
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(isSelected ? theme.accent.opacity(0.14) : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                                .contentShape(Rectangle())
                                .id(cmd.id)
                                .onTapGesture {
                                    execute(cmd)
                                }
                            }
                        }
                    }
                    .padding(6)
                }
                .onChange(of: selectedIndex) { _, newIdx in
                    let list = filteredCommands
                    if newIdx >= 0 && newIdx < list.count {
                        proxy.scrollTo(list[newIdx].id, anchor: .center)
                    }
                }
            }
        }
        .frame(width: 600, height: 420)
        .background(theme.windowBackground)
        .preferredColorScheme(viewModel.appearanceTheme.preferredColorScheme)
        .onChange(of: query) { _, _ in
            selectedIndex = 0
        }
        .onAppear {
            selectedIndex = 0
            isSearchFocused = true
        }
        .onKeyPress(.escape) {
            dismiss()
            return .handled
        }
    }
}
