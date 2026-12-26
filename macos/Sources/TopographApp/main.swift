import AppKit
import Combine
import TopographCore
import SwiftUI
import UniformTypeIdentifiers
import WebKit

@MainActor
final class StudioWindowSession {
    let id = UUID()
    let viewModel: StudioViewModel
    let window: NSWindow
    var cancellables: Set<AnyCancellable> = []

    init(viewModel: StudioViewModel, window: NSWindow) {
        self.viewModel = viewModel
        self.window = window
    }
}

@MainActor
final class TopographAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation, NSMenuDelegate {
    private let sharedRenderService = PlantUMLRenderService()
    private var sessions: [StudioWindowSession] = []
    private var fallbackViewModel: StudioViewModel?
    private var manualWindowController: ManualWindowController?
    private var mediaWindowController: MarkdownMediaWindowController?
    private var pendingOpenURLs: [URL] = []
    private let templatesSubmenu = NSMenu(title: "New From Template")
    private let recentWorkspacesSubmenu = NSMenu(title: "Open Recent Workspace")
    private var isSelfTest = false
    private var agentEventObserver: NSObjectProtocol?

    private var activeSession: StudioWindowSession? {
        if let key = NSApp.keyWindow, let match = sessions.first(where: { $0.window === key }) {
            return match
        }
        if let main = NSApp.mainWindow, let match = sessions.first(where: { $0.window === main }) {
            return match
        }
        return sessions.first
    }

    private var viewModel: StudioViewModel {
        if let session = activeSession {
            return session.viewModel
        }
        if let fallback = fallbackViewModel {
            return fallback
        }
        let vm = StudioViewModel(renderService: sharedRenderService, shouldRestoreWorkspaceOnLaunch: false)
        fallbackViewModel = vm
        return vm
    }

    private var mainWindow: NSWindow? {
        activeSession?.window
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        isSelfTest = CommandLine.arguments.contains("--self-test-ui")
        NSApp.setActivationPolicy(.regular)
        installMainMenu()

        openNewWindow(
            initialFolderURL: nil,
            restoreLastWorkspace: !isSelfTest,
            useAutosaveFrame: !isSelfTest
        )

        NSApp.activate(ignoringOtherApps: true)

        if let firstURL = pendingOpenURLs.first {
            pendingOpenURLs.removeAll()
            handleExternalOpenURL(firstURL)
        }

        if !isSelfTest {
            Task.detached(priority: .utility) {
                PlantUMLRenderService.reapOrphanedPicoWebProcesses()
            }
            agentEventObserver = DistributedNotificationCenter.default().addObserver(
                forName: TopographAppBridge.notificationName,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                guard let event = TopographAppBridge.decode(from: notification) else { return }
                Task { @MainActor [weak self] in
                    self?.handleAgentEventNotification(event)
                }
            }
        }

        if isSelfTest {
            Task { @MainActor in
                await runUISelfTest()
            }
        }
    }

    @discardableResult
    func openNewWindow(
        initialFolderURL: URL? = nil,
        restoreLastWorkspace: Bool = false,
        useAutosaveFrame: Bool = false
    ) -> StudioWindowSession {
        let vm = StudioViewModel(
            renderService: sharedRenderService,
            shouldRestoreWorkspaceOnLaunch: restoreLastWorkspace && initialFolderURL == nil
        )
        let contentView = StudioMainWindowView(viewModel: vm)
        let hostingController = NSHostingController(rootView: contentView)

        let window = NSWindow(contentViewController: hostingController)
        window.title = vm.windowTitle
        window.subtitle = vm.windowSubtitle
        window.setContentSize(NSSize(width: 1440, height: 880))
        window.minSize = NSSize(width: 1140, height: 680)
        window.isReleasedWhenClosed = false

        if useAutosaveFrame && sessions.isEmpty {
            if !window.setFrameUsingName("Topograph.MainWindowFrame") {
                window.center()
            }
            window.setFrameAutosaveName("Topograph.MainWindowFrame")
        } else if let anchor = activeSession?.window {
            var frame = anchor.frame
            frame.origin.x += 28
            frame.origin.y -= 28
            window.setFrame(frame, display: true)
        } else {
            window.center()
        }

        window.delegate = self
        applyWindowTheme(vm.appearanceTheme, to: window)

        let session = StudioWindowSession(viewModel: vm, window: window)
        sessions.append(session)
        observeWindowMetadata(for: session)

        vm.onRequestNewWindow = { [weak self] in
            self?.openNewWindow(initialFolderURL: nil, restoreLastWorkspace: false, useAutosaveFrame: false)
        }
        vm.onRequestOpenFolderInNewWindow = { [weak self] folderURL in
            self?.openFolderInNewWindow(folderURL)
        }
        vm.onRequestOpenFileInNewWindow = { [weak self, weak vm] fileURL in
            self?.openFileInNewWindow(fileURL, workspaceURL: vm?.workspaceFolderURL)
        }
        vm.onRequestOpenManual = { [weak self] chapterID in
            self?.openManualWindow(chapterID: chapterID)
        }
        vm.onRequestOpenMediaLightbox = { [weak self] item in
            self?.openMediaLightboxWindow(item, gallery: [], startIndex: 0)
        }
        vm.onRequestOpenMediaGallery = { [weak self] item, gallery, index in
            self?.openMediaLightboxWindow(item, gallery: gallery, startIndex: index)
        }
        vm.startAgentFileWatcher()

        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        if let folder = initialFolderURL {
            vm.openFolder(at: folder, autoSelectFirstDiagramIfCleanUntitled: false)
        }
        return session
    }

    private func openFolderInNewWindow(_ folderURL: URL? = nil) {
        if let folderURL {
            openNewWindow(initialFolderURL: folderURL, restoreLastWorkspace: false, useAutosaveFrame: false)
            return
        }
        let panel = NSOpenPanel()
        panel.title = "Open Workspace Folder in New Window"
        panel.prompt = "Open Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = activeSession?.viewModel.workspaceFolderURL
        if panel.runModal() == .OK, let url = panel.url {
            openNewWindow(initialFolderURL: url, restoreLastWorkspace: false, useAutosaveFrame: false)
        }
    }

    private func openFileInNewWindow(_ fileURL: URL, workspaceURL: URL?) {
        let session = openNewWindow(initialFolderURL: workspaceURL, restoreLastWorkspace: false, useAutosaveFrame: false)
        session.viewModel.openFile(at: fileURL, historyBehavior: .preserve, asPreview: false)
    }

    private func openManualWindow(chapterID: String? = nil) {
        if manualWindowController == nil {
            manualWindowController = ManualWindowController(
                renderService: sharedRenderService,
                appearanceTheme: viewModel.appearanceTheme,
                onOpenMediaLightbox: { [weak self] item in
                    self?.openMediaLightboxWindow(item, gallery: [], startIndex: 0)
                }
            )
        }
        manualWindowController?.show(chapterID: chapterID, appearanceTheme: viewModel.appearanceTheme)
    }

    private func openMediaLightboxWindow(_ item: MarkdownMediaItem, gallery: [MarkdownMediaItem] = [], startIndex: Int = 0) {
        if mediaWindowController == nil {
            mediaWindowController = MarkdownMediaWindowController(
                renderService: sharedRenderService,
                appearanceTheme: viewModel.appearanceTheme
            )
        }
        mediaWindowController?.show(item: item, gallery: gallery, startIndex: startIndex, appearanceTheme: viewModel.appearanceTheme)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        if sessions.isEmpty {
            pendingOpenURLs.append(url)
            return
        }
        handleExternalOpenURL(url)
    }

