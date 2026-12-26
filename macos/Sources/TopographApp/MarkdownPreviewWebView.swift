import AppKit
import TopographCore
import SwiftUI
import WebKit

enum MarkdownResourceLocator {
    static func markdownDirectoryURL() -> URL? {
        let fm = FileManager.default
        if let resourceURL = Bundle.main.resourceURL {
            let bundled = resourceURL.appendingPathComponent("markdown", isDirectory: true)
            if fm.fileExists(atPath: bundled.appendingPathComponent("markdown.html").path) {
                return bundled
            }
        }

        let candidates = [
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("shared/markdown", isDirectory: true),
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("../shared/markdown", isDirectory: true),
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("Resources/markdown", isDirectory: true),
            Bundle.main.bundleURL
                .deletingLastPathComponent()
                .appendingPathComponent("Resources/markdown", isDirectory: true),
            Bundle.main.bundleURL
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("shared/markdown", isDirectory: true)
        ]
        for candidate in candidates {
            if fm.fileExists(atPath: candidate.appendingPathComponent("markdown.html").path) {
                return candidate
            }
        }
        return nil
    }
}

final class MarkdownContentStore: @unchecked Sendable {
    private let lock = NSLock()
    private var markdownData = Data()
    private var embeddedDiagramsData = Data("[]".utf8)
    private var walkthroughData = Data("{\"isWalkthrough\":false,\"codePeeks\":[],\"evidence\":[],\"goDeeper\":[],\"pages\":[]}".utf8)
    private var fileCommentsData = Data("[]".utf8)
    private var documentDirectoryURL: URL?
    private var workspaceRootURL: URL?

    func update(source: String, documentURL: URL?, workspaceRootURL: URL?) {
        let data = source.data(using: .utf8) ?? Data()
        let docDir = documentURL?.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        let wsRoot = workspaceRootURL?.resolvingSymlinksInPath().standardizedFileURL
        lock.lock()
        markdownData = data
        documentDirectoryURL = docDir
        self.workspaceRootURL = wsRoot
        lock.unlock()
    }

    func updateEmbeddedDiagrams(_ json: String) {
        let data = json.data(using: .utf8) ?? Data("[]".utf8)
        lock.lock()
        embeddedDiagramsData = data
        lock.unlock()
    }

    func updateWalkthrough(_ json: String) {
        let data = json.data(using: .utf8) ?? Data("{\"isWalkthrough\":false,\"codePeeks\":[],\"evidence\":[],\"goDeeper\":[],\"pages\":[]}".utf8)
        lock.lock()
        walkthroughData = data
        lock.unlock()
    }

    func updateFileComments(_ json: String) {
        let data = json.data(using: .utf8) ?? Data("[]".utf8)
        lock.lock()
        fileCommentsData = data
        lock.unlock()
    }

    func snapshot() -> (data: Data, embeddedData: Data, walkthroughData: Data, fileCommentsData: Data, docDir: URL?, wsRoot: URL?) {
        lock.lock()
        let res = (markdownData, embeddedDiagramsData, walkthroughData, fileCommentsData, documentDirectoryURL, workspaceRootURL)
        lock.unlock()
        return res
    }
}

final class MarkdownAssetSchemeHandler: NSObject, WKURLSchemeHandler, @unchecked Sendable {
    private let rootDirectoryURL: URL?
    private let contentStore: MarkdownContentStore

    init(
        rootDirectoryURL: URL? = MarkdownResourceLocator.markdownDirectoryURL(),
        contentStore: MarkdownContentStore
    ) {
        self.rootDirectoryURL = rootDirectoryURL?.resolvingSymlinksInPath().standardizedFileURL
        self.contentStore = contentStore
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(NSError(domain: "MarkdownResourceError", code: 400, userInfo: nil))
            return
        }

        var relPath = url.path
        while relPath.hasPrefix("/") {
            relPath.removeFirst()
        }
        if relPath.isEmpty {
            relPath = "markdown.html"
        }

