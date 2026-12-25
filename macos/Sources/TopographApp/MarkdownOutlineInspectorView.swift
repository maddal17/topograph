import SwiftUI
import TopographCore

struct MarkdownOutlineInspectorView: View {
    @ObservedObject var viewModel: StudioViewModel
    @ObservedObject var telemetry: EditorTelemetryStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedHeadingLine: Int? = nil

    init(viewModel: StudioViewModel) {
        self.viewModel = viewModel
        self.telemetry = viewModel.editorTelemetry
    }

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private var outline: MarkdownDocumentOutline {
        MarkdownOutlineParser.parse(viewModel.sourceCode)
    }

    private var diagramBlocks: [MarkdownPlantUMLBlock] {
        MarkdownPlantUMLSupport.extractBlocks(from: viewModel.sourceCode)
    }

    private var activeHeadingLine: Int? {
        if viewModel.isTextVisible {
            return outline.headings.last(where: { $0.line <= telemetry.cursorLine })?.line
        }
        return selectedHeadingLine
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Label(theme.isBlueprint ? "OUTLINE // MD" : "Outline", systemImage: "list.bullet.indent")
                    .font(theme.isBlueprint ? .system(size: 12, weight: .bold, design: .monospaced) : .headline)
                    .foregroundStyle(theme.primaryText)
                Spacer()
                Button {
                    viewModel.applyMarkdownFormat(.plantUMLBlock)
                } label: {
                    Image(systemName: "plus.square.on.square")
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.accent)
                .help("Insert live embedded PlantUML block")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(theme.toolbarBackground)

            Rectangle().fill(theme.hairline).frame(height: 1)

            // Stats Strip
            HStack(spacing: 8) {
                statChip(label: "WORDS", value: "\(outline.wordCount)")
                statChip(label: "READ", value: outline.readingMinutes == 0 ? "—" : "\(outline.readingMinutes)m")
                statChip(label: "DIAGS", value: "\(diagramBlocks.count)")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(theme.cardHeaderBackground)

            Rectangle().fill(theme.hairline).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Headings Outline
                    VStack(alignment: .leading, spacing: 4) {
                        Text("HEADINGS")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .tracking(0.6)
                            .foregroundStyle(theme.tertiaryText)
                            .padding(.horizontal, 4)

                        if outline.headings.isEmpty {
                            Text("No headings found (add `# Title`).")
                                .font(.caption)
                                .foregroundStyle(theme.secondaryText)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 6)
                        } else {
                            ForEach(Array(outline.headings.enumerated()), id: \.element.id) { idx, heading in
                                let isActive = activeHeadingLine == heading.line
                                HStack(spacing: 6) {
                                    Button {
                                        jumpToHeading(index: idx, heading: heading)
                                    } label: {
                                        HStack(spacing: 6) {
                                            Text("H\(heading.level)")
                                                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                                                .foregroundStyle(isActive ? theme.accent : theme.tertiaryText)
                                                .frame(width: 18, alignment: .leading)
                                            Text(heading.title)
                                                .font(.system(size: heading.level == 1 ? 12 : 11.5, weight: isActive || heading.level == 1 ? .semibold : .regular))
                                                .foregroundStyle(isActive ? theme.accent : theme.primaryText)
                                                .lineLimit(2)
                                                .multilineTextAlignment(.leading)
                                            Spacer(minLength: 4)
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .help("Jump to section in preview")

                                    Button {
                                        jumpToCodeLine(heading.line)
                                    } label: {
                                        Text("L\(heading.line)")
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundStyle(theme.tertiaryText)
                                            .padding(.horizontal, 3)
                                            .padding(.vertical, 1)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Jump to line \(heading.line) in source code")
                                }
                                .padding(.leading, CGFloat(max(0, heading.level - 1)) * 10 + 6)
                                .padding(.trailing, 6)
                                .padding(.vertical, 4)
                                .background(isActive ? theme.accent.opacity(0.12) : Color.clear)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                            }
                        }
                    }

                    // Embedded PlantUML Diagrams
                    VStack(alignment: .leading, spacing: 4) {
                        Text("EMBEDDED DIAGRAMS")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .tracking(0.6)
                            .foregroundStyle(theme.tertiaryText)
                            .padding(.horizontal, 4)

                        if diagramBlocks.isEmpty {
                            Button {
                                viewModel.applyMarkdownFormat(.plantUMLBlock)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "point.3.connected.trianglepath.dotted")
                                        .font(.system(size: 11))
                                    Text("Insert PlantUML Diagram Block")
                                        .font(.system(size: 11, weight: .medium))
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(theme.controlBackground)
                                .foregroundStyle(theme.accent)
                                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                            }
                            .buttonStyle(.plain)
                        } else {
                            ForEach(Array(diagramBlocks.enumerated()), id: \.offset) { idx, block in
                                HStack(spacing: 7) {
                                    Button {
                                        jumpToDiagram(index: idx, startLine: block.startLine)
                                    } label: {
                                        HStack(spacing: 7) {
                                            Image(systemName: "point.3.connected.trianglepath.dotted")
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(theme.accent)
                                            Text("Diagram \(idx + 1)")
                                                .font(.system(size: 11.5, weight: .medium))
                                                .foregroundStyle(theme.primaryText)
                                            Spacer()
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .help("Jump to diagram in preview")

                                    Button {
                                        jumpToCodeLine(block.startLine)
                                    } label: {
                                        Text("L\(block.startLine)")
                                            .font(.system(size: 9.5, design: .monospaced))
                                            .foregroundStyle(theme.tertiaryText)
                                    }
                                    .buttonStyle(.plain)
                                    .help("Jump to line \(block.startLine) in source code")
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(theme.cardBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4)
                                        .stroke(theme.hairline, lineWidth: 1)
                                )
                            }
                        }
                    }

                    // Export Actions
                    VStack(alignment: .leading, spacing: 6) {
                        Text("EXPORT")
                            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                            .tracking(0.6)
                            .foregroundStyle(theme.tertiaryText)
                            .padding(.horizontal, 4)

                        HStack(spacing: 6) {
                            Button {
                                viewModel.exportMarkdownPDFPanel()
                            } label: {
                                Label("PDF…", systemImage: "doc.richtext")
                                    .font(.system(size: 11, weight: .medium))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)

                            Button {
                                viewModel.exportMarkdownHTMLPanel()
                            } label: {
                                Label("HTML…", systemImage: "globe")
                                    .font(.system(size: 11, weight: .medium))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
                .padding(12)
            }
        }
        .background(theme.inspectorBackground)
    }

    private func statChip(label: String, value: String) -> some View {
        VStack(spacing: 1) {
            Text(value)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.primaryText)
            Text(label)
                .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.tertiaryText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .background(theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(
            RoundedRectangle(cornerRadius: 4)
                .stroke(theme.hairline, lineWidth: 1)
        )
    }

    private func jumpToHeading(index: Int, heading: MarkdownOutlineHeading) {
        selectedHeadingLine = heading.line
        if viewModel.isDiagramVisible {
            viewModel.markdownScrollTarget = MarkdownScrollTarget(kind: .heading(index: index, title: heading.title))
        }
        if viewModel.isTextVisible {
            viewModel.jumpToLineTrigger = (heading.line, UUID())
        } else if !viewModel.isDiagramVisible {
            viewModel.isDiagramVisible = true
            viewModel.markdownScrollTarget = MarkdownScrollTarget(kind: .heading(index: index, title: heading.title))
        }
    }

    private func jumpToDiagram(index: Int, startLine: Int) {
        selectedHeadingLine = startLine
        if viewModel.isDiagramVisible {
            viewModel.markdownScrollTarget = MarkdownScrollTarget(kind: .embeddedDiagram(index: index))
        }
        if viewModel.isTextVisible {
            viewModel.jumpToLineTrigger = (startLine, UUID())
        } else if !viewModel.isDiagramVisible {
            viewModel.isDiagramVisible = true
            viewModel.markdownScrollTarget = MarkdownScrollTarget(kind: .embeddedDiagram(index: index))
        }
    }

    private func jumpToCodeLine(_ line: Int) {
        selectedHeadingLine = line
        if !viewModel.isTextVisible {
            viewModel.isTextVisible = true
        }
        viewModel.jumpToLineTrigger = (line, UUID())
    }
}
