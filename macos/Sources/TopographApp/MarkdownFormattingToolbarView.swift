import SwiftUI
import TopographCore

struct MarkdownFormattingToolbarView: View {
    @ObservedObject var viewModel: StudioViewModel
    let theme: StudioThemeColors

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 3) {
                Menu {
                    Button("Heading 1  (# )") { viewModel.applyMarkdownFormat(.heading1) }
                    Button("Heading 2  (## )") { viewModel.applyMarkdownFormat(.heading2) }
                    Button("Heading 3  (### )") { viewModel.applyMarkdownFormat(.heading3) }
                } label: {
                    HStack(spacing: 2) {
                        Text("H")
                            .font(.system(size: 11, weight: .bold))
                        Image(systemName: "chevron.down")
                            .font(.system(size: 7.5, weight: .bold))
                    }
                    .padding(.horizontal, 6)
                    .frame(height: 21)
                    .background(theme.controlBackground)
                    .foregroundStyle(theme.primaryText)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .pointingHandCursor()
                .help("Toggle Heading (H1 / H2 / H3)")

                formatButton(.bold)
                formatButton(.italic)
                formatButton(.strikethrough)
                formatButton(.inlineCode)

                separator

                formatButton(.bulletList)
                formatButton(.numberedList)
                formatButton(.taskList)
                formatButton(.blockquote)

                separator

                formatButton(.link)
                formatButton(.image)
                formatButton(.table)
                formatButton(.horizontalRule)
                formatButton(.codeBlock)

                separator

                Button {
                    viewModel.applyMarkdownFormat(.plantUMLBlock)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: MarkdownFormatAction.plantUMLBlock.systemImage)
                            .font(.system(size: 10.5, weight: .semibold))
                        Text("PlantUML")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .padding(.horizontal, 7)
                    .frame(height: 21)
                    .background(theme.accent.opacity(0.16))
                    .foregroundStyle(theme.accent)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(theme.accent.opacity(0.32), lineWidth: 1)
                    )
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .help("Insert live embedded PlantUML diagram block")
            }
            .padding(.horizontal, 10)
            .frame(height: 28)
        }
        .background(theme.isBlueprint ? theme.statusBarBackground : theme.toolbarBackground.opacity(0.92))
    }

    private var separator: some View {
        Rectangle()
            .fill(theme.hairline)
            .frame(width: 1, height: 14)
            .padding(.horizontal, 3)
    }

    private func formatButton(_ action: MarkdownFormatAction) -> some View {
        Button {
            viewModel.applyMarkdownFormat(action)
        } label: {
            Group {
                if action == .bold {
                    Text("B").font(.system(size: 11.5, weight: .bold))
                } else if action == .italic {
                    Text("I").font(.system(size: 11.5, weight: .semibold)).italic()
                } else if action == .strikethrough {
                    Text("S").font(.system(size: 11.5, weight: .medium)).strikethrough()
                } else {
                    Image(systemName: action.systemImage)
                        .font(.system(size: 11, weight: .medium))
                }
            }
            .frame(minWidth: 23)
            .frame(height: 21)
            .padding(.horizontal, action == .inlineCode ? 2 : 0)
            .background(theme.controlBackground.opacity(0.75))
            .foregroundStyle(theme.primaryText)
            .clipShape(RoundedRectangle(cornerRadius: 4))
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
        .help(action.shortcutHint.map { "\(action.title) (\($0))" } ?? action.title)
    }
}
