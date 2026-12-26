import AppKit
import Foundation
import TopographCore

extension StudioViewModel {
    public var isGitRepository: Bool {
        gitSnapshot.isGitRepo
    }

    public var gitRelativePathForActiveFile: String? {
        guard let root = gitSnapshot.repoRootURL, let fileURL = currentFileURL else { return nil }
        return GitService.relativePath(for: fileURL, repoRootURL: root)
    }

    public var canCompareActiveWithGitHead: Bool {
        hasActiveDocument
            && documentMode.supportsCompareMode
            && isGitRepository
            && currentFileURL != nil
            && gitRelativePathForActiveFile != nil
    }

    /// Merges git porcelain working-tree changes with unsaved in-memory edits on tracked workspace files
    /// so modified diagrams appear immediately before the user presses Save.
    public var effectiveGitChanges: [GitChangedFile] {
        guard gitSnapshot.isGitRepo, let repoRoot = gitSnapshot.repoRootURL else { return [] }
        var result = gitSnapshot.changes
        var existingCanonicals = Set(result.map(\.canonicalPath))

        for (canonical, buf) in unsavedBuffers where !existingCanonicals.contains(canonical) {
            guard let rel = GitService.relativePath(for: buf.url, repoRootURL: repoRoot) else { continue }
            let ext = buf.url.pathExtension.lowercased()
            let isPuml = WorkspaceScanner.plantUMLExtensions.contains(ext)
            let isBpmn = WorkspaceScanner.bpmnExtensions.contains(ext)
            result.append(GitChangedFile(
                relativePath: rel,
                originalRelativePath: nil,
                fullURL: buf.url,
                canonicalPath: canonical,
                stagedStatus: nil,
                unstagedStatus: .modified,
                effectiveStatus: .modified,
                isPlantUMLFile: isPuml,
                isBPMNFile: isBpmn
            ))
            existingCanonicals.insert(canonical)
        }

        return result.sorted { lhs, rhs in
            if lhs.isDiagramFile != rhs.isDiagramFile {
                return lhs.isDiagramFile && !rhs.isDiagramFile
            }
            return lhs.relativePath.localizedStandardCompare(rhs.relativePath) == .orderedAscending
        }
    }

    public var visibleGitChanges: [GitChangedFile] {
        let all = effectiveGitChanges
        return gitShowDiagramsOnly ? all.filter(\.isDiagramFile) : all
    }

    public var gitWorkingChangesCount: Int {
        effectiveGitChanges.count
    }

    public var stagedGitChanges: [GitChangedFile] {
        visibleGitChanges.filter { $0.stagedStatus != nil }
    }

    public var unstagedGitChanges: [GitChangedFile] {
        visibleGitChanges.filter { $0.unstagedStatus != nil }
    }

    public var canGitCommit: Bool {
        isGitRepository
            && !isRunningGitAction
            && !gitCommitMessage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (gitWorkingChangesCount > 0 || !stagedGitChanges.isEmpty)
    }

    public var canGitPush: Bool {
        isGitRepository
            && !isRunningGitAction
            && gitSnapshot.hasRemote
            && !gitSnapshot.isDetachedHead
    }

    public func fileLastCommit(forCanonicalPath canonicalPath: String) -> GitFileLastCommit? {
        gitSnapshot.fileLastCommitByCanonicalPath[canonicalPath]
    }

    public func gitStatus(forCanonicalPath canonicalPath: String) -> GitChangeStatus? {
        if let status = gitSnapshot.statusByCanonicalPath[canonicalPath] {
            return status
        }
        if gitSnapshot.isGitRepo,
           let buf = unsavedBuffers[canonicalPath],
           let root = gitSnapshot.repoRootURL,
           GitService.relativePath(for: buf.url, repoRootURL: root) != nil {
            return .modified
        }
        return nil
    }

    public func directoryHasGitChanges(_ node: FileTreeNode) -> Bool {
        guard gitSnapshot.isGitRepo else { return false }
        let changes = effectiveGitChanges
        guard !changes.isEmpty else { return false }
        let prefix = node.id.hasSuffix("/") ? node.id : node.id + "/"
        return changes.contains { $0.canonicalPath.hasPrefix(prefix) }
    }

