import AppKit
import TopographCore
import SwiftUI
import WebKit

enum WhiteboardResourceLocator {
    static func drawioDirectoryURL() -> URL? {
        let fm = FileManager.default
        if let resourceURL = Bundle.main.resourceURL {
            let bundled = resourceURL.appendingPathComponent("drawio", isDirectory: true)
            if fm.fileExists(atPath: bundled.appendingPathComponent("whiteboard.html").path) {
                return bundled
            }
        }

        let candidates = [
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("shared/drawio", isDirectory: true),
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("../shared/drawio", isDirectory: true),
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("Resources/drawio", isDirectory: true),
            Bundle.main.bundleURL
                .deletingLastPathComponent()
                .appendingPathComponent("Resources/drawio", isDirectory: true),
            Bundle.main.bundleURL
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("shared/drawio", isDirectory: true)
        ]
        for candidate in candidates {
            if fm.fileExists(atPath: candidate.appendingPathComponent("whiteboard.html").path) {
                return candidate
            }
        }
        return nil
    }
}

final class WhiteboardAssetSchemeHandler: NSObject, WKURLSchemeHandler, @unchecked Sendable {
    private let rootDirectoryURL: URL?

    init(rootDirectoryURL: URL? = WhiteboardResourceLocator.drawioDirectoryURL()) {
        self.rootDirectoryURL = rootDirectoryURL?.resolvingSymlinksInPath().standardizedFileURL
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              let rootDir = rootDirectoryURL else {
            urlSchemeTask.didFailWithError(NSError(domain: "WhiteboardResourceError", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Bundled Whiteboard resources were not found."
            ]))
            return
        }

        var relPath = url.path
        while relPath.hasPrefix("/") {
            relPath.removeFirst()
        }
        if relPath.isEmpty {
            relPath = "whiteboard.html"
        }

        let targetURL = rootDir.appendingPathComponent(relPath, isDirectory: false)
            .resolvingSymlinksInPath()
            .standardizedFileURL

        let rootPrefix = rootDir.path.hasSuffix("/") ? rootDir.path : rootDir.path + "/"
        guard targetURL.path == rootDir.path || targetURL.path.hasPrefix(rootPrefix),
              let data = try? Data(contentsOf: targetURL) else {
            urlSchemeTask.didFailWithError(NSError(domain: "WhiteboardResourceError", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Missing Whiteboard resource: \(relPath)"
            ]))
            return
        }

        let mimeType = Self.mimeType(forPathExtension: targetURL.pathExtension.lowercased())
        let response = URLResponse(
            url: url,
            mimeType: mimeType,
            expectedContentLength: data.count,
            textEncodingName: (mimeType.hasPrefix("text/") || mimeType == "application/javascript") ? "utf-8" : nil
        )
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {}

    private static func mimeType(forPathExtension ext: String) -> String {
        switch ext {
        case "html", "htm": return "text/html"
        case "js": return "application/javascript"
        case "css": return "text/css"
        case "svg": return "image/svg+xml"
        case "json": return "application/json"
        default: return "application/octet-stream"
        }
    }
}

@MainActor
public struct WhiteboardInspectorState: Equatable, Sendable {
    public struct CanvasOptions: Equatable, Sendable {
        public var gridEnabled: Bool = true
        public var gridSize: Double = 20
        public var snapToGrid: Bool = true
        public var guidesEnabled: Bool = true
        public var pageView: Bool = false

        public init() {}
    }

