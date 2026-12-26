import AppKit
import TopographCore
import SwiftUI
import UniformTypeIdentifiers

struct StudioMainWindowView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme

    @State private var dragStartSidebarWidth: CGFloat?
    @State private var dragStartRatio: CGFloat?
    @State private var dragStartVerticalRatio: CGFloat?
    @State private var dragStartInspectorWidth: CGFloat?

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    var body: some View {
        Group {
            if viewModel.isDiagramFullScreen && viewModel.hasActiveDocument {
                previewPane
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 0) {
                    topToolbar
                    Rectangle()
                        .fill(theme.hairline)
                        .frame(height: 1)

                    if viewModel.isGitRepository {
                        BranchBannerBarView(viewModel: viewModel)
                        Rectangle()
                            .fill(theme.hairline)
                            .frame(height: 1)
                    }

                    if viewModel.isBranchReviewModeActive {
                        branchReviewStrip
                        Rectangle()
                            .fill(theme.hairline)
                            .frame(height: 1)
                    }

                    if !viewModel.isCompareModeActive, let aiReview = viewModel.activeFileAIEditReview {
                        aiEditReviewBanner(aiReview)
                        Rectangle()
                            .fill(theme.hairline)
                            .frame(height: 1)
                    }

                    GeometryReader { geo in
                        mainContentLayout(width: geo.size.width, height: geo.size.height)
                    }

                    Rectangle()
                        .fill(theme.hairline)
                        .frame(height: 1)

                    telemetryStatusBar
                }
            }
        }
        .background(theme.windowBackground)
        .tint(theme.accent)
        .preferredColorScheme(viewModel.appearanceTheme.preferredColorScheme)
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
        .sheet(isPresented: $viewModel.isQuickOpenPresented) {
            QuickOpenSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isCompareSnapshotSheetPresented) {
            CompareSnapshotSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isSettingsPresented) {
            SettingsSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isCommandPalettePresented) {
            CommandPaletteSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isLintDiagnosticsPresented) {
            LintDiagnosticsSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isBranchManagerPresented) {
            BranchManagerSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isRebaseWizardPresented) {
            RebaseWizardSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isBranchReadinessPresented) {
            BranchReadinessSheetView(viewModel: viewModel)
        }
        .sheet(item: $viewModel.pendingSaveChatArtifact) { req in
            SaveChatArtifactSheetView(viewModel: viewModel, request: req)
        }
        .sheet(isPresented: $viewModel.isQuickBranchSwitcherPresented) {
            QuickBranchSwitcherSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isNewProjectSheetPresented) {
            NewProjectSheetView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isImpactMapPresented) {
            WorkspaceImpactMapView(viewModel: viewModel)
        }
        .sheet(isPresented: $viewModel.isSessionDetailSheetPresented) {
            SessionDetailSheetView(viewModel: viewModel)
        }
        .onChange(of: viewModel.currentFileURL) { _, _ in
            viewModel.syncFileWatcherTargets()
            viewModel.hasExternalDiskConflict = false
            viewModel.refreshReviewThreads()
            viewModel.reloadDiagramLensManifestAndSteps()
            if viewModel.isCodeLensDrawerVisible {
                viewModel.refreshCodeLensDiff()
            }
            if viewModel.documentMode == .markdown {
                viewModel.refreshMarkdownWalkthroughBlocks()
            }
        }
    }

    private func aiEditReviewBanner(_ review: AIEditReviewSnapshot) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "sparkles")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(theme.accent)
            Text("AI updated \(review.fileURL.lastPathComponent)")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(theme.primaryText)
            Text("+\(review.addedLines) / -\(review.removedLines) lines")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(theme.accent.opacity(0.14))
                .foregroundStyle(theme.accent)
                .clipShape(Capsule())
            Spacer()
            Button("Review Diff") {
                viewModel.reviewActiveFileAIEditDiff()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            Button("Accept") {
                viewModel.acceptActiveFileAIEditReview()
            }
            .buttonStyle(.borderedProminent)
            .tint(theme.accentNominal)
            .controlSize(.small)
            Button("Revert") {
                viewModel.revertActiveFileAIEditReview()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(theme.accent.opacity(0.08))
    }

    // MARK: - Dynamic 4-Pane Split Layout

    @ViewBuilder
    private func mainContentLayout(width: CGFloat, height: CGFloat) -> some View {
        let isFullChat = viewModel.isBranchChatVisible && viewModel.isBranchChatFullScreen
        let isDockedChat = viewModel.isBranchChatVisible && !viewModel.isBranchChatFullScreen
        let maxChatW = max(320, min(680, width * 0.55))
        let chatW = min(max(320, viewModel.branchChatWidth), maxChatW)
        let dividerW: CGFloat = 7
        let leftW = isDockedChat ? max(480, width - chatW - dividerW) : width

        HStack(spacing: 0) {
            splitContent(totalWidth: leftW, totalHeight: height, replaceWorkspaceWithFullChat: isFullChat)
                .frame(width: leftW)

            if isDockedChat {
                PaneSplitDivider(
                    theme: theme,
                    onChanged: { delta in
                        let next = chatW - delta
                        viewModel.branchChatWidth = min(max(next, 320), maxChatW)
                    },
                    onEnded: {}
                )
                BranchChatPanelView(viewModel: viewModel, isFullWorkspace: false)
                    .frame(width: chatW)
            }
        }
    }

    @ViewBuilder
    private func splitContent(totalWidth: CGFloat, totalHeight: CGFloat, replaceWorkspaceWithFullChat: Bool = false) -> some View {
        let activityBarWidth: CGFloat = 42
        let dividerWidth: CGFloat = 7
        let remainingAfterActivity = max(320, totalWidth - activityBarWidth - 1)

        HStack(spacing: 0) {
            activityBar
                .frame(width: activityBarWidth)

            Rectangle()
                .fill(theme.hairline)
                .frame(width: 1)

            if viewModel.isSidebarVisible {
                let maxSidebar = max(220, min(500, remainingAfterActivity * 0.42))
                let clampedSidebar = min(max(220, viewModel.sidebarWidth), maxSidebar)
                let contentWidth = max(320, remainingAfterActivity - clampedSidebar - dividerWidth)

                FolderSidebarView(viewModel: viewModel)
                    .frame(width: clampedSidebar)

                PaneSplitDivider(
                    theme: theme,
                    onChanged: { delta in
                        if dragStartSidebarWidth == nil {
                            dragStartSidebarWidth = clampedSidebar
                        }
                        let base = dragStartSidebarWidth ?? clampedSidebar
                        viewModel.sidebarWidth = min(max(base + delta, 220), maxSidebar)
                    },
                    onEnded: {
                        dragStartSidebarWidth = nil
                        viewModel.persistWindowLayoutPreferences()
                    }
                )

                mainAreaWithInlineMedia(
                    width: contentWidth,
                    height: totalHeight,
                    replaceWorkspaceWithFullChat: replaceWorkspaceWithFullChat
                )
            } else {
                mainAreaWithInlineMedia(
                    width: remainingAfterActivity,
                    height: totalHeight,
                    replaceWorkspaceWithFullChat: replaceWorkspaceWithFullChat
                )
            }
        }
    }

    @ViewBuilder
    private func mainAreaWithInlineMedia(width: CGFloat, height: CGFloat, replaceWorkspaceWithFullChat: Bool) -> some View {
        ZStack {
            if replaceWorkspaceWithFullChat {
                BranchChatPanelView(viewModel: viewModel, isFullWorkspace: true)
                    .frame(width: width, height: height)
            } else {
                workspacePanes(totalWidth: width, totalHeight: height)
                    .frame(width: width, height: height)
            }

            if let mediaVM = viewModel.inlineMediaViewModel {
                MarkdownMediaWindowView(
                    viewModel: mediaVM,
                    isInlineOverlay: true,
                    onPopOut: {
                        viewModel.popOutInlineMediaLightbox()
                    },
                    onClose: {
                        viewModel.closeInlineMediaLightbox()
                    }
                )
                .frame(width: width, height: height)
                .transition(.opacity)
                .zIndex(50)
            }
        }
    }

    private var activityBar: some View {
        VStack(spacing: 6) {
            ActivityBarIconButton(
                systemImage: "bubble.left.and.text.bubble.right",
                isActive: viewModel.isSidebarVisible && viewModel.sidebarTab == .sessions,
                badgeCount: viewModel.detachedChats.count + viewModel.branchChats.count,
                theme: theme,
                tooltip: "Chats — Branch Chats & Agent Sessions"
            ) {
                viewModel.toggleActivityTab(.sessions)
            }

            ActivityBarIconButton(
                systemImage: "doc.on.doc",
                isActive: viewModel.isSidebarVisible && viewModel.sidebarTab == .files,
                badgeCount: 0,
                theme: theme,
                tooltip: "Files — Open & Hide Navigator (⌘B)"
            ) {
                viewModel.toggleActivityTab(.files)
            }

            ActivityBarIconButton(
                systemImage: "text.magnifyingglass",
                isActive: viewModel.isSidebarVisible && viewModel.sidebarTab == .search,
                badgeCount: viewModel.workspaceSearchResult?.totalMatchCount ?? 0,
                theme: theme,
                tooltip: "Search in Workspace (⇧⌘F)"
            ) {
                viewModel.toggleActivityTab(.search)
            }

            ActivityBarIconButton(
                systemImage: "magnifyingglass",
                isActive: viewModel.isQuickOpenPresented,
                badgeCount: 0,
                theme: theme,
                tooltip: "Quick Open File (⌘P)"
            ) {
                if viewModel.workspaceFolderURL != nil {
                    viewModel.openQuickOpen()
                } else {
                    viewModel.openDocumentPanel()
                }
            }

            ActivityBarIconButton(
                systemImage: "arrow.triangle.branch",
                isActive: viewModel.isSidebarVisible && viewModel.sidebarTab == .git,
                badgeCount: viewModel.isGitRepository ? viewModel.gitWorkingChangesCount : 0,
                theme: theme,
                tooltip: "Source Control — Git Changes (⇧⌘G)"
            ) {
                viewModel.toggleActivityTab(.git)
            }

            if viewModel.showDatabaseSidebarModule {
                ActivityBarIconButton(
                    systemImage: "cylinder.split.1x2",
                    isActive: viewModel.isSidebarVisible && viewModel.sidebarTab == .database,
                    badgeCount: viewModel.pgDockerStatus.containerRunning ? viewModel.pgDockerStatus.databases.count : 0,
                    theme: theme,
                    tooltip: "Database Navigator — Local PostgreSQL (⇧⌘D)"
                ) {
                    viewModel.toggleActivityTab(.database)
                }
            }

            Spacer(minLength: 0)

            ActivityBarIconButton(
                systemImage: "gearshape",
                isActive: viewModel.isSettingsPresented,
                badgeCount: 0,
                theme: theme,
                tooltip: "Settings (⌘,)"
            ) {
                viewModel.isSettingsPresented = true
            }
        }
        .padding(.vertical, 8)
        .frame(maxHeight: .infinity)
        .background(theme.isBlueprint ? theme.statusBarBackground : theme.sidebarBackground)
    }

    @ViewBuilder
    private func editorAndDiagramSplit(totalWidth: CGFloat, totalHeight: CGFloat) -> some View {
        let dividerSize: CGFloat = 7
        if viewModel.diagramPlacement == .below {
            let minPaneH: CGFloat = 160
            let remainingH = max(minPaneH * 2, totalHeight - dividerSize)
            let maxTopH = max(minPaneH, remainingH - minPaneH)
            let topH = min(max(remainingH * viewModel.verticalSplitRatio, minPaneH), maxTopH)

            VStack(spacing: 0) {
                editorPane
                    .frame(height: topH)

                HorizontalPaneSplitDivider(
                    theme: theme,
                    onChanged: { delta in
                        if dragStartVerticalRatio == nil {
                            dragStartVerticalRatio = viewModel.verticalSplitRatio
                        }
                        let base = dragStartVerticalRatio ?? viewModel.verticalSplitRatio
                        let next = (base * remainingH + delta) / max(1, remainingH)
                        viewModel.verticalSplitRatio = min(max(next, minPaneH / remainingH), maxTopH / remainingH)
                    },
                    onEnded: {
                        dragStartVerticalRatio = nil
                        viewModel.persistWindowLayoutPreferences()
                    }
                )

                previewPane
                    .frame(maxHeight: .infinity)
            }
            .frame(width: totalWidth)
        } else {
            let minTextW: CGFloat = 220
            let remaining = max(280, totalWidth - dividerSize)
            let maxTextW = max(minTextW, remaining - minTextW)
            let textW = min(max(remaining * viewModel.textSplitRatio, minTextW), maxTextW)

            HStack(spacing: 0) {
                editorPane
                    .frame(width: textW)

                PaneSplitDivider(
                    theme: theme,
                    onChanged: { delta in
                        if dragStartRatio == nil {
                            dragStartRatio = viewModel.textSplitRatio
                        }
                        let base = dragStartRatio ?? viewModel.textSplitRatio
                        let next = (base * remaining + delta) / max(1, remaining)
                        viewModel.textSplitRatio = min(max(next, minTextW / remaining), maxTextW / remaining)
                    },
                    onEnded: {
                        dragStartRatio = nil
                        viewModel.persistWindowLayoutPreferences()
                    }
                )

                previewPane
                    .frame(maxWidth: .infinity)
            }
        }
    }

    @ViewBuilder
    private func workspacePanes(totalWidth: CGFloat, totalHeight: CGFloat) -> some View {
        if !viewModel.hasActiveDocument {
            WelcomeStartView(viewModel: viewModel)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if viewModel.secondarySplitFileURL != nil {
            let minPrimaryW: CGFloat = 420
            let minSecondaryW: CGFloat = 280
            let dividerW: CGFloat = 7
            let avail = max(minPrimaryW + minSecondaryW, totalWidth - dividerW)
            let targetSecW = min(max(avail * viewModel.secondarySplitRatio, minSecondaryW), max(minSecondaryW, avail - minPrimaryW))
            let primaryW = max(minPrimaryW, avail - targetSecW)

            HStack(spacing: 0) {
                documentWorkspacePanes(totalWidth: primaryW, totalHeight: totalHeight)
                    .frame(width: primaryW)

                PaneSplitDivider(
                    theme: theme,
                    onChanged: { delta in
                        let nextW = targetSecW - delta
                        let nextRatio = min(max(nextW / max(1, avail), 0.22), 0.60)
                        viewModel.secondarySplitRatio = nextRatio
                    },
                    onEnded: {}
                )

                SecondarySplitPaneView(viewModel: viewModel)
                    .frame(width: targetSecW)
            }
        } else {
            documentWorkspacePanes(totalWidth: totalWidth, totalHeight: totalHeight)
        }
    }

    private var branchReviewStrip: some View {
        let files = viewModel.branchReviewFiles
        let idx = viewModel.branchReviewIndex
        let currentRel = (idx >= 0 && idx < files.count) ? files[idx].relativePath : ""
        return HStack(spacing: 8) {
            Label("BRANCH REVIEW", systemImage: "checklist")
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.accent)

            Text("\(min(idx + 1, files.count)) / \(files.count)")
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced).monospacedDigit())
                .padding(.horizontal, 6)
                .padding(.vertical, 1.5)
                .background(theme.accent.opacity(0.14))
                .foregroundStyle(theme.accent)
                .clipShape(Capsule())

            Menu {
                ForEach(Array(files.enumerated()), id: \.element.id) { i, f in
                    let revCount = viewModel.openReviewCount(forRelativePath: f.relativePath)
                    Button {
                        viewModel.branchReviewNavigate(to: i)
                    } label: {
                        let suffix = revCount > 0 ? " (\(revCount)💬)" : ""
                        let prefix = i == idx ? "✓ " : ""
                        Text("\(prefix)\(f.relativePath)\(suffix)")
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(currentRel)
                        .font(.system(size: 11, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 2.5)
                .background(theme.controlBackground)
                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize(horizontal: true, vertical: false)

            Button {
                viewModel.branchReviewPrevious()
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .disabled(files.count <= 1)
            .help("Previous changed file")

            Button {
                viewModel.branchReviewNext()
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .disabled(files.count <= 1)
            .help("Next changed file")

            Spacer()

            Button {
                viewModel.sendBranchReviewToChat()
            } label: {
                Label("Send Review to Chat", systemImage: "bubble.left.and.text.bubble.right")
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)

            Button("Exit") {
                viewModel.exitBranchDiffReview()
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(theme.accent.opacity(0.06))
    }

    @ViewBuilder
    private func documentWorkspacePanes(totalWidth: CGFloat, totalHeight: CGFloat) -> some View {
        if viewModel.documentMode == .sqlDDL && viewModel.sqlWorkbenchMode == .console && !viewModel.isCompareModeActive {
            let dividerWidth: CGFloat = 7
            let minInspectorW: CGFloat = 250
            if viewModel.isInspectorVisible {
                let maxInspector = max(minInspectorW, totalWidth - 460)
                let clampedInspector = min(max(minInspectorW, viewModel.inspectorWidth), maxInspector)
                let remaining = max(320, totalWidth - clampedInspector - dividerWidth)
                HStack(spacing: 0) {
                    sqlConsoleWorkspace(totalWidth: remaining, totalHeight: totalHeight)
                    PaneSplitDivider(
                        theme: theme,
                        onChanged: { delta in
                            if dragStartInspectorWidth == nil {
                                dragStartInspectorWidth = clampedInspector
                            }
                            let base = dragStartInspectorWidth ?? clampedInspector
                            viewModel.inspectorWidth = min(max(base - delta, minInspectorW), maxInspector)
                        },
                        onEnded: {
                            dragStartInspectorWidth = nil
                            viewModel.persistWindowLayoutPreferences()
                        }
                    )
                    InspectorPanelView(viewModel: viewModel)
                        .frame(width: clampedInspector)
                }
            } else {
                sqlConsoleWorkspace(totalWidth: totalWidth, totalHeight: totalHeight)
            }
        } else {
            standardDocumentWorkspacePanes(totalWidth: totalWidth, totalHeight: totalHeight)
        }
    }

    @ViewBuilder
    private func sqlConsoleWorkspace(totalWidth: CGFloat, totalHeight: CGFloat) -> some View {
        let dividerSize: CGFloat = 7
        let minTopH: CGFloat = 140
        let minBottomH: CGFloat = 150
        let remainingH = max(minTopH + minBottomH, totalHeight - dividerSize)
        let maxTopH = max(minTopH, remainingH - minBottomH)
        let topH = min(max(remainingH * viewModel.sqlConsoleSplitRatio, minTopH), maxTopH)

        VStack(spacing: 0) {
            VStack(spacing: 0) {
                sqlConsoleToolbar
                Divider()
                CodeEditorView(
                    text: viewModel.sourceCode,
                    documentIdentity: viewModel.activeDocumentIdentity,
                    documentMode: viewModel.documentMode,
                    jsonDataFlavor: viewModel.jsonDataFlavor,
                    isDark: theme.isDark,
                    errorLine: viewModel.syntaxError?.line,
                    jumpToLineTrigger: viewModel.jumpToLineTrigger,
                    livePGCatalog: viewModel.activePGCatalog,
                    insertTextTrigger: viewModel.insertTextTrigger,
                    onSelectionChanged: { range in
                        viewModel.editorSelectedRange = range
                    },
                    onRunStatementShortcut: {
                        viewModel.runCurrentStatementInPGDocker(explain: false)
                    },
                    onRunScriptShortcut: {
                        viewModel.runActiveSQLInPGDocker(freshDatabase: false)
                    },
                    onTextEdited: { newText in
                        viewModel.updateCodeFromEditor(newText)
                    },
                    onCursorPositionChanged: { line, col in
                        viewModel.updateCursorPosition(line: line, column: col)
                    }
                )
            }
            .frame(height: topH)

            HorizontalPaneSplitDivider(
                theme: theme,
                onChanged: { delta in
                    if dragStartVerticalRatio == nil {
                        dragStartVerticalRatio = viewModel.sqlConsoleSplitRatio
                    }
                    let base = dragStartVerticalRatio ?? viewModel.sqlConsoleSplitRatio
                    let next = (base * remainingH + delta) / max(1, remainingH)
                    viewModel.sqlConsoleSplitRatio = min(max(next, minTopH / remainingH), maxTopH / remainingH)
                },
                onEnded: {
                    dragStartVerticalRatio = nil
                    viewModel.persistWindowLayoutPreferences()
                }
            )

            PGWorkbenchResultsView(viewModel: viewModel, showDismissButton: false)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: totalWidth, height: totalHeight)
    }

    private var sqlConsoleToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Picker("View", selection: $viewModel.sqlWorkbenchMode) {
                    ForEach(SQLWorkbenchViewMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 170)

                Divider().frame(height: 14)

                // Status + DB Selector
                HStack(spacing: 5) {
                    Circle()
                        .fill(viewModel.pgDockerStatus.containerRunning ? Color.green : (viewModel.pgDockerStatus.daemonRunning ? Color.orange : Color.red.opacity(0.85)))
                        .frame(width: 7, height: 7)

                    if viewModel.pgDockerStatus.databases.isEmpty {
                        Button(viewModel.pgDockerStatus.daemonRunning ? "Start PG" : "Launch Docker") {
                            if viewModel.pgDockerStatus.daemonRunning {
                                viewModel.startPGDocker()
                            } else {
                                viewModel.openDockerDesktop()
                            }
                        }
                        .controlSize(.small)
                    } else {
                        Picker("Database", selection: Binding(
                            get: { viewModel.pgSelectedDatabase },
                            set: { viewModel.selectPGDatabase($0) }
                        )) {
                            ForEach(viewModel.pgDockerStatus.databases, id: \.self) { db in
                                Text(db).tag(db)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 155)
                    }
                }

                Divider().frame(height: 14)

                Button {
                    viewModel.runCurrentStatementInPGDocker(explain: false)
                } label: {
                    Label("Run (⌘↩)", systemImage: "play.fill")
                        .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(viewModel.isRunningPGQuery)
                .help("Run selected SQL or statement under cursor (⌘↩)")

                Button {
                    viewModel.runActiveSQLInPGDocker(freshDatabase: false)
                } label: {
                    Label("Script", systemImage: "play.square.stack")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(viewModel.isRunningPGQuery)
                .help("Run entire SQL script (⇧⌘↩)")

                Button {
                    viewModel.runCurrentStatementInPGDocker(explain: true)
                } label: {
                    Label("Explain", systemImage: "gauge.with.dots.needle.33percent")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(viewModel.isRunningPGQuery)
                .help("Run EXPLAIN (ANALYZE, BUFFERS) on statement at cursor")

                Divider().frame(height: 14)

                Picker("Limit", selection: $viewModel.pgPreviewRowLimit) {
                    Text("100").tag(100)
                    Text("500").tag(500)
                    Text("1000").tag(1000)
                }
                .labelsHidden()
                .frame(width: 68)
                .help("Default table preview LIMIT")

                Button {
                    viewModel.toggleActivityTab(.database)
                } label: {
                    Image(systemName: "cylinder.split.1x2")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Toggle Database Navigator (⇧⌘D)")

                Button {
                    viewModel.createBlankSQLConsole()
                } label: {
                    Image(systemName: "plus")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("New SQL Console")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
        }
        .background(theme.toolbarBackground)
    }

    @ViewBuilder
    private func standardDocumentWorkspacePanes(totalWidth: CGFloat, totalHeight: CGFloat) -> some View {
        let showText = viewModel.isTextVisible
        let showDiagram = viewModel.isDiagramVisible
        let showParams = viewModel.isInspectorVisible
        let dividerWidth: CGFloat = 7
        let minInspectorW: CGFloat = 250

        switch (showText, showDiagram, showParams) {
        case (true, true, true):
            let maxInspector = max(minInspectorW, totalWidth - 460)
            let clampedInspector = min(max(minInspectorW, viewModel.inspectorWidth), maxInspector)
            let remaining = max(280, totalWidth - clampedInspector - dividerWidth)

            HStack(spacing: 0) {
                editorAndDiagramSplit(totalWidth: remaining, totalHeight: totalHeight)

                PaneSplitDivider(
                    theme: theme,
                    onChanged: { delta in
                        if dragStartInspectorWidth == nil {
                            dragStartInspectorWidth = clampedInspector
                        }
                        let base = dragStartInspectorWidth ?? clampedInspector
                        viewModel.inspectorWidth = min(max(base - delta, minInspectorW), maxInspector)
                    },
                    onEnded: {
                        dragStartInspectorWidth = nil
                        viewModel.persistWindowLayoutPreferences()
                    }
                )

                InspectorPanelView(viewModel: viewModel)
                    .frame(width: clampedInspector)
            }

        case (true, true, false):
            editorAndDiagramSplit(totalWidth: totalWidth, totalHeight: totalHeight)

        case (true, false, true):
            let maxInspector = max(minInspectorW, totalWidth - 300)
            let clampedInspector = min(max(minInspectorW, viewModel.inspectorWidth), maxInspector)
            HStack(spacing: 0) {
                editorPane
                    .frame(maxWidth: .infinity)

                PaneSplitDivider(
                    theme: theme,
                    onChanged: { delta in
                        if dragStartInspectorWidth == nil {
                            dragStartInspectorWidth = clampedInspector
                        }
                        let base = dragStartInspectorWidth ?? clampedInspector
                        viewModel.inspectorWidth = min(max(base - delta, minInspectorW), maxInspector)
                    },
                    onEnded: {
                        dragStartInspectorWidth = nil
                        viewModel.persistWindowLayoutPreferences()
                    }
                )

                InspectorPanelView(viewModel: viewModel)
                    .frame(width: clampedInspector)
            }

        case (false, true, true):
            let maxInspector = max(minInspectorW, totalWidth - 300)
            let clampedInspector = min(max(minInspectorW, viewModel.inspectorWidth), maxInspector)
            HStack(spacing: 0) {
                previewPane
                    .frame(maxWidth: .infinity)

                PaneSplitDivider(
                    theme: theme,
                    onChanged: { delta in
                        if dragStartInspectorWidth == nil {
                            dragStartInspectorWidth = clampedInspector
                        }
                        let base = dragStartInspectorWidth ?? clampedInspector
                        viewModel.inspectorWidth = min(max(base - delta, minInspectorW), maxInspector)
                    },
                    onEnded: {
                        dragStartInspectorWidth = nil
                        viewModel.persistWindowLayoutPreferences()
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
            HStack(spacing: 2) {
                Menu {
                    Section("New File") {
                        ForEach(AppFileTypeCategory.allCases) { category in
                            Button {
                                category.createBlank(using: viewModel)
                            } label: {
                                Label(category.blankLabel, systemImage: category.systemImage)
                            }
                        }
                        Button {
                            viewModel.createBlankSQLConsole()
                        } label: {
                            Label("New SQL Query Console (.sql)", systemImage: "terminal")
                        }
                    }

                    Divider()

                    Menu("From Template") {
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
                            Divider()
                        }

                        ForEach(AppFileTypeCategory.allCases) { category in
                            let matches = viewModel.builtInTemplates.filter { category.matches($0.kind) }
                            if matches.count > 1 {
                                Menu("\(category.title) (\(category.extensionLabel))") {
                                    ForEach(matches) { template in
                                        Button {
                                            viewModel.createFromTemplate(template)
                                        } label: {
                                            Label(template.name, systemImage: template.kind.systemImage)
                                        }
                                    }
                                }
                            } else if let single = matches.first {
                                Button {
                                    viewModel.createFromTemplate(single)
                                } label: {
                                    Label(single.name, systemImage: single.kind.systemImage)
                                }
                            }
                        }
                    }

                    if viewModel.workspaceFolderURL != nil {
                        Menu("New File in Folder…") {
                            Section("Blank File") {
                                ForEach(AppFileTypeCategory.allCases) { category in
                                    Button {
                                        viewModel.createNewBlankFileInFolder(kind: category.defaultDiagramKind)
                                    } label: {
                                        Label(category.blankLabel, systemImage: category.systemImage)
                                    }
                                }
                            }

                            Divider()

                            Menu("From Template") {
                                if !viewModel.customTemplates.isEmpty {
                                    Section("Custom Templates") {
                                        ForEach(viewModel.customTemplates) { template in
                                            Button {
                                                viewModel.createNewDiagramInFolder(template: template)
                                            } label: {
                                                Label(template.name, systemImage: template.kind.systemImage)
                                            }
                                        }
                                    }
                                    Divider()
                                }

                                ForEach(AppFileTypeCategory.allCases) { category in
                                    let matches = viewModel.builtInTemplates.filter { category.matches($0.kind) }
                                    if matches.count > 1 {
                                        Menu("\(category.title) (\(category.extensionLabel))") {
                                            ForEach(matches) { template in
                                                Button {
                                                    viewModel.createNewDiagramInFolder(template: template)
                                                } label: {
                                                    Label(template.name, systemImage: template.kind.systemImage)
                                                }
                                            }
                                        }
                                    } else if let single = matches.first {
                                        Button {
                                            viewModel.createNewDiagramInFolder(template: single)
                                        } label: {
                                            Label(single.name, systemImage: single.kind.systemImage)
                                        }
                                    }
                                }
                            }
                        }
                    }

                    Divider()

                    Button {
                        viewModel.importEFMigrationsPanel()
                    } label: {
                        Label("Import EF Core Migrations to SQL…", systemImage: "arrow.down.doc")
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
                        Label("Manage Templates…", systemImage: "slider.horizontal.3")
                    }
                } label: {
                    ToolbarGhostMenuLabel(
                        title: "New",
                        systemImage: "doc.badge.plus",
                        theme: theme
                    )
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .pointingHandCursor()
                .help("Create a new diagram from a template or manage templates (⌘N)")

                ToolbarGhostButton(
                    title: "Open",
                    systemImage: "doc",
                    isAccent: false,
                    isDisabled: false,
                    theme: theme,
                    helpText: "Open file (⌘O)"
                ) {
                    viewModel.openDocumentPanel()
                }

                ToolbarGhostButton(
                    title: "Folder",
                    systemImage: "folder",
                    isAccent: false,
                    isDisabled: false,
                    theme: theme,
                    helpText: "Open workspace folder (⇧⌘O)"
                ) {
                    viewModel.openFolderPanel()
                }

                Rectangle()
                    .fill(theme.hairline)
                    .frame(width: 1, height: 14)
                    .padding(.horizontal, 4)

                ToolbarGhostButton(
                    title: "Save",
                    systemImage: "square.and.arrow.down",
                    isAccent: viewModel.isDirty,
                    isDisabled: !viewModel.hasActiveDocument,
                    theme: theme,
                    helpText: "Save active file (⌘S)"
                ) {
                    viewModel.saveDocument()
                }
            }

            Spacer(minLength: 10)

            // Window Management Controls (Split | Editor | Diagram | Inspector | Theme)
            HStack(spacing: 2) {
                ModernPaneIconToggle(
                    title: viewModel.diagramPlacement == .beside ? "Move Diagram Below Editor" : "Move Diagram Beside Editor",
                    systemImage: viewModel.diagramPlacement == .beside ? "rectangle.split.1x2" : "rectangle.split.2x1",
                    isOn: viewModel.diagramPlacement == .below,
                    shortcutHint: nil,
                    theme: theme
                ) {
                    viewModel.toggleDiagramPlacement()
                }

                ModernPaneIconToggle(
                    title: "Show/Hide Code Editor",
                    systemImage: "chevron.left.forwardslash.chevron.right",
                    isOn: viewModel.isTextVisible,
                    shortcutHint: "⌘1",
                    theme: theme
                ) {
                    viewModel.toggleTextPane()
                }

                ModernPaneIconToggle(
                    title: "Show/Hide Diagram Viewer",
                    systemImage: viewModel.diagramPlacement == .below ? "rectangle.bottomhalf.inset.filled" : "rectangle.righthalf.inset.filled",
                    isOn: viewModel.isDiagramVisible,
                    shortcutHint: "⌘2",
                    theme: theme
                ) {
                    viewModel.toggleDiagramPane()
                }

                ModernPaneIconToggle(
                    title: "Show/Hide Outline, Inspector & Comments",
                    systemImage: "sidebar.right",
                    isOn: viewModel.isInspectorVisible,
                    shortcutHint: "⌘3",
                    theme: theme
                ) {
                    viewModel.toggleParamsPane()
                }

                Rectangle()
                    .fill(theme.hairline)
                    .frame(width: 1, height: 14)
                    .padding(.horizontal, 2)

                ModernPaneIconToggle(
                    title: "Theme: \(viewModel.appearanceTheme.rawValue) — Switch Theme",
                    systemImage: viewModel.appearanceTheme.iconName,
                    isOn: viewModel.appearanceTheme != .system,
                    shortcutHint: "⌥⌘T",
                    theme: theme
                ) {
                    viewModel.toggleAppearanceTheme()
                }

                Rectangle()
                    .fill(theme.hairline)
                    .frame(width: 1, height: 14)
                    .padding(.horizontal, 2)

                ModernPaneIconToggle(
                    title: "Keyboard Shortcuts",
                    systemImage: "keyboard",
                    isOn: viewModel.isShortcutsSheetPresented,
                    shortcutHint: "⌘/",
                    theme: theme
                ) {
                    viewModel.isShortcutsSheetPresented.toggle()
                }
                .popover(isPresented: $viewModel.isShortcutsSheetPresented, arrowEdge: .bottom) {
                    ShortcutsPopoverView(viewModel: viewModel)
                }

                ModernPaneIconToggle(
                    title: "Topograph Manual",
                    systemImage: "book.closed",
                    isOn: false,
                    shortcutHint: "⇧⌘/",
                    theme: theme
                ) {
                    viewModel.onRequestOpenManual?(nil)
                }
            }
            .padding(2)
            .background(theme.controlBackground)
            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius + 2))
            .overlay(
                RoundedRectangle(cornerRadius: theme.cornerRadius + 2)
                    .stroke(theme.hairline, lineWidth: 1)
            )
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.toolbarBackground)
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
                Button {
                    viewModel.jumpToSyntaxErrorLine()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text("Syntax Error (Line \(err.line))")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.orange)
                    }
                }
                .buttonStyle(.plain)
                .help("Open code editor and jump to line \(err.line)")
            } else if let transient = viewModel.statusMessage {
                Label(
                    transient,
                    systemImage: viewModel.statusIsWarning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill"
                )
                .font(.caption)
                .foregroundStyle(viewModel.statusIsWarning ? theme.accentAmber : .green)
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

    private var editorTabsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(viewModel.openEditorsList) { item in
                    EditorTabItemView(
                        item: item,
                        theme: theme,
                        canCloseToRight: viewModel.canCloseOpenEditorsToRight(of: item),
                        onSelect: { viewModel.selectOpenEditor(item) },
                        onPin: { viewModel.pinOpenEditor(item) },
                        onClose: { viewModel.closeOpenEditor(item) },
                        onCloseToRight: { viewModel.closeOpenEditorsToRight(of: item) },
                        onCloseAll: { viewModel.closeAllOpenEditors() },
                        onSave: { viewModel.saveOpenEditor(item) },
                        onOpenInNewWindow: {
                            if let url = item.url { viewModel.openFileInNewWindow(url) }
                        },
                        onMoveToNewWindow: {
                            viewModel.moveOpenEditorToNewWindow(item)
                        },
                        onOpenToSide: {
                            if let url = item.url { viewModel.openInSecondarySplit(url) }
                        }
                    )
                }
            }
        }
        .frame(height: 30)
        .background(theme.isBlueprint ? theme.statusBarBackground : theme.toolbarBackground)
    }

    private var editorPane: some View {
        VStack(spacing: 0) {
            editorTabsBar
            Rectangle()
                .fill(theme.hairline)
                .frame(height: 1)

            breadcrumbBar
            Rectangle()
                .fill(theme.hairline)
                .frame(height: 1)

            if viewModel.hasExternalDiskConflict {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                        .foregroundStyle(theme.accentAmber)
                    Text("File was modified externally (by an agent or another editor).")
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    Spacer()
                    Button("Reload from Disk") {
                        viewModel.reloadExternalDiskConflict()
                    }
                    .controlSize(.small)
                    Button("Compare") {
                        viewModel.compareExternalDiskConflict()
                    }
                    .controlSize(.small)
                    Button("Keep Mine") {
                        viewModel.dismissExternalDiskConflict()
                    }
                    .controlSize(.small)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(theme.accentAmber.opacity(0.14))
                Rectangle().fill(theme.accentAmber.opacity(0.45)).frame(height: 1)
            }

            if viewModel.documentMode == .markdown {
                MarkdownFormattingToolbarView(viewModel: viewModel, theme: theme)
                Rectangle()
                    .fill(theme.hairline)
                    .frame(height: 1)
            } else if viewModel.documentMode == .plantUML {
                PlantUMLToolbarView(viewModel: viewModel, theme: theme)
                Rectangle()
                    .fill(theme.hairline)
                    .frame(height: 1)
            }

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
                    if viewModel.documentMode == .plantUML && viewModel.rawErrorSVG != nil {
                        Button(viewModel.showRawErrorDiagram ? "Last Valid" : "Error View") {
                            viewModel.showRawErrorDiagram.toggle()
                        }
                        .controlSize(.small)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.14))

                Divider()
            }

            CodeEditorView(
                text: viewModel.sourceCode,
                documentIdentity: viewModel.activeDocumentIdentity,
                documentMode: viewModel.documentMode,
                jsonDataFlavor: viewModel.jsonDataFlavor,
                isDark: theme.isDark,
                errorLine: viewModel.syntaxError?.line,
                jumpToLineTrigger: viewModel.jumpToLineTrigger,
                livePGCatalog: viewModel.documentMode == .sqlDDL ? viewModel.activePGCatalog : nil,
                insertTextTrigger: viewModel.insertTextTrigger,
                markdownFormatTrigger: viewModel.markdownFormatTrigger,
                editorUtilityTrigger: viewModel.editorUtilityTrigger,
                onSelectionChanged: { range in
                    viewModel.editorSelectedRange = range
                },
                onRunStatementShortcut: {
                    viewModel.runCurrentStatementInPGDocker(explain: false)
                },
                onRunScriptShortcut: {
                    viewModel.runActiveSQLInPGDocker(freshDatabase: false)
                },
                onTextEdited: { newText in
                    viewModel.updateCodeFromEditor(newText)
                },
                onCursorPositionChanged: { line, col in
                    viewModel.updateCursorPosition(line: line, column: col)
                }
            )
        }
    }

    // MARK: - Top Breadcrumb Navigation Bar

    private var breadcrumbBar: some View {
        HStack(spacing: 6) {
            if viewModel.canNavigateBack || viewModel.canNavigateForward {
                HStack(spacing: 4) {
                    if let backEntry = viewModel.navigationBackEntry {
                        Button {
                            viewModel.navigateBack()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "arrow.left")
                                    .font(.system(size: 9.5, weight: .bold))
                                Text(backEntry.displayName)
                                    .font(.system(size: 10.5, weight: .semibold))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .frame(maxWidth: 170, alignment: .leading)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(theme.accent.opacity(0.16))
                            .foregroundStyle(theme.accent)
                            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                            .overlay(
                                RoundedRectangle(cornerRadius: theme.cornerRadius)
                                    .stroke(theme.accent.opacity(0.35), lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .help(viewModel.navigationBackTooltip)
                    }

                    if let forwardEntry = viewModel.navigationForwardEntry {
                        Button {
                            viewModel.navigateForward()
                        } label: {
                            Image(systemName: "arrow.right")
                                .font(.system(size: 9.5, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3)
                                .background(theme.controlBackground)
                                .foregroundStyle(theme.secondaryText)
                                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                                .overlay(
                                    RoundedRectangle(cornerRadius: theme.cornerRadius)
                                        .stroke(theme.hairline, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .help("Forward to \(forwardEntry.fileName) (⌘])")
                    }
                }

                Rectangle()
                    .fill(theme.hairline)
                    .frame(width: 1, height: 12)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Array(viewModel.activeFileBreadcrumbs.enumerated()), id: \.element.id) { idx, segment in
                        if idx > 0 {
                            if theme.isBlueprint {
                                Text("/")
                                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(theme.tertiaryText)
                            } else {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 8.5, weight: .semibold))
                                    .foregroundStyle(theme.tertiaryText)
                            }
                        }

                        Button {
                            viewModel.focusBreadcrumbSegment(segment)
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: segment.isDirectory ? "folder" : documentModeIconName(viewModel.documentMode))
                                    .font(.system(size: 10))
                                    .foregroundStyle(segment.isActiveFile ? documentModeIconColor(viewModel.documentMode, theme: theme) : theme.secondaryText)

                                Text(segment.name)
                                    .font(.system(
                                        size: 11,
                                        weight: segment.isActiveFile ? .semibold : .regular,
                                        design: theme.isBlueprint ? .monospaced : .default
                                    ))
                                    .foregroundStyle(segment.isActiveFile ? theme.primaryText : theme.secondaryText)
                            }
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("Reveal “\(segment.name)” in Explorer Sidebar")
                    }
                }
            }

            Spacer(minLength: 8)

            if viewModel.canCompareActiveFileWithBaseBranch {
                Button {
                    viewModel.compareActiveFileWithBaseBranch()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "square.on.square.dashed")
                            .font(.system(size: 9.5))
                        Text("vs \(viewModel.gitSnapshot.baseBranchName)")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(theme.accentAmber.opacity(0.14))
                    .foregroundStyle(theme.accentAmber)
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                }
                .buttonStyle(.plain)
                .help("Compare this file against \(viewModel.gitSnapshot.baseBranchName)")
            }

            if viewModel.isGitRepository, let lastCommit = viewModel.activeFileLastCommit, !lastCommit.shortHash.isEmpty {
                Button {
                    viewModel.openProvenancePopover()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 9.5))
                        Text(lastCommit.shortHash)
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(theme.accent.opacity(0.13))
                    .foregroundStyle(theme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                }
                .buttonStyle(.plain)
                .help("Inspect exact Git commit provenance (\(lastCommit.subject))")
                .popover(isPresented: $viewModel.isProvenancePopoverPresented, arrowEdge: .bottom) {
                    GitProvenancePopoverView(viewModel: viewModel)
                }
            }

            if viewModel.workspaceFolderURL != nil {
                Button {
                    viewModel.openQuickOpen()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 9.5))
                        Text("Quick Open")
                            .font(.system(size: 10, weight: .medium, design: theme.isBlueprint ? .monospaced : .default))
                        Text("⌘P")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .foregroundStyle(theme.accent)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(theme.controlBackground)
                    .foregroundStyle(theme.secondaryText)
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                    .overlay(
                        RoundedRectangle(cornerRadius: theme.cornerRadius)
                            .stroke(theme.hairline, lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .help("Quick Open file by name or path (⌘P)")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 24)
        .background(theme.isBlueprint ? theme.statusBarBackground : theme.toolbarBackground.opacity(0.85))
    }

    // MARK: - Bottom Engineering Telemetry Status Bar

    private var telemetryStatusBar: some View {
        HStack(spacing: 10) {
            if viewModel.workspaceFolderURL != nil {
                Button {
                    viewModel.openLintDiagnostics()
                } label: {
                    HStack(spacing: 4) {
                        if let report = viewModel.workspaceLintReport {
                            if report.errorCount > 0 {
                                Image(systemName: "xmark.octagon.fill")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.red)
                                Text("\(report.errorCount)")
                                    .foregroundStyle(.red)
                            }
                            if report.warningCount > 0 {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(theme.accentAmber)
                                Text("\(report.warningCount)")
                                    .foregroundStyle(theme.accentAmber)
                            }
                            if report.errorCount == 0 && report.warningCount == 0 {
                                Image(systemName: "checkmark.circle.fill")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(theme.accentNominal)
                                Text("0")
                                    .foregroundStyle(theme.secondaryText)
                            }
                        } else {
                            Image(systemName: "checklist.checked")
                                .font(.system(size: 9.5))
                                .foregroundStyle(theme.secondaryText)
                            Text("LINT")
                                .foregroundStyle(theme.secondaryText)
                        }
                    }
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(theme.controlBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                }
                .buttonStyle(.plain)
                .help("Workspace Lint Diagnostics (⇧⌘I)")

                telemetryDivider
            }

            telemetryHealthIndicator

            telemetryDivider

            Text(viewModel.isCompareModeActive
                 ? "COMPARE:\(viewModel.compareLens.rawValue.uppercased())"
                 : telemetryModeLabel)
                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                .foregroundStyle((viewModel.isCompareModeActive || viewModel.documentMode != .plantUML) ? theme.accent : theme.secondaryText)

            telemetryDivider

            if viewModel.isGitRepository {
                Button {
                    viewModel.toggleGitSidebarFromStatusBar()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.branch")
                            .font(.system(size: 10, weight: .semibold))
                        Text(viewModel.gitSnapshot.isDetachedHead
                             ? "@\(viewModel.gitSnapshot.branchName)"
                             : viewModel.gitSnapshot.branchName)
                        if viewModel.gitWorkingChangesCount > 0 {
                            Text("• \(viewModel.gitWorkingChangesCount)")
                                .foregroundStyle(theme.accentAmber)
                        }
                    }
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(viewModel.sidebarTab == .git && viewModel.isSidebarVisible ? theme.accent : theme.secondaryText)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(viewModel.sidebarTab == .git && viewModel.isSidebarVisible ? theme.accent.opacity(0.14) : Color.clear)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                }
                .buttonStyle(.plain)
                .help("Toggle Git Changes & Commits panel (⇧⌘G)")

                telemetryDivider
            }

            Text(telemetryBufferPath)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(theme.tertiaryText)
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                if viewModel.hasActiveDocument {
                    if viewModel.documentMode == .bpmn && viewModel.bpmnElementCount > 0 {
                        Text("NODES:\(viewModel.bpmnElementCount)")
                            .foregroundStyle(theme.secondaryText)
                        telemetryDivider
                    } else if viewModel.documentMode == .whiteboard && viewModel.whiteboardElementCount > 0 {
                        Text("ITEMS:\(viewModel.whiteboardElementCount)")
                            .foregroundStyle(theme.secondaryText)
                        telemetryDivider
                    } else if viewModel.documentMode == .sqlDDL {
                        Text("TABLES:\(viewModel.sqlDDLTableCount) • RELS:\(viewModel.sqlDDLRelationCount)")
                            .foregroundStyle(theme.secondaryText)
                        telemetryDivider
                    } else if viewModel.documentMode == .swagger && viewModel.swaggerEndpointCount > 0 {
                        Text("ENDPOINTS:\(viewModel.swaggerEndpointCount)")
                            .foregroundStyle(theme.secondaryText)
                        telemetryDivider
                    } else if viewModel.documentMode == .markdown && viewModel.markdownWordCount > 0 {
                        Text("WORDS:\(viewModel.markdownWordCount)")
                            .foregroundStyle(theme.secondaryText)
                        telemetryDivider
                    } else if viewModel.documentMode == .jsonData && viewModel.jsonDataNodeCount > 0 {
                        Text(viewModel.jsonDataFlavor == .http ? "REQS:\(viewModel.jsonDataNodeCount)" : "NODES:\(viewModel.jsonDataNodeCount)")
                            .foregroundStyle(theme.secondaryText)
                        telemetryDivider
                    }

                    if viewModel.diagramPixelSize != .zero {
                        Text("\(Int(viewModel.diagramPixelSize.width))×\(Int(viewModel.diagramPixelSize.height))px")
                            .foregroundStyle(theme.secondaryText)
                        telemetryDivider
                    }

                    Text("\(viewModel.renderDurationMs)ms")
                        .foregroundStyle(theme.secondaryText)

                    telemetryDivider

                    Text("\(viewModel.zoomPercent)%")
                        .foregroundStyle(theme.secondaryText)

                    telemetryDivider

                    EditorStatusTelemetryView(telemetry: viewModel.editorTelemetry, theme: theme)

                    telemetryDivider
                }

                Button {
                    viewModel.toggleAppearanceTheme()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: viewModel.appearanceTheme.iconName)
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(viewModel.appearanceTheme.statusBadgeLabel)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(viewModel.appearanceTheme != .system ? theme.accent.opacity(0.14) : theme.controlBackground)
                    .foregroundStyle(viewModel.appearanceTheme != .system ? theme.accent : theme.secondaryText)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                }
                .buttonStyle(.plain)
                .help("Cycle Appearance Theme: System / Light / Dark (⌥⌘T)")
            }
            .font(.system(size: 10.5, design: .monospaced).monospacedDigit())
            .fixedSize()
        }
        .padding(.horizontal, 12)
        .frame(height: 24)
        .background(theme.statusBarBackground)
    }

    private var telemetryDivider: some View {
        Rectangle()
            .fill(theme.hairline)
            .frame(width: 1, height: 11)
    }

    private var telemetryBufferPath: String {
        guard viewModel.hasActiveDocument else {
            return viewModel.workspaceFolderURL?.lastPathComponent ?? "NO FOLDER OPEN"
        }
        if let url = viewModel.currentFileURL {
            return viewModel.relativeWorkspacePath(for: url)
        }
        return "BUFFER:\(viewModel.defaultUntitledFilename.uppercased())"
    }

    @ViewBuilder
    private var telemetryHealthIndicator: some View {
        if !viewModel.hasActiveDocument {
            HStack(spacing: 5) {
                Circle()
                    .fill(theme.accent)
                    .frame(width: 6, height: 6)
                Text("READY")
                    .foregroundStyle(theme.accent)
            }
            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
        } else if viewModel.isRendering {
            HStack(spacing: 5) {
                Circle()
                    .fill(theme.accent)
                    .frame(width: 6, height: 6)
                Text("RENDERING")
                    .foregroundStyle(theme.accent)
            }
            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
        } else if viewModel.engineErrorMessage != nil {
            HStack(spacing: 5) {
                Circle()
                    .fill(Color.red)
                    .frame(width: 6, height: 6)
                Text("ENGINE_ERR")
                    .foregroundStyle(.red)
            }
            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
        } else if let err = viewModel.syntaxError {
            Button {
                viewModel.jumpToSyntaxErrorLine()
            } label: {
                HStack(spacing: 5) {
                    Circle()
                        .fill(theme.accentAmber)
                        .frame(width: 6, height: 6)
                    Text("SYNTAX_ERR L\(err.line)")
                        .foregroundStyle(theme.accentAmber)
                }
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
            }
            .buttonStyle(.plain)
            .help("Jump to syntax error at line \(err.line)")
        } else if viewModel.documentMode == .bpmn && viewModel.isBPMNSimulationActive {
            HStack(spacing: 5) {
                Circle()
                    .fill(theme.accentNominal)
                    .frame(width: 6, height: 6)
                Text("SIM:LIVE")
                    .foregroundStyle(theme.accentNominal)
            }
            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
        } else {
            HStack(spacing: 5) {
                Circle()
                    .fill(theme.accentNominal)
                    .frame(width: 6, height: 6)
                Text("NOMINAL")
                    .foregroundStyle(theme.accentNominal)
            }
            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
        }
    }

    private var lineCount: Int {
        viewModel.lineCount
    }

    // MARK: - Center Live Preview Pane

    @ViewBuilder
    private var previewPane: some View {
        VStack(spacing: 0) {
            if !viewModel.isDiagramFullScreen {
                diagramViewerToolbar
                Rectangle()
                    .fill(theme.hairline)
                    .frame(height: 1)
            }

            if viewModel.isCompareModeActive {
                VStack(spacing: 0) {
                    compareControlStrip
                    Rectangle().fill(theme.hairline).frame(height: 1)
                    if viewModel.compareDocumentMode.isStructuredCompareMode {
                        StructuredCompareView(viewModel: viewModel)
                            .overlay(alignment: .topTrailing) {
                                if viewModel.isDiagramFullScreen {
                                    diagramFullScreenOverlayButton
                                }
                            }
                    } else {
                        ComparePreviewWebView(
                            payloadJSON: viewModel.comparePayloadJSON,
                            payloadRevision: viewModel.comparePayloadRevision,
                            sessionNonce: viewModel.compareSessionNonce,
                            lens: viewModel.compareLens,
                            onionOpacity: viewModel.compareOnionOpacity,
                            contextOpacity: viewModel.compareContextOpacity,
                            autoAlign: viewModel.compareAutoAlign,
                            showAdded: viewModel.compareShowAdded,
                            showRemoved: viewModel.compareShowRemoved,
                            showModified: viewModel.compareShowModified,
                            showMoved: viewModel.compareShowMoved,
                            selectedItemID: viewModel.selectedDiffItemID,
                            focusItemRequest: viewModel.focusDiffItemRequest,
                            isBlinkingBase: viewModel.isCompareBlinkingBase,
                            backdrop: viewModel.canvasBackdrop,
                            zoomPercent: viewModel.zoomPercent,
                            zoomFitNonce: viewModel.zoomFitNonce,
                            onCompareReady: { strategy, drift in
                                viewModel.handleCompareReady(strategy: strategy, layoutDriftPx: drift)
                            },
                            onCompareError: { err in
                                viewModel.handleCompareError(err)
                            },
                            onItemSelected: { itemId in
                                viewModel.selectedDiffItemID = itemId
                            },
                            onLensRequested: { lens in
                                viewModel.compareLens = lens
                            },
                            onZoomChangedFromViewport: { newZoom in
                                viewModel.zoomPercent = newZoom
                            }
                        )
                        .overlay(alignment: .topTrailing) {
                            if viewModel.isDiagramFullScreen {
                                diagramFullScreenOverlayButton
                            }
                        }
                    }
                }
            } else {
                VStack(spacing: 0) {
                    standardPreviewPane
                        .overlay(alignment: .topTrailing) {
                            if viewModel.isDiagramFullScreen {
                                diagramFullScreenOverlayButton
                            }
                        }

                    if viewModel.documentMode == .sqlDDL && (viewModel.sqlWorkbenchMode == .split || viewModel.isPGResultsDrawerVisible || viewModel.isRunningPGQuery) {
                        Divider()
                        PGWorkbenchResultsView(
                            viewModel: viewModel,
                            showDismissButton: viewModel.sqlWorkbenchMode != .split
                        )
                        .frame(
                            minHeight: viewModel.sqlWorkbenchMode == .split ? 220 : 180,
                            idealHeight: viewModel.sqlWorkbenchMode == .split ? 290 : 240,
                            maxHeight: viewModel.sqlWorkbenchMode == .split ? 460 : 380
                        )
                    } else if viewModel.isCodeLensDrawerVisible {
                        Divider()
                        CodeLensDrawerView(viewModel: viewModel)
                            .frame(minHeight: 200, idealHeight: 270, maxHeight: 420)
                    }
                }
            }
        }
    }

    private var diagramViewerToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                if viewModel.documentMode == .bpmn && !viewModel.isCompareModeActive {
                    HStack(spacing: 4) {
                        Button {
                            viewModel.toggleBPMNSimulation()
                        } label: {
                            Label(
                                viewModel.isBPMNSimulationActive ? "Stop" : "Simulate",
                                systemImage: viewModel.isBPMNSimulationActive ? "stop.circle.fill" : "play.circle"
                            )
                            .font(.caption.weight(.medium))
                        }
                        .tint(viewModel.isBPMNSimulationActive ? .teal : .accentColor)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .pointingHandCursor()
                        .help("Toggle BPMN Token Simulation (Run Marbles)")

                        if viewModel.isBPMNSimulationActive {
                            Button {
                                viewModel.resetBPMNSimulation()
                            } label: {
                                Image(systemName: "arrow.counterclockwise")
                            }
                            .controlSize(.small)
                            .pointingHandCursor()
                            .help("Reset Token Simulation")
                        }
                    }
                    .fixedSize()

                    Divider()
                        .frame(height: 14)
                }

                if viewModel.documentMode == .sqlDDL && !viewModel.isCompareModeActive {
                    HStack(spacing: 6) {
                        Picker("View", selection: $viewModel.sqlWorkbenchMode) {
                            ForEach(SQLWorkbenchViewMode.allCases) { mode in
                                Text(mode.rawValue).tag(mode)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 158)

                        if !viewModel.pgDockerStatus.databases.isEmpty {
                            Picker("DB", selection: Binding(
                                get: { viewModel.pgSelectedDatabase },
                                set: { viewModel.selectPGDatabase($0) }
                            )) {
                                ForEach(viewModel.pgDockerStatus.databases, id: \.self) { db in
                                    Text(db).tag(db)
                                }
                            }
                            .labelsHidden()
                            .frame(width: 130)
                        }

                        Button {
                            viewModel.runCurrentStatementInPGDocker(explain: false)
                        } label: {
                            Label(
                                viewModel.isRunningPGQuery ? "Running…" : "Run",
                                systemImage: "play.fill"
                            )
                            .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                        .disabled(viewModel.isRunningPGQuery)
                        .pointingHandCursor()
                        .help("Execute selected SQL or statement at cursor (⌘↩)")

                        Button {
                            viewModel.runActiveSQLInPGDocker(freshDatabase: false)
                        } label: {
                            Label("Script", systemImage: "play.square.stack")
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(viewModel.isRunningPGQuery)
                        .pointingHandCursor()
                        .help("Execute full SQL script (⇧⌘↩)")

                        Button {
                            viewModel.importEFMigrationsPanel()
                        } label: {
                            Label("Import EF…", systemImage: "arrow.down.doc")
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .pointingHandCursor()
                        .help("Extract PostgreSQL DDL copy-image from EF Core *ModelSnapshot.cs or Migrations folder")

                        Button {
                            viewModel.diffActiveSQLAgainstPGDatabase()
                        } label: {
                            Label("Diff vs. PG", systemImage: "arrow.left.arrow.right")
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .disabled(viewModel.isLoadingPGCatalog)
                        .pointingHandCursor()
                        .help("Diff active SQL/DBML against the selected live local PostgreSQL Docker database")
                    }
                    .fixedSize()

                    Divider()
                        .frame(height: 14)
                }

                // Preview Zoom & Backdrop Controls
                HStack(spacing: 4) {
                    Button {
                        viewModel.zoomOut()
                    } label: {
                        Image(systemName: "minus.magnifyingglass")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .pointingHandCursor()
                    .help("Zoom Out")

                    Button {
                        viewModel.resetZoom()
                    } label: {
                        Text("\(viewModel.zoomPercent)%")
                            .font(.caption.monospacedDigit())
                            .frame(minWidth: 34)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .pointingHandCursor()
                    .help("Reset Zoom to 100%")

                    Button {
                        viewModel.zoomIn()
                    } label: {
                        Image(systemName: "plus.magnifyingglass")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .pointingHandCursor()
                    .help("Zoom In")

                    if viewModel.documentMode.isDiagramFormat {
                        Button("Fit") {
                            viewModel.zoomToFit()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .pointingHandCursor()
                        .help("Fit diagram in viewport")
                    }
                }
                .fixedSize()

                Button {
                    viewModel.toggleCodeLensDrawer()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "scope")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Lens")
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                    }
                }
                .buttonStyle(.bordered)
                .tint(viewModel.isCodeLensDrawerVisible ? theme.accent : nil)
                .controlSize(.small)
                .pointingHandCursor()
                .help("Toggle Code Lens & Step-Scrubbing Diff Drawer")

                if viewModel.documentMode.supportsCompareMode {
                    Divider()
                        .frame(height: 14)

                    // Compare Mode Menu (PlantUML, BPMN, SQL/DBML, OpenAPI, JSON/YAML)
                    NativePopupMenuButton(
                        actions: compareToolbarMenuActions,
                        accessibilityLabel: "Compare Mode Options"
                    ) {
                        HStack(spacing: 4) {
                            Image(systemName: "square.on.square.dashed")
                                .font(.system(size: 11, weight: .semibold))
                            Text(viewModel.isCompareModeActive ? "Comparing" : "Compare")
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(viewModel.isCompareModeActive ? theme.accent.opacity(0.22) : theme.controlBackground)
                        .foregroundStyle(viewModel.isCompareModeActive ? theme.accent : theme.primaryText)
                        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                        .overlay(
                            RoundedRectangle(cornerRadius: theme.cornerRadius)
                                .stroke(viewModel.isCompareModeActive ? theme.accent.opacity(0.55) : theme.hairline, lineWidth: 1)
                        )
                    }
                    .pointingHandCursor()
                    .help("Compare \(viewModel.documentMode.displayName) documents (⌥⇧⌘D)")
                }

                Divider()
                    .frame(height: 14)

                Button {
                    viewModel.beginWholeFileComment()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "text.bubble")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Comment")
                            .font(.caption.weight(.medium))
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        let openCount = viewModel.openReviewCountForActiveFile
                        if openCount > 0 {
                            Text("\(openCount)")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 4.5)
                                .padding(.vertical, 0.5)
                                .background(theme.accentAmber.opacity(0.22))
                                .foregroundStyle(theme.accentAmber)
                                .clipShape(Capsule())
                        }
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .pointingHandCursor()
                .help("Add a document-level comment (Confluence-style) on this file")

                if viewModel.documentMode == .markdown && !viewModel.isCompareModeActive {
                    Button {
                        viewModel.toggleDocumentCommentHighlights()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "highlighter")
                                .font(.system(size: 11, weight: .semibold))
                            Text("Highlights")
                                .font(.caption.weight(.medium))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(viewModel.showDocumentCommentHighlights ? theme.accentAmber.opacity(0.20) : theme.controlBackground)
                        .foregroundStyle(viewModel.showDocumentCommentHighlights ? theme.accentAmber : theme.secondaryText)
                        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                        .overlay(
                            RoundedRectangle(cornerRadius: theme.cornerRadius)
                                .stroke(viewModel.showDocumentCommentHighlights ? theme.accentAmber.opacity(0.50) : theme.hairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                    .help("Toggle inline highlights for commented quotes in this document")

                    Divider()
                        .frame(height: 14)

                    Menu {
                        Button("Export PDF…") {
                            viewModel.exportMarkdownPDFPanel()
                        }
                        Button("Export Standalone HTML…") {
                            viewModel.exportMarkdownHTMLPanel()
                        }
                    } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                            .font(.caption.weight(.medium))
                    }
                    .menuStyle(.borderedButton)
                    .controlSize(.small)
                    .fixedSize()
                    .pointingHandCursor()
                    .help("Export rendered Markdown (with embedded PlantUML diagrams) as PDF or HTML")
                }

                if viewModel.documentMode.isDiagramFormat {
                    Divider()
                        .frame(height: 14)

                    Menu {
                        Button("Export High-Res JPEG…") {
                            viewModel.openExportJPEGSheet()
                        }
                        Button("Copy High-Res JPEG to Clipboard") {
                            viewModel.copyJPEGToClipboard()
                        }
                        Divider()
                        Button("Export PNG (2×)…") {
                            viewModel.exportPNGPanel()
                        }
                        Button("Export Vector SVG…") {
                            viewModel.exportSVGPanel()
                        }
                    } label: {
                        Label("Export", systemImage: "square.and.arrow.up")
                            .font(.caption.weight(.medium))
                    }
                    .menuStyle(.borderedButton)
                    .controlSize(.small)
                    .fixedSize()
                    .pointingHandCursor()
                    .help("Export diagram as JPEG, PNG, SVG, or copy JPEG (⇧⌘E)")
                }

                Divider()
                    .frame(height: 14)

                Button {
                    viewModel.toggleDiagramFullScreen()
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .pointingHandCursor()
                .help("Whole Screen Diagram (⇧⌘M)")
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
        }
        .background(theme.isBlueprint ? theme.statusBarBackground : theme.toolbarBackground)
    }

    @ViewBuilder
    private var diagramFullScreenOverlayButton: some View {
        if viewModel.isDiagramFullScreen {
            HStack(spacing: 6) {
                Button {
                    viewModel.zoomOut()
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .help("Zoom Out")

                Button {
                    viewModel.resetZoom()
                } label: {
                    Text("\(viewModel.zoomPercent)%")
                        .font(.caption.monospacedDigit())
                        .frame(minWidth: 34)
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .help("Reset Zoom to 100%")

                Button {
                    viewModel.zoomIn()
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .help("Zoom In")

                Button("Fit") {
                    viewModel.zoomToFit()
                }
                .buttonStyle(.plain)
                .font(.caption.weight(.medium))
                .pointingHandCursor()
                .help("Fit diagram in viewport")

                Rectangle()
                    .fill(theme.hairline)
                    .frame(width: 1, height: 14)

                Button {
                    viewModel.exitDiagramFullScreen()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.down.right.and.arrow.up.left")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Exit")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(theme.accent)
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .keyboardShortcut(.escape, modifiers: [])
                .help("Exit Whole Screen Diagram (Esc or ⇧⌘M)")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(theme.toolbarBackground.opacity(0.92))
            .foregroundStyle(theme.primaryText)
            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius + 2))
            .overlay(
                RoundedRectangle(cornerRadius: theme.cornerRadius + 2)
                    .stroke(theme.hairline, lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.18), radius: 8, x: 0, y: 2)
            .padding(12)
        } else {
            Button {
                viewModel.toggleDiagramFullScreen()
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 11.5, weight: .semibold))
                    .frame(width: 28, height: 26)
                    .background(theme.toolbarBackground.opacity(0.86))
                    .foregroundStyle(theme.secondaryText)
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                    .overlay(
                        RoundedRectangle(cornerRadius: theme.cornerRadius)
                            .stroke(theme.hairline, lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.12), radius: 4, x: 0, y: 1)
            }
            .buttonStyle(.plain)
            .pointingHandCursor()
            .help("Whole Screen Diagram (⇧⌘M)")
            .padding(10)
        }
    }

    private var compareToolbarMenuActions: [NativeMenuAction] {
        var items: [NativeMenuAction] = [
            .item(title: "Compare with File… (⌥⇧⌘D)") {
                viewModel.openCompareFilePanel()
            },
            .item(title: "Compare with Git HEAD (⌥⌘D)", isEnabled: viewModel.canCompareActiveWithGitHead) {
                viewModel.compareActiveWithGitHead()
            },
            .item(title: "Compare Unsaved vs. Saved on Disk", isEnabled: viewModel.canCompareSavedOnDisk) {
                viewModel.startCompareWithSavedOnDisk()
            },
            .item(title: "Compare with Pasted Code…") {
                viewModel.openCompareSnapshotSheet()
            },
            .item(title: "Capture Snapshot as Base") {
                viewModel.captureSnapshotAndCompare()
            }
        ]
        if viewModel.isCompareModeActive {
            items.append(.divider)
            items.append(.item(title: "Swap Base ↔ Target") {
                viewModel.swapCompareSides()
            })
            items.append(.item(title: "Exit Compare Mode") {
                viewModel.exitCompareMode()
            })
        }
        return items
    }

    private var compareBaseSourceMenuActions: [NativeMenuAction] {
        [
            .item(title: "Choose Base File…") {
                viewModel.openCompareFilePanel()
            },
            .item(title: "Git HEAD", isEnabled: viewModel.canCompareActiveWithGitHead) {
                viewModel.compareActiveWithGitHead()
            },
            .item(title: "Use Saved Version on Disk", isEnabled: viewModel.canCompareSavedOnDisk) {
                viewModel.startCompareWithSavedOnDisk()
            },
            .item(title: "Paste Base Code…") {
                viewModel.openCompareSnapshotSheet()
            },
            .item(title: "Capture Current Snapshot") {
                viewModel.captureSnapshotAndCompare()
            }
        ]
    }

    private var compareControlStrip: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    // Base <-> Target Header Pills
                    HStack(spacing: 4) {
                        NativePopupMenuButton(
                            actions: compareBaseSourceMenuActions,
                            accessibilityLabel: "Choose Base diagram source"
                        ) {
                            HStack(spacing: 4) {
                                Text("BASE:")
                                    .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.red)
                                    .fixedSize(horizontal: true, vertical: false)
                                Text(viewModel.compareBaseDescriptor?.label ?? "None")
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(theme.primaryText)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .frame(maxWidth: 150, alignment: .leading)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8, weight: .bold))
                                    .foregroundStyle(theme.secondaryText)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(Color.red.opacity(0.10))
                            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                            .overlay(
                                RoundedRectangle(cornerRadius: theme.cornerRadius)
                                    .stroke(Color.red.opacity(0.32), lineWidth: 1)
                            )
                        }
                        .pointingHandCursor()
                        .help("Choose Base diagram source")

                        Button {
                            viewModel.swapCompareSides()
                        } label: {
                            Image(systemName: "arrow.left.arrow.right")
                                .font(.system(size: 10.5, weight: .semibold))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 4)
                                .background(theme.controlBackground)
                                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                        .help("Swap Base ↔ Target")

                        HStack(spacing: 4) {
                            Text("TARGET:")
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(.green)
                                .fixedSize(horizontal: true, vertical: false)
                            Text(viewModel.compareTargetDescriptor?.label ?? "Active")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(theme.primaryText)
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .frame(maxWidth: 150, alignment: .leading)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(Color.green.opacity(0.10))
                        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                        .overlay(
                            RoundedRectangle(cornerRadius: theme.cornerRadius)
                                .stroke(Color.green.opacity(0.32), lineWidth: 1)
                        )
                    }

                    if !viewModel.compareDocumentMode.isStructuredCompareMode {
                        Divider().frame(height: 16)

                        Picker("Lens", selection: $viewModel.compareLens) {
                            ForEach(CompareLens.allCases) { lens in
                                Text(lens.displayName).tag(lens)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .frame(width: 210)

                        if viewModel.compareLens == .onion {
                            HStack(spacing: 5) {
                                Text("Target")
                                    .font(.caption2)
                                    .foregroundStyle(theme.secondaryText)
                                Slider(value: $viewModel.compareOnionOpacity, in: 0...1)
                                    .frame(width: 78)
                                Button(viewModel.isCompareBlinkingBase ? "Base ON" : "Blink") {
                                    viewModel.isCompareBlinkingBase.toggle()
                                }
                                .controlSize(.small)
                                .tint(viewModel.isCompareBlinkingBase ? .red : theme.accent)
                            }
                        } else if viewModel.compareLens == .diff {
                            HStack(spacing: 6) {
                                if viewModel.compareDocumentMode == .bpmn || !viewModel.comparePreferUnifiedPlantUML || viewModel.compareReport?.strategy == .plantUmlSvgOverlay {
                                    Text("Dim")
                                        .font(.caption2)
                                        .foregroundStyle(theme.secondaryText)
                                    Slider(value: $viewModel.compareContextOpacity, in: 0.1...0.85)
                                        .frame(width: 64)
                                    Toggle("Align", isOn: $viewModel.compareAutoAlign)
                                        .toggleStyle(.checkbox)
                                        .font(.caption2)
                                }
                                if viewModel.compareDocumentMode == .plantUML && viewModel.compareCanToggleUnifiedPlantUML {
                                    Button(viewModel.comparePreferUnifiedPlantUML ? "Unified" : "SVG Overlay") {
                                        viewModel.setComparePreferUnifiedPlantUML(!viewModel.comparePreferUnifiedPlantUML)
                                    }
                                    .controlSize(.small)
                                    .help("Toggle between Unified Diff Graph and Aligned SVG Overlay")
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                if viewModel.isCompareComputing {
                    ProgressView()
                        .controlSize(.small)
                }

                Button("Exit") {
                    viewModel.exitCompareMode()
                }
                .controlSize(.small)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(theme.isBlueprint ? theme.statusBarBackground : theme.toolbarBackground)
    }

    @ViewBuilder
    private var standardPreviewPane: some View {
        switch viewModel.documentMode {
        case .plantUML:
            DiagramPreviewWebView(
                svgString: viewModel.displayedSVG,
                zoomPercent: viewModel.zoomPercent,
                backdrop: viewModel.canvasBackdrop,
                zoomFitNonce: viewModel.zoomFitNonce,
                reloadNonce: viewModel.previewReloadNonce,
                highlightedSourceLine: viewModel.highlightedDiagramSourceLine,
                openCommentsJSON: viewModel.activeFileCommentsJSON,
                openCommentsRevision: viewModel.markdownFileCommentsRevision,
                onCommentPinClicked: { _ in
                    viewModel.isBranchChatVisible = true
                    viewModel.isPendingCommentsExpanded = true
                },
                resolveHit: { hit in
                    viewModel.resolveDiagramHit(hit)
                },
                onNavigateToLocation: { location in
                    viewModel.syncStepFromDiagramClick(sourceLine: location.line, bpmnElementID: nil)
                    viewModel.navigateToDiagramSource(location)
                },
                onCommentOnElement: { location in
                    viewModel.beginInlineComment(
                        kind: .diagramElement,
                        anchor: "\(location.displayLabel) (Line \(location.line))",
                        sourceLine: location.line
                    )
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

        case .bpmn:
            VStack(spacing: 0) {
                if let navErr = viewModel.callActivityNavigationError {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(theme.accentAmber)

                        Text(navErr.message)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(theme.primaryText)
                            .lineLimit(2)

                        Spacer(minLength: 8)

                        if navErr.needsWorkspaceFolder {
                            Button("Open Folder…") {
                                viewModel.openFolderPanel()
                            }
                            .controlSize(.small)
                        } else if let sourceID = navErr.sourceElementID,
                                  let line = viewModel.resolveBPMNElementLine(sourceID) {
                            Button("Inspect XML") {
                                viewModel.navigateToSourceLine(line, label: sourceID)
                            }
                            .controlSize(.small)
                        }

                        Button {
                            viewModel.dismissCallActivityNavigationError()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundStyle(theme.secondaryText)
                        }
                        .buttonStyle(.plain)
                        .help("Dismiss")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(theme.accentAmber.opacity(0.14))

                    Rectangle()
                        .fill(theme.accentAmber.opacity(0.45))
                        .frame(height: 1)
                }

                BPMNPreviewWebView(
                    xmlSource: viewModel.bpmnCanvasXML,
                    importRevision: viewModel.bpmnImportRevision,
                    documentIdentity: viewModel.activeDocumentIdentity,
                    zoomPercent: viewModel.zoomPercent,
                    backdrop: viewModel.canvasBackdrop,
                    zoomFitNonce: viewModel.zoomFitNonce,
                    reloadNonce: viewModel.previewReloadNonce,
                    isSimulationActive: viewModel.isBPMNSimulationActive,
                    simulationToggleNonce: viewModel.bpmnSimulationToggleNonce,
                    simulationResetNonce: viewModel.bpmnSimulationResetNonce,
                    onAttachBridge: { bridge in
                        viewModel.attachBPMNBridge(bridge)
                    },
                    onXMLChangedFromCanvas: { xml, size, elementCount in
                        viewModel.updateCodeFromBPMNCanvas(xml, diagramSize: size, elementCount: elementCount)
                    },
                    onRendered: { size, durationMs, zoomPct, elementCount in
                        viewModel.handleBPMNRendered(size: size, durationMs: durationMs, zoomPercent: zoomPct, elementCount: elementCount)
                    },
                    onImportError: { err in
                        viewModel.handleBPMNImportError(err)
                    },
                    onZoomChangedFromViewport: { newZoom in
                        viewModel.zoomPercent = newZoom
                    },
                    onSimulationChanged: { active in
                        viewModel.handleBPMNSimulationStateChanged(active)
                    },
                    resolveElementLine: { elementID in
                        viewModel.resolveBPMNElementLine(elementID)
                    },
                    resolveCalledProcessLabel: { processID in
                        viewModel.resolveCalledBPMNProcess(processID)?.fileURL.lastPathComponent
                    },
                    onOpenCalledProcess: { calledElement, sourceID, elementName in
                        viewModel.openCalledBPMNProcess(
                            calledElement: calledElement,
                            sourceElementID: sourceID,
                            elementName: elementName
                        )
                    },
                    onNavigateToLine: { line, label in
                        viewModel.navigateToSourceLine(line, label: label)
                    },
                    onCommentOnElement: { label, line in
                        let anchor = line.map { "\(label) (Line \($0))" } ?? label
                        viewModel.beginInlineComment(kind: .diagramElement, anchor: anchor, sourceLine: line)
                    },
                    highlightedElementID: viewModel.highlightedBPMNElementID,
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
                    }
                )
            }

        case .whiteboard:
            WhiteboardPreviewWebView(
                xmlSource: viewModel.whiteboardCanvasXML,
                importRevision: viewModel.whiteboardImportRevision,
                documentIdentity: viewModel.activeDocumentIdentity,
                zoomPercent: viewModel.zoomPercent,
                backdrop: viewModel.canvasBackdrop,
                snapToGrid: viewModel.whiteboardSnapToGrid,
                zoomFitNonce: viewModel.zoomFitNonce,
                reloadNonce: viewModel.previewReloadNonce,
                onAttachBridge: { bridge in
                    viewModel.attachWhiteboardBridge(bridge)
                },
                onXMLChangedFromCanvas: { xml, size, elementCount in
                    viewModel.updateCodeFromWhiteboardCanvas(xml, diagramSize: size, elementCount: elementCount)
                },
                onRendered: { size, durationMs, zoomPct, elementCount in
                    viewModel.handleWhiteboardRendered(size: size, durationMs: durationMs, zoomPercent: zoomPct, elementCount: elementCount)
                },
                onImportError: { err in
                    viewModel.handleWhiteboardImportError(err)
                },
                onSelectionChanged: { state in
                    viewModel.handleWhiteboardSelectionChanged(state)
                },
                onZoomChangedFromViewport: { newZoom in
                    viewModel.zoomPercent = newZoom
                },
                onReloadRequested: {
                    viewModel.reloadDiagramPreview()
                }
            )

        case .sqlDDL:
            SQLDDLPreviewWebView(
                ddlSource: viewModel.sqlDDLCanvasSource,
                importRevision: viewModel.sqlDDLImportRevision,
                documentIdentity: viewModel.activeDocumentIdentity,
                syntaxHint: viewModel.sqlDDLSyntax,
                zoomPercent: viewModel.zoomPercent,
                backdrop: viewModel.canvasBackdrop,
                zoomFitNonce: viewModel.zoomFitNonce,
                reloadNonce: viewModel.previewReloadNonce,
                onAttachBridge: { bridge in
                    viewModel.attachSQLDDLBridge(bridge)
                },
                onCodeChangedFromCanvas: { code, syntax, dialect, size, tables, rels in
                    viewModel.updateCodeFromSQLDDLCanvas(
                        code,
                        syntax: syntax,
                        dialect: dialect,
                        diagramSize: size,
                        tableCount: tables,
                        relationCount: rels
                    )
                },
                onRendered: { size, durationMs, zoomPct, tables, rels, syntax, dialect in
                    viewModel.handleSQLDDLRendered(
                        size: size,
                        durationMs: durationMs,
                        zoomPercent: zoomPct,
                        tableCount: tables,
                        relationCount: rels,
                        syntax: syntax,
                        dialect: dialect
                    )
                },
                onImportError: { err in
                    viewModel.handleSQLDDLImportError(err)
                },
                onSelectionChanged: { state in
                    viewModel.handleSQLDDLSelectionChanged(state)
                },
                onNavigateToLine: { line, label in
                    viewModel.navigateToSourceLine(line, label: label)
                },
                onOpenPlantUMLER: { pumlCode in
                    viewModel.openGeneratedPlantUMLER(pumlCode)
                },
                onZoomChangedFromViewport: { newZoom in
                    viewModel.zoomPercent = newZoom
                },
                onReloadRequested: {
                    viewModel.reloadDiagramPreview()
                }
            )

        case .mermaid:
            MermaidPreviewWebView(
                source: viewModel.sourceCode,
                revision: viewModel.webPreviewRevision,
                backdrop: viewModel.canvasBackdrop,
                zoomPercent: viewModel.zoomPercent,
                fitNonce: viewModel.zoomFitNonce,
                resetNonce: viewModel.previewReloadNonce,
                onRendered: { ok, w, h, ms, err, svg in
                    viewModel.handleMermaidRendered(ok: ok, width: w, height: h, durationMs: ms, error: err, svg: svg)
                },
                onZoomChanged: { newZoom in
                    viewModel.zoomPercent = newZoom
                },
                onAttachExportBridge: { bridge in
                    viewModel.attachMermaidBridge(bridge)
                }
            )

        case .likeC4:
            LikeC4PreviewWebView(
                activeFileURL: viewModel.currentFileURL,
                source: viewModel.sourceCode,
                revision: viewModel.webPreviewRevision,
                backdrop: viewModel.canvasBackdrop,
                zoomPercent: viewModel.zoomPercent,
                fitNonce: viewModel.zoomFitNonce,
                resetNonce: viewModel.previewReloadNonce,
                preferredViewId: viewModel.likeC4ActiveViewId,
                onRendered: { ok, w, h, ms, err, errLine, activeViewId in
                    viewModel.handleLikeC4Rendered(ok: ok, width: w, height: h, durationMs: ms, error: err, errorLine: errLine, activeViewId: activeViewId)
                },
                onZoomChanged: { newZoom in
                    viewModel.zoomPercent = newZoom
                },
                onNavigateSource: { file, line in
                    viewModel.handleLikeC4NavigateSource(file: file, line: line)
                },
                onAttachExportBridge: { bridge in
                    viewModel.attachLikeC4Bridge(bridge)
                }
            )

        case .markdown:
            MarkdownPreviewWebView(
                markdownSource: viewModel.sourceCode,
                contentRevision: viewModel.webPreviewRevision,
                embeddedDiagramsJSON: viewModel.markdownEmbeddedDiagramsJSON,
                embeddedDiagramsRevision: viewModel.markdownEmbeddedDiagramsRevision,
                walkthroughJSON: viewModel.markdownWalkthroughJSON,
                walkthroughRevision: viewModel.markdownWalkthroughRevision,
                fileCommentsJSON: viewModel.activeFileCommentsJSON,
                fileCommentsRevision: viewModel.markdownFileCommentsRevision,
                documentIdentity: viewModel.activeDocumentIdentity,
                documentURL: viewModel.currentFileURL,
                workspaceRootURL: viewModel.workspaceFolderURL,
                zoomPercent: viewModel.zoomPercent,
                backdrop: viewModel.canvasBackdrop,
                reloadNonce: viewModel.previewReloadNonce,
                scrollTarget: viewModel.markdownScrollTarget,
                showCommentHighlights: viewModel.showDocumentCommentHighlights,
                restoreScrollTrigger: viewModel.markdownRestoreScrollTrigger,
                scrollToTopNonce: viewModel.markdownScrollToTopNonce,
                onRendered: { durationMs, wordCount in
                    viewModel.handleMarkdownRendered(durationMs: durationMs, wordCount: wordCount)
                },
                onReadingPositionChanged: { scrollY, scrollRatio in
                    viewModel.recordMarkdownReadingPosition(scrollY: scrollY, scrollRatio: scrollRatio)
                },
                onOpenLinkedFile: { linkedURL in
                    if viewModel.confirmDiscardIfDirty() {
                        viewModel.openFile(at: linkedURL)
                    }
                },
                onOpenMediaLightbox: { item in
                    viewModel.openInlineMediaLightbox(item)
                },
                onOpenMediaGallery: { item, gallery, index in
                    viewModel.openInlineMediaLightbox(item, gallery: gallery, startIndex: index)
                },
                onOpenCodePeek: { repoAlias, relPath, line in
                    viewModel.openCodePeekTarget(repoAlias: repoAlias, relativePath: relPath, line: line)
                },
                onOpenLens: { lensID in
                    viewModel.isCodeLensDrawerVisible = true
                    viewModel.selectedLensID = lensID
                    viewModel.refreshCodeLensDiff()
                },
                onCommentAnchor: { kind, anchor in
                    if kind == .file && anchor.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        viewModel.beginWholeFileComment()
                    } else {
                        viewModel.beginInlineComment(kind: kind, anchor: anchor, sourceLine: nil)
                    }
                },
                onCommentAnchorDetailed: { kind, anchor, quoteText, quotePrefix, quoteSuffix in
                    if kind == .file && anchor.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        viewModel.beginWholeFileComment()
                    } else {
                        viewModel.beginInlineComment(
                            kind: kind,
                            anchor: anchor,
                            sourceLine: nil,
                            quoteText: quoteText,
                            quotePrefix: quotePrefix,
                            quoteSuffix: quoteSuffix
                        )
                    }
                },
                onCommentAction: { action, threadID in
                    viewModel.handleMarkdownCommentAction(action: action, threadID: threadID)
                },
                onCommentReply: { threadID, replyBody in
                    viewModel.replyToReviewThread(threadID: threadID, body: replyBody)
                },
                onZoomChangedFromViewport: { newZoom in
                    viewModel.zoomPercent = newZoom
                },
                onReloadRequested: {
                    viewModel.reloadDiagramPreview()
                },
                onResetZoomRequested: {
                    viewModel.resetZoom()
                },
                onCopyText: { text, label in
                    viewModel.copyTextWithStatus(text, label: label)
                },
                onAttachExportBridge: { bridge in
                    viewModel.markdownExportBridge = bridge
                }
            )
            .overlay(alignment: .bottom) {
                if let resumedText = viewModel.resumedReadingBannerText {
                    HStack(spacing: 8) {
                        Image(systemName: "bookmark.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(theme.accent)
                        Text(resumedText)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(theme.primaryText)
                        Button("Back to Top") {
                            viewModel.scrollResumedReadingToTop()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        Button {
                            viewModel.dismissResumedReadingBanner()
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(theme.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.regularMaterial)
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(theme.hairline, lineWidth: 1))
                    .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
                    .padding(.bottom, 16)
                }
            }

        case .swagger:
            SwaggerPreviewWebView(
                specSource: viewModel.sourceCode,
                specRevision: viewModel.webPreviewRevision,
                documentIdentity: viewModel.activeDocumentIdentity,
                zoomPercent: viewModel.zoomPercent,
                backdrop: viewModel.canvasBackdrop,
                reloadNonce: viewModel.previewReloadNonce,
                onRendered: { durationMs, endpointCount, title in
                    viewModel.handleSwaggerRendered(durationMs: durationMs, endpointCount: endpointCount, title: title)
                },
                onError: { err in
                    viewModel.handleSwaggerError(err)
                },
                onZoomChangedFromViewport: { newZoom in
                    viewModel.zoomPercent = newZoom
                },
                onReloadRequested: {
                    viewModel.reloadDiagramPreview()
                },
                onResetZoomRequested: {
                    viewModel.resetZoom()
                }
            )

        case .jsonData:
            JSONDataPreviewWebView(
                source: viewModel.sourceCode,
                contentRevision: viewModel.webPreviewRevision,
                documentIdentity: viewModel.activeDocumentIdentity,
                flavor: viewModel.jsonDataFlavor,
                zoomPercent: viewModel.zoomPercent,
                backdrop: viewModel.canvasBackdrop,
                reloadNonce: viewModel.previewReloadNonce,
                onAttachBridge: { bridge in
                    viewModel.attachJSONDataBridge(bridge)
                },
                onRendered: { flavor, nodeCount, durationMs in
                    viewModel.handleJSONDataRendered(flavor: flavor, nodeCount: nodeCount, durationMs: durationMs)
                },
                onError: { err in
                    viewModel.handleJSONDataError(err)
                },
                onCodeChanged: { newCode, action in
                    viewModel.handleJSONDataCodeChanged(newCode, action: action)
                },
                onCopyText: { text, label in
                    viewModel.copyTextWithStatus(text, label: label)
                },
                onReloadRequested: {
                    viewModel.reloadDiagramPreview()
                }
            )
        }
    }

    private var telemetryModeLabel: String {
        guard viewModel.hasActiveDocument else { return "MODE:START" }
        switch viewModel.documentMode {
        case .plantUML: return "MODE:PLANTUML"
        case .bpmn: return "MODE:BPMN-2.0"
        case .whiteboard: return "MODE:DRAW.IO"
        case .mermaid: return "MODE:MERMAID"
        case .likeC4: return "MODE:LIKEC4"
        case .sqlDDL:
            return viewModel.sqlDDLSyntax == .dbml
                ? "MODE:DBML"
                : "MODE:SQL(\(viewModel.sqlDDLDialect.shortLabel.uppercased()))"
        case .markdown: return "MODE:MARKDOWN"
        case .swagger: return "MODE:SWAGGER"
        case .jsonData: return "MODE:\(viewModel.jsonDataFlavor.badgeLabel)"
        }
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
            let supported = WorkspaceScanner.plantUMLExtensions
                .union(WorkspaceScanner.bpmnExtensions)
                .union(WorkspaceScanner.mermaidExtensions)
                .union(WorkspaceScanner.likeC4Extensions)
                .union(WorkspaceScanner.whiteboardExtensions)
                .union(WorkspaceScanner.sqlDDLExtensions)
                .union(WorkspaceScanner.markdownExtensions)
                .union(WorkspaceScanner.jsonDataExtensions)
                .union(["xml", "txt", "json", "yaml", "yml", "log"])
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

private func documentModeIconName(_ mode: DiagramDocumentMode) -> String {
    switch mode {
    case .bpmn: return "rectangle.connected.to.line.below"
    case .whiteboard: return "square.on.circle"
    case .mermaid: return "waveform.path.ecg"
    case .likeC4: return "cube.transparent"
    case .sqlDDL: return "cylinder.split.1x2"
    case .markdown: return "doc.richtext"
    case .swagger: return "curlybraces.square"
    case .jsonData: return "curlybraces"
    case .plantUML: return "doc.plaintext"
    }
}

private func documentModeIconColor(_ mode: DiagramDocumentMode, theme: StudioThemeColors) -> Color {
    switch mode {
    case .bpmn: return theme.isDark ? theme.accentAmber : .teal
    case .whiteboard: return theme.isDark ? Color.orange : Color.indigo
    case .mermaid: return Color.pink
    case .likeC4: return Color.indigo
    case .sqlDDL: return theme.isDark ? Color.cyan : Color.blue
    case .markdown: return theme.isDark ? Color.indigo : Color.purple
    case .swagger: return theme.isDark ? Color.mint : Color.green
    case .jsonData: return theme.isDark ? Color.teal : Color.cyan
    case .plantUML: return theme.accent
    }
}

// MARK: - Modern Pane Icon Toggle & Interactive Split Divider

private struct ToolbarGhostButton: View {
    let title: String
    let systemImage: String
    let isAccent: Bool
    let isDisabled: Bool
    let theme: StudioThemeColors
    let helpText: String
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.system(size: 11.5, weight: isAccent ? .semibold : .regular))
                Text(title)
                    .font(.system(size: 11.5, weight: isAccent ? .semibold : .medium))
                if isAccent {
                    Circle()
                        .fill(theme.accentAmber)
                        .frame(width: 5, height: 5)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(
                isHovering && !isDisabled
                    ? Color.primary.opacity(0.07)
                    : (isAccent ? theme.accentAmber.opacity(0.10) : Color.clear)
            )
            .foregroundColor(
                isDisabled
                    ? theme.tertiaryText
                    : (isAccent ? theme.accentAmber : theme.primaryText)
            )
            .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cornerRadius)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .onHover { hovering in
            isHovering = hovering
        }
        .pointingHandCursor()
        .help(helpText)
    }
}

private struct ToolbarGhostMenuLabel: View {
    let title: String
    let systemImage: String
    let theme: StudioThemeColors

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(theme.accent)
            Text(title)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundColor(theme.primaryText)
            Image(systemName: "chevron.down")
                .font(.system(size: 8, weight: .bold))
                .foregroundColor(theme.tertiaryText)
        }
        .padding(.horizontal, 8)
        .frame(height: 24)
        .background(isHovering ? Color.primary.opacity(0.07) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cornerRadius)))
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovering = hovering
        }
    }
}

private struct ModernPaneIconToggle: View {
    let title: String
    let systemImage: String
    let isOn: Bool
    let shortcutHint: String?
    let theme: StudioThemeColors
    let action: () -> Void

    @State private var isHovering = false

    private var helpText: String {
        if let shortcutHint, !shortcutHint.isEmpty {
            return "\(title) (\(shortcutHint))"
        }
        return title
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 12, weight: isOn ? .semibold : .regular))
                .frame(width: 28, height: 22)
                .background(
                    isOn
                        ? theme.accent.opacity(0.20)
                        : (isHovering ? Color.primary.opacity(0.06) : Color.clear)
                )
                .foregroundColor(isOn ? theme.accent : theme.secondaryText)
                .clipShape(RoundedRectangle(cornerRadius: max(3, theme.cornerRadius)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
        }
        .pointingHandCursor()
        .accessibilityLabel(title)
        .help(helpText)
    }
}

private struct ActivityBarIconButton: View {
    let systemImage: String
    let isActive: Bool
    let badgeCount: Int
    let theme: StudioThemeColors
    let tooltip: String
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            ZStack(alignment: .leading) {
                if isActive {
                    Rectangle()
                        .fill(theme.accent)
                        .frame(width: 2, height: 24)
                }

                ZStack(alignment: .bottomTrailing) {
                    Image(systemName: systemImage)
                        .font(.system(size: 16, weight: isActive ? .semibold : .regular))
                        .foregroundStyle(isActive ? theme.primaryText : (isHovering ? theme.primaryText : theme.secondaryText))
                        .frame(width: 42, height: 38)

                    if badgeCount > 0 {
                        Text("\(badgeCount)")
                            .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(theme.accent)
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                            .offset(x: -5, y: -4)
                    }
                }
            }
            .frame(width: 42, height: 38)
            .background(isHovering && !isActive ? Color.primary.opacity(0.05) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
        }
        .pointingHandCursor()
        .help(tooltip)
    }
}

private struct EditorTabItemView: View {
    let item: OpenEditorItem
    let theme: StudioThemeColors
    let canCloseToRight: Bool
    let onSelect: () -> Void
    let onPin: () -> Void
    let onClose: () -> Void
    let onCloseToRight: () -> Void
    let onCloseAll: () -> Void
    let onSave: () -> Void
    let onOpenInNewWindow: () -> Void
    let onMoveToNewWindow: () -> Void
    let onOpenToSide: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: documentModeIconName(item.documentMode))
                .font(.system(size: 10.5))
                .foregroundStyle(documentModeIconColor(item.documentMode, theme: theme))

            Text(item.title)
                .font(.system(size: 11.5, weight: item.isActive ? .semibold : .regular, design: theme.isBlueprint ? .monospaced : .default))
                .italic(item.isPreview)
                .foregroundStyle(item.isActive ? theme.primaryText : theme.secondaryText)
                .lineLimit(1)

            Button {
                onClose()
            } label: {
                ZStack {
                    if item.isDirty && !isHovering {
                        Circle()
                            .fill(theme.accentAmber)
                            .frame(width: 6, height: 6)
                    } else {
                        Image(systemName: "xmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(isHovering ? theme.primaryText : theme.tertiaryText)
                            .opacity(item.isActive || isHovering || item.isDirty ? 1 : 0)
                    }
                }
                .frame(width: 14, height: 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandCursor()
            .help(item.isDirty ? "Unsaved changes — Click to close" : "Close")
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(item.isActive ? theme.windowBackground : (isHovering ? Color.primary.opacity(0.04) : Color.clear))
        .overlay(alignment: .top) {
            if item.isActive {
                Rectangle()
                    .fill(theme.accent)
                    .frame(height: 2)
            }
        }
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(theme.hairline)
                .frame(width: 1)
        }
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            onPin()
        }
        .onTapGesture {
            onSelect()
        }
        .onHover { hovering in
            isHovering = hovering
        }
        .pointingHandCursor()
        .contextMenu {
            if item.isPreview {
                Button("Keep Open") { onPin() }
            }
            if item.isDirty {
                Button("Save") { onSave() }
            }
            if item.url != nil {
                Divider()
                Button("Open to the Side (Split View)") { onOpenToSide() }
                Button("Open in New Window") { onOpenInNewWindow() }
                Button("Move Tab to New Window") { onMoveToNewWindow() }
            }
            Divider()
            Button("Close") { onClose() }
            Button("Close All to the Right") { onCloseToRight() }
                .disabled(!canCloseToRight)
            Button("Close All") { onCloseAll() }
        }
    }
}

private struct HorizontalPaneSplitDivider: View {
    let theme: StudioThemeColors
    let onChanged: (CGFloat) -> Void
    let onEnded: () -> Void

    @State private var isHovering = false

    var body: some View {
        ZStack {
            Color.clear
            Rectangle()
                .fill(isHovering ? theme.accent.opacity(0.70) : theme.hairline)
                .frame(height: isHovering ? 2 : 1)
        }
        .frame(height: 7)
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovering = hovering
            if hovering {
                NSCursor.resizeUpDown.push()
            } else {
                NSCursor.pop()
            }
        }
        .gesture(
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    onChanged(value.translation.height)
                }
                .onEnded { _ in
                    onEnded()
                }
        )
    }
}

private struct PaneSplitDivider: View {
    let theme: StudioThemeColors
    let onChanged: (CGFloat) -> Void
    let onEnded: () -> Void

    @State private var isHovering = false

    var body: some View {
        ZStack {
            Color.clear
            Rectangle()
                .fill(isHovering ? theme.accent.opacity(0.70) : theme.hairline)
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

struct PointingHandCursorModifier: ViewModifier {
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                guard hovering != isHovering else { return }
                isHovering = hovering
                if hovering {
                    NSCursor.pointingHand.push()
                } else {
                    NSCursor.pop()
                }
            }
            .onDisappear {
                if isHovering {
                    isHovering = false
                    NSCursor.pop()
                }
            }
    }
}

extension View {
    func pointingHandCursor() -> some View {
        modifier(PointingHandCursorModifier())
    }
}

private enum NativeMenuAction {
    case item(title: String, isEnabled: Bool = true, action: @MainActor () -> Void)
    case divider
}

/// Renders an arbitrary SwiftUI pill/button label and opens a positioned AppKit `NSMenu` on click,
/// avoiding `MenuStyle.borderlessButton`'s single-text `NSPopUpButton` cell truncation and chevron quirks.
private struct NativePopupMenuButton<Label: View>: View {
    let actions: [NativeMenuAction]
    let accessibilityLabel: String
    @ViewBuilder let label: () -> Label

    @State private var anchorView: NSView?

    var body: some View {
        Button {
            showMenu()
        } label: {
            label()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityLabel)
        .background(
            MenuAnchorViewRepresentable { view in
                anchorView = view
            }
        )
    }

    @MainActor
    private func showMenu() {
        let menu = NSMenu(title: accessibilityLabel)
        menu.autoenablesItems = false

        var retainedTargets: [MenuActionTarget] = []
        for entry in actions {
            switch entry {
            case .divider:
                menu.addItem(.separator())
            case .item(let title, let isEnabled, let handler):
                let target = MenuActionTarget(handler: handler)
                retainedTargets.append(target)
                let item = NSMenuItem(
                    title: title,
                    action: #selector(MenuActionTarget.trigger(_:)),
                    keyEquivalent: ""
                )
                item.target = target
                item.isEnabled = isEnabled
                menu.addItem(item)
            }
        }

        if let anchorView {
            let origin = NSPoint(x: 0, y: anchorView.bounds.height + 4)
            _ = withExtendedLifetime(retainedTargets) {
                menu.popUp(positioning: nil, at: origin, in: anchorView)
            }
        } else if let window = NSApp.keyWindow {
            let location = window.mouseLocationOutsideOfEventStream
            _ = withExtendedLifetime(retainedTargets) {
                menu.popUp(positioning: nil, at: location, in: window.contentView)
            }
        }
    }
}

@MainActor
private final class MenuActionTarget: NSObject {
    private let handler: @MainActor () -> Void

    init(handler: @escaping @MainActor () -> Void) {
        self.handler = handler
    }

    @objc func trigger(_ sender: Any?) {
        handler()
    }
}

private final class FlippedMenuAnchorNSView: NSView {
    override var isFlipped: Bool { true }
}

private struct MenuAnchorViewRepresentable: NSViewRepresentable {
    let onResolve: (NSView) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = FlippedMenuAnchorNSView(frame: .zero)
        DispatchQueue.main.async {
            onResolve(view)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        DispatchQueue.main.async {
            onResolve(nsView)
        }
    }
}

private struct EditorStatusTelemetryView: View {
    @ObservedObject var telemetry: EditorTelemetryStore
    let theme: StudioThemeColors

    var body: some View {
        Text("LN \(telemetry.cursorLine):\(telemetry.cursorColumn) • \(telemetry.lineCount)L • UTF-8")
            .foregroundStyle(theme.secondaryText)
    }
}
