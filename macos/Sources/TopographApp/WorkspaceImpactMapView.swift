import AppKit
import SwiftUI
import TopographCore
import WebKit

private enum ImpactResourceLocator {
    static func impactHTMLURL() -> URL? {
        let fm = FileManager.default
        if let res = Bundle.main.resourceURL {
            let bundled = res.appendingPathComponent("impact/impact.html")
            if fm.fileExists(atPath: bundled.path) { return bundled }
        }
        let candidates = [
            URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("shared/impact/impact.html"),
            URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("../shared/impact/impact.html"),
            Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Resources/impact/impact.html"),
            Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("shared/impact/impact.html")
        ]
        return candidates.first { fm.fileExists(atPath: $0.path) }
    }
}

private struct ImpactGraphWebView: NSViewRepresentable {
    let graphJSON: String
    let isDark: Bool
    let onOpenRelativePath: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> WKWebView {
        let config = TopographWebKit.makeConfiguration()
        let ucc = WKUserContentController()
        ucc.add(WeakScriptMessageProxy(target: context.coordinator), name: "openNode")
        config.userContentController = ucc
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 920, height: 600), configuration: config)
        webView.navigationDelegate = context.coordinator
        context.coordinator.webView = webView
        if let url = ImpactResourceLocator.impactHTMLURL(),
           let html = try? String(contentsOf: url, encoding: .utf8) {
            webView.loadHTMLString(html, baseURL: url.deletingLastPathComponent())
        }
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.isLoaded {
            context.coordinator.pushGraph()
        }
    }

    static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        nsView.configuration.userContentController.removeScriptMessageHandler(forName: "openNode")
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: ImpactGraphWebView
        weak var webView: WKWebView?
        var isLoaded = false

        init(parent: ImpactGraphWebView) { self.parent = parent }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoaded = true
            pushGraph()
        }

        func pushGraph() {
            guard let webView else { return }
            guard let encodedData = try? JSONSerialization.data(withJSONObject: [parent.graphJSON]),
                  let encodedArr = String(data: encodedData, encoding: .utf8) else { return }
            let js = "if (window.setImpactGraph) { window.setImpactGraph(\(encodedArr)[0], \(parent.isDark ? "true" : "false")); }"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            if message.name == "openNode",
               let body = message.body as? [String: Any],
               let rel = body["relativePath"] as? String {
                parent.onOpenRelativePath(rel)
            }
        }
    }
}

struct WorkspaceImpactMapView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "point.3.filled.connected.trianglepath.dotted")
                    .foregroundStyle(theme.accent)
                Text("Workspace Impact Map")
                    .font(.headline)
                Spacer()
                Button("Refresh") {
                    viewModel.refreshImpactMap()
                }
                .controlSize(.small)
                Button("Done") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(theme.toolbarBackground)

            Divider()

            ImpactGraphWebView(
                graphJSON: viewModel.impactGraphJSON,
                isDark: theme.isDark
            ) { relPath in
                if let ws = viewModel.workspaceFolderURL {
                    let target = ws.appendingPathComponent(relPath).standardizedFileURL
                    if FileManager.default.fileExists(atPath: target.path) {
                        dismiss()
                        viewModel.openFile(at: target, historyBehavior: .preserve, asPreview: false)
                    }
                }
            }
        }
        .frame(width: 980, height: 640)
    }
}
