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
        isGitRepository && currentFileURL != nil && gitRelativePathForActiveFile != nil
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
    }

    public func showGitSidebarTab() {
        isSidebarVisible = true
        sidebarTab = .git
    }

    public func refreshGitStatus() {
        guard let workspaceURL = workspaceFolderURL else {
            clearGitState()
            return
        }

        let previousHeadHash = gitSnapshot.recentCommits.first?.hash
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
            self.isLoadingGit = false
            self.refreshActiveFileGitHistory()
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
        if !change.isDiagramFile {
            if FileManager.default.fileExists(atPath: change.fullURL.path) {
                openFile(at: change.fullURL)
                showTransientStatus("Opened \(change.fileName) (visual diff overlay supports PlantUML & BPMN)")
            } else {
                showTransientStatus("\(change.fileName) was deleted in the working tree", isWarning: true)
            }
            return
        }

        if change.effectiveStatus == .deleted || !FileManager.default.fileExists(atPath: change.fullURL.path) {
            let relLookup = change.originalRelativePath ?? change.relativePath
            Task { [weak self] in
                let headContent = await Task.detached(priority: .userInitiated) {
                    GitService.fileContentAtRevision(revision: "HEAD", relativePath: relLookup, repoRootURL: repoRoot)
                }.value
                guard let self else { return }
                let mode: DiagramDocumentMode = change.isBPMNFile ? .bpmn : .plantUML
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

        // Existing / modified / added / untracked diagram file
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
}
