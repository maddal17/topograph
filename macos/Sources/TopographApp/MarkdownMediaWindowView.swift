import AppKit
import SwiftUI
import TopographCore
import UniformTypeIdentifiers
import WebKit

public enum MarkdownMediaKind: String, Sendable, Equatable {
    case image
    case svg
    case plantUML
    case mermaid

    var badgeLabel: String {
        switch self {
        case .image: return "IMAGE"
        case .svg: return "SVG"
        case .plantUML: return "PLANTUML"
        case .mermaid: return "MERMAID"
        }
    }
}

public struct MarkdownMediaItem: Sendable, Equatable {
    public let id: UUID
    public let kind: MarkdownMediaKind
    public let title: String
    public let svgString: String?
    public let plantUMLSource: String?
    public let sourceDocumentURL: URL?
    public let imageFileURL: URL?
    public let imageSourceURLString: String?

    public init(
        id: UUID = UUID(),
        kind: MarkdownMediaKind,
        title: String,
        svgString: String? = nil,
        plantUMLSource: String? = nil,
        sourceDocumentURL: URL? = nil,
        imageFileURL: URL? = nil,
        imageSourceURLString: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.svgString = svgString
        self.plantUMLSource = plantUMLSource
        self.sourceDocumentURL = sourceDocumentURL
        self.imageFileURL = imageFileURL
        self.imageSourceURLString = imageSourceURLString
    }
}

@MainActor
final class MarkdownMediaWindowViewModel: ObservableObject {
    @Published var gallery: [MarkdownMediaItem] = []
    @Published var currentIndex: Int = 0
    @Published var item: MarkdownMediaItem?
    @Published var resolvedSVGString: String?
    @Published var zoomPercent: Int = 100
    @Published var naturalWidth: Int = 0
    @Published var naturalHeight: Int = 0
    @Published var backdrop: CanvasBackdrop = .dark
    @Published var appearanceTheme: StudioAppearanceTheme
    @Published var statusMessage: String?
    @Published var renderError: String?
    @Published var isRendering: Bool = false
    @Published var zoomFitNonce: UUID = UUID()
    @Published var contentRevision: UInt64 = 0

    let renderService: PlantUMLRenderService
    private var renderTask: Task<Void, Never>?
    private var statusTask: Task<Void, Never>?

    init(renderService: PlantUMLRenderService, appearanceTheme: StudioAppearanceTheme) {
        self.renderService = renderService
        self.appearanceTheme = appearanceTheme
        self.backdrop = .dark
    }

    var canGoPrev: Bool { gallery.count > 1 && currentIndex > 0 }
    var canGoNext: Bool { gallery.count > 1 && currentIndex + 1 < gallery.count }

    func clearOnClose() {
        renderTask?.cancel()
        renderTask = nil
        statusTask?.cancel()
        statusTask = nil
        gallery = []
        currentIndex = 0
        item = nil
        resolvedSVGString = nil
        renderError = nil
        statusMessage = nil
        isRendering = false
        contentRevision &+= 1
    }

    func goPrevious() {
        guard canGoPrev else { return }
        currentIndex -= 1
        load(gallery[currentIndex])
    }

    func goNext() {
        guard canGoNext else { return }
        currentIndex += 1
        load(gallery[currentIndex])
    }

    func open(item newItem: MarkdownMediaItem, gallery newGallery: [MarkdownMediaItem] = [], startIndex: Int = 0) {
        if !newGallery.isEmpty {
            self.gallery = newGallery
            self.currentIndex = max(0, min(newGallery.count - 1, startIndex))
            load(self.gallery[self.currentIndex])
        } else {
            self.gallery = [newItem]
            self.currentIndex = 0
            load(newItem)
        }
    }

    var effectiveKind: MarkdownMediaKind {
        guard let item else { return .image }
        if item.kind == .image, let url = item.imageFileURL, url.pathExtension.lowercased() == "svg" {
            return .svg
        }
        return item.kind
    }

    var isVectorItem: Bool {
        switch effectiveKind {
        case .svg, .plantUML, .mermaid: return true
        case .image: return false
        }
    }

