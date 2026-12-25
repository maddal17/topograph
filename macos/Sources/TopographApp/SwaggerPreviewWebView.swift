import AppKit
import TopographCore
import SwiftUI
import WebKit

enum SwaggerResourceLocator {
    static func swaggerDirectoryURL() -> URL? {
        let fm = FileManager.default
        if let resourceURL = Bundle.main.resourceURL {
            let bundled = resourceURL.appendingPathComponent("swagger", isDirectory: true)
            if fm.fileExists(atPath: bundled.appendingPathComponent("swagger.html").path) {
                return bundled
            }
        }

        let candidates = [
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("shared/swagger", isDirectory: true),
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("../shared/swagger", isDirectory: true),
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("Resources/swagger", isDirectory: true),
            Bundle.main.bundleURL
                .deletingLastPathComponent()
                .appendingPathComponent("Resources/swagger", isDirectory: true),
            Bundle.main.bundleURL
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("shared/swagger", isDirectory: true)
        ]
        for candidate in candidates {
            if fm.fileExists(atPath: candidate.appendingPathComponent("swagger.html").path) {
                return candidate
            }
        }
        return nil
    }
}

final class SwaggerSpecStore: @unchecked Sendable {
    private let lock = NSLock()
    private var specData = Data()
    private var mimeType = "application/json"

    func update(source: String) {
        let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
        let isJSON = trimmed.hasPrefix("{") || trimmed.hasPrefix("[")
        let data = source.data(using: .utf8) ?? Data()
        lock.lock()
        specData = data
        mimeType = isJSON ? "application/json" : "application/yaml"
        lock.unlock()
    }

    func snapshot() -> (data: Data, mimeType: String) {
        lock.lock()
        let result = (specData, mimeType)
        lock.unlock()
        return result
    }
}

final class SwaggerAssetSchemeHandler: NSObject, WKURLSchemeHandler, @unchecked Sendable {
    private let rootDirectoryURL: URL?
    private let specStore: SwaggerSpecStore

    init(
        rootDirectoryURL: URL? = SwaggerResourceLocator.swaggerDirectoryURL(),
        specStore: SwaggerSpecStore
    ) {
        self.rootDirectoryURL = rootDirectoryURL?.resolvingSymlinksInPath().standardizedFileURL
        self.specStore = specStore
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(NSError(domain: "SwaggerResourceError", code: 400, userInfo: nil))
            return
        }

        var relPath = url.path
        while relPath.hasPrefix("/") {
            relPath.removeFirst()
        }
        if relPath.isEmpty {
            relPath = "swagger.html"
        }

        if relPath == "spec.json" || relPath == "spec.yaml" {
            let snap = specStore.snapshot()
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: [
                    "Content-Type": "\(snap.mimeType); charset=utf-8",
                    "Cache-Control": "no-store"
                ]
            ) ?? URLResponse(
                url: url,
                mimeType: snap.mimeType,
                expectedContentLength: snap.data.count,
                textEncodingName: "utf-8"
            )
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(snap.data)
            urlSchemeTask.didFinish()
            return
        }

        guard let rootDir = rootDirectoryURL else {
            urlSchemeTask.didFailWithError(NSError(domain: "SwaggerResourceError", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Bundled Swagger UI resources were not found."
            ]))
            return
        }

        let targetURL = rootDir.appendingPathComponent(relPath, isDirectory: false)
            .resolvingSymlinksInPath()
            .standardizedFileURL

        let rootPrefix = rootDir.path.hasSuffix("/") ? rootDir.path : rootDir.path + "/"
        guard targetURL.path == rootDir.path || targetURL.path.hasPrefix(rootPrefix),
              let data = try? Data(contentsOf: targetURL) else {
            urlSchemeTask.didFailWithError(NSError(domain: "SwaggerResourceError", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Missing Swagger resource: \(relPath)"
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
        case "png": return "image/png"
        case "json": return "application/json"
        default: return "application/octet-stream"
        }
    }
}

struct SwaggerPreviewWebView: NSViewRepresentable {
    var specSource: String
    var specRevision: UInt64
    var documentIdentity: String
    var zoomPercent: Int
    var backdrop: CanvasBackdrop
    var reloadNonce: UUID
    var onRendered: (_ durationMs: Int, _ endpointCount: Int, _ title: String?) -> Void
    var onError: (DiagramSyntaxError) -> Void
    var onZoomChangedFromViewport: (Int) -> Void
    var onReloadRequested: () -> Void
    var onResetZoomRequested: () -> Void

    private static let messageNames = ["swaggerRendered", "swaggerError", "zoomChanged"]

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> WKWebView {
        let specStore = SwaggerSpecStore()
        specStore.update(source: specSource)
        context.coordinator.specStore = specStore

        let config = TopographWebKit.makeConfiguration()
        config.setURLSchemeHandler(SwaggerAssetSchemeHandler(specStore: specStore), forURLScheme: "topograph-swagger")

        let userContentController = WKUserContentController()
        let proxy = WeakScriptMessageProxy(target: context.coordinator)
        for name in Self.messageNames {
            userContentController.add(proxy, name: name)
        }
        config.userContentController = userContentController

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 640, height: 640), configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.pageZoom = max(0.25, min(2.5, CGFloat(zoomPercent) / 100.0))

