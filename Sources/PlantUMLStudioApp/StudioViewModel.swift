import AppKit
import Darwin
import Foundation
import PlantUMLStudioCore
import SwiftUI
import UniformTypeIdentifiers

public enum CanvasBackdrop: String, CaseIterable, Identifiable, Sendable {
    case light = "Light"
    case grid = "Grid"
    case dark = "Dark"

    public var id: String { rawValue }
}

@MainActor
public final class StudioViewModel: ObservableObject {
    @Published public var sourceCode: String
    @Published public var params: DiagramParameters
    @Published public var currentFileURL: URL?
    @Published public var isDirty: Bool = false

    @Published public var lastValidSVG: String = ""
    @Published public var rawErrorSVG: String?
    @Published public var showRawErrorDiagram: Bool = false
    @Published public var syntaxError: DiagramSyntaxError?
    @Published public var diagramPixelSize: CGSize = .zero
    @Published public var renderDurationMs: Int = 0
    @Published public var isRendering: Bool = false
    @Published public var engineErrorMessage: String?

    @Published public var zoomPercent: Int = 100
    @Published public var canvasBackdrop: CanvasBackdrop = .light
    @Published public var isSidebarVisible: Bool = true
    @Published public var isTextVisible: Bool = true
    @Published public var isDiagramVisible: Bool = true
    @Published public var isInspectorVisible: Bool = true

    @Published public var workspaceFolderURL: URL?
    @Published public var workspaceScanResult: WorkspaceScanResult?
    @Published public var expandedFolderPaths: Set<String> = []
    @Published public var sidebarSearchQuery: String = ""
    @Published public var filterPlantUMLOnly: Bool = false
    @Published public var isScanningWorkspace: Bool = false

    @Published public var isExportSheetPresented: Bool = false
    @Published public var exportOptions: JPEGExportOptions = JPEGExportOptions()
    @Published public var isExporting: Bool = false
    @Published public var statusMessage: String?
    @Published public var jumpToLineTrigger: (line: Int, nonce: UUID)?
    @Published public var zoomFitNonce: UUID = UUID()

    public let renderService = PlantUMLRenderService()

    private var isSyncingFromEditor = false
    private var isSyncingFromInspector = false
    private var renderTask: Task<Void, Never>?
    private var renderRevision: UInt64 = 0
    private var statusClearTask: Task<Void, Never>?
    private var workspaceScanTask: Task<Void, Never>?
    private var folderWatchSource: DispatchSourceFileSystemObject?
    private var folderWatchRefreshTask: Task<Void, Never>?
    private var appActiveObserver: NSObjectProtocol?