    func load(_ newItem: MarkdownMediaItem) {
        renderTask?.cancel()
        renderError = nil
        naturalWidth = 0
        naturalHeight = 0
        zoomPercent = 100
        statusMessage = nil

        var activeItem = newItem
        var svg = newItem.svgString

        // Promote linked local .svg files to crisp inline vector rendering.
        if activeItem.kind == .image,
           let url = activeItem.imageFileURL,
           url.pathExtension.lowercased() == "svg",
           let text = try? String(contentsOf: url, encoding: .utf8),
           text.contains("<svg") {
            activeItem = MarkdownMediaItem(
                id: newItem.id,
                kind: .svg,
                title: newItem.title,
                svgString: text,
                sourceDocumentURL: newItem.sourceDocumentURL,
                imageFileURL: newItem.imageFileURL
            )
            svg = text
        }

        self.item = activeItem
        self.resolvedSVGString = svg
        self.contentRevision &+= 1
        self.zoomFitNonce = UUID()

        // If PlantUML source exists but SVG is missing, render fresh crisp vector SVG.
        if activeItem.kind == .plantUML,
           (svg == nil || svg?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true),
           let source = activeItem.plantUMLSource,
           !source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            isRendering = true
            let docURL = activeItem.sourceDocumentURL
            let targetID = activeItem.id
            renderTask = Task { [weak self] in
                guard let self else { return }
                do {
                    let result = try await self.renderService.renderSVG(source: source, documentURL: docURL)
                    guard !Task.isCancelled, self.item?.id == targetID else { return }
                    self.isRendering = false
                    if let err = result.syntaxError {
                        self.renderError = "Line \(err.line): \(err.message)"
                    } else {
                        self.resolvedSVGString = result.svgString
                        self.contentRevision &+= 1
                        self.zoomFitNonce = UUID()
                    }
                } catch is CancellationError {
                    return
                } catch {
                    guard self.item?.id == targetID else { return }
                    self.isRendering = false
                    self.renderError = error.localizedDescription
                }
            }
        } else {
            isRendering = false
        }
    }

    func refreshCrispPlantUML() {
        guard let item, item.kind == .plantUML, let source = item.plantUMLSource else { return }
        renderTask?.cancel()
        isRendering = true
        renderError = nil
        let targetID = item.id
        let docURL = item.sourceDocumentURL
        renderTask = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await self.renderService.renderSVG(source: source, documentURL: docURL)
                guard !Task.isCancelled, self.item?.id == targetID else { return }
                self.isRendering = false
                if let err = result.syntaxError {
                    self.renderError = "Line \(err.line): \(err.message)"
                } else {
                    self.resolvedSVGString = result.svgString
                    self.contentRevision &+= 1
                    self.showStatus("Re-rendered crisp vector SVG")
                }
            } catch is CancellationError {
                return
            } catch {
                guard self.item?.id == targetID else { return }
                self.isRendering = false
                self.renderError = error.localizedDescription
            }
        }
    }

    func zoomIn() {
        let next = zoomPercent < 100 ? zoomPercent + 15 : zoomPercent + 25
        zoomPercent = min(600, next)
    }

    func zoomOut() {
        let next = zoomPercent <= 100 ? zoomPercent - 15 : zoomPercent - 25
        zoomPercent = max(15, next)
    }

    func resetZoom() {
        zoomPercent = 100
    }

    func zoomToFit() {
        zoomFitNonce = UUID()
    }

    func copySVG() {
        guard let svg = resolvedSVGString, !svg.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(svg, forType: .string)
        showStatus("Copied SVG to clipboard")
    }

    func exportSVGPanel() {
        guard let svg = resolvedSVGString, let data = svg.data(using: .utf8) else { return }
        let panel = NSSavePanel()
        panel.title = "Export Vector SVG"
        panel.allowedContentTypes = [.svg]
        panel.nameFieldStringValue = "\(sanitizedBaseName()).svg"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try data.write(to: url, options: .atomic)
                showStatus("Saved \(url.lastPathComponent)")
            } catch {
                renderError = error.localizedDescription
            }
        }
    }

    func copyHighResJPEG() {
        guard let item, let source = item.plantUMLSource else { return }
        Task { [weak self] in
            guard let self else { return }
            do {
                let res = try await self.renderService.exportHighResJPEG(
                    source: source,
                    baseWidth: max(0, self.naturalWidth),
                    options: JPEGExportOptions(sizingMode: .scaleMultiplier(3.0), quality: 0.95),
                    documentURL: item.sourceDocumentURL
                )
                guard let image = NSImage(data: res.jpegData) else { return }
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.writeObjects([image])
                self.showStatus("Copied JPEG (\(res.pixelWidth)×\(res.pixelHeight) px)")
            } catch {
                self.renderError = error.localizedDescription
            }
        }
    }

    func exportJPEGPanel() {
        guard let item, let source = item.plantUMLSource else { return }
        let panel = NSSavePanel()
        panel.title = "Export High-Res JPEG"
        panel.allowedContentTypes = [.jpeg]
        panel.nameFieldStringValue = "\(sanitizedBaseName()).jpg"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { [weak self] in
            guard let self else { return }
            do {
                let res = try await self.renderService.exportHighResJPEG(
                    source: source,
                    baseWidth: max(0, self.naturalWidth),
                    options: JPEGExportOptions(sizingMode: .scaleMultiplier(3.0), quality: 0.95),
                    documentURL: item.sourceDocumentURL
                )
                try res.jpegData.write(to: url, options: .atomic)
                self.showStatus("Saved \(url.lastPathComponent) (\(res.pixelWidth)×\(res.pixelHeight) px)")
            } catch {
                self.renderError = error.localizedDescription
            }
        }
    }

    func exportPNGPanel() {
        guard let item, let source = item.plantUMLSource else { return }
        let panel = NSSavePanel()
        panel.title = "Export PNG (2×)"
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "\(sanitizedBaseName()).png"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { [weak self] in
            guard let self else { return }
            do {
                let res = try await self.renderService.exportHighResPNG(
                    source: source,
                    baseWidth: max(0, self.naturalWidth),
                    sizingMode: .scaleMultiplier(2.0),
                    documentURL: item.sourceDocumentURL
                )
                try res.pngData.write(to: url, options: .atomic)
                self.showStatus("Saved \(url.lastPathComponent) (\(res.pixelWidth)×\(res.pixelHeight) px)")
            } catch {
                self.renderError = error.localizedDescription
            }
        }
    }

    func copyRasterImage() {
        guard let url = item?.imageFileURL, let img = NSImage(contentsOf: url) else {
            showStatus("Unable to copy remote image")
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects([img])
        showStatus("Copied image to clipboard")
    }

    func saveRasterImageCopy() {
        guard let srcURL = item?.imageFileURL else { return }
        let panel = NSSavePanel()
        panel.title = "Save Image Copy"
        panel.nameFieldStringValue = srcURL.lastPathComponent
        guard panel.runModal() == .OK, let dstURL = panel.url else { return }
        do {
            let data = try Data(contentsOf: srcURL)
            try data.write(to: dstURL, options: .atomic)
            showStatus("Saved \(dstURL.lastPathComponent)")
        } catch {
            renderError = error.localizedDescription
        }
    }

    func revealInFinder() {
        guard let url = item?.imageFileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    private func sanitizedBaseName() -> String {
        let raw = (item?.title ?? "diagram").trimmingCharacters(in: .whitespacesAndNewlines)
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = raw.unicodeScalars.map { allowed.contains($0) ? String($0) : "-" }.joined()
        let collapsed = cleaned.replacingOccurrences(of: "--+", with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return collapsed.isEmpty ? "diagram" : collapsed
    }

    private func showStatus(_ msg: String) {
        statusMessage = msg
        statusTask?.cancel()
        statusTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard let self, !Task.isCancelled else { return }
            self.statusMessage = nil
        }
    }
}

fileprivate final class MediaAssetStore: @unchecked Sendable {
    private let lock = NSLock()
    private var fileURL: URL?

    func update(fileURL: URL?) {
        lock.lock()
        self.fileURL = fileURL
        lock.unlock()
    }

    func currentFileURL() -> URL? {
        lock.lock()
        defer { lock.unlock() }
        return fileURL
    }
}

fileprivate final class MediaSchemeHandler: NSObject, WKURLSchemeHandler, @unchecked Sendable {
    private let assetStore: MediaAssetStore

    init(assetStore: MediaAssetStore) {
        self.assetStore = assetStore
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: any WKURLSchemeTask) {
        guard let url = urlSchemeTask.request.url else {
            urlSchemeTask.didFailWithError(NSError(domain: "MediaViewerError", code: 400, userInfo: nil))
            return
        }
        var rel = url.path
        while rel.hasPrefix("/") { rel.removeFirst() }

        if rel.isEmpty || rel == "viewer.html" {
            let data = Data(MarkdownMediaViewportWebView.viewerHTML.utf8)
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store"]
            ) ?? URLResponse(url: url, mimeType: "text/html", expectedContentLength: data.count, textEncodingName: "utf-8")
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
            return
        }

        if rel == "asset",
           let fileURL = assetStore.currentFileURL(),
           let data = try? Data(contentsOf: fileURL) {
            let mime = Self.mimeType(for: fileURL.pathExtension.lowercased())
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": mime, "Cache-Control": "no-store"]
            ) ?? URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: nil)
            urlSchemeTask.didReceive(response)
            urlSchemeTask.didReceive(data)
            urlSchemeTask.didFinish()
            return
        }

        urlSchemeTask.didFailWithError(NSError(domain: "MediaViewerError", code: 404, userInfo: nil))
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: any WKURLSchemeTask) {}

    private static func mimeType(for ext: String) -> String {
        switch ext {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "gif": return "image/gif"
        case "webp": return "image/webp"
        case "svg": return "image/svg+xml"
        case "heic": return "image/heic"
        case "bmp": return "image/bmp"
        case "tiff", "tif": return "image/tiff"
        default: return "application/octet-stream"
        }
    }
}

