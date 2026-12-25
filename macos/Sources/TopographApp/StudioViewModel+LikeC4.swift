import AppKit
import Foundation
import TopographCore

extension StudioViewModel {
    public func attachLikeC4Bridge(_ bridge: LikeC4ExportBridge?) {
        likeC4ExportBridge = bridge
    }

    public func createBlankLikeC4Diagram() {
        guard confirmDiscardUntitledIfDirty() else { return }
        syncActiveBufferDirtyState()
        clearNavigationHistory()
        let code = LikeC4Support.blankModel
        suggestedUntitledStem = "architecture"
        loadFreshContent(code, url: nil, savedBaseline: code, dirty: false)
        if !isTextVisible && !isDiagramVisible {
            isDiagramVisible = true
        }
        showTransientStatus("New blank LikeC4 architecture model")
    }

    public func scheduleLikeC4PreviewRefresh(debounceNs: UInt64 = 220_000_000) {
        webPreviewTask?.cancel()
        webPreviewTask = Task { [weak self] in
            if debounceNs > 0 {
                try? await Task.sleep(nanoseconds: debounceNs)
            }
            guard let self, !Task.isCancelled, self.documentMode == .likeC4 else { return }
            self.syntaxError = LikeC4Validator.validate(self.sourceCode)
            self.isRendering = true
            self.webPreviewRevision &+= 1
        }
    }

    public func handleLikeC4Rendered(
        ok: Bool,
        width: Int,
        height: Int,
        durationMs: Int,
        error: String?,
        errorLine: Int,
        activeViewId: String?
    ) {
        isRendering = false
        renderDurationMs = durationMs
        if let activeViewId, !activeViewId.isEmpty {
            likeC4ActiveViewId = activeViewId
        }
        if ok {
            diagramPixelSize = CGSize(width: width, height: height)
            engineErrorMessage = nil
            syntaxError = nil
        } else if let error, !error.isEmpty {
            syntaxError = DiagramSyntaxError(line: max(1, errorLine), message: error)
        }
    }

    public func handleLikeC4NavigateSource(file: String, line: Int) {
        guard let currentURL = currentFileURL else {
            navigateToSourceLine(line, label: file)
            return
        }
        let rootURL = LikeC4Support.findProjectRoot(for: currentURL)
        let targetURL = rootURL.appendingPathComponent(file).standardizedFileURL
        guard FileManager.default.fileExists(atPath: targetURL.path) else {
            navigateToSourceLine(line, label: file)
            return
        }
        if targetURL.path == currentURL.standardizedFileURL.path {
            if !isTextVisible { isTextVisible = true }
            navigateToSourceLine(line, label: file)
        } else if confirmDiscardIfDirty() {
            openFile(at: targetURL)
            if !isTextVisible { isTextVisible = true }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                self?.navigateToSourceLine(line, label: file)
            }
        }
    }
}
