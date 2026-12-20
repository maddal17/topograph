import SwiftUI
import TopographCore

struct WelcomeStartView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private var customTemplates: [DiagramTemplate] {
        viewModel.templates.filter { !$0.isBuiltIn }
    }

    private var builtInTemplates: [DiagramTemplate] {
        viewModel.templates.filter { $0.isBuiltIn }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                headerSection

                actionsSection

                templatesSection
            }
            .frame(maxWidth: 780, alignment: .leading)
            .padding(.horizontal, 40)
            .padding(.vertical, 36)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(theme.windowBackground)
    }

    // MARK: - Header

    @ViewBuilder
    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: viewModel.workspaceFolderURL == nil ? "point.3.connected.trianglepath.dotted" : "folder.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(theme.accent)

                if let folderURL = viewModel.workspaceFolderURL {
                    Text("Continue working in \(folderURL.lastPathComponent)")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                } else {
                    Text("Welcome to Topograph")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                }
            }

            if let folderURL = viewModel.workspaceFolderURL {
                Text(abbreviatedPath(folderURL.path))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text("Pick a file from the Explorer on the left, jump directly to a diagram, or start from a template below.")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.secondaryText)
                    .padding(.top, 2)
            } else {
                Text("Open a workspace folder to browse PlantUML, BPMN, Whiteboard, SQL DDL / DBML, Markdown, and Swagger files, or start with a template.")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.secondaryText)
            }
        }
    }

    // MARK: - Suggested Actions

    @ViewBuilder
    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            sectionLabel("START")

            if viewModel.workspaceFolderURL != nil {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 220, maximum: 380), spacing: 12)],
                    alignment: .leading,
                    spacing: 12
                ) {
                    WelcomeActionCard(
                        title: "Quick Open File…",
                        subtitle: "Search files inside the open folder",
                        shortcut: "⌘P",
                        systemImage: "magnifyingglass",
                        isPrimary: true,
                        theme: theme
                    ) {
                        viewModel.openQuickOpen()
                    }

                    WelcomeActionCard(
                        title: "New File in Folder…",
                        subtitle: "Create a diagram or Markdown file in the workspace",
                        shortcut: "⌥⌘N",
                        systemImage: "doc.badge.plus",
                        isPrimary: false,
                        theme: theme
                    ) {
                        viewModel.createNewDiagramInFolder()
                    }

                    WelcomeActionCard(
                        title: "Open Another Folder…",
                        subtitle: "Switch to a different workspace folder",
                        shortcut: "⇧⌘O",
                        systemImage: "folder.badge.plus",
                        isPrimary: false,
                        theme: theme
                    ) {
                        viewModel.openFolderPanel()
                    }

                    WelcomeActionCard(
                        title: "Open File…",
                        subtitle: "Open any diagram, Markdown, or Swagger file",
                        shortcut: "⌘O",
                        systemImage: "doc",
                        isPrimary: false,
                        theme: theme
                    ) {
                        viewModel.openDocumentPanel()
                    }
                }
            } else {
                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 220, maximum: 380), spacing: 12)],
                    alignment: .leading,
                    spacing: 12
                ) {
                    WelcomeActionCard(
                        title: "Open Folder…",
                        subtitle: "Explore diagrams, specs, and Git changes",
                        shortcut: "⇧⌘O",
                        systemImage: "folder.badge.plus",
                        isPrimary: true,
                        theme: theme
                    ) {
                        viewModel.openFolderPanel()
                    }

                    WelcomeActionCard(
                        title: "Open File…",
                        subtitle: "Open a .puml, .bpmn, .sql, .dbml, .md, or swagger.json",
                        shortcut: "⌘O",
                        systemImage: "doc",
                        isPrimary: false,
                        theme: theme
                    ) {
                        viewModel.openDocumentPanel()
                    }

                    WelcomeActionCard(
                        title: "New Blank PlantUML",
                        subtitle: "Start with an empty @startuml buffer",
                        shortcut: "⌘N",
                        systemImage: "chevron.left.forwardslash.chevron.right",
                        isPrimary: false,
                        theme: theme
                    ) {
                        viewModel.createBlankDiagram()
                    }

                    WelcomeActionCard(
                        title: "New Blank Whiteboard",
                        subtitle: "Sketch boxes, icons & arrows (.drawio)",
                        shortcut: nil,
                        systemImage: "square.on.circle",
                        isPrimary: false,
                        theme: theme
                    ) {
                        viewModel.createBlankWhiteboardDiagram()
                    }

                    WelcomeActionCard(
                        title: "New SQL DDL / DBML Schema",
                        subtitle: "Visual ER builder with Quick Compose & dialects",
                        shortcut: nil,
                        systemImage: "cylinder.split.1x2",
                        isPrimary: false,
                        theme: theme
                    ) {
                        viewModel.createBlankSQLDDLDiagram()
                    }
                }
            }
        }
    }

    // MARK: - Templates

    @ViewBuilder
    private var templatesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center) {
                sectionLabel("TEMPLATES")

                Spacer()

                if viewModel.workspaceFolderURL != nil {
                    Button {
                        viewModel.createBlankDiagram()
                    } label: {
                        Label("Blank PlantUML", systemImage: "doc.plaintext")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                    .padding(.trailing, 10)

                    Button {
                        viewModel.createBlankBPMNDiagram()
                    } label: {
                        Label("Blank BPMN", systemImage: "rectangle.connected.to.line.below")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                    .padding(.trailing, 10)

                    Button {
                        viewModel.createBlankWhiteboardDiagram()
                    } label: {
                        Label("Whiteboard", systemImage: "square.on.circle")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                    .padding(.trailing, 10)

                    Button {
                        viewModel.createBlankSQLDDLDiagram()
                    } label: {
                        Label("SQL DDL", systemImage: "cylinder.split.1x2")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                    .padding(.trailing, 10)

                    Button {
                        viewModel.createBlankMarkdownDocument()
                    } label: {
                        Label("Markdown", systemImage: "doc.richtext")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                    .padding(.trailing, 10)
                }

                Button {
                    viewModel.openTemplateManager()
                } label: {
                    Label("Manage Templates…", systemImage: "slider.horizontal.3")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(theme.accent)
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
            }

            if !customTemplates.isEmpty {
                Text("Custom Templates")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.secondaryText)

                templateGrid(for: customTemplates)
            }

            if !builtInTemplates.isEmpty {
                if !customTemplates.isEmpty {
                    Text("Built-in Templates")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(theme.secondaryText)
                        .padding(.top, 4)
                }

                templateGrid(for: builtInTemplates)
            }
        }
    }

    private func templateGrid(for templates: [DiagramTemplate]) -> some View {
        LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 180, maximum: 260), spacing: 10)],
            alignment: .leading,
            spacing: 10
        ) {
            ForEach(templates) { template in
                WelcomeTemplateCard(template: template, theme: theme) {
                    viewModel.createFromTemplate(template)
                }
            }
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
            .tracking(0.8)
            .foregroundStyle(theme.tertiaryText)
    }

    private func abbreviatedPath(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path.hasPrefix(home) {
            return "~" + String(path.dropFirst(home.count))
        }
        return path
    }
}

