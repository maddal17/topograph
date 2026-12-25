import AppKit
import TopographCore
import SwiftUI
import WebKit

enum BPMNResourceLocator {
    static func bpmnDirectoryURL() -> URL? {
        let fm = FileManager.default
        if let resourceURL = Bundle.main.resourceURL {
            let bundled = resourceURL.appendingPathComponent("bpmn", isDirectory: true)
            if fm.fileExists(atPath: bundled.appendingPathComponent("modeler.html").path) {
                return bundled
            }
        }

        let candidates = [
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("shared/bpmn", isDirectory: true),
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("../shared/bpmn", isDirectory: true),
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("Resources/bpmn", isDirectory: true),
            Bundle.main.bundleURL
                .deletingLastPathComponent()
                .appendingPathComponent("Resources/bpmn", isDirectory: true),
            Bundle.main.bundleURL
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("shared/bpmn", isDirectory: true)
        ]
        for candidate in candidates {
            if fm.fileExists(atPath: candidate.appendingPathComponent("modeler.html").path) {
                return candidate
            }
        }
        return nil
    }
}

final class BPMNAssetSchemeHandler: NSObject, WKURLSchemeHandler, @unchecked Sendable {
    private let rootDirectoryURL: URL?

    init(rootDirectoryURL: URL? = BPMNResourceLocator.bpmnDirectoryURL()) {
        self.rootDirectoryURL = rootDirectoryURL?.resolvingSymlinksInPath().standardizedFileURL
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              let rootDir = rootDirectoryURL else {
            urlSchemeTask.didFailWithError(NSError(domain: "BPMNResourceError", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Bundled BPMN 2.0 modeler resources were not found."
            ]))
            return
        }

        var relPath = url.path
        while relPath.hasPrefix("/") {
            relPath.removeFirst()
        }
        if relPath.isEmpty {
            relPath = "modeler.html"
        }

        let targetURL = rootDir.appendingPathComponent(relPath, isDirectory: false)
            .resolvingSymlinksInPath()
            .standardizedFileURL

        let rootPrefix = rootDir.path.hasSuffix("/") ? rootDir.path : rootDir.path + "/"
        guard targetURL.path == rootDir.path || targetURL.path.hasPrefix(rootPrefix),
              let data = try? Data(contentsOf: targetURL) else {
            urlSchemeTask.didFailWithError(NSError(domain: "BPMNResourceError", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Missing BPMN resource: \(relPath)"
            ]))
            return
        }

        let mimeType = Self.mimeType(forPathExtension: targetURL.pathExtension.lowercased())
        let response = URLResponse(
            url: url,
            mimeType: mimeType,
            expectedContentLength: data.count,
            textEncodingName: mimeType.hasPrefix("text/") || mimeType == "application/javascript" ? "utf-8" : nil
        )
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {
        // Synchronous local file reads complete immediately.
    }

    private static func mimeType(forPathExtension ext: String) -> String {
        switch ext {
        case "html", "htm": return "text/html"
        case "js": return "application/javascript"
        case "css": return "text/css"
        case "svg": return "image/svg+xml"
        case "woff2": return "font/woff2"
        case "woff": return "font/woff"
        case "ttf": return "font/ttf"
        case "eot": return "application/vnd.ms-fontobject"
        case "json": return "application/json"
        default: return "application/octet-stream"
        }
    }
}

@MainActor
public final class BPMNCanvasBridge {
    weak var webView: DiagramCanvasWebView?

    init(webView: DiagramCanvasWebView? = nil) {
        self.webView = webView
    }

    public func exportSVG() async throws -> (svg: String, width: Int, height: Int) {
        guard let webView else {
            throw PlantUMLServiceError.exportFailed("BPMN canvas is not mounted.")
        }
        let raw = try await webView.callAsyncJavaScript(
            "return await window.exportBPMNSVG();",
            arguments: [:],
            in: nil,
            contentWorld: .page
        )
        guard let jsonString = raw as? String,
              let data = jsonString.data(using: .utf8),
              let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let svg = dict["svg"] as? String else {
            throw PlantUMLServiceError.exportFailed("Failed to extract SVG from BPMN modeler.")
        }
        let width = (dict["width"] as? NSNumber)?.intValue ?? 800
        let height = (dict["height"] as? NSNumber)?.intValue ?? 600
        return (svg, max(1, width), max(1, height))
    }

