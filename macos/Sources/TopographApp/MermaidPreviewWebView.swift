import AppKit
import SwiftUI
import TopographCore
import WebKit

enum MermaidResourceLocator {
    static func mermaidDirectoryURL() -> URL? {
        let fm = FileManager.default
        if let resourceURL = Bundle.main.resourceURL {
            let bundled = resourceURL.appendingPathComponent("mermaid", isDirectory: true)
            if fm.fileExists(atPath: bundled.appendingPathComponent("mermaid.html").path) {
                return bundled
            }
        }
        let candidates = [
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true).appendingPathComponent("shared/mermaid", isDirectory: true),
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true).appendingPathComponent("../shared/mermaid", isDirectory: true),
            Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Resources/mermaid", isDirectory: true),
            Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("shared/mermaid", isDirectory: true)
        ]
        return candidates.first { fm.fileExists(atPath: $0.appendingPathComponent("mermaid.html").path) }
    }
}

final class MermaidContentStore: @unchecked Sendable {
    private let lock = NSLock()
    private var sourceData = Data()

    func update(_ source: String) {
        let d = source.data(using: .utf8) ?? Data()
        lock.lock()
        sourceData = d
        lock.unlock()
    }

    func snapshot() -> Data {
        lock.lock()
        let d = sourceData
        lock.unlock()
        return d
    }
}

final class MermaidAssetSchemeHandler: NSObject, WKURLSchemeHandler, @unchecked Sendable {
    private let rootDir: URL?
    private let contentStore: MermaidContentStore

    init(rootDir: URL? = MermaidResourceLocator.mermaidDirectoryURL(), contentStore: MermaidContentStore) {
        self.rootDir = rootDir?.resolvingSymlinksInPath().standardizedFileURL
        self.contentStore = contentStore
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(NSError(domain: "MermaidResourceError", code: 400))
            return
        }
        var rel = url.path
        while rel.hasPrefix("/") { rel.removeFirst() }
        if rel.isEmpty { rel = "mermaid.html" }

        if rel == "source.mmd" {
            let data = contentStore.snapshot()
            let resp = URLResponse(url: url, mimeType: "text/plain", expectedContentLength: data.count, textEncodingName: "utf-8")
            urlSchemeTask.didReceive(resp)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
            return
        }

        guard let rootDir else {
            urlSchemeTask.didFailWithError(NSError(domain: "MermaidResourceError", code: 404))
            return
        }
        let target = rootDir.appendingPathComponent(rel).resolvingSymlinksInPath().standardizedFileURL
        let prefix = rootDir.path.hasSuffix("/") ? rootDir.path : rootDir.path + "/"
        guard target.path == rootDir.path || target.path.hasPrefix(prefix),
              let data = try? Data(contentsOf: target) else {
            urlSchemeTask.didFailWithError(NSError(domain: "MermaidResourceError", code: 404))
            return
        }
        let ext = target.pathExtension.lowercased()
        let mime = ext == "html" ? "text/html" : (ext == "js" ? "application/javascript" : "application/octet-stream")
        let resp = URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: "utf-8")
        urlSchemeTask.didReceive(resp)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {}
}

@MainActor
public final class MermaidExportBridge {
    weak var webView: WKWebView?

    public func exportSVG() async throws -> String {
        guard let webView else {
            throw NSError(domain: "MermaidExport", code: 1, userInfo: [NSLocalizedDescriptionKey: "Mermaid preview is not loaded."])
        }
        let svg = try await webView.evaluateJavaScript("window.exportMermaidSVG ? window.exportMermaidSVG() : ''") as? String ?? ""
        guard !svg.isEmpty else {
            throw NSError(domain: "MermaidExport", code: 2, userInfo: [NSLocalizedDescriptionKey: "No rendered Mermaid SVG available."])
        }
        return svg
    }

    public func exportPNGData(scale: Double = 2.0) async throws -> Data {
        guard let webView else {
            throw NSError(domain: "MermaidExport", code: 1, userInfo: [NSLocalizedDescriptionKey: "Mermaid preview is not loaded."])
        }
        let b64 = try await webView.callAsyncJavaScript(
            "return await window.exportMermaidPNG(scale);",
            arguments: ["scale": scale],
            in: nil,
            contentWorld: .page
        ) as? String ?? ""
        guard let data = Data(base64Encoded: b64), !data.isEmpty else {
            throw NSError(domain: "MermaidExport", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to rasterize Mermaid PNG."])
        }
        return data
    }
}

struct MermaidPreviewWebView: NSViewRepresentable {
    var source: String
    var revision: UInt64
    var backdrop: CanvasBackdrop
    var zoomPercent: Int
    var fitNonce: UUID
    var resetNonce: UUID
    var onRendered: (_ ok: Bool, _ width: Int, _ height: Int, _ durationMs: Int, _ error: String?, _ svg: String?) -> Void
    var onZoomChanged: (Int) -> Void
    var onAttachExportBridge: ((MermaidExportBridge?) -> Void)? = nil

