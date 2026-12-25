import AppKit
import SwiftUI
import TopographCore
import WebKit

enum LikeC4ResourceLocator {
    static func likec4DirectoryURL() -> URL? {
        let fm = FileManager.default
        if let resourceURL = Bundle.main.resourceURL {
            let bundled = resourceURL.appendingPathComponent("likec4", isDirectory: true)
            if fm.fileExists(atPath: bundled.appendingPathComponent("likec4.html").path) {
                return bundled
            }
        }
        let candidates = [
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true).appendingPathComponent("shared/likec4", isDirectory: true),
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true).appendingPathComponent("../shared/likec4", isDirectory: true),
            Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Resources/likec4", isDirectory: true),
            Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("shared/likec4", isDirectory: true)
        ]
        return candidates.first { fm.fileExists(atPath: $0.appendingPathComponent("likec4.html").path) }
    }
}

final class LikeC4WorkspaceStore: @unchecked Sendable {
    private let lock = NSLock()
    private var payloadData = Data("{}".utf8)

    struct Payload: Codable {
        let files: [LikeC4ProjectFile]
        let activeFile: String
        let preferredViewId: String?
    }

    func update(files: [LikeC4ProjectFile], activeFile: String, preferredViewId: String?) {
        let payload = Payload(files: files, activeFile: activeFile, preferredViewId: preferredViewId)
        let data = (try? JSONEncoder().encode(payload)) ?? Data("{}".utf8)
        lock.lock()
        payloadData = data
        lock.unlock()
    }

    func snapshot() -> Data {
        lock.lock()
        let d = payloadData
        lock.unlock()
        return d
    }
}

final class LikeC4AssetSchemeHandler: NSObject, WKURLSchemeHandler, @unchecked Sendable {
    private let rootDir: URL?
    private let store: LikeC4WorkspaceStore

    init(rootDir: URL? = LikeC4ResourceLocator.likec4DirectoryURL(), store: LikeC4WorkspaceStore) {
        self.rootDir = rootDir?.resolvingSymlinksInPath().standardizedFileURL
        self.store = store
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(NSError(domain: "LikeC4ResourceError", code: 400))
            return
        }
        var rel = url.path
        while rel.hasPrefix("/") { rel.removeFirst() }
        if rel.isEmpty { rel = "likec4.html" }

        if rel == "workspace.json" {
            let data = store.snapshot()
            let resp = Self.makeResponse(url: url, mimeType: "application/json", data: data)
            urlSchemeTask.didReceive(resp)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
            return
        }

        guard let rootDir else {
            urlSchemeTask.didFailWithError(NSError(domain: "LikeC4ResourceError", code: 404))
            return
        }
        let target = rootDir.appendingPathComponent(rel).resolvingSymlinksInPath().standardizedFileURL
        let prefix = rootDir.path.hasSuffix("/") ? rootDir.path : rootDir.path + "/"
        guard target.path == rootDir.path || target.path.hasPrefix(prefix),
              let data = try? Data(contentsOf: target) else {
            urlSchemeTask.didFailWithError(NSError(domain: "LikeC4ResourceError", code: 404))
            return
        }
        let ext = target.pathExtension.lowercased()
        let mime: String = {
            switch ext {
            case "html": return "text/html"
            case "js", "mjs": return "application/javascript"
            case "css": return "text/css"
            case "json": return "application/json"
            case "svg": return "image/svg+xml"
            default: return "application/octet-stream"
            }
        }()
        let resp = Self.makeResponse(url: url, mimeType: mime, data: data)
        urlSchemeTask.didReceive(resp)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    private static func makeResponse(url: URL, mimeType mime: String, data: Data) -> URLResponse {
        HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: [
                "Content-Type": "\(mime); charset=utf-8",
                "Content-Length": "\(data.count)",
                "Cache-Control": "no-store"
            ]
        ) ?? URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: "utf-8")
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {}
}

@MainActor
public final class LikeC4ExportBridge {
    weak var webView: WKWebView?

    public func exportSVG() async throws -> String {
        guard let webView else {
            throw NSError(domain: "LikeC4Export", code: 1, userInfo: [NSLocalizedDescriptionKey: "LikeC4 preview is not loaded."])
        }
        let svg = try await webView.evaluateJavaScript("window.exportLikeC4SVG ? window.exportLikeC4SVG() : ''") as? String ?? ""
        guard !svg.isEmpty else {
            throw NSError(domain: "LikeC4Export", code: 2, userInfo: [NSLocalizedDescriptionKey: "No rendered LikeC4 SVG available."])
        }
        return svg
    }

    public func exportPNGData(scale: Double = 2.0) async throws -> Data {
        guard let webView else {
            throw NSError(domain: "LikeC4Export", code: 1, userInfo: [NSLocalizedDescriptionKey: "LikeC4 preview is not loaded."])
        }
        let b64 = try await webView.callAsyncJavaScript(
            "return await window.exportLikeC4PNG(scale);",
            arguments: ["scale": scale],
            in: nil,
            contentWorld: .page
        ) as? String ?? ""
        guard let data = Data(base64Encoded: b64), !data.isEmpty else {
            throw NSError(domain: "LikeC4Export", code: 3, userInfo: [NSLocalizedDescriptionKey: "Failed to rasterize LikeC4 PNG."])
        }
        return data
    }