struct MarkdownMediaViewportWebView: NSViewRepresentable {
    var item: MarkdownMediaItem?
    var svgString: String?
    var contentRevision: UInt64
    var zoomPercent: Int
    var backdrop: CanvasBackdrop
    var zoomFitNonce: UUID
    var onZoomChanged: (Int) -> Void
    var onDimensionsResolved: (Int, Int) -> Void
    var onCloseRequested: () -> Void
    var onNavigatePrev: () -> Void = {}
    var onNavigateNext: () -> Void = {}

    private static let messageNames = ["zoomChanged", "dimensionsResolved", "closeWindow", "navigatePrev", "navigateNext"]

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> WKWebView {
        let store = MediaAssetStore()
        store.update(fileURL: item?.imageFileURL)
        context.coordinator.assetStore = store

        let config = TopographWebKit.makeConfiguration()
        config.setURLSchemeHandler(MediaSchemeHandler(assetStore: store), forURLScheme: "topograph-media")
        let ucc = WKUserContentController()
        let proxy = WeakScriptMessageProxy(target: context.coordinator)
        for name in Self.messageNames {
            ucc.add(proxy, name: name)
        }
        config.userContentController = ucc

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 900, height: 640), configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        context.coordinator.webView = webView
        context.coordinator.lastBackdrop = backdrop
        context.coordinator.lastFitNonce = zoomFitNonce

        if let url = URL(string: "topograph-media://app/viewer.html") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.assetStore?.update(fileURL: item?.imageFileURL)