    public var selectionCount: Int = 0
    public var selectedId: String = ""
    public var hasVertex: Bool = false
    public var hasEdge: Bool = false
    public var label: String = ""
    public var fillColor: String = "#ffffff"
    public var hasFill: Bool = true
    public var gradientColor: String = ""
    public var hasGradient: Bool = false
    public var strokeColor: String = "#475569"
    public var hasStroke: Bool = true
    public var strokeWidth: Double = 1.5
    public var dashStyle: String = "solid"
    public var opacity: Double = 100
    public var rounded: Bool = true
    public var arcSize: Double = 14
    public var shadow: Bool = false
    public var fontFamily: String = "System"
    public var fontSize: Double = 13
    public var fontColor: String = "#0f172a"
    public var bold: Bool = false
    public var italic: Bool = false
    public var underline: Bool = false
    public var align: String = "center"
    public var verticalAlign: String = "middle"
    public var verticalLabelPosition: String = "middle"
    public var edgeRoute: String = "orthogonal"
    public var edgeRounded: Bool = true
    public var startArrow: String = "none"
    public var endArrow: String = "classic"
    public var x: Int = 0
    public var y: Int = 0
    public var width: Int = 140
    public var height: Int = 64
    public var rotation: Int = 0
    public var canvas: CanvasOptions = CanvasOptions()

    public init() {}

    static func parse(from dict: [String: Any]) -> WhiteboardInspectorState {
        var s = WhiteboardInspectorState()
        s.selectionCount = (dict["selectionCount"] as? NSNumber)?.intValue ?? 0
        s.selectedId = dict["selectedId"] as? String ?? ""
        s.hasVertex = (dict["hasVertex"] as? NSNumber)?.boolValue ?? false
        s.hasEdge = (dict["hasEdge"] as? NSNumber)?.boolValue ?? false
        s.label = dict["label"] as? String ?? ""
        s.fillColor = dict["fillColor"] as? String ?? "#ffffff"
        s.hasFill = (dict["hasFill"] as? NSNumber)?.boolValue ?? true
        s.gradientColor = dict["gradientColor"] as? String ?? ""
        s.hasGradient = (dict["hasGradient"] as? NSNumber)?.boolValue ?? false
        s.strokeColor = dict["strokeColor"] as? String ?? "#475569"
        s.hasStroke = (dict["hasStroke"] as? NSNumber)?.boolValue ?? true
        s.strokeWidth = (dict["strokeWidth"] as? NSNumber)?.doubleValue ?? 1.5
        s.dashStyle = dict["dashStyle"] as? String ?? "solid"
        s.opacity = (dict["opacity"] as? NSNumber)?.doubleValue ?? 100
        s.rounded = (dict["rounded"] as? NSNumber)?.boolValue ?? true
        s.arcSize = (dict["arcSize"] as? NSNumber)?.doubleValue ?? 14
        s.shadow = (dict["shadow"] as? NSNumber)?.boolValue ?? false
        s.fontFamily = dict["fontFamily"] as? String ?? "System"
        s.fontSize = (dict["fontSize"] as? NSNumber)?.doubleValue ?? 13
        s.fontColor = dict["fontColor"] as? String ?? "#0f172a"
        s.bold = (dict["bold"] as? NSNumber)?.boolValue ?? false
        s.italic = (dict["italic"] as? NSNumber)?.boolValue ?? false
        s.underline = (dict["underline"] as? NSNumber)?.boolValue ?? false
        s.align = dict["align"] as? String ?? "center"
        s.verticalAlign = dict["verticalAlign"] as? String ?? "middle"
        s.verticalLabelPosition = dict["verticalLabelPosition"] as? String ?? "middle"
        s.edgeRoute = dict["edgeRoute"] as? String ?? "orthogonal"
        s.edgeRounded = (dict["edgeRounded"] as? NSNumber)?.boolValue ?? true
        s.startArrow = dict["startArrow"] as? String ?? "none"
        s.endArrow = dict["endArrow"] as? String ?? "classic"
        s.x = (dict["x"] as? NSNumber)?.intValue ?? 0
        s.y = (dict["y"] as? NSNumber)?.intValue ?? 0
        s.width = (dict["width"] as? NSNumber)?.intValue ?? 140
        s.height = (dict["height"] as? NSNumber)?.intValue ?? 64
        s.rotation = (dict["rotation"] as? NSNumber)?.intValue ?? 0

        if let canvasDict = dict["canvas"] as? [String: Any] {
            s.canvas.gridEnabled = (canvasDict["gridEnabled"] as? NSNumber)?.boolValue ?? true
            s.canvas.gridSize = (canvasDict["gridSize"] as? NSNumber)?.doubleValue ?? 20
            s.canvas.snapToGrid = (canvasDict["snapToGrid"] as? NSNumber)?.boolValue ?? true
            s.canvas.guidesEnabled = (canvasDict["guidesEnabled"] as? NSNumber)?.boolValue ?? true
            s.canvas.pageView = (canvasDict["pageView"] as? NSNumber)?.boolValue ?? false
        }
        return s
    }
}