        if relPath == "mermaid.min.js" {
            if let mmdDir = MermaidResourceLocator.mermaidDirectoryURL(),
               let data = try? Data(contentsOf: mmdDir.appendingPathComponent("mermaid.min.js")) {
                let response = URLResponse(
                    url: url,
                    mimeType: "application/javascript",
                    expectedContentLength: data.count,
                    textEncodingName: "utf-8"
                )
                urlSchemeTask.didReceive(response)
                urlSchemeTask.didReceive(data)
                urlSchemeTask.didFinish()
                return
            }
        }

        if relPath == "content.md" {
            let snap = contentStore.snapshot()
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: [
                    "Content-Type": "text/markdown; charset=utf-8",
                    "Cache-Control": "no-store"
                ]
            ) ?? URLResponse(
                url: url,
                mimeType: "text/markdown",
                expectedContentLength: snap.data.count,
                textEncodingName: "utf-8"
            )
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(snap.data)
            urlSchemeTask.didFinish()
            return
        }

        if relPath == "embedded-diagrams.json" {
            let snap = contentStore.snapshot()
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: [
                    "Content-Type": "application/json; charset=utf-8",
                    "Cache-Control": "no-store"
                ]
            ) ?? URLResponse(
                url: url,
                mimeType: "application/json",
                expectedContentLength: snap.embeddedData.count,
                textEncodingName: "utf-8"
            )
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(snap.embeddedData)
            urlSchemeTask.didFinish()
            return
        }

        if relPath == "walkthrough-blocks.json" {
            let snap = contentStore.snapshot()
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: [
                    "Content-Type": "application/json; charset=utf-8",
                    "Cache-Control": "no-store"
                ]
            ) ?? URLResponse(
                url: url,
                mimeType: "application/json",
                expectedContentLength: snap.walkthroughData.count,
                textEncodingName: "utf-8"
            )
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(snap.walkthroughData)
            urlSchemeTask.didFinish()
            return
        }

        if relPath == "file-comments.json" {
            let snap = contentStore.snapshot()
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: [
                    "Content-Type": "application/json; charset=utf-8",
                    "Cache-Control": "no-store"
                ]
            ) ?? URLResponse(
                url: url,
                mimeType: "application/json",
                expectedContentLength: snap.fileCommentsData.count,
                textEncodingName: "utf-8"
            )
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(snap.fileCommentsData)
            urlSchemeTask.didFinish()
            return
        }

        if relPath == "doc-asset" || relPath.hasPrefix("doc-asset/") {
            let assetRel: String
            if relPath == "doc-asset",
               let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let qRel = comps.queryItems?.first(where: { $0.name == "rel" })?.value {
                assetRel = qRel
            } else {
                let raw = String(relPath.dropFirst("doc-asset/".count))
                assetRel = raw.removingPercentEncoding ?? raw
            }
            let snap = contentStore.snapshot()
            guard let targetURL = Self.resolveAllowedAssetURL(assetRel: assetRel, docDir: snap.docDir, wsRoot: snap.wsRoot),
                  let data = try? Data(contentsOf: targetURL) else {
                urlSchemeTask.didFailWithError(NSError(domain: "MarkdownResourceError", code: 404, userInfo: nil))
                return
            }

            let mime = Self.mimeType(forPathExtension: targetURL.pathExtension.lowercased())
            let response = URLResponse(
                url: url,
                mimeType: mime,
                expectedContentLength: data.count,
                textEncodingName: mime.hasPrefix("text/") ? "utf-8" : nil
            )
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
            return
        }

        guard let rootDir = rootDirectoryURL else {
            urlSchemeTask.didFailWithError(NSError(domain: "MarkdownResourceError", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Bundled Markdown preview resources were not found."
            ]))
            return
        }

        let targetURL = rootDir.appendingPathComponent(relPath, isDirectory: false)
            .resolvingSymlinksInPath()
            .standardizedFileURL

        let rootPrefix = rootDir.path.hasSuffix("/") ? rootDir.path : rootDir.path + "/"
        guard targetURL.path == rootDir.path || targetURL.path.hasPrefix(rootPrefix),
              let data = try? Data(contentsOf: targetURL) else {
            urlSchemeTask.didFailWithError(NSError(domain: "MarkdownResourceError", code: 404, userInfo: [
                NSLocalizedDescriptionKey: "Missing Markdown resource: \(relPath)"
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

    static func resolveAllowedAssetURL(assetRel: String, docDir: URL?, wsRoot: URL?) -> URL? {
        let stripped = assetRel.split(separator: "#", maxSplits: 1).first.map(String.init) ?? assetRel
        let cleanRel = stripped.split(separator: "?", maxSplits: 1).first.map(String.init) ?? stripped
        let decoded = cleanRel.removingPercentEncoding ?? cleanRel
        guard !decoded.isEmpty else { return nil }

        let allowedRoots = [docDir, wsRoot].compactMap { $0?.resolvingSymlinksInPath().standardizedFileURL }
        guard !allowedRoots.isEmpty else { return nil }

        func isAllowed(_ candidate: URL) -> Bool {
            allowedRoots.contains { root in
                let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
                return candidate.path == root.path || candidate.path.hasPrefix(prefix)
            }
        }

        let fm = FileManager.default
        if let docDir {
            let candidate = docDir.appendingPathComponent(decoded, isDirectory: false)
                .resolvingSymlinksInPath()
                .standardizedFileURL
            if isAllowed(candidate), fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        if let wsRoot {
            let candidate = wsRoot.appendingPathComponent(decoded, isDirectory: false)
                .resolvingSymlinksInPath()
                .standardizedFileURL
            if isAllowed(candidate), fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    private static func mimeType(forPathExtension ext: String) -> String {
        switch ext {
        case "html", "htm": return "text/html"
        case "js": return "application/javascript"
        case "css": return "text/css"
        case "svg": return "image/svg+xml"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "pdf": return "application/pdf"
        case "md", "markdown": return "text/markdown"
        default: return "application/octet-stream"
        }
    }
}

@MainActor
public final class MarkdownExportBridge {
    weak var webView: WKWebView?

    public func createPDFData() async throws -> Data {
        guard let webView else {
            throw NSError(domain: "MarkdownExportError", code: 1, userInfo: [NSLocalizedDescriptionKey: "Markdown preview is not currently loaded."])
        }
        let config = WKPDFConfiguration()
        return try await webView.pdf(configuration: config)
    }

    public func createStandaloneHTML(title: String) async throws -> String {
        guard let webView else {
            throw NSError(domain: "MarkdownExportError", code: 1, userInfo: [NSLocalizedDescriptionKey: "Markdown preview is not currently loaded."])
        }
        let js = """
        (function() {
            var styles = Array.from(document.querySelectorAll('style')).map(function(s) { return s.outerHTML; }).join('\\n');
            var bodyNode = document.querySelector('#content, .markdown-body, main, body');
            var bodyHTML = bodyNode ? bodyNode.innerHTML : document.body.innerHTML;
            return styles + '<!--TOPOGRAPH_SPLIT-->' + bodyHTML;
        })();
        """
        let raw = try await webView.evaluateJavaScript(js) as? String ?? ""
        let parts = raw.components(separatedBy: "<!--TOPOGRAPH_SPLIT-->")
        let styles = parts.first ?? ""
        let body = parts.count > 1 ? parts[1] : raw
        let safeTitle = title
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
          <meta charset="UTF-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1.0" />
          <title>\(safeTitle)</title>
          \(styles)
          <style>
            body { max-width: 920px; margin: 32px auto; padding: 0 24px; background: #ffffff; color: #1f2328; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Helvetica, Arial, sans-serif; line-height: 1.6; }
            .puml-block-toolbar { display: none !important; }
          </style>
        </head>
        <body>
          <article class="markdown-body">
            \(body)
          </article>
        </body>
        </html>
        """
    }
}

struct MarkdownPreviewWebView: NSViewRepresentable {
    var markdownSource: String
    var contentRevision: UInt64
    var embeddedDiagramsJSON: String = "[]"
    var embeddedDiagramsRevision: UInt64 = 0
    var walkthroughJSON: String = "{\"isWalkthrough\":false,\"codePeeks\":[],\"evidence\":[],\"goDeeper\":[],\"pages\":[]}"
    var walkthroughRevision: UInt64 = 0
    var fileCommentsJSON: String = "[]"
    var fileCommentsRevision: UInt64 = 0
    var documentIdentity: String
    var documentURL: URL?
    var workspaceRootURL: URL?
    var zoomPercent: Int
    var backdrop: CanvasBackdrop
    var reloadNonce: UUID
    var scrollTarget: MarkdownScrollTarget? = nil
    var showCommentHighlights: Bool = true
    var restoreScrollTrigger: (scrollY: Double, scrollRatio: Double, nonce: UUID)? = nil
    var scrollToTopNonce: UUID? = nil
    var onRendered: (_ durationMs: Int, _ wordCount: Int) -> Void
    var onReadingPositionChanged: ((Double, Double) -> Void)? = nil
    var onOpenLinkedFile: (URL) -> Void
    var onOpenMediaLightbox: ((MarkdownMediaItem) -> Void)? = nil
    var onOpenMediaGallery: ((MarkdownMediaItem, [MarkdownMediaItem], Int) -> Void)? = nil
    var onOpenCodePeek: ((String?, String, Int?) -> Void)? = nil
    var onOpenLens: ((String) -> Void)? = nil
    var onCommentAnchor: ((ReviewTargetKind, String) -> Void)? = nil
    var onCommentAnchorDetailed: ((ReviewTargetKind, String, String?, String?, String?) -> Void)? = nil
    var onCommentAction: ((String, String) -> Void)? = nil
    var onCommentReply: ((String, String) -> Void)? = nil
    var onZoomChangedFromViewport: (Int) -> Void
    var onReloadRequested: () -> Void
    var onResetZoomRequested: () -> Void
    var onCopyText: ((String, String) -> Void)? = nil
    var onAttachExportBridge: ((MarkdownExportBridge?) -> Void)? = nil

    private static let messageNames = ["markdownRendered", "zoomChanged", "copyText", "openMediaLightbox", "openCodePeek", "openLens", "openRelativeFile", "commentAnchor", "commentAction", "readingPositionChanged"]

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> WKWebView {
        let store = MarkdownContentStore()
        store.update(source: markdownSource, documentURL: documentURL, workspaceRootURL: workspaceRootURL)
        store.updateEmbeddedDiagrams(embeddedDiagramsJSON)
        store.updateWalkthrough(walkthroughJSON)
        store.updateFileComments(fileCommentsJSON)
        context.coordinator.contentStore = store

        let config = TopographWebKit.makeConfiguration()
        config.setURLSchemeHandler(MarkdownAssetSchemeHandler(contentStore: store), forURLScheme: "topograph-markdown")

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
        let exportBridge = MarkdownExportBridge()
        exportBridge.webView = webView
        context.coordinator.exportBridge = exportBridge
        onAttachExportBridge?(exportBridge)
        context.coordinator.pendingSource = markdownSource
        context.coordinator.pendingRevision = contentRevision
        context.coordinator.pendingEmbedJSON = embeddedDiagramsJSON
        context.coordinator.pendingEmbedRevision = embeddedDiagramsRevision
        context.coordinator.pendingDocIdentity = documentIdentity
        context.coordinator.lastRevision = contentRevision
        context.coordinator.lastEmbedRevision = embeddedDiagramsRevision
        context.coordinator.lastDocIdentity = documentIdentity
        context.coordinator.lastZoom = zoomPercent
        context.coordinator.pendingZoom = zoomPercent
        context.coordinator.pendingBackdrop = backdrop
        context.coordinator.lastReloadNonce = reloadNonce
        context.coordinator.lastShowCommentHighlights = showCommentHighlights
        context.coordinator.pendingRestoreScroll = restoreScrollTrigger.map { ($0.scrollY, $0.scrollRatio) }
        context.coordinator.lastRestoreScrollNonce = restoreScrollTrigger?.nonce
        context.coordinator.lastScrollToTopNonce = scrollToTopNonce

        if let htmlURL = URL(string: "topograph-markdown://app/markdown.html") {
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
            context.coordinator.pendingSource = markdownSource
            context.coordinator.pendingRevision = contentRevision
            context.coordinator.pendingEmbedJSON = embeddedDiagramsJSON
            context.coordinator.pendingEmbedRevision = embeddedDiagramsRevision
            context.coordinator.pendingDocIdentity = documentIdentity
            context.coordinator.reloadHTML()
            return
        }

        let docChanged = context.coordinator.lastDocIdentity != documentIdentity
        let revChanged = context.coordinator.lastRevision != contentRevision
        let embedChanged = context.coordinator.lastEmbedRevision != embeddedDiagramsRevision
        let walkthroughChanged = context.coordinator.lastWalkthroughRevision != walkthroughRevision
        let commentsChanged = context.coordinator.lastFileCommentsRevision != fileCommentsRevision
        if docChanged || revChanged {
            context.coordinator.pendingEmbedJSON = embeddedDiagramsJSON
            context.coordinator.pendingEmbedRevision = embeddedDiagramsRevision
            context.coordinator.lastEmbedRevision = embeddedDiagramsRevision
            context.coordinator.contentStore?.updateEmbeddedDiagrams(embeddedDiagramsJSON)
            context.coordinator.contentStore?.updateWalkthrough(walkthroughJSON)
            context.coordinator.lastWalkthroughRevision = walkthroughRevision
            context.coordinator.contentStore?.updateFileComments(fileCommentsJSON)
            context.coordinator.lastFileCommentsRevision = fileCommentsRevision
            context.coordinator.loadMarkdown(
                markdownSource,
                documentIdentity: documentIdentity,
                revision: contentRevision,
                preserveScroll: !docChanged
            )
        } else {
            if embedChanged {
                context.coordinator.loadEmbeddedDiagramsOnly(embeddedDiagramsJSON, revision: embeddedDiagramsRevision)
            }
            if walkthroughChanged {
                context.coordinator.loadWalkthroughOnly(walkthroughJSON, revision: walkthroughRevision)
            }
            if commentsChanged {
                context.coordinator.loadFileCommentsOnly(fileCommentsJSON, revision: fileCommentsRevision)
            }
        }

        if context.coordinator.lastZoom != zoomPercent {
            context.coordinator.applyZoom(zoomPercent)
        }

        if context.coordinator.lastShowCommentHighlights != showCommentHighlights {
            context.coordinator.applyShowCommentHighlights(showCommentHighlights)
        }

        if let restoreScrollTrigger, context.coordinator.lastRestoreScrollNonce != restoreScrollTrigger.nonce {
            context.coordinator.lastRestoreScrollNonce = restoreScrollTrigger.nonce
            context.coordinator.pendingRestoreScroll = (restoreScrollTrigger.scrollY, restoreScrollTrigger.scrollRatio)
            context.coordinator.applyPendingRestoreScrollIfReady()
        }

        if let scrollToTopNonce, context.coordinator.lastScrollToTopNonce != scrollToTopNonce {
            context.coordinator.lastScrollToTopNonce = scrollToTopNonce
            context.coordinator.scrollToTop()
        }

        if let scrollTarget, context.coordinator.lastScrollTargetNonce != scrollTarget.nonce {
            context.coordinator.lastScrollTargetNonce = scrollTarget.nonce
            context.coordinator.applyScrollTarget(scrollTarget)
        }
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        coordinator.exportBridge?.webView = nil
        coordinator.parent.onAttachExportBridge?(nil)
        for name in messageNames {
            nsView.configuration.userContentController.removeScriptMessageHandler(forName: name)
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: MarkdownPreviewWebView
        weak var webView: WKWebView?
        var exportBridge: MarkdownExportBridge?
        var contentStore: MarkdownContentStore?
        var isLoaded = false

        var lastRevision: UInt64 = 0
        var lastEmbedRevision: UInt64 = 0
        var lastWalkthroughRevision: UInt64 = 0
        var lastFileCommentsRevision: UInt64 = 0
        var lastDocIdentity: String = ""
        var lastZoom: Int = 100
        var lastBackdrop: CanvasBackdrop = .grid
        var lastReloadNonce: UUID?
        var lastScrollTargetNonce: UUID?
        var lastShowCommentHighlights: Bool = true
        var lastRestoreScrollNonce: UUID?
        var pendingRestoreScroll: (scrollY: Double, scrollRatio: Double)?
        var lastScrollToTopNonce: UUID?

        var pendingSource: String = ""
        var pendingRevision: UInt64 = 0
        var pendingEmbedJSON: String = "[]"
        var pendingEmbedRevision: UInt64 = 0
        var pendingDocIdentity: String = ""
        var pendingZoom: Int = 100
        var pendingBackdrop: CanvasBackdrop = .grid

        init(parent: MarkdownPreviewWebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            applyBackdrop(pendingBackdrop)
            applyZoom(pendingZoom)
            applyShowCommentHighlights(lastShowCommentHighlights)
            loadMarkdown(
                pendingSource,
                documentIdentity: pendingDocIdentity,
                revision: pendingRevision,
                preserveScroll: false
            )
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }

            let scheme = url.scheme?.lowercased() ?? ""
            if scheme == "http" || scheme == "https" {
                NSWorkspace.shared.open(url)
                decisionHandler(.cancel)
                return
            }

            if scheme == "topograph-markdown" && navigationAction.navigationType == .linkActivated {
                if url.fragment != nil && url.path == "/markdown.html" {
                    decisionHandler(.allow)
                    return
                }

                var relPath = url.path
                while relPath.hasPrefix("/") {
                    relPath.removeFirst()
                }
                if !relPath.isEmpty && relPath != "markdown.html",
                   let docDir = parent.documentURL?.deletingLastPathComponent() {
                    let decoded = relPath.removingPercentEncoding ?? relPath
                    let candidate = docDir.appendingPathComponent(decoded, isDirectory: false).standardizedFileURL
                    if FileManager.default.fileExists(atPath: candidate.path) {
                        parent.onOpenLinkedFile(candidate)
                    }
                }
                decisionHandler(.cancel)
                return
            }

            decisionHandler(.allow)
        }

        func reloadHTML() {
            isLoaded = false
            contentStore?.update(
                source: pendingSource,
                documentURL: parent.documentURL,
                workspaceRootURL: parent.workspaceRootURL
            )
            contentStore?.updateEmbeddedDiagrams(pendingEmbedJSON)
            if let htmlURL = URL(string: "topograph-markdown://app/markdown.html") {
                webView?.load(URLRequest(url: htmlURL))
            }
        }

        func loadMarkdown(_ source: String, documentIdentity: String, revision: UInt64, preserveScroll: Bool) {
            pendingSource = source
            pendingDocIdentity = documentIdentity
            pendingRevision = revision
            lastDocIdentity = documentIdentity
            lastRevision = revision
            contentStore?.update(
                source: source,
                documentURL: parent.documentURL,
                workspaceRootURL: parent.workspaceRootURL
            )

            guard isLoaded, let webView else { return }
            let mdURL = "topograph-markdown://app/content.md?rev=\(revision)"
            let embedURL = "topograph-markdown://app/embedded-diagrams.json?rev=\(pendingEmbedRevision)"
            let preserveFlag = preserveScroll ? "true" : "false"
            webView.evaluateJavaScript("window.loadMarkdownFromURL('\(mdURL)', \(preserveFlag), '\(embedURL)');", completionHandler: nil)
        }

        func loadEmbeddedDiagramsOnly(_ json: String, revision: UInt64) {
            pendingEmbedJSON = json
            pendingEmbedRevision = revision
            lastEmbedRevision = revision
            contentStore?.updateEmbeddedDiagrams(json)
            guard isLoaded, let webView else { return }
            let embedURL = "topograph-markdown://app/embedded-diagrams.json?rev=\(revision)"
            webView.evaluateJavaScript("window.loadEmbeddedPlantUMLFromURL && window.loadEmbeddedPlantUMLFromURL('\(embedURL)');", completionHandler: nil)
        }

        func loadWalkthroughOnly(_ json: String, revision: UInt64) {
            lastWalkthroughRevision = revision
            contentStore?.updateWalkthrough(json)
            guard isLoaded, let webView else { return }
            let wtURL = "topograph-markdown://app/walkthrough-blocks.json?rev=\(revision)"
            webView.evaluateJavaScript("window.loadWalkthroughBlocksFromURL && window.loadWalkthroughBlocksFromURL('\(wtURL)');", completionHandler: nil)
        }

        func loadFileCommentsOnly(_ json: String, revision: UInt64) {
            lastFileCommentsRevision = revision
            contentStore?.updateFileComments(json)
            guard isLoaded, let webView else { return }
            let url = "topograph-markdown://app/file-comments.json?rev=\(revision)"
            webView.evaluateJavaScript("window.loadFileCommentsFromURL && window.loadFileCommentsFromURL('\(url)');", completionHandler: nil)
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

        func applyShowCommentHighlights(_ enabled: Bool) {
            lastShowCommentHighlights = enabled
            guard isLoaded, let webView else { return }
            webView.evaluateJavaScript("window.setShowCommentHighlights && window.setShowCommentHighlights(\(enabled ? "true" : "false"));", completionHandler: nil)
        }

        func applyPendingRestoreScrollIfReady() {
            guard isLoaded, let webView, let target = pendingRestoreScroll else { return }
            webView.evaluateJavaScript("window.restoreScrollPosition && window.restoreScrollPosition(\(target.scrollY), \(target.scrollRatio));", completionHandler: nil)
        }

        func scrollToTop() {
            pendingRestoreScroll = nil
            guard isLoaded, let webView else { return }
            webView.evaluateJavaScript("window.scrollToTopSmooth && window.scrollToTopSmooth();", completionHandler: nil)
        }

        func applyScrollTarget(_ target: MarkdownScrollTarget) {
            guard isLoaded, let webView else { return }
            let encodeJSON: (String) -> String = { s in
                (try? JSONSerialization.data(withJSONObject: [s]))
                    .flatMap { String(data: $0, encoding: .utf8) }
                    .map { String($0.dropFirst().dropLast()) } ?? "\"\""
            }
            switch target.kind {
            case .heading(let index, let title):
                webView.evaluateJavaScript("window.scrollToHeading && window.scrollToHeading(\(index), \(encodeJSON(title)));", completionHandler: nil)
            case .embeddedDiagram(let index):
                webView.evaluateJavaScript("window.scrollToEmbeddedDiagram && window.scrollToEmbeddedDiagram(\(index));", completionHandler: nil)
            case .commentQuote(let anchor, let threadID):
                webView.evaluateJavaScript("window.scrollToCommentQuote && window.scrollToCommentQuote(\(encodeJSON(anchor)), \(encodeJSON(threadID)));", completionHandler: nil)
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "zoomChanged", let value = message.body as? Int {
                lastZoom = value
                pendingZoom = value
                webView?.pageZoom = max(0.25, min(2.5, CGFloat(value) / 100.0))
                parent.onZoomChangedFromViewport(value)
                return
            }

            if message.name == "markdownRendered", let body = message.body as? [String: Any] {
                let duration = (body["durationMs"] as? NSNumber)?.intValue ?? 0
                let words = (body["wordCount"] as? NSNumber)?.intValue ?? 0
                parent.onRendered(duration, words)
                return
            }

            if message.name == "copyText", let body = message.body as? [String: Any], let text = body["text"] as? String {
                let label = body["label"] as? String ?? "SVG"
                parent.onCopyText?(text, label)
                return
            }

            if message.name == "openCodePeek", let body = message.body as? [String: Any], let path = body["path"] as? String {
                let repo = body["repoAlias"] as? String
                let line = (body["line"] as? NSNumber)?.intValue
                parent.onOpenCodePeek?(repo, path, line)
                return
            }

            if message.name == "openLens", let body = message.body as? [String: Any], let lensID = body["lensId"] as? String {
                parent.onOpenLens?(lensID)
                return
            }

            if message.name == "openMediaLightbox", let body = message.body as? [String: Any] {
                let item = buildMediaItem(from: body)
                var galleryItems: [MarkdownMediaItem] = []
                if let rawGallery = body["gallery"] as? [[String: Any]] {
                    galleryItems = rawGallery.map { buildMediaItem(from: $0) }
                }
                let startIndex = (body["index"] as? NSNumber)?.intValue ?? 0
                if let onGallery = parent.onOpenMediaGallery, !galleryItems.isEmpty {
                    onGallery(item, galleryItems, startIndex)
                } else {
                    parent.onOpenMediaLightbox?(item)
                }
                return
            }

            if message.name == "openRelativeFile", let body = message.body as? [String: Any], let rel = body["path"] as? String {
                let candidate = MarkdownAssetSchemeHandler.resolveAllowedAssetURL(
                    assetRel: rel,
                    docDir: parent.documentURL?.deletingLastPathComponent(),
                    wsRoot: parent.workspaceRootURL
                )
                if let candidate {
                    let imageExts: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "svg"]
                    if imageExts.contains(candidate.pathExtension.lowercased()), (parent.onOpenMediaGallery != nil || parent.onOpenMediaLightbox != nil) {
                        let item = MarkdownMediaItem(
                            kind: candidate.pathExtension.lowercased() == "svg" ? .svg : .image,
                            title: candidate.lastPathComponent,
                            sourceDocumentURL: parent.documentURL,
                            imageFileURL: candidate
                        )
                        if let onGallery = parent.onOpenMediaGallery {
                            onGallery(item, [item], 0)
                        } else {
                            parent.onOpenMediaLightbox?(item)
                        }
                    } else {
                        parent.onOpenLinkedFile(candidate)
                    }
                }
                return
            }

            if message.name == "commentAnchor", let body = message.body as? [String: Any],
               let kindStr = body["kind"] as? String {
                let kind = ReviewTargetKind(rawValue: kindStr) ?? .markdownSection
                let rawAnchor = (body["anchor"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let resolvedAnchor = (rawAnchor.isEmpty && kind == .file)
                    ? (parent.documentURL?.lastPathComponent ?? "Document")
                    : rawAnchor
                let quoteText = (body["quoteText"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let quotePrefix = body["quotePrefix"] as? String
                let quoteSuffix = body["quoteSuffix"] as? String
                if let detailed = parent.onCommentAnchorDetailed {
                    detailed(
                        kind,
                        resolvedAnchor,
                        (quoteText?.isEmpty == false) ? quoteText : nil,
                        (quotePrefix?.isEmpty == false) ? quotePrefix : nil,
                        (quoteSuffix?.isEmpty == false) ? quoteSuffix : nil
                    )
                } else {
                    parent.onCommentAnchor?(kind, resolvedAnchor)
                }
                return
            }

            if message.name == "commentAction", let body = message.body as? [String: Any],
               let action = body["action"] as? String,
               let threadID = body["threadId"] as? String {
                if action == "reply", let replyBody = body["body"] as? String {
                    parent.onCommentReply?(threadID, replyBody)
                } else {
                    parent.onCommentAction?(action, threadID)
                }
                return
            }

            if message.name == "readingPositionChanged", let body = message.body as? [String: Any] {
                let scrollY = (body["scrollY"] as? NSNumber)?.doubleValue ?? 0
                let scrollRatio = (body["scrollRatio"] as? NSNumber)?.doubleValue ?? 0
                parent.onReadingPositionChanged?(scrollY, scrollRatio)
            }
        }

        private func buildMediaItem(from body: [String: Any]) -> MarkdownMediaItem {
            let kindStr = (body["kind"] as? String ?? "image").lowercased()
            let title = (body["title"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Preview"
            let svg = body["svg"] as? String
            let source = body["source"] as? String
            let src = body["src"] as? String
            let assetRel = (body["assetRel"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

            let kind: MarkdownMediaKind
            switch kindStr {
            case "plantuml": kind = .plantUML
            case "mermaid": kind = .mermaid
            case "svg": kind = .svg
            default: kind = .image
            }

            let resolvedImageURL: URL?
            if !assetRel.isEmpty {
                resolvedImageURL = MarkdownAssetSchemeHandler.resolveAllowedAssetURL(
                    assetRel: assetRel,
                    docDir: parent.documentURL?.deletingLastPathComponent(),
                    wsRoot: parent.workspaceRootURL
                )
            } else {
                resolvedImageURL = nil
            }

            return MarkdownMediaItem(
                kind: kind,
                title: title,
                svgString: svg,
                plantUMLSource: source,
                sourceDocumentURL: parent.documentURL,
                imageFileURL: resolvedImageURL,
                imageSourceURLString: resolvedImageURL == nil ? src : nil
            )
        }
    }
}
