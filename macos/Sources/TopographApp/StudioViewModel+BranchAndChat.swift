import AppKit
import Foundation
import TopographCore

public struct NewProjectLinkedRepoDraft: Identifiable, Sendable, Equatable {
    public let id: UUID
    public var alias: String
    public var path: String

    public init(id: UUID = UUID(), alias: String = "", path: String = "") {
        self.id = id
        self.alias = alias
        self.path = path
    }
}

extension StudioViewModel {
    // MARK: - New Git Project Creation & AI Onboarding

    public func openNewProjectSheet() {
        let existingParent = newProjectParentPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let parentURL = existingParent.isEmpty
            ? WorkspaceProjectBlueprint.defaultParentDirectoryURL()
            : URL(fileURLWithPath: existingParent, isDirectory: true)
        let defaults = WorkspaceProjectBlueprint.randomDefaults(parentDirectoryURL: parentURL)
        newProjectName = defaults.projectName
        newProjectFolderName = defaults.folderName
        newProjectParentPath = defaults.parentDirectoryURL.path
        newProjectIssuePrefix = defaults.issueIDPrefix
        newProjectBaseBranch = defaults.defaultBaseBranch
        newProjectGoal = ""
        newProjectModulesText = ""
        newProjectLinkedRepos = []
        newProjectEnableDesignCode = true
        newProjectIncludeStarterDiagram = true
        newProjectOpenAIChat = true
        newProjectErrorMessage = nil
        isCreatingProject = false
        isNewProjectSheetPresented = true
    }

    public func randomizeNewProjectDefaults() {
        let parentURL = newProjectParentPath.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? WorkspaceProjectBlueprint.defaultParentDirectoryURL()
            : URL(fileURLWithPath: newProjectParentPath, isDirectory: true)
        let defaults = WorkspaceProjectBlueprint.randomDefaults(parentDirectoryURL: parentURL)
        newProjectName = defaults.projectName
        newProjectFolderName = defaults.folderName
        newProjectIssuePrefix = defaults.issueIDPrefix
    }