@MainActor
public final class WhiteboardCanvasBridge {
    weak var webView: DiagramCanvasWebView?

    init(webView: DiagramCanvasWebView? = nil) {
        self.webView = webView
    }

    public func applyStylePatch(_ patch: [String: Any]) {
        guard let webView else { return }
        webView.callAsyncJavaScript(
            "window.applyWhiteboardStylePatch(patch);",
            arguments: ["patch": patch],
            in: nil,
            in: .page,
            completionHandler: nil
        )
    }

    public func applyGeometryPatch(_ patch: [String: Any]) {
        guard let webView else { return }
        webView.callAsyncJavaScript(
            "window.applyWhiteboardGeometryPatch(patch);",
            arguments: ["patch": patch],
            in: nil,
            in: .page,
            completionHandler: nil
        )
    }

    public func runAction(_ action: String, value: Any? = nil) {
        guard let webView else { return }
        var args: [String: Any] = ["action": action]
        if let value {
            args["val"] = value
        }
        webView.callAsyncJavaScript(
            value != nil ? "window.runWhiteboardAction(action, val);" : "window.runWhiteboardAction(action);",
            arguments: args,
            in: nil,
            in: .page,
            completionHandler: nil
        )
    }

    public func exportSVG() async throws -> (svg: String, width: Int, height: Int) {
        guard let webView else {
            throw PlantUMLServiceError.exportFailed("Whiteboard canvas is not mounted.")
        }
        let raw = try await webView.callAsyncJavaScript(
            "return await window.exportWhiteboardSVG();",
            arguments: [:],
            in: nil,
            contentWorld: .page
        )
        guard let jsonString = raw as? String,
              let data = jsonString.data(using: .utf8),
              let dict = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let svg = dict["svg"] as? String else {
            throw PlantUMLServiceError.exportFailed("Failed to extract SVG from whiteboard.")
        }
        let width = (dict["width"] as? NSNumber)?.intValue ?? 800
        let height = (dict["height"] as? NSNumber)?.intValue ?? 600
        return (svg, max(1, width), max(1, height))
    }

    public func rasterizePNG(targetWidth: Int, targetHeight: Int, backgroundHex: String?) async throws -> Data {
        guard let webView else {
            throw PlantUMLServiceError.exportFailed("Whiteboard canvas is not mounted.")
        }
        let raw = try await webView.callAsyncJavaScript(
            "return await window.rasterizeWhiteboardPNG(targetWidth, targetHeight, backgroundHex);",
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
            throw PlantUMLServiceError.exportFailed("Failed to rasterize whiteboard diagram to PNG.")
        }
        return pngData
    }
}

struct WhiteboardPreviewWebView: NSViewRepresentable {
    var xmlSource: String
    var importRevision: UInt64
    var documentIdentity: String
    var zoomPercent: Int
    var backdrop: CanvasBackdrop
    var snapToGrid: Bool
    var zoomFitNonce: UUID
    var reloadNonce: UUID

    var onAttachBridge: (WhiteboardCanvasBridge?) -> Void
    var onXMLChangedFromCanvas: (String, CGSize, Int) -> Void
    var onRendered: (CGSize, Int, Int, Int) -> Void
    var onImportError: (DiagramSyntaxError) -> Void
    var onSelectionChanged: (WhiteboardInspectorState) -> Void
    var onZoomChangedFromViewport: (Int) -> Void
    var onReloadRequested: () -> Void