    public func clearGitState() {
        gitRefreshTask?.cancel()
        gitFileHistoryTask?.cancel()
        gitSnapshot = .notAGitRepo
        isLoadingGit = false
        activeFileGitCommits = []
        isLoadingActiveFileCommits = false
        expandedGitCommitHashes.removeAll()
        gitCommitFilesCache.removeAll()
        loadingGitCommitHashes.removeAll()
        gitCommitMessage = ""
        isRunningGitAction = false
        gitActionStatusText = nil
        gitLastErrorMessage = nil
        if sidebarTab == .git {
            sidebarTab = .files
        }
    }

    public func toggleGitSidebarFromStatusBar() {
        if !isSidebarVisible {
            isSidebarVisible = true
            sidebarTab = .git
        } else if sidebarTab == .git {
            sidebarTab = .files
        } else {
            sidebarTab = .git
        }
        persistWindowLayoutPreferences()
    }

    public func showGitSidebarTab() {
        isSidebarVisible = true
        sidebarTab = .git
        persistWindowLayoutPreferences()
    }

    public func refreshGitStatus() {
        guard let workspaceURL = workspaceFolderURL else {
            clearGitState()
            return
        }

        let previousHeadHash = gitSnapshot.recentCommits.first?.hash
        let previousBranchName = gitSnapshot.branchName
        gitRefreshTask?.cancel()
        isLoadingGit = true

        gitRefreshTask = Task { [weak self] in
            let snapshot = await Task.detached(priority: .userInitiated) {
                GitService.inspectRepository(workspaceURL: workspaceURL, maxCommits: 50)
            }.value
            guard let self, !Task.isCancelled else { return }

            if previousHeadHash != snapshot.recentCommits.first?.hash {
                self.gitCommitFilesCache.removeAll()
            }
            self.gitSnapshot = snapshot
            if let root = snapshot.repoRootURL {
                self.lastKnownGitFingerprint = GitService.repoStateFingerprint(repoRootURL: root)
                let authorAndRebase = await Task.detached(priority: .utility) {
                    (
                        GitService.currentUserName(repoRootURL: root),
                        GitService.isRebaseInProgress(repoRootURL: root),
                        GitService.conflictedFiles(repoRootURL: root)
                    )
                }.value
                if !Task.isCancelled {
                    self.cachedGitAuthorName = authorAndRebase.0
                    self.isGitRebaseInProgress = authorAndRebase.1
                    self.rebaseConflictedFiles = authorAndRebase.2
                }
            } else {
                self.cachedGitAuthorName = nil
                self.isGitRebaseInProgress = false
                self.rebaseConflictedFiles = []
            }
            self.isLoadingGit = false
            self.refreshActiveFileGitHistory()
            if previousBranchName != snapshot.branchName {
                self.reloadPinnedItemsForCurrentBranch()
                if self.isBranchChatVisible {
                    self.loadBranchChatsForCurrentBranch()
                }
            }
        }
    }