        context.coordinator.webView = webView
        context.coordinator.pendingSource = specSource
        context.coordinator.pendingRevision = specRevision
        context.coordinator.pendingDocIdentity = documentIdentity
        context.coordinator.lastRevision = specRevision
        context.coordinator.lastDocIdentity = documentIdentity
        context.coordinator.lastZoom = zoomPercent
        context.coordinator.pendingZoom = zoomPercent
        context.coordinator.pendingBackdrop = backdrop
        context.coordinator.lastReloadNonce = reloadNonce

        if let htmlURL = URL(string: "topograph-swagger://app/swagger.html") {
            webView.load(URLRequest(url: htmlURL))
        }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self

        if context.coordinator.lastBackdrop != backdrop {
            context.coordinator.applyBackdrop(backdrop)
        }

        if context.coordinator.lastReloadNonce != reloadNonce {
            context.coordinator.lastReloadNonce = reloadNonce
            context.coordinator.pendingSource = specSource
            context.coordinator.pendingRevision = specRevision
            context.coordinator.pendingDocIdentity = documentIdentity
            context.coordinator.reloadHTML()
            return
        }

        let docChanged = context.coordinator.lastDocIdentity != documentIdentity
        let revChanged = context.coordinator.lastRevision != specRevision
        if docChanged || revChanged {
            context.coordinator.loadSpec(specSource, documentIdentity: documentIdentity, revision: specRevision)
        }

        if context.coordinator.lastZoom != zoomPercent {
            context.coordinator.applyZoom(zoomPercent)
        }
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        for name in messageNames {
            nsView.configuration.userContentController.removeScriptMessageHandler(forName: name)
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: SwaggerPreviewWebView
        weak var webView: WKWebView?
        var specStore: SwaggerSpecStore?
        var isLoaded = false

        var lastRevision: UInt64 = 0
        var lastDocIdentity: String = ""
        var lastZoom: Int = 100
        var lastBackdrop: CanvasBackdrop = .grid
        var lastReloadNonce: UUID?

        var pendingSource: String = ""
        var pendingRevision: UInt64 = 0
        var pendingDocIdentity: String = ""
        var pendingZoom: Int = 100
        var pendingBackdrop: CanvasBackdrop = .grid

        init(parent: SwaggerPreviewWebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            applyBackdrop(pendingBackdrop)
            applyZoom(pendingZoom)
            loadSpec(pendingSource, documentIdentity: pendingDocIdentity, revision: pendingRevision)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            if let url = navigationAction.request.url {
                let scheme = url.scheme?.lowercased() ?? ""
                if scheme == "http" || scheme == "https" {
                    NSWorkspace.shared.open(url)
                    decisionHandler(.cancel)
                    return
                }
            }
            decisionHandler(.allow)
        }

        func reloadHTML() {
            isLoaded = false
            specStore?.update(source: pendingSource)
            if let htmlURL = URL(string: "topograph-swagger://app/swagger.html") {
                webView?.load(URLRequest(url: htmlURL))
            }
        }

        func loadSpec(_ source: String, documentIdentity: String, revision: UInt64) {
            pendingSource = source
            pendingDocIdentity = documentIdentity
            pendingRevision = revision
            lastDocIdentity = documentIdentity
            lastRevision = revision
            specStore?.update(source: source)

            guard isLoaded, let webView else { return }
            let trimmed = source.trimmingCharacters(in: .whitespacesAndNewlines)
            let isJSON = trimmed.hasPrefix("{") || trimmed.hasPrefix("[")
            let fileName = isJSON ? "spec.json" : "spec.yaml"
            let specURL = "topograph-swagger://app/\(fileName)?rev=\(revision)"
            webView.evaluateJavaScript("window.loadSpecFromURL('\(specURL)');", completionHandler: nil)
        }

        func applyZoom(_ zoom: Int) {
            lastZoom = zoom
            pendingZoom = zoom
            webView?.pageZoom = max(0.25, min(2.5, CGFloat(zoom) / 100.0))
            guard isLoaded else { return }
            webView?.evaluateJavaScript("window.syncZoomState && window.syncZoomState(\(zoom));", completionHandler: nil)
        }

        func applyBackdrop(_ backdrop: CanvasBackdrop) {
            lastBackdrop = backdrop
            pendingBackdrop = backdrop
            guard isLoaded else { return }
            let mode = backdrop.rawValue.lowercased()
            webView?.evaluateJavaScript("window.setBackdrop('\(mode)');", completionHandler: nil)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard let body = message.body as? [String: Any] else {
                if message.name == "zoomChanged", let value = message.body as? Int {
                    lastZoom = value
                    pendingZoom = value
                    webView?.pageZoom = max(0.25, min(2.5, CGFloat(value) / 100.0))
                    parent.onZoomChangedFromViewport(value)
                }
                return
            }

            switch message.name {
            case "swaggerRendered":
                let duration = (body["durationMs"] as? NSNumber)?.intValue ?? 0
                let count = (body["endpointCount"] as? NSNumber)?.intValue ?? 0
                let rawTitle = (body["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let title = (rawTitle?.isEmpty == false) ? rawTitle : nil
                parent.onRendered(duration, count, title)

            case "swaggerError":
                let line = max(1, (body["line"] as? NSNumber)?.intValue ?? 1)
                let msg = (body["message"] as? String) ?? "Invalid Swagger/OpenAPI specification"
                parent.onError(DiagramSyntaxError(line: line, message: msg))

            default:
                break
            }
        }
    }
}