        if context.coordinator.lastBackdrop != backdrop {
            context.coordinator.applyBackdrop(backdrop)
        }
        if context.coordinator.lastRevision != contentRevision {
            context.coordinator.pushCurrentContent()
        }
        if context.coordinator.lastZoom != zoomPercent {
            context.coordinator.applyZoom(zoomPercent)
        }
        if context.coordinator.lastFitNonce != zoomFitNonce {
            context.coordinator.lastFitNonce = zoomFitNonce
            context.coordinator.triggerFit()
        }
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        for name in messageNames {
            nsView.configuration.userContentController.removeScriptMessageHandler(forName: name)
        }
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: MarkdownMediaViewportWebView
        weak var webView: WKWebView?
        fileprivate var assetStore: MediaAssetStore?
        var isLoaded = false
        var lastRevision: UInt64 = 0
        var lastZoom: Int = 100
        var lastBackdrop: CanvasBackdrop = .grid
        var lastFitNonce: UUID?

        init(parent: MarkdownMediaViewportWebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            applyBackdrop(parent.backdrop)
            pushCurrentContent()
        }

        func pushCurrentContent() {
            guard isLoaded, let webView else { return }
            lastRevision = parent.contentRevision
            guard let item = parent.item else {
                webView.evaluateJavaScript("window.clearMedia && window.clearMedia();", completionHandler: nil)
                return
            }

            if let svg = parent.svgString, !svg.isEmpty {
                let b64 = Data(svg.utf8).base64EncodedString()
                webView.evaluateJavaScript("window.setVectorSVG('\(b64)');", completionHandler: nil)
            } else if let fileURL = item.imageFileURL {
                assetStore?.update(fileURL: fileURL)
                let assetURL = "topograph-media://app/asset?rev=\(parent.contentRevision)"
                webView.evaluateJavaScript("window.setRasterURL(\(jsString(assetURL)));", completionHandler: nil)
            } else if let src = item.imageSourceURLString, !src.isEmpty {
                webView.evaluateJavaScript("window.setRasterURL(\(jsString(src)));", completionHandler: nil)
            }
        }

        func applyZoom(_ zoom: Int) {
            lastZoom = zoom
            guard isLoaded else { return }
            webView?.evaluateJavaScript("window.setZoomPercent && window.setZoomPercent(\(zoom));", completionHandler: nil)
        }

        func applyBackdrop(_ backdrop: CanvasBackdrop) {
            lastBackdrop = backdrop
            guard isLoaded else { return }
            webView?.evaluateJavaScript("window.setBackdrop && window.setBackdrop('\(backdrop.rawValue.lowercased())');", completionHandler: nil)
        }

        func triggerFit() {
            guard isLoaded else { return }
            webView?.evaluateJavaScript("window.zoomToFit && window.zoomToFit();", completionHandler: nil)
        }

