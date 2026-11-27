import AppKit
import Combine
import PlantUMLStudioCore
import SwiftUI
import UniformTypeIdentifiers
import WebKit

@MainActor
final class PlantUMLStudioAppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation, NSMenuDelegate {
    private let viewModel = StudioViewModel()
    private var mainWindow: NSWindow?
    private var pendingOpenURLs: [URL] = []
    private var cancellables: Set<AnyCancellable> = []
    private let templatesSubmenu = NSMenu(title: "New From Template")

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        installMainMenu()

        let contentView = StudioMainWindowView(viewModel: viewModel)
        let hostingController = NSHostingController(rootView: contentView)

        let window = NSWindow(contentViewController: hostingController)
        window.title = viewModel.windowTitle
        window.subtitle = viewModel.windowSubtitle
        window.setContentSize(NSSize(width: 1440, height: 880))
        window.minSize = NSSize(width: 1140, height: 680)
        window.center()
        window.delegate = self
        window.makeKeyAndOrderFront(nil)
        self.mainWindow = window

        observeWindowMetadata()

        NSApp.activate(ignoringOtherApps: true)

        if let firstURL = pendingOpenURLs.first {
            pendingOpenURLs.removeAll()
            handleExternalOpenURL(firstURL)
        }

        if CommandLine.arguments.contains("--self-test-ui") {
            Task { @MainActor in
                await runUISelfTest()
            }
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first else { return }
        if mainWindow == nil {
            pendingOpenURLs.append(url)
            return
        }
        handleExternalOpenURL(url)
    }