private struct WelcomeActionCard: View {
    let title: String
    let subtitle: String
    let shortcut: String?
    let systemImage: String
    let isPrimary: Bool
    let theme: StudioThemeColors
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isPrimary ? theme.accent : theme.primaryText)
                    .frame(width: 28, height: 28)
                    .background((isPrimary ? theme.accent : theme.secondaryText).opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(theme.primaryText)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        if let shortcut {
                            Text(shortcut)
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .foregroundStyle(theme.tertiaryText)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(theme.controlBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                        }
                    }

                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundStyle(theme.secondaryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardFill)
            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius + 2))
            .overlay(
                RoundedRectangle(cornerRadius: theme.cornerRadius + 2)
                    .stroke(borderColor, lineWidth: isPrimary || isHovering ? 1.2 : 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
        }
        .pointingHandCursor()
    }

    private var cardFill: Color {
        if isHovering {
            return theme.cardHeaderBackground
        }
        if isPrimary {
            return theme.accent.opacity(theme.isBlueprint ? 0.08 : 0.06)
        }
        return theme.cardBackground
    }

    private var borderColor: Color {
        if isHovering {
            return theme.accent.opacity(0.75)
        }
        if isPrimary {
            return theme.accent.opacity(0.45)
        }
        return theme.hairline
    }
}

private struct WelcomeTemplateCard: View {
    let template: DiagramTemplate
    let theme: StudioThemeColors
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: template.kind.systemImage)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(theme.accent)
                    .frame(width: 24, height: 24)
                    .background(theme.accent.opacity(0.11))
                    .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))

                VStack(alignment: .leading, spacing: 2) {
                    Text(template.name)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)

                    Text("\(template.kind.rawValue) • .\(template.kind.fileExtension)")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(theme.tertiaryText)
                        .lineLimit(1)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isHovering ? theme.cardHeaderBackground : theme.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius + 1))
            .overlay(
                RoundedRectangle(cornerRadius: theme.cornerRadius + 1)
                    .stroke(isHovering ? theme.accent.opacity(0.7) : theme.hairline, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
        }
        .pointingHandCursor()
    }
}