    public func chooseNewProjectParentDirectory() {
        let panel = NSOpenPanel()
        panel.title = "Choose Parent Folder for New Git Project"
        panel.prompt = "Select"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        if !newProjectParentPath.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: newProjectParentPath, isDirectory: true)
        }
        if panel.runModal() == .OK, let url = panel.url {
            newProjectParentPath = url.standardizedFileURL.path
        }
    }

    public func addNewProjectLinkedRepo(alias: String = "", path: String = "") {
        newProjectLinkedRepos.append(NewProjectLinkedRepoDraft(alias: alias, path: path))
    }

    public func pickNewProjectLinkedRepoFolder(id: UUID) {
        let panel = NSOpenPanel()
        panel.title = "Select Linked Code Repository"
        panel.prompt = "Link"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url,
           let idx = newProjectLinkedRepos.firstIndex(where: { $0.id == id }) {
            let std = url.standardizedFileURL
            newProjectLinkedRepos[idx].path = std.path
            if newProjectLinkedRepos[idx].alias.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                newProjectLinkedRepos[idx].alias = WorkspaceProjectBlueprint.slugifyFolderName(std.lastPathComponent)
            }
        }
    }

    public func createGitProjectFromSheet() {
        let parentStr = newProjectParentPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let parentURL = parentStr.isEmpty
            ? WorkspaceProjectBlueprint.defaultParentDirectoryURL()
            : URL(fileURLWithPath: (parentStr as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
        let folderSlug = WorkspaceProjectBlueprint.slugifyFolderName(
            newProjectFolderName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? newProjectName
                : newProjectFolderName
        )
        let modules = WorkspaceProjectBlueprint.parseModulesList(newProjectModulesText)
        var linkedMap: [String: String] = [:]
        for item in newProjectLinkedRepos {
            let alias = item.alias.trimmingCharacters(in: .whitespacesAndNewlines)
            let path = item.path.trimmingCharacters(in: .whitespacesAndNewlines)
            if !alias.isEmpty && !path.isEmpty {
                linkedMap[alias] = path
            }
        }

        let options = WorkspaceProjectOptions(
            projectName: newProjectName,
            folderName: folderSlug,
            parentDirectoryURL: parentURL,
            issueIDPrefix: newProjectIssuePrefix,
            defaultBaseBranch: newProjectBaseBranch,
            projectGoal: newProjectGoal,
            initialModules: modules,
            linkedRepos: linkedMap,
            enableDesignCodeLint: newProjectEnableDesignCode,
            includeStarterDiagram: newProjectIncludeStarterDiagram
        )

        let openChat = newProjectOpenAIChat
        let goalCopy = newProjectGoal.trimmingCharacters(in: .whitespacesAndNewlines)
        newProjectErrorMessage = nil
        isCreatingProject = true

        Task { [weak self] in
            let outcome: Result<WorkspaceProjectCreationResult, Error> = await Task.detached(priority: .userInitiated) {
                do {
                    return .success(try WorkspaceProjectScaffolder.createProject(options))
                } catch {
                    return .failure(error)
                }
            }.value

            guard let self else { return }
            self.isCreatingProject = false
            switch outcome {
            case .success(let result):
                self.isNewProjectSheetPresented = false
                self.openFolder(at: result.projectURL, autoSelectFirstDiagramIfCleanUntitled: false)
                self.openFile(at: result.readmeURL, historyBehavior: .preserve, asPreview: false)
                if openChat {
                    self.isProjectOnboardingActive = true
                    self.isBranchChatVisible = true
                    if !goalCopy.isEmpty {
                        self.branchChatComposerText = "Set up this project based on this description:\n\(goalCopy)"
                    }
                    self.loadBranchChatsForCurrentBranch()
                }
                self.showTransientStatus("Created Git project \(result.projectURL.lastPathComponent)")
            case .failure(let err):
                self.newProjectErrorMessage = err.localizedDescription
            }
        }
    }

    public func activateProjectOnboardingInChat() {
        isBranchChatVisible = true
        isProjectOnboardingActive = true
        loadBranchChatsForCurrentBranch()
    }

    // MARK: - Branch Identity & Compare vs Base

    public var isOnBaseBranch: Bool {
        guard isGitRepository, !gitSnapshot.isDetachedHead else { return false }
        return gitSnapshot.branchName == gitSnapshot.baseBranchName
    }

    public var currentBranchDisplayTitle: String {
        guard isGitRepository else { return "" }
        if gitSnapshot.isDetachedHead {
            return "Detached @ \(gitSnapshot.branchName)"
        }
        return BranchNamingHelper.displayTitle(
            forBranchName: gitSnapshot.branchName,
            description: gitSnapshot.currentBranchDescription
        )
    }

    public var canCompareActiveFileWithBaseBranch: Bool {
        guard isGitRepository,
              !isOnBaseBranch,
              let fileURL = currentFileURL,
              documentMode.supportsCompareMode,
              let repoRoot = gitSnapshot.repoRootURL,
              GitService.relativePath(for: fileURL, repoRootURL: repoRoot) != nil else {
            return false
        }
        return true
    }

    public func compareActiveFileWithBaseBranch() {
        guard let repoRoot = gitSnapshot.repoRootURL,
              let fileURL = currentFileURL,
              let rel = GitService.relativePath(for: fileURL, repoRootURL: repoRoot) else {
            showTransientStatus("Open a file inside the Git repository first", isWarning: true)
            return
        }
        let base = gitSnapshot.baseBranchName
        let baseContent = GitService.fileContentAtRevision(revision: base, relativePath: rel, repoRootURL: repoRoot) ?? ""
        enterCompareMode(
            baseDescriptor: CompareSideDescriptor(
                kind: .gitRevision,
                label: "\(rel) (\(base))",
                fileURL: fileURL,
                canonicalPath: WorkspaceScanner.canonicalPath(for: fileURL)
            ),
            targetDescriptor: CompareSideDescriptor(
                kind: .activeDocument,
                label: "\(rel) (\(gitSnapshot.branchName))",
                fileURL: fileURL,
                canonicalPath: WorkspaceScanner.canonicalPath(for: fileURL)
            ),
            baseSource: baseContent,
            targetSource: sourceCode,
            baseFileURL: fileURL,
            targetFileURL: fileURL,
            documentMode: documentMode
        )
    }

    public func openBranchManager(focusCreate: Bool = false) {
        branchManagerErrorMessage = nil
        pendingMergeBranch = nil
        isBranchManagerPresented = true
        if isGitRepository {
            refreshGitStatus()
        }
    }

    public func createFeatureBranchFromManager() {
        guard let repoRoot = gitSnapshot.repoRootURL else { return }
        branchManagerErrorMessage = nil
        let issueID = newBranchIssueID
        let summary = newBranchSummary
        let base = gitSnapshot.baseBranchName
        let openChat = newBranchAutoOpenChat
        let agent = branchChatSelectedAgent
        isRunningGitAction = true

        Task { [weak self] in
            let outcome: Result<GitBranchInfo, Error> = await Task.detached(priority: .userInitiated) {
                do {
                    let info = try GitService.createFeatureBranch(
                        issueID: issueID,
                        summary: summary,
                        baseBranch: base,
                        checkout: true,
                        repoRootURL: repoRoot
                    )
                    return .success(info)
                } catch {
                    return .failure(error)
                }
            }.value

            guard let self else { return }
            self.isRunningGitAction = false
            switch outcome {
            case .success(let info):
                self.newBranchIssueID = ""
                self.newBranchSummary = ""
                self.isBranchManagerPresented = false
                self.refreshGitStatus()
                self.loadBranchChatsForCurrentBranch(defaultAgent: agent)
                if openChat {
                    self.isBranchChatVisible = true
                }
                self.showTransientStatus("Switched to \(info.displayTitle)")
            case .failure(let err):
                self.branchManagerErrorMessage = err.localizedDescription
            }
        }
    }

    public func mergeFeatureBranch(source: GitBranchInfo, squash: Bool, deleteSource: Bool) {
        guard let repoRoot = gitSnapshot.repoRootURL else { return }
        branchManagerErrorMessage = nil
        let target = gitSnapshot.baseBranchName
        isRunningGitAction = true
        Task { [weak self] in
            let res = await Task.detached(priority: .userInitiated) {
                GitService.mergeBranch(
                    sourceBranch: source.name,
                    into: target,
                    squash: squash,
                    deleteSource: deleteSource,
                    repoRootURL: repoRoot
                )
            }.value
            guard let self else { return }
            self.isRunningGitAction = false
            if res.succeeded {
                self.pendingMergeBranch = nil
                self.isBranchManagerPresented = false
                self.refreshGitStatus()
                self.reloadActiveFileFromDiskIfClean()
                self.loadBranchChatsForCurrentBranch()
                self.showTransientStatus("Merged \(source.displayTitle) into \(target)")
            } else {
                self.branchManagerErrorMessage = res.displayMessage
            }
        }
    }

    public func deleteFeatureBranch(_ branch: GitBranchInfo, force: Bool = false) {
        guard let repoRoot = gitSnapshot.repoRootURL else { return }
        branchManagerErrorMessage = nil
        Task { [weak self] in
            let res = await Task.detached(priority: .userInitiated) {
                GitService.deleteBranch(branch.name, force: force, repoRootURL: repoRoot)
            }.value
            guard let self else { return }
            if res.succeeded {
                self.refreshGitStatus()
                self.showTransientStatus("Deleted branch \(branch.displayTitle)")
            } else {
                self.branchManagerErrorMessage = res.displayMessage
            }
        }
    }

    public func openReviewCount(forRelativePath relPath: String) -> Int {
        guard let wsURL = workspaceFolderURL else { return 0 }
        return ReviewAnnotationStore(workspaceURL: wsURL)
            .threads(forFile: relPath, status: .open, includeGhosts: true)
            .count
    }

    public var totalOpenWorkspaceReviews: Int {
        guard let wsURL = workspaceFolderURL else { return 0 }
        return ReviewAnnotationStore(workspaceURL: wsURL)
            .threads(status: .open, includeGhosts: false)
            .count
    }

    // MARK: - Live Branch-Scoped AI Chat (1 Branch = 1 Primary Chat)

    public func toggleBranchChat() {
        isBranchChatVisible.toggle()
        if isBranchChatVisible {
            loadBranchChatsForCurrentBranch()
        }
    }

    public func loadBranchChatsForCurrentBranch(defaultAgent: AgentKind? = nil) {
        guard let repoRoot = gitSnapshot.repoRootURL ?? workspaceFolderURL else {
            branchChats = []
            activeBranchChat = nil
            branchChatMessages = []
            return
        }
        let branch = isGitRepository ? gitSnapshot.branchName : "workspace"
        let display = isGitRepository ? currentBranchDisplayTitle : repoRoot.lastPathComponent
        let preferredAgent = defaultAgent ?? branchChatSelectedAgent

        let repoPath = repoRoot.path
        Task { [weak self] in
            let loaded = await Task.detached(priority: .userInitiated) { () -> ([BranchChatThread], BranchChatThread, [BranchChatMessage]) in
                let store = AgentTraceStore()
                let primary = store.primaryOrCreateChat(
                    repoPath: repoPath,
                    branchName: branch,
                    defaultAgent: preferredAgent,
                    title: display
                )
                let all = store.chats(repoPath: repoPath, branchName: branch)
                let msgs = store.messages(forChatID: primary.chatID)
                return (all, primary, msgs)
            }.value
            guard let self else { return }
            self.branchChats = loaded.0
            self.activeBranchChat = loaded.1
            self.branchChatSelectedAgent = loaded.1.agent
            self.branchChatSelectedMode = loaded.1.mode
            self.branchChatMessages = loaded.2
        }
    }

    public func selectBranchChat(_ chat: BranchChatThread) {
        activeBranchChat = chat
        branchChatSelectedAgent = chat.agent
        branchChatSelectedMode = chat.mode
        let chatID = chat.chatID
        Task { [weak self] in
            let msgs = await Task.detached(priority: .userInitiated) {
                AgentTraceStore().messages(forChatID: chatID)
            }.value
            guard let self else { return }
            self.branchChatMessages = msgs
        }
    }

    public func createNewSecondaryBranchChat() {
        guard let repoRoot = gitSnapshot.repoRootURL ?? workspaceFolderURL else { return }
        let branch = isGitRepository ? gitSnapshot.branchName : "workspace"
        let count = branchChats.count + 1
        let agent = branchChatSelectedAgent
        let chat = AgentTraceStore().createSecondaryChat(
            repoPath: repoRoot.path,
            branchName: branch,
            agent: agent,
            title: "Chat #\(count)"
        )
        branchChats.append(chat)
        selectBranchChat(chat)
    }

    public func updateActiveChatAgent(_ agent: AgentKind) {
        branchChatSelectedAgent = agent
        guard var chat = activeBranchChat else { return }
        if chat.agent != agent {
            chat.agent = agent
            chat.externalSessionID = nil
            activeBranchChat = chat
            AgentTraceStore().updateChatMetadata(chatID: chat.chatID, agent: agent, mode: chat.mode, externalSessionID: "")
        }
    }

    public func updateActiveChatMode(_ mode: BranchChatMode) {
        branchChatSelectedMode = mode
        guard var chat = activeBranchChat else { return }
        chat.mode = mode
        activeBranchChat = chat
        AgentTraceStore().updateChatMetadata(chatID: chat.chatID, mode: mode)
    }

    public func cancelActiveBranchChatTurn() {
        branchChatEngine.cancelActiveRun()
        isBranchChatStreaming = false
    }

    public func sendBranchChatPrompt(_ rawPrompt: String, includeActiveFile: Bool? = nil) {
        let prompt = rawPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !prompt.isEmpty, !isBranchChatStreaming else { return }
        guard let wsURL = workspaceFolderURL ?? gitSnapshot.repoRootURL else {
            branchChatLastError = "Open a workspace folder before starting a branch chat."
            return
        }

        // Ensure we have an active chat thread for this branch
        let repoRoot = gitSnapshot.repoRootURL ?? wsURL
        let branch = isGitRepository ? gitSnapshot.branchName : "workspace"
        let display = isGitRepository ? currentBranchDisplayTitle : wsURL.lastPathComponent
        let store = AgentTraceStore()
        let chat: BranchChatThread
        if let existing = activeBranchChat, existing.branchName == branch {
            chat = existing
        } else {
            chat = store.primaryOrCreateChat(repoPath: repoRoot.path, branchName: branch, defaultAgent: branchChatSelectedAgent, title: display)
            activeBranchChat = chat
            branchChats = store.chats(repoPath: repoRoot.path, branchName: branch)
        }

        branchChatLastError = nil
        branchChatComposerText = ""

        let useActiveFile = includeActiveFile ?? branchChatIncludeActiveFile
        let activeRel: String?
        if useActiveFile, let fileURL = currentFileURL {
            activeRel = GitService.relativePath(for: fileURL, repoRootURL: repoRoot) ?? fileURL.lastPathComponent
        } else {
            activeRel = nil
        }

        let userMsg = BranchChatMessage(
            chatID: chat.chatID,
            role: "user",
            text: prompt,
            attachedContext: activeRel,
            status: "done"
        )
        let assistantMsgID = UUID().uuidString
        let assistantMsg = BranchChatMessage(
            messageID: assistantMsgID,
            chatID: chat.chatID,
            role: "assistant",
            text: "",
            status: "streaming"
        )

        branchChatMessages.append(userMsg)
        branchChatMessages.append(assistantMsg)
        store.upsertMessage(userMsg)
        store.upsertMessage(assistantMsg)
        isBranchChatStreaming = true

        // Build branch context preamble
        let changedFiles = isGitRepository && !isOnBaseBranch
            ? GitService.changedFilesAgainstBase(baseBranch: gitSnapshot.baseBranchName, repoRootURL: repoRoot).map(\.relativePath)
            : gitSnapshot.changes.map(\.relativePath)
        let openReviews = ReviewAnnotationStore(workspaceURL: wsURL)
            .threads(status: .open, includeGhosts: false)
            .map { "[\($0.id)] \($0.filePath) (\($0.targetAnchor)): \($0.messages.first?.body ?? "")" }
        let onboardingActive = isProjectOnboardingActive
        let preamble = BranchChatEngine.buildContextPreamble(
            branchName: branch,
            branchDisplayTitle: display,
            baseBranch: gitSnapshot.baseBranchName,
            changedFiles: changedFiles,
            activeFile: activeRel,
            linkedRepos: workspaceLintConfig.linkedRepos,
            openReviewSummary: openReviews,
            projectOnboardingMode: onboardingActive
        )
        if onboardingActive {
            isProjectOnboardingActive = false
        }
        let linkedPaths = LinkedRepoResolver.resolveRepos(workspaceURL: wsURL, config: workspaceLintConfig, inspectGit: false)
            .filter(\.exists)
            .map(\.resolvedPath)

        let engine = branchChatEngine
        let agent = branchChatSelectedAgent
        let mode = branchChatSelectedMode
        let extSession = (chat.externalSessionID?.isEmpty == false) ? chat.externalSessionID : nil
        let chatID = chat.chatID

        let onEvent: @Sendable (BranchChatStreamEvent) -> Void = { [weak self] event in
            Task { @MainActor in
                self?.handleBranchChatStreamEvent(event, chatID: chatID, messageID: assistantMsgID)
            }
        }

        Task {
            await engine.sendTurn(
                agent: agent,
                mode: mode,
                prompt: prompt,
                contextPreamble: preamble,
                externalSessionID: extSession,
                workspaceURL: wsURL,
                linkedRepoPaths: linkedPaths,
                onEvent: onEvent
            )
        }
    }

    private func handleBranchChatStreamEvent(_ event: BranchChatStreamEvent, chatID: String, messageID: String) {
        if let idx = branchChatMessages.firstIndex(where: { $0.messageID == messageID }) {
            switch event {
            case .sessionIdentified(let sid):
                if var chat = activeBranchChat, chat.chatID == chatID, chat.externalSessionID != sid {
                    chat.externalSessionID = sid
                    activeBranchChat = chat
                    AgentTraceStore().updateChatMetadata(chatID: chatID, externalSessionID: sid)
                }
            case .textDelta(let delta):
                branchChatMessages[idx].text += delta
            case .toolEvent(let te):
                branchChatMessages[idx].toolEvents.append(te)
            case .completed(let finalText, let durationMs, let errorMessage):
                if branchChatMessages[idx].text.isEmpty, let ft = finalText, !ft.isEmpty {
                    branchChatMessages[idx].text = ft
                }
                branchChatMessages[idx].durationMs = durationMs
                branchChatMessages[idx].status = (errorMessage == nil) ? "done" : "error"
                if let errorMessage {
                    branchChatLastError = errorMessage
                    if branchChatMessages[idx].text.isEmpty {
                        branchChatMessages[idx].text = errorMessage
                    }
                }
                isBranchChatStreaming = false
                AgentTraceStore().upsertMessage(branchChatMessages[idx])
                refreshGitStatus()
                refreshReviewThreads()
                reloadActiveFileFromDiskIfClean()
            }
            return
        }

        // User switched chat/branch while a turn was streaming — keep metadata & streaming flag consistent.
        switch event {
        case .sessionIdentified(let sid):
            AgentTraceStore().updateChatMetadata(chatID: chatID, externalSessionID: sid)
        case .completed(let finalText, let durationMs, let errorMessage):
            isBranchChatStreaming = false
            let store = AgentTraceStore()
            if var persisted = store.messages(forChatID: chatID).first(where: { $0.messageID == messageID }) {
                if persisted.text.isEmpty, let ft = finalText, !ft.isEmpty {
                    persisted.text = ft
                } else if persisted.text.isEmpty, let errorMessage {
                    persisted.text = errorMessage
                }
                persisted.durationMs = durationMs
                persisted.status = (errorMessage == nil) ? "done" : "error"
                store.upsertMessage(persisted)
            }
            if let errorMessage {
                branchChatLastError = errorMessage
            }
            refreshGitStatus()
            refreshReviewThreads()
            reloadActiveFileFromDiskIfClean()
        case .textDelta, .toolEvent:
            break
        }
    }

    public func askBranchChatAbout(prompt: String) {
        if !isBranchChatVisible {
            isBranchChatVisible = true
            loadBranchChatsForCurrentBranch()
        }
        Task { @MainActor [weak self] in
            // Allow chat thread load if freshly opened
            try? await Task.sleep(nanoseconds: 120_000_000)
            self?.sendBranchChatPrompt(prompt)
        }
    }

    public func resolveAllOpenReviewsInBranchChat() {
        let wsURL = workspaceFolderURL
        let openThreads = wsURL.map { ReviewAnnotationStore(workspaceURL: $0).threads(status: .open, includeGhosts: false) } ?? []
        guard !openThreads.isEmpty else {
            showTransientStatus("No open review comments to resolve", isWarning: true)
            return
        }
        var lines = ["Please address and resolve all \(openThreads.count) open review comment(s) on this branch:"]
        for t in openThreads {
            lines.append("- [\(t.id)] \(t.filePath) (\(t.targetKind.rawValue): \(t.targetAnchor)): \(t.messages.first?.body ?? "")")
        }
        lines.append("After updating the files, call `topograph_validate` and `topograph_review_resolve` for each addressed thread.")
        askBranchChatAbout(prompt: lines.joined(separator: "\n"))
    }

    public func askBranchChatAboutThread(_ thread: ReviewAnnotationThread) {
        let msg = thread.messages.first?.body ?? ""
        let prompt = "Regarding review thread [\(thread.id)] on `\(thread.filePath)` (\(thread.targetKind.rawValue): \(thread.targetAnchor)):\n\"\(msg)\"\n\nPlease address this and resolve the thread via `topograph_review_resolve` when done."
        askBranchChatAbout(prompt: prompt)
    }

    public func askBranchChatAboutElement(anchor: String) {
        let fileLabel = currentFileURL?.lastPathComponent ?? "active diagram"
        isBranchChatVisible = true
        branchChatComposerText = "About `\(anchor)` in `\(fileLabel)`: "
        if activeBranchChat == nil {
            loadBranchChatsForCurrentBranch()
        }
    }
}