        private func jsString(_ s: String) -> String {
            guard let data = try? JSONSerialization.data(withJSONObject: [s]),
                  let str = String(data: data, encoding: .utf8),
                  str.count >= 2 else { return "\"\"" }
            return String(str.dropFirst().dropLast())
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "zoomChanged", let val = message.body as? NSNumber {
                let pct = val.intValue
                lastZoom = pct
                parent.onZoomChanged(pct)
            } else if message.name == "dimensionsResolved", let body = message.body as? [String: Any] {
                let w = (body["width"] as? NSNumber)?.intValue ?? 0
                let h = (body["height"] as? NSNumber)?.intValue ?? 0
                parent.onDimensionsResolved(w, h)
            } else if message.name == "closeWindow" {
                parent.onCloseRequested()
            } else if message.name == "navigatePrev" {
                parent.onNavigatePrev()
            } else if message.name == "navigateNext" {
                parent.onNavigateNext()
            }
        }
    }

    // Crisp native vector + full-res raster pan/zoom viewport.
    // Deliberately avoids CSS transform:scale() / will-change:transform so WebKit
    // re-rasterizes live inline <svg> paths & fonts sharply at every zoom level.
    static let viewerHTML: String = """
    <!DOCTYPE html>
    <html>
    <head>
    <meta charset="utf-8" />
    <style>
      * { box-sizing: border-box; }
      html, body, #viewport {
        margin: 0; padding: 0; width: 100%; height: 100%;
        overflow: hidden; user-select: none; position: relative;
        font-family: -apple-system, BlinkMacSystemFont, sans-serif;
      }
      body.backdrop-dark { background: rgba(11, 13, 18, 0.94); }
      body.backdrop-light { background: rgba(242, 245, 249, 0.96); }
      body.backdrop-grid {
        background-color: #f8fafc;
        background-image:
          linear-gradient(to right, rgba(15, 23, 42, 0.055) 1px, transparent 1px),
          linear-gradient(to bottom, rgba(15, 23, 42, 0.055) 1px, transparent 1px);
        background-size: 20px 20px;
      }
      #viewport { cursor: grab; touch-action: none; }
      #viewport.panning { cursor: grabbing; }
      #stage {
        position: absolute;
        left: 0;
        top: 0;
        border-radius: 12px;
        box-shadow: 0 24px 64px rgba(0, 0, 0, 0.45);
        line-height: 0;
        background: transparent;
      }
      #stage svg, #stage img {
        display: block;
        border-radius: 10px;
        background: #ffffff;
        pointer-events: none;
      }
      body.backdrop-dark #stage svg {
        background: #f8fafc;
      }
    </style>
    </head>
    <body class="backdrop-dark">
      <div id="viewport">
        <div id="stage"></div>
      </div>
    <script>
      const viewport = document.getElementById('viewport');
      const stage = document.getElementById('stage');

      let activeEl = null;
      let isVectorMode = false;
      let userModifiedView = false;
      let naturalWidth = 0;
      let naturalHeight = 0;
      let scale = 1.0;
      let panX = 24;
      let panY = 24;
      let isDragging = false;
      let dragStartX = 0;
      let dragStartY = 0;
      let panStartX = 0;
      let panStartY = 0;
      let lastFitScale = 1.0;

      function post(name, payload) {
        if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers[name]) {
          window.webkit.messageHandlers[name].postMessage(payload);
        }
      }

      function decodeBase64UTF8(b64) {
        const bin = atob(b64);
        const bytes = new Uint8Array(bin.length);
        for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
        return new TextDecoder('utf-8').decode(bytes);
      }

      function applyLayout() {
        stage.style.left = Math.round(panX) + 'px';
        stage.style.top = Math.round(panY) + 'px';
        if (activeEl && naturalWidth > 0 && naturalHeight > 0) {
          // Resize element directly (NO CSS transform scale) for crisp Retina vector rendering!
          activeEl.style.width = Math.max(1, naturalWidth * scale) + 'px';
          activeEl.style.height = Math.max(1, naturalHeight * scale) + 'px';
        }
      }

      function notifyZoom() {
        post('zoomChanged', Math.max(15, Math.min(600, Math.round(scale * 100))));
      }

      function fitAndCenter(notify) {
        const vw = viewport.clientWidth || 800;
        const vh = viewport.clientHeight || 600;
        if (!naturalWidth || !naturalHeight || vw < 40 || vh < 40) return;
        const topPad = 58;
        const bottomPad = 68;
        if (isVectorMode) {
          // Fit PlantUML / vector diagrams by width; anchor top-first when taller than viewport.
          const availW = Math.max(80, vw - 48);
          const availH = Math.max(80, vh - topPad - bottomPad);
          scale = Math.max(0.15, Math.min(1.5, availW / naturalWidth));
          const scaledW = naturalWidth * scale;
          const scaledH = naturalHeight * scale;
          lastFitScale = scale;
          panX = (vw - scaledW) / 2;
          panY = scaledH <= availH ? topPad + (availH - scaledH) / 2 : topPad;
        } else {
          const availW = Math.max(80, vw - 96);
          const availH = Math.max(80, vh - topPad - bottomPad - 12);
          scale = Math.max(0.15, Math.min(1.5, Math.min(availW / naturalWidth, availH / naturalHeight)));
          lastFitScale = scale;
          panX = (vw - naturalWidth * scale) / 2;
          panY = topPad + (availH - naturalHeight * scale) / 2;
        }
        applyLayout();
        if (notify) notifyZoom();
      }

      function zoomAround(nextScale, anchorX, anchorY) {
        const clamped = Math.max(0.15, Math.min(6.0, nextScale));
        if (Math.abs(clamped - scale) < 0.001) return;
        const ratio = clamped / scale;
        panX = anchorX - (anchorX - panX) * ratio;
        panY = anchorY - (anchorY - panY) * ratio;
        scale = clamped;
        userModifiedView = true;
        applyLayout();
        notifyZoom();
      }

      window.clearMedia = function() {
        stage.innerHTML = '';
        activeEl = null;
        naturalWidth = 0;
        naturalHeight = 0;
      };

      window.setVectorSVG = function(b64) {
        const svgText = decodeBase64UTF8(b64);
        stage.innerHTML = svgText;
        const svg = stage.querySelector('svg');
        if (!svg) return;
        isVectorMode = true;
        userModifiedView = false;

        let w = parseFloat(svg.getAttribute('width'));
        let h = parseFloat(svg.getAttribute('height'));
        const vbAttr = svg.getAttribute('viewBox');
        if (vbAttr) {
          const parts = vbAttr.trim().split(/[\\s,]+/).map(Number);
          if (parts.length === 4 && parts[2] > 0 && parts[3] > 0) {
            if (!w || isNaN(w)) w = parts[2];
            if (!h || isNaN(h)) h = parts[3];
          }
        }
        if ((!w || isNaN(w) || !h || isNaN(h)) && typeof svg.getBBox === 'function') {
          try {
            const box = svg.getBBox();
            if (box.width > 0 && box.height > 0) {
              w = box.width;
              h = box.height;
            }
          } catch (_) {}
        }
        if (!w || w <= 0) w = 800;
        if (!h || h <= 0) h = 600;
        if (!vbAttr) {
          svg.setAttribute('viewBox', '0 0 ' + w + ' ' + h);
        }
        svg.setAttribute('preserveAspectRatio', 'xMidYMid meet');
        svg.removeAttribute('width');
        svg.removeAttribute('height');

        naturalWidth = w;
        naturalHeight = h;
        activeEl = svg;
        post('dimensionsResolved', { width: Math.round(w), height: Math.round(h) });
        fitAndCenter(true);
      };

      window.setRasterURL = function(url) {
        stage.innerHTML = '';
        isVectorMode = false;
        userModifiedView = false;
        const img = document.createElement('img');
        img.decoding = 'async';
        img.draggable = false;
        img.onload = function() {
          naturalWidth = img.naturalWidth || 800;
          naturalHeight = img.naturalHeight || 600;
          activeEl = img;
          post('dimensionsResolved', { width: naturalWidth, height: naturalHeight });
          fitAndCenter(true);
        };
        img.src = url;
        stage.appendChild(img);
      };

      window.setZoomPercent = function(pct) {
        const vw = viewport.clientWidth || 800;
        const vh = viewport.clientHeight || 600;
        const target = Math.max(0.15, Math.min(6.0, pct / 100.0));
        if (Math.abs(target - scale) < 0.001) return;
        const ratio = target / scale;
        panX = vw / 2 - (vw / 2 - panX) * ratio;
        panY = vh / 2 - (vh / 2 - panY) * ratio;
        scale = target;
        applyLayout();
      };

      window.zoomToFit = function() {
        userModifiedView = false;
        fitAndCenter(true);
      };

      window.setBackdrop = function(mode) {
        document.body.className = 'backdrop-' + (mode || 'dark');
      };

      if (typeof ResizeObserver !== 'undefined') {
        const ro = new ResizeObserver(function() {
          if (naturalWidth > 0 && !userModifiedView) {
            fitAndCenter(true);
          }
        });
        ro.observe(viewport);
      }

      viewport.addEventListener('mousedown', function(e) {
        if (e.button !== 0) return;
        isDragging = true;
        dragStartX = e.clientX;
        dragStartY = e.clientY;
        panStartX = panX;
        panStartY = panY;
        viewport.classList.add('panning');
      });

      window.addEventListener('mousemove', function(e) {
        if (!isDragging) return;
        if (Math.hypot(e.clientX - dragStartX, e.clientY - dragStartY) >= 4) {
          userModifiedView = true;
        }
        panX = panStartX + (e.clientX - dragStartX);
        panY = panStartY + (e.clientY - dragStartY);
        applyLayout();
      });

      window.addEventListener('mouseup', function(e) {
        if (!isDragging) return;
        isDragging = false;
        viewport.classList.remove('panning');
        const dist = Math.hypot(e.clientX - dragStartX, e.clientY - dragStartY);
        // Telegram-like click outside media stage to dismiss
        if (dist < 4 && (e.target === viewport || e.target === document.body)) {
          post('closeWindow', true);
        }
      });

      viewport.addEventListener('wheel', function(e) {
        e.preventDefault();
        if (e.metaKey || e.ctrlKey) {
          const factor = e.deltaY < 0 ? 1.12 : 1 / 1.12;
          zoomAround(scale * factor, e.clientX, e.clientY);
        } else {
          userModifiedView = true;
          panX -= e.deltaX;
          panY -= e.deltaY;
          applyLayout();
        }
      }, { passive: false });

      viewport.addEventListener('dblclick', function(e) {
        const nearFit = Math.abs(scale - lastFitScale) < 0.05;
        const target = nearFit ? (Math.abs(lastFitScale - 1.0) < 0.1 ? 2.0 : 1.0) : lastFitScale;
        zoomAround(target, e.clientX, e.clientY);
      });

      window.addEventListener('keydown', function(e) {
        if (e.key === 'Escape') {
          post('closeWindow', true);
        } else if (e.key === 'ArrowLeft') {
          post('navigatePrev', true);
        } else if (e.key === 'ArrowRight') {
          post('navigateNext', true);
        } else if (e.key === '+' || e.key === '=') {
          const vw = viewport.clientWidth || 800;
          const vh = viewport.clientHeight || 600;
          zoomAround(scale * 1.2, vw / 2, vh / 2);
        } else if (e.key === '-' || e.key === '_') {
          const vw = viewport.clientWidth || 800;
          const vh = viewport.clientHeight || 600;
          zoomAround(scale / 1.2, vw / 2, vh / 2);
        } else if (e.key === '0') {
          const vw = viewport.clientWidth || 800;
          const vh = viewport.clientHeight || 600;
          zoomAround(1.0, vw / 2, vh / 2);
        } else if (e.key.toLowerCase() === 'f') {
          fitAndCenter(true);
        }
      });
    </script>
    </body>
    </html>
    """
}

