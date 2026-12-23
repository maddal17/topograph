import AppKit
import TopographCore
import SwiftUI

struct GitSidebarView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var isStagedExpanded: Bool = true
    @State private var isChangesExpanded: Bool = true
    @State private var isCommitsExpanded: Bool = true

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    var body: some View {
        VStack(spacing: 0) {
            if !viewModel.isGitRepository {
                notAGitRepoView
            } else {
                gitHeaderBar
                Rectangle().fill(theme.hairline).frame(height: 1)

                gitActionFeedbackBanner

                commitComposerSection
                Rectangle().fill(theme.hairline).frame(height: 1)

                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if !viewModel.stagedGitChanges.isEmpty {
                            stagedChangesSection
                            Rectangle().fill(theme.hairline).frame(height: 1)
                        }
                        changesSection
                        Rectangle().fill(theme.hairline).frame(height: 1)
                        commitsSection
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.sidebarBackground)
    }

    // MARK: - Header Bar

    private var gitHeaderBar: some View {
        HStack(spacing: 5) {
            Menu {
                ForEach(viewModel.gitSnapshot.localBranches, id: \.self) { branch in
                    Button {
                        viewModel.gitSwitchBranch(branch)
                    } label: {
                        HStack {
                            Text(branch)
                            if branch == viewModel.gitSnapshot.branchName && !viewModel.gitSnapshot.isDetachedHead {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
                if !viewModel.gitSnapshot.localBranches.isEmpty {
                    Divider()
                }
                Button("New Branch…") {
                    viewModel.promptGitNewBranch()
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "arrow.triangle.branch")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(theme.accent)

                    Text(viewModel.gitSnapshot.isDetachedHead
                         ? "@\(viewModel.gitSnapshot.branchName)"
                         : viewModel.gitSnapshot.branchName)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    if viewModel.gitSnapshot.aheadCount > 0 || viewModel.gitSnapshot.behindCount > 0 {
                        Text("↑\(viewModel.gitSnapshot.aheadCount) ↓\(viewModel.gitSnapshot.behindCount)")
                            .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(theme.accent)
                    }

                    Image(systemName: "chevron.down")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(theme.tertiaryText)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(theme.accent.opacity(0.10))
                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: theme.cornerRadius)
                        .stroke(theme.accent.opacity(0.28), lineWidth: 1)
                )
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .disabled(viewModel.isRunningGitAction)
            .help("Switch or create Git branch")

            Spacer(minLength: 2)

            Button {
                viewModel.gitFetch()
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.borderless)
            .disabled(viewModel.isRunningGitAction || !viewModel.gitSnapshot.hasRemote)
            .help("Fetch from Remote")

            Button {
                viewModel.gitPull()
            } label: {
                Image(systemName: "arrow.down.circle")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(viewModel.gitSnapshot.behindCount > 0 ? theme.accent : theme.secondaryText)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.borderless)
            .disabled(viewModel.isRunningGitAction || !viewModel.gitSnapshot.hasRemote)
            .help("Pull from Remote")

            Button {
                viewModel.gitPush()
            } label: {
                Image(systemName: "arrow.up.circle")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(viewModel.gitSnapshot.aheadCount > 0 ? theme.accent : theme.secondaryText)
                    .frame(width: 20, height: 20)
            }
            .buttonStyle(.borderless)
            .disabled(!viewModel.canGitPush)
            .help("Push to Remote (⇧⌘U)")

            Button {
                viewModel.gitShowDiagramsOnly.toggle()
            } label: {
                Text("Diag")
                    .font(.system(size: 9.5, weight: viewModel.gitShowDiagramsOnly ? .semibold : .medium, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2.5)
                    .background(viewModel.gitShowDiagramsOnly ? theme.accent.opacity(0.20) : theme.controlBackground)
                    .foregroundStyle(viewModel.gitShowDiagramsOnly ? theme.accent : theme.secondaryText)
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                    .overlay(
                        RoundedRectangle(cornerRadius: theme.cornerRadius)
                            .stroke(viewModel.gitShowDiagramsOnly ? theme.accent.opacity(0.45) : theme.hairline, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .help("Show only diagram files (.puml, .bpmn) in Changes & Commit diffs")

            if viewModel.isLoadingGit {
                ProgressView()
                    .controlSize(.mini)
                    .frame(width: 18, height: 18)
            } else {
                Button {
                    viewModel.refreshGitStatus()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.borderless)
                .help("Refresh Git changes & commits")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(theme.cardHeaderBackground)
    }

    // MARK: - Action Progress & Error Banner

    @ViewBuilder
    private var gitActionFeedbackBanner: some View {
        if viewModel.isRunningGitAction {
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.mini)
                Text(viewModel.gitActionStatusText ?? "Running Git command…")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(theme.accent.opacity(0.08))
            Rectangle().fill(theme.hairline).frame(height: 1)
        } else if let err = viewModel.gitLastErrorMessage {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
                    .padding(.top, 1)

                Text(err)
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.primaryText)
                    .textSelection(.enabled)
                    .lineLimit(4)

                Spacer(minLength: 4)

                Button {
                    viewModel.dismissGitError()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(theme.secondaryText)
                }
                .buttonStyle(.plain)
                .help("Dismiss Git error")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.red.opacity(0.12))
            Rectangle().fill(Color.red.opacity(0.35)).frame(height: 1)
        }
    }

    // MARK: - Commit & Push Composer

    private var commitComposerSection: some View {
        VStack(spacing: 6) {
            TextField("Message (Enter to commit)", text: $viewModel.gitCommitMessage)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(theme.controlBackground)
                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                .overlay(
                    RoundedRectangle(cornerRadius: theme.cornerRadius)
                        .stroke(theme.hairline, lineWidth: 1)
                )
                .disabled(viewModel.isRunningGitAction)
                .onSubmit {
                    if viewModel.canGitCommit {
                        viewModel.gitCommit(andPush: false)
                    }
                }

            HStack(spacing: 6) {
                Button {
                    viewModel.gitCommit(andPush: false)
                } label: {
                    Label("Commit", systemImage: "checkmark.circle")
                        .font(.system(size: 11, weight: .semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(!viewModel.canGitCommit)
                .help("Commit staged changes (or all changes if none staged)")

                if viewModel.canGitCommit && viewModel.canGitPush {
                    Button {
                        viewModel.gitCommit(andPush: true)
                    } label: {
                        Label("Commit & Push", systemImage: "arrow.up.circle.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Commit changes and push to remote")
                } else if viewModel.canGitPush {
                    Button {
                        viewModel.gitPush()
                    } label: {
                        let label = viewModel.gitSnapshot.aheadCount > 0
                            ? "Push ↑\(viewModel.gitSnapshot.aheadCount)"
                            : "Push"
                        Label(label, systemImage: "arrow.up.circle")
                            .font(.system(size: 11, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(viewModel.gitSnapshot.aheadCount > 0 ? theme.accent : nil)
                    .controlSize(.small)
                    .help("Push commits to remote (⇧⌘U)")
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .background(theme.sidebarBackground)
    }

    // MARK: - Staged Changes Section

    private var stagedChangesSection: some View {
        let staged = viewModel.stagedGitChanges
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Button {
                    isStagedExpanded.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isStagedExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(theme.secondaryText)
                            .frame(width: 10)

                        Text(theme.isBlueprint ? "STAGED CHANGES" : "Staged Changes")
                            .font(.system(size: 10.5, weight: .bold, design: theme.isBlueprint ? .monospaced : .default))
                            .foregroundStyle(theme.secondaryText)

                        Text("\(staged.count)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(theme.accentNominal.opacity(0.18))
                            .foregroundStyle(theme.accentNominal)
                            .clipShape(Capsule())
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    viewModel.gitUnstageAll()
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(.borderless)
                .disabled(viewModel.isRunningGitAction)
                .help("Unstage All Changes")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)

            if isStagedExpanded {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(staged) { change in
                        gitFileRow(for: change, isStagedSection: true)
                    }
                }
                .padding(.bottom, 6)
            }
        }
    }

    // MARK: - Working Tree Changes

    private var changesSection: some View {
        let totalChanges = viewModel.gitWorkingChangesCount
        let unstaged = viewModel.unstagedGitChanges

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 5) {
                Button {
                    isChangesExpanded.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isChangesExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(theme.secondaryText)
                            .frame(width: 10)

                        Text(theme.isBlueprint ? "CHANGES" : "Changes")
                            .font(.system(size: 10.5, weight: .bold, design: theme.isBlueprint ? .monospaced : .default))
                            .foregroundStyle(theme.secondaryText)

                        Text("\(unstaged.count)")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(!unstaged.isEmpty ? theme.accentAmber.opacity(0.18) : theme.controlBackground)
                            .foregroundStyle(!unstaged.isEmpty ? theme.accentAmber : theme.tertiaryText)
                            .clipShape(Capsule())
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                if !unstaged.isEmpty {
                    Button {
                        viewModel.gitStageAll()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(theme.secondaryText)
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.borderless)
                    .disabled(viewModel.isRunningGitAction)
                    .help("Stage All Changes")
                }

                if viewModel.canCompareActiveWithGitHead {
                    Button {
                        viewModel.compareActiveWithGitHead()
                    } label: {
                        Image(systemName: "square.on.square.dashed")
                            .font(.system(size: 10.5))
                            .foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.borderless)
                    .help("Compare Active File vs. Git HEAD (⌥⌘D)")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)

            if isChangesExpanded {
                if totalChanges == 0 {
                    Text("Working tree clean")
                        .font(.caption)
                        .foregroundStyle(theme.tertiaryText)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 10)
                } else if unstaged.isEmpty && viewModel.visibleGitChanges.isEmpty {
                    HStack(spacing: 6) {
                        Text("\(totalChanges) non-diagram change\(totalChanges == 1 ? "" : "s") hidden")
                            .font(.caption2)
                            .foregroundStyle(theme.tertiaryText)
                        Button("Show All") {
                            viewModel.gitShowDiagramsOnly = false
                        }
                        .font(.caption2)
                        .buttonStyle(.link)
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                } else if unstaged.isEmpty {
                    Text("All changes staged")
                        .font(.caption)
                        .foregroundStyle(theme.tertiaryText)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 10)
                } else {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(unstaged) { change in
                            gitFileRow(for: change, isStagedSection: false)
                        }
                    }
                    .padding(.bottom, 6)
                }
            }
        }
    }

    private func gitFileRow(for change: GitChangedFile, isStagedSection: Bool) -> some View {
        GitChangedFileRow(
            change: change,
            theme: theme,
            isActiveFile: change.canonicalPath == viewModel.activeCanonicalFilePath,
            isStagedSection: isStagedSection,
            isBusy: viewModel.isRunningGitAction,
            onPrimaryClick: {
                viewModel.compareWorkingChangeWithGitHead(change)
            },
            onStage: {
                viewModel.gitStageFile(change)
            },
            onUnstage: {
                viewModel.gitUnstageFile(change)
            },
            onDiscard: {
                viewModel.gitDiscardFile(change)
            },
            onOpenFile: {
                if FileManager.default.fileExists(atPath: change.fullURL.path) {
                    viewModel.openFile(at: change.fullURL)
                }
            },
            onRevealInFinder: {
                if FileManager.default.fileExists(atPath: change.fullURL.path) {
                    viewModel.revealInFinder(change.fullURL)
                }
            }
        )
    }

    // MARK: - Commits Section (File History / Repo Log)

    private var commitsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Button {
                    isCommitsExpanded.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: isCommitsExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(theme.secondaryText)
                            .frame(width: 10)

                        Text(theme.isBlueprint ? "COMMITS" : "Commits")
                            .font(.system(size: 10.5, weight: .bold, design: theme.isBlueprint ? .monospaced : .default))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Spacer()

                Picker("Scope", selection: $viewModel.gitHistoryScope) {
                    ForEach(GitHistoryScope.allCases) { scope in
                        Text(scope.rawValue).tag(scope)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 104)
                .controlSize(.mini)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)

            if isCommitsExpanded {
                switch viewModel.gitHistoryScope {
                case .activeFile:
                    activeFileCommitsList
                case .repository:
                    repoCommitsList
                }
            }
        }
    }

    @ViewBuilder
    private var activeFileCommitsList: some View {
        if let fileURL = viewModel.currentFileURL {
            HStack(spacing: 4) {
                Image(systemName: "doc.text")
                    .font(.system(size: 9.5))
                    .foregroundStyle(theme.tertiaryText)
                Text(fileURL.lastPathComponent)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                if viewModel.isLoadingActiveFileCommits {
                    ProgressView().controlSize(.mini)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 5)

            if viewModel.activeFileGitCommits.isEmpty && !viewModel.isLoadingActiveFileCommits {
                Text(viewModel.gitRelativePathForActiveFile == nil
                     ? "File is outside repository"
                     : "No commits yet for this file")
                    .font(.caption)
                    .foregroundStyle(theme.tertiaryText)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
            } else {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(viewModel.activeFileGitCommits) { commit in
                        GitFileCommitRow(
                            commit: commit,
                            theme: theme,
                            onCompareWithActive: {
                                viewModel.compareActiveWithGitCommit(commit)
                            },
                            onInspectCommitDiff: {
                                viewModel.compareActiveFileCommitDiff(commit)
                            },
                            onCopyHash: {
                                copyToPasteboard(commit.hash)
                            }
                        )
                    }
                }
                .padding(.bottom, 10)
            }
        } else {
            Text("Open a tracked diagram file to see its commit timeline.")
                .font(.caption)
                .foregroundStyle(theme.tertiaryText)
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
        }
    }

    @ViewBuilder
    private var repoCommitsList: some View {
        if viewModel.gitSnapshot.recentCommits.isEmpty {
            Text("No commits in repository")
                .font(.caption)
                .foregroundStyle(theme.tertiaryText)
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
        } else {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(viewModel.gitSnapshot.recentCommits) { commit in
                    let isExpanded = viewModel.expandedGitCommitHashes.contains(commit.hash)
                    let isLoadingFiles = viewModel.loadingGitCommitHashes.contains(commit.hash)
                    let visibleFiles = viewModel.visibleFiles(forCommitHash: commit.hash)
                    let totalFiles = viewModel.totalFilesCount(forCommitHash: commit.hash)

                    GitRepoCommitRow(
                        commit: commit,
                        theme: theme,
                        isExpanded: isExpanded,
                        isLoadingFiles: isLoadingFiles,
                        visibleFiles: visibleFiles,
                        totalFilesCount: totalFiles,
                        onToggleExpand: {
                            viewModel.toggleGitCommitExpanded(commit.hash)
                        },
                        onShowAllFiles: {
                            viewModel.gitShowDiagramsOnly = false
                        },
                        onSelectFileDiff: { file in
                            viewModel.compareCommitFileDiff(commit: commit, file: file)
                        },
                        onCompareFileWithWorking: { file in
                            viewModel.compareCommitFileWithWorking(commit: commit, file: file)
                        },
                        onOpenWorkingFile: { file in
                            if FileManager.default.fileExists(atPath: file.fullURL.path) {
                                viewModel.openFile(at: file.fullURL)
                            }
                        },
                        onCopyHash: {
                            copyToPasteboard(commit.hash)
                        },
                        onCopyMessage: {
                            copyToPasteboard(commit.subject)
                        }
                    )
                }
            }
            .padding(.bottom, 10)
        }
    }

    private var notAGitRepoView: some View {
        VStack(spacing: 10) {
            Image(systemName: "arrow.triangle.branch")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(theme.tertiaryText)

            Text("Not a Git Repository")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.primaryText)

            Text("Open a Git-tracked folder to inspect modified diagrams, commit history, and visual overlay diffs.")
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 14)

            Button {
                viewModel.refreshGitStatus()
            } label: {
                Label("Refresh", systemImage: "arrow.clockwise")
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    private func copyToPasteboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        viewModel.showTransientStatus("Copied to clipboard")
    }
}

// MARK: - Helpers & Row Views

func gitStatusColor(_ status: GitChangeStatus, theme: StudioThemeColors) -> Color {
    switch status {
    case .modified: return theme.accentAmber
    case .added, .untracked: return theme.accentNominal
    case .deleted: return Color.red
    case .renamed: return theme.accent
    case .conflicted: return Color.purple
    }
}

private struct GitChangedFileRow: View {
    let change: GitChangedFile
    let theme: StudioThemeColors
    let isActiveFile: Bool
    let isStagedSection: Bool
    let isBusy: Bool
    let onPrimaryClick: () -> Void
    let onStage: () -> Void
    let onUnstage: () -> Void
    let onDiscard: () -> Void
    let onOpenFile: () -> Void
    let onRevealInFinder: () -> Void

    @State private var isHovering = false

    private var sectionStatus: GitChangeStatus {
        if isStagedSection {
            return change.stagedStatus ?? change.effectiveStatus
        }
        return change.unstagedStatus ?? change.effectiveStatus
    }

    private var fileIconName: String {
        if change.isBPMNFile { return "rectangle.connected.to.line.below" }
        if change.isPlantUMLFile { return "point.3.connected.trianglepath.dotted" }
        let ext = change.fullURL.pathExtension.lowercased()
        if WorkspaceScanner.markdownExtensions.contains(ext) { return "doc.richtext" }
        if WorkspaceScanner.isSwaggerFilename(change.fullURL) { return "curlybraces.square" }
        return "doc.plaintext"
    }

    private var fileIconColor: Color {
        if change.isBPMNFile { return theme.accentAmber }
        if change.isPlantUMLFile { return theme.accent }
        let ext = change.fullURL.pathExtension.lowercased()
        if WorkspaceScanner.markdownExtensions.contains(ext) { return theme.isBlueprint ? .indigo : .purple }
        if WorkspaceScanner.isSwaggerFilename(change.fullURL) { return theme.isBlueprint ? .mint : .green }
        return theme.secondaryText
    }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: fileIconName)
                .font(.system(size: 11))
                .foregroundStyle(fileIconColor)
                .frame(width: 13)

            VStack(alignment: .leading, spacing: 1) {
                Text(change.fileName)
                    .font(.system(size: 12, weight: isActiveFile ? .semibold : .regular))
                    .foregroundStyle(sectionStatus == .deleted ? theme.secondaryText : theme.primaryText)
                    .strikethrough(sectionStatus == .deleted)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if !change.directoryPath.isEmpty {
                    Text(change.directoryPath)
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(theme.tertiaryText)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }

            Spacer(minLength: 4)

            if isHovering && !isBusy {
                if isStagedSection {
                    Button(action: onUnstage) {
                        Image(systemName: "minus")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(theme.secondaryText)
                            .frame(width: 16, height: 16)
                    }
                    .buttonStyle(.borderless)
                    .help("Unstage Changes")
                } else {
                    Button(action: onDiscard) {
                        Image(systemName: "arrow.uturn.backward")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(theme.secondaryText)
                            .frame(width: 16, height: 16)
                    }
                    .buttonStyle(.borderless)
                    .help("Discard Changes…")

                    Button(action: onStage) {
                        Image(systemName: "plus")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(theme.secondaryText)
                            .frame(width: 16, height: 16)
                    }
                    .buttonStyle(.borderless)
                    .help("Stage Changes")
                }
            }

            Text(sectionStatus.badgeLetter)
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .foregroundStyle(gitStatusColor(sectionStatus, theme: theme))
                .frame(width: 14, alignment: .trailing)
                .help(sectionStatus.displayName)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(isActiveFile ? theme.accent.opacity(0.14) : (isHovering ? Color.primary.opacity(0.06) : Color.clear))
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture { onPrimaryClick() }
        .help(change.isDiagramFile ? "Click to compare HEAD → Working in Overlay Mode" : "Click to open file")
        .contextMenu {
            if isStagedSection {
                Button("Unstage Changes") { onUnstage() }
            } else {
                Button("Stage Changes") { onStage() }
                Button("Discard Changes…", role: .destructive) { onDiscard() }
            }
            Divider()
            if change.isDiagramFile {
                Button("Compare with Git HEAD") { onPrimaryClick() }
            }
            if FileManager.default.fileExists(atPath: change.fullURL.path) {
                Button("Open in Editor") { onOpenFile() }
                Button("Reveal in Finder") { onRevealInFinder() }
            }
        }
    }
}

private struct GitFileCommitRow: View {
    let commit: GitCommitEntry
    let theme: StudioThemeColors
    let onCompareWithActive: () -> Void
    let onInspectCommitDiff: () -> Void
    let onCopyHash: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(commit.shortHash)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(theme.accent.opacity(0.14))
                        .foregroundStyle(theme.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 3))

                    Text(commit.relativeDate)
                        .font(.system(size: 10))
                        .foregroundStyle(theme.tertiaryText)
                        .lineLimit(1)
                }

                Text(commit.subject)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(2)

                Text(commit.authorName)
                    .font(.system(size: 10))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
            }

            Spacer(minLength: 2)

            Button {
                onInspectCommitDiff()
            } label: {
                Text("Δ")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(theme.controlBackground)
                    .foregroundStyle(theme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 3))
                    .overlay(
                        RoundedRectangle(cornerRadius: 3)
                            .stroke(theme.hairline, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .help("Inspect commit diff (Parent → Commit)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(isHovering ? Color.primary.opacity(0.06) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture { onCompareWithActive() }
        .help("Click to compare \(commit.shortHash) → Active diagram")
        .contextMenu {
            Button("Compare \(commit.shortHash) vs. Active Diagram") { onCompareWithActive() }
            Button("Inspect Commit Diff (Parent → \(commit.shortHash))") { onInspectCommitDiff() }
            Divider()
            Button("Copy Commit Hash") { onCopyHash() }
        }
    }
}

private struct GitRepoCommitRow: View {
    let commit: GitCommitEntry
    let theme: StudioThemeColors
    let isExpanded: Bool
    let isLoadingFiles: Bool
    let visibleFiles: [GitCommitFileChange]
    let totalFilesCount: Int
    let onToggleExpand: () -> Void
    let onShowAllFiles: () -> Void
    let onSelectFileDiff: (GitCommitFileChange) -> Void
    let onCompareFileWithWorking: (GitCommitFileChange) -> Void
    let onOpenWorkingFile: (GitCommitFileChange) -> Void
    let onCopyHash: () -> Void
    let onCopyMessage: () -> Void

    @State private var isHovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: 5) {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(theme.secondaryText)
                    .frame(width: 10, height: 14)
                    .padding(.top, 2)

                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 4) {
                        Text(commit.shortHash)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background((commit.isPromoteCommit ? theme.accentNominal : theme.accent).opacity(0.14))
                            .foregroundStyle(commit.isPromoteCommit ? theme.accentNominal : theme.accent)
                            .clipShape(RoundedRectangle(cornerRadius: 3))

                        if commit.isPromoteCommit {
                            Text("PROMOTED")
                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(theme.accentNominal.opacity(0.18))
                                .foregroundStyle(theme.accentNominal)
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                        }

                        ForEach(commit.refs.prefix(2), id: \.self) { ref in
                            Text(ref)
                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1)
                                .background(theme.accentNominal.opacity(0.15))
                                .foregroundStyle(theme.accentNominal)
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                                .lineLimit(1)
                        }

                        Spacer(minLength: 2)

                        Text(commit.relativeDate)
                            .font(.system(size: 9.5))
                            .foregroundStyle(theme.tertiaryText)
                            .lineLimit(1)
                    }

                    Text(commit.subject)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(2)

                    Text(commit.authorName)
                        .font(.system(size: 10))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(isHovering ? Color.primary.opacity(0.06) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
            .onHover { isHovering = $0 }
            .onTapGesture { onToggleExpand() }
            .contextMenu {
                Button("Copy Commit Hash") { onCopyHash() }
                Button("Copy Commit Message") { onCopyMessage() }
            }

            if isExpanded {
                if isLoadingFiles {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text("Loading changed files…")
                            .font(.caption2)
                            .foregroundStyle(theme.tertiaryText)
                    }
                    .padding(.leading, 24)
                    .padding(.vertical, 4)
                } else if totalFilesCount == 0 {
                    Text("No file changes recorded")
                        .font(.caption2)
                        .foregroundStyle(theme.tertiaryText)
                        .padding(.leading, 24)
                        .padding(.vertical, 4)
                } else if visibleFiles.isEmpty {
                    HStack(spacing: 5) {
                        Text("\(totalFilesCount) non-diagram file\(totalFilesCount == 1 ? "" : "s")")
                            .font(.caption2)
                            .foregroundStyle(theme.tertiaryText)
                        Button("Show All") { onShowAllFiles() }
                            .font(.caption2)
                            .buttonStyle(.link)
                    }
                    .padding(.leading, 24)
                    .padding(.vertical, 4)
                } else {
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(visibleFiles) { file in
                            GitCommitFileRowView(
                                file: file,
                                theme: theme,
                                onSelectDiff: { onSelectFileDiff(file) },
                                onCompareWithWorking: { onCompareFileWithWorking(file) },
                                onOpenWorking: { onOpenWorkingFile(file) }
                            )
                        }
                    }
                    .padding(.leading, 14)
                    .padding(.bottom, 4)
                }
            }
        }
    }
}

private struct GitCommitFileRowView: View {
    let file: GitCommitFileChange
    let theme: StudioThemeColors
    let onSelectDiff: () -> Void
    let onCompareWithWorking: () -> Void
    let onOpenWorking: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: file.isBPMNFile
                  ? "rectangle.connected.to.line.below"
                  : (file.isPlantUMLFile ? "point.3.connected.trianglepath.dotted" : "doc.plaintext"))
                .font(.system(size: 10.5))
                .foregroundStyle(file.isBPMNFile ? theme.accentAmber : (file.isPlantUMLFile ? theme.accent : theme.tertiaryText))
                .frame(width: 12)

            VStack(alignment: .leading, spacing: 0.5) {
                Text(file.fileName)
                    .font(.system(size: 11.5))
                    .foregroundStyle(file.status == .deleted ? theme.secondaryText : theme.primaryText)
                    .strikethrough(file.status == .deleted)
                    .lineLimit(1)
                    .truncationMode(.middle)

                if !file.directoryPath.isEmpty {
                    Text(file.directoryPath)
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(theme.tertiaryText)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }

            Spacer(minLength: 4)

            Text(file.status.badgeLetter)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .foregroundStyle(gitStatusColor(file.status, theme: theme))
                .frame(width: 14, alignment: .trailing)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(isHovering ? Color.primary.opacity(0.06) : Color.clear)
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture { onSelectDiff() }
        .help(file.isDiagramFile ? "Click to view commit graph diff (Parent → Commit)" : "Click to open file")
        .contextMenu {
            if file.isDiagramFile {
                Button("Inspect Commit Diff (Parent → Commit)") { onSelectDiff() }
                if FileManager.default.fileExists(atPath: file.fullURL.path) {
                    Button("Compare Commit vs. Working File") { onCompareWithWorking() }
                }
            }
            if FileManager.default.fileExists(atPath: file.fullURL.path) {
                Button("Open Working File") { onOpenWorking() }
            }
        }
    }
}
