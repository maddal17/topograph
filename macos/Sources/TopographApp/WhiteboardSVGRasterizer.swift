import AppKit
import Foundation
import WebKit

/// Lazily hosts a single offscreen WKWebView loaded with `topograph-drawio://local/whiteboard.html`
/// to rasterize Draw.io / Whiteboard XML into crisp SVG strings for Compare Mode.
@MainActor
final class WhiteboardSVGRasterizer: NSObject, WKNavigationDelegate {
    private var webView: WKWebView?
    private var isLoaded = false
    private var loadWaiters: [CheckedContinuation<Void, Error>] = []
    private var revisionCounter: UInt64 = 0

    func renderSVG(xml: String) async throws -> String {
        let trimmed = xml.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"16\" height=\"16\" viewBox=\"0 0 16 16\"></svg>"
        }

        try await ensureLoaded()
        guard let webView else {
            throw NSError(domain: "WhiteboardSVGRasterizer", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "Offscreen whiteboard renderer could not be initialized."
            ])
        }

        revisionCounter &+= 1
        let rev = revisionCounter
        _ = try await webView.callAsyncJavaScript(
            "return await window.importWhiteboardXML(xml, docId, revision);",
            arguments: ["xml": trimmed, "docId": "compare-\(rev)", "revision": Int(rev % 100_000)],
            in: nil,
            contentWorld: .page
        )

        let raw = try await webView.callAsyncJavaScript(
            "return await window.exportWhiteboardSVG();",
            arguments: [:],
            in: nil,
            contentWorld: .page
        )
        guard let jsonString = raw as? String,
              let data = jsonString.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let svg = dict["svg"] as? String,
              !svg.isEmpty else {
            throw NSError(domain: "WhiteboardSVGRasterizer", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "Whiteboard renderer returned empty SVG output."
            ])
        }
        return svg
    }

    func tearDown() {
        let waiters = loadWaiters
        loadWaiters.removeAll()
        for cont in waiters {
            cont.resume(throwing: CancellationError())
        }
        webView?.navigationDelegate = nil
        webView = nil
        isLoaded = false
    }

    private func ensureLoaded() async throws {
        if isLoaded, webView != nil { return }
        if webView == nil {
            let config = TopographWebKit.makeConfiguration()
            config.setURLSchemeHandler(WhiteboardAssetSchemeHandler(), forURLScheme: "topograph-drawio")
            let wv = WKWebView(frame: NSRect(x: 0, y: 0, width: 1200, height: 800), configuration: config)
            wv.navigationDelegate = self
            wv.setValue(false, forKey: "drawsBackground")
            self.webView = wv
            if let url = URL(string: "topograph-drawio://local/whiteboard.html") {
                wv.load(URLRequest(url: url))
            }
        }
        if isLoaded { return }
        try await withCheckedThrowingContinuation { cont in
            loadWaiters.append(cont)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoaded = true
        let waiters = loadWaiters
        loadWaiters.removeAll()
        for cont in waiters {
            cont.resume()
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        let waiters = loadWaiters
        loadWaiters.removeAll()
        for cont in waiters {
            cont.resume(throwing: error)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let waiters = loadWaiters
        loadWaiters.removeAll()
        for cont in waiters {
            cont.resume(throwing: error)
        }
    }
}