    public func rasterizePNG(targetWidth: Int, targetHeight: Int, backgroundHex: String?) async throws -> Data {
        guard let webView else {
            throw PlantUMLServiceError.exportFailed("BPMN canvas is not mounted.")
        }
        let raw = try await webView.callAsyncJavaScript(
            "return await window.rasterizeBPMNPNG(targetWidth, targetHeight, backgroundHex);",
            arguments: [
                "targetWidth": max(1, targetWidth),
                "targetHeight": max(1, targetHeight),
                "backgroundHex": backgroundHex ?? ""
            ],
            in: nil,
            contentWorld: .page
        )
        guard let b64 = raw as? String,
              let pngData = Data(base64Encoded: b64),
              !pngData.isEmpty else {
            throw PlantUMLServiceError.exportFailed("Failed to rasterize BPMN diagram to PNG.")
        }
        return pngData
    }
}

struct BPMNPreviewWebView: NSViewRepresentable {
    var xmlSource: String
    var importRevision: UInt64
    var documentIdentity: String
    var zoomPercent: Int
    var backdrop: CanvasBackdrop
    var zoomFitNonce: UUID
    var reloadNonce: UUID
    var isSimulationActive: Bool
    var simulationToggleNonce: UUID
    var simulationResetNonce: UUID

    var onAttachBridge: (BPMNCanvasBridge?) -> Void
    var onXMLChangedFromCanvas: (String, CGSize, Int) -> Void
    var onRendered: (CGSize, Int, Int, Int) -> Void
    var onImportError: (DiagramSyntaxError) -> Void
    var onZoomChangedFromViewport: (Int) -> Void
    var onSimulationChanged: (Bool) -> Void
    var resolveElementLine: (String) -> Int?
    var resolveCalledProcessLabel: (String) -> String?
    var onOpenCalledProcess: (String, String?, String?) -> Void
    var onNavigateToLine: (Int, String) -> Void
    var onCommentOnElement: ((String, Int?) -> Void)? = nil
    var highlightedElementID: String? = nil
    var onReloadRequested: () -> Void
    var onZoomToFitRequested: () -> Void
    var onResetZoomRequested: () -> Void
    var onCopyJPEGRequested: () -> Void
    var onExportJPEGRequested: () -> Void