struct MarkdownMediaWindowView: View {
    @ObservedObject var viewModel: MarkdownMediaWindowViewModel
    var isInlineOverlay: Bool = false
    var onPopOut: (() -> Void)? = nil
    let onClose: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @State private var showControls = true

    private var isDarkBackdrop: Bool {
        viewModel.backdrop == .dark
    }

    var body: some View {
        ZStack {
            // Full-bleed viewport (Telegram Desktop lightbox style)
            MarkdownMediaViewportWebView(
                item: viewModel.item,
                svgString: viewModel.resolvedSVGString,
                contentRevision: viewModel.contentRevision,
                zoomPercent: viewModel.zoomPercent,
                backdrop: viewModel.backdrop,
                zoomFitNonce: viewModel.zoomFitNonce,
                onZoomChanged: { pct in
                    viewModel.zoomPercent = pct
                },
                onDimensionsResolved: { w, h in
                    viewModel.naturalWidth = w
                    viewModel.naturalHeight = h
                },
                onCloseRequested: onClose,
                onNavigatePrev: { viewModel.goPrevious() },
                onNavigateNext: { viewModel.goNext() }
            )
            .ignoresSafeArea()

            // Floating top overlay: media badge + title + gallery counter (left) & pop-out/close buttons (right)
            VStack {
                HStack(alignment: .center, spacing: 10) {
                    if !isInlineOverlay {
                        // Spacer for macOS traffic lights when full-size content view is active
                        Color.clear.frame(width: 68, height: 1)
                    }

                    HStack(spacing: 8) {
                        Text(viewModel.effectiveKind.badgeLabel)
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.28))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())

                        Text(viewModel.item?.title ?? "Preview")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(isDarkBackdrop ? .white : .primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: 340, alignment: .leading)

                        if viewModel.naturalWidth > 0 && viewModel.naturalHeight > 0 {
                            Text("\(viewModel.naturalWidth)×\(viewModel.naturalHeight)")
                                .font(.system(size: 10, design: .monospaced).monospacedDigit())
                                .foregroundStyle(isDarkBackdrop ? Color.white.opacity(0.65) : Color.secondary)
                        }

                        if viewModel.gallery.count > 1 {
                            Text("\(viewModel.currentIndex + 1) / \(viewModel.gallery.count)")
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced).monospacedDigit())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Color.white.opacity(isDarkBackdrop ? 0.14 : 0.25))
                                .foregroundStyle(isDarkBackdrop ? .white : .primary)
                                .clipShape(Capsule())
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(overlayMaterial)
                    .clipShape(Capsule())
                    .overlay(Capsule().strokeBorder(overlayBorder, lineWidth: 0.75))

