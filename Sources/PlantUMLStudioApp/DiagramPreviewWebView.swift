import AppKit
import SwiftUI
import WebKit

struct DiagramPreviewWebView: NSViewRepresentable {
    var svgString: String
    var zoomPercent: Int
    var backdrop: CanvasBackdrop
    var zoomFitNonce: UUID
    var onZoomChangedFromViewport: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        let userContentController = WKUserContentController()
        let proxy = WeakScriptMessageProxy(target: context.coordinator)
        userContentController.add(proxy, name: "zoomChanged")
        config.userContentController = userContentController

        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 640, height: 640), configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.setValue(false, forKey: "drawsBackground")
        webView.loadHTMLString(Self.viewportHTML, baseURL: nil)

        context.coordinator.webView = webView
        context.coordinator.pendingSVG = svgString
        context.coordinator.pendingZoom = zoomPercent
        context.coordinator.pendingBackdrop = backdrop
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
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
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: "zoomChanged")
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: DiagramPreviewWebView
        weak var webView: WKWebView?
        var isLoaded = false

        var lastSVG: String = ""
        var lastZoom: Int = 100
        var lastBackdrop: CanvasBackdrop = .light
        var lastZoomFitNonce: UUID?

        var pendingSVG: String = ""
        var pendingZoom: Int = 100
        var pendingBackdrop: CanvasBackdrop = .light

        init(parent: DiagramPreviewWebView) {
            self.parent = parent
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            applyBackdrop(pendingBackdrop)
            if !pendingSVG.isEmpty {
                applySVG(pendingSVG)
            }
        }

        func applySVG(_ svg: String) {
            lastSVG = svg
            pendingSVG = svg
            guard isLoaded, let webView else { return }
            let b64 = Data(svg.utf8).base64EncodedString()
            webView.evaluateJavaScript("window.setSVG('\(b64)');", completionHandler: nil)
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
            }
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

    private static let viewportHTML: String = """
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
</style>
</head>
<body class="backdrop-light">
  <div id="viewport">
    <div id="canvas">
      <div id="svg-host"><div id="empty-state">Rendering diagram preview…</div></div>
    </div>
    <div id="hint">Drag or scroll to pan • Pinch / ⌘+Scroll to zoom • Double-click to fit</div>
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

  // Drag-to-pan via Pointer Events
  let isPanning = false;
  let lastX = 0;
  let lastY = 0;

  viewport.addEventListener('pointerdown', (e) => {
    if (e.button !== 0) return;
    isPanning = true;
    lastX = e.clientX;
    lastY = e.clientY;
    viewport.classList.add('panning');
    viewport.setPointerCapture(e.pointerId);
  });

  viewport.addEventListener('pointermove', (e) => {
    if (!isPanning) return;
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
    if (!isPanning) return;
    isPanning = false;
    viewport.classList.remove('panning');
    try { viewport.releasePointerCapture(e.pointerId); } catch (_) {}
  }
  viewport.addEventListener('pointerup', stopPan);
  viewport.addEventListener('pointercancel', stopPan);

  // Double-click resets to fit
  viewport.addEventListener('dblclick', () => {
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