    public func refreshActiveFileGitHistory() {
        gitFileHistoryTask?.cancel()
        guard gitSnapshot.isGitRepo,
              let repoRoot = gitSnapshot.repoRootURL,
              let fileURL = currentFileURL,
              GitService.relativePath(for: fileURL, repoRootURL: repoRoot) != nil else {
            activeFileGitCommits = []
            isLoadingActiveFileCommits = false
            return
        }

        isLoadingActiveFileCommits = true
        gitFileHistoryTask = Task { [weak self] in
            let commits = await Task.detached(priority: .userInitiated) {
                GitService.fileCommits(fileURL: fileURL, repoRootURL: repoRoot, maxCommits: 40)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.activeFileGitCommits = commits
            self.isLoadingActiveFileCommits = false
        }
    }

    public func toggleGitCommitExpanded(_ hash: String) {
        if expandedGitCommitHashes.contains(hash) {
            expandedGitCommitHashes.remove(hash)
            return
        }
        expandedGitCommitHashes.insert(hash)
        guard gitCommitFilesCache[hash] == nil,
              !loadingGitCommitHashes.contains(hash),
              let repoRoot = gitSnapshot.repoRootURL else {
            return
        }

        loadingGitCommitHashes.insert(hash)
        Task { [weak self] in
            let files = await Task.detached(priority: .userInitiated) {
                GitService.commitFiles(hash: hash, repoRootURL: repoRoot)
            }.value
            guard let self else { return }
            self.loadingGitCommitHashes.remove(hash)
            self.gitCommitFilesCache[hash] = files
        }
    }

    public func visibleFiles(forCommitHash hash: String) -> [GitCommitFileChange] {
        let all = gitCommitFilesCache[hash] ?? []
        return gitShowDiagramsOnly ? all.filter(\.isDiagramFile) : all
    }

    public func totalFilesCount(forCommitHash hash: String) -> Int {
        gitCommitFilesCache[hash]?.count ?? 0
    }

    // MARK: - Compare with Git Revisions

    public func compareActiveWithGitHead() {
        guard gitSnapshot.isGitRepo,
              let repoRoot = gitSnapshot.repoRootURL,
              let fileURL = currentFileURL,
              let relPath = GitService.relativePath(for: fileURL, repoRootURL: repoRoot) else {
            showTransientStatus("Open a Git-tracked diagram file to compare with HEAD", isWarning: true)
            return
        }

        let fileName = fileURL.lastPathComponent
        let targetDesc = activeSideDescriptor()
        let targetSrc = sourceCode
        let mode = documentMode

        Task { [weak self] in
            let headContent = await Task.detached(priority: .userInitiated) {
                GitService.fileContentAtRevision(revision: "HEAD", relativePath: relPath, repoRootURL: repoRoot)
            }.value
            guard let self else { return }

            let baseLabel = headContent == nil ? "\(fileName) (New — not in HEAD)" : "\(fileName) (HEAD)"
            self.enterCompareMode(
                baseDescriptor: CompareSideDescriptor(kind: .gitRevision, label: baseLabel, fileURL: fileURL, canonicalPath: self.activeCanonicalFilePath),
                targetDescriptor: targetDesc,
                baseSource: headContent ?? "",
                targetSource: targetSrc,
                baseFileURL: fileURL,
                targetFileURL: fileURL,
                documentMode: mode
            )
        }
    }

    public func compareFileWithGitHead(url: URL) {
        let standardized = url.standardizedFileURL
        guard gitSnapshot.isGitRepo, let repoRoot = gitSnapshot.repoRootURL else {
            showTransientStatus("Workspace is not a Git repository", isWarning: true)
            return
        }
        guard GitService.relativePath(for: standardized, repoRootURL: repoRoot) != nil else {
            showTransientStatus("File is outside the Git repository", isWarning: true)
            return
        }

        if FileManager.default.fileExists(atPath: standardized.path) {
            if WorkspaceScanner.canonicalPath(for: standardized) != activeCanonicalFilePath {
                openFile(at: standardized)
            }
            compareActiveWithGitHead()
            return
        }

        // File deleted on disk: compare HEAD -> empty
        guard let relPath = GitService.relativePath(for: standardized, repoRootURL: repoRoot) else { return }
        Task { [weak self] in
            let headContent = await Task.detached(priority: .userInitiated) {
                GitService.fileContentAtRevision(revision: "HEAD", relativePath: relPath, repoRootURL: repoRoot)
            }.value
            guard let self else { return }
            guard let headContent else {
                self.showTransientStatus("No HEAD version found for \(standardized.lastPathComponent)", isWarning: true)
                return
            }
            let mode = BPMNSupport.detectMode(for: standardized, content: headContent)
            self.enterCompareMode(
                baseDescriptor: CompareSideDescriptor(kind: .gitRevision, label: "\(standardized.lastPathComponent) (HEAD)"),
                targetDescriptor: CompareSideDescriptor(kind: .gitRevision, label: "\(standardized.lastPathComponent) (Deleted)"),
                baseSource: headContent,
                targetSource: "",
                baseFileURL: standardized,
                targetFileURL: standardized,
                documentMode: mode
            )
        }
    }

    public func compareWorkingChangeWithGitHead(_ change: GitChangedFile) {
        guard gitSnapshot.isGitRepo, let repoRoot = gitSnapshot.repoRootURL else { return }

        if change.effectiveStatus == .deleted || !FileManager.default.fileExists(atPath: change.fullURL.path) {
            let relLookup = change.originalRelativePath ?? change.relativePath
            let urlMode = BPMNSupport.detectMode(for: change.fullURL, content: "")
            guard change.isDiagramFile || urlMode.supportsCompareMode else {
                showTransientStatus("\(change.fileName) was deleted in the working tree", isWarning: true)
                return
            }
            Task { [weak self] in
                let headContent = await Task.detached(priority: .userInitiated) {
                    GitService.fileContentAtRevision(revision: "HEAD", relativePath: relLookup, repoRootURL: repoRoot)
                }.value
                guard let self else { return }
                let mode = change.isBPMNFile ? DiagramDocumentMode.bpmn : (change.isPlantUMLFile ? .plantUML : BPMNSupport.detectMode(for: change.fullURL, content: headContent ?? ""))
                guard mode.supportsCompareMode else {
                    self.showTransientStatus("\(change.fileName) was deleted in the working tree", isWarning: true)
                    return
                }
                self.enterCompareMode(
                    baseDescriptor: CompareSideDescriptor(kind: .gitRevision, label: "\(change.fileName) (HEAD)"),
                    targetDescriptor: CompareSideDescriptor(kind: .gitRevision, label: "\(change.fileName) (Deleted)"),
                    baseSource: headContent ?? "",
                    targetSource: "",
                    baseFileURL: change.fullURL,
                    targetFileURL: change.fullURL,
                    documentMode: mode
                )
            }
            return
        }

        // Existing / modified / added / untracked file
        let diskSample = (try? String(contentsOf: change.fullURL, encoding: .utf8)) ?? ""
        let detectedMode = BPMNSupport.detectMode(for: change.fullURL, content: diskSample)
        guard detectedMode.supportsCompareMode else {
            openFile(at: change.fullURL)
            showTransientStatus("Opened \(change.fileName) (Compare Mode supports PlantUML, BPMN, SQL/DBML, OpenAPI & JSON/YAML)")
            return
        }

        if change.canonicalPath != activeCanonicalFilePath {
            openFile(at: change.fullURL)
        }
        compareActiveWithGitHead()
    }

    public func compareActiveWithGitCommit(_ commit: GitCommitEntry) {
        guard gitSnapshot.isGitRepo,
              let repoRoot = gitSnapshot.repoRootURL,
              let fileURL = currentFileURL,
              let relPath = GitService.relativePath(for: fileURL, repoRootURL: repoRoot) else {
            return
        }

        let targetDesc = activeSideDescriptor()
        let targetSrc = sourceCode
        let mode = documentMode
        let fileName = fileURL.lastPathComponent

        Task { [weak self] in
            let commitContent = await Task.detached(priority: .userInitiated) {
                GitService.fileContentAtRevision(revision: commit.hash, relativePath: relPath, repoRootURL: repoRoot)
            }.value
            guard let self else { return }
            guard let commitContent else {
                self.showTransientStatus("\(fileName) did not exist at \(commit.shortHash) (try inspecting commit diff)", isWarning: true)
                return
            }

            self.enterCompareMode(
                baseDescriptor: CompareSideDescriptor(kind: .gitRevision, label: "\(fileName) @ \(commit.shortHash)"),
                targetDescriptor: targetDesc,
                baseSource: commitContent,
                targetSource: targetSrc,
                baseFileURL: fileURL,
                targetFileURL: fileURL,
                documentMode: mode
            )
        }
    }

    public func compareActiveFileCommitDiff(_ commit: GitCommitEntry) {
        guard gitSnapshot.isGitRepo,
              let repoRoot = gitSnapshot.repoRootURL,
              let fileURL = currentFileURL,
              let relPath = GitService.relativePath(for: fileURL, repoRootURL: repoRoot) else {
            return
        }
        let change = GitCommitFileChange(
            status: .modified,
            relativePath: relPath,
            originalRelativePath: nil,
            fullURL: fileURL,
            isPlantUMLFile: documentMode == .plantUML,
            isBPMNFile: documentMode == .bpmn
        )
        compareCommitFileDiff(commit: commit, file: change)
    }

    public func compareCommitFileDiff(commit: GitCommitEntry, file: GitCommitFileChange) {
        guard gitSnapshot.isGitRepo, let repoRoot = gitSnapshot.repoRootURL else { return }
        if !file.isDiagramFile {
            if FileManager.default.fileExists(atPath: file.fullURL.path) {
                openFile(at: file.fullURL)
                showTransientStatus("Opened \(file.fileName) (visual diff overlay supports PlantUML & BPMN)")
            }
            return
        }

        let mode: DiagramDocumentMode = file.isBPMNFile ? .bpmn : .plantUML
        let fileName = file.fileName

        Task { [weak self] in
            let payload: (parentShort: String?, baseSrc: String, targetSrc: String) = await Task.detached(priority: .userInitiated) {
                let parentHash = GitService.parentRevision(for: commit.hash, repoRootURL: repoRoot)
                let basePath = file.originalRelativePath ?? file.relativePath
                let baseSrc: String
                if file.status == .added || parentHash == nil {
                    baseSrc = ""
                } else {
                    baseSrc = GitService.fileContentAtRevision(revision: parentHash!, relativePath: basePath, repoRootURL: repoRoot) ?? ""
                }
                let targetSrc: String
                if file.status == .deleted {
                    targetSrc = ""
                } else {
                    targetSrc = GitService.fileContentAtRevision(revision: commit.hash, relativePath: file.relativePath, repoRootURL: repoRoot) ?? ""
                }
                let pShort = parentHash.map { String($0.prefix(7)) }
                return (pShort, baseSrc, targetSrc)
            }.value

            guard let self else { return }
            if payload.baseSrc.isEmpty && payload.targetSrc.isEmpty {
                self.showTransientStatus("Could not read diagram snapshots for \(commit.shortHash)", isWarning: true)
                return
            }

            let baseLabel = payload.parentShort.map { "\(fileName) @ \($0)" } ?? "\(fileName) (Empty)"
            let targetLabel = file.status == .deleted ? "\(fileName) (Deleted @ \(commit.shortHash))" : "\(fileName) @ \(commit.shortHash)"

            self.enterCompareMode(
                baseDescriptor: CompareSideDescriptor(kind: .gitRevision, label: baseLabel),
                targetDescriptor: CompareSideDescriptor(kind: .gitRevision, label: targetLabel),
                baseSource: payload.baseSrc,
                targetSource: payload.targetSrc,
                baseFileURL: file.fullURL,
                targetFileURL: file.fullURL,
                documentMode: mode
            )
        }
    }

    public func compareCommitFileWithWorking(commit: GitCommitEntry, file: GitCommitFileChange) {
        guard gitSnapshot.isGitRepo, let repoRoot = gitSnapshot.repoRootURL, file.isDiagramFile else { return }
        let fileName = file.fileName
        let mode: DiagramDocumentMode = file.isBPMNFile ? .bpmn : .plantUML
        let canonical = WorkspaceScanner.canonicalPath(for: file.fullURL)

        let workingContent: String?
        if canonical == activeCanonicalFilePath {
            workingContent = sourceCode
        } else if let buf = unsavedBuffers[canonical] {
            workingContent = buf.content
        } else {
            workingContent = try? String(contentsOf: file.fullURL, encoding: .utf8)
        }

        Task { [weak self] in
            let commitContent = await Task.detached(priority: .userInitiated) {
                GitService.fileContentAtRevision(revision: commit.hash, relativePath: file.relativePath, repoRootURL: repoRoot)
            }.value
            guard let self else { return }

            self.enterCompareMode(
                baseDescriptor: CompareSideDescriptor(kind: .gitRevision, label: "\(fileName) @ \(commit.shortHash)"),
                targetDescriptor: CompareSideDescriptor(kind: .file, label: "\(fileName) (Working)", fileURL: file.fullURL, canonicalPath: canonical),
                baseSource: commitContent ?? "",
                targetSource: workingContent ?? "",
                baseFileURL: file.fullURL,
                targetFileURL: file.fullURL,
                documentMode: mode
            )
        }
    }

    // MARK: - Git Write, Branch & Remote Actions

    public func dismissGitError() {
        gitLastErrorMessage = nil
    }

    public func gitStageFile(_ change: GitChangedFile) {
        guard gitSnapshot.isGitRepo, let repoRoot = gitSnapshot.repoRootURL, !isRunningGitAction else { return }
        guard saveDirtyBufferIfNeeded(for: change) else { return }
        let relPath = change.relativePath
        performGitAction(
            statusText: "Staging \(change.fileName)…",
            successStatus: "Staged \(change.fileName)",
            reloadWorkspaceAndBuffer: false
        ) {
            GitService.stageFiles([relPath], repoRootURL: repoRoot)
        }
    }

    public func gitUnstageFile(_ change: GitChangedFile) {
        guard gitSnapshot.isGitRepo, let repoRoot = gitSnapshot.repoRootURL, !isRunningGitAction else { return }
        let relPath = change.relativePath
        performGitAction(
            statusText: "Unstaging \(change.fileName)…",
            successStatus: "Unstaged \(change.fileName)",
            reloadWorkspaceAndBuffer: false
        ) {
            GitService.unstageFiles([relPath], repoRootURL: repoRoot)
        }
    }

    public func gitStageAll() {
        guard gitSnapshot.isGitRepo, let repoRoot = gitSnapshot.repoRootURL, !isRunningGitAction else { return }
        if hasAnyUnsavedChanges {
            guard saveAllDocuments() else { return }
        }
        performGitAction(
            statusText: "Staging all changes…",
            successStatus: "Staged all changes",
            reloadWorkspaceAndBuffer: false
        ) {
            GitService.stageAll(repoRootURL: repoRoot)
        }
    }

    public func gitUnstageAll() {
        guard gitSnapshot.isGitRepo, let repoRoot = gitSnapshot.repoRootURL, !isRunningGitAction else { return }
        performGitAction(
            statusText: "Unstaging all changes…",
            successStatus: "Unstaged all changes",
            reloadWorkspaceAndBuffer: false
        ) {
            GitService.unstageAll(repoRootURL: repoRoot)
        }
    }

    public func gitDiscardFile(_ change: GitChangedFile) {
        guard gitSnapshot.isGitRepo, let repoRoot = gitSnapshot.repoRootURL, !isRunningGitAction else { return }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = change.effectiveStatus == .untracked && !change.isStaged
            ? "Delete untracked file “\(change.fileName)”?"
            : "Discard changes in “\(change.fileName)”?"
        alert.informativeText = change.effectiveStatus == .untracked && !change.isStaged
            ? "This untracked file will be permanently removed from disk."
            : "All uncommitted changes to \(change.relativePath) will be lost."
        alert.addButton(withTitle: "Discard")
        alert.addButton(withTitle: "Cancel")

        guard alert.runModal() == .alertFirstButtonReturn else { return }

        clearUnsavedBuffer(forCanonicalPath: change.canonicalPath)

        performGitAction(
            statusText: "Discarding \(change.fileName)…",
            successStatus: "Discarded \(change.fileName)",
            reloadWorkspaceAndBuffer: true
        ) {
            GitService.discardFileChanges(change, repoRootURL: repoRoot)
        }
    }

    public func gitCommit(andPush: Bool = false) {
        let trimmed = gitCommitMessage.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            gitLastErrorMessage = "Enter a commit message before committing."
            showTransientStatus("Enter a commit message", isWarning: true)
            return
        }
        guard gitSnapshot.isGitRepo, let repoRoot = gitSnapshot.repoRootURL, !isRunningGitAction else { return }

        if hasAnyUnsavedChanges {
            guard saveAllDocuments() else { return }
        }

        performGitAction(
            statusText: andPush ? "Committing & pushing…" : "Committing changes…",
            successStatus: andPush ? "Committed changes" : "Committed: \(trimmed)",
            reloadWorkspaceAndBuffer: false,
            operation: {
                GitService.commit(message: trimmed, stageAllIfNoneStaged: true, repoRootURL: repoRoot)
            },
            onSuccess: { [weak self] _ in
                guard let self else { return }
                self.gitCommitMessage = ""
                if andPush {
                    self.gitPush()
                }
            }
        )
    }

