import AppKit
import TopographCore
import SwiftUI

struct FolderSidebarView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme
    @FocusState private var isTreeFocused: Bool
    @State private var isOpenEditorsExpanded = true
    @State private var isPinnedExpanded = true

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    var body: some View {
        VStack(spacing: 0) {
            navigatorHeader
            Rectangle().fill(theme.hairline).frame(height: 1)

            if viewModel.sidebarTab == .database {
                DatabaseNavigatorSidebarView(viewModel: viewModel)
            } else if viewModel.sidebarTab == .sessions {
                SessionsSidebarView(viewModel: viewModel)
            } else if viewModel.sidebarTab == .search {
                if viewModel.workspaceFolderURL != nil {
                    WorkspaceSearchSidebarView(viewModel: viewModel)
                } else {
                    emptyWorkspaceState
                }
            } else if viewModel.sidebarTab == .git {
                if viewModel.workspaceFolderURL != nil {
                    GitSidebarView(viewModel: viewModel)
                } else {
                    emptyWorkspaceState
                }
            } else {
                if !viewModel.openEditorsList.isEmpty {
                    openEditorsSection
                    Rectangle().fill(theme.hairline).frame(height: 1)
                }

                if viewModel.workspaceFolderURL != nil {
                    workspaceFolderHeader
                    Rectangle().fill(theme.hairline).frame(height: 1)
                    if !viewModel.pinnedFileURLs.isEmpty {
                        pinnedSection
                        Rectangle().fill(theme.hairline).frame(height: 1)
                    }
                    filterBar
                    Rectangle().fill(theme.hairline).frame(height: 1)
                    treeContent
                    Rectangle().fill(theme.hairline).frame(height: 1)
                    sidebarFooter
                } else {
                    emptyWorkspaceState
                }
            }
        }
        .background(theme.sidebarBackground)
    }

    private var navigatorHeader: some View {
        HStack(spacing: 6) {
            Text(
                viewModel.sidebarTab == .database
                    ? "DATABASE"
                    : (viewModel.sidebarTab == .sessions
                        ? "CHATS"
                        : (viewModel.sidebarTab == .search ? "SEARCH" : (viewModel.sidebarTab == .git ? "SOURCE CONTROL" : "EXPLORER")))
            )
                .font(.system(size: 10.5, weight: .bold, design: theme.isBlueprint ? .monospaced : .default))
                .tracking(0.8)
                .foregroundStyle(theme.secondaryText)

            Spacer(minLength: 4)

            if viewModel.sidebarTab == .files && !viewModel.unsavedBuffers.isEmpty {
                Button {
                    viewModel.saveAllDocuments()
                } label: {
                    HStack(spacing: 3) {
                        Circle()
                            .fill(theme.accentAmber)
                            .frame(width: 6, height: 6)
                        Text("Save All")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(theme.accentAmber)
                    }
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(theme.accentAmber.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                }
                .buttonStyle(.plain)
                .help("Save All Unsaved Files (⌥⌘S)")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(theme.toolbarBackground)
    }

    private var openEditorsSection: some View {
        VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.12)) {
                    isOpenEditorsExpanded.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isOpenEditorsExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 12)

                    Text("OPEN EDITORS")
                        .font(.system(size: 10, weight: .bold, design: theme.isBlueprint ? .monospaced : .default))
                        .tracking(0.6)
                        .foregroundStyle(theme.secondaryText)

                    Spacer(minLength: 4)

                    if viewModel.openEditorsList.contains(where: \.isDirty) {
                        Circle()
                            .fill(theme.accentAmber)
                            .frame(width: 6, height: 6)
                            .help("Unsaved open editors")
                    }

                    Text("\(viewModel.openEditorsList.count)")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.tertiaryText)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isOpenEditorsExpanded {
                VStack(spacing: 1) {
                    ForEach(viewModel.openEditorsList) { item in
                        OpenEditorSidebarRow(
                            item: item,
                            theme: theme,
                            canCloseToRight: viewModel.canCloseOpenEditorsToRight(of: item),
                            onSelect: { viewModel.selectOpenEditor(item) },
                            onPin: { viewModel.pinOpenEditor(item) },
                            onSave: { viewModel.saveOpenEditor(item) },
                            onClose: { viewModel.closeOpenEditor(item) },
                            onCloseToRight: { viewModel.closeOpenEditorsToRight(of: item) },
                            onCloseAll: { viewModel.closeAllOpenEditors() },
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
                .padding(.bottom, 4)
            }
        }
        .background(theme.sidebarBackground)
    }

    // MARK: - Workspace Folder Header

    private var workspaceFolderHeader: some View {
        HStack(spacing: 6) {
            Image(systemName: "folder.fill")
                .font(.caption)
                .foregroundStyle(theme.isBlueprint ? theme.accent : theme.secondaryText)

            Text(viewModel.workspaceFolderURL?.lastPathComponent ?? "Explorer")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
                .truncationMode(.middle)
                .layoutPriority(1)

            Spacer(minLength: 4)

            HStack(spacing: 6) {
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
                    viewModel.explorerViewMode = (viewModel.explorerViewMode == .compact) ? .extended : .compact
                } label: {
                    Image(systemName: viewModel.explorerViewMode == .extended ? "list.bullet.below.rectangle" : "list.bullet")
                        .font(.caption)
                        .foregroundStyle(viewModel.explorerViewMode == .extended ? theme.accent : theme.secondaryText)
                }
                .buttonStyle(.borderless)
                .help(viewModel.explorerViewMode == .extended ? "Switch to Compact File View" : "Switch to Extended File View (Last Changed Date & Commit)")

                Button {
                    viewModel.locateActiveFileInSidebar()
                } label: {
                    Image(systemName: "scope")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                .disabled(viewModel.currentFileURL == nil)
                .help("Locate Active File in Sidebar (⇧⌘L)")

                Menu {
                    Button("Quick Open… (⌘P)") {
                        viewModel.openQuickOpen()
                    }
                    Button("New Folder…") {
                        viewModel.promptNewFolder()
                    }
                    Divider()
                    Section("File List View") {
                        ForEach(ExplorerViewMode.allCases) { mode in
                            Button {
                                viewModel.explorerViewMode = mode
                            } label: {
                                if viewModel.explorerViewMode == mode {
                                    Label(mode == .compact ? "Compact" : "Extended (Date & Commit)", systemImage: "checkmark")
                                } else {
                                    Text(mode == .compact ? "Compact" : "Extended (Date & Commit)")
                                }
                            }
                        }
                    }
                    Divider()
                    Button("Expand All Folders") {
                        viewModel.expandAllFolders()
                    }
                    Button("Collapse All Folders") {
                        viewModel.collapseAllFolders()
                    }
                    Button("Refresh Folder Tree") {
                        viewModel.refreshWorkspaceTree()
                    }
                    Divider()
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
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(theme.cardHeaderBackground)
    }

    // MARK: - Pinned Section

    private var pinnedSection: some View {
        let pinnedURLs = viewModel.pinnedFileURLs
        return VStack(spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.12)) {
                    isPinnedExpanded.toggle()
                }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: isPinnedExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 10)
                    Image(systemName: "pin.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(theme.accent)
                    Text("PINNED")
                        .font(.system(size: 10, weight: .bold, design: theme.isBlueprint ? .monospaced : .default))
                        .tracking(0.6)
                        .foregroundStyle(theme.secondaryText)
                    if let branch = viewModel.currentPinBranchName {
                        Text(branch)
                            .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 4.5)
                            .padding(.vertical, 0.5)
                            .background(theme.accent.opacity(0.14))
                            .foregroundStyle(theme.accent)
                            .clipShape(Capsule())
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                    Text("\(pinnedURLs.count)")
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(theme.tertiaryText)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(theme.cardHeaderBackground)

            if isPinnedExpanded {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(viewModel.pinnedItems) { pinned in
                        let url = pinned.url
                        let canon = pinned.canonicalPath
                        let isActive = canon == viewModel.activeCanonicalFilePath
                        let isSandbox = viewModel.isCommonSandboxFile(url)
                        let isDir = pinned.isDirectory
                        HStack(spacing: 5) {
                            Image(systemName: isDir ? "folder.fill" : "pin.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(isDir ? theme.accentAmber.opacity(0.85) : theme.accent.opacity(0.75))
                            Text(url.lastPathComponent)
                                .font(.system(size: 11.5, weight: isActive ? .semibold : .regular))
                                .foregroundStyle(isActive ? theme.primaryText : theme.secondaryText)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 4)
                            if isSandbox {
                                Text("S")
                                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 0.5)
                                    .background(theme.accentAmber.opacity(0.18))
                                    .foregroundStyle(theme.accentAmber)
                                    .clipShape(RoundedRectangle(cornerRadius: 3))
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(isActive ? theme.accent.opacity(0.16) : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                        .padding(.horizontal, 4)
                        .contentShape(Rectangle())
                        .help(viewModel.relativeWorkspacePath(for: url))
                        .onTapGesture {
                            viewModel.openPinnedItem(url: url)
                        }
                        .contextMenu {
                            if isDir {
                                Button("Open Folder in New Window") {
                                    viewModel.onRequestOpenFolderInNewWindow?(url)
                                }
                            } else {
                                Button("Open to the Side (Split View)") {
                                    viewModel.openInSecondarySplit(url)
                                }
                                Button("Open in New Window") {
                                    viewModel.openFileInNewWindow(url)
                                }
                            }
                            Button(isDir ? "Unpin Folder" : "Unpin File") { viewModel.togglePinned(url: url) }
                            Button("Reveal in Finder") { viewModel.revealInFinder(url) }
                        }
                    }
                }
                .padding(.vertical, 3)
            }
        }
    }

    // MARK: - Filter Bar

    private var filterBar: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
            HStack(spacing: 4) {
                Image(systemName: "magnifyingglass")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)

                TextField("Filter files…", text: $viewModel.sidebarSearchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5, design: theme.isBlueprint ? .monospaced : .default))
                    .onKeyPress(.downArrow) {
                        isTreeFocused = true
                        viewModel.moveTreeSelection(delta: 0)
                        return .handled
                    }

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
            .background(theme.isBlueprint ? theme.cardBackground : Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: theme.cornerRadius)
                    .stroke(theme.hairline, lineWidth: 1)
            )

            Menu {
                ForEach(WorkspaceFileTypeFilter.allCases) { filter in
                    Button {
                        viewModel.explorerFileTypeFilter = filter
                    } label: {
                        if viewModel.explorerFileTypeFilter == filter {
                            Label(filter.displayName, systemImage: "checkmark")
                        } else {
                            Text(filter.displayName)
                        }
                    }
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 10, weight: viewModel.explorerFileTypeFilter != .all ? .semibold : .medium))
                    if viewModel.explorerFileTypeFilter != .all {
                        Text(viewModel.explorerFileTypeFilter.shortLabel)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(viewModel.explorerFileTypeFilter != .all ? theme.accent.opacity(0.18) : (theme.isDark ? theme.cardBackground : Color(nsColor: .textBackgroundColor)))
                .foregroundColor(viewModel.explorerFileTypeFilter != .all ? theme.accent : theme.secondaryText)
                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: theme.cornerRadius)
                        .stroke(viewModel.explorerFileTypeFilter != .all ? theme.accent.opacity(0.45) : theme.hairline, lineWidth: 1)
                )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Filter Explorer by File Type (\(viewModel.explorerFileTypeFilter.displayName))")
            }

            if viewModel.isGitRepository {
                let changedCount = viewModel.gitSnapshot.changedFilesVsBaseCanonicalPaths.union(viewModel.unsavedBuffers.keys).count
                HStack(spacing: 6) {
                    Button {
                        viewModel.explorerChangedOnlyFilter.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: viewModel.explorerChangedOnlyFilter ? "checkmark.circle.fill" : "circle.dashed")
                                .font(.system(size: 9.5, weight: .semibold))
                            Text(viewModel.isOnBaseBranch ? "Changed" : "Changed vs \(viewModel.gitSnapshot.baseBranchName)")
                                .font(.system(size: 10, weight: .semibold))
                            if changedCount > 0 {
                                Text("\(changedCount)")
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 0.5)
                                    .background(viewModel.explorerChangedOnlyFilter ? theme.accent.opacity(0.24) : theme.controlBackground)
                                    .clipShape(Capsule())
                            }
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2.5)
                        .background(viewModel.explorerChangedOnlyFilter ? theme.accent.opacity(0.16) : Color.clear)
                        .foregroundStyle(viewModel.explorerChangedOnlyFilter ? theme.accent : theme.secondaryText)
                        .clipShape(Capsule())
                        .overlay(
                            Capsule().stroke(viewModel.explorerChangedOnlyFilter ? theme.accent.opacity(0.45) : theme.hairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .help(viewModel.isOnBaseBranch ? "Show only uncommitted modified files" : "Show only files changed compared to \(viewModel.gitSnapshot.baseBranchName)")

                    Spacer(minLength: 0)
                }
            }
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

                if !viewModel.sidebarSearchQuery.isEmpty || viewModel.explorerFileTypeFilter != .all || viewModel.explorerChangedOnlyFilter {
                    Text("No matching files")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Button("Reset Filters") {
                        viewModel.sidebarSearchQuery = ""
                        viewModel.explorerFileTypeFilter = .all
                        viewModel.explorerChangedOnlyFilter = false
                    }
                    .controlSize(.small)
                } else {
                    Text("Folder is empty")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    Button("New File…") {
                        viewModel.createNewDiagramInFolder()
                    }
                    .controlSize(.small)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding()
        } else {
            let collidingPaths = Self.collidingStemPaths(in: viewModel.workspaceScanResult?.rootNode)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(entries) { entry in
                            let rowUnsaved = entry.node.isDirectory
                                ? (!entry.isExpanded && viewModel.directoryHasUnsavedChanges(entry.node))
                                : viewModel.hasUnsavedChanges(forCanonicalPath: entry.id)
                            let rowGitStatus = entry.node.isDirectory
                                ? nil
                                : viewModel.gitStatus(forCanonicalPath: entry.id)
                            let dirHasGit = entry.node.isDirectory
                                && !entry.isExpanded
                                && viewModel.directoryHasGitChanges(entry.node)
                            let nodeDetectedMode = entry.node.isDirectory
                                ? nil
                                : BPMNSupport.detectMode(for: entry.node.url, content: "")
                            let nodeSupportsCompare = nodeDetectedMode?.supportsCompareMode == true
                            let canCompareHead = viewModel.isGitRepository
                                && !entry.node.isDirectory
                                && (entry.node.isDiagramFile || nodeSupportsCompare)
                                && viewModel.gitSnapshot.repoRootURL.flatMap {
                                    GitService.relativePath(for: entry.node.url, repoRootURL: $0)
                                } != nil

                            let rowLastCommit = entry.node.isDirectory
                                ? nil
                                : viewModel.fileLastCommit(forCanonicalPath: entry.id)

                            let isRowPinned = viewModel.isPinned(canonicalPath: entry.id)
                            let isRowCommonSandbox = viewModel.isCommonSandboxFile(entry.node.url)
                            let relPathForReview = viewModel.relativeWorkspacePath(for: entry.node.url)
                            let rowReviewCount = entry.node.isDirectory ? 0 : viewModel.openReviewCount(forRelativePath: relPathForReview)

                            FileTreeRowView(
                                entry: entry,
                                templates: viewModel.templates,
                                theme: theme,
                                viewMode: viewModel.explorerViewMode,
                                lastCommit: rowLastCommit,
                                isSelected: !entry.node.isDirectory && entry.id == viewModel.activeCanonicalFilePath,
                                isFocused: isTreeFocused && entry.id == viewModel.focusedTreeEntryID,
                                hasUnsavedChanges: rowUnsaved,
                                gitStatus: rowGitStatus,
                                directoryHasGitChanges: dirHasGit,
                                showFileExtension: !entry.node.isDiagramFile || collidingPaths.contains(entry.id),
                                isCompareBase: viewModel.isCompareModeActive && viewModel.compareBaseDescriptor?.canonicalPath == entry.id,
                                isPinned: isRowPinned,
                                isSandboxItem: isRowCommonSandbox,
                                openReviewCount: rowReviewCount,
                                canCompareWithActive: !entry.node.isDirectory
                                    && viewModel.documentMode.supportsCompareMode
                                    && entry.id != viewModel.activeCanonicalFilePath
                                    && (nodeDetectedMode == viewModel.documentMode
                                        || (viewModel.documentMode == .swagger && nodeDetectedMode == .jsonData)
                                        || (viewModel.documentMode == .jsonData && nodeDetectedMode == .swagger)),
                                canCompareWithGitHead: canCompareHead,
                                canRestoreToBase: viewModel.canRestoreFileToBaseBranch(url: entry.node.url),
                                baseBranchName: viewModel.gitSnapshot.baseBranchName,
                                canDiscardToHead: viewModel.canDiscardFileChangesToHead(url: entry.node.url),
                                onSelect: {
                                    isTreeFocused = true
                                    viewModel.focusedTreeEntryID = entry.id
                                    viewModel.selectTreeNode(entry.node)
                                },
                                onDoubleClickNonEditable: {
                                    if !entry.node.isDirectory && !entry.node.isEditableText {
                                        viewModel.openNodeInDefaultApp(entry.node)
                                    } else {
                                        isTreeFocused = true
                                        viewModel.focusedTreeEntryID = entry.id
                                        viewModel.openTreeNodePinned(entry.node)
                                    }
                                },
                                onNewDiagramHere: { chosenTemplate in
                                    viewModel.createNewDiagramInFolder(targetDirectory: entry.node.url, template: chosenTemplate)
                                },
                                onNewBlankHere: { kind in
                                    viewModel.createNewBlankFileInFolder(targetDirectory: entry.node.url, kind: kind)
                                },
                                onNewFolderHere: {
                                    viewModel.promptNewFolder(in: entry.node.url)
                                },
                                onRename: {
                                    viewModel.promptRenameNode(entry.node)
                                },
                                onDelete: {
                                    viewModel.promptDeleteNode(entry.node)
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
                                },
                                onCompareWithActive: {
                                    viewModel.startCompareWithFile(entry.node.url)
                                },
                                onCompareWithGitHead: {
                                    viewModel.compareFileWithGitHead(url: entry.node.url)
                                },
                                onTogglePin: {
                                    viewModel.togglePinned(url: entry.node.url)
                                },
                                onOpenInNewWindow: {
                                    if entry.node.isDirectory {
                                        viewModel.onRequestOpenFolderInNewWindow?(entry.node.url)
                                    } else {
                                        viewModel.openFileInNewWindow(entry.node.url)
                                    }
                                },
                                onOpenToSide: {
                                    if !entry.node.isDirectory {
                                        viewModel.openInSecondarySplit(entry.node.url)
                                    }
                                },
                                onRestoreToBase: {
                                    viewModel.confirmAndRestoreFileToBaseBranch(url: entry.node.url)
                                },
                                onDiscardToHead: {
                                    viewModel.confirmAndDiscardFileToHead(url: entry.node.url)
                                }
                            )
                            .id(entry.id)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .focusable()
                .focusEffectDisabled()
                .focused($isTreeFocused)
                .onKeyPress(.upArrow) {
                    viewModel.moveTreeSelection(delta: -1)
                    return .handled
                }
                .onKeyPress(.downArrow) {
                    viewModel.moveTreeSelection(delta: 1)
                    return .handled
                }
                .onKeyPress(.rightArrow) {
                    viewModel.expandOrDescendFocusedTreeEntry()
                    return .handled
                }
                .onKeyPress(.leftArrow) {
                    viewModel.collapseOrAscendFocusedTreeEntry()
                    return .handled
                }
                .onKeyPress(.return) {
                    viewModel.activateFocusedTreeEntry()
                    return .handled
                }
                .onChange(of: viewModel.sidebarScrollToEntryRequest?.nonce) { _, _ in
                    if let req = viewModel.sidebarScrollToEntryRequest {
                        withAnimation(.easeOut(duration: 0.12)) {
                            proxy.scrollTo(req.id, anchor: .center)
                        }
                    }
                }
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

            Text("Open a project folder to browse and edit PlantUML & BPMN 2.0 diagrams like an IDE, or drop a folder onto this window.")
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

            Button {
                viewModel.openNewProjectSheet()
            } label: {
                Label("New Git Project…", systemImage: "folder.badge.plus")
            }
            .buttonStyle(.bordered)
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
        .background(theme.statusBarBackground)
    }

    private static func collidingStemPaths(in root: FileTreeNode?) -> Set<String> {
        guard let root else { return [] }
        var collisions = Set<String>()
        func visit(_ dir: FileTreeNode) {
            var groups: [String: [String]] = [:]
            for child in dir.children {
                if child.isDirectory {
                    visit(child)
                } else if child.isDiagramFile {
                    let stem = child.url.deletingPathExtension().lastPathComponent.lowercased()
                    groups[stem, default: []].append(child.id)
                }
            }
            for ids in groups.values where ids.count > 1 {
                collisions.formUnion(ids)
            }
        }
        visit(root)
        return collisions
    }

    private func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

private struct FileTreeRowView: View {
    let entry: FlatTreeEntry
    let templates: [DiagramTemplate]
    let theme: StudioThemeColors
    let viewMode: ExplorerViewMode
    let lastCommit: GitFileLastCommit?
    let isSelected: Bool
    let isFocused: Bool
    let hasUnsavedChanges: Bool
    let gitStatus: GitChangeStatus?
    let directoryHasGitChanges: Bool
    let showFileExtension: Bool
    let isCompareBase: Bool
    let isPinned: Bool
    let isSandboxItem: Bool
    let openReviewCount: Int
    let canCompareWithActive: Bool
    let canCompareWithGitHead: Bool
    let canRestoreToBase: Bool
    let baseBranchName: String
    let canDiscardToHead: Bool
    let onSelect: () -> Void
    let onDoubleClickNonEditable: () -> Void
    let onNewDiagramHere: (DiagramTemplate?) -> Void
    let onNewBlankHere: (DiagramKind) -> Void
    let onNewFolderHere: () -> Void
    let onRename: () -> Void
    let onDelete: () -> Void
    let onSaveFile: () -> Void
    let onDiscardChanges: () -> Void
    let onRevealInFinder: () -> Void
    let onOpenDefaultApp: () -> Void
    let onCopyPath: () -> Void
    let onCopyInclude: () -> Void
    let onCompareWithActive: () -> Void
    let onCompareWithGitHead: () -> Void
    let onTogglePin: () -> Void
    let onOpenInNewWindow: () -> Void
    let onOpenToSide: () -> Void
    let onRestoreToBase: () -> Void
    let onDiscardToHead: () -> Void

    @State private var isHovering = false

    private var displayName: String {
        if entry.node.isDirectory || showFileExtension {
            return entry.node.name
        }
        return entry.node.url.deletingPathExtension().lastPathComponent
    }

    private var extendedMetadataLine: String? {
        guard viewMode == .extended, !entry.node.isDirectory else { return nil }
        let dateText: String = {
            if let lastCommit, !lastCommit.relativeDate.isEmpty {
                return Self.compactRelativeDate(lastCommit.relativeDate)
            }
            if let modifiedDate = entry.node.modifiedDate {
                return Self.fallbackDateFormatter.string(from: modifiedDate)
            }
            return ""
        }()
        let commentText: String = {
            if let lastCommit, !lastCommit.subject.isEmpty {
                return lastCommit.subject
            }
            if gitStatus == .untracked || gitStatus == .added {
                return "Uncommitted"
            }
            return "Local file"
        }()
        if dateText.isEmpty {
            return commentText
        }
        return "\(dateText) · \(commentText)"
    }

    private var rowTooltip: String {
        if let lastCommit, !lastCommit.subject.isEmpty {
            return "\(entry.node.name)\n\(lastCommit.relativeDate) — \(lastCommit.subject)"
        }
        return entry.node.name
    }

    private static let fallbackDateFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateStyle = .short
        fmt.timeStyle = .none
        return fmt
    }()

    private static func compactRelativeDate(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: " seconds ago", with: "s ago")
            .replacingOccurrences(of: " second ago", with: "s ago")
            .replacingOccurrences(of: " minutes ago", with: "m ago")
            .replacingOccurrences(of: " minute ago", with: "m ago")
            .replacingOccurrences(of: " hours ago", with: "h ago")
            .replacingOccurrences(of: " hour ago", with: "h ago")
            .replacingOccurrences(of: " days ago", with: "d ago")
            .replacingOccurrences(of: " day ago", with: "d ago")
            .replacingOccurrences(of: " weeks ago", with: "w ago")
            .replacingOccurrences(of: " week ago", with: "w ago")
            .replacingOccurrences(of: " months ago", with: "mo ago")
            .replacingOccurrences(of: " month ago", with: "mo ago")
            .replacingOccurrences(of: " years ago", with: "y ago")
            .replacingOccurrences(of: " year ago", with: "y ago")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                if entry.node.isDirectory {
                    Image(systemName: entry.isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 9, height: 10)
                }

                Image(systemName: iconName)
                    .font(.system(size: 12))
                    .foregroundStyle(iconColor)
                    .frame(width: 13)

                Text(displayName)
                    .font(.system(
                        size: 12.5,
                        weight: (isSelected || entry.node.isDirectory) ? .semibold : .regular
                    ))
                    .foregroundStyle(rowTextColor)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .layoutPriority(1)

                Spacer(minLength: 3)

                if entry.node.isDirectory {
                    HStack(spacing: 4) {
                        if hasUnsavedChanges {
                            Circle()
                                .fill(theme.accentAmber)
                                .frame(width: 6, height: 6)
                                .help("Contains files with unsaved edits")
                        } else if directoryHasGitChanges {
                            Circle()
                                .fill(theme.accentNominal)
                                .frame(width: 5.5, height: 5.5)
                                .help("Contains Git working-tree changes")
                        }
                        if !entry.isExpanded && entry.node.plantUMLDescendantCount > 0 {
                            Text("\(entry.node.plantUMLDescendantCount)")
                                .font(.system(size: 10, design: .monospaced).monospacedDigit())
                                .foregroundStyle(theme.tertiaryText)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(2)
                } else {
                    HStack(spacing: 4) {
                        if isSandboxItem {
                            Text("SANDBOX")
                                .font(.system(size: 7.5, weight: .bold, design: .monospaced))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(theme.accentAmber.opacity(0.15))
                                .foregroundStyle(theme.accentAmber)
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                        }
                        if openReviewCount > 0 {
                            Text("💬\(openReviewCount)")
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(theme.accent.opacity(0.15))
                                .foregroundStyle(theme.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                        }
                        if isCompareBase {
                            Text("BASE")
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(Color.red.opacity(0.16))
                                .foregroundStyle(.red)
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                        }
                        if let gitStatus {
                            Text(gitStatus.badgeLetter)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                                .foregroundStyle(gitStatusColor(gitStatus, theme: theme))
                                .help("Git: \(gitStatus.displayName)")
                        }
                        if hasUnsavedChanges {
                            Circle()
                                .fill(theme.accentAmber)
                                .frame(width: 7, height: 7)
                                .help("Unsaved changes — press ⌘S or right-click to save")
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(2)
                }
            }

            if let extendedMetadataLine {
                Text(extendedMetadataLine)
                    .font(.system(size: 10))
                    .foregroundStyle(theme.tertiaryText)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.leading, 17)
            }
        }
        .padding(.leading, CGFloat(entry.depth) * 10 + 6)
        .padding(.trailing, 5)
        .padding(.vertical, (viewMode == .extended && !entry.node.isDirectory) ? 4.5 : 3.5)
        .background(rowBackground)
        .overlay(alignment: .leading) {
            ZStack(alignment: .leading) {
                if entry.depth > 0 {
                    ForEach(0..<entry.depth, id: \.self) { level in
                        Rectangle()
                            .fill(theme.hairline.opacity(theme.isBlueprint ? 0.85 : 0.45))
                            .frame(width: 1)
                            .padding(.leading, CGFloat(level) * 10 + 10)
                    }
                }
                if theme.isBlueprint && isSelected {
                    Rectangle()
                        .fill(theme.accent)
                        .frame(width: 2)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius)
                .stroke(isFocused ? theme.accent.opacity(0.65) : Color.clear, lineWidth: 1)
        )
        .padding(.horizontal, 2)
        .contentShape(Rectangle())
        .help(rowTooltip)
        .onHover { hovering in
            isHovering = hovering
        }
        .onTapGesture(count: 2) {
            onDoubleClickNonEditable()
        }
        .onTapGesture(count: 1) {
            onSelect()
        }
        .contextMenu {
            if entry.node.isDirectory {
                Menu("New File Here…") {
                    Section("Blank File") {
                        ForEach(AppFileTypeCategory.allCases) { category in
                            Button {
                                onNewBlankHere(category.defaultDiagramKind)
                            } label: {
                                Label(category.blankLabel, systemImage: category.systemImage)
                            }
                        }
                    }

                    Divider()

                    Menu("From Template") {
                        let customs = templates.filter { !$0.isBuiltIn }
                        let builtIns = templates.filter(\.isBuiltIn)
                        if !customs.isEmpty {
                            Section("Custom Templates") {
                                ForEach(customs) { template in
                                    Button {
                                        onNewDiagramHere(template)
                                    } label: {
                                        Label(template.name, systemImage: template.kind.systemImage)
                                    }
                                }
                            }
                            Divider()
                        }

                        ForEach(AppFileTypeCategory.allCases) { category in
                            let matches = builtIns.filter { category.matches($0.kind) }
                            if matches.count > 1 {
                                Menu("\(category.title) (\(category.extensionLabel))") {
                                    ForEach(matches) { template in
                                        Button {
                                            onNewDiagramHere(template)
                                        } label: {
                                            Label(template.name, systemImage: template.kind.systemImage)
                                        }
                                    }
                                }
                            } else if let single = matches.first {
                                Button {
                                    onNewDiagramHere(single)
                                } label: {
                                    Label(single.name, systemImage: single.kind.systemImage)
                                }
                            }
                        }
                    }
                }
                Button("New Folder…") {
                    onNewFolderHere()
                }
                Button(isPinned ? "Unpin Folder from Branch" : "Pin Folder to Branch") {
                    onTogglePin()
                }
                Button("Open Folder in New Window") {
                    onOpenInNewWindow()
                }
                Divider()
                Button("Rename…") {
                    onRename()
                }
                Button("Move to Trash…", role: .destructive) {
                    onDelete()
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
                if canCompareWithActive || canCompareWithGitHead {
                    if canCompareWithActive {
                        Button("Compare with Active Diagram") {
                            onCompareWithActive()
                        }
                    }
                    if canCompareWithGitHead {
                        Button("Compare with Git HEAD") {
                            onCompareWithGitHead()
                        }
                    }
                    Divider()
                }
                if canRestoreToBase || canDiscardToHead {
                    if canRestoreToBase {
                        Button("Restore to \(baseBranchName)…") {
                            onRestoreToBase()
                        }
                    }
                    if canDiscardToHead {
                        Button("Discard Uncommitted Changes…") {
                            onDiscardToHead()
                        }
                    }
                    Divider()
                }
                Button(isPinned ? "Unpin File from Branch" : "Pin File to Branch") {
                    onTogglePin()
                }
                if entry.node.isEditableText {
                    Button("Open in Editor") {
                        onSelect()
                    }
                    Button("Open to the Side (Split View)") {
                        onOpenToSide()
                    }
                    Button("Open in New Window") {
                        onOpenInNewWindow()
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
                Button("Rename…") {
                    onRename()
                }
                Button("Move to Trash…", role: .destructive) {
                    onDelete()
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
        case .bpmn:
            return "rectangle.connected.to.line.below"
        case .mermaid:
            return "waveform.path.ecg"
        case .likeC4:
            return "cube.transparent"
        case .whiteboard:
            return "square.on.circle"
        case .sqlDDL:
            return "cylinder.split.1x2"
        case .markdown:
            return "doc.richtext"
        case .swagger:
            return "curlybraces.square"
        case .jsonData:
            return "curlybraces"
        case .textDocument:
            return "doc.plaintext"
        case .other:
            return "doc"
        }
    }

    private var iconColor: Color {
        switch entry.node.kind {
        case .directory:
            return entry.node.plantUMLDescendantCount > 0 ? theme.accent : theme.secondaryText
        case .plantUML:
            return theme.accent
        case .bpmn:
            return theme.isDark ? theme.accentAmber : .teal
        case .mermaid:
            return Color.pink
        case .likeC4:
            return theme.isDark ? Color.indigo : Color.indigo
        case .whiteboard:
            return theme.isDark ? Color.orange : Color.indigo
        case .sqlDDL:
            return theme.isDark ? Color.cyan : Color.blue
        case .markdown:
            return theme.isBlueprint ? Color.indigo : Color.purple
        case .swagger:
            return theme.isBlueprint ? Color.mint : Color.green
        case .jsonData:
            return theme.isDark ? Color.teal : Color.cyan
        case .textDocument:
            return theme.secondaryText
        case .other:
            return theme.tertiaryText
        }
    }

    private var rowTextColor: Color {
        if isSelected {
            return theme.primaryText
        }
        if entry.node.kind == .other {
            return theme.secondaryText
        }
        return theme.primaryText
    }

    private var rowBackground: Color {
        if isSelected {
            return theme.accent.opacity(theme.isBlueprint ? 0.16 : 0.20)
        }
        if isHovering {
            return Color.primary.opacity(0.06)
        }
        return Color.clear
    }
}

private struct OpenEditorSidebarRow: View {
    let item: OpenEditorItem
    let theme: StudioThemeColors
    let canCloseToRight: Bool
    let onSelect: () -> Void
    let onPin: () -> Void
    let onSave: () -> Void
    let onClose: () -> Void
    let onCloseToRight: () -> Void
    let onCloseAll: () -> Void
    let onOpenInNewWindow: () -> Void
    let onMoveToNewWindow: () -> Void
    let onOpenToSide: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 5) {
            Button(action: onClose) {
                ZStack {
                    if item.isDirty && !isHovering {
                        Circle()
                            .fill(theme.accentAmber)
                            .frame(width: 7, height: 7)
                    } else {
                        Image(systemName: "xmark")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(isHovering ? theme.primaryText : theme.tertiaryText)
                            .opacity(isHovering || item.isActive ? 1 : 0.65)
                    }
                }
                .frame(width: 14, height: 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(item.isDirty ? "Unsaved changes — click to close" : "Close editor")

            Image(systemName: openEditorIconName(for: item.documentMode))
                .font(.system(size: 11))
                .foregroundStyle(openEditorIconColor(for: item.documentMode))

            Text(item.title)
                .font(.system(size: 11.5, weight: item.isActive ? .semibold : .regular))
                .italic(item.isPreview)
                .foregroundStyle(item.isActive ? theme.primaryText : theme.secondaryText)
                .lineLimit(1)
                .truncationMode(.middle)

            if let subtitle = item.subtitlePath, !subtitle.isEmpty {
                Text(subtitle)
                    .font(.system(size: 10))
                    .foregroundStyle(theme.tertiaryText)
                    .lineLimit(1)
                    .truncationMode(.head)
            }

            Spacer(minLength: 2)

            if item.isDirty {
                if isHovering && item.url != nil {
                    Button(action: onSave) {
                        Image(systemName: "square.and.arrow.down")
                            .font(.system(size: 10))
                            .foregroundStyle(theme.accentAmber)
                    }
                    .buttonStyle(.plain)
                    .help("Save \(item.title)")
                } else {
                    Text("M")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .foregroundStyle(theme.accentAmber)
                        .help("Unsaved changes")
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(
            item.isActive
                ? theme.accent.opacity(theme.isBlueprint ? 0.16 : 0.20)
                : (isHovering ? Color.primary.opacity(0.06) : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovering = hovering
        }
        .onTapGesture(count: 2) {
            onPin()
        }
        .onTapGesture {
            onSelect()
        }
        .contextMenu {
            if item.isPreview {
                Button("Keep Open") {
                    onPin()
                }
            }
            if item.isDirty {
                Button("Save") {
                    onSave()
                }
            }
            if item.url != nil {
                Divider()
                Button("Open to the Side (Split View)") {
                    onOpenToSide()
                }
                Button("Open in New Window") {
                    onOpenInNewWindow()
                }
                Button("Move to New Window") {
                    onMoveToNewWindow()
                }
            }
            Divider()
            Button("Close") {
                onClose()
            }
            Button("Close All to the Right") {
                onCloseToRight()
            }
            .disabled(!canCloseToRight)
            Button("Close All") {
                onCloseAll()
            }
        }
    }

    private func openEditorIconName(for mode: DiagramDocumentMode) -> String {
        switch mode {
        case .bpmn: return "rectangle.connected.to.line.below"
    case .mermaid: return "waveform.path.ecg"
        case .likeC4: return "cube.transparent"
        case .whiteboard: return "square.on.circle"
        case .sqlDDL: return "cylinder.split.1x2"
        case .markdown: return "doc.richtext"
        case .swagger: return "curlybraces.square"
        case .jsonData: return "curlybraces"
        case .plantUML: return "doc.plaintext"
        }
    }

    private func openEditorIconColor(for mode: DiagramDocumentMode) -> Color {
        switch mode {
        case .bpmn: return theme.isDark ? theme.accentAmber : .teal
    case .mermaid: return Color.pink
        case .likeC4: return theme.isDark ? Color.indigo : Color.indigo
        case .whiteboard: return theme.isDark ? Color.orange : Color.indigo
        case .sqlDDL: return theme.isDark ? Color.cyan : Color.blue
        case .markdown: return theme.isDark ? Color.indigo : Color.purple
        case .swagger: return theme.isDark ? Color.mint : Color.green
        case .jsonData: return theme.isDark ? Color.teal : Color.cyan
        case .plantUML: return theme.accent
        }
    }
}
