import AppKit
import Foundation
import TopographCore

extension StudioViewModel {
    public func attachMermaidBridge(_ bridge: MermaidExportBridge?) {
        mermaidExportBridge = bridge
    }

    public func createBlankMermaidDiagram() {
        guard confirmDiscardUntitledIfDirty() else { return }
        syncActiveBufferDirtyState()
        clearNavigationHistory()
        let code = MermaidSupport.blankFlowchart
        suggestedUntitledStem = "flowchart"
        loadFreshContent(code, url: nil, savedBaseline: code, dirty: false)
        if !isTextVisible && !isDiagramVisible {
            isDiagramVisible = true
        }
        showTransientStatus("New blank Mermaid diagram")
    }

    public func scheduleMermaidPreviewRefresh(debounceNs: UInt64 = 160_000_000) {
        webPreviewTask?.cancel()
        webPreviewTask = Task { [weak self] in
            if debounceNs > 0 {
                try? await Task.sleep(nanoseconds: debounceNs)
            }
            guard let self, !Task.isCancelled, self.documentMode == .mermaid else { return }
            self.syntaxError = MermaidValidator.validate(self.sourceCode)
            self.isRendering = true
            self.webPreviewRevision &+= 1
        }
    }

    public func handleMermaidRendered(ok: Bool, width: Int, height: Int, durationMs: Int, error: String?, svg: String?) {
        isRendering = false
        renderDurationMs = durationMs
        if ok {
            diagramPixelSize = CGSize(width: width, height: height)
            engineErrorMessage = nil
        } else if let error, !error.isEmpty {
            syntaxError = DiagramSyntaxError(line: syntaxError?.line ?? 1, message: error)
        }
    }
}