    public func gitPush() {
        guard gitSnapshot.isGitRepo, let repoRoot = gitSnapshot.repoRootURL, !isRunningGitAction else { return }
        let branch = gitSnapshot.isDetachedHead ? nil : gitSnapshot.branchName
        performGitAction(
            statusText: "Pushing to remote…",
            successStatus: "Pushed to remote",
            reloadWorkspaceAndBuffer: false
        ) {
            GitService.push(repoRootURL: repoRoot, branchName: branch, setUpstreamIfNeeded: true)
        }
    }

    public func gitPull() {
        guard gitSnapshot.isGitRepo, let repoRoot = gitSnapshot.repoRootURL, !isRunningGitAction else { return }
        if hasAnyUnsavedChanges {
            guard confirmDiscardIfDirty() else { return }
        }
        performGitAction(
            statusText: "Pulling from remote…",
            successStatus: "Pulled latest changes",
            reloadWorkspaceAndBuffer: true
        ) {
            GitService.pull(repoRootURL: repoRoot)
        }
    }

    public func gitFetch() {
        guard gitSnapshot.isGitRepo, let repoRoot = gitSnapshot.repoRootURL, !isRunningGitAction else { return }
        performGitAction(
            statusText: "Fetching from remote…",
            successStatus: "Fetched remote updates",
            reloadWorkspaceAndBuffer: false
        ) {
            GitService.fetch(repoRootURL: repoRoot)
        }
    }

