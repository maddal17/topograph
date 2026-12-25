import AppKit
import TopographCore
import SwiftUI
import WebKit

final class WeakScriptMessageProxy: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(target: WKScriptMessageHandler) {
        self.target = target
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

final class StudioDiagramContextMenu: NSMenu {}

final class DiagramCanvasWebView: WKWebView {
    var onSafeReload: (() -> Void)?
    var lastOpenedMenuTitles: [String] = []
    var autoDismissMenuForSelfTest: Bool = false

    override func reload(_ sender: Any?) {
        onSafeReload?()
    }

    override func reloadFromOrigin(_ sender: Any?) {
        onSafeReload?()
    }

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        if !(menu is StudioDiagramContextMenu) {
            menu.removeAllItems()
        }
        lastOpenedMenuTitles = menu.items.filter { !$0.isSeparatorItem }.map(\.title)
        if autoDismissMenuForSelfTest && menu is StudioDiagramContextMenu {
            Task { @MainActor [weak menu] in
                try? await Task.sleep(nanoseconds: 120_000_000)
                menu?.cancelTracking()
            }
        }
        super.willOpenMenu(menu, with: event)
    }
}

struct DiagramPreviewWebView: NSViewRepresentable {
    var svgString: String
    var zoomPercent: Int
    var backdrop: CanvasBackdrop
    var zoomFitNonce: UUID
    var reloadNonce: UUID
    var highlightedSourceLine: Int? = nil
    var openCommentsJSON: String = "[]"
    var openCommentsRevision: UInt64 = 0
    var onCommentPinClicked: ((String) -> Void)? = nil
    var resolveHit: (DiagramHitContext) -> DiagramSourceLocation?
    var onNavigateToLocation: (DiagramSourceLocation) -> Void
    var onCommentOnElement: ((DiagramSourceLocation) -> Void)? = nil
    var onReloadRequested: () -> Void
    var onZoomToFitRequested: () -> Void
    var onResetZoomRequested: () -> Void
    var onCopyJPEGRequested: () -> Void
    var onExportJPEGRequested: () -> Void
    var onZoomChangedFromViewport: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> DiagramCanvasWebView {
        let config = TopographWebKit.makeConfiguration()
        let userContentController = WKUserContentController()
        let proxy = WeakScriptMessageProxy(target: context.coordinator)
        userContentController.add(proxy, name: "zoomChanged")
        userContentController.add(proxy, name: "contextMenuRequested")
        userContentController.add(proxy, name: "openExternalURL")
        userContentController.add(proxy, name: "commentPinClicked")
        config.userContentController = userContentController

        let webView = DiagramCanvasWebView(frame: NSRect(x: 0, y: 0, width: 640, height: 640), configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.onSafeReload = { [weak coordinator = context.coordinator] in
            coordinator?.handleSafeReloadFromWebView()
        }
        webView.loadHTMLString(Self.viewportHTML, baseURL: nil)

        context.coordinator.webView = webView
        context.coordinator.pendingSVG = svgString
        context.coordinator.pendingZoom = zoomPercent
        context.coordinator.pendingBackdrop = backdrop
        context.coordinator.lastReloadNonce = reloadNonce
        return webView
    }

    func updateNSView(_ webView: DiagramCanvasWebView, context: Context) {
        context.coordinator.parent = self

        if context.coordinator.lastSVG != svgString {
            context.coordinator.applySVG(svgString)
        }
        if context.coordinator.lastZoom != zoomPercent {
            context.coordinator.applyZoom(zoomPercent)
        }
        if context.coordinator.lastBackdrop != backdrop {
            context.coordinator.applyBackdrop(backdrop)
        }
        if context.coordinator.lastZoomFitNonce != zoomFitNonce {
            context.coordinator.lastZoomFitNonce = zoomFitNonce
            context.coordinator.triggerZoomToFit()
        }
        if context.coordinator.lastReloadNonce != reloadNonce {
            context.coordinator.lastReloadNonce = reloadNonce
            context.coordinator.reloadViewportHTML()
        }
        if context.coordinator.lastHighlightedLine != highlightedSourceLine {
            context.coordinator.lastHighlightedLine = highlightedSourceLine
            context.coordinator.applyHighlightedSourceLine(highlightedSourceLine)
        }
        if context.coordinator.lastCommentsRevision != openCommentsRevision {
            context.coordinator.lastCommentsRevision = openCommentsRevision
            context.coordinator.applyCommentPins(openCommentsJSON)
        }
    }

    static func dismantleNSView(_ nsView: DiagramCanvasWebView, coordinator: Coordinator) {
        nsView.onSafeReload = nil
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: "zoomChanged")
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: "contextMenuRequested")
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: "openExternalURL")
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: "commentPinClicked")
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        var parent: DiagramPreviewWebView
        weak var webView: DiagramCanvasWebView?
        var isLoaded = false

        var lastSVG: String = ""
        var lastZoom: Int = 100
        var lastBackdrop: CanvasBackdrop = .grid
        var lastZoomFitNonce: UUID?
        var lastReloadNonce: UUID?
        var lastHighlightedLine: Int? = nil
        var lastCommentsRevision: UInt64 = 0

        var pendingSVG: String = ""
        var pendingZoom: Int = 100
        var pendingBackdrop: CanvasBackdrop = .grid

        private var pendingMenuLocation: DiagramSourceLocation?

        init(parent: DiagramPreviewWebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            applyBackdrop(pendingBackdrop)
            if !pendingSVG.isEmpty {
                applySVG(pendingSVG)
            }
            if pendingZoom != 100 {
                applyZoom(pendingZoom)
            }
            applyCommentPins(parent.openCommentsJSON)
        }

        func reloadViewportHTML() {
            guard let webView else { return }
            isLoaded = false
            webView.loadHTMLString(DiagramPreviewWebView.viewportHTML, baseURL: nil)
        }

        func handleSafeReloadFromWebView() {
            parent.onReloadRequested()
        }

        func applySVG(_ svg: String) {
            lastSVG = svg
            pendingSVG = svg
            guard isLoaded, let webView else { return }
            let b64 = Data(svg.utf8).base64EncodedString()
            webView.evaluateJavaScript("window.setSVG('\(b64)');", completionHandler: nil)
            applyCommentPins(parent.openCommentsJSON)
        }

        func applyCommentPins(_ json: String) {
            guard isLoaded, let webView else { return }
            let b64 = Data(json.utf8).base64EncodedString()
            webView.evaluateJavaScript("window.setCommentPinsB64 && window.setCommentPinsB64('\(b64)');", completionHandler: nil)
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

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "zoomChanged", let value = message.body as? Int {
                lastZoom = value
                parent.onZoomChangedFromViewport(value)
                return
            }

            if message.name == "contextMenuRequested", let payload = message.body as? [String: Any] {
                handleContextMenuRequest(payload: payload)
                return
            }

            if message.name == "openExternalURL", let rawURL = message.body as? String {
                _ = openExternalURLIfSafe(rawURL)
                return
            }

            if message.name == "commentPinClicked", let threadID = message.body as? String {
                parent.onCommentPinClicked?(threadID)
            }
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            if let url = navigationAction.request.url, openExternalURLIfSafe(url.absoluteString) {
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url {
                _ = openExternalURLIfSafe(url.absoluteString)
            }
            return nil
        }

        @discardableResult
        private func openExternalURLIfSafe(_ raw: String) -> Bool {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty,
                  let url = URL(string: trimmed),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "http" || scheme == "https" || scheme == "mailto" else {
                return false
            }
            NSWorkspace.shared.open(url)
            return true
        }

        private func handleContextMenuRequest(payload: [String: Any]) {
            guard let webView else { return }

            let hitDict = payload["hit"] as? [String: Any] ?? [:]
            let hit = DiagramHitContext(
                rawSourceLine: hitDict["rawSourceLine"] as? Int,
                qualifiedName: hitDict["qualifiedName"] as? String,
                clickedText: hitDict["clickedText"] as? String,
                groupTexts: hitDict["groupTexts"] as? [String] ?? [],
                elementClass: hitDict["elementClass"] as? String
            )

            let resolvedLocation = parent.resolveHit(hit)
            pendingMenuLocation = resolvedLocation

            let menu = StudioDiagramContextMenu(title: "Diagram Context Menu")
            menu.autoenablesItems = false

            if let location = resolvedLocation {
                let goToItem = NSMenuItem(
                    title: "Go to “\(location.displayLabel)” (Line \(location.line))",
                    action: #selector(handleGoToAction(_:)),
                    keyEquivalent: ""
                )
                goToItem.target = self
                goToItem.isEnabled = true
                menu.addItem(goToItem)

                if parent.onCommentOnElement != nil {
                    let commentItem = NSMenuItem(
                        title: "Comment on “\(location.displayLabel)”…",
                        action: #selector(handleCommentOnElementAction(_:)),
                        keyEquivalent: ""
                    )
                    commentItem.target = self
                    commentItem.isEnabled = true
                    menu.addItem(commentItem)
                }
            } else {
                let disabledItem = NSMenuItem(
                    title: "Go to Code (Right-click an item)",
                    action: nil,
                    keyEquivalent: ""
                )
                disabledItem.isEnabled = false
                menu.addItem(disabledItem)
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

        @objc private func handleGoToAction(_ sender: NSMenuItem) {
            guard let location = pendingMenuLocation else { return }
            pendingMenuLocation = nil
            parent.onNavigateToLocation(location)
        }

        @objc private func handleCommentOnElementAction(_ sender: NSMenuItem) {
            guard let location = pendingMenuLocation else { return }
            pendingMenuLocation = nil
            parent.onCommentOnElement?(location)
        }

        func applyHighlightedSourceLine(_ line: Int?) {
            guard let webView else { return }
            if let line, line > 0 {
                webView.evaluateJavaScript("window.highlightSourceLine && window.highlightSourceLine(\(line));", completionHandler: nil)
            } else {
                webView.evaluateJavaScript("window.highlightSourceLine && window.highlightSourceLine(null);", completionHandler: nil)
            }
        }

        @objc private func handleReloadAction(_ sender: Any?) {
            parent.onReloadRequested()
        }

        @objc private func handleZoomFitAction(_ sender: Any?) {
            parent.onZoomToFitRequested()
        }

        @objc private func handleResetZoomAction(_ sender: Any?) {
            parent.onResetZoomRequested()
        }

        @objc private func handleCopyJPEGAction(_ sender: Any?) {
            parent.onCopyJPEGRequested()
        }

        @objc private func handleExportJPEGAction(_ sender: Any?) {
            parent.onExportJPEGRequested()
        }
    }

    private static let viewportHTML: String = {
        let fm = FileManager.default
        var candidates: [URL] = []
        if let resourceURL = Bundle.main.resourceURL {
            candidates.append(resourceURL.appendingPathComponent("plantuml/viewport.html"))
        }
        candidates.append(contentsOf: [
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("shared/plantuml/viewport.html"),
            URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
                .appendingPathComponent("../shared/plantuml/viewport.html"),
            Bundle.main.bundleURL
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("shared/plantuml/viewport.html")
        ])
        for url in candidates {
            if let html = try? String(contentsOf: url, encoding: .utf8), !html.isEmpty {
                return html
            }
        }
        return fallbackViewportHTML
    }()

    private static let fallbackViewportHTML: String = """
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<style>
  html, body, #viewport {
    margin: 0;
    padding: 0;
    width: 100%;
    height: 100%;
    overflow: hidden;
    font-family: -apple-system, BlinkMacSystemFont, sans-serif;
    user-select: none;
    position: relative;
  }
  body.backdrop-light {
    background-color: #f4f6f9;
  }
  body.backdrop-grid {
    background-color: #f8fafc;
    background-image:
      linear-gradient(to right, rgba(15, 23, 42, 0.06) 1px, transparent 1px),
      linear-gradient(to bottom, rgba(15, 23, 42, 0.06) 1px, transparent 1px);
    background-size: 20px 20px;
  }
  body.backdrop-dark {
    background-color: #161922;
  }
  #viewport {
    cursor: grab;
    touch-action: none;
  }
  #viewport.panning {
    cursor: grabbing;
  }
  #canvas {
    position: absolute;
    left: 0;
    top: 0;
    transform-origin: 0 0;
    will-change: transform;
  }
  #svg-host {
    border-radius: 10px;
    box-shadow: 0 10px 30px rgba(0, 0, 0, 0.12);
    line-height: 0;
    background: transparent;
  }
  #svg-host svg {
    display: block;
    border-radius: 8px;
  }
  #svg-host a, #svg-host a * {
    cursor: pointer;
  }
  #viewport.panning #svg-host a, #viewport.panning #svg-host a * {
    cursor: grabbing;
  }
  #empty-state {
    color: #64748b;
    font-size: 13px;
    padding: 24px 32px;
    background: rgba(255, 255, 255, 0.85);
    border-radius: 8px;
    text-align: center;
    white-space: nowrap;
  }
  #hint {
    position: fixed;
    right: 12px;
    bottom: 10px;
    font-size: 11px;
    color: rgba(100, 116, 139, 0.78);
    background: rgba(255, 255, 255, 0.72);
    padding: 3px 8px;
    border-radius: 6px;
    pointer-events: none;
  }
  body.backdrop-dark #hint {
    color: rgba(203, 213, 225, 0.78);
    background: rgba(15, 23, 42, 0.65);
  }
  #topo-pin-layer {
    position: absolute;
    inset: 0;
    pointer-events: none;
    z-index: 20;
  }
  .topo-comment-pin {
    position: absolute;
    pointer-events: auto;
    display: inline-flex;
    align-items: center;
    gap: 3px;
    padding: 2px 7px;
    border-radius: 999px;
    border: 1.5px solid #ffffff;
    background: #d97706;
    color: #ffffff;
    font-family: -apple-system, BlinkMacSystemFont, sans-serif;
    font-size: 11px;
    font-weight: 700;
    line-height: 1.25;
    box-shadow: 0 3px 10px rgba(0,0,0,0.28);
    cursor: pointer;
    transform: translate(-50%, -100%);
    transition: transform 0.12s ease, background 0.12s ease;
  }
  .topo-comment-pin:hover {
    background: #b45309;
    transform: translate(-50%, -100%) scale(1.1);
  }
  .topo-doc-pin-banner {
    position: fixed;
    left: 12px;
    top: 12px;
    z-index: 30;
    display: none;
    align-items: center;
    gap: 5px;
    padding: 4px 10px;
    border-radius: 999px;
    border: 1px solid rgba(255,255,255,0.4);
    background: rgba(217, 119, 6, 0.94);
    color: #ffffff;
    font-family: -apple-system, BlinkMacSystemFont, sans-serif;
    font-size: 11px;
    font-weight: 700;
    box-shadow: 0 4px 14px rgba(0,0,0,0.25);
    cursor: pointer;
  }
</style>
</head>
<body class="backdrop-grid">
  <div id="viewport">
    <div id="canvas">
      <div id="svg-host"><div id="empty-state">Rendering diagram preview…</div></div>
      <div id="topo-pin-layer"></div>
    </div>
    <button id="topo-doc-pin-banner" type="button"></button>
    <div id="hint">Right-click item for Go to Code • Drag or scroll to pan • ⌘+Scroll to zoom</div>
  </div>
<script>
  const viewport = document.getElementById('viewport');
  const canvas = document.getElementById('canvas');
  const host = document.getElementById('svg-host');

  let naturalWidth = 0;
  let naturalHeight = 0;
  let scale = 1.0;
  let panX = 32;
  let panY = 32;
  let hasInitialFit = false;
  let userModifiedView = false;

  function decodeBase64UTF8(b64) {
    const bin = atob(b64);
    const bytes = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) {
      bytes[i] = bin.charCodeAt(i);
    }
    return new TextDecoder('utf-8').decode(bytes);
  }

  function applyTransform() {
    canvas.style.transform = `translate3d(${panX}px, ${panY}px, 0) scale(${scale})`;
  }

  function notifyZoom() {
    const pct = Math.max(15, Math.min(500, Math.round(scale * 100)));
    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.zoomChanged) {
      window.webkit.messageHandlers.zoomChanged.postMessage(pct);
    }
  }

  function fitAndCenter(notify) {
    const vw = viewport.clientWidth;
    const vh = viewport.clientHeight;
    if (!naturalWidth || !naturalHeight || vw < 40 || vh < 40) return;

    const availW = Math.max(80, vw - 64);
    const availH = Math.max(80, vh - 64);
    scale = Math.max(0.15, Math.min(1.5, Math.min(availW / naturalWidth, availH / naturalHeight)));
    panX = Math.round((vw - naturalWidth * scale) / 2);
    panY = Math.round((vh - naturalHeight * scale) / 2);
    hasInitialFit = true;
    applyTransform();
    if (notify) notifyZoom();
  }

  window.setSVG = function(b64) {
    if (!b64) {
      naturalWidth = 0;
      naturalHeight = 0;
      host.innerHTML = '<div id="empty-state">Start typing PlantUML code to preview…</div>';
      panX = 32;
      panY = 32;
      scale = 1.0;
      applyTransform();
      return;
    }

    const svgText = decodeBase64UTF8(b64);
    host.innerHTML = svgText;
    const svg = host.querySelector('svg');
    if (!svg) return;

    let w = parseFloat(svg.getAttribute('width'));
    let h = parseFloat(svg.getAttribute('height'));
    if ((isNaN(w) || isNaN(h) || w <= 0 || h <= 0) && svg.viewBox && svg.viewBox.baseVal) {
      w = svg.viewBox.baseVal.width;
      h = svg.viewBox.baseVal.height;
    }
    if (w > 0 && h > 0) {
      naturalWidth = w;
      naturalHeight = h;
      svg.style.width = naturalWidth + 'px';
      svg.style.height = naturalHeight + 'px';
    }

    if (!hasInitialFit || !userModifiedView) {
      fitAndCenter(true);
    } else {
      applyTransform();
    }
  };

  window.setZoom = function(percent) {
    const nextScale = Math.max(0.15, Math.min(5.0, percent / 100.0));
    if (Math.abs(nextScale - scale) < 0.001) return;
    const vw = viewport.clientWidth || 600;
    const vh = viewport.clientHeight || 600;
    const cx = vw / 2;
    const cy = vh / 2;
    const ratio = nextScale / scale;
    panX = cx - (cx - panX) * ratio;
    panY = cy - (cy - panY) * ratio;
    scale = nextScale;
    userModifiedView = true;
    applyTransform();
  };

  window.setBackdrop = function(mode) {
    document.body.className = 'backdrop-' + mode;
  };

  window.zoomToFit = function() {
    userModifiedView = false;
    fitAndCenter(true);
  };

  // SVG Hit-Testing for Right-Click "Go to Code"
  function cleanText(raw) {
    return (raw || '').replace(/\\s+/g, ' ').trim();
  }

  function findClosestCandidateAtPoint(svg, clientX, clientY) {
    const svgRect = svg.getBoundingClientRect();
    if (!svgRect || svgRect.width < 1 || svgRect.height < 1) return null;
    const vb = (svg.viewBox && svg.viewBox.baseVal && svg.viewBox.baseVal.width > 0)
      ? svg.viewBox.baseVal
      : { x: 0, y: 0, width: naturalWidth || svgRect.width, height: naturalHeight || svgRect.height };

    const svgX = vb.x + ((clientX - svgRect.left) / svgRect.width) * vb.width;
    const svgY = vb.y + ((clientY - svgRect.top) / svgRect.height) * vb.height;
    const totalArea = Math.max(1, vb.width * vb.height);

    let bestEl = null;
    let bestArea = Infinity;
    const candidates = svg.querySelectorAll('text, g[data-source-line], g[codeLine], g.message, g.link, g.entity, g.participant, g.cluster, g.note');
    for (const el of candidates) {
      if (typeof el.getBBox !== 'function') continue;
      let box;
      try { box = el.getBBox(); } catch (_) { continue; }
      if (!box || box.width <= 0 || box.height <= 0) continue;
      const area = box.width * box.height;
      if (area > totalArea * 0.78) continue;

      const pad = 6;
      if (svgX >= box.x - pad && svgX <= box.x + box.width + pad &&
          svgY >= box.y - pad && svgY <= box.y + box.height + pad) {
        // Prefer direct <text> over outer container at identical spot, otherwise smallest bounding box
        const weightedArea = (el.tagName && el.tagName.toLowerCase() === 'text') ? area * 0.5 : area;
        if (weightedArea < bestArea) {
          bestArea = weightedArea;
          bestEl = el;
        }
      }
    }
    return bestEl;
  }

  function collectSpatialTextsInShape(svg, shapeEl) {
    if (!shapeEl || typeof shapeEl.getBBox !== 'function') return [];
    let box;
    try { box = shapeEl.getBBox(); } catch (_) { return []; }
    if (!box || box.width <= 0 || box.height <= 0) return [];
    const svgW = naturalWidth || 1000;
    const svgH = naturalHeight || 1000;
    if (box.width * box.height > svgW * svgH * 0.75) return [];

    const results = [];
    const textEls = svg.querySelectorAll('text');
    for (const t of textEls) {
      let tb;
      try { tb = t.getBBox(); } catch (_) { continue; }
      const cx = tb.x + tb.width / 2;
      const cy = tb.y + tb.height / 2;
      if (cx >= box.x - 2 && cx <= box.x + box.width + 2 &&
          cy >= box.y - 2 && cy <= box.y + box.height + 2) {
        const txt = cleanText(t.textContent);
        if (txt && !results.includes(txt)) results.push(txt);
      }
    }
    return results;
  }

  window.inspectDiagramElementAt = function(target, clientX, clientY) {
    const svg = host.querySelector('svg');
    if (!svg) return {};

    let node = target instanceof Element ? target : null;
    if (!node || node === viewport || node === canvas || node === host || node === svg || !svg.contains(node)) {
      const near = findClosestCandidateAtPoint(svg, clientX, clientY);
      if (near) {
        node = near;
      } else {
        return {};
      }
    }

    const textEl = node.closest ? node.closest('text') : null;
    const clickedText = textEl ? cleanText(textEl.textContent) : null;

    const semanticSelector = '[data-source-line], [codeLine], g.entity, g.participant, g.participant-lifeline, g.message, g.link, g.cluster, g.note, g.title, g.start_entity, g.end_entity';
    const matchedGroup = node.closest ? node.closest(semanticSelector) : null;

    let rawSourceLine = null;
    let qualifiedName = null;
    let elementClass = null;

    if (matchedGroup) {
      const lineStr = matchedGroup.getAttribute('data-source-line') || matchedGroup.getAttribute('codeLine');
      if (lineStr !== null && lineStr !== undefined && lineStr !== '') {
        const parsed = parseInt(lineStr, 10);
        if (!Number.isNaN(parsed)) rawSourceLine = parsed;
      }
      qualifiedName = matchedGroup.getAttribute('data-qualified-name') || null;
      elementClass = matchedGroup.getAttribute('class') || null;
    }

    const groupTexts = [];
    if (matchedGroup && matchedGroup.querySelectorAll) {
      const texts = matchedGroup.querySelectorAll('text');
      for (const t of texts) {
        const txt = cleanText(t.textContent);
        if (txt && !groupTexts.includes(txt)) groupTexts.push(txt);
      }
    } else if (node !== svg) {
      const spatial = collectSpatialTextsInShape(svg, node);
      for (const s of spatial) groupTexts.push(s);
    }

    const out = { groupTexts };
    if (rawSourceLine !== null) out.rawSourceLine = rawSourceLine;
    if (qualifiedName) out.qualifiedName = qualifiedName;
    if (clickedText) out.clickedText = clickedText;
    if (elementClass) out.elementClass = elementClass;
    return out;
  };

  window.inspectSelectorForTest = function(selector) {
    const el = document.querySelector(selector);
    if (!el) return JSON.stringify({});
    const rect = el.getBoundingClientRect();
    const res = window.inspectDiagramElementAt(el, rect.left + rect.width / 2, rect.top + rect.height / 2);
    return JSON.stringify(res);
  };

  window.addEventListener('contextmenu', (e) => {
    e.preventDefault();
    e.stopPropagation();
    const hit = window.inspectDiagramElementAt(e.target, e.clientX, e.clientY);
    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.contextMenuRequested) {
      window.webkit.messageHandlers.contextMenuRequested.postMessage({
        hit,
        clientX: e.clientX,
        clientY: e.clientY
      });
    }
  });

  // Drag-to-pan via Pointer Events (left mouse button without Control-click),
  // with click pass-through for SVG hyperlinks (<a href> / <a xlink:href>)
  function findAnchor(target) {
    return (target instanceof Element && target.closest) ? target.closest('a') : null;
  }

  function getAnchorHref(anchor) {
    if (!anchor) return null;
    const raw = anchor.getAttribute('href')
      || anchor.getAttributeNS('http://www.w3.org/1999/xlink', 'href')
      || anchor.getAttribute('xlink:href');
    if (typeof raw !== 'string') return null;
    const trimmed = raw.trim();
    return trimmed.length > 0 ? trimmed : null;
  }

  let isPointerDown = false;
  let isPanning = false;
  let didDrag = false;
  let downX = 0;
  let downY = 0;
  let lastX = 0;
  let lastY = 0;
  let pressedAnchor = null;

  host.addEventListener('click', (e) => {
    if (findAnchor(e.target)) {
      e.preventDefault();
      e.stopPropagation();
    }
  });

  viewport.addEventListener('pointerdown', (e) => {
    if (e.button !== 0 || e.ctrlKey) return;
    isPointerDown = true;
    isPanning = false;
    didDrag = false;
    downX = e.clientX;
    downY = e.clientY;
    lastX = e.clientX;
    lastY = e.clientY;
    pressedAnchor = findAnchor(e.target);
  });

  viewport.addEventListener('pointermove', (e) => {
    if (!isPointerDown) return;
    if (!didDrag) {
      if (Math.hypot(e.clientX - downX, e.clientY - downY) < 4) return;
      didDrag = true;
      isPanning = true;
      viewport.classList.add('panning');
      try { viewport.setPointerCapture(e.pointerId); } catch (_) {}
    }
    const dx = e.clientX - lastX;
    const dy = e.clientY - lastY;
    lastX = e.clientX;
    lastY = e.clientY;
    panX += dx;
    panY += dy;
    userModifiedView = true;
    applyTransform();
  });

  function stopPan(e) {
    if (!isPointerDown) return;
    const wasDrag = didDrag;
    const anchor = pressedAnchor;
    isPointerDown = false;
    isPanning = false;
    didDrag = false;
    pressedAnchor = null;
    viewport.classList.remove('panning');
    if (wasDrag) {
      try { viewport.releasePointerCapture(e.pointerId); } catch (_) {}
    } else if (e.type === 'pointerup' && anchor) {
      const href = getAnchorHref(anchor);
      if (href && window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.openExternalURL) {
        window.webkit.messageHandlers.openExternalURL.postMessage(href);
      }
    }
  }
  viewport.addEventListener('pointerup', stopPan);
  viewport.addEventListener('pointercancel', stopPan);

  // Double-click resets to fit (ignore double-clicks on hyperlinks)
  viewport.addEventListener('dblclick', (e) => {
    if (findAnchor(e.target)) return;
    userModifiedView = false;
    fitAndCenter(true);
  });

  // Trackpad two-finger scroll pans; pinch or Cmd+wheel zooms around cursor
  viewport.addEventListener('wheel', (e) => {
    e.preventDefault();
    if (e.ctrlKey || e.metaKey) {
      const rect = viewport.getBoundingClientRect();
      const cx = e.clientX - rect.left;
      const cy = e.clientY - rect.top;
      const factor = Math.exp(-e.deltaY * 0.008);
      const nextScale = Math.max(0.15, Math.min(5.0, scale * factor));
      const ratio = nextScale / scale;
      panX = cx - (cx - panX) * ratio;
      panY = cy - (cy - panY) * ratio;
      scale = nextScale;
      userModifiedView = true;
      applyTransform();
      notifyZoom();
    } else {
      panX -= e.deltaX;
      panY -= e.deltaY;
      userModifiedView = true;
      applyTransform();
    }
  }, { passive: false });

  // Step scrubbing source-line highlight
  window.highlightSourceLine = function (oneBasedLine) {
    const prev = canvas.querySelectorAll('.topo-step-highlight');
    prev.forEach((el) => el.classList.remove('topo-step-highlight'));
    if (!oneBasedLine || oneBasedLine < 1) return;
    const zeroBased = String(oneBasedLine - 1);
    const candidates = canvas.querySelectorAll('[data-source-line="' + zeroBased + '"], [data-source-line="' + oneBasedLine + '"], [codeLine="' + zeroBased + '"], [codeLine="' + oneBasedLine + '"]');
    if (!candidates.length) return;
    candidates.forEach((el) => {
      el.classList.add('topo-step-highlight');
      el.style.outline = '2px solid #2563eb';
      el.style.outlineOffset = '3px';
      el.style.borderRadius = '4px';
    });
    const first = candidates[0];
    if (first && typeof first.scrollIntoView === 'function') {
      try { first.scrollIntoView({ behavior: 'smooth', block: 'center', inline: 'center' }); } catch (_) {}
    }
  };

  // Visual comment pin overlays mapped to SVG elements / lines
  let lastCommentPins = [];

  window.setCommentPinsB64 = function(b64) {
    try {
      const jsonStr = b64 ? decodeBase64UTF8(b64) : '[]';
      const parsed = JSON.parse(jsonStr);
      lastCommentPins = Array.isArray(parsed) ? parsed : [];
    } catch (_) {
      lastCommentPins = [];
    }
    renderCommentPins();
  };

  function renderCommentPins() {
    const layer = document.getElementById('topo-pin-layer');
    const banner = document.getElementById('topo-doc-pin-banner');
    if (!layer || !banner) return;
    layer.innerHTML = '';
    banner.style.display = 'none';

    const openPins = lastCommentPins.filter(function(t) { return t && t.status === 'open'; });
    if (openPins.length === 0) return;

    const svg = host.querySelector('svg');
    const canvasRect = canvas.getBoundingClientRect();
    const unplaced = [];
    const grouped = new Map();

    openPins.forEach(function(thread) {
      if (!svg || thread.kind === 'file') {
        unplaced.push(thread);
        return;
      }
      const anchor = String(thread.targetAnchor || '');
      let targetEl = null;

      const lineMatch = anchor.match(/\\(Line\\s+(\\d+)\\)/i);
      if (lineMatch) {
        const oneBased = Number(lineMatch[1]);
        const zeroBased = String(oneBased - 1);
        targetEl = svg.querySelector(
          '[data-source-line="' + zeroBased + '"], [data-source-line="' + oneBased + '"], [codeLine="' + zeroBased + '"], [codeLine="' + oneBased + '"]'
        );
      }

      if (!targetEl && anchor) {
        const cleanNeedle = anchor.replace(/\\s*\\(Line\\s+\\d+\\)\\s*$/i, '').trim().toLowerCase();
        if (cleanNeedle.length >= 2) {
          const texts = Array.from(svg.querySelectorAll('text'));
          for (let i = 0; i < texts.length; i++) {
            const val = (texts[i].textContent || '').trim().toLowerCase();
            if (val && (val === cleanNeedle || val.includes(cleanNeedle) || cleanNeedle.includes(val))) {
              targetEl = texts[i];
              break;
            }
          }
        }
      }

      if (!targetEl) {
        unplaced.push(thread);
        return;
      }

      if (!grouped.has(targetEl)) {
        grouped.set(targetEl, []);
      }
      grouped.get(targetEl).push(thread);
    });

    if (svg && canvasRect.width > 0 && canvasRect.height > 0 && scale > 0) {
      grouped.forEach(function(threads, el) {
        const rect = el.getBoundingClientRect();
        if (rect.width === 0 && rect.height === 0) {
          threads.forEach(function(t) { unplaced.push(t); });
          return;
        }
        const x = (rect.right - canvasRect.left) / scale;
        const y = (rect.top - canvasRect.top) / scale;
        const pin = document.createElement('button');
        pin.type = 'button';
        pin.className = 'topo-comment-pin';
        pin.style.left = Math.max(10, x) + 'px';
        pin.style.top = Math.max(10, y) + 'px';
        pin.textContent = threads.length > 1 ? ('💬 ' + threads.length) : '💬';
        pin.title = threads.map(function(t) {
          const first = (t.messages && t.messages[0] && t.messages[0].body) ? t.messages[0].body : '';
          return (t.targetAnchor || 'Comment') + ': ' + first;
        }).join('\\n');
        pin.addEventListener('click', function(ev) {
          ev.stopPropagation();
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.commentPinClicked) {
            window.webkit.messageHandlers.commentPinClicked.postMessage(threads[0].id || '');
          }
        });
        layer.appendChild(pin);
      });
    }

    if (unplaced.length > 0) {
      banner.textContent = '💬 ' + unplaced.length + ' open comment' + (unplaced.length === 1 ? '' : 's');
      banner.title = 'Click to open Comments in Branch Chat';
      banner.style.display = 'inline-flex';
      banner.onclick = function() {
        if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.commentPinClicked) {
          window.webkit.messageHandlers.commentPinClicked.postMessage(unplaced[0].id || '');
        }
      };
    }
  }

  // Re-center / initial fit when pane toggles or window resizes
  if (typeof ResizeObserver !== 'undefined') {
    const ro = new ResizeObserver(() => {
      if (naturalWidth > 0 && (!hasInitialFit || !userModifiedView)) {
        fitAndCenter(true);
      }
    });
    ro.observe(viewport);
  }
</script>
</body>
</html>
"""
}
