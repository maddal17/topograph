import AppKit
import TopographCore
import SwiftUI
import WebKit

enum CompareResourceLocator {
    static func sharedResourcesRootURL() -> URL? {
        let fm = FileManager.default
        if let resourceURL = Bundle.main.resourceURL {
            if fm.fileExists(atPath: resourceURL.appendingPathComponent("compare/compare.html").path) {
                return resourceURL
            }
        }
        let candidates = [
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true).appendingPathComponent("shared", isDirectory: true),
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true).appendingPathComponent("../shared", isDirectory: true),
            Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Resources", isDirectory: true),
            Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("shared", isDirectory: true)
        ]
        for candidate in candidates {
            if fm.fileExists(atPath: candidate.appendingPathComponent("compare/compare.html").path) {
                return candidate
            }
        }
        return nil
    }
}

final class CompareAssetSchemeHandler: NSObject, WKURLSchemeHandler, @unchecked Sendable {
    private let rootDirectoryURL: URL?

    init(rootDirectoryURL: URL? = CompareResourceLocator.sharedResourcesRootURL()) {
        self.rootDirectoryURL = rootDirectoryURL?.resolvingSymlinksInPath().standardizedFileURL
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url,
              let rootDir = rootDirectoryURL else {
            urlSchemeTask.didFailWithError(NSError(domain: "CompareResourceError", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Bundled Compare overlay resources were not found."
            ]))
            return
        }

        var relPath = url.path
        while relPath.hasPrefix("/") {
            relPath.removeFirst()
        }
        if relPath.isEmpty {
            relPath = "compare/compare.html"
        }

        guard relPath.hasPrefix("compare/") || relPath.hasPrefix("bpmn/") else {
            urlSchemeTask.didFailWithError(NSError(domain: "CompareResourceError", code: 403, userInfo: [
                NSLocalizedDescriptionKey: "Forbidden resource path: \(relPath)"
            ]))
            return
        }

        let targetURL = rootDir.appendingPathComponent(relPath, isDirectory: false)
            .resolvingSymlinksInPath()
            .standardizedFileURL