    public func gitSwitchBranch(_ branchName: String) {
        if isBranchChatStreaming {
            showTransientStatus("Stop the active Branch Chat turn before switching branches", isWarning: true)
            return
        }
        guard branchName != gitSnapshot.branchName,
              gitSnapshot.isGitRepo,
              let repoRoot = gitSnapshot.repoRootURL,
              !isRunningGitAction else { return }
        if hasAnyUnsavedChanges {
            guard confirmDiscardIfDirty() else { return }
        }
        performGitAction(
            statusText: "Switching to \(branchName)…",
            successStatus: "Switched to branch \(branchName)",
            reloadWorkspaceAndBuffer: true
        ) {
            GitService.checkoutBranch(branchName, createNew: false, repoRootURL: repoRoot)
        }
    }

    public func promptGitNewBranch() {
        guard gitSnapshot.isGitRepo, let repoRoot = gitSnapshot.repoRootURL, !isRunningGitAction else { return }
        if hasAnyUnsavedChanges {
            guard confirmDiscardIfDirty() else { return }
        }

        let alert = NSAlert()
        alert.messageText = "Create New Git Branch"
        alert.informativeText = "Enter a name for the new branch checked out from \(gitSnapshot.branchName)."
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        input.placeholderString = "feature/my-changes"
        alert.accessoryView = input
        alert.addButton(withTitle: "Create & Switch")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = input

        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let branchName = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !branchName.isEmpty else {
            showTransientStatus("Branch name cannot be empty", isWarning: true)
            return
        }

        performGitAction(
            statusText: "Creating branch \(branchName)…",
            successStatus: "Switched to new branch \(branchName)",
            reloadWorkspaceAndBuffer: true
        ) {
            GitService.checkoutBranch(branchName, createNew: true, repoRootURL: repoRoot)
        }
    }

