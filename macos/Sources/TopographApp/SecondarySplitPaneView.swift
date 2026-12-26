import SwiftUI
import TopographCore

struct SecondarySplitPaneView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var zoomPercent: Int = 100
    @State private var fitNonce: UUID = UUID()
    @State private var reloadNonce: UUID = UUID()

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Rectangle().fill(theme.hairline).frame(height: 1)
            previewBody
        }
        .background(theme.windowBackground)
    }

    private var headerBar: some View {
        HStack(spacing: 6) {
            Image(systemName: iconName(for: viewModel.secondarySplitMode))
                .font(.system(size: 11))
                .foregroundStyle(theme.accent)

            Text(viewModel.secondarySplitFileURL?.lastPathComponent ?? "Split View")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
                .truncationMode(.middle)

            Text("SPLIT")
                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                .padding(.horizontal, 4.5)
                .padding(.vertical, 1)
                .background(theme.accent.opacity(0.14))
                .foregroundStyle(theme.accent)
                .clipShape(Capsule())

            Spacer(minLength: 4)

            Button {
                viewModel.swapPrimaryAndSecondarySplit()
            } label: {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.secondaryText)
            }
            .buttonStyle(.plain)
            .help("Swap with Primary Editor")

            if let url = viewModel.secondarySplitFileURL {
                Button {
                    viewModel.openFileInNewWindow(url)
                } label: {
                    Image(systemName: "macwindow.badge.plus")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.secondaryText)
                }
                .buttonStyle(.plain)
                .help("Open in New Window")
            }

            Button {
                viewModel.closeSecondarySplit()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(theme.secondaryText)
            }
            .buttonStyle(.plain)
            .help("Close Split View")
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(theme.toolbarBackground)
    }

    @ViewBuilder
    private var previewBody: some View {
        switch viewModel.secondarySplitMode {
        case .plantUML:
            DiagramPreviewWebView(
                svgString: viewModel.secondarySplitSVG,
                zoomPercent: zoomPercent,
                backdrop: viewModel.canvasBackdrop,
                zoomFitNonce: fitNonce,
                reloadNonce: reloadNonce,
                resolveHit: { _ in nil },
                onNavigateToLocation: { _ in },
                onReloadRequested: {
                    if let url = viewModel.secondarySplitFileURL {
                        viewModel.openInSecondarySplit(url)
                    }
                },
                onZoomToFitRequested: { fitNonce = UUID() },
                onResetZoomRequested: { zoomPercent = 100 },
                onCopyJPEGRequested: {},
                onExportJPEGRequested: {},
                onZoomChangedFromViewport: { zoomPercent = $0 }
            )
        case .markdown:
            MarkdownPreviewWebView(
                markdownSource: viewModel.secondarySplitSource,
                contentRevision: viewModel.secondarySplitRevision,
                embeddedDiagramsJSON: viewModel.secondarySplitMarkdownEmbedsJSON,
                embeddedDiagramsRevision: viewModel.secondarySplitMarkdownEmbedsRevision,
                documentIdentity: "split:\(viewModel.secondarySplitFileURL?.path ?? "")",
                documentURL: viewModel.secondarySplitFileURL,
                workspaceRootURL: viewModel.workspaceFolderURL,
                zoomPercent: zoomPercent,
                backdrop: viewModel.canvasBackdrop,
                reloadNonce: reloadNonce,
                onRendered: { _, _ in },
                onOpenLinkedFile: { url in
                    viewModel.openInSecondarySplit(url)
                },
                onOpenMediaLightbox: { item in
                    viewModel.openInlineMediaLightbox(item)
                },
                onOpenMediaGallery: { item, gallery, index in
                    viewModel.openInlineMediaLightbox(item, gallery: gallery, startIndex: index)
                },
                onZoomChangedFromViewport: { zoomPercent = $0 },
                onReloadRequested: { reloadNonce = UUID() },
                onResetZoomRequested: { zoomPercent = 100 }
            )
        case .mermaid:
            MermaidPreviewWebView(
                source: viewModel.secondarySplitSource,
                revision: viewModel.secondarySplitRevision,
                backdrop: viewModel.canvasBackdrop,
                zoomPercent: zoomPercent,
                fitNonce: fitNonce,
                resetNonce: reloadNonce,
                onRendered: { _, _, _, _, _, _ in },
                onZoomChanged: { zoomPercent = $0 }
            )
        case .swagger:
            SwaggerPreviewWebView(
                specSource: viewModel.secondarySplitSource,
                specRevision: viewModel.secondarySplitRevision,
                documentIdentity: "split:\(viewModel.secondarySplitFileURL?.path ?? "")",
                zoomPercent: zoomPercent,
                backdrop: viewModel.canvasBackdrop,
                reloadNonce: reloadNonce,
                onRendered: { _, _, _ in },
                onError: { _ in },
                onZoomChangedFromViewport: { zoomPercent = $0 },
                onReloadRequested: { reloadNonce = UUID() },
                onResetZoomRequested: { zoomPercent = 100 }
            )
        default:
            ScrollView([.vertical, .horizontal]) {
                Text(viewModel.secondarySplitSource)
                    .font(.system(size: 11.5, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
            }
            .background(theme.cardBackground)
        }
    }

    private func iconName(for mode: DiagramDocumentMode) -> String {
        switch mode {
        case .plantUML: return "point.3.connected.trianglepath.dotted"
        case .bpmn: return "rectangle.connected.to.line.below"
        case .mermaid: return "waveform.path.ecg"
        case .likeC4: return "cube.transparent"
        case .whiteboard: return "square.on.circle"
        case .sqlDDL: return "cylinder.split.1x2"
        case .markdown: return "doc.richtext"
        case .swagger: return "curlybraces.square"
        case .jsonData: return "curlybraces"
        }
    }
}