                    Spacer(minLength: 12)

                    if isInlineOverlay, let onPopOut {
                        Button(action: onPopOut) {
                            Image(systemName: "arrow.up.right.square")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(isDarkBackdrop ? .white : .primary)
                                .frame(width: 30, height: 30)
                                .background(overlayMaterial)
                                .clipShape(Circle())
                                .overlay(Circle().strokeBorder(overlayBorder, lineWidth: 0.75))
                        }
                        .buttonStyle(.plain)
                        .help("Open in separate floating window")
                    }

                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(isDarkBackdrop ? .white : .primary)
                            .frame(width: 30, height: 30)
                            .background(overlayMaterial)
                            .clipShape(Circle())
                            .overlay(Circle().strokeBorder(overlayBorder, lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.escape, modifiers: [])
                    .help("Close (Esc)")
                }
                .padding(.horizontal, 14)
                .padding(.top, 12)

                Spacer()
            }

            // Left / Right translucent gallery chevrons
            if viewModel.gallery.count > 1 {
                HStack {
                    Button {
                        viewModel.goPrevious()
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(isDarkBackdrop ? .white : .primary)
                            .frame(width: 40, height: 40)
                            .background(overlayMaterial)
                            .clipShape(Circle())
                            .overlay(Circle().strokeBorder(overlayBorder, lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)
                    .disabled(!viewModel.canGoPrev)
                    .opacity(viewModel.canGoPrev ? 0.92 : 0.28)
                    .padding(.leading, 18)
                    .help("Previous (←)")

                    Spacer()

                    Button {
                        viewModel.goNext()
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(isDarkBackdrop ? .white : .primary)
                            .frame(width: 40, height: 40)
                            .background(overlayMaterial)
                            .clipShape(Circle())
                            .overlay(Circle().strokeBorder(overlayBorder, lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)
                    .disabled(!viewModel.canGoNext)
                    .opacity(viewModel.canGoNext ? 0.92 : 0.28)
                    .padding(.trailing, 18)
                    .help("Next (→)")
                }
            }

            // Center loading / error cards
            if viewModel.isRendering {
                VStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Rendering crisp vector diagram…")
                        .font(.caption)
                        .foregroundStyle(isDarkBackdrop ? Color.white.opacity(0.85) : .secondary)
                }
                .padding(18)
                .background(overlayMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(overlayBorder, lineWidth: 0.75))
            }

            if let err = viewModel.renderError, !err.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(isDarkBackdrop ? .white : .primary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 380)
                }
                .padding(18)
                .background(overlayMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(overlayBorder, lineWidth: 0.75))
            }

            // Floating bottom glass pill toolbar + toast status
            VStack(spacing: 8) {
                Spacer()

                if let msg = viewModel.statusMessage {
                    Text(msg)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(isDarkBackdrop ? .white : .primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(overlayMaterial)
                        .clipShape(Capsule())
                        .overlay(Capsule().strokeBorder(overlayBorder, lineWidth: 0.75))
                        .allowsHitTesting(false)
                }

                floatingBottomBar
                    .padding(.bottom, 18)
            }
        }
        .background(isDarkBackdrop ? Color(nsColor: NSColor(calibratedRed: 0.043, green: 0.051, blue: 0.071, alpha: 0.96)) : Color(nsColor: .windowBackgroundColor))
        .preferredColorScheme(isDarkBackdrop ? .dark : viewModel.appearanceTheme.preferredColorScheme)
    }

    private var overlayMaterial: AnyShapeStyle {
        isDarkBackdrop ? AnyShapeStyle(Color.black.opacity(0.62)) : AnyShapeStyle(.ultraThinMaterial)
    }

    private var overlayBorder: Color {
        isDarkBackdrop ? Color.white.opacity(0.14) : Color.black.opacity(0.12)
    }

    private var floatingBottomBar: some View {
        HStack(spacing: 6) {
            Button {
                viewModel.zoomOut()
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("Zoom Out (-)")

            Button {
                viewModel.resetZoom()
            } label: {
                Text("\(viewModel.zoomPercent)%")
                    .font(.system(size: 11, weight: .medium, design: .monospaced).monospacedDigit())
                    .frame(minWidth: 44, minHeight: 24)
            }
            .buttonStyle(.plain)
            .help("Actual Size 100% (0)")

            Button {
                viewModel.zoomIn()
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("Zoom In (+)")

            Button {
                viewModel.zoomToFit()
            } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: 10.5, weight: .medium))
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("Fit to Window (F)")

            Divider().frame(height: 16).opacity(0.4)

            // Cycle Dark / Grid / Light backdrop cleanly inside the glass pill
            Button {
                switch viewModel.backdrop {
                case .dark: viewModel.backdrop = .grid
                case .grid: viewModel.backdrop = .light
                case .light: viewModel.backdrop = .dark
                }
            } label: {
                Image(systemName: viewModel.backdrop == .dark ? "moon.fill" : (viewModel.backdrop == .grid ? "grid" : "sun.max.fill"))
                    .font(.system(size: 11, weight: .medium))
                    .frame(width: 26, height: 24)
            }
            .buttonStyle(.plain)
            .help("Backdrop: \(viewModel.backdrop.rawValue) (click to cycle)")

            if viewModel.effectiveKind == .plantUML {
                Button {
                    viewModel.refreshCrispPlantUML()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11, weight: .medium))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("Re-render crisp PlantUML SVG")
            }

            Divider().frame(height: 16).opacity(0.4)

            Menu {
                switch viewModel.effectiveKind {
                case .plantUML:
                    Button("Export High-Res JPEG…") { viewModel.exportJPEGPanel() }
                    Button("Copy High-Res JPEG to Clipboard") { viewModel.copyHighResJPEG() }
                    Divider()
                    Button("Export PNG (2×)…") { viewModel.exportPNGPanel() }
                    Button("Export Vector SVG…") { viewModel.exportSVGPanel() }
                    Button("Copy Vector SVG") { viewModel.copySVG() }
                case .mermaid, .svg:
                    Button("Export Vector SVG…") { viewModel.exportSVGPanel() }
                    Button("Copy Vector SVG") { viewModel.copySVG() }
                case .image:
                    Button("Copy Image") { viewModel.copyRasterImage() }
                        .disabled(viewModel.item?.imageFileURL == nil)
                    Button("Save Image Copy…") { viewModel.saveRasterImageCopy() }
                        .disabled(viewModel.item?.imageFileURL == nil)
                    if viewModel.item?.imageFileURL != nil {
                        Divider()
                        Button("Reveal in Finder") { viewModel.revealInFinder() }
                    }
                }
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
                    .font(.system(size: 11.5, weight: .semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .foregroundStyle(isDarkBackdrop ? .white : .primary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(overlayMaterial)
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(overlayBorder, lineWidth: 0.75))
        .shadow(color: .black.opacity(0.32), radius: 18, y: 6)
    }
}

@MainActor
final class MarkdownMediaWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let viewModel: MarkdownMediaWindowViewModel

    init(renderService: PlantUMLRenderService, appearanceTheme: StudioAppearanceTheme) {
        self.viewModel = MarkdownMediaWindowViewModel(renderService: renderService, appearanceTheme: appearanceTheme)
        super.init()
    }

    func show(item: MarkdownMediaItem, gallery: [MarkdownMediaItem] = [], startIndex: Int = 0, appearanceTheme: StudioAppearanceTheme) {
        viewModel.appearanceTheme = appearanceTheme
        viewModel.backdrop = .dark
        viewModel.open(item: item, gallery: gallery, startIndex: startIndex)

        if let existing = window {
            existing.title = "\(viewModel.item?.title ?? item.title) — \(viewModel.effectiveKind.badgeLabel)"
            applyAppearance(appearanceTheme, to: existing)
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let view = MarkdownMediaWindowView(viewModel: viewModel) { [weak self] in
            self?.window?.close()
        }
        let hosting = NSHostingController(rootView: view)
        let win = NSWindow(contentViewController: hosting)
        win.styleMask.insert(.fullSizeContentView)
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = false
        win.backgroundColor = NSColor(calibratedRed: 0.043, green: 0.051, blue: 0.071, alpha: 0.96)
        win.title = "\(viewModel.item?.title ?? item.title) — \(viewModel.effectiveKind.badgeLabel)"
        win.setContentSize(NSSize(width: 1120, height: 780))
        win.minSize = NSSize(width: 620, height: 440)
        if !win.setFrameUsingName("Topograph.MediaLightboxWindowFrame") {
            win.center()
        }
        win.setFrameAutosaveName("Topograph.MediaLightboxWindowFrame")
        win.isReleasedWhenClosed = false
        win.delegate = self
        applyAppearance(appearanceTheme, to: win)
        win.makeKeyAndOrderFront(nil)
        self.window = win
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        viewModel.clearOnClose()
        window?.delegate = nil
        window?.contentViewController = nil
        window = nil
    }

    private func applyAppearance(_ theme: StudioAppearanceTheme, to window: NSWindow) {
        window.appearance = NSAppearance(named: .darkAqua)
    }
}
