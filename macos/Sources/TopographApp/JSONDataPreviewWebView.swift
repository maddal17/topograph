import AppKit
import SwiftUI
import TopographCore
import WebKit

enum JSONDataResourceLocator {
    static func jsonDirectoryURL() -> URL? {
        let fm = FileManager.default
        if let resourceURL = Bundle.main.resourceURL {
            let bundled = resourceURL.appendingPathComponent("json", isDirectory: true)
            if fm.fileExists(atPath: bundled.appendingPathComponent("json-viewer.html").path) {
                return bundled
            }
        }
        let candidates = [
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("shared/json", isDirectory: true),
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("../shared/json", isDirectory: true),
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("Resources/json", isDirectory: true),
            Bundle.main.bundleURL
                .deletingLastPathComponent()
                .appendingPathComponent("Resources/json", isDirectory: true),
            Bundle.main.bundleURL
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("shared/json", isDirectory: true)
        ]
        for candidate in candidates {
            if fm.fileExists(atPath: candidate.appendingPathComponent("json-viewer.html").path) {
                return candidate
            }
        }
        return nil
    }
}

final class JSONDataAssetSchemeHandler: NSObject, WKURLSchemeHandler, @unchecked Sendable {
    private let rootDirectoryURL: URL?

    init(rootDirectoryURL: URL? = JSONDataResourceLocator.jsonDirectoryURL()) {
        self.rootDirectoryURL = rootDirectoryURL?.resolvingSymlinksInPath().standardizedFileURL
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url, let rootDir = rootDirectoryURL else {
            urlSchemeTask.didFailWithError(NSError(domain: "JSONDataResourceError", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Bundled JSON viewer resources were not found."
            ]))
            return
        }
        var relPath = url.path
        while relPath.hasPrefix("/") { relPath.removeFirst() }
        if relPath.isEmpty { relPath = "json-viewer.html" }

        let targetURL = rootDir.appendingPathComponent(relPath, isDirectory: false)
            .resolvingSymlinksInPath()
            .standardizedFileURL
        let rootPrefix = rootDir.path.hasSuffix("/") ? rootDir.path : rootDir.path + "/"
        guard targetURL.path == rootDir.path || targetURL.path.hasPrefix(rootPrefix),
              let data = try? Data(contentsOf: targetURL) else {
            urlSchemeTask.didFailWithError(NSError(domain: "JSONDataResourceError", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Missing JSON viewer resource: \(relPath)"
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
        case "json": return "application/json"
        default: return "application/octet-stream"
        }
    }
}

@MainActor
public final class JSONDataBridge {
    weak var webView: DiagramCanvasWebView?

    init(webView: DiagramCanvasWebView? = nil) {
        self.webView = webView
    }

    public func runAction(_ action: String, argument: String? = nil) {
        guard let webView else { return }
        var args: [String: Any] = ["action": action]
        if let argument { args["arg"] = argument }
        webView.callAsyncJavaScript(
            argument != nil ? "window.runJSONDataAction(action, arg);" : "window.runJSONDataAction(action);",
            arguments: args,
            in: nil,
            in: .page,
            completionHandler: nil
        )
    }
}

struct JSONDataPreviewWebView: NSViewRepresentable {
    var source: String
    var contentRevision: UInt64
    var documentIdentity: String
    var flavor: StructuredDataFlavor
    var zoomPercent: Int
    var backdrop: CanvasBackdrop
    var reloadNonce: UUID

    var onAttachBridge: (JSONDataBridge?) -> Void
    var onRendered: (StructuredDataFlavor, Int, Int) -> Void
    var onError: (DiagramSyntaxError) -> Void
    var onCodeChanged: (String, String) -> Void
    var onCopyText: (String, String) -> Void
    var onReloadRequested: () -> Void