    private func handleExternalOpenURL(_ url: URL) {
        let isDir = ((try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true) || url.hasDirectoryPath
        if isDir {
            viewModel.openFolder(at: url)
        } else if viewModel.confirmDiscardIfDirty() {
            viewModel.openFile(at: url)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard viewModel.confirmDiscardIfDirty() else {
            return .terminateCancel
        }
        viewModel.shutdown()
        return .terminateNow
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if viewModel.confirmDiscardIfDirty() {
            NSApp.terminate(nil)
            return true
        }
        return false
    }

    private func observeWindowMetadata() {
        Publishers.CombineLatest4(
            viewModel.$currentFileURL,
            viewModel.$isDirty,
            viewModel.$workspaceFolderURL,
            viewModel.$unsavedBuffers
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] url, _, workspaceURL, _ in
            guard let self, let win = self.mainWindow else { return }
            win.title = self.viewModel.windowTitle
            win.subtitle = self.viewModel.windowSubtitle
            win.representedURL = url ?? workspaceURL
            win.isDocumentEdited = self.viewModel.hasAnyUnsavedChanges
        }
        .store(in: &cancellables)
    }

    // MARK: - Menu Actions & Validation

    @objc private func menuNewDocument(_ sender: Any?) { viewModel.newDocument() }
    @objc private func menuNewBlankDiagram(_ sender: Any?) { viewModel.createBlankDiagram() }
    @objc private func menuNewDiagramInFolder(_ sender: Any?) { viewModel.createNewDiagramInFolder() }
    @objc private func menuManageTemplates(_ sender: Any?) { viewModel.openTemplateManager() }
    @objc private func menuCreateFromTemplate(_ sender: NSMenuItem) {
        guard let templateID = sender.representedObject as? String,
              let template = viewModel.templates.first(where: { $0.id == templateID }) else { return }
        viewModel.createFromTemplate(template)
    }
    @objc private func menuOpenDocument(_ sender: Any?) { viewModel.openDocumentPanel() }
    @objc private func menuOpenFolder(_ sender: Any?) { viewModel.openFolderPanel() }
    @objc private func menuCloseFolder(_ sender: Any?) { viewModel.closeWorkspaceFolder() }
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
    @objc private func menuToggleTextPane(_ sender: Any?) { viewModel.toggleTextPane() }
    @objc private func menuToggleDiagramPane(_ sender: Any?) { viewModel.toggleDiagramPane() }
    @objc private func menuToggleParamsPane(_ sender: Any?) { viewModel.toggleParamsPane() }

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
        case #selector(menuCloseFolder(_:)):
            return viewModel.workspaceFolderURL != nil
        case #selector(menuSaveAllDocuments(_:)):
            return viewModel.hasAnyUnsavedChanges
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
        appMenu.addItem(withTitle: "About PlantUML Studio", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide PlantUML Studio", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit PlantUML Studio", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        // File Menu
        let fileMenuItem = NSMenuItem()
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: "File")
        fileMenu.addItem(withTitle: "New Diagram", action: #selector(menuNewDocument(_:)), keyEquivalent: "n")
        templatesSubmenu.delegate = self
        let templatesMenuItem = NSMenuItem(title: "New From Template", action: nil, keyEquivalent: "")
        templatesMenuItem.submenu = templatesSubmenu
        fileMenu.addItem(templatesMenuItem)
        fileMenu.addItem(withTitle: "New Blank Diagram", action: #selector(menuNewBlankDiagram(_:)), keyEquivalent: "")
        let newInFolder = fileMenu.addItem(withTitle: "New Diagram in Folder…", action: #selector(menuNewDiagramInFolder(_:)), keyEquivalent: "n")
        newInFolder.keyEquivalentModifierMask = [.command, .option]
        let manageTemplates = fileMenu.addItem(withTitle: "Manage Templates…", action: #selector(menuManageTemplates(_:)), keyEquivalent: "t")
        manageTemplates.keyEquivalentModifierMask = [.command, .shift]
        fileMenu.addItem(.separator())
        fileMenu.addItem(withTitle: "Open File…", action: #selector(menuOpenDocument(_:)), keyEquivalent: "o")
        let openFolder = fileMenu.addItem(withTitle: "Open Folder…", action: #selector(menuOpenFolder(_:)), keyEquivalent: "o")
        openFolder.keyEquivalentModifierMask = [.command, .shift]
        fileMenu.addItem(withTitle: "Close Folder", action: #selector(menuCloseFolder(_:)), keyEquivalent: "")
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
        editMenuItem.submenu = editMenu

        // View Menu
        let viewMenuItem = NSMenuItem()
        mainMenu.addItem(viewMenuItem)
        let viewMenu = NSMenu(title: "View")
        viewMenu.addItem(withTitle: "Toggle Files Sidebar", action: #selector(menuToggleSidebarPane(_:)), keyEquivalent: "b")
        viewMenu.addItem(withTitle: "Toggle Text Pane", action: #selector(menuToggleTextPane(_:)), keyEquivalent: "1")
        viewMenu.addItem(withTitle: "Toggle Diagram Pane", action: #selector(menuToggleDiagramPane(_:)), keyEquivalent: "2")
        viewMenu.addItem(withTitle: "Toggle Params Pane", action: #selector(menuToggleParamsPane(_:)), keyEquivalent: "3")
        viewMenu.addItem(.separator())
        viewMenu.addItem(withTitle: "Zoom In", action: #selector(menuZoomIn(_:)), keyEquivalent: "+")
        viewMenu.addItem(withTitle: "Zoom Out", action: #selector(menuZoomOut(_:)), keyEquivalent: "-")
        viewMenu.addItem(withTitle: "Actual Size (100%)", action: #selector(menuZoomReset(_:)), keyEquivalent: "0")
        let fit = viewMenu.addItem(withTitle: "Zoom to Fit", action: #selector(menuZoomFit(_:)), keyEquivalent: "9")
        fit.keyEquivalentModifierMask = [.command]
        viewMenuItem.submenu = viewMenu

        // Window Menu
        let windowMenuItem = NSMenuItem()
        mainMenu.addItem(windowMenuItem)
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        NSApp.windowsMenu = windowMenu
        windowMenuItem.submenu = windowMenu

        NSApp.mainMenu = mainMenu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === templatesSubmenu else { return }
        menu.removeAllItems()

        for tpl in viewModel.builtInTemplates {
            let item = NSMenuItem(title: tpl.name, action: #selector(menuCreateFromTemplate(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = tpl.id
            menu.addItem(item)
        }

        if !viewModel.customTemplates.isEmpty {
            menu.addItem(.separator())
            for tpl in viewModel.customTemplates {
                let item = NSMenuItem(title: tpl.name, action: #selector(menuCreateFromTemplate(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = tpl.id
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

    private func failSelfTest(_ message: String) async -> Never {
        fputs("UI_SELF_TEST_FAILED: \(message)\n", stderr)
        await viewModel.shutdownAsync()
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
            .appendingPathComponent("PlantUMLStudioUISelfTest-\(UUID().uuidString)", isDirectory: true)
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
        let persistenceSuiteName = "com.plantuml.studio.selftest.persist.\(UUID().uuidString)"
        let persistDefaults = UserDefaults(suiteName: persistenceSuiteName)!
        let persistStore = TemplateStore(
            storageURL: tempWorkspace.appendingPathComponent("templates.json")
        )
        let vm1 = StudioViewModel(
            templateStore: persistStore,
            userDefaults: persistDefaults,
            shouldRestoreWorkspaceOnLaunch: false
        )
        vm1.openFolder(at: tempWorkspace, autoSelectFirstDiagramIfCleanUntitled: false)
        try? await Task.sleep(nanoseconds: 350_000_000)
        await vm1.shutdownAsync()

        let vm2 = StudioViewModel(
            templateStore: persistStore,
            userDefaults: persistDefaults,
            shouldRestoreWorkspaceOnLaunch: true
        )
        try? await Task.sleep(nanoseconds: 450_000_000)
        guard vm2.workspaceFolderURL == tempWorkspace.standardizedFileURL else {
            await vm2.shutdownAsync()
            persistDefaults.removePersistentDomain(forName: persistenceSuiteName)
            await failSelfTest("Workspace folder failed to restore on launch: got \(String(describing: vm2.workspaceFolderURL))")
        }
        await vm2.shutdownAsync()
        persistDefaults.removePersistentDomain(forName: persistenceSuiteName)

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
                    const el = document.querySelector('#svg-host svg g.entity[data-qualified-name="orders"]');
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

        print("UI_SELF_TEST_PASSED")
        await viewModel.shutdownAsync()
        exit(0)
    }
}

if PlantUMLStudioCLI.shouldHandle(arguments: CommandLine.arguments) {
    final class ExitCodeBox: @unchecked Sendable {
        var value: Int32 = 1
    }
    let exitCodeBox = ExitCodeBox()
    let semaphore = DispatchSemaphore(value: 0)
    let args = CommandLine.arguments
    Task.detached {
        exitCodeBox.value = await PlantUMLStudioCLI.run(arguments: args)
        semaphore.signal()
    }
    semaphore.wait()
    exit(exitCodeBox.value)
}

let appDelegate = PlantUMLStudioAppDelegate()

let app = NSApplication.shared
app.delegate = appDelegate
app.run()