    private static let messageNames = [
        "bpmnXMLChanged",
        "bpmnRendered",
        "bpmnImportError",
        "zoomChanged",
        "bpmnSimulationChanged",
        "bpmnContextMenuRequested",
        "bpmnOpenCalledProcess"
    ]

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> DiagramCanvasWebView {
        let config = TopographWebKit.makeConfiguration()
        config.setURLSchemeHandler(BPMNAssetSchemeHandler(), forURLScheme: "topograph-bpmn")

        let userContentController = WKUserContentController()
        let proxy = WeakScriptMessageProxy(target: context.coordinator)
        for name in Self.messageNames {
            userContentController.add(proxy, name: name)
        }
        config.userContentController = userContentController

        let webView = DiagramCanvasWebView(frame: NSRect(x: 0, y: 0, width: 640, height: 640), configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.onSafeReload = { [weak coordinator = context.coordinator] in
            coordinator?.handleSafeReloadFromWebView()
        }

        let bridge = BPMNCanvasBridge(webView: webView)
        context.coordinator.bridge = bridge
        context.coordinator.webView = webView
        context.coordinator.pendingXML = xmlSource
        context.coordinator.pendingDocIdentity = documentIdentity
        context.coordinator.pendingImportRevision = importRevision
        context.coordinator.lastImportRevision = importRevision
        context.coordinator.lastDocIdentity = documentIdentity
        context.coordinator.pendingZoom = zoomPercent
        context.coordinator.pendingBackdrop = backdrop
        context.coordinator.lastReloadNonce = reloadNonce
        context.coordinator.lastSimulationToggleNonce = simulationToggleNonce
        context.coordinator.lastSimulationResetNonce = simulationResetNonce

        onAttachBridge(bridge)

        if let modelerURL = URL(string: "topograph-bpmn://local/modeler.html") {
            webView.load(URLRequest(url: modelerURL))
        }
        return webView
    }

    func updateNSView(_ webView: DiagramCanvasWebView, context: Context) {
        context.coordinator.parent = self

        if context.coordinator.lastBackdrop != backdrop {
            context.coordinator.applyBackdrop(backdrop)
        }

        if context.coordinator.lastReloadNonce != reloadNonce {
            context.coordinator.lastReloadNonce = reloadNonce
            context.coordinator.pendingXML = xmlSource
            context.coordinator.pendingDocIdentity = documentIdentity
            context.coordinator.pendingImportRevision = importRevision
            context.coordinator.reloadModelerHTML()
            return
        }

        let docChanged = context.coordinator.lastDocIdentity != documentIdentity
        let revisionChanged = context.coordinator.lastImportRevision != importRevision
        if docChanged || revisionChanged {
            context.coordinator.importXML(
                xmlSource,
                documentIdentity: documentIdentity,
                revision: importRevision,
                preserveView: !docChanged
            )
        }

        if context.coordinator.lastZoom != zoomPercent {
            context.coordinator.applyZoom(zoomPercent)
        }

        if context.coordinator.lastZoomFitNonce != zoomFitNonce {
            context.coordinator.lastZoomFitNonce = zoomFitNonce
            context.coordinator.triggerZoomToFit()
        }

        if context.coordinator.lastSimulationToggleNonce != simulationToggleNonce {
            context.coordinator.lastSimulationToggleNonce = simulationToggleNonce
            context.coordinator.applySimulationMode(isSimulationActive)
        }

        if context.coordinator.lastSimulationResetNonce != simulationResetNonce {
            context.coordinator.lastSimulationResetNonce = simulationResetNonce
            context.coordinator.triggerSimulationReset()
        }

        if context.coordinator.lastHighlightedElementID != highlightedElementID {
            context.coordinator.lastHighlightedElementID = highlightedElementID
            context.coordinator.applyHighlightedElementID(highlightedElementID)
        }
    }

    static func dismantleNSView(_ nsView: DiagramCanvasWebView, coordinator: Coordinator) {
        nsView.onSafeReload = nil
        for name in messageNames {
            nsView.configuration.userContentController.removeScriptMessageHandler(forName: name)
        }
        coordinator.parent.onAttachBridge(nil)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: BPMNPreviewWebView
        weak var webView: DiagramCanvasWebView?
        var bridge: BPMNCanvasBridge?
        var isLoaded = false

        var lastImportRevision: UInt64 = 0
        var lastDocIdentity: String = ""
        var lastZoom: Int = 100
        var lastBackdrop: CanvasBackdrop = .grid
        var lastZoomFitNonce: UUID?
        var lastReloadNonce: UUID?
        var lastHighlightedElementID: String? = nil
        var lastSimulationToggleNonce: UUID?
        var lastSimulationResetNonce: UUID?

        var pendingXML: String = ""
        var pendingDocIdentity: String = ""
        var pendingImportRevision: UInt64 = 0
        var pendingZoom: Int = 100
        var pendingBackdrop: CanvasBackdrop = .grid

        private var pendingMenuElement: (line: Int, label: String)?
        private var pendingCallActivity: (calledElement: String, elementID: String, elementName: String?)?

        init(parent: BPMNPreviewWebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            applyBackdrop(pendingBackdrop)
            if !pendingXML.isEmpty {
                importXML(
                    pendingXML,
                    documentIdentity: pendingDocIdentity,
                    revision: pendingImportRevision,
                    preserveView: false
                )
            }
        }

        func reloadModelerHTML() {
            guard let webView, let url = URL(string: "topograph-bpmn://local/modeler.html") else { return }
            isLoaded = false
            webView.load(URLRequest(url: url))
        }

        func handleSafeReloadFromWebView() {
            parent.onReloadRequested()
        }

        func importXML(_ xml: String, documentIdentity: String, revision: UInt64, preserveView: Bool) {
            lastDocIdentity = documentIdentity
            lastImportRevision = revision
            pendingXML = xml
            pendingDocIdentity = documentIdentity
            pendingImportRevision = revision

            guard isLoaded, let webView, !xml.isEmpty else { return }
            let b64 = Data(xml.utf8).base64EncodedString()
            let escapedKey = jsStringLiteral(documentIdentity)
            let preserveFlag = preserveView ? "true" : "false"
            webView.evaluateJavaScript(
                "window.importBPMNXML('\(b64)', \(escapedKey), \(preserveFlag));",
                completionHandler: nil
            )
        }

        func applyZoom(_ zoom: Int) {
            lastZoom = zoom
            pendingZoom = zoom
            guard isLoaded, let webView else { return }
            webView.evaluateJavaScript("window.setZoom(\(zoom));", completionHandler: nil)
        }

        func applyBackdrop(_ mode: CanvasBackdrop) {
            lastBackdrop = mode
            pendingBackdrop = mode
            guard isLoaded, let webView else { return }
            webView.evaluateJavaScript("window.setBackdrop('\(mode.rawValue.lowercased())');", completionHandler: nil)
        }

        func triggerZoomToFit() {
            guard isLoaded, let webView else { return }
            webView.evaluateJavaScript("window.zoomToFit();", completionHandler: nil)
        }

        func applySimulationMode(_ active: Bool) {
            guard isLoaded, let webView else { return }
            webView.evaluateJavaScript("window.setSimulationMode(\(active ? "true" : "false"));", completionHandler: nil)
        }

        func triggerSimulationReset() {
            guard isLoaded, let webView else { return }
            webView.evaluateJavaScript("window.resetSimulation();", completionHandler: nil)
        }

        func applyHighlightedElementID(_ elementID: String?) {
            guard isLoaded, let webView else { return }
            if let id = elementID, !id.isEmpty,
               let data = try? JSONSerialization.data(withJSONObject: [id]),
               let json = String(data: data, encoding: .utf8) {
                webView.evaluateJavaScript("window.highlightStepElement && window.highlightStepElement((\(json))[0]);", completionHandler: nil)
            } else {
                webView.evaluateJavaScript("window.highlightStepElement && window.highlightStepElement(null);", completionHandler: nil)
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            switch message.name {
            case "bpmnXMLChanged":
                guard let body = message.body as? [String: Any],
                      let xml = body["xml"] as? String else { return }
                let w = (body["width"] as? NSNumber)?.doubleValue ?? 0
                let h = (body["height"] as? NSNumber)?.doubleValue ?? 0
                let count = (body["elementCount"] as? NSNumber)?.intValue ?? 0
                parent.onXMLChangedFromCanvas(xml, CGSize(width: w, height: h), count)

            case "bpmnRendered":
                guard let body = message.body as? [String: Any] else { return }
                let w = (body["width"] as? NSNumber)?.doubleValue ?? 0
                let h = (body["height"] as? NSNumber)?.doubleValue ?? 0
                let durationMs = (body["durationMs"] as? NSNumber)?.intValue ?? 0
                let zoomPct = (body["zoomPercent"] as? NSNumber)?.intValue ?? 100
                let count = (body["elementCount"] as? NSNumber)?.intValue ?? 0
                lastZoom = zoomPct
                parent.onRendered(CGSize(width: w, height: h), durationMs, zoomPct, count)

            case "bpmnImportError":
                guard let body = message.body as? [String: Any] else { return }
                let line = max(1, (body["line"] as? NSNumber)?.intValue ?? 1)
                let msg = (body["message"] as? String) ?? "Failed to import BPMN 2.0 XML."
                parent.onImportError(DiagramSyntaxError(line: line, message: msg))

            case "zoomChanged":
                if let value = (message.body as? NSNumber)?.intValue {
                    lastZoom = value
                    parent.onZoomChangedFromViewport(value)
                }

            case "bpmnSimulationChanged":
                if let active = (message.body as? NSNumber)?.boolValue {
                    parent.onSimulationChanged(active)
                } else if let active = message.body as? Bool {
                    parent.onSimulationChanged(active)
                }

            case "bpmnContextMenuRequested":
                if let payload = message.body as? [String: Any] {
                    handleContextMenuRequest(payload: payload)
                }

            case "bpmnOpenCalledProcess":
                guard let payload = message.body as? [String: Any],
                      let calledElement = payload["calledElement"] as? String else { return }
                let trimmed = calledElement.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                let elementID = (payload["elementId"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let elementName = (payload["elementName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                parent.onOpenCalledProcess(
                    trimmed,
                    elementID?.isEmpty == true ? nil : elementID,
                    elementName?.isEmpty == true ? nil : elementName
                )

            default:
                break
            }
        }

        private func handleContextMenuRequest(payload: [String: Any]) {
            guard let webView else { return }
            let elementID = (payload["elementId"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let calledElement = (payload["calledElement"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let elementName = (payload["elementName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let simActive = (payload["isSimulationActive"] as? NSNumber)?.boolValue ?? (payload["isSimulationActive"] as? Bool ?? false)
            let resolvedLine = elementID.isEmpty ? nil : parent.resolveElementLine(elementID)

            if !elementID.isEmpty {
                pendingMenuElement = (resolvedLine ?? 0, elementID)
            } else {
                pendingMenuElement = nil
            }

            let menu = StudioDiagramContextMenu(title: "BPMN Context Menu")
            menu.autoenablesItems = false

            if !calledElement.isEmpty {
                pendingCallActivity = (calledElement, elementID, elementName.isEmpty ? nil : elementName)
                let targetFile = parent.resolveCalledProcessLabel(calledElement)
                let title: String
                if simActive {
                    title = "Open Called Process “\(calledElement)” (Stop Simulation First)"
                } else if let targetFile {
                    title = "Open Called Process “\(calledElement)” → \(targetFile)"
                } else {
                    title = "Open Called Process “\(calledElement)”"
                }
                let openItem = NSMenuItem(
                    title: title,
                    action: simActive ? nil : #selector(handleOpenCalledProcessAction(_:)),
                    keyEquivalent: ""
                )
                openItem.target = simActive ? nil : self
                openItem.isEnabled = !simActive
                menu.addItem(openItem)
                menu.addItem(.separator())
            } else {
                pendingCallActivity = nil
            }

            if let line = resolvedLine {
                let goToItem = NSMenuItem(
                    title: "Go to “\(elementID)” (Line \(line))",
                    action: #selector(handleGoToAction(_:)),
                    keyEquivalent: ""
                )
                goToItem.target = self
                goToItem.isEnabled = true
                menu.addItem(goToItem)
            } else {
                let disabledItem = NSMenuItem(
                    title: "Go to XML (Right-click a BPMN element)",
                    action: nil,
                    keyEquivalent: ""
                )
                disabledItem.isEnabled = false
                menu.addItem(disabledItem)
            }

            if parent.onCommentOnElement != nil && !elementID.isEmpty {
                let commentItem = NSMenuItem(
                    title: "Comment on “\(elementID)”…",
                    action: #selector(handleCommentOnElementAction(_:)),
                    keyEquivalent: ""
                )
                commentItem.target = self
                commentItem.isEnabled = true
                menu.addItem(commentItem)
            }

            menu.addItem(.separator())

            let reloadItem = NSMenuItem(title: "Reload Diagram", action: #selector(handleReloadAction(_:)), keyEquivalent: "")
            reloadItem.target = self
            menu.addItem(reloadItem)

            let fitItem = NSMenuItem(title: "Zoom to Fit", action: #selector(handleZoomFitAction(_:)), keyEquivalent: "")
            fitItem.target = self
            menu.addItem(fitItem)

            let resetZoomItem = NSMenuItem(title: "Actual Size (100%)", action: #selector(handleResetZoomAction(_:)), keyEquivalent: "")
            resetZoomItem.target = self
            menu.addItem(resetZoomItem)

            menu.addItem(.separator())

            let copyJPEGItem = NSMenuItem(title: "Copy JPEG to Clipboard", action: #selector(handleCopyJPEGAction(_:)), keyEquivalent: "")
            copyJPEGItem.target = self
            menu.addItem(copyJPEGItem)

            let exportItem = NSMenuItem(title: "Export High-Res JPEG…", action: #selector(handleExportJPEGAction(_:)), keyEquivalent: "")
            exportItem.target = self
            menu.addItem(exportItem)

            let clientX = (payload["clientX"] as? NSNumber)?.doubleValue ?? Double(webView.bounds.midX)
            let clientY = (payload["clientY"] as? NSNumber)?.doubleValue ?? Double(webView.bounds.midY)

            let popupPoint: NSPoint
            if let window = webView.window {
                let winPt = window.convertPoint(fromScreen: NSEvent.mouseLocation)
                let viewPt = webView.convert(winPt, from: nil)
                if webView.bounds.contains(viewPt) {
                    popupPoint = viewPt
                } else {
                    popupPoint = NSPoint(
                        x: clientX,
                        y: webView.isFlipped ? clientY : (webView.bounds.height - clientY)
                    )
                }
            } else {
                popupPoint = NSPoint(
                    x: clientX,
                    y: webView.isFlipped ? clientY : (webView.bounds.height - clientY)
                )
            }

            menu.popUp(positioning: nil, at: popupPoint, in: webView)
        }

        @objc private func handleOpenCalledProcessAction(_ sender: NSMenuItem) {
            guard let target = pendingCallActivity else { return }
            pendingCallActivity = nil
            parent.onOpenCalledProcess(
                target.calledElement,
                target.elementID.isEmpty ? nil : target.elementID,
                target.elementName
            )
        }

        @objc private func handleGoToAction(_ sender: NSMenuItem) {
            guard let target = pendingMenuElement else { return }
            pendingMenuElement = nil
            parent.onNavigateToLine(target.line, target.label)
        }

        @objc private func handleCommentOnElementAction(_ sender: NSMenuItem) {
            guard let target = pendingMenuElement else { return }
            pendingMenuElement = nil
            parent.onCommentOnElement?(target.label, target.line > 0 ? target.line : nil)
        }

        @objc private func handleReloadAction(_ sender: Any?) { parent.onReloadRequested() }
        @objc private func handleZoomFitAction(_ sender: Any?) { parent.onZoomToFitRequested() }
        @objc private func handleResetZoomAction(_ sender: Any?) { parent.onResetZoomRequested() }
        @objc private func handleCopyJPEGAction(_ sender: Any?) { parent.onCopyJPEGRequested() }
        @objc private func handleExportJPEGAction(_ sender: Any?) { parent.onExportJPEGRequested() }

        private func jsStringLiteral(_ value: String) -> String {
            guard let data = try? JSONSerialization.data(withJSONObject: [value]),
                  let str = String(data: data, encoding: .utf8),
                  str.count >= 2 else {
                return "\"\""
            }
            return String(str.dropFirst().dropLast())
        }
    }

    private final class WeakScriptMessageProxy: NSObject, WKScriptMessageHandler {
        weak var target: WKScriptMessageHandler?
        init(target: WKScriptMessageHandler) {
            self.target = target
        }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            target?.userContentController(userContentController, didReceive: message)
        }
    }
}