    private static let messageNames = [
        "jsonDataRendered",
        "jsonDataError",
        "jsonDataCodeChanged",
        "jsonDataCopyText"
    ]

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> DiagramCanvasWebView {
        let config = TopographWebKit.makeConfiguration()
        config.setURLSchemeHandler(JSONDataAssetSchemeHandler(), forURLScheme: "topograph-json")

        let controller = WKUserContentController()
        let proxy = WeakScriptMessageProxy(target: context.coordinator)
        for name in Self.messageNames {
            controller.add(proxy, name: name)
        }
        config.userContentController = controller

        let webView = DiagramCanvasWebView(frame: NSRect(x: 0, y: 0, width: 640, height: 480), configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.onSafeReload = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onReloadRequested()
        }

        let bridge = JSONDataBridge(webView: webView)
        context.coordinator.bridge = bridge
        context.coordinator.webView = webView
        context.coordinator.pendingSource = source
        context.coordinator.pendingDocIdentity = documentIdentity
        context.coordinator.pendingFlavor = flavor
        context.coordinator.pendingRevision = contentRevision
        context.coordinator.lastDocIdentity = documentIdentity
        context.coordinator.lastRevision = contentRevision
        context.coordinator.pendingBackdrop = backdrop
        context.coordinator.pendingZoom = zoomPercent
        context.coordinator.lastReloadNonce = reloadNonce

        onAttachBridge(bridge)

        if let url = URL(string: "topograph-json://local/json-viewer.html") {
            webView.load(URLRequest(url: url))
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
            context.coordinator.pendingSource = source
            context.coordinator.pendingDocIdentity = documentIdentity
            context.coordinator.pendingFlavor = flavor
            context.coordinator.pendingRevision = contentRevision
            context.coordinator.reloadHTML()
            return
        }

        if context.coordinator.lastDocIdentity != documentIdentity || context.coordinator.lastRevision != contentRevision {
            context.coordinator.importData(source, flavor: flavor, docId: documentIdentity, revision: contentRevision)
        }

        if context.coordinator.lastZoom != zoomPercent {
            context.coordinator.applyZoom(zoomPercent)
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
        var parent: JSONDataPreviewWebView
        weak var webView: DiagramCanvasWebView?
        var bridge: JSONDataBridge?
        var isLoaded = false

        var lastRevision: UInt64 = 0
        var lastDocIdentity: String = ""
        var lastBackdrop: CanvasBackdrop = .grid
        var lastZoom: Int = 100
        var lastReloadNonce: UUID?

        var pendingSource: String = ""
        var pendingDocIdentity: String = ""
        var pendingFlavor: StructuredDataFlavor = .json
        var pendingRevision: UInt64 = 0
        var pendingBackdrop: CanvasBackdrop = .grid
        var pendingZoom: Int = 100

        init(parent: JSONDataPreviewWebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            applyBackdrop(pendingBackdrop)
            applyZoom(pendingZoom)
            importData(pendingSource, flavor: pendingFlavor, docId: pendingDocIdentity, revision: pendingRevision)
        }

        func reloadHTML() {
            guard let webView, let url = URL(string: "topograph-json://local/json-viewer.html") else { return }
            isLoaded = false
            webView.load(URLRequest(url: url))
        }

        func importData(_ source: String, flavor: StructuredDataFlavor, docId: String, revision: UInt64) {
            lastDocIdentity = docId
            lastRevision = revision
            pendingSource = source
            pendingDocIdentity = docId
            pendingFlavor = flavor
            pendingRevision = revision

            guard isLoaded, let webView else { return }
            webView.callAsyncJavaScript(
                "window.importJSONData(source, flavor, docId);",
                arguments: [
                    "source": source,
                    "flavor": flavor.rawValue,
                    "docId": docId
                ],
                in: nil,
                in: .page,
                completionHandler: nil
            )
        }

        func applyBackdrop(_ mode: CanvasBackdrop) {
            lastBackdrop = mode
            pendingBackdrop = mode
            guard isLoaded, let webView else { return }
            webView.evaluateJavaScript("window.setBackdrop('\(mode.rawValue.lowercased())');", completionHandler: nil)
        }

        func applyZoom(_ zoom: Int) {
            lastZoom = zoom
            pendingZoom = zoom
            guard isLoaded, let webView else { return }
            webView.evaluateJavaScript("window.setZoomPercent(\(zoom));", completionHandler: nil)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            switch message.name {
            case "jsonDataRendered":
                guard let body = message.body as? [String: Any] else { return }
                let flavor = StructuredDataFlavor(rawValue: body["flavor"] as? String ?? "json") ?? .json
                let count = (body["nodeCount"] as? NSNumber)?.intValue ?? 0
                let ms = (body["durationMs"] as? NSNumber)?.intValue ?? 0
                parent.onRendered(flavor, count, ms)

            case "jsonDataError":
                guard let body = message.body as? [String: Any] else { return }
                let line = max(1, (body["line"] as? NSNumber)?.intValue ?? 1)
                let msg = body["message"] as? String ?? "Failed parsing document."
                parent.onError(DiagramSyntaxError(line: line, message: msg))

            case "jsonDataCodeChanged":
                guard let body = message.body as? [String: Any],
                      let code = body["code"] as? String else { return }
                let action = body["action"] as? String ?? "transform"
                parent.onCodeChanged(code, action)

            case "jsonDataCopyText":
                guard let body = message.body as? [String: Any],
                      let text = body["text"] as? String else { return }
                let label = body["label"] as? String ?? "value"
                parent.onCopyText(text, label)

            default:
                break
            }
        }
    }
}