    private func handleExternalOpenURL(_ url: URL) {
        if let deepLink = TopographDeepLink.parse(url) {
            if sessions.isEmpty {
                let session = openNewWindow(initialFolderURL: nil, restoreLastWorkspace: false, useAutosaveFrame: false)
                session.viewModel.handleDeepLink(deepLink)
            } else {
                activeSession?.viewModel.handleDeepLink(deepLink)
            }
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let isDir = ((try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true) || url.hasDirectoryPath
        if isDir {
            if let active = activeSession,
               let currentWS = active.viewModel.workspaceFolderURL,
               WorkspaceScanner.canonicalPath(for: currentWS) != WorkspaceScanner.canonicalPath(for: url) {
                openNewWindow(initialFolderURL: url, restoreLastWorkspace: false, useAutosaveFrame: false)
            } else if let active = activeSession {
                active.viewModel.openFolder(at: url)
            } else {
                openNewWindow(initialFolderURL: url, restoreLastWorkspace: false, useAutosaveFrame: false)
            }
        } else if let active = activeSession, active.viewModel.confirmDiscardIfDirty() {
            active.viewModel.openFile(at: url)
        } else if activeSession == nil {
            let session = openNewWindow(initialFolderURL: nil, restoreLastWorkspace: false, useAutosaveFrame: false)
            session.viewModel.openFile(at: url)
        }
    }

    private func handleAgentEventNotification(_ event: TopographAgentEvent) {
        if let ws = event.workspacePath {
            let wsCanon = WorkspaceScanner.canonicalPath(for: URL(fileURLWithPath: ws))
            if let match = sessions.first(where: { session in
                guard let sWS = session.viewModel.workspaceFolderURL else { return false }
                return WorkspaceScanner.canonicalPath(for: sWS) == wsCanon
            }) {
                match.viewModel.handleAgentEvent(event)
                if event.action == "open" || event.action == "session" {
                    match.window.makeKeyAndOrderFront(nil)
                    NSApp.activate(ignoringOtherApps: true)
                }
                return
            }
        }
        activeSession?.viewModel.handleAgentEvent(event)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            openNewWindow(initialFolderURL: nil, restoreLastWorkspace: true, useAutosaveFrame: true)
            return true
        }
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        for session in sessions {
            if !session.viewModel.confirmDiscardIfDirty() {
                return .terminateCancel
            }
        }
        for session in sessions {
            session.viewModel.shutdown(terminateRenderService: false)
        }
        if let agentEventObserver {
            DistributedNotificationCenter.default().removeObserver(agentEventObserver)
            self.agentEventObserver = nil
        }
        manualWindowController?.close()
        mediaWindowController?.close()
        ReadingPositionStore.shared.flushNow()
        sharedRenderService.terminateSynchronously()
        return .terminateNow
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard let idx = sessions.firstIndex(where: { $0.window === sender }) else {
            return true
        }
        let session = sessions[idx]
        guard session.viewModel.confirmDiscardIfDirty() else {
            return false
        }
        if isSelfTest {
            session.viewModel.shutdown(terminateRenderService: false)
            sharedRenderService.terminateSynchronously()
            NSApp.terminate(nil)
            return true
        }
        session.viewModel.shutdown(terminateRenderService: false)
        sessions.remove(at: idx)
        return true
    }

    private func observeWindowMetadata(for session: StudioWindowSession) {
        let vm = session.viewModel
        let win = session.window

        Publishers.CombineLatest4(
            vm.$currentFileURL,
            vm.$isDirty,
            vm.$workspaceFolderURL,
            vm.$unsavedBuffers
        )
        .receive(on: RunLoop.main)
        .sink { [weak vm, weak win] url, _, workspaceURL, _ in
            guard let vm, let win else { return }
            win.title = vm.windowTitle
            win.subtitle = vm.windowSubtitle
            win.representedURL = url ?? workspaceURL
            win.isDocumentEdited = vm.hasAnyUnsavedChanges
        }
        .store(in: &session.cancellables)

        Publishers.CombineLatest(vm.$documentMode, vm.$hasActiveDocument)
            .receive(on: RunLoop.main)
            .sink { [weak vm, weak win] _, _ in
                guard let vm, let win else { return }
                win.title = vm.windowTitle
            }
            .store(in: &session.cancellables)

        vm.$appearanceTheme
            .receive(on: RunLoop.main)
            .sink { [weak self, weak win] theme in
                guard let self, let win else { return }
                self.applyWindowTheme(theme, to: win)
            }
            .store(in: &session.cancellables)
    }

    private func applyWindowTheme(_ theme: StudioAppearanceTheme, to window: NSWindow) {
        switch theme {
        case .dark:
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = NSColor(calibratedRed: 0.043, green: 0.063, blue: 0.094, alpha: 1.0)
        case .light:
            window.appearance = NSAppearance(named: .aqua)
            window.backgroundColor = .windowBackgroundColor
        case .system:
            window.appearance = nil
            window.backgroundColor = .windowBackgroundColor
        }
    }

    // MARK: - Menu Actions & Validation

    @objc private func menuOpenSettings(_ sender: Any?) { viewModel.isSettingsPresented = true }
    @objc private func menuOpenCommandPalette(_ sender: Any?) { viewModel.openCommandPalette() }
    @objc private func menuOpenLintDiagnostics(_ sender: Any?) { viewModel.openLintDiagnostics() }
    @objc private func menuNewWindow(_ sender: Any?) {
        openNewWindow(initialFolderURL: nil, restoreLastWorkspace: false, useAutosaveFrame: false)
    }
    @objc private func menuOpenFolderInNewWindow(_ sender: Any?) {
        openFolderInNewWindow(nil)
    }
    @objc private func menuOpenRecentWorkspace(_ sender: NSMenuItem) {
        guard let path = sender.representedObject as? String else { return }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        if let active = activeSession {
            active.viewModel.openFolder(at: url, autoSelectFirstDiagramIfCleanUntitled: false)
        } else {
            openNewWindow(initialFolderURL: url, restoreLastWorkspace: false, useAutosaveFrame: false)
        }
    }
    @objc private func menuClearRecentWorkspaces(_ sender: Any?) {
        RecentWorkspacesStore.clear(userDefaults: .standard)
    }
    @objc private func menuOpenManual(_ sender: Any?) {
        openManualWindow(chapterID: nil)
    }
    @objc private func menuShowShortcuts(_ sender: Any?) {
        if let active = activeSession {
            active.viewModel.isShortcutsSheetPresented.toggle()
        } else {
            openManualWindow(chapterID: "shortcuts-troubleshooting")
        }
    }
    @objc private func menuNewDocument(_ sender: Any?) { viewModel.newDocument() }
    @objc private func menuNewBlankDiagram(_ sender: Any?) { viewModel.createBlankDiagram() }
    @objc private func menuNewBlankBPMNDiagram(_ sender: Any?) { viewModel.createBlankBPMNDiagram() }
    @objc private func menuNewBlankWhiteboard(_ sender: Any?) { viewModel.createBlankWhiteboardDiagram() }
    @objc private func menuNewBlankSQLDDL(_ sender: Any?) { viewModel.createBlankSQLDDLDiagram() }
    @objc private func menuNewBlankDBML(_ sender: Any?) { viewModel.createBlankDBMLDiagram() }
    @objc private func menuNewBlankMarkdown(_ sender: Any?) { viewModel.createBlankMarkdownDocument() }
    @objc private func menuNewBlankJSON(_ sender: Any?) { viewModel.createBlankJSONDocument() }
    @objc private func menuNewBlankHTTP(_ sender: Any?) { viewModel.createBlankHTTPDocument() }
    @objc private func menuImportEFMigrations(_ sender: Any?) { viewModel.importEFMigrationsPanel() }
    @objc private func menuNewSQLConsole(_ sender: Any?) { viewModel.createBlankSQLConsole() }
    @objc private func menuRunSQLStatement(_ sender: Any?) { viewModel.runCurrentStatementInPGDocker(explain: false) }
    @objc private func menuRunSQLInPGDocker(_ sender: Any?) { viewModel.runActiveSQLInPGDocker(freshDatabase: false) }
    @objc private func menuToggleDatabaseSidebar(_ sender: Any?) { viewModel.toggleActivityTab(.database) }
    @objc private func menuNewDiagramInFolder(_ sender: Any?) { viewModel.createNewDiagramInFolder() }
    @objc private func menuManageTemplates(_ sender: Any?) { viewModel.openTemplateManager() }
    @objc private func menuCreateFromTemplate(_ sender: NSMenuItem) {
        guard let templateID = sender.representedObject as? String,
              let template = viewModel.templates.first(where: { $0.id == templateID }) else { return }
        viewModel.createFromTemplate(template)
    }
    @objc private func menuOpenDocument(_ sender: Any?) { viewModel.openDocumentPanel() }
    @objc private func menuQuickOpen(_ sender: Any?) { viewModel.openQuickOpen() }
    @objc private func menuOpenFolder(_ sender: Any?) { viewModel.openFolderPanel() }
    @objc private func menuNewGitProject(_ sender: Any?) { viewModel.openNewProjectSheet() }
    @objc private func menuNewFolder(_ sender: Any?) { viewModel.promptNewFolder() }
    @objc private func menuLocateActiveFile(_ sender: Any?) { viewModel.locateActiveFileInSidebar() }
    @objc private func menuNavigateBack(_ sender: Any?) { viewModel.navigateBack() }
    @objc private func menuNavigateForward(_ sender: Any?) { viewModel.navigateForward() }
    @objc private func menuCloseFolder(_ sender: Any?) { viewModel.closeWorkspaceFolder() }
    @objc private func menuCloseTab(_ sender: Any?) { viewModel.closeActiveTab() }
    @objc private func menuSaveDocument(_ sender: Any?) { viewModel.saveDocument() }
    @objc private func menuSaveDocumentAs(_ sender: Any?) { viewModel.saveDocumentAs() }
    @objc private func menuSaveAllDocuments(_ sender: Any?) { viewModel.saveAllDocuments() }
    @objc private func menuCopyJPEG(_ sender: Any?) { viewModel.copyJPEGToClipboard() }
    @objc private func menuExportJPEG(_ sender: Any?) { viewModel.openExportJPEGSheet() }
    @objc private func menuExportPNG(_ sender: Any?) { viewModel.exportPNGPanel() }
    @objc private func menuExportSVG(_ sender: Any?) { viewModel.exportSVGPanel() }
    @objc private func menuZoomIn(_ sender: Any?) { viewModel.zoomIn() }
    @objc private func menuZoomOut(_ sender: Any?) { viewModel.zoomOut() }
    @objc private func menuZoomReset(_ sender: Any?) { viewModel.resetZoom() }
    @objc private func menuZoomFit(_ sender: Any?) { viewModel.zoomToFit() }
    @objc private func menuToggleSidebarPane(_ sender: Any?) { viewModel.toggleSidebarPane() }
    @objc private func menuQuickSwitchBranch(_ sender: Any?) {
        if viewModel.isGitRepository {
            viewModel.isQuickBranchSwitcherPresented = true
        } else {
            viewModel.showTransientStatus("Open a Git workspace to switch branches", isWarning: true)
        }
    }
    @objc private func menuToggleTextPane(_ sender: Any?) { viewModel.toggleTextPane() }
    @objc private func menuToggleDiagramPane(_ sender: Any?) { viewModel.toggleDiagramPane() }
    @objc private func menuToggleParamsPane(_ sender: Any?) { viewModel.toggleParamsPane() }
    @objc private func menuToggleDiagramPlacement(_ sender: Any?) { viewModel.toggleDiagramPlacement() }
    @objc private func menuToggleDiagramFullScreen(_ sender: Any?) { viewModel.toggleDiagramFullScreen() }
    @objc private func menuToggleAppearanceTheme(_ sender: Any?) { viewModel.toggleAppearanceTheme() }
    @objc private func menuSelectAppearanceTheme(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let theme = StudioAppearanceTheme(rawValue: raw) else { return }
        viewModel.setAppearanceTheme(theme)
    }
    @objc private func menuCompareWithFile(_ sender: Any?) { viewModel.openCompareFilePanel() }
    @objc private func menuCompareWithGitHead(_ sender: Any?) { viewModel.compareActiveWithGitHead() }
    @objc private func menuShowGitSidebar(_ sender: Any?) { viewModel.toggleGitSidebarFromStatusBar() }
    @objc private func menuCompareSavedOnDisk(_ sender: Any?) { viewModel.startCompareWithSavedOnDisk() }
    @objc private func menuComparePastedCode(_ sender: Any?) { viewModel.openCompareSnapshotSheet() }
    @objc private func menuCaptureCompareSnapshot(_ sender: Any?) { viewModel.captureSnapshotAndCompare() }
    @objc private func menuExitCompareMode(_ sender: Any?) { viewModel.exitCompareMode() }
    @objc private func menuGitRefresh(_ sender: Any?) { viewModel.refreshGitStatus() }
    @objc private func menuGitStageAll(_ sender: Any?) { viewModel.gitStageAll() }
    @objc private func menuGitCommitAndPush(_ sender: Any?) {
        if viewModel.canGitCommit {
            viewModel.gitCommit(andPush: true)
        } else {
            viewModel.showGitSidebarTab()
            viewModel.showTransientStatus("Enter a commit message in Source Control")
        }
    }
    @objc private func menuGitPush(_ sender: Any?) { viewModel.gitPush() }
    @objc private func menuGitPull(_ sender: Any?) { viewModel.gitPull() }
    @objc private func menuGitFetch(_ sender: Any?) { viewModel.gitFetch() }
    @objc private func menuGitNewBranch(_ sender: Any?) { viewModel.promptGitNewBranch() }
    @objc private func menuPerformFindAction(_ sender: NSMenuItem) {
        if let activeTV = NSApp.keyWindow?.firstResponder as? NSTextView, activeTV.usesFindBar {
            activeTV.performFindPanelAction(sender)
            return
        }
        guard viewModel.hasActiveDocument else { return }
        if viewModel.isDiagramFullScreen {
            viewModel.isDiagramFullScreen = false
        }
        if !viewModel.isTextVisible {
            viewModel.isTextVisible = true
        }
        let actionTag = sender.tag
        DispatchQueue.main.async { [weak self] in
            guard let self,
                  let contentView = self.mainWindow?.contentView,
                  let editorTV = self.findFirstSubview(of: PlantUMLTextView.self, in: contentView) else {
                return
            }
            self.mainWindow?.makeFirstResponder(editorTV)
            let forwardItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
            forwardItem.tag = actionTag
            editorTV.performFindPanelAction(forwardItem)
        }
    }
    @objc private func menuJumpToSelection(_ sender: Any?) {
        if let activeTV = NSApp.keyWindow?.firstResponder as? NSTextView {
            activeTV.centerSelectionInVisibleArea(sender)
            return
        }
        if let contentView = mainWindow?.contentView,
           let editorTV = findFirstSubview(of: PlantUMLTextView.self, in: contentView) {
            mainWindow?.makeFirstResponder(editorTV)
            editorTV.centerSelectionInVisibleArea(sender)
        }
    }
    @objc private func menuOpenWorkspaceSearch(_ sender: Any?) {
        var prefill: String?
        if let activeTV = NSApp.keyWindow?.firstResponder as? PlantUMLTextView {
            let sel = activeTV.selectedRange()
            let ns = activeTV.string as NSString
            if sel.length > 0 && sel.length <= 120 && NSMaxRange(sel) <= ns.length {
                let candidate = ns.substring(with: sel)
                if !candidate.contains("\n") && !candidate.contains("\r") {
                    prefill = candidate
                }
            }
        }
        viewModel.openWorkspaceSearch(prefillSelection: prefill)
    }
    @objc private func menuApplyMarkdownFormat(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let action = MarkdownFormatAction(rawValue: raw) else { return }
        viewModel.applyMarkdownFormat(action)
    }
    @objc private func menuToggleLineComment(_ sender: Any?) { viewModel.applyEditorUtility(.toggleComment) }
    @objc private func menuDuplicateLine(_ sender: Any?) { viewModel.applyEditorUtility(.duplicateLine) }
    @objc private func menuMoveLineUp(_ sender: Any?) { viewModel.applyEditorUtility(.moveLineUp) }
    @objc private func menuMoveLineDown(_ sender: Any?) { viewModel.applyEditorUtility(.moveLineDown) }
    @objc private func menuExportMarkdownPDF(_ sender: Any?) { viewModel.exportMarkdownPDFPanel() }
    @objc private func menuExportMarkdownHTML(_ sender: Any?) { viewModel.exportMarkdownHTMLPanel() }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(menuToggleSidebarPane(_:)):
            menuItem.state = viewModel.isSidebarVisible ? .on : .off
        case #selector(menuToggleTextPane(_:)):
            menuItem.state = viewModel.isTextVisible ? .on : .off
        case #selector(menuToggleDiagramPane(_:)):
            menuItem.state = viewModel.isDiagramVisible ? .on : .off
        case #selector(menuToggleParamsPane(_:)):
            menuItem.state = viewModel.isInspectorVisible ? .on : .off
        case #selector(menuToggleDiagramPlacement(_:)):
            menuItem.state = viewModel.diagramPlacement == .below ? .on : .off
        case #selector(menuToggleDiagramFullScreen(_:)):
            menuItem.state = viewModel.isDiagramFullScreen ? .on : .off
            return viewModel.hasActiveDocument
        case #selector(menuToggleAppearanceTheme(_:)):
            menuItem.state = viewModel.appearanceTheme == .system ? .off : .on
        case #selector(menuSelectAppearanceTheme(_:)):
            if let raw = menuItem.representedObject as? String,
               let theme = StudioAppearanceTheme(rawValue: raw) {
                menuItem.state = viewModel.appearanceTheme == theme ? .on : .off
            }
        case #selector(menuCloseFolder(_:)), #selector(menuQuickOpen(_:)), #selector(menuNewFolder(_:)):
            return viewModel.workspaceFolderURL != nil
        case #selector(menuLocateActiveFile(_:)):
            return viewModel.workspaceFolderURL != nil && viewModel.currentFileURL != nil
        case #selector(menuNavigateBack(_:)):
            return viewModel.canNavigateBack
        case #selector(menuNavigateForward(_:)):
            return viewModel.canNavigateForward
        case #selector(menuSaveDocument(_:)),
             #selector(menuSaveDocumentAs(_:)),
             #selector(menuCloseTab(_:)),
             #selector(menuZoomIn(_:)),
             #selector(menuZoomOut(_:)),
             #selector(menuZoomReset(_:)),
             #selector(menuZoomFit(_:)):
            return viewModel.hasActiveDocument
        case #selector(menuSaveAllDocuments(_:)):
            return viewModel.hasAnyUnsavedChanges
        case #selector(menuRunSQLInPGDocker(_:)),
             #selector(menuRunSQLStatement(_:)):
            return viewModel.hasActiveDocument && viewModel.documentMode == .sqlDDL && !viewModel.isRunningPGQuery
        case #selector(menuToggleDatabaseSidebar(_:)):
            menuItem.state = (viewModel.isSidebarVisible && viewModel.sidebarTab == .database) ? .on : .off
            return true
        case #selector(menuCompareSavedOnDisk(_:)):
            return viewModel.hasActiveDocument && viewModel.documentMode.supportsCompareMode && viewModel.canCompareSavedOnDisk
        case #selector(menuCompareWithGitHead(_:)):
            return viewModel.hasActiveDocument && viewModel.documentMode.supportsCompareMode && viewModel.canCompareActiveWithGitHead
        case #selector(menuCompareWithFile(_:)),
             #selector(menuComparePastedCode(_:)),
             #selector(menuCaptureCompareSnapshot(_:)):
            return viewModel.hasActiveDocument && viewModel.documentMode.supportsCompareMode
        case #selector(menuCopyJPEG(_:)),
             #selector(menuExportJPEG(_:)),
             #selector(menuExportPNG(_:)),
             #selector(menuExportSVG(_:)):
            return viewModel.hasActiveDocument && viewModel.documentMode.isDiagramFormat
        case #selector(menuShowGitSidebar(_:)):
            menuItem.state = (viewModel.isSidebarVisible && viewModel.sidebarTab == .git) ? .on : .off
            return viewModel.workspaceFolderURL != nil
        case #selector(menuExitCompareMode(_:)):
            return viewModel.isCompareModeActive
        case #selector(menuGitRefresh(_:)):
            return viewModel.isGitRepository && !viewModel.isRunningGitAction
        case #selector(menuGitStageAll(_:)),
             #selector(menuGitCommitAndPush(_:)),
             #selector(menuGitNewBranch(_:)):
            return viewModel.isGitRepository && !viewModel.isRunningGitAction
        case #selector(menuGitPush(_:)):
            return viewModel.canGitPush
        case #selector(menuGitPull(_:)),
             #selector(menuGitFetch(_:)):
            return viewModel.isGitRepository && !viewModel.isRunningGitAction && viewModel.gitSnapshot.hasRemote
        case #selector(menuPerformFindAction(_:)):
            if let tv = NSApp.keyWindow?.firstResponder as? NSTextView, tv.usesFindBar {
                return true
            }
            return viewModel.hasActiveDocument
        case #selector(menuJumpToSelection(_:)):
            if NSApp.keyWindow?.firstResponder is NSTextView {
                return true
            }
            return viewModel.hasActiveDocument
        case #selector(menuOpenWorkspaceSearch(_:)),
             #selector(menuOpenLintDiagnostics(_:)):
            return viewModel.workspaceFolderURL != nil
        case #selector(menuApplyMarkdownFormat(_:)):
            return viewModel.hasActiveDocument && viewModel.documentMode == .markdown
        case #selector(menuToggleLineComment(_:)),
             #selector(menuDuplicateLine(_:)),
             #selector(menuMoveLineUp(_:)),
             #selector(menuMoveLineDown(_:)):
            return viewModel.hasActiveDocument
        case #selector(menuExportMarkdownPDF(_:)),
             #selector(menuExportMarkdownHTML(_:)):
            return viewModel.hasActiveDocument && viewModel.documentMode == .markdown
        default:
            break
        }
        return true
    }

    private func installMainMenu() {
        let mainMenu = NSMenu()

        // App Menu
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Topograph", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Settings…", action: #selector(menuOpenSettings(_:)), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Topograph", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Topograph", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        // File Menu
        let fileMenuItem = NSMenuItem()
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "New Diagram", action: #selector(menuNewDocument(_:)), keyEquivalent: "n")
        let newWindowItem = fileMenu.addItem(withTitle: "New Window", action: #selector(menuNewWindow(_:)), keyEquivalent: "n")
        newWindowItem.keyEquivalentModifierMask = [.command, .shift]
        let blankSubmenu = NSMenu(title: "New Blank File")
        blankSubmenu.addItem(withTitle: "PlantUML (.puml)", action: #selector(menuNewBlankDiagram(_:)), keyEquivalent: "")
        blankSubmenu.addItem(withTitle: "BPMN 2.0 (.bpmn)", action: #selector(menuNewBlankBPMNDiagram(_:)), keyEquivalent: "")
        blankSubmenu.addItem(withTitle: "Whiteboard (.drawio)", action: #selector(menuNewBlankWhiteboard(_:)), keyEquivalent: "")
        blankSubmenu.addItem(withTitle: "SQL DDL (.sql)", action: #selector(menuNewBlankSQLDDL(_:)), keyEquivalent: "")
        blankSubmenu.addItem(withTitle: "SQL Query Console (.sql)", action: #selector(menuNewSQLConsole(_:)), keyEquivalent: "")
        blankSubmenu.addItem(withTitle: "DBML (.dbml)", action: #selector(menuNewBlankDBML(_:)), keyEquivalent: "")
        blankSubmenu.addItem(withTitle: "Markdown (.md)", action: #selector(menuNewBlankMarkdown(_:)), keyEquivalent: "")
        blankSubmenu.addItem(withTitle: "JSON (.json)", action: #selector(menuNewBlankJSON(_:)), keyEquivalent: "")
        blankSubmenu.addItem(withTitle: "HTTP Requests (.http)", action: #selector(menuNewBlankHTTP(_:)), keyEquivalent: "")
        let blankMenuItem = NSMenuItem(title: "New Blank File", action: nil, keyEquivalent: "")
        blankMenuItem.submenu = blankSubmenu
        fileMenu.addItem(blankMenuItem)
        templatesSubmenu.delegate = self
        let templatesMenuItem = NSMenuItem(title: "New From Template", action: nil, keyEquivalent: "")
        templatesMenuItem.submenu = templatesSubmenu
        fileMenu.addItem(templatesMenuItem)
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Import EF Core Migrations to SQL…", action: #selector(menuImportEFMigrations(_:)), keyEquivalent: "")
        let runStmtItem = fileMenu.addItem(withTitle: "Run SQL Statement", action: #selector(menuRunSQLStatement(_:)), keyEquivalent: "\r")
        runStmtItem.keyEquivalentModifierMask = [.command]
        let runSQLItem = fileMenu.addItem(withTitle: "Run Full SQL Script", action: #selector(menuRunSQLInPGDocker(_:)), keyEquivalent: "\r")
        runSQLItem.keyEquivalentModifierMask = [.command, .shift]
        let newInFolder = fileMenu.addItem(withTitle: "New File in Folder…", action: #selector(menuNewDiagramInFolder(_:)), keyEquivalent: "n")
        newInFolder.keyEquivalentModifierMask = [.command, .option]
        let manageTemplates = fileMenu.addItem(withTitle: "Manage Templates…", action: #selector(menuManageTemplates(_:)), keyEquivalent: "t")
        manageTemplates.keyEquivalentModifierMask = [.command, .shift]
        fileMenu.addItem(.separator())
        let newGitProject = fileMenu.addItem(withTitle: "New Git Project…", action: #selector(menuNewGitProject(_:)), keyEquivalent: "n")
        newGitProject.keyEquivalentModifierMask = [.command, .control]
        fileMenu.addItem(withTitle: "Open File…", action: #selector(menuOpenDocument(_:)), keyEquivalent: "o")
        fileMenu.addItem(withTitle: "Quick Open…", action: #selector(menuQuickOpen(_:)), keyEquivalent: "p")
        let openFolder = fileMenu.addItem(withTitle: "Open Folder…", action: #selector(menuOpenFolder(_:)), keyEquivalent: "o")
        openFolder.keyEquivalentModifierMask = [.command, .shift]
        let openFolderNewWin = fileMenu.addItem(withTitle: "Open Folder in New Window…", action: #selector(menuOpenFolderInNewWindow(_:)), keyEquivalent: "o")
        openFolderNewWin.keyEquivalentModifierMask = [.command, .shift, .option]
        recentWorkspacesSubmenu.delegate = self
        let recentItem = NSMenuItem(title: "Open Recent Workspace", action: nil, keyEquivalent: "")
        recentItem.submenu = recentWorkspacesSubmenu
        fileMenu.addItem(recentItem)
        fileMenu.addItem(withTitle: "New Folder…", action: #selector(menuNewFolder(_:)), keyEquivalent: "")
        fileMenu.addItem(withTitle: "Close Folder", action: #selector(menuCloseFolder(_:)), keyEquivalent: "")
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Close Tab", action: #selector(menuCloseTab(_:)), keyEquivalent: "w")
        let closeWinItem = fileMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        closeWinItem.keyEquivalentModifierMask = [.command, .shift]
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Save", action: #selector(menuSaveDocument(_:)), keyEquivalent: "s")
        let saveAs = fileMenu.addItem(withTitle: "Save As…", action: #selector(menuSaveDocumentAs(_:)), keyEquivalent: "s")
        saveAs.keyEquivalentModifierMask = [.command, .shift]
        let saveAll = fileMenu.addItem(withTitle: "Save All", action: #selector(menuSaveAllDocuments(_:)), keyEquivalent: "s")
        saveAll.keyEquivalentModifierMask = [.command, .option]
        fileMenu.addItem(.separator())
        let copyJPEG = fileMenu.addItem(withTitle: "Copy Diagram as JPEG", action: #selector(menuCopyJPEG(_:)), keyEquivalent: "c")
        copyJPEG.keyEquivalentModifierMask = [.command, .shift]
        let exportJPEG = fileMenu.addItem(withTitle: "Export High-Res JPEG…", action: #selector(menuExportJPEG(_:)), keyEquivalent: "e")
        exportJPEG.keyEquivalentModifierMask = [.command, .shift]
        fileMenu.addItem(withTitle: "Export PNG (2×)…", action: #selector(menuExportPNG(_:)), keyEquivalent: "")
        fileMenu.addItem(withTitle: "Export Vector SVG…", action: #selector(menuExportSVG(_:)), keyEquivalent: "")
        fileMenu.addItem(withTitle: "Export Markdown as PDF…", action: #selector(menuExportMarkdownPDF(_:)), keyEquivalent: "")
        fileMenu.addItem(withTitle: "Export Markdown as HTML…", action: #selector(menuExportMarkdownHTML(_:)), keyEquivalent: "")
        fileMenuItem.submenu = fileMenu

        // Edit Menu (essential for responder-chain Cmd+C/V/X/A/Z in NSTextView)
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Delete", action: #selector(NSText.delete(_:)), keyEquivalent: "")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenu.addItem(.separator())
        let findItem = editMenu.addItem(withTitle: "Find…", action: #selector(menuPerformFindAction(_:)), keyEquivalent: "f")
        findItem.tag = Int(NSTextFinder.Action.showFindInterface.rawValue)
        let replaceItem = editMenu.addItem(withTitle: "Find and Replace…", action: #selector(menuPerformFindAction(_:)), keyEquivalent: "f")
        replaceItem.keyEquivalentModifierMask = [.command, .option]
        replaceItem.tag = Int(NSTextFinder.Action.showReplaceInterface.rawValue)
        let findNextItem = editMenu.addItem(withTitle: "Find Next", action: #selector(menuPerformFindAction(_:)), keyEquivalent: "g")
        findNextItem.tag = Int(NSTextFinder.Action.nextMatch.rawValue)
        let findPrevItem = editMenu.addItem(withTitle: "Find Previous", action: #selector(menuPerformFindAction(_:)), keyEquivalent: "g")
        findPrevItem.keyEquivalentModifierMask = [.command, .option]
        findPrevItem.tag = Int(NSTextFinder.Action.previousMatch.rawValue)
        let useSelectionItem = editMenu.addItem(withTitle: "Use Selection for Find", action: #selector(menuPerformFindAction(_:)), keyEquivalent: "e")
        useSelectionItem.tag = Int(NSTextFinder.Action.setSearchString.rawValue)
        editMenu.addItem(withTitle: "Jump to Selection", action: #selector(menuJumpToSelection(_:)), keyEquivalent: "j")
        editMenu.addItem(.separator())
        let workspaceFindItem = editMenu.addItem(withTitle: "Find in Workspace…", action: #selector(menuOpenWorkspaceSearch(_:)), keyEquivalent: "f")
        workspaceFindItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(.separator())
        let commentItem = editMenu.addItem(withTitle: "Toggle Line Comment", action: #selector(menuToggleLineComment(_:)), keyEquivalent: "/")
        commentItem.keyEquivalentModifierMask = [.command, .option]
        let dupItem = editMenu.addItem(withTitle: "Duplicate Line / Selection", action: #selector(menuDuplicateLine(_:)), keyEquivalent: "d")
        dupItem.keyEquivalentModifierMask = [.command]
        editMenu.addItem(withTitle: "Move Line Up  (⌥↑)", action: #selector(menuMoveLineUp(_:)), keyEquivalent: "")
        editMenu.addItem(withTitle: "Move Line Down  (⌥↓)", action: #selector(menuMoveLineDown(_:)), keyEquivalent: "")
        editMenu.addItem(.separator())
        let mdFormatMenu = NSMenu(title: "Markdown Format")
        for action in MarkdownFormatAction.allCases {
            var key = ""
            var mods: NSEvent.ModifierFlags = []
            switch action {
            case .bold:
                key = "b"; mods = [.command, .shift]
            case .italic:
                key = "i"; mods = [.command]
            case .inlineCode:
                key = "k"; mods = [.command, .shift]
            case .link:
                key = "k"; mods = [.command]
            default:
                break
            }
            let item = mdFormatMenu.addItem(withTitle: action.title, action: #selector(menuApplyMarkdownFormat(_:)), keyEquivalent: key)
            item.keyEquivalentModifierMask = mods
            item.representedObject = action.rawValue
            if action == .inlineCode || action == .image || action == .heading3 || action == .blockquote {
                mdFormatMenu.addItem(.separator())
            }
        }
        let mdFormatItem = NSMenuItem(title: "Markdown Format", action: nil, keyEquivalent: "")
        mdFormatItem.submenu = mdFormatMenu
        editMenu.addItem(mdFormatItem)
        editMenuItem.submenu = editMenu

        // View Menu
        let viewMenuItem = NSMenuItem()
        mainMenu.addItem(viewMenuItem)
        let viewMenu = NSMenu(title: "View")
        let paletteItem = viewMenu.addItem(withTitle: "Command Palette…", action: #selector(menuOpenCommandPalette(_:)), keyEquivalent: "p")
        paletteItem.keyEquivalentModifierMask = [.command, .shift]
        let lintItem = viewMenu.addItem(withTitle: "Workspace Lint Diagnostics…", action: #selector(menuOpenLintDiagnostics(_:)), keyEquivalent: "i")
        lintItem.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "Toggle Files Sidebar", action: #selector(menuToggleSidebarPane(_:)), keyEquivalent: "b")
        let switchBranchItem = viewMenu.addItem(withTitle: "Switch Branch…", action: #selector(menuQuickSwitchBranch(_:)), keyEquivalent: "b")
        switchBranchItem.keyEquivalentModifierMask = [.command, .shift]
        let dbNavItem = viewMenu.addItem(withTitle: "Database Navigator", action: #selector(menuToggleDatabaseSidebar(_:)), keyEquivalent: "d")
        dbNavItem.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(withTitle: "Toggle Text Pane", action: #selector(menuToggleTextPane(_:)), keyEquivalent: "1")
        viewMenu.addItem(withTitle: "Toggle Diagram Pane", action: #selector(menuToggleDiagramPane(_:)), keyEquivalent: "2")
        viewMenu.addItem(withTitle: "Toggle Params Pane", action: #selector(menuToggleParamsPane(_:)), keyEquivalent: "3")
        viewMenu.addItem(withTitle: "Diagram Below Editor", action: #selector(menuToggleDiagramPlacement(_:)), keyEquivalent: "")
        let fullDiagramItem = viewMenu.addItem(withTitle: "Whole Screen Diagram", action: #selector(menuToggleDiagramFullScreen(_:)), keyEquivalent: "m")
        fullDiagramItem.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(.separator())
        let themeItem = viewMenu.addItem(withTitle: "Cycle Appearance Theme", action: #selector(menuToggleAppearanceTheme(_:)), keyEquivalent: "t")
        themeItem.keyEquivalentModifierMask = [.command, .option]
        let appearanceMenu = NSMenu(title: "Appearance")
        for mode in StudioAppearanceTheme.allCases {
            let item = appearanceMenu.addItem(withTitle: mode.rawValue, action: #selector(menuSelectAppearanceTheme(_:)), keyEquivalent: "")
            item.representedObject = mode.rawValue
        }
        let appearanceMenuItem = NSMenuItem(title: "Appearance", action: nil, keyEquivalent: "")
        appearanceMenuItem.submenu = appearanceMenu
        viewMenu.addItem(appearanceMenuItem)
        let locateItem = viewMenu.addItem(withTitle: "Locate Active File in Sidebar", action: #selector(menuLocateActiveFile(_:)), keyEquivalent: "l")
        locateItem.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(withTitle: "Navigate Back", action: #selector(menuNavigateBack(_:)), keyEquivalent: "[")
        viewMenu.addItem(withTitle: "Navigate Forward", action: #selector(menuNavigateForward(_:)), keyEquivalent: "]")
        viewMenu.addItem(.separator())
        let compareFileItem = viewMenu.addItem(withTitle: "Compare with File…", action: #selector(menuCompareWithFile(_:)), keyEquivalent: "d")
        compareFileItem.keyEquivalentModifierMask = [.command, .shift, .option]
        let compareGitItem = viewMenu.addItem(withTitle: "Compare with Git HEAD", action: #selector(menuCompareWithGitHead(_:)), keyEquivalent: "d")
        compareGitItem.keyEquivalentModifierMask = [.command, .option]
        let showGitItem = viewMenu.addItem(withTitle: "Toggle Git Changes & Commits", action: #selector(menuShowGitSidebar(_:)), keyEquivalent: "g")
        showGitItem.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(withTitle: "Compare Unsaved vs. Saved on Disk", action: #selector(menuCompareSavedOnDisk(_:)), keyEquivalent: "")
        viewMenu.addItem(withTitle: "Compare with Pasted Code…", action: #selector(menuComparePastedCode(_:)), keyEquivalent: "")
        viewMenu.addItem(withTitle: "Capture Snapshot as Base", action: #selector(menuCaptureCompareSnapshot(_:)), keyEquivalent: "")
        viewMenu.addItem(withTitle: "Exit Compare Mode", action: #selector(menuExitCompareMode(_:)), keyEquivalent: "")
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "Zoom In", action: #selector(menuZoomIn(_:)), keyEquivalent: "+")
        viewMenu.addItem(withTitle: "Zoom Out", action: #selector(menuZoomOut(_:)), keyEquivalent: "-")
        viewMenu.addItem(withTitle: "Actual Size (100%)", action: #selector(menuZoomReset(_:)), keyEquivalent: "0")
        let fit = viewMenu.addItem(withTitle: "Zoom to Fit", action: #selector(menuZoomFit(_:)), keyEquivalent: "9")
        fit.keyEquivalentModifierMask = [.command]
        viewMenuItem.submenu = viewMenu

        // Git Menu
        let gitMenuItem = NSMenuItem()
        mainMenu.addItem(gitMenuItem)
        let gitMenu = NSMenu(title: "Git")
        gitMenu.addItem(withTitle: "Show Source Control", action: #selector(menuShowGitSidebar(_:)), keyEquivalent: "")
        gitMenu.addItem(withTitle: "Refresh Status", action: #selector(menuGitRefresh(_:)), keyEquivalent: "")
        gitMenu.addItem(.separator())
        gitMenu.addItem(withTitle: "Stage All Changes", action: #selector(menuGitStageAll(_:)), keyEquivalent: "")
        gitMenu.addItem(withTitle: "Commit & Push…", action: #selector(menuGitCommitAndPush(_:)), keyEquivalent: "")
        gitMenu.addItem(.separator())
        let pushItem = gitMenu.addItem(withTitle: "Push to Remote", action: #selector(menuGitPush(_:)), keyEquivalent: "u")
        pushItem.keyEquivalentModifierMask = [.command, .shift]
        gitMenu.addItem(withTitle: "Pull from Remote", action: #selector(menuGitPull(_:)), keyEquivalent: "")
        gitMenu.addItem(withTitle: "Fetch from Remote", action: #selector(menuGitFetch(_:)), keyEquivalent: "")
        gitMenu.addItem(.separator())
        gitMenu.addItem(withTitle: "New Branch…", action: #selector(menuGitNewBranch(_:)), keyEquivalent: "")
        gitMenuItem.submenu = gitMenu

        // Window Menu
        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        NSApp.windowsMenu = windowMenu
        windowMenuItem.submenu = windowMenu

        // Help Menu
        let helpMenuItem = NSMenuItem()
        mainMenu.addItem(helpMenuItem)
        let helpMenu = NSMenu(title: "Help")
        let manualItem = helpMenu.addItem(withTitle: "Topograph Manual", action: #selector(menuOpenManual(_:)), keyEquivalent: "/")
        manualItem.keyEquivalentModifierMask = [.command, .shift]
        let shortcutsItem = helpMenu.addItem(withTitle: "Keyboard Shortcuts", action: #selector(menuShowShortcuts(_:)), keyEquivalent: "/")
        shortcutsItem.keyEquivalentModifierMask = [.command]
        helpMenuItem.submenu = helpMenu

        NSApp.mainMenu = mainMenu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === recentWorkspacesSubmenu {
            menu.removeAllItems()
            let recents = RecentWorkspacesStore.load(userDefaults: .standard)
            if recents.isEmpty {
                let empty = NSMenuItem(title: "No Recent Workspaces", action: nil, keyEquivalent: "")
                empty.isEnabled = false
                menu.addItem(empty)
            } else {
                let home = FileManager.default.homeDirectoryForCurrentUser.path
                for entry in recents {
                    let displayPath = entry.path.hasPrefix(home) ? ("~" + entry.path.dropFirst(home.count)) : entry.path
                    let item = NSMenuItem(
                        title: "\(entry.name) — \(displayPath)",
                        action: #selector(menuOpenRecentWorkspace(_:)),
                        keyEquivalent: ""
                    )
                    item.target = self
                    item.representedObject = entry.path
                    menu.addItem(item)
                }
                menu.addItem(.separator())
                let clearItem = NSMenuItem(title: "Clear Recent Workspaces", action: #selector(menuClearRecentWorkspaces(_:)), keyEquivalent: "")
                clearItem.target = self
                menu.addItem(clearItem)
            }
            return
        }
        guard menu === templatesSubmenu else { return }
        menu.removeAllItems()

        if !viewModel.customTemplates.isEmpty {
            let customHeader = NSMenuItem(title: "Custom Templates", action: nil, keyEquivalent: "")
            customHeader.isEnabled = false
            menu.addItem(customHeader)
            for tpl in viewModel.customTemplates {
                let item = NSMenuItem(title: tpl.name, action: #selector(menuCreateFromTemplate(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = tpl.id
                menu.addItem(item)
            }
            menu.addItem(.separator())
        }

        for category in AppFileTypeCategory.allCases {
            let matches = viewModel.builtInTemplates.filter { category.matches($0.kind) }
            if matches.count > 1 {
                let sub = NSMenu(title: category.title)
                for tpl in matches {
                    let item = NSMenuItem(title: tpl.name, action: #selector(menuCreateFromTemplate(_:)), keyEquivalent: "")
                    item.target = self
                    item.representedObject = tpl.id
                    sub.addItem(item)
                }
                let parentItem = NSMenuItem(title: "\(category.title) (\(category.extensionLabel))", action: nil, keyEquivalent: "")
                parentItem.submenu = sub
                menu.addItem(parentItem)
            } else if let single = matches.first {
                let item = NSMenuItem(title: single.name, action: #selector(menuCreateFromTemplate(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = single.id
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())
        let manageItem = NSMenuItem(title: "Manage Templates…", action: #selector(menuManageTemplates(_:)), keyEquivalent: "")
        manageItem.target = self
        menu.addItem(manageItem)
    }

    // MARK: - Live GUI Self-Test (`--self-test-ui`)

    private func findFirstSubview<T: NSView>(of type: T.Type, in root: NSView?) -> T? {
        guard let root else { return nil }
        if let match = root as? T {
            return match
        }
        for child in root.subviews {
            if let found = findFirstSubview(of: type, in: child) {
                return found
            }
        }
        return nil
    }

    private func shutdownAllSessionsAndRenderService() async {
        for session in sessions {
            session.viewModel.shutdown(terminateRenderService: false)
        }
        if let fallback = fallbackViewModel {
            fallback.shutdown(terminateRenderService: false)
        }
        await sharedRenderService.shutdown()
        PlantUMLRenderService.terminateAllOwnedPicoWebProcesses()
    }

    private func failSelfTest(_ message: String) async -> Never {
        fputs("UI_SELF_TEST_FAILED: \(message)\n", stderr)
        await shutdownAllSessionsAndRenderService()
        exit(1)
    }

    private func runUISelfTest() async {
        try? await Task.sleep(nanoseconds: 2_500_000_000)

        guard let contentView = mainWindow?.contentView else {
            await failSelfTest("mainWindow.contentView is nil")
        }

        // 1. Verify Text Editor geometry, editability, and content
        guard let textView = findFirstSubview(of: PlantUMLTextView.self, in: contentView) else {
            await failSelfTest("PlantUMLTextView not found in view hierarchy")
        }
        guard textView.frame.width > 300, textView.frame.height > 300 else {
            await failSelfTest("PlantUMLTextView has collapsed frame: \(textView.frame)")
        }
        guard textView.isEditable, textView.isSelectable else {
            await failSelfTest("PlantUMLTextView is not editable/selectable")
        }
        guard textView.string.contains("@startuml") else {
            await failSelfTest("PlantUMLTextView string missing @startuml")
        }

        // 2. Verify WKWebView SVG mount & auto-fit scale
        guard let webView = findFirstSubview(of: WKWebView.self, in: contentView) else {
            await failSelfTest("WKWebView not found in view hierarchy")
        }
        do {
            let js = "JSON.stringify({ hasSVG: !!document.querySelector('#svg-host svg'), nw: naturalWidth, nh: naturalHeight, scale: scale })"
            let raw = try await webView.evaluateJavaScript(js)
            guard let jsonStr = raw as? String,
                  let data = jsonStr.data(using: .utf8),
                  let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let hasSVG = obj["hasSVG"] as? Bool, hasSVG,
                  let nw = obj["nw"] as? Double, nw > 100,
                  let scale = obj["scale"] as? Double, scale > 0.15 else {
                await failSelfTest("WKWebView SVG inspection failed: \(String(describing: raw))")
            }
        } catch {
            await failSelfTest("WKWebView JS evaluation threw: \(error.localizedDescription)")
        }

        // 3. Verify live edit triggers re-render
        viewModel.updateCodeFromEditor("@startuml\nAlice -> Bob : LiveEditCheck\n@enduml")
        try? await Task.sleep(nanoseconds: 800_000_000)
        guard viewModel.lastValidSVG.contains("LiveEditCheck") else {
            await failSelfTest("Live edit did not update lastValidSVG")
        }

        // 4. Verify pane toggles + single-content-pane guard
        viewModel.toggleParamsPane()
        try? await Task.sleep(nanoseconds: 200_000_000)
        guard !viewModel.isInspectorVisible else {
            await failSelfTest("toggleParamsPane did not hide inspector")
        }

        viewModel.toggleDiagramPane()
        try? await Task.sleep(nanoseconds: 200_000_000)
        guard !viewModel.isDiagramVisible else {
            await failSelfTest("toggleDiagramPane did not hide diagram")
        }

        // Attempting to hide the last remaining content pane (Text) must be prevented
        viewModel.toggleTextPane()
        try? await Task.sleep(nanoseconds: 200_000_000)
        guard viewModel.isTextVisible else {
            await failSelfTest("Single-pane guard failed: allowed hiding last visible content pane")
        }

        // Restore Diagram & Params panes and verify Text pane can hide when others are visible
        viewModel.toggleDiagramPane()
        viewModel.toggleParamsPane()
        try? await Task.sleep(nanoseconds: 200_000_000)
        viewModel.toggleTextPane()
        try? await Task.sleep(nanoseconds: 200_000_000)
        guard !viewModel.isTextVisible else {
            await failSelfTest("toggleTextPane failed when other panes are visible")
        }

        // 5. Verify Workspace Folder Open, Tree Navigation & Switching Files
        viewModel.isTextVisible = true
        viewModel.isDiagramVisible = true
        viewModel.isDirty = false

        let tempWorkspace = FileManager.default.temporaryDirectory
            .appendingPathComponent("TopographUISelfTest-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: tempWorkspace)
        }

        do {
            let subDir = tempWorkspace.appendingPathComponent("sub", isDirectory: true)
            let gitDir = tempWorkspace.appendingPathComponent(".git", isDirectory: true)
            try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: gitDir, withIntermediateDirectories: true)
            try "@startuml\nAlice -> Bob : AlphaFolderDiagram\n@enduml\n"
                .write(to: tempWorkspace.appendingPathComponent("alpha.puml"), atomically: true, encoding: .utf8)
            try "@startuml\nBob -> Charlie : BetaNestedDiagram\n@enduml\n"
                .write(to: subDir.appendingPathComponent("beta.puml"), atomically: true, encoding: .utf8)
            try "# Docs\n"
                .write(to: tempWorkspace.appendingPathComponent("README.md"), atomically: true, encoding: .utf8)
            try "[core]\n"
                .write(to: gitDir.appendingPathComponent("config"), atomically: true, encoding: .utf8)
        } catch {
            await failSelfTest("Failed creating temp workspace: \(error.localizedDescription)")
        }

        viewModel.openFolder(at: tempWorkspace, autoSelectFirstDiagramIfCleanUntitled: false)
        try? await Task.sleep(nanoseconds: 600_000_000)

        guard viewModel.isSidebarVisible else {
            await failSelfTest("openFolder did not show sidebar")
        }
        guard viewModel.workspaceScanResult?.plantUMLFiles == 2 else {
            await failSelfTest("Expected 2 PlantUML files in scan, got \(String(describing: viewModel.workspaceScanResult?.plantUMLFiles))")
        }
        guard !viewModel.visibleWorkspaceEntries.contains(where: { $0.node.name == ".git" }) else {
            await failSelfTest(".git directory should be excluded from workspace tree")
        }

        if let subEntry = viewModel.visibleWorkspaceEntries.first(where: { $0.node.isDirectory && $0.node.name == "sub" }),
           !subEntry.isExpanded {
            viewModel.toggleFolderExpansion(subEntry.node)
            try? await Task.sleep(nanoseconds: 150_000_000)
        }

        guard let betaEntry = viewModel.visibleWorkspaceEntries.first(where: { $0.node.name == "beta.puml" }),
              let alphaEntry = viewModel.visibleWorkspaceEntries.first(where: { $0.node.name == "alpha.puml" }) else {
            await failSelfTest("alpha.puml or beta.puml was not found in visibleWorkspaceEntries")
        }

        // Open alpha.puml and edit via NSTextView (verifies CodeEditorView -> ViewModel dirty sync)
        viewModel.selectTreeNode(alphaEntry.node)
        try? await Task.sleep(nanoseconds: 500_000_000)

        guard viewModel.currentFileURL?.lastPathComponent == "alpha.puml" else {
            await failSelfTest("selectTreeNode did not open alpha.puml")
        }

        guard let activeTextView = findFirstSubview(of: PlantUMLTextView.self, in: contentView) else {
            await failSelfTest("Active PlantUMLTextView not found after restoring text pane")
        }

        let editedAlpha = "@startuml\nAlice -> Bob : UnsavedAlphaEdit\n@enduml\n"
        let fullAlphaRange = NSRange(location: 0, length: (activeTextView.string as NSString).length)
        if activeTextView.shouldChangeText(in: fullAlphaRange, replacementString: editedAlpha) {
            activeTextView.textStorage?.replaceCharacters(in: fullAlphaRange, with: editedAlpha)
            activeTextView.didChangeText()
        } else {
            await failSelfTest("shouldChangeText refused edit on alpha.puml")
        }
        try? await Task.sleep(nanoseconds: 250_000_000)

        guard viewModel.isDirty && viewModel.hasUnsavedChanges(forCanonicalPath: alphaEntry.id) else {
            await failSelfTest("Real NSTextView typing did not mark alpha.puml as dirty in unsavedBuffers")
        }

        // Switch to beta.puml: alpha.puml must keep its unsaved state (orange dot) without blocking switch
        viewModel.selectTreeNode(betaEntry.node)
        try? await Task.sleep(nanoseconds: 800_000_000)

        guard viewModel.currentFileURL?.lastPathComponent == "beta.puml" else {
            await failSelfTest("selectTreeNode did not switch to beta.puml")
        }
        guard !viewModel.isDirty else {
            await failSelfTest("Clean beta.puml should not be marked isDirty")
        }
        guard viewModel.hasUnsavedChanges(forCanonicalPath: alphaEntry.id) else {
            await failSelfTest("alpha.puml lost its unsaved state after switching to beta.puml")
        }
        guard viewModel.lastValidSVG.contains("BetaNestedDiagram") else {
            await failSelfTest("Selecting beta.puml did not render BetaNestedDiagram SVG")
        }

        // Switch back to alpha.puml: unsaved edit must still be present in ViewModel, NSTextView, and rendered SVG
        viewModel.selectTreeNode(alphaEntry.node)
        try? await Task.sleep(nanoseconds: 800_000_000)

        guard viewModel.sourceCode.contains("UnsavedAlphaEdit"),
              activeTextView.string.contains("UnsavedAlphaEdit"),
              viewModel.isDirty,
              viewModel.lastValidSVG.contains("UnsavedAlphaEdit") else {
            await failSelfTest("Returning to alpha.puml did not restore unsaved edit across editor and preview")
        }

        // Save all clears dirty buffers and persists edited content to disk
        guard viewModel.saveAllDocuments() else {
            await failSelfTest("saveAllDocuments returned false")
        }
        guard viewModel.unsavedBuffers.isEmpty && !viewModel.isDirty else {
            await failSelfTest("unsavedBuffers should be empty after saveAllDocuments")
        }
        let diskAlpha = (try? String(contentsOf: alphaEntry.node.url, encoding: .utf8)) ?? ""
        guard diskAlpha.contains("UnsavedAlphaEdit") else {
            await failSelfTest("alpha.puml on disk missing persisted UnsavedAlphaEdit after saveAllDocuments")
        }

        viewModel.toggleSidebarPane()
        try? await Task.sleep(nanoseconds: 150_000_000)
        guard !viewModel.isSidebarVisible else {
            await failSelfTest("toggleSidebarPane did not hide sidebar")
        }
        viewModel.toggleSidebarPane()
        try? await Task.sleep(nanoseconds: 150_000_000)
        guard viewModel.isSidebarVisible else {
            await failSelfTest("toggleSidebarPane did not restore sidebar")
        }

        // 6. Verify Autocomplete popup dismisses cleanly when Text pane is hidden
        guard let popupTextView = findFirstSubview(of: PlantUMLTextView.self, in: contentView) else {
            await failSelfTest("PlantUMLTextView missing before autocomplete test")
        }
        popupTextView.window?.makeFirstResponder(popupTextView)
        popupTextView.autocompleteDelegate?.triggerAutocompleteManually()
        try? await Task.sleep(nanoseconds: 150_000_000)
        let visibleChildCountBeforeHide = mainWindow?.childWindows?.filter({ $0.isVisible }).count ?? 0
        guard visibleChildCountBeforeHide >= 1 else {
            await failSelfTest("Manual autocomplete trigger did not present popup child window")
        }

        viewModel.toggleTextPane()
        try? await Task.sleep(nanoseconds: 200_000_000)
        guard !viewModel.isTextVisible else {
            await failSelfTest("toggleTextPane did not hide Text pane during autocomplete test")
        }
        let visibleChildCountAfterHide = mainWindow?.childWindows?.filter({ $0.isVisible }).count ?? 0
        guard visibleChildCountAfterHide == 0 else {
            await failSelfTest("Autocomplete popup remained visible (\(visibleChildCountAfterHide) child window) after hiding Text pane")
        }
        viewModel.toggleTextPane()
        try? await Task.sleep(nanoseconds: 200_000_000)

        // 7. Verify ER Diagram template loads & renders clean SVG + custom template edit propagates
        guard let erTemplate = viewModel.templates.first(where: { $0.id == "er" && $0.name == "ER Diagram" }) else {
            await failSelfTest("Built-in ER Diagram template missing or misnamed")
        }
        viewModel.isDirty = false
        viewModel.createFromTemplate(erTemplate)
        try? await Task.sleep(nanoseconds: 900_000_000)
        guard viewModel.lastValidSVG.contains("order_items") else {
            await failSelfTest("ER Diagram template failed to render expected SVG containing order_items")
        }

        // 8. Verify Workspace Folder persistence across ViewModel instances
        let persistenceSuiteName = "com.topograph.selftest.persist.\(UUID().uuidString)"
        let persistDefaults = UserDefaults(suiteName: persistenceSuiteName)!
        let persistStore = TemplateStore(
            storageURL: tempWorkspace.appendingPathComponent("templates.json")
        )
        let vm1 = StudioViewModel(
            templateStore: persistStore,
            userDefaults: persistDefaults,
            renderService: sharedRenderService,
            shouldRestoreWorkspaceOnLaunch: false
        )
        vm1.openFolder(at: tempWorkspace, autoSelectFirstDiagramIfCleanUntitled: false)
        vm1.toggleDiagramPlacement()
        vm1.sidebarWidth = 310
        vm1.textSplitRatio = 0.38
        vm1.canvasBackdrop = .dark
        vm1.explorerViewMode = .extended
        vm1.explorerFileTypeFilter = .diagrams
        vm1.toggleSidebarPane()
        vm1.persistWindowLayoutPreferences()
        try? await Task.sleep(nanoseconds: 350_000_000)
        await vm1.shutdownAsync(terminateRenderService: false)

        let vm2 = StudioViewModel(
            templateStore: persistStore,
            userDefaults: persistDefaults,
            renderService: sharedRenderService,
            shouldRestoreWorkspaceOnLaunch: true
        )
        try? await Task.sleep(nanoseconds: 450_000_000)
        guard vm2.workspaceFolderURL == tempWorkspace.standardizedFileURL else {
            await vm2.shutdownAsync(terminateRenderService: false)
            persistDefaults.removePersistentDomain(forName: persistenceSuiteName)
            await failSelfTest("Workspace folder failed to restore on launch: got \(String(describing: vm2.workspaceFolderURL))")
        }
        guard vm2.diagramPlacement == .below,
              abs(vm2.sidebarWidth - 310) < 0.5,
              abs(vm2.textSplitRatio - 0.38) < 0.01,
              vm2.canvasBackdrop == .dark,
              vm2.explorerViewMode == .extended,
              vm2.explorerFileTypeFilter == .diagrams,
              !vm2.isSidebarVisible else {
            await vm2.shutdownAsync(terminateRenderService: false)
            persistDefaults.removePersistentDomain(forName: persistenceSuiteName)
            await failSelfTest("Window layout preferences failed to restore across relaunch")
        }
        await vm2.shutdownAsync(terminateRenderService: false)
        persistDefaults.removePersistentDomain(forName: persistenceSuiteName)

        // 8b. Verify Light vs Dark theme updates CodeEditorView background luminance
        guard viewModel.canvasBackdrop == .grid else {
            await failSelfTest("Default canvasBackdrop should be .grid, got \(viewModel.canvasBackdrop)")
        }
        viewModel.setAppearanceTheme(.light)
        try? await Task.sleep(nanoseconds: 250_000_000)
        guard let themedTextView = findFirstSubview(of: PlantUMLTextView.self, in: contentView),
              let lightBg = themedTextView.backgroundColor.usingColorSpace(.sRGB),
              lightBg.redComponent > 0.85 else {
            await failSelfTest("Setting appearanceTheme to .light did not update editor background to light")
        }
        viewModel.setAppearanceTheme(.dark)
        try? await Task.sleep(nanoseconds: 250_000_000)
        guard let darkBg = themedTextView.backgroundColor.usingColorSpace(.sRGB),
              darkBg.redComponent < 0.20 else {
            await failSelfTest("Setting appearanceTheme to .dark did not update editor background to dark")
        }

        // 9. Verify deleting rows in the middle leaves no ghost glyph pixels below the final line
        viewModel.isTextVisible = true
        viewModel.isDirty = false
        try? await Task.sleep(nanoseconds: 150_000_000)

        guard let deletionTextView = findFirstSubview(of: PlantUMLTextView.self, in: contentView) else {
            await failSelfTest("PlantUMLTextView not found for middle-row deletion regression test")
        }

        var testLines = ["@startuml", "title Ghost Line Regression Check"]
        for stepIdx in 1...22 {
            testLines.append("Alice -> Bob : Step \(stepIdx)")
        }
        testLines.append("@enduml")
        let initial25 = testLines.joined(separator: "\n")

        let initRange = NSRange(location: 0, length: (deletionTextView.string as NSString).length)
        guard deletionTextView.shouldChangeText(in: initRange, replacementString: initial25) else {
            await failSelfTest("shouldChangeText refused 25-line diagram setup")
        }
        deletionTextView.textStorage?.replaceCharacters(in: initRange, with: initial25)
        deletionTextView.didChangeText()
        try? await Task.sleep(nanoseconds: 150_000_000)
        mainWindow?.displayIfNeeded()

        let middleBlock = "Alice -> Bob : Step 10\nAlice -> Bob : Step 11\nAlice -> Bob : Step 12\n"
        let midRange = (deletionTextView.string as NSString).range(of: middleBlock)
        guard midRange.location != NSNotFound,
              deletionTextView.shouldChangeText(in: midRange, replacementString: "") else {
            await failSelfTest("Failed locating/deleting middle lines during ghost-glyph check")
        }
        deletionTextView.textStorage?.replaceCharacters(in: midRange, with: "")
        deletionTextView.didChangeText()
        try? await Task.sleep(nanoseconds: 150_000_000)
        mainWindow?.displayIfNeeded()

        guard let lm = deletionTextView.layoutManager,
              let tc = deletionTextView.textContainer else {
            await failSelfTest("Missing layoutManager/textContainer in ghost-glyph check")
        }
        lm.ensureLayout(for: tc)
        let usedRect = lm.usedRect(for: tc)
        let vacatedY = ceil(usedRect.maxY + deletionTextView.textContainerInset.height + 6)
        let checkHeight = min(36.0, max(0.0, deletionTextView.bounds.height - vacatedY))
        guard checkHeight >= 20, deletionTextView.bounds.width > 120 else {
            await failSelfTest("Invalid vacated band geometry: y=\(vacatedY), bounds=\(deletionTextView.bounds)")
        }

        let checkRect = NSRect(x: 0, y: vacatedY, width: deletionTextView.bounds.width, height: checkHeight)
        guard let bitmapRep = deletionTextView.bitmapImageRepForCachingDisplay(in: checkRect) else {
            await failSelfTest("Failed creating bitmapImageRep for vacated rect \(checkRect)")
        }
        deletionTextView.cacheDisplay(in: checkRect, to: bitmapRep)

        guard let bgSample = bitmapRep.colorAt(x: max(0, bitmapRep.pixelsWide - 6), y: max(0, bitmapRep.pixelsHigh - 2))?.usingColorSpace(.sRGB) else {
            await failSelfTest("Unable to sample background color from bitmapRep")
        }
        let maxScanX = min(bitmapRep.pixelsWide, 240)
        for py in stride(from: 0, to: bitmapRep.pixelsHigh, by: 2) {
            for px in stride(from: 4, to: maxScanX, by: 2) {
                if let sample = bitmapRep.colorAt(x: px, y: py)?.usingColorSpace(.sRGB) {
                    let dr = abs(sample.redComponent - bgSample.redComponent)
                    let dg = abs(sample.greenComponent - bgSample.greenComponent)
                    let db = abs(sample.blueComponent - bgSample.blueComponent)
                    if dr > 0.04 || dg > 0.04 || db > 0.04 {
                        await failSelfTest("Detected leftover ghost glyph pixel at (\(px), \(py)) in vacated rect: sample=\(sample) vs bg=\(bgSample)")
                    }
                }
            }
        }

        // 10. Verify safe diagram reload never blanks out the WebView
        guard let canvasWebView = findFirstSubview(of: DiagramCanvasWebView.self, in: contentView) else {
            await failSelfTest("DiagramCanvasWebView not found before reload regression check")
        }
        canvasWebView.reload(nil)
        viewModel.reloadDiagramPreview()
        try? await Task.sleep(nanoseconds: 700_000_000)

        do {
            let reloadJS = "JSON.stringify({ hasSVG: !!document.querySelector('#svg-host svg'), nw: typeof naturalWidth === 'number' ? naturalWidth : 0 })"
            let raw = try await canvasWebView.evaluateJavaScript(reloadJS)
            guard let jsonStr = raw as? String,
                  let data = jsonStr.data(using: .utf8),
                  let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let hasSVG = obj["hasSVG"] as? Bool, hasSVG,
                  let nw = obj["nw"] as? Double, nw > 50 else {
                await failSelfTest("Reload caused blank diagram canvas: \(String(describing: raw))")
            }
        } catch {
            await failSelfTest("WebView evaluation after reload threw: \(error.localizedDescription)")
        }

        // 11. Verify Diagram Right-Click "Go to Code" opens hidden editor and highlights target source line
        guard let goToER = viewModel.templates.first(where: { $0.id == "er" }) else {
            await failSelfTest("ER Diagram template missing during Go-To self-test")
        }
        viewModel.isDirty = false
        viewModel.isDiagramVisible = true
        viewModel.createFromTemplate(goToER)
        try? await Task.sleep(nanoseconds: 900_000_000)

        do {
            let hitRaw = try await canvasWebView.evaluateJavaScript(
                "window.inspectSelectorForTest('#svg-host svg g.entity[data-qualified-name=\"orders\"]')"
            )
            guard let hitJSON = hitRaw as? String,
                  let hitData = hitJSON.data(using: .utf8),
                  let hitContext = try? JSONDecoder().decode(DiagramHitContext.self, from: hitData),
                  let resolvedLoc = viewModel.resolveDiagramHit(hitContext) else {
                await failSelfTest("Failed resolving SVG hit context for entity 'orders': \(String(describing: hitRaw))")
            }

            viewModel.isTextVisible = false
            try? await Task.sleep(nanoseconds: 150_000_000)
            viewModel.navigateToDiagramSource(resolvedLoc)
            try? await Task.sleep(nanoseconds: 350_000_000)

            guard viewModel.isTextVisible,
                  let jumpedTextView = findFirstSubview(of: PlantUMLTextView.self, in: contentView) else {
                await failSelfTest("navigateToDiagramSource did not reveal CodeEditorView")
            }
            let selRange = jumpedTextView.selectedRange()
            let selectedLine = (jumpedTextView.string as NSString).substring(with: selRange)
            guard selectedLine.contains("entity \"orders\"") else {
                await failSelfTest("Expected selection to highlight 'entity \"orders\"', got '\(selectedLine)' (line \(resolvedLoc.line))")
            }
        } catch {
            await failSelfTest("SVG Go-To evaluation threw: \(error.localizedDescription)")
        }

        // 11b. Verify real rightMouseDown event pops up populated StudioDiagramContextMenu
        try? await Task.sleep(nanoseconds: 600_000_000)
        guard let liveCanvasWebView = findFirstSubview(of: DiagramCanvasWebView.self, in: contentView) else {
            await failSelfTest("Live DiagramCanvasWebView missing after Text pane reveal")
        }

        do {
            let rectRaw = try await liveCanvasWebView.evaluateJavaScript(
                """
                (() => {
                    const entity = document.querySelector('#svg-host svg g.entity[data-qualified-name="orders"]');
                    const headerText = entity ? Array.from(entity.querySelectorAll('text')).find(t => (t.textContent || '').trim() === 'orders') : null;
                    const el = headerText || entity;
                    if (!el) return null;
                    const r = el.getBoundingClientRect();
                    return JSON.stringify({ x: r.left + r.width / 2, y: r.top + r.height / 2 });
                })()
                """
            )
            guard let rectStr = rectRaw as? String,
                  let rectData = rectStr.data(using: .utf8),
                  let rectObj = try JSONSerialization.jsonObject(with: rectData) as? [String: Double],
                  let cx = rectObj["x"], let cy = rectObj["y"],
                  let win = mainWindow else {
                await failSelfTest("Failed locating rendered 'orders' entity rect for right-click test: \(String(describing: rectRaw))")
            }

            let viewPt = NSPoint(x: cx, y: liveCanvasWebView.isFlipped ? cy : (liveCanvasWebView.bounds.height - cy))
            let winPt = liveCanvasWebView.convert(viewPt, to: nil)

            liveCanvasWebView.lastOpenedMenuTitles = []
            liveCanvasWebView.autoDismissMenuForSelfTest = true
            defer { liveCanvasWebView.autoDismissMenuForSelfTest = false }

            if let downEv = NSEvent.mouseEvent(
                with: .rightMouseDown,
                location: winPt,
                modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: win.windowNumber,
                context: nil,
                eventNumber: 1,
                clickCount: 1,
                pressure: 1
            ) {
                NSApp.sendEvent(downEv)
            }
            if let upEv = NSEvent.mouseEvent(
                with: .rightMouseUp,
                location: winPt,
                modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime + 0.01,
                windowNumber: win.windowNumber,
                context: nil,
                eventNumber: 1,
                clickCount: 1,
                pressure: 0
            ) {
                NSApp.sendEvent(upEv)
            }

            try? await Task.sleep(nanoseconds: 500_000_000)

            let openedTitles = liveCanvasWebView.lastOpenedMenuTitles
            guard openedTitles.contains(where: { $0.hasPrefix("Go to") && $0.contains("orders") }),
                  openedTitles.contains("Copy JPEG to Clipboard"),
                  openedTitles.contains("Reload Diagram") else {
                await failSelfTest("Right-click StudioDiagramContextMenu items missing or stripped: \(openedTitles)")
            }
        } catch {
            await failSelfTest("Right-click popup self-test threw: \(error.localizedDescription)")
        }

        // 12. Verify Copy JPEG to Clipboard populates isolated NSPasteboard with high-res JPEG & NSImage
        let testPasteboard = NSPasteboard.withUniqueName()
        defer { testPasteboard.releaseGlobally() }
        let copiedOK = await viewModel.copyJPEGToClipboardAsync(into: testPasteboard)
        guard copiedOK else {
            await failSelfTest("copyJPEGToClipboardAsync returned false")
        }
        guard let jpegBytes = testPasteboard.data(forType: NSPasteboard.PasteboardType(UTType.jpeg.identifier)),
              jpegBytes.count > 10_000,
              jpegBytes[0] == 0xFF, jpegBytes[1] == 0xD8, jpegBytes[2] == 0xFF,
              NSImage(pasteboard: testPasteboard) != nil else {
            await failSelfTest("Pasteboard missing valid JPEG image bytes or NSImage representation")
        }

        // 13. Verify BPMN 2.0 workflow: default closed panes, session memory, offline bpmn-js + token simulation, bidirectional sync, and export
        viewModel.isDirty = false
        viewModel.isTextVisible = true
        viewModel.isDiagramVisible = true
        viewModel.isInspectorVisible = true

        guard let bpmnTemplate = viewModel.templates.first(where: { $0.id == "bpmn-process" }),
              let collabTemplate = viewModel.templates.first(where: { $0.id == "bpmn-collaboration" }) else {
            await failSelfTest("Built-in BPMN templates missing")
        }
        let bpmnFileURL = tempWorkspace.appendingPathComponent("order-approval.bpmn")
        let collabFileURL = tempWorkspace.appendingPathComponent("collab.bpmn")
        do {
            try bpmnTemplate.code.write(to: bpmnFileURL, atomically: true, encoding: .utf8)
            try collabTemplate.code.write(to: collabFileURL, atomically: true, encoding: .utf8)
        } catch {
            await failSelfTest("Failed writing BPMN test files: \(error.localizedDescription)")
        }

        // 13a. Default closed Code Editor and Inspector when opening BPMN
        viewModel.openFile(at: bpmnFileURL)
        guard viewModel.documentMode == .bpmn else {
            await failSelfTest("Opening .bpmn file did not switch documentMode to .bpmn")
        }
        guard !viewModel.isTextVisible && !viewModel.isInspectorVisible && viewModel.isDiagramVisible else {
            await failSelfTest("Opening BPMN file should close Code Editor and Inspector by default (text=\(viewModel.isTextVisible), inspector=\(viewModel.isInspectorVisible), diagram=\(viewModel.isDiagramVisible))")
        }
        try? await Task.sleep(nanoseconds: 1_500_000_000)

        guard viewModel.bpmnElementCount >= 5 else {
            await failSelfTest("Expected bpmnElementCount >= 5 in telemetry, got \(viewModel.bpmnElementCount)")
        }

        guard let bpmnWebView = findFirstSubview(of: DiagramCanvasWebView.self, in: contentView) else {
            await failSelfTest("BPMN DiagramCanvasWebView not found in view hierarchy")
        }
        do {
            let stateRaw = try await bpmnWebView.evaluateJavaScript("window.bpmnInspectState()")
            guard let stateStr = stateRaw as? String,
                  let stateData = stateStr.data(using: .utf8),
                  let stateObj = try JSONSerialization.jsonObject(with: stateData) as? [String: Any],
                  let hasSVG = stateObj["hasSVG"] as? Bool, hasSVG,
                  let elCount = stateObj["elementCount"] as? Int, elCount >= 5,
                  let hasToggleMode = stateObj["hasToggleModeControl"] as? Bool, hasToggleMode else {
                await failSelfTest("BPMN modeler / token-simulation did not mount properly: \(String(describing: stateRaw))")
            }
        } catch {
            await failSelfTest("BPMN WebView state evaluation threw: \(error.localizedDescription)")
        }

        // 13b. Session-only pane memory (toggle Text open -> remembered across BPMN files & PlantUML switch, reset on fresh instance)
        viewModel.toggleTextPane()
        guard viewModel.isTextVisible && !viewModel.isInspectorVisible else {
            await failSelfTest("toggleTextPane did not open Text pane in BPMN mode")
        }
        viewModel.openFile(at: collabFileURL)
        try? await Task.sleep(nanoseconds: 500_000_000)
        guard viewModel.isTextVisible && !viewModel.isInspectorVisible else {
            await failSelfTest("Session pane choice was not remembered when opening another BPMN file")
        }
        viewModel.openFile(at: alphaEntry.node.url)
        try? await Task.sleep(nanoseconds: 500_000_000)
        guard viewModel.documentMode == .plantUML && viewModel.isTextVisible && viewModel.isInspectorVisible else {
            await failSelfTest("Switching back to .puml did not restore PlantUML pane visibility")
        }
        viewModel.openFile(at: bpmnFileURL)
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        guard viewModel.documentMode == .bpmn && viewModel.isTextVisible && !viewModel.isInspectorVisible else {
            await failSelfTest("Returning to .bpmn did not remember session Text=open / Inspector=closed")
        }
        guard let activeBPMNWebView = findFirstSubview(of: DiagramCanvasWebView.self, in: contentView) else {
            await failSelfTest("Active BPMN DiagramCanvasWebView not found after returning to .bpmn")
        }

        // Verify simulated app restart resets BPMN pane visibility to closed defaults
        let restartDefaults = UserDefaults(suiteName: "com.topograph.selftest.bpmnreset.\(UUID().uuidString)")!
        let restartVM = StudioViewModel(
            templateStore: persistStore,
            userDefaults: restartDefaults,
            renderService: sharedRenderService,
            shouldRestoreWorkspaceOnLaunch: false
        )
        restartVM.openFile(at: bpmnFileURL)
        let restartText = restartVM.isTextVisible
        let restartInspector = restartVM.isInspectorVisible
        await restartVM.shutdownAsync(terminateRenderService: false)
        restartDefaults.removePersistentDomain(forName: restartDefaults.description)
        guard !restartText && !restartInspector else {
            await failSelfTest("Fresh StudioViewModel did not reset BPMN panes to closed defaults on restart")
        }

        // 13c. XML -> Canvas edit, plus invalid XML guard
        let xmlEdited = bpmnTemplate.code.replacingOccurrences(of: "Review Order", with: "Audit Order")
        viewModel.updateCodeFromEditor(xmlEdited)
        try? await Task.sleep(nanoseconds: 650_000_000)
        guard viewModel.syntaxError == nil else {
            await failSelfTest("Valid BPMN XML edit produced unexpected syntaxError: \(String(describing: viewModel.syntaxError))")
        }

        let brokenXML = xmlEdited.replacingOccurrences(of: "</bpmn:definitions>", with: "<broken")
        viewModel.updateCodeFromEditor(brokenXML)
        try? await Task.sleep(nanoseconds: 450_000_000)
        guard viewModel.syntaxError != nil else {
            await failSelfTest("Malformed BPMN XML did not produce syntaxError")
        }

        // Restore valid XML before testing Canvas -> XML sync
        viewModel.updateCodeFromEditor(xmlEdited)
        try? await Task.sleep(nanoseconds: 650_000_000)
        guard viewModel.syntaxError == nil else {
            await failSelfTest("Restoring valid BPMN XML did not clear syntaxError")
        }

        // 13d. Canvas -> XML bidirectional sync via modeling API
        do {
            _ = try await activeBPMNWebView.evaluateJavaScript("window.bpmnTestMutateFirstTask('Visual Canvas Task')")
        } catch {
            await failSelfTest("bpmnTestMutateFirstTask threw: \(error.localizedDescription)")
        }
        try? await Task.sleep(nanoseconds: 600_000_000)
        guard viewModel.sourceCode.contains("Visual Canvas Task"), viewModel.isDirty else {
            await failSelfTest("Canvas edit did not propagate back to XML sourceCode / dirty state")
        }

        // 13e. Token Simulation ("run marbles") without mutating XML
        viewModel.saveAllDocuments()
        viewModel.isDirty = false
        let xmlBeforeSim = viewModel.sourceCode

        viewModel.toggleBPMNSimulation()
        try? await Task.sleep(nanoseconds: 400_000_000)
        guard viewModel.isBPMNSimulationActive else {
            await failSelfTest("toggleBPMNSimulation did not activate simulation mode")
        }

        do {
            let simRaw = try await activeBPMNWebView.callAsyncJavaScript(
                "return await window.bpmnTestRunSimulation();",
                arguments: [:],
                in: nil,
                contentWorld: .page
            )
            guard let simStr = simRaw as? String,
                  let simData = simStr.data(using: .utf8),
                  let simObj = try JSONSerialization.jsonObject(with: simData) as? [String: Any],
                  let simActive = simObj["active"] as? Bool, simActive,
                  let triggered = simObj["triggered"] as? Bool, triggered,
                  let logEntries = simObj["logEntries"] as? Int,
                  let tokenEls = simObj["tokenEls"] as? Int,
                  (logEntries >= 1 || tokenEls >= 1) else {
                await failSelfTest("BPMN token simulation did not run marbles: \(String(describing: simRaw))")
            }
        } catch {
            await failSelfTest("bpmnTestRunSimulation threw: \(error.localizedDescription)")
        }

        guard !viewModel.isDirty && viewModel.sourceCode == xmlBeforeSim else {
            await failSelfTest("Token simulation unexpectedly mutated BPMN XML or marked file dirty")
        }

        viewModel.toggleBPMNSimulation()
        try? await Task.sleep(nanoseconds: 350_000_000)
        guard !viewModel.isBPMNSimulationActive else {
            await failSelfTest("toggleBPMNSimulation did not stop simulation mode")
        }

        // 13f. BPMN SVG / PNG / JPEG Clipboard export
        do {
            let svgBytes = try await viewModel.exportCurrentDiagramSVG()
            let svgStr = String(data: svgBytes, encoding: .utf8) ?? ""
            guard svgStr.contains("<svg"), svgStr.contains("Visual"), svgStr.contains("Task") else {
                await failSelfTest("BPMN SVG export missing updated label")
            }
            let pngBytes = try await viewModel.exportCurrentDiagramPNG(scaleMultiplier: 2.0)
            guard pngBytes.count > 1_000, pngBytes[0] == 0x89, pngBytes[1] == 0x50 else {
                await failSelfTest("BPMN PNG export produced invalid PNG header/size")
            }
        } catch {
            await failSelfTest("BPMN SVG/PNG export threw: \(error.localizedDescription)")
        }

        let bpmnPasteboard = NSPasteboard.withUniqueName()
        defer { bpmnPasteboard.releaseGlobally() }
        let bpmnCopiedOK = await viewModel.copyJPEGToClipboardAsync(into: bpmnPasteboard)
        guard bpmnCopiedOK else {
            await failSelfTest("copyJPEGToClipboardAsync failed for BPMN diagram")
        }
        guard let bpmnJPEGBytes = bpmnPasteboard.data(forType: NSPasteboard.PasteboardType(UTType.jpeg.identifier)),
              bpmnJPEGBytes.count > 5_000,
              bpmnJPEGBytes[0] == 0xFF, bpmnJPEGBytes[1] == 0xD8, bpmnJPEGBytes[2] == 0xFF else {
            await failSelfTest("BPMN clipboard JPEG bytes invalid")
        }

        // 13g. Switch back to .puml cleanly
        viewModel.saveAllDocuments()
        viewModel.isDirty = false
        viewModel.openFile(at: alphaEntry.node.url)
        try? await Task.sleep(nanoseconds: 600_000_000)
        guard viewModel.documentMode == .plantUML else {
            await failSelfTest("Switching back to alpha.puml did not restore .plantUML mode")
        }

        // 13h. BPMN <callActivity> cross-file drill-down navigation, simulation guard, back/forward history & missing target banner
        let callParentURL = tempWorkspace.appendingPathComponent("parent-call.bpmn")
        let callChildURL = tempWorkspace.appendingPathComponent("sub/child-target.bpmn")
        let callParentXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <bpmn:definitions xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
                          xmlns:bpmn="http://www.omg.org/spec/BPMN/20100524/MODEL"
                          xmlns:bpmndi="http://www.omg.org/spec/BPMN/20100524/DI"
                          xmlns:dc="http://www.omg.org/spec/DD/20100524/DC"
                          xmlns:di="http://www.omg.org/spec/DD/20100524/DI"
                          id="Defs_CallParent"
                          targetNamespace="http://topograph.app/bpmn">
          <bpmn:process id="Process_CallParent" name="Parent Flow" isExecutable="false">
            <bpmn:startEvent id="Start_CallParent">
              <bpmn:outgoing>Flow_P1</bpmn:outgoing>
            </bpmn:startEvent>
            <bpmn:callActivity id="Call_Valid" name="Run Child Flow" calledElement="Process_ChildTarget">
              <bpmn:incoming>Flow_P1</bpmn:incoming>
              <bpmn:outgoing>Flow_P2</bpmn:outgoing>
            </bpmn:callActivity>
            <bpmn:callActivity id="Call_Missing" name="Broken Call" calledElement="Process_DoesNotExist">
              <bpmn:incoming>Flow_P2</bpmn:incoming>
              <bpmn:outgoing>Flow_P3</bpmn:outgoing>
            </bpmn:callActivity>
            <bpmn:endEvent id="End_CallParent">
              <bpmn:incoming>Flow_P3</bpmn:incoming>
            </bpmn:endEvent>
            <bpmn:sequenceFlow id="Flow_P1" sourceRef="Start_CallParent" targetRef="Call_Valid" />
            <bpmn:sequenceFlow id="Flow_P2" sourceRef="Call_Valid" targetRef="Call_Missing" />
            <bpmn:sequenceFlow id="Flow_P3" sourceRef="Call_Missing" targetRef="End_CallParent" />
          </bpmn:process>
          <bpmndi:BPMNDiagram id="BPMNDiagram_CallParent">
            <bpmndi:BPMNPlane id="BPMNPlane_CallParent" bpmnElement="Process_CallParent">
              <bpmndi:BPMNShape id="Start_CallParent_di" bpmnElement="Start_CallParent">
                <dc:Bounds x="140" y="102" width="36" height="36" />
              </bpmndi:BPMNShape>
              <bpmndi:BPMNShape id="Call_Valid_di" bpmnElement="Call_Valid">
                <dc:Bounds x="230" y="80" width="120" height="80" />
              </bpmndi:BPMNShape>
              <bpmndi:BPMNShape id="Call_Missing_di" bpmnElement="Call_Missing">
                <dc:Bounds x="400" y="80" width="120" height="80" />
              </bpmndi:BPMNShape>
              <bpmndi:BPMNShape id="End_CallParent_di" bpmnElement="End_CallParent">
                <dc:Bounds x="572" y="102" width="36" height="36" />
              </bpmndi:BPMNShape>
              <bpmndi:BPMNEdge id="Flow_P1_di" bpmnElement="Flow_P1">
                <di:waypoint x="176" y="120" />
                <di:waypoint x="230" y="120" />
              </bpmndi:BPMNEdge>
              <bpmndi:BPMNEdge id="Flow_P2_di" bpmnElement="Flow_P2">
                <di:waypoint x="350" y="120" />
                <di:waypoint x="400" y="120" />
              </bpmndi:BPMNEdge>
              <bpmndi:BPMNEdge id="Flow_P3_di" bpmnElement="Flow_P3">
                <di:waypoint x="520" y="120" />
                <di:waypoint x="572" y="120" />
              </bpmndi:BPMNEdge>
            </bpmndi:BPMNPlane>
          </bpmndi:BPMNDiagram>
        </bpmn:definitions>
        """
        let callChildXML = TemplateStore.blankBPMNTemplateCode
            .replacingOccurrences(of: "id=\"Process_1\"", with: "id=\"Process_ChildTarget\" name=\"Child Target Process\"")

        do {
            try callParentXML.write(to: callParentURL, atomically: true, encoding: .utf8)
            try callChildXML.write(to: callChildURL, atomically: true, encoding: .utf8)
        } catch {
            await failSelfTest("Failed writing BPMN callActivity test files: \(error.localizedDescription)")
        }

        viewModel.refreshWorkspaceTree(silent: true)
        try? await Task.sleep(nanoseconds: 450_000_000)

        guard let indexedChild = viewModel.workspaceScanResult?.bpmnProcessIndex["Process_ChildTarget"]?.first,
              indexedChild.canonicalPath == WorkspaceScanner.canonicalPath(for: callChildURL) else {
            await failSelfTest("Workspace BPMN process index missed Process_ChildTarget")
        }

        viewModel.openFile(at: callParentURL)
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        guard let callWebView = findFirstSubview(of: DiagramCanvasWebView.self, in: contentView) else {
            await failSelfTest("BPMN WebView missing during callActivity test")
        }

        do {
            let inspectRaw = try await callWebView.evaluateJavaScript("window.bpmnTestInspectCallActivities()")
            guard let inspectStr = inspectRaw as? String,
                  let inspectData = inspectStr.data(using: .utf8),
                  let inspectObj = try JSONSerialization.jsonObject(with: inspectData) as? [String: Any],
                  let overlayCount = inspectObj["overlayCount"] as? Int, overlayCount == 2 else {
                await failSelfTest("Expected 2 callActivity drill-down overlays, got: \(String(describing: inspectRaw))")
            }

            // While Token Simulation is active, double-clicking Call_Valid must stay in simulator
            viewModel.toggleBPMNSimulation()
            try? await Task.sleep(nanoseconds: 250_000_000)
            _ = try await callWebView.evaluateJavaScript("window.bpmnTestTriggerCallActivity('Call_Valid')")
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard viewModel.currentFileURL?.lastPathComponent == "parent-call.bpmn",
                  !viewModel.canNavigateBack else {
                await failSelfTest("CallActivity double-click navigated away while Token Simulation was active")
            }

            // Stop simulation -> double-click Call_Valid navigates to sub/child-target.bpmn
            viewModel.toggleBPMNSimulation()
            try? await Task.sleep(nanoseconds: 250_000_000)
            _ = try await callWebView.evaluateJavaScript("window.bpmnTestTriggerCallActivity('Call_Valid')")
            try? await Task.sleep(nanoseconds: 650_000_000)
            guard viewModel.currentFileURL?.lastPathComponent == "child-target.bpmn",
                  viewModel.canNavigateBack,
                  viewModel.navigationBackEntry?.fileName == "parent-call.bpmn" else {
                await failSelfTest("CallActivity double-click did not navigate to child-target.bpmn (current=\(String(describing: viewModel.currentFileURL?.lastPathComponent)))")
            }

            // Navigate Back & Forward
            viewModel.navigateBack()
            try? await Task.sleep(nanoseconds: 650_000_000)
            guard viewModel.currentFileURL?.lastPathComponent == "parent-call.bpmn",
                  viewModel.canNavigateForward,
                  !viewModel.canNavigateBack else {
                await failSelfTest("navigateBack did not return to parent-call.bpmn")
            }

            viewModel.navigateForward()
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard viewModel.currentFileURL?.lastPathComponent == "child-target.bpmn" else {
                await failSelfTest("navigateForward did not return to child-target.bpmn")
            }

            viewModel.navigateBack()
            try? await Task.sleep(nanoseconds: 650_000_000)

            // Trigger missing calledElement -> stay on file & show clean error state
            _ = try await callWebView.evaluateJavaScript("window.bpmnTestTriggerCallActivity('Call_Missing')")
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard viewModel.currentFileURL?.lastPathComponent == "parent-call.bpmn",
                  viewModel.callActivityNavigationError?.calledElement == "Process_DoesNotExist" else {
                await failSelfTest("Missing calledElement did not surface callActivityNavigationError")
            }
            viewModel.dismissCallActivityNavigationError()
        } catch {
            await failSelfTest("CallActivity self-test JS evaluation threw: \(error.localizedDescription)")
        }

        viewModel.isDirty = false
        viewModel.openFile(at: alphaEntry.node.url)
        try? await Task.sleep(nanoseconds: 500_000_000)

        // 14. Verify appearance theme cycle (Dark -> System -> Light -> Dark)
        viewModel.setAppearanceTheme(.dark)
        viewModel.toggleAppearanceTheme()
        try? await Task.sleep(nanoseconds: 150_000_000)
        guard viewModel.appearanceTheme == .system else {
            await failSelfTest("toggleAppearanceTheme did not cycle .dark -> .system")
        }
        viewModel.toggleAppearanceTheme()
        try? await Task.sleep(nanoseconds: 150_000_000)
        guard viewModel.appearanceTheme == .light else {
            await failSelfTest("toggleAppearanceTheme did not cycle .system -> .light")
        }
        viewModel.toggleAppearanceTheme()
        try? await Task.sleep(nanoseconds: 150_000_000)
        guard viewModel.appearanceTheme == .dark else {
            await failSelfTest("toggleAppearanceTheme did not cycle .light -> .dark")
        }

        // 15. Verify workspace files/folders navigation: expand/collapse all, locate active file, keyboard tree nav, Quick Open, and create/rename/trash
        viewModel.collapseAllFolders()
        guard viewModel.expandedFolderPaths.isEmpty else {
            await failSelfTest("collapseAllFolders did not clear expandedFolderPaths")
        }
        viewModel.expandAllFolders()
        guard !viewModel.expandedFolderPaths.isEmpty else {
            await failSelfTest("expandAllFolders did not expand workspace folders")
        }
        viewModel.collapseAllFolders()
        viewModel.openFile(at: betaEntry.node.url)
        try? await Task.sleep(nanoseconds: 250_000_000)
        viewModel.locateActiveFileInSidebar()
        guard viewModel.focusedTreeEntryID == betaEntry.id,
              viewModel.visibleWorkspaceEntries.contains(where: { $0.id == betaEntry.id }) else {
            await failSelfTest("locateActiveFileInSidebar did not expand and focus beta.puml")
        }

        // Keyboard tree navigation: ascend from beta.puml to 'sub', collapse, re-expand, descend, and activate
        let subID = WorkspaceScanner.canonicalPath(for: betaEntry.node.url.deletingLastPathComponent())
        viewModel.collapseOrAscendFocusedTreeEntry()
        guard viewModel.focusedTreeEntryID == subID else {
            await failSelfTest("collapseOrAscendFocusedTreeEntry did not ascend to 'sub' folder")
        }
        viewModel.collapseOrAscendFocusedTreeEntry()
        guard !viewModel.expandedFolderPaths.contains(subID) else {
            await failSelfTest("collapseOrAscendFocusedTreeEntry did not collapse expanded 'sub' folder")
        }
        viewModel.expandOrDescendFocusedTreeEntry()
        guard viewModel.expandedFolderPaths.contains(subID) else {
            await failSelfTest("expandOrDescendFocusedTreeEntry did not re-expand 'sub' folder")
        }
        viewModel.expandOrDescendFocusedTreeEntry()
        guard viewModel.focusedTreeEntryID == betaEntry.id else {
            await failSelfTest("expandOrDescendFocusedTreeEntry did not descend into beta.puml")
        }
        viewModel.moveTreeSelection(delta: -1)
        guard viewModel.focusedTreeEntryID == subID else {
            await failSelfTest("moveTreeSelection(-1) did not move up to 'sub'")
        }

        // Breadcrumbs & Quick Open
        guard viewModel.activeFileBreadcrumbs.map(\.name).suffix(2) == ["sub", "beta.puml"] else {
            await failSelfTest("activeFileBreadcrumbs mismatch: \(viewModel.activeFileBreadcrumbs.map(\.name))")
        }
        viewModel.openQuickOpen()
        guard viewModel.isQuickOpenPresented else {
            await failSelfTest("openQuickOpen did not present Quick Open sheet")
        }
        viewModel.isQuickOpenPresented = false
        if let scan = viewModel.workspaceScanResult {
            let quickHits = WorkspaceScanner.quickOpenMatches(root: scan.rootNode, query: "order")
            guard quickHits.contains(where: { $0.node.name == "order-approval.bpmn" }) else {
                await failSelfTest("Quick Open query 'order' missed order-approval.bpmn")
            }
        }

        // Folder creation, file rename (with unsaved buffer + mode migration), and safe move to Trash
        do {
            let createdDir = try viewModel.createFolder(named: "nested-flows", inside: tempWorkspace)
            let draftURL = createdDir.appendingPathComponent("draft.xml")
            try bpmnTemplate.code.write(to: draftURL, atomically: true, encoding: .utf8)
            viewModel.openFile(at: draftURL)
            try? await Task.sleep(nanoseconds: 250_000_000)
            viewModel.updateCodeFromEditor(bpmnTemplate.code.replacingOccurrences(of: "Review Order", with: "Renamed Flow Task"))
            guard viewModel.isDirty else {
                await failSelfTest("Edited draft.xml should be dirty before rename")
            }
            let renamedURL = try viewModel.renameItem(at: draftURL, to: "renamed-flow.bpmn")
            guard viewModel.currentFileURL == renamedURL,
                  viewModel.documentMode == .bpmn,
                  viewModel.hasUnsavedChanges(forCanonicalPath: WorkspaceScanner.canonicalPath(for: renamedURL)) else {
                await failSelfTest("renameItem did not migrate active file URL / unsaved buffer / BPMN mode")
            }
            let trashedDir = try viewModel.trashItem(at: createdDir)
            if let trashedDir {
                try? FileManager.default.removeItem(at: trashedDir)
            }
            guard viewModel.currentFileURL == nil && !viewModel.isDirty else {
                await failSelfTest("trashItem did not detach active deleted document")
            }
        } catch {
            await failSelfTest("Sidebar folder/file management check threw: \(error.localizedDescription)")
        }

        // 16. Verify Compare Mode Overlay (PlantUML Unified + Fallback + Lenses + BPMN Semantic Overlay)
        viewModel.isDirty = false
        viewModel.createBlankDiagram()
        try? await Task.sleep(nanoseconds: 250_000_000)
        let seqBase = "@startuml\nparticipant Client\nparticipant Gateway\nClient -> Gateway : POST /orders\n@enduml"
        let seqTarget = "@startuml\nparticipant Client\nparticipant Gateway\nparticipant Billing\nClient -> Gateway : POST /orders (v2)\nGateway -> Billing : Reserve\n@enduml"
        viewModel.updateCodeFromEditor(seqTarget)
        try? await Task.sleep(nanoseconds: 250_000_000)
        viewModel.startCompareWithPastedSnapshot(source: seqBase, label: "Base Seq")
        try? await Task.sleep(nanoseconds: 1_800_000_000)

        guard viewModel.isCompareModeActive,
              let seqReport = viewModel.compareReport,
              seqReport.strategy == .plantUmlUnifiedGraph,
              seqReport.counts.added == 2,
              seqReport.counts.modified == 1 else {
            await failSelfTest("PlantUML Compare Mode failed: report=\(String(describing: viewModel.compareReport)) err=\(String(describing: viewModel.compareErrorMessage))")
        }

        if let cmpWebView = findFirstSubview(of: WKWebView.self, in: contentView) {
            let rawCmp = try? await cmpWebView.evaluateJavaScript("window.inspectCompareState()")
            guard let jsonStr = rawCmp as? String,
                  let data = jsonStr.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  obj["ready"] as? Bool == true,
                  obj["hasSvg"] as? Bool == true,
                  obj["strategy"] as? String == "plantUmlUnifiedGraph" else {
                await failSelfTest("Compare WebView inspection failed for PlantUML unified graph: \(String(describing: rawCmp))")
            }

            viewModel.compareLens = .onion
            try? await Task.sleep(nanoseconds: 350_000_000)
            let rawOnion = try? await cmpWebView.evaluateJavaScript("window.inspectCompareState()")
            guard let onionStr = rawOnion as? String, onionStr.contains("\"lens\":\"onion\"") else {
                await failSelfTest("Compare WebView did not switch to onion lens: \(String(describing: rawOnion))")
            }

            viewModel.compareLens = .swipe
            try? await Task.sleep(nanoseconds: 300_000_000)
            viewModel.compareLens = .split
            try? await Task.sleep(nanoseconds: 350_000_000)
            viewModel.compareLens = .diff
            try? await Task.sleep(nanoseconds: 300_000_000)

            // Verify PlantUML SVG Overlay fallback renders cleanly when toggled on an autonumber sequence
            viewModel.setComparePreferUnifiedPlantUML(false)
            try? await Task.sleep(nanoseconds: 700_000_000)
            let rawOverlay = try? await cmpWebView.evaluateJavaScript("window.inspectCompareState()")
            guard let ovStr = rawOverlay as? String, ovStr.contains("\"strategy\":\"plantUmlSvgOverlay\""), ovStr.contains("\"hasSvg\":true") else {
                await failSelfTest("Compare WebView did not switch cleanly to SVG Overlay: \(String(describing: rawOverlay))")
            }
            viewModel.setComparePreferUnifiedPlantUML(true)
            try? await Task.sleep(nanoseconds: 500_000_000)
        } else {
            await failSelfTest("Compare WKWebView not found in view hierarchy")
        }

        // Enterprise sequence diagram with database + autonumber + divider + note...end note
        viewModel.exitCompareMode()
        let entSeqBase = """
        @startuml
        autonumber
        actor "Client" as Client
        participant "Back" as Back
        database "Redis" as Redis
        database "Oracle" as Oracle
        == Section 1 ==
        Client -> Back : POST /accounts
        Back -> Redis : Read Cache
        Back -> Oracle : Read DB
        note over Client, Oracle #FEF9C3
          Note line 1
          Note line 2
        end note
        @enduml
        """
        let entSeqTarget = """
        @startuml
        autonumber
        actor "Client" as Client
        participant "Back" as Back
        database "Redis" as Redis
        database "Oracle" as Oracle
        == Section 1 ==
        Client -> Back : POST /accounts
        Back -> Oracle : Read DB
        note over Client, Oracle #FEF9C3
          Note line 1
          Note line 2
        end note
        @enduml
        """
        viewModel.updateCodeFromEditor(entSeqTarget)
        try? await Task.sleep(nanoseconds: 250_000_000)
        viewModel.startCompareWithPastedSnapshot(source: entSeqBase, label: "Enterprise Seq Base")
        try? await Task.sleep(nanoseconds: 1_800_000_000)
        guard viewModel.isCompareModeActive,
              let entReport = viewModel.compareReport,
              entReport.strategy == .plantUmlUnifiedGraph,
              entReport.counts.removed == 1,
              entReport.counts.added == 0,
              entReport.counts.modified == 0 else {
            await failSelfTest("Enterprise sequence unified compare failed: report=\(String(describing: viewModel.compareReport)) err=\(String(describing: viewModel.compareErrorMessage))")
        }

        // PlantUML Fallback Compare (@startmindmap -> plantUmlSvgOverlay)
        viewModel.exitCompareMode()
        let mmBase = "@startmindmap\n* Root\n** Alpha\n@endmindmap"
        let mmTarget = "@startmindmap\n* Root\n** Alpha\n** Beta\n@endmindmap"
        viewModel.updateCodeFromEditor(mmTarget)
        try? await Task.sleep(nanoseconds: 250_000_000)
        viewModel.startCompareWithPastedSnapshot(source: mmBase, label: "Mindmap Base")
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        guard viewModel.compareReport?.strategy == .plantUmlSvgOverlay else {
            await failSelfTest("Mindmap compare did not fall back to plantUmlSvgOverlay: \(String(describing: viewModel.compareReport?.strategy))")
        }
        viewModel.exitCompareMode()

        // BPMN Compare Overlay + Global Alignment
        let bpmnBase = """
        <?xml version="1.0" encoding="UTF-8"?>
        <bpmn:definitions xmlns:bpmn="http://www.omg.org/spec/BPMN/20100524/MODEL" xmlns:bpmndi="http://www.omg.org/spec/BPMN/20100524/DI" xmlns:dc="http://www.omg.org/spec/DD/20100524/DC" id="D1">
          <bpmn:process id="P1" isExecutable="false">
            <bpmn:startEvent id="Start_1" name="Start" />
            <bpmn:task id="Task_1" name="Review" />
            <bpmn:task id="Task_Old" name="Legacy" />
          </bpmn:process>
          <bpmndi:BPMNDiagram id="BD1">
            <bpmndi:BPMNPlane id="BP1" bpmnElement="P1">
              <bpmndi:BPMNShape id="S1" bpmnElement="Start_1"><dc:Bounds x="100" y="100" width="36" height="36" /></bpmndi:BPMNShape>
              <bpmndi:BPMNShape id="T1" bpmnElement="Task_1"><dc:Bounds x="200" y="80" width="100" height="80" /></bpmndi:BPMNShape>
              <bpmndi:BPMNShape id="TO" bpmnElement="Task_Old"><dc:Bounds x="360" y="80" width="100" height="80" /></bpmndi:BPMNShape>
            </bpmndi:BPMNPlane>
          </bpmndi:BPMNDiagram>
        </bpmn:definitions>
        """
        let bpmnTarget = """
        <?xml version="1.0" encoding="UTF-8"?>
        <bpmn:definitions xmlns:bpmn="http://www.omg.org/spec/BPMN/20100524/MODEL" xmlns:bpmndi="http://www.omg.org/spec/BPMN/20100524/DI" xmlns:dc="http://www.omg.org/spec/DD/20100524/DC" id="D1">
          <bpmn:process id="P1" isExecutable="false">
            <bpmn:startEvent id="Start_1" name="Start" />
            <bpmn:task id="Task_1" name="Review V2" />
            <bpmn:serviceTask id="Task_New" name="Notify" />
          </bpmn:process>
          <bpmndi:BPMNDiagram id="BD1">
            <bpmndi:BPMNPlane id="BP1" bpmnElement="P1">
              <bpmndi:BPMNShape id="S1" bpmnElement="Start_1"><dc:Bounds x="200" y="160" width="36" height="36" /></bpmndi:BPMNShape>
              <bpmndi:BPMNShape id="T1" bpmnElement="Task_1"><dc:Bounds x="300" y="140" width="100" height="80" /></bpmndi:BPMNShape>
              <bpmndi:BPMNShape id="TN" bpmnElement="Task_New"><dc:Bounds x="460" y="140" width="100" height="80" /></bpmndi:BPMNShape>
            </bpmndi:BPMNPlane>
          </bpmndi:BPMNDiagram>
        </bpmn:definitions>
        """
        viewModel.isDirty = false
        viewModel.createBlankBPMNDiagram()
        try? await Task.sleep(nanoseconds: 250_000_000)
        viewModel.updateCodeFromEditor(bpmnTarget)
        try? await Task.sleep(nanoseconds: 350_000_000)
        viewModel.startCompareWithPastedSnapshot(source: bpmnBase, label: "BPMN Base")
        try? await Task.sleep(nanoseconds: 1_500_000_000)

        guard viewModel.isCompareModeActive,
              let bpmnReport = viewModel.compareReport,
              bpmnReport.strategy == .bpmnSemanticOverlay,
              bpmnReport.alignOffsetX == 100,
              bpmnReport.alignOffsetY == 60,
              bpmnReport.counts.added == 1,
              bpmnReport.counts.removed == 1,
              bpmnReport.counts.modified == 1 else {
            await failSelfTest("BPMN Compare Mode failed: report=\(String(describing: viewModel.compareReport))")
        }

        if let bpmnCmpWebView = findFirstSubview(of: WKWebView.self, in: contentView) {
            let rawBpmn = try? await bpmnCmpWebView.evaluateJavaScript("window.inspectCompareState()")
            guard let jsonStr = rawBpmn as? String,
                  let data = jsonStr.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  obj["ready"] as? Bool == true,
                  obj["hasSvg"] as? Bool == true,
                  (obj["diffNodeCount"] as? Int ?? 0) > 0 else {
                await failSelfTest("BPMN Compare WebView inspection failed: \(String(describing: rawBpmn))")
            }
        }
        viewModel.exitCompareMode()
        guard !viewModel.isCompareModeActive else {
            await failSelfTest("exitCompareMode did not reset isCompareModeActive")
        }

        // 17. Verify IDE Git Integration (working changes, commit history, HEAD & commit diff overlays)
        viewModel.isDirty = false
        let gitWorkspace = FileManager.default.temporaryDirectory
            .appendingPathComponent("TopographGitSelfTest-\(UUID().uuidString)", isDirectory: true)
        defer {
            try? FileManager.default.removeItem(at: gitWorkspace)
        }
        do {
            try FileManager.default.createDirectory(at: gitWorkspace, withIntermediateDirectories: true)
            func runGit(_ args: [String]) throws {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
                p.arguments = args
                p.currentDirectoryURL = gitWorkspace
                try p.run()
                p.waitUntilExit()
                guard p.terminationStatus == 0 else {
                    throw NSError(domain: "GitSelfTest", code: Int(p.terminationStatus), userInfo: [NSLocalizedDescriptionKey: "git \(args.joined(separator: " ")) failed"])
                }
            }

            try runGit(["init"])
            try runGit(["config", "user.name", "Topograph SelfTest"])
            try runGit(["config", "user.email", "selftest@topograph.local"])

            let serviceFile = gitWorkspace.appendingPathComponent("service.puml")
            let v1 = "@startuml\nparticipant Client\nparticipant API\nClient -> API : Request\n@enduml\n"
            let v2 = "@startuml\nparticipant Client\nparticipant API\nparticipant Worker\nClient -> API : Request\nAPI -> Worker : Enqueue\n@enduml\n"
            let v3 = "@startuml\nparticipant Client\nparticipant API\nparticipant Worker\nClient -> API : Request v3\nAPI -> Worker : Enqueue\n@enduml\n"

            try v1.write(to: serviceFile, atomically: true, encoding: .utf8)
            try runGit(["add", "."])
            try runGit(["commit", "-m", "Initial service flow"])

            try v2.write(to: serviceFile, atomically: true, encoding: .utf8)
            try runGit(["add", "."])
            try runGit(["commit", "-m", "Add async Worker"])

            try v3.write(to: serviceFile, atomically: true, encoding: .utf8)

            viewModel.openFolder(at: gitWorkspace, autoSelectFirstDiagramIfCleanUntitled: true)
            for _ in 0..<50 {
                if viewModel.isGitRepository
                    && !viewModel.isLoadingGit
                    && !viewModel.isLoadingActiveFileCommits
                    && !viewModel.activeFileGitCommits.isEmpty {
                    break
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }

            guard viewModel.isGitRepository,
                  viewModel.gitSnapshot.recentCommits.count == 2,
                  viewModel.effectiveGitChanges.contains(where: { $0.fileName == "service.puml" && $0.effectiveStatus == .modified }),
                  !viewModel.activeFileGitCommits.isEmpty else {
                await failSelfTest("Git inspection failed in self-test: isRepo=\(viewModel.isGitRepository) isLoadingGit=\(viewModel.isLoadingGit) commits=\(viewModel.gitSnapshot.recentCommits.count) changes=\(viewModel.effectiveGitChanges.count) fileCommits=\(viewModel.activeFileGitCommits.count)")
            }

            viewModel.showGitSidebarTab()
            guard viewModel.sidebarTab == .git && viewModel.isSidebarVisible else {
                await failSelfTest("showGitSidebarTab did not switch to Git tab")
            }

            viewModel.compareActiveWithGitHead()
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard viewModel.isCompareModeActive,
                  viewModel.compareBaseDescriptor?.kind == .gitRevision,
                  let headReport = viewModel.compareReport,
                  headReport.counts.totalChanges > 0 else {
                await failSelfTest("compareActiveWithGitHead failed: active=\(viewModel.isCompareModeActive) report=\(String(describing: viewModel.compareReport))")
            }

            let latestCommit = viewModel.gitSnapshot.recentCommits[0]
            viewModel.toggleGitCommitExpanded(latestCommit.hash)
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard let commitFiles = viewModel.gitCommitFilesCache[latestCommit.hash],
                  let targetFile = commitFiles.first(where: { $0.relativePath == "service.puml" }) else {
                await failSelfTest("Expanding commit did not load service.puml in gitCommitFilesCache")
            }

            viewModel.compareCommitFileDiff(commit: latestCommit, file: targetFile)
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard viewModel.isCompareModeActive,
                  let commitDiffReport = viewModel.compareReport,
                  commitDiffReport.counts.added >= 2 else {
                await failSelfTest("compareCommitFileDiff failed: report=\(String(describing: viewModel.compareReport))")
            }
            viewModel.exitCompareMode()
            viewModel.isDirty = false
        } catch {
            await failSelfTest("Step 17 Git integration self-test threw: \(error.localizedDescription)")
        }

        // 18. Verify Whiteboard (.drawio) canvas mount, canvas-to-XML sync, and SVG export
        let wbFileURL = tempWorkspace.appendingPathComponent("architecture.drawio")
        do {
            try WhiteboardSupport.starterArchitectureXML.write(to: wbFileURL, atomically: true, encoding: .utf8)
        } catch {
            await failSelfTest("Failed writing .drawio self-test file: \(error.localizedDescription)")
        }
        viewModel.isDirty = false
        viewModel.openFile(at: wbFileURL)
        guard viewModel.documentMode == .whiteboard else {
            await failSelfTest("Opening .drawio file did not switch documentMode to .whiteboard")
        }
        try? await Task.sleep(nanoseconds: 1_200_000_000)

        guard let wbWebView = findFirstSubview(of: DiagramCanvasWebView.self, in: contentView) else {
            await failSelfTest("Whiteboard DiagramCanvasWebView not found in view hierarchy")
        }
        do {
            let wbStateRaw = try await wbWebView.evaluateJavaScript("window.whiteboardInspectState()")
            guard let wbStr = wbStateRaw as? String,
                  let wbData = wbStr.data(using: .utf8),
                  let wbObj = try JSONSerialization.jsonObject(with: wbData) as? [String: Any],
                  wbObj["hasSVG"] as? Bool == true,
                  wbObj["hasSquishedText"] as? Bool == false,
                  (wbObj["elementCount"] as? Int ?? 0) >= 8 else {
                await failSelfTest("Whiteboard WebView did not mount items cleanly: \(String(describing: wbStateRaw))")
            }

            let addedID = try await wbWebView.evaluateJavaScript("window.whiteboardAddItemForTest('rounded')") as? String
            guard let addedID, !addedID.isEmpty else {
                await failSelfTest("whiteboardAddItemForTest failed to add shape")
            }
            try? await Task.sleep(nanoseconds: 350_000_000)

            let editedOk = try await wbWebView.evaluateJavaScript("window.whiteboardTestDoubleClickEdit('\(addedID)', 'Edited Node Label')") as? Bool
            guard editedOk == true else {
                await failSelfTest("Whiteboard inline double-click text edit failed")
            }
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard viewModel.isDirty,
                  viewModel.sourceCode.contains(addedID),
                  viewModel.sourceCode.contains("Edited Node Label") else {
                await failSelfTest("Inline text edit on Whiteboard did not sync back to XML sourceCode & dirty state")
            }

            _ = try await wbWebView.evaluateJavaScript("window.applyWhiteboardStylePatch({ fillColor: '#eff6ff', strokeColor: '#2563eb', shadow: true, fontSize: 16 })")
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard viewModel.sourceCode.contains("fillColor=#eff6ff"),
                  viewModel.whiteboardInspectorState.selectionCount == 1,
                  viewModel.whiteboardInspectorState.fontSize == 16 else {
                await failSelfTest("Whiteboard Format Inspector style patch did not sync cleanly: selection=\(viewModel.whiteboardInspectorState.selectionCount)")
            }

            let multiDragRaw = try await wbWebView.evaluateJavaScript("JSON.stringify(window.whiteboardTestMultiDrag(['wb-client', 'wb-gw'], 40, 20))")
            guard let multiDragStr = multiDragRaw as? String,
                  let multiDragData = multiDragStr.data(using: .utf8),
                  let multiDragObj = try JSONSerialization.jsonObject(with: multiDragData) as? [String: Any],
                  multiDragObj["selectionCount"] as? Int == 2,
                  let deltas = multiDragObj["deltas"] as? [[String: Any]],
                  deltas.count == 2,
                  (deltas[0]["dx"] as? Int ?? 0) == 40,
                  (deltas[1]["dx"] as? Int ?? 0) == 40,
                  let dy0 = deltas[0]["dy"] as? Int,
                  let dy1 = deltas[1]["dy"] as? Int,
                  dy0 == dy1,
                  dy0 >= 20 else {
                await failSelfTest("Whiteboard multi-selection mouse drag failed: \(String(describing: multiDragRaw))")
            }
            try? await Task.sleep(nanoseconds: 250_000_000)

            let edgeDragRaw = try await wbWebView.evaluateJavaScript("JSON.stringify(window.whiteboardTestEdgeSegmentDrag('wb-e1', 0, -40))")
            guard let edgeDragStr = edgeDragRaw as? String,
                  let edgeDragData = edgeDragStr.data(using: .utf8),
                  let edgeDragObj = try JSONSerialization.jsonObject(with: edgeDragData) as? [String: Any],
                  (edgeDragObj["waypointCount"] as? Int ?? 0) >= 2 else {
                await failSelfTest("Whiteboard arrow segment drag failed: \(String(describing: edgeDragRaw))")
            }
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard viewModel.sourceCode.contains("<Array as=\"points\">") else {
                await failSelfTest("Whiteboard arrow segment waypoints did not sync back to XML sourceCode")
            }

            let wbSVGBytes = try await viewModel.exportCurrentDiagramSVG()
            let wbSVGStr = String(data: wbSVGBytes, encoding: .utf8) ?? ""
            guard wbSVGStr.contains("<svg"), wbSVGStr.contains("API Gateway"), wbSVGStr.contains("Core Platform Boundary") else {
                await failSelfTest("Whiteboard SVG export missing expected diagram content")
            }
        } catch {
            await failSelfTest("Whiteboard self-test threw: \(error.localizedDescription)")
        }
        viewModel.isDirty = false

        // 19. Verify SQL DDL & DBML ER Designer mount, Quick Compose, FK wizard, Dialect & Syntax conversion, PlantUML ER & SVG export
        let sqlFileURL = tempWorkspace.appendingPathComponent("commerce.sql")
        do {
            try SQLDDLSupport.starterEcommerceSQLDDL.write(to: sqlFileURL, atomically: true, encoding: .utf8)
        } catch {
            await failSelfTest("Failed writing .sql self-test file: \(error.localizedDescription)")
        }
        viewModel.openFile(at: sqlFileURL)
        guard viewModel.documentMode == .sqlDDL else {
            await failSelfTest("Opening .sql file did not switch documentMode to .sqlDDL")
        }
        try? await Task.sleep(nanoseconds: 1_200_000_000)

        guard let sqlWebView = findFirstSubview(of: DiagramCanvasWebView.self, in: contentView) else {
            await failSelfTest("SQL DDL DiagramCanvasWebView not found in view hierarchy")
        }
        do {
            let sqlStateRaw = try await sqlWebView.evaluateJavaScript("window.sqlDDLInspectState()")
            guard let sqlStr = sqlStateRaw as? String,
                  let sqlData = sqlStr.data(using: .utf8),
                  let sqlObj = try JSONSerialization.jsonObject(with: sqlData) as? [String: Any],
                  sqlObj["hasSVG"] as? Bool == true,
                  (sqlObj["tableCount"] as? Int ?? 0) == 4,
                  (sqlObj["relationCount"] as? Int ?? 0) == 3,
                  (sqlObj["enumCount"] as? Int ?? 0) == 1 else {
                await failSelfTest("SQL DDL WebView did not parse & render expected schema: \(String(describing: sqlStateRaw))")
            }

            // Quick-Entry Shorthand Composer test (auto-infers FK type, adds index, adds FK relation, syncs to SQL sourceCode)
            let shorthandJS = """
            window.runSQLDDLAction('applyQuickShorthand', {
              text: "invoices #0891B2\\n  id uuid pk\\n  order_id -> orders.id nn idx\\n  invoice_no varchar(40) uq nn\\n"
            })
            """
            _ = try await sqlWebView.evaluateJavaScript(shorthandJS)
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard viewModel.isDirty,
                  viewModel.sqlDDLTableCount == 5,
                  viewModel.sqlDDLRelationCount == 4,
                  viewModel.sourceCode.contains("CREATE TABLE invoices"),
                  viewModel.sourceCode.contains("fk_invoices_orders"),
                  viewModel.sourceCode.contains("idx_invoices_order_id") else {
                await failSelfTest("Quick-Entry Shorthand Composer did not sync clean SQL DDL back to editor: tables=\(viewModel.sqlDDLTableCount) rels=\(viewModel.sqlDDLRelationCount)")
            }

            // Visual M:N Relationship creation test (auto-generates join table + composite PK + 2 FKs)
            _ = try await sqlWebView.evaluateJavaScript("window.runSQLDDLAction('addTable', { name: 'tags' })")
            try? await Task.sleep(nanoseconds: 250_000_000)
            _ = try await sqlWebView.evaluateJavaScript("""
            window.runSQLDDLAction('createRelation', {
              cardinality: 'N:M',
              fromTable: 'orders',
              toTable: 'tags',
              joinTableName: 'order_tags',
              onDelete: 'CASCADE'
            })
            """)
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard viewModel.sourceCode.contains("CREATE TABLE order_tags"),
                  viewModel.sourceCode.contains("PRIMARY KEY (order_id, tag_id)") else {
                await failSelfTest("M:N visual relation did not generate join table with composite PK")
            }

            // Dialect switch PostgreSQL -> SQL Server test
            _ = try await sqlWebView.evaluateJavaScript("window.runSQLDDLAction('setDialect', { dialect: 'sqlserver' })")
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard viewModel.sqlDDLDialect == .sqlServer,
                  viewModel.sourceCode.contains("UNIQUEIDENTIFIER"),
                  viewModel.sourceCode.contains("NVARCHAR(") else {
                await failSelfTest("Dialect switch to SQL Server did not convert types")
            }

            // Syntax switch SQL -> DBML test
            _ = try await sqlWebView.evaluateJavaScript("window.runSQLDDLAction('setSyntax', { syntax: 'dbml' })")
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard viewModel.sqlDDLSyntax == .dbml,
                  viewModel.sourceCode.contains("Table invoices"),
                  viewModel.sourceCode.contains("Ref fk_invoices_orders:") else {
                await failSelfTest("Syntax switch to DBML did not emit valid DBML")
            }

            // PlantUML ER export check (must conform to Design Code)
            let pumlER = try await sqlWebView.evaluateJavaScript("window.exportPlantUMLER()") as? String ?? ""
            guard pumlER.contains("!theme carbon-gray"),
                  pumlER.contains("entity \"invoices\""),
                  pumlER.contains("||--o{") else {
                await failSelfTest("PlantUML ER export missing expected Design Code / entity / cardinality content")
            }

            // SVG export check
            let sqlSVGBytes = try await viewModel.exportCurrentDiagramSVG()
            let sqlSVGStr = String(data: sqlSVGBytes, encoding: .utf8) ?? ""
            guard sqlSVGStr.contains("<svg"),
                  sqlSVGStr.contains("invoices"),
                  sqlSVGStr.contains("order_tags") else {
                await failSelfTest("SQL DDL SVG export missing expected table cards")
            }
        } catch {
            await failSelfTest("SQL DDL self-test threw: \(error.localizedDescription)")
        }
        viewModel.isDirty = false

        // 20. Verify JSON & adjacent formats (JSON, JSONC, HTTP, YAML) + EF Core Migration Extraction
        do {
            let jsonFileURL = tempWorkspace.appendingPathComponent("payload.json")
            try """
            {"service":"billing","items":[{"id":1,"status":"paid"},{"id":2,"status":"open"}]}
            """.write(to: jsonFileURL, atomically: true, encoding: .utf8)
            viewModel.openFile(at: jsonFileURL)
            guard viewModel.documentMode == .jsonData else {
                await failSelfTest("Opening .json file did not switch documentMode to .jsonData")
            }
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            guard let jsonWebView = findFirstSubview(of: DiagramCanvasWebView.self, in: contentView) else {
                await failSelfTest("JSONDataPreviewWebView not found in view hierarchy")
            }
            let jsonStateRaw = try await jsonWebView.evaluateJavaScript("window.jsonViewerInspectState()")
            guard let jsonStr = jsonStateRaw as? String,
                  let jsonData = jsonStr.data(using: .utf8),
                  let jsonObj = try JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
                  jsonObj["hasContent"] as? Bool == true,
                  jsonObj["hasError"] as? Bool == false else {
                await failSelfTest("JSON viewer failed rendering payload.json: \(String(describing: jsonStateRaw))")
            }

            _ = try await jsonWebView.evaluateJavaScript("window.runJSONDataAction('format')")
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard viewModel.sourceCode.contains("\n  \"service\": \"billing\"") else {
                await failSelfTest("JSON pretty-format did not sync back to sourceCode")
            }

            let jsoncURL = tempWorkspace.appendingPathComponent("config.jsonc")
            try "{\n  // comment\n  \"enabled\": true,\n}\n".write(to: jsoncURL, atomically: true, encoding: .utf8)
            viewModel.openFile(at: jsoncURL)
            try? await Task.sleep(nanoseconds: 450_000_000)
            let jsoncRaw = try await jsonWebView.evaluateJavaScript("window.jsonViewerInspectState()") as? String ?? ""
            guard jsoncRaw.contains("\"hasError\":false"), jsoncRaw.contains("\"flavor\":\"jsonc\"") else {
                await failSelfTest("JSONC viewer failed: \(jsoncRaw)")
            }

            let httpURL = tempWorkspace.appendingPathComponent("api.http")
            try JSONDataSupport.starterHTTPRequests.write(to: httpURL, atomically: true, encoding: .utf8)
            viewModel.openFile(at: httpURL)
            try? await Task.sleep(nanoseconds: 450_000_000)
            let httpRaw = try await jsonWebView.evaluateJavaScript("window.jsonViewerInspectState()") as? String ?? ""
            guard httpRaw.contains("\"hasError\":false"), httpRaw.contains("\"flavor\":\"http\""), !httpRaw.contains("\"httpCardCount\":0") else {
                await failSelfTest("HTTP viewer failed: \(httpRaw)")
            }

            let yamlURL = tempWorkspace.appendingPathComponent("app.yaml")
            try "service: payments\nports:\n  - 8080\n  - 8443\n".write(to: yamlURL, atomically: true, encoding: .utf8)
            viewModel.openFile(at: yamlURL)
            try? await Task.sleep(nanoseconds: 450_000_000)
            let yamlRaw = try await jsonWebView.evaluateJavaScript("window.jsonViewerInspectState()") as? String ?? ""
            guard yamlRaw.contains("\"hasError\":false"), yamlRaw.contains("\"flavor\":\"yaml\"") else {
                await failSelfTest("YAML viewer failed: \(yamlRaw)")
            }

            // Synthetic EF Core *ModelSnapshot.cs extraction -> .sqlDDL ER mode
            let snapshotURL = tempWorkspace.appendingPathComponent("DemoDbContextModelSnapshot.cs")
            let snapshotCS = """
            using Microsoft.EntityFrameworkCore;
            using Microsoft.EntityFrameworkCore.Infrastructure;
            namespace Demo.Migrations {
              partial class DemoDbContextModelSnapshot : ModelSnapshot {
                protected override void BuildModel(ModelBuilder modelBuilder) {
                  modelBuilder.HasDefaultSchema("demo_db");
                  modelBuilder.HasPostgresEnum("demo_db", "order_status", new[] { "pending", "paid" });
                  modelBuilder.Entity("Demo.Order", b => {
                    b.Property<long>("Id").ValueGeneratedOnAdd().HasColumnType("bigint").HasColumnName("id");
                    NpgsqlPropertyBuilderExtensions.UseIdentityByDefaultColumn(b.Property<long>("Id"));
                    b.Property<string>("Status").IsRequired().HasColumnType("order_status").HasColumnName("status");
                    b.Property<uint>("RowVersion").IsConcurrencyToken().HasColumnType("xid").HasColumnName("xmin");
                    b.HasKey("Id");
                    b.ToTable("orders", "demo_db");
                  });
                  modelBuilder.Entity("Demo.Invoice", b => {
                    b.Property<long>("Id").ValueGeneratedOnAdd().HasColumnType("bigint").HasColumnName("id");
                    b.Property<long>("OrderId").HasColumnType("bigint").HasColumnName("order_id");
                    b.HasKey("Id");
                    b.ToTable("invoices", "demo_db");
                  });
                  modelBuilder.Entity("Demo.Invoice", b => {
                    b.HasOne("Demo.Order", "Order").WithMany().HasForeignKey("OrderId").OnDelete(DeleteBehavior.Cascade).IsRequired();
                  });
                }
              }
            }
            """
            try snapshotCS.write(to: snapshotURL, atomically: true, encoding: .utf8)
            viewModel.isDirty = false
            viewModel.importEFMigrations(from: snapshotURL, suggestedStem: "demo_copy")
            try? await Task.sleep(nanoseconds: 500_000_000)
            guard viewModel.documentMode == .sqlDDL,
                  viewModel.sqlWorkbenchMode == .erDiagram,
                  viewModel.sourceCode.contains("CREATE TABLE IF NOT EXISTS demo_db.orders"),
                  viewModel.sourceCode.contains("CREATE TABLE IF NOT EXISTS demo_db.invoices"),
                  viewModel.sourceCode.contains("FOREIGN KEY (order_id) REFERENCES demo_db.orders (id)"),
                  !viewModel.sourceCode.contains("xmin") else {
                await failSelfTest("EF Core snapshot extraction did not produce expected SQL DDL in ER mode")
            }

            // SELECT query file must auto-open in DBeaver-style SQL Console mode
            let queryURL = tempWorkspace.appendingPathComponent("check_orders.sql")
            try "SELECT 1 AS ok;\n".write(to: queryURL, atomically: true, encoding: .utf8)
            viewModel.isDirty = false
            viewModel.openFile(at: queryURL)
            try? await Task.sleep(nanoseconds: 300_000_000)
            guard viewModel.documentMode == .sqlDDL,
                  viewModel.sqlWorkbenchMode == .console else {
                await failSelfTest("Opening SELECT .sql file did not auto-switch to SQL Console mode")
            }
        } catch {
            await failSelfTest("JSON / EF Core self-test threw: \(error.localizedDescription)")
        }
        viewModel.isDirty = false

        // Test Markdown Formatting Toolbar, Outline Parser, Embedded PlantUML, Workspace Lint, Command Palette & Shortcuts
        do {
            let mdTestDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("TopographSelfTestPhase4-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: mdTestDir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: mdTestDir) }

            let mdURL = mdTestDir.appendingPathComponent("guide.md")
            try "# Guide\n\nIntro line\n".write(to: mdURL, atomically: true, encoding: .utf8)
            viewModel.openFile(at: mdURL)
            try? await Task.sleep(nanoseconds: 400_000_000)
            guard viewModel.documentMode == .markdown else {
                await failSelfTest("Expected .markdown mode for guide.md")
            }

            viewModel.applyMarkdownFormat(.bold)
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard viewModel.sourceCode.contains("**") else {
                await failSelfTest("Markdown bold toolbar trigger did not apply bold markers (source=\(viewModel.sourceCode.debugDescription))")
            }

            // Toggle bold a second time to verify clean unwrap!
            viewModel.applyMarkdownFormat(.bold)
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !viewModel.sourceCode.contains("**") else {
                await failSelfTest("Second Markdown bold trigger did not unwrap bold markers (source=\(viewModel.sourceCode.debugDescription))")
            }

            viewModel.applyMarkdownFormat(.plantUMLBlock)
            try? await Task.sleep(nanoseconds: 250_000_000)
            let extractedBlocks = MarkdownPlantUMLSupport.extractBlocks(from: viewModel.sourceCode)
            guard !extractedBlocks.isEmpty else {
                await failSelfTest("Markdown PlantUML block trigger did not produce an extractable diagram block")
            }
            let mdOutline = MarkdownOutlineParser.parse(viewModel.sourceCode)
            guard mdOutline.headings.first?.title == "Guide" else {
                await failSelfTest("MarkdownOutlineParser failed to parse '# Guide'")
            }

            // Exercise Workspace Lint on temp directory with a broken include
            let badPUML = mdTestDir.appendingPathComponent("broken.puml")
            try "@startuml\n!include nonexistent.puml\nA -> B\n@enduml\n".write(to: badPUML, atomically: true, encoding: .utf8)
            let lintReport = WorkspaceLintEngine.lintWorkspace(rootURL: mdTestDir, files: [badPUML])
            guard lintReport.errorCount == 1 else {
                await failSelfTest("Expected WorkspaceLintEngine to detect 1 broken include error, got \(lintReport.errorCount)")
            }

            // Toggle Command Palette & Shortcuts sheet cleanly
            viewModel.openCommandPalette()
            try? await Task.sleep(nanoseconds: 200_000_000)
            viewModel.isCommandPalettePresented = false
            viewModel.isShortcutsSheetPresented = true
            try? await Task.sleep(nanoseconds: 200_000_000)
            viewModel.isShortcutsSheetPresented = false
            viewModel.isDirty = false
        } catch {
            await failSelfTest("Phase 4 self-test threw: \(error.localizedDescription)")
        }

        print("UI_SELF_TEST_PASSED")
        await shutdownAllSessionsAndRenderService()
        exit(0)
    }
}

if TopographCLI.shouldHandle(arguments: CommandLine.arguments) {
    final class ExitCodeBox: @unchecked Sendable {
        var value: Int32 = 1
    }
    let exitCodeBox = ExitCodeBox()
    let semaphore = DispatchSemaphore(value: 0)
    let args = CommandLine.arguments
    Task.detached {
        exitCodeBox.value = await TopographCLI.run(arguments: args)
        semaphore.signal()
    }
    semaphore.wait()
    exit(exitCodeBox.value)
}

let appDelegate = TopographAppDelegate()

let app = NSApplication.shared
app.delegate = appDelegate
app.run()