    public init() {
        let initialTemplate = StarterTemplate.all[0].code
        self.sourceCode = initialTemplate
        self.params = DiagramParamsSyncEngine.parse(from: initialTemplate)

        self.appActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.workspaceFolderURL != nil else { return }
                self.refreshWorkspaceTree(silent: true)
            }
        }

        scheduleRender(debounceNs: 10_000_000)
    }

    public var displayedSVG: String {
        if syntaxError != nil && showRawErrorDiagram, let rawErrorSVG, !rawErrorSVG.isEmpty {
            return rawErrorSVG
        }
        return lastValidSVG
    }

    public var windowTitle: String {
        let filename = currentFileURL?.lastPathComponent ?? "Untitled.puml"
        return isDirty ? "\(filename) — Edited" : filename
    }

    public var windowSubtitle: String {
        workspaceFolderURL?.lastPathComponent ?? ""
    }

    public var documentBaseName: String {
        if let url = currentFileURL {
            return url.deletingPathExtension().lastPathComponent
        }
        return "diagram"
    }

    public var visibleWorkspaceEntries: [FlatTreeEntry] {
        guard let scan = workspaceScanResult else { return [] }
        return WorkspaceScanner.flattenVisible(
            root: scan.rootNode,
            expandedPaths: expandedFolderPaths,
            searchQuery: sidebarSearchQuery,
            plantUMLOnly: filterPlantUMLOnly
        )
    }

    public var activeCanonicalFilePath: String? {
        currentFileURL.map(WorkspaceScanner.canonicalPath(for:))
    }

    private var effectiveRenderDocumentURL: URL? {
        currentFileURL ?? workspaceFolderURL?.appendingPathComponent("Untitled.puml")
    }

    public func updateCodeFromEditor(_ newCode: String) {
        guard !isSyncingFromInspector else { return }
        guard newCode != sourceCode else { return }

        isSyncingFromEditor = true
        sourceCode = newCode
        isDirty = true
        params = DiagramParamsSyncEngine.parse(from: newCode)
        isSyncingFromEditor = false

        scheduleRender(debounceNs: 120_000_000)
    }

    public func updateParamsFromInspector(_ newParams: DiagramParameters) {
        guard !isSyncingFromEditor else { return }
        guard newParams != params else { return }

        isSyncingFromInspector = true
        params = newParams
        let updatedCode = DiagramParamsSyncEngine.apply(newParams, to: sourceCode)
        if updatedCode != sourceCode {
            sourceCode = updatedCode
            isDirty = true
        }
        isSyncingFromInspector = false

        scheduleRender(debounceNs: 80_000_000)
    }

    public func resetAllParameters() {
        updateParamsFromInspector(DiagramParameters())
        showTransientStatus("Diagram style parameters reset")
    }

    public func scheduleRender(debounceNs: UInt64 = 120_000_000) {
        renderRevision &+= 1
        let revision = renderRevision
        let codeSnapshot = sourceCode
        let fileURLSnapshot = effectiveRenderDocumentURL

        renderTask?.cancel()
        renderTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: debounceNs)
            } catch {
                return
            }
            guard let self, !Task.isCancelled else { return }
            await self.executeRender(revision: revision, code: codeSnapshot, fileURL: fileURLSnapshot)
        }
    }

    private func executeRender(revision: UInt64, code: String, fileURL: URL?) async {
        isRendering = true
        engineErrorMessage = nil

        do {
            let result = try await renderService.renderSVG(source: code, documentURL: fileURL)
            guard revision == renderRevision else { return }

            isRendering = false
            renderDurationMs = result.renderDurationMs

            if let err = result.syntaxError {
                syntaxError = err
                rawErrorSVG = result.svgString
            } else {
                syntaxError = nil
                rawErrorSVG = nil
                showRawErrorDiagram = false
                if !result.svgString.isEmpty {
                    lastValidSVG = result.svgString
                }
                if result.diagramWidth > 0 && result.diagramHeight > 0 {
                    diagramPixelSize = CGSize(width: result.diagramWidth, height: result.diagramHeight)
                }
            }
        } catch is CancellationError {
            // Superseded by newer edit
        } catch {
            guard revision == renderRevision else { return }
            isRendering = false
            engineErrorMessage = error.localizedDescription
        }
    }

    // MARK: - File Operations

    public func newDocument() {
        guard confirmDiscardIfDirty() else { return }
        loadFreshContent(StarterTemplate.all[0].code, url: nil, dirty: false)
        showTransientStatus("New diagram created")
    }

    public func loadTemplate(_ template: StarterTemplate) {
        guard confirmDiscardIfDirty() else { return }
        loadFreshContent(template.code, url: nil, dirty: false)
        showTransientStatus("Loaded template: \(template.name)")
    }

    public func openDocumentPanel() {
        guard confirmDiscardIfDirty() else { return }

        let panel = NSOpenPanel()
        panel.title = "Open PlantUML File"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = allowedPlantUMLTypes()
        panel.directoryURL = currentFileURL?.deletingLastPathComponent() ?? workspaceFolderURL

        if panel.runModal() == .OK, let url = panel.url {
            openFile(at: url)
        }
    }

    public func openFile(at url: URL) {
        do {
            let content = try String(contentsOf: url, encoding: .utf8)
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
            loadFreshContent(content, url: url, dirty: false)
            expandAncestorsIfInsideWorkspace(for: url)
            showTransientStatus("Opened \(url.lastPathComponent)")
        } catch {
            presentErrorAlert(title: "Could Not Open File", message: error.localizedDescription)
        }
    }

    @discardableResult
    public func saveDocument() -> Bool {
        if let url = currentFileURL {
            return writeContent(to: url)
        }
        return saveDocumentAs()
    }

    @discardableResult
    public func saveDocumentAs() -> Bool {
        let panel = NSSavePanel()
        panel.title = "Save PlantUML File"
        panel.canCreateDirectories = true
        panel.allowedContentTypes = allowedPlantUMLTypes()
        panel.directoryURL = currentFileURL?.deletingLastPathComponent() ?? workspaceFolderURL
        panel.nameFieldStringValue = currentFileURL?.lastPathComponent ?? "\(documentBaseName).puml"

        if panel.runModal() == .OK, let url = panel.url {
            return writeContent(to: url)
        }
        return false
    }

    private func writeContent(to url: URL) -> Bool {
        do {
            try sourceCode.write(to: url, atomically: true, encoding: .utf8)
            currentFileURL = url
            isDirty = false
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
            expandAncestorsIfInsideWorkspace(for: url)
            if workspaceFolderURL != nil {
                refreshWorkspaceTree(silent: true)
            }
            showTransientStatus("Saved \(url.lastPathComponent)")
            return true
        } catch {
            presentErrorAlert(title: "Could Not Save File", message: error.localizedDescription)
            return false
        }
    }

    // MARK: - Workspace Folder Explorer

    public func openFolderPanel() {
        let panel = NSOpenPanel()
        panel.title = "Open Workspace Folder"
        panel.message = "Choose a folder to browse PlantUML diagrams and project files"
        panel.prompt = "Open Folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = workspaceFolderURL ?? currentFileURL?.deletingLastPathComponent()

        if panel.runModal() == .OK, let url = panel.url {
            openFolder(at: url)
        }
    }

    public func openFolder(at url: URL, autoSelectFirstDiagramIfCleanUntitled: Bool = true) {
        let standardizedURL = url.standardizedFileURL
        workspaceFolderURL = standardizedURL
        isSidebarVisible = true
        expandedFolderPaths.removeAll()
        sidebarSearchQuery = ""
        NSDocumentController.shared.noteNewRecentDocumentURL(standardizedURL)
        startWatchingFolder(standardizedURL)

        workspaceScanTask?.cancel()
        isScanningWorkspace = true

        workspaceScanTask = Task { [weak self] in
            let scan = await Task.detached(priority: .userInitiated) {
                WorkspaceScanner.scan(rootURL: standardizedURL)
            }.value
            guard let self, !Task.isCancelled else { return }

            self.workspaceScanResult = scan
            self.isScanningWorkspace = false

            // Expand top-level directories for compact folders so nested diagrams appear immediately.
            let topLevelDirs = scan.rootNode.children.filter { $0.isDirectory }
            if topLevelDirs.count <= 8 {
                for dir in topLevelDirs {
                    self.expandedFolderPaths.insert(dir.id)
                }
            }

            if let currentURL = self.currentFileURL {
                self.expandAncestorsIfInsideWorkspace(for: currentURL)
            } else if autoSelectFirstDiagramIfCleanUntitled, !self.isDirty,
                      let firstPUML = WorkspaceScanner.firstPlantUMLFile(in: scan.rootNode) {
                self.expandAncestorsIfInsideWorkspace(for: firstPUML.url)
                self.openFile(at: firstPUML.url)
            }

            self.showTransientStatus("Opened folder \(standardizedURL.lastPathComponent) (\(scan.plantUMLFiles) PlantUML files)")
        }
    }

    public func refreshWorkspaceTree(silent: Bool = false) {
        guard let rootURL = workspaceFolderURL else { return }
        workspaceScanTask?.cancel()
        isScanningWorkspace = true

        workspaceScanTask = Task { [weak self] in
            let scan = await Task.detached(priority: .userInitiated) {
                WorkspaceScanner.scan(rootURL: rootURL)
            }.value
            guard let self, !Task.isCancelled else { return }

            self.workspaceScanResult = scan
            self.isScanningWorkspace = false
            if !silent {
                self.showTransientStatus("Refreshed \(rootURL.lastPathComponent) (\(scan.plantUMLFiles) diagrams)")
            }
        }
    }

    public func closeWorkspaceFolder() {
        stopWatchingFolder()
        workspaceScanTask?.cancel()
        workspaceFolderURL = nil
        workspaceScanResult = nil
        expandedFolderPaths.removeAll()
        sidebarSearchQuery = ""
        isScanningWorkspace = false
        showTransientStatus("Closed workspace folder")
    }

    public func toggleFolderExpansion(_ node: FileTreeNode) {
        guard node.isDirectory else { return }
        if expandedFolderPaths.contains(node.id) {
            expandedFolderPaths.remove(node.id)
        } else {
            expandedFolderPaths.insert(node.id)
        }
    }

    public func collapseAllFolders() {
        expandedFolderPaths.removeAll()
    }

    public func selectTreeNode(_ node: FileTreeNode) {
        if node.isDirectory {
            toggleFolderExpansion(node)
            return
        }

        if WorkspaceScanner.canonicalPath(for: node.url) == activeCanonicalFilePath {
            if !isTextVisible && !isDiagramVisible {
                isDiagramVisible = true
            }
            return
        }

        guard node.isEditableText else {
            showTransientStatus("Double-click or right-click \(node.name) to open in default app")
            return
        }

        let size = (try? node.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if size > 2_000_000 {
            presentErrorAlert(
                title: "File Too Large",
                message: "Files larger than 2 MB cannot be opened in the diagram editor."
            )
            return
        }

        guard confirmDiscardIfDirty() else { return }
        if !isTextVisible && !isDiagramVisible {
            isDiagramVisible = true
        }
        openFile(at: node.url)
    }

    public func openNodeInDefaultApp(_ node: FileTreeNode) {
        NSWorkspace.shared.open(node.url)
    }

    public func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    public func createNewDiagramInFolder(targetDirectory: URL? = nil) {
        guard confirmDiscardIfDirty() else { return }

        let baseDir = targetDirectory ?? workspaceFolderURL ?? currentFileURL?.deletingLastPathComponent()
        let panel = NSSavePanel()
        panel.title = "New PlantUML Diagram"
        panel.canCreateDirectories = true
        panel.allowedContentTypes = allowedPlantUMLTypes()
        panel.directoryURL = baseDir
        panel.nameFieldStringValue = "diagram.puml"

        guard panel.runModal() == .OK, let destURL = panel.url else { return }

        let template = StarterTemplate.all[0].code
        do {
            try template.write(to: destURL, atomically: true, encoding: .utf8)
            NSDocumentController.shared.noteNewRecentDocumentURL(destURL)
            loadFreshContent(template, url: destURL, dirty: false)
            isTextVisible = true
            expandAncestorsIfInsideWorkspace(for: destURL)
            if workspaceFolderURL != nil {
                refreshWorkspaceTree(silent: true)
            }
            showTransientStatus("Created \(destURL.lastPathComponent)")
        } catch {
            presentErrorAlert(title: "Could Not Create File", message: error.localizedDescription)
        }
    }

    public func relativeWorkspacePath(for url: URL) -> String {
        guard let root = workspaceFolderURL else {
            return url.lastPathComponent
        }
        let rootPath = WorkspaceScanner.canonicalPath(for: root)
        let targetPath = WorkspaceScanner.canonicalPath(for: url)
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        if targetPath.hasPrefix(prefix) {
            return String(targetPath.dropFirst(prefix.count))
        }
        return url.lastPathComponent
    }

    private func expandAncestorsIfInsideWorkspace(for fileURL: URL) {
        guard let rootURL = workspaceFolderURL else { return }
        let rootCanonical = WorkspaceScanner.canonicalPath(for: rootURL)
        let rootPrefix = rootCanonical.hasSuffix("/") ? rootCanonical : rootCanonical + "/"

        var dir = fileURL.deletingLastPathComponent()
        while true {
            let dirCanonical = WorkspaceScanner.canonicalPath(for: dir)
            if dirCanonical == rootCanonical || !dirCanonical.hasPrefix(rootPrefix) {
                break
            }
            expandedFolderPaths.insert(dirCanonical)
            let parent = dir.deletingLastPathComponent()
            if parent.path == dir.path {
                break
            }
            dir = parent
        }
    }

    private func startWatchingFolder(_ url: URL) {
        stopWatchingFolder()
        let fd = Darwin.open(url.path, O_EVTONLY)
        guard fd >= 0 else { return }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename, .extend],
            queue: DispatchQueue.main
        )
        source.setEventHandler { [weak self] in
            Task { @MainActor [weak self] in
                self?.scheduleFolderWatchRefresh()
            }
        }
        source.setCancelHandler {
            Darwin.close(fd)
        }
        self.folderWatchSource = source
        source.resume()
    }

    private func stopWatchingFolder() {
        folderWatchRefreshTask?.cancel()
        folderWatchRefreshTask = nil
        folderWatchSource?.cancel()
        folderWatchSource = nil
    }

    private func scheduleFolderWatchRefresh() {
        folderWatchRefreshTask?.cancel()
        folderWatchRefreshTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard let self, !Task.isCancelled, self.workspaceFolderURL != nil else { return }
            self.refreshWorkspaceTree(silent: true)
        }
    }

    public func confirmDiscardIfDirty() -> Bool {
        guard isDirty else { return true }
        let alert = NSAlert()
        alert.messageText = "Save changes to \"\(currentFileURL?.lastPathComponent ?? "Untitled.puml")\"?"
        alert.informativeText = "Your unsaved PlantUML edits will be lost if you don't save them."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning

        let response = alert.runModal()
        switch response {
        case .alertFirstButtonReturn:
            return saveDocument()
        case .alertSecondButtonReturn:
            return true
        default:
            return false
        }
    }

    private func loadFreshContent(_ code: String, url: URL?, dirty: Bool) {
        isSyncingFromInspector = true
        sourceCode = code
        currentFileURL = url
        isDirty = dirty
        params = DiagramParamsSyncEngine.parse(from: code)
        isSyncingFromInspector = false
        scheduleRender(debounceNs: 10_000_000)
    }

    // MARK: - Exports

    public func openExportJPEGSheet() {
        if let bg = params.canvasBackgroundColor {
            exportOptions.backgroundColorHex = bg
        }
        isExportSheetPresented = true
    }

    public func performJPEGExport() {
        let panel = NSSavePanel()
        panel.title = "Export High-Resolution JPEG"
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.jpeg]
        panel.directoryURL = currentFileURL?.deletingLastPathComponent() ?? workspaceFolderURL
        panel.nameFieldStringValue = "\(documentBaseName)-highres.jpg"

        guard panel.runModal() == .OK, let destURL = panel.url else { return }

        let codeSnapshot = sourceCode
        let baseW = max(1, Int(diagramPixelSize.width))
        let opts = exportOptions
        let docURL = effectiveRenderDocumentURL

        isExporting = true
        Task {
            defer { isExporting = false }
            do {
                let result = try await renderService.exportHighResJPEG(
                    source: codeSnapshot,
                    baseWidth: baseW,
                    options: opts,
                    documentURL: docURL
                )
                try result.jpegData.write(to: destURL, options: .atomic)
                isExportSheetPresented = false
                showTransientStatus("Exported JPEG (\(result.pixelWidth)×\(result.pixelHeight) px @ \(result.effectiveDPI) DPI)")
            } catch {
                presentErrorAlert(title: "JPEG Export Failed", message: error.localizedDescription)
            }
        }
    }

    public func exportPNGPanel() {
        let panel = NSSavePanel()
        panel.title = "Export PNG Image"
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.png]
        panel.directoryURL = currentFileURL?.deletingLastPathComponent() ?? workspaceFolderURL
        panel.nameFieldStringValue = "\(documentBaseName).png"

        guard panel.runModal() == .OK, let destURL = panel.url else { return }
        let codeSnapshot = sourceCode
        let baseW = max(1, Int(diagramPixelSize.width))
        let docURL = effectiveRenderDocumentURL

        isExporting = true
        Task {
            defer { isExporting = false }
            do {
                let data = try await renderService.exportPNG(
                    source: codeSnapshot,
                    baseWidth: baseW,
                    scaleMultiplier: 2.0,
                    documentURL: docURL
                )
                try data.write(to: destURL, options: .atomic)
                showTransientStatus("Exported PNG to \(destURL.lastPathComponent)")
            } catch {
                presentErrorAlert(title: "PNG Export Failed", message: error.localizedDescription)
            }
        }
    }

    public func exportSVGPanel() {
        let panel = NSSavePanel()
        panel.title = "Export Vector SVG"
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.svg]
        panel.directoryURL = currentFileURL?.deletingLastPathComponent() ?? workspaceFolderURL
        panel.nameFieldStringValue = "\(documentBaseName).svg"

        guard panel.runModal() == .OK, let destURL = panel.url else { return }
        let codeSnapshot = sourceCode
        let docURL = effectiveRenderDocumentURL

        isExporting = true
        Task {
            defer { isExporting = false }
            do {
                let data = try await renderService.exportSVG(source: codeSnapshot, documentURL: docURL)
                try data.write(to: destURL, options: .atomic)
                showTransientStatus("Exported SVG to \(destURL.lastPathComponent)")
            } catch {
                presentErrorAlert(title: "SVG Export Failed", message: error.localizedDescription)
            }
        }
    }

    // MARK: - Pane Toggles

    public func toggleSidebarPane() {
        isSidebarVisible.toggle()
    }

    public func toggleTextPane() {
        if isTextVisible && !isDiagramVisible && !isInspectorVisible {
            showTransientStatus("At least one content pane must remain visible")
            return
        }
        isTextVisible.toggle()
    }

    public func toggleDiagramPane() {
        if isDiagramVisible && !isTextVisible && !isInspectorVisible {
            showTransientStatus("At least one content pane must remain visible")
            return
        }
        isDiagramVisible.toggle()
    }

    public func toggleParamsPane() {
        if isInspectorVisible && !isTextVisible && !isDiagramVisible {
            showTransientStatus("At least one content pane must remain visible")
            return
        }
        isInspectorVisible.toggle()
    }

    // MARK: - Zoom & Navigation

    public func zoomIn() {
        zoomPercent = min(400, zoomPercent + 20)
    }

    public func zoomOut() {
        zoomPercent = max(25, zoomPercent - 20)
    }

    public func resetZoom() {
        zoomPercent = 100
    }

    public func zoomToFit() {
        zoomFitNonce = UUID()
    }

    public func jumpToSyntaxErrorLine() {
        guard let line = syntaxError?.line else { return }
        jumpToLineTrigger = (line, UUID())
    }

    public func shutdown() {
        renderTask?.cancel()
        workspaceScanTask?.cancel()
        stopWatchingFolder()
        if let observer = appActiveObserver {
            NotificationCenter.default.removeObserver(observer)
            appActiveObserver = nil
        }
        Task {
            await renderService.shutdown()
        }
    }

    public func shutdownAsync() async {
        renderTask?.cancel()
        workspaceScanTask?.cancel()
        stopWatchingFolder()
        if let observer = appActiveObserver {
            NotificationCenter.default.removeObserver(observer)
            appActiveObserver = nil
        }
        await renderService.shutdown()
    }

    // MARK: - Helpers

    private func showTransientStatus(_ msg: String) {
        statusMessage = msg
        statusClearTask?.cancel()
        statusClearTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard !Task.isCancelled else { return }
            self?.statusMessage = nil
        }
    }

    private func presentErrorAlert(title: String, message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.runModal()
    }

    private func allowedPlantUMLTypes() -> [UTType] {
        let exts = ["puml", "plantuml", "iuml", "wsd", "pu"]
        var types = exts.compactMap { UTType(filenameExtension: $0) }
        types.append(.plainText)
        return types
    }
}