    private func performGitAction(
        statusText: String,
        successStatus: String,
        reloadWorkspaceAndBuffer: Bool,
        operation: @escaping @Sendable () -> GitCommandResult,
        onSuccess: ((GitCommandResult) -> Void)? = nil
    ) {
        gitLastErrorMessage = nil
        gitActionStatusText = statusText
        isRunningGitAction = true

        Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                operation()
            }.value
            guard let self else { return }
            self.isRunningGitAction = false
            self.gitActionStatusText = nil

            if result.succeeded {
                self.showTransientStatus(successStatus)
                if reloadWorkspaceAndBuffer {
                    self.refreshWorkspaceTree(silent: true)
                    self.reloadActiveFileFromDiskIfClean()
                }
                self.refreshGitStatus()
                onSuccess?(result)
            } else {
                let errText = result.displayMessage
                self.gitLastErrorMessage = errText
                self.showTransientStatus("Git command failed", isWarning: true)
                self.refreshGitStatus()
            }
        }
    }

    private func saveDirtyBufferIfNeeded(for change: GitChangedFile) -> Bool {
        if change.canonicalPath == activeCanonicalFilePath {
            if isDirty {
                return saveDocument()
            }
            return true
        }
        if unsavedBuffers[change.canonicalPath] != nil {
            return saveBuffer(forCanonicalPath: change.canonicalPath)
        }
        return true
    }

    func reloadActiveFileFromDiskIfClean() {
        refreshSecondarySplitFromDiskIfChanged()
        guard let url = currentFileURL else { return }
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        handleExternalFileChange(url: url, quietIfUnchanged: true)
    }

    // MARK: - Explorer Context Actions: Restore to Base Branch / Discard to HEAD

    public func canRestoreFileToBaseBranch(url: URL) -> Bool {
        guard isGitRepository, !isOnBaseBranch else { return false }
        let canon = WorkspaceScanner.canonicalPath(for: url)
        return gitSnapshot.changedFilesVsBaseCanonicalPaths.contains(canon)
            || unsavedBuffers[canon] != nil
            || gitSnapshot.changes.contains(where: { $0.canonicalPath == canon })
    }

    public func canDiscardFileChangesToHead(url: URL) -> Bool {
        guard isGitRepository else { return false }
        let canon = WorkspaceScanner.canonicalPath(for: url)
        return gitSnapshot.changes.contains(where: { $0.canonicalPath == canon }) || unsavedBuffers[canon] != nil
    }

    public func confirmAndRestoreFileToBaseBranch(url: URL) {
        guard isGitRepository,
              let repoRoot = gitSnapshot.repoRootURL,
              let relPath = GitService.relativePath(for: url, repoRootURL: repoRoot) else {
            return
        }
        let baseBranch = gitSnapshot.baseBranchName
        let canon = WorkspaceScanner.canonicalPath(for: url)

        Task { [weak self] in
            let existsOnBase = await Task.detached(priority: .userInitiated) {
                GitService.fileExists(atRef: baseBranch, relativePath: relPath, repoRootURL: repoRoot)
            }.value
            guard let self else { return }

            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = existsOnBase
                ? "Restore \"\(url.lastPathComponent)\" to \(baseBranch)?"
                : "Remove \"\(url.lastPathComponent)\" (not on \(baseBranch))?"
            alert.informativeText = existsOnBase
                ? "All branch and uncommitted changes to this file will be replaced with the version from \(baseBranch)."
                : "This file does not exist on \(baseBranch). Restoring to \(baseBranch) will remove it from your working tree."
            alert.addButton(withTitle: existsOnBase ? "Restore to \(baseBranch)" : "Remove File")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }

            let res = await Task.detached(priority: .userInitiated) {
                GitService.restoreFileToBranch(relativePath: relPath, baseBranch: baseBranch, repoRootURL: repoRoot)
            }.value
            if res.succeeded {
                self.clearUnsavedBuffer(forCanonicalPath: canon)
                self.refreshAfterFileRestore(restoredURL: url, canonicalPath: canon, status: existsOnBase ? "Restored \(url.lastPathComponent) to \(baseBranch)" : "Removed \(url.lastPathComponent) (not on \(baseBranch))")
            } else {
                self.presentErrorAlert(title: "Could Not Restore File", message: res.displayMessage)
            }
        }
    }

    public func confirmAndDiscardFileToHead(url: URL) {
        guard isGitRepository,
              let repoRoot = gitSnapshot.repoRootURL,
              let relPath = GitService.relativePath(for: url, repoRootURL: repoRoot) else {
            return
        }
        let canon = WorkspaceScanner.canonicalPath(for: url)

        Task { [weak self] in
            let existsOnHead = await Task.detached(priority: .userInitiated) {
                GitService.fileExists(atRef: "HEAD", relativePath: relPath, repoRootURL: repoRoot)
            }.value
            guard let self else { return }

            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = existsOnHead
                ? "Discard uncommitted changes to \"\(url.lastPathComponent)\"?"
                : "Remove untracked file \"\(url.lastPathComponent)\"?"
            alert.informativeText = existsOnHead
                ? "Your working tree and unsaved edits for this file will revert to HEAD."
                : "This untracked file will be permanently removed from disk."
            alert.addButton(withTitle: existsOnHead ? "Discard Changes" : "Remove File")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }

            let res = await Task.detached(priority: .userInitiated) {
                GitService.restoreFileToHead(relativePath: relPath, repoRootURL: repoRoot)
            }.value
            if res.succeeded {
                self.clearUnsavedBuffer(forCanonicalPath: canon)
                self.refreshAfterFileRestore(restoredURL: url, canonicalPath: canon, status: existsOnHead ? "Discarded changes to \(url.lastPathComponent)" : "Removed untracked \(url.lastPathComponent)")
            } else {
                self.presentErrorAlert(title: "Could Not Discard Changes", message: res.displayMessage)
            }
        }
    }

    private func refreshAfterFileRestore(restoredURL: URL, canonicalPath: String, status: String) {
        let stillExists = FileManager.default.fileExists(atPath: restoredURL.path)
        if activeCanonicalFilePath == canonicalPath {
            if stillExists, let diskText = try? String(contentsOf: restoredURL, encoding: .utf8) {
                hasExternalDiskConflict = false
                fileWatcher.acknowledgeActiveFileOnDisk(restoredURL)
                let mode = BPMNSupport.detectMode(for: restoredURL, content: diskText)
                loadFreshContent(diskText, url: restoredURL, savedBaseline: diskText, dirty: false, preferredMode: mode)
            } else {
                finishClosingDeletedFile(canonicalPath: canonicalPath)
            }
        }
        if let secURL = secondarySplitFileURL, WorkspaceScanner.canonicalPath(for: secURL) == canonicalPath {
            if stillExists {
                refreshSecondarySplitFromDiskIfChanged()
            } else {
                closeSecondarySplit()
            }
        }
        refreshWorkspaceTree(silent: true, runLint: false)
        refreshGitStatus()
        showTransientStatus(status)
    }
}