    public func selectView(id: String) {
        let escaped = id.replacingOccurrences(of: "'", with: "\\'")
        webView?.evaluateJavaScript("window.selectView && window.selectView('\(escaped)');", completionHandler: nil)
    }
}

struct LikeC4PreviewWebView: NSViewRepresentable {
    var activeFileURL: URL?
    var source: String
    var revision: UInt64
    var backdrop: CanvasBackdrop
    var zoomPercent: Int
    var fitNonce: UUID
    var resetNonce: UUID
    var preferredViewId: String?
    var onRendered: (_ ok: Bool, _ width: Int, _ height: Int, _ durationMs: Int, _ error: String?, _ errorLine: Int, _ activeViewId: String?) -> Void
    var onZoomChanged: (Int) -> Void
    var onNavigateSource: (_ file: String, _ line: Int) -> Void
    var onAttachExportBridge: ((LikeC4ExportBridge?) -> Void)? = nil

    private static let messageNames = ["likeC4Ready", "likeC4Rendered", "zoomChanged", "likeC4NavigateSource"]

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    private func pushSnapshot(to store: LikeC4WorkspaceStore) {
        let collected = LikeC4Support.collectProjectFiles(for: activeFileURL, activeSource: source)
        let activeName = activeFileURL?.lastPathComponent ?? "architecture.c4"
        store.update(files: collected.files, activeFile: activeName, preferredViewId: preferredViewId)
    }

    func makeNSView(context: Context) -> WKWebView {
        let store = LikeC4WorkspaceStore()
        pushSnapshot(to: store)
        context.coordinator.store = store

        let config = TopographWebKit.makeConfiguration()
        config.setURLSchemeHandler(LikeC4AssetSchemeHandler(store: store), forURLScheme: "topograph-likec4")
        let ucc = WKUserContentController()
        let proxy = WeakScriptMessageProxy(target: context.coordinator)
        for name in Self.messageNames {
            ucc.add(proxy, name: name)
        }
        config.userContentController = ucc

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        context.coordinator.webView = webView
        let bridge = LikeC4ExportBridge()
        bridge.webView = webView
        context.coordinator.exportBridge = bridge
        onAttachExportBridge?(bridge)

        context.coordinator.lastRevision = revision
        context.coordinator.lastBackdrop = backdrop
        context.coordinator.lastZoom = zoomPercent
        context.coordinator.lastFitNonce = fitNonce
        context.coordinator.lastResetNonce = resetNonce

        if let url = URL(string: "topograph-likec4://app/likec4.html") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        guard context.coordinator.isReady else {
            if let store = context.coordinator.store {
                pushSnapshot(to: store)
            }
            context.coordinator.lastRevision = revision
            return
        }
        if context.coordinator.lastBackdrop != backdrop {
            context.coordinator.lastBackdrop = backdrop
            webView.evaluateJavaScript("window.setBackdrop('\(backdrop.rawValue.lowercased())');", completionHandler: nil)
        }
        if context.coordinator.lastRevision != revision {
            context.coordinator.lastRevision = revision
            if let store = context.coordinator.store {
                pushSnapshot(to: store)
            }
            webView.evaluateJavaScript("window.loadLikeC4Workspace('topograph-likec4://app/workspace.json?rev=\(revision)'); void 0;", completionHandler: nil)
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
        var parent: LikeC4PreviewWebView
        weak var webView: WKWebView?
        var store: LikeC4WorkspaceStore?
        var exportBridge: LikeC4ExportBridge?
        var isReady = false
        var lastRevision: UInt64 = 0
        var lastBackdrop: CanvasBackdrop = .grid
        var lastZoom: Int = 100
        var lastFitNonce = UUID()
        var lastResetNonce = UUID()

        init(parent: LikeC4PreviewWebView) {
            self.parent = parent
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            switch message.name {
            case "likeC4Ready":
                isReady = true
                lastBackdrop = parent.backdrop
                webView?.evaluateJavaScript("window.setBackdrop('\(parent.backdrop.rawValue.lowercased())');", completionHandler: nil)
                webView?.evaluateJavaScript("window.setZoom(\(parent.zoomPercent));", completionHandler: nil)
                webView?.evaluateJavaScript("window.loadLikeC4Workspace('topograph-likec4://app/workspace.json?rev=\(parent.revision)'); void 0;", completionHandler: nil)
            case "likeC4Rendered":
                if let body = message.body as? [String: Any] {
                    let ok = (body["ok"] as? Bool) ?? false
                    let w = (body["width"] as? NSNumber)?.intValue ?? 0
                    let h = (body["height"] as? NSNumber)?.intValue ?? 0
                    let ms = (body["durationMs"] as? NSNumber)?.intValue ?? 0
                    let err = body["error"] as? String
                    let errLine = (body["errorLine"] as? NSNumber)?.intValue ?? 1
                    let activeViewId = body["activeViewId"] as? String
                    parent.onRendered(ok, w, h, ms, err, errLine, activeViewId)
                }
            case "zoomChanged":
                if let z = (message.body as? NSNumber)?.intValue {
                    lastZoom = z
                    parent.onZoomChanged(z)
                }
            case "likeC4NavigateSource":
                if let body = message.body as? [String: Any],
                   let file = body["file"] as? String {
                    let line = (body["line"] as? NSNumber)?.intValue ?? 1
                    parent.onNavigateSource(file, line)
                }
            default:
                break
            }
        }
    }
}