    private static let messageNames = [
        "whiteboardXMLChanged",
        "whiteboardRendered",
        "whiteboardImportError",
        "whiteboardSelectionChanged",
        "zoomChanged"
    ]

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> DiagramCanvasWebView {
        let config = TopographWebKit.makeConfiguration()
        config.setURLSchemeHandler(WhiteboardAssetSchemeHandler(), forURLScheme: "topograph-drawio")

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

        let bridge = WhiteboardCanvasBridge(webView: webView)
        context.coordinator.bridge = bridge
        context.coordinator.webView = webView
        context.coordinator.pendingXML = xmlSource
        context.coordinator.pendingDocIdentity = documentIdentity
        context.coordinator.pendingImportRevision = importRevision
        context.coordinator.lastImportRevision = importRevision
        context.coordinator.lastDocIdentity = documentIdentity
        context.coordinator.pendingZoom = zoomPercent
        context.coordinator.pendingBackdrop = backdrop
        context.coordinator.pendingSnapToGrid = snapToGrid
        context.coordinator.lastReloadNonce = reloadNonce

        onAttachBridge(bridge)

        if let boardURL = URL(string: "topograph-drawio://local/whiteboard.html") {
            webView.load(URLRequest(url: boardURL))
        }
        return webView
    }

    func updateNSView(_ webView: DiagramCanvasWebView, context: Context) {
        context.coordinator.parent = self

        if context.coordinator.lastBackdrop != backdrop {
            context.coordinator.applyBackdrop(backdrop)
        }

        if context.coordinator.lastSnapToGrid != snapToGrid {
            context.coordinator.applySnapToGrid(snapToGrid)
        }

        if context.coordinator.lastReloadNonce != reloadNonce {
            context.coordinator.lastReloadNonce = reloadNonce
            context.coordinator.pendingXML = xmlSource
            context.coordinator.pendingDocIdentity = documentIdentity
            context.coordinator.pendingImportRevision = importRevision
            context.coordinator.reloadWhiteboardHTML()
            return
        }

        let docChanged = context.coordinator.lastDocIdentity != documentIdentity
        let revisionChanged = context.coordinator.lastImportRevision != importRevision
        if docChanged || revisionChanged {
            context.coordinator.importXML(
                xmlSource,
                documentIdentity: documentIdentity,
                revision: importRevision
            )
        }

        if context.coordinator.lastZoom != zoomPercent {
            context.coordinator.applyZoom(zoomPercent)
        }

        if context.coordinator.lastZoomFitNonce != zoomFitNonce {
            context.coordinator.lastZoomFitNonce = zoomFitNonce
            context.coordinator.triggerZoomToFit()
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
        var parent: WhiteboardPreviewWebView
        weak var webView: DiagramCanvasWebView?
        var bridge: WhiteboardCanvasBridge?
        var isLoaded = false

        var lastImportRevision: UInt64 = 0
        var lastDocIdentity: String = ""
        var lastZoom: Int = 100
        var lastBackdrop: CanvasBackdrop = .grid
        var lastSnapToGrid: Bool = true
        var lastZoomFitNonce: UUID?
        var lastReloadNonce: UUID?

        var pendingXML: String = ""
        var pendingDocIdentity: String = ""
        var pendingImportRevision: UInt64 = 0
        var pendingZoom: Int = 100
        var pendingBackdrop: CanvasBackdrop = .grid
        var pendingSnapToGrid: Bool = true

        init(parent: WhiteboardPreviewWebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            applyBackdrop(pendingBackdrop)
            applySnapToGrid(pendingSnapToGrid)
            if !pendingXML.isEmpty {
                importXML(
                    pendingXML,
                    documentIdentity: pendingDocIdentity,
                    revision: pendingImportRevision
                )
            }
        }

        func reloadWhiteboardHTML() {
            guard let webView, let url = URL(string: "topograph-drawio://local/whiteboard.html") else { return }
            isLoaded = false
            webView.load(URLRequest(url: url))
        }

        func handleSafeReloadFromWebView() {
            parent.onReloadRequested()
        }

        func importXML(_ xml: String, documentIdentity: String, revision: UInt64) {
            lastDocIdentity = documentIdentity
            lastImportRevision = revision
            pendingXML = xml
            pendingDocIdentity = documentIdentity
            pendingImportRevision = revision

            guard isLoaded, let webView, !xml.isEmpty else { return }
            webView.callAsyncJavaScript(
                "window.importWhiteboardXML(xml, docId, revision);",
                arguments: [
                    "xml": xml,
                    "docId": documentIdentity,
                    "revision": Int(revision)
                ],
                in: nil,
                in: .page,
                completionHandler: nil
            )
        }

        func applyZoom(_ zoom: Int) {
            lastZoom = zoom
            pendingZoom = zoom
            guard isLoaded, let webView else { return }
            webView.evaluateJavaScript("window.setZoomPercent(\(zoom));", completionHandler: nil)
        }

        func applyBackdrop(_ mode: CanvasBackdrop) {
            lastBackdrop = mode
            pendingBackdrop = mode
            guard isLoaded, let webView else { return }
            webView.evaluateJavaScript("window.setBackdrop('\(mode.rawValue.lowercased())');", completionHandler: nil)
        }

        func applySnapToGrid(_ enabled: Bool) {
            lastSnapToGrid = enabled
            pendingSnapToGrid = enabled
            guard isLoaded, let webView else { return }
            webView.evaluateJavaScript("window.setSnapToGrid(\(enabled ? "true" : "false"));", completionHandler: nil)
        }

        func triggerZoomToFit() {
            guard isLoaded, let webView else { return }
            webView.evaluateJavaScript("window.zoomToFit();", completionHandler: nil)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            switch message.name {
            case "whiteboardXMLChanged":
                guard let body = message.body as? [String: Any],
                      let xml = body["xml"] as? String else { return }
                let w = (body["width"] as? NSNumber)?.doubleValue ?? 0
                let h = (body["height"] as? NSNumber)?.doubleValue ?? 0
                let count = (body["elementCount"] as? NSNumber)?.intValue ?? 0
                parent.onXMLChangedFromCanvas(xml, CGSize(width: w, height: h), count)

            case "whiteboardRendered":
                guard let body = message.body as? [String: Any] else { return }
                let w = (body["width"] as? NSNumber)?.doubleValue ?? 0
                let h = (body["height"] as? NSNumber)?.doubleValue ?? 0
                let durationMs = (body["durationMs"] as? NSNumber)?.intValue ?? 0
                let zoomPct = (body["zoomPercent"] as? NSNumber)?.intValue ?? 100
                let count = (body["elementCount"] as? NSNumber)?.intValue ?? 0
                lastZoom = zoomPct
                parent.onRendered(CGSize(width: w, height: h), durationMs, zoomPct, count)

            case "whiteboardImportError":
                guard let body = message.body as? [String: Any] else { return }
                let line = max(1, (body["line"] as? NSNumber)?.intValue ?? 1)
                let msg = (body["message"] as? String) ?? "Failed to parse Whiteboard XML."
                parent.onImportError(DiagramSyntaxError(line: line, message: msg))

            case "whiteboardSelectionChanged":
                guard let body = message.body as? [String: Any] else { return }
                parent.onSelectionChanged(WhiteboardInspectorState.parse(from: body))

            case "zoomChanged":
                if let body = message.body as? [String: Any],
                   let value = (body["zoomPercent"] as? NSNumber)?.intValue {
                    lastZoom = value
                    parent.onZoomChangedFromViewport(value)
                } else if let value = (message.body as? NSNumber)?.intValue {
                    lastZoom = value
                    parent.onZoomChangedFromViewport(value)
                }

            default:
                break
            }
        }
    }
}