    private static let messageNames = ["mermaidReady", "mermaidRendered", "zoomChanged"]

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> WKWebView {
        let store = MermaidContentStore()
        store.update(source)
        context.coordinator.contentStore = store

        let config = TopographWebKit.makeConfiguration()
        config.setURLSchemeHandler(MermaidAssetSchemeHandler(contentStore: store), forURLScheme: "topograph-mermaid")
        let ucc = WKUserContentController()
        let proxy = WeakScriptMessageProxy(target: context.coordinator)
        for name in Self.messageNames {
            ucc.add(proxy, name: name)
        }
        config.userContentController = ucc

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 640, height: 480), configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        context.coordinator.webView = webView
        let bridge = MermaidExportBridge()
        bridge.webView = webView
        context.coordinator.exportBridge = bridge
        onAttachExportBridge?(bridge)

        context.coordinator.lastRevision = revision
        context.coordinator.lastBackdrop = backdrop
        context.coordinator.lastZoom = zoomPercent
        context.coordinator.lastFitNonce = fitNonce
        context.coordinator.lastResetNonce = resetNonce

        if let url = URL(string: "topograph-mermaid://app/mermaid.html") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        guard context.coordinator.isReady else {
            context.coordinator.contentStore?.update(source)
            context.coordinator.lastRevision = revision
            return
        }
        if context.coordinator.lastBackdrop != backdrop {
            context.coordinator.lastBackdrop = backdrop
            webView.evaluateJavaScript("window.setBackdrop('\(backdrop.rawValue.lowercased())');", completionHandler: nil)
        }
        if context.coordinator.lastRevision != revision {
            context.coordinator.lastRevision = revision
            context.coordinator.contentStore?.update(source)
            webView.evaluateJavaScript("window.loadMermaidFromURL('topograph-mermaid://app/source.mmd?rev=\(revision)');", completionHandler: nil)
        }
        if context.coordinator.lastZoom != zoomPercent {
            context.coordinator.lastZoom = zoomPercent
            webView.evaluateJavaScript("window.setZoom(\(zoomPercent));", completionHandler: nil)
        }
        if context.coordinator.lastFitNonce != fitNonce {
            context.coordinator.lastFitNonce = fitNonce
            webView.evaluateJavaScript("window.fitToViewport && window.fitToViewport();", completionHandler: nil)
        }
        if context.coordinator.lastResetNonce != resetNonce {
            context.coordinator.lastResetNonce = resetNonce
            webView.evaluateJavaScript("window.resetViewport && window.resetViewport();", completionHandler: nil)
        }
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        for name in messageNames {
            nsView.configuration.userContentController.removeScriptMessageHandler(forName: name)
        }
        coordinator.parent.onAttachExportBridge?(nil)
    }

    @MainActor
    final class Coordinator: NSObject, WKScriptMessageHandler {
        var parent: MermaidPreviewWebView
        weak var webView: WKWebView?
        var contentStore: MermaidContentStore?
        var exportBridge: MermaidExportBridge?
        var isReady = false
        var lastRevision: UInt64 = 0
        var lastBackdrop: CanvasBackdrop = .grid
        var lastZoom: Int = 100
        var lastFitNonce = UUID()
        var lastResetNonce = UUID()

        init(parent: MermaidPreviewWebView) {
            self.parent = parent
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            switch message.name {
            case "mermaidReady":
                isReady = true
                lastBackdrop = parent.backdrop
                webView?.evaluateJavaScript("window.setBackdrop('\(parent.backdrop.rawValue.lowercased())');", completionHandler: nil)
                webView?.evaluateJavaScript("window.setZoom(\(parent.zoomPercent));", completionHandler: nil)
                webView?.evaluateJavaScript("window.loadMermaidFromURL('topograph-mermaid://app/source.mmd?rev=\(parent.revision)');", completionHandler: nil)
            case "mermaidRendered":
                if let body = message.body as? [String: Any] {
                    let ok = (body["ok"] as? Bool) ?? false
                    let w = (body["width"] as? NSNumber)?.intValue ?? 0
                    let h = (body["height"] as? NSNumber)?.intValue ?? 0
                    let ms = (body["durationMs"] as? NSNumber)?.intValue ?? 0
                    let err = body["error"] as? String
                    let svg = body["svg"] as? String
                    parent.onRendered(ok, w, h, ms, err, svg)
                }
            case "zoomChanged":
                if let z = (message.body as? NSNumber)?.intValue {
                    lastZoom = z
                    parent.onZoomChanged(z)
                }
            default:
                break
            }
        }
    }
}