        let rootPrefix = rootDir.path.hasSuffix("/") ? rootDir.path : rootDir.path + "/"
        guard targetURL.path == rootDir.path || targetURL.path.hasPrefix(rootPrefix),
              let data = try? Data(contentsOf: targetURL) else {
            urlSchemeTask.didFailWithError(NSError(domain: "CompareResourceError", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Missing Compare resource: \(relPath)"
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

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {}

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

struct ComparePreviewWebView: NSViewRepresentable {
    var payloadJSON: String
    var payloadRevision: UInt64
    var sessionNonce: UUID
    var lens: CompareLens
    var onionOpacity: Double
    var contextOpacity: Double
    var autoAlign: Bool
    var showAdded: Bool
    var showRemoved: Bool
    var showModified: Bool
    var showMoved: Bool
    var selectedItemID: String?
    var focusItemRequest: (id: String, nonce: UUID)?
    var isBlinkingBase: Bool
    var backdrop: CanvasBackdrop
    var zoomPercent: Int
    var zoomFitNonce: UUID

    var onCompareReady: (String?, Double) -> Void
    var onCompareError: (String) -> Void
    var onItemSelected: (String) -> Void
    var onLensRequested: (CompareLens) -> Void
    var onZoomChangedFromViewport: (Int) -> Void

    private static let messageNames = [
        "compareReady",
        "compareError",
        "compareItemSelected",
        "compareLensRequested",
        "zoomChanged"
    ]

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> DiagramCanvasWebView {
        let config = TopographWebKit.makeConfiguration()
        config.setURLSchemeHandler(CompareAssetSchemeHandler(), forURLScheme: "topograph-compare")

        let ucc = WKUserContentController()
        let proxy = WeakScriptMessageProxy(target: context.coordinator)
        for name in Self.messageNames {
            ucc.add(proxy, name: name)
        }
        config.userContentController = ucc

        let webView = DiagramCanvasWebView(frame: NSRect(x: 0, y: 0, width: 640, height: 640), configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")

        context.coordinator.webView = webView
        context.coordinator.lastSessionNonce = sessionNonce
        context.coordinator.pendingPayloadJSON = payloadJSON
        context.coordinator.pendingPayloadRevision = payloadRevision
        context.coordinator.lastBackdrop = backdrop
        context.coordinator.pendingBackdrop = backdrop

        if let url = URL(string: "topograph-compare://local/compare/compare.html") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateNSView(_ webView: DiagramCanvasWebView, context: Context) {
        context.coordinator.parent = self

        if context.coordinator.lastBackdrop != backdrop {
            context.coordinator.applyBackdrop(backdrop)
        }

        let sessionChanged = context.coordinator.lastSessionNonce != sessionNonce
        if sessionChanged {
            context.coordinator.lastSessionNonce = sessionNonce
        }

        if context.coordinator.lastPayloadRevision != payloadRevision && !payloadJSON.isEmpty {
            context.coordinator.applyPayload(payloadJSON, revision: payloadRevision, preserveView: !sessionChanged)
        }

        let optionsSig = "\(lens.rawValue)|\(onionOpacity)|\(contextOpacity)|\(autoAlign)|\(showAdded)|\(showRemoved)|\(showModified)|\(showMoved)|\(selectedItemID ?? "")"
        if context.coordinator.lastOptionsSig != optionsSig {
            context.coordinator.lastOptionsSig = optionsSig
            context.coordinator.applyOptions()
        }

        if context.coordinator.lastBlinkBase != isBlinkingBase {
            context.coordinator.lastBlinkBase = isBlinkingBase
            context.coordinator.applyBlinkBase(isBlinkingBase)
        }

        if context.coordinator.lastZoom != zoomPercent {
            context.coordinator.applyZoom(zoomPercent)
        }

        if context.coordinator.lastZoomFitNonce != zoomFitNonce {
            context.coordinator.lastZoomFitNonce = zoomFitNonce
            context.coordinator.triggerZoomToFit()
        }

        if let req = focusItemRequest, context.coordinator.lastFocusNonce != req.nonce {
            context.coordinator.lastFocusNonce = req.nonce
            context.coordinator.focusItem(req.id)
        }
    }

    static func dismantleNSView(_ nsView: DiagramCanvasWebView, coordinator: Coordinator) {
        for name in messageNames {
            nsView.configuration.userContentController.removeScriptMessageHandler(forName: name)
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: ComparePreviewWebView
        weak var webView: DiagramCanvasWebView?
        var isLoaded = false

        var lastPayloadRevision: UInt64 = 0
        var lastSessionNonce: UUID?
        var lastOptionsSig: String = ""
        var lastBlinkBase: Bool = false
        var lastZoom: Int = 100
        var lastBackdrop: CanvasBackdrop = .grid
        var lastZoomFitNonce: UUID?
        var lastFocusNonce: UUID?

        var pendingPayloadJSON: String = ""
        var pendingPayloadRevision: UInt64 = 0
        var pendingBackdrop: CanvasBackdrop = .grid

        init(parent: ComparePreviewWebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            applyBackdrop(pendingBackdrop)
            applyOptions()
            if !pendingPayloadJSON.isEmpty {
                applyPayload(pendingPayloadJSON, revision: pendingPayloadRevision, preserveView: false)
            }
        }

        func applyPayload(_ json: String, revision: UInt64, preserveView: Bool) {
            lastPayloadRevision = revision
            pendingPayloadJSON = json
            pendingPayloadRevision = revision
            guard isLoaded, let webView, !json.isEmpty else { return }
            let b64 = Data(json.utf8).base64EncodedString()
            webView.evaluateJavaScript("window.setComparePayload('\(b64)', \(preserveView ? "true" : "false"));", completionHandler: nil)
        }

        func applyOptions() {
            guard isLoaded, let webView else { return }
            let opts: [String: Any] = [
                "lens": parent.lens.rawValue,
                "onionOpacity": parent.onionOpacity,
                "contextOpacity": parent.contextOpacity,
                "autoAlign": parent.autoAlign,
                "showAdded": parent.showAdded,
                "showRemoved": parent.showRemoved,
                "showModified": parent.showModified,
                "showMoved": parent.showMoved,
                "selectedItemId": parent.selectedItemID ?? NSNull()
            ]
            guard let data = try? JSONSerialization.data(withJSONObject: opts),
                  let json = String(data: data, encoding: .utf8) else { return }
            webView.evaluateJavaScript("window.setCompareOptions(\(json));", completionHandler: nil)
        }

        func applyBlinkBase(_ active: Bool) {
            guard isLoaded, let webView else { return }
            webView.evaluateJavaScript("window.setBlinkBase(\(active ? "true" : "false"));", completionHandler: nil)
        }

        func focusItem(_ id: String) {
            guard isLoaded, let webView else { return }
            if let data = try? JSONSerialization.data(withJSONObject: [id]),
               let arr = String(data: data, encoding: .utf8),
               arr.count >= 2 {
                let lit = String(arr.dropFirst().dropLast())
                webView.evaluateJavaScript("window.focusDiffItem(\(lit));", completionHandler: nil)
            }
        }

        func applyZoom(_ zoom: Int) {
            lastZoom = zoom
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

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            switch message.name {
            case "compareReady":
                let body = message.body as? [String: Any]
                let strategy = body?["strategy"] as? String
                let drift = (body?["layoutDriftPx"] as? NSNumber)?.doubleValue ?? 0
                parent.onCompareReady(strategy, drift)
            case "compareError":
                if let msg = message.body as? String {
                    parent.onCompareError(msg)
                }
            case "compareItemSelected":
                if let body = message.body as? [String: Any],
                   let itemId = body["itemId"] as? String {
                    parent.onItemSelected(itemId)
                }
            case "compareLensRequested":
                if let raw = message.body as? String,
                   let lens = CompareLens(rawValue: raw) {
                    parent.onLensRequested(lens)
                }
            case "zoomChanged":
                if let val = (message.body as? NSNumber)?.intValue {
                    lastZoom = val
                    parent.onZoomChangedFromViewport(val)
                }
            default:
                break
            }
        }
    }

    private final class WeakScriptMessageProxy: NSObject, WKScriptMessageHandler {
        weak var target: WKScriptMessageHandler?
        init(target: WKScriptMessageHandler) { self.target = target }
        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            target?.userContentController(userContentController, didReceive: message)
        }
    }
}
