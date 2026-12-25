import SwiftUI
import TopographCore

struct WelcomeStartView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private var filteredRecentWorkspaces: [RecentWorkspaceEntry] {
        let currentPath = viewModel.workspaceFolderURL?.standardizedFileURL.path
        return Array(viewModel.recentWorkspaces.filter { $0.path != currentPath }.prefix(5))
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

                if !filteredRecentWorkspaces.isEmpty {
                    recentWorkspacesSection
                }

                fileTypesSection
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

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    Button {
                        viewModel.onRequestOpenManual?(nil)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "book.closed")
                                .font(.system(size: 11, weight: .medium))
                            Text("Manual")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(theme.secondaryText)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(theme.controlBackground)
                        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                        .overlay(
                            RoundedRectangle(cornerRadius: theme.cornerRadius)
                                .stroke(theme.hairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                    .help("Open Topograph Manual (⇧⌘/)")

                    Button {
                        viewModel.isShortcutsSheetPresented = true
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "keyboard")
                                .font(.system(size: 11, weight: .medium))
                            Text("Shortcuts")
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .foregroundStyle(theme.secondaryText)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(theme.controlBackground)
                        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                        .overlay(
                            RoundedRectangle(cornerRadius: theme.cornerRadius)
                                .stroke(theme.hairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .pointingHandCursor()
                    .help("Keyboard Shortcuts (⌘/)")
                }
            }

            if let folderURL = viewModel.workspaceFolderURL {
                Text(abbreviatedPath(folderURL.path))
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text("Pick a file from the Explorer on the left, or create a new file below.")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.secondaryText)
                    .padding(.top, 2)
            } else {
                Text("Open a workspace folder to browse diagrams and specs, or create a new file below.")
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
                        title: "New Git Project…",
                        subtitle: "Scaffold a repo with tailored README, defaults & AI setup",
                        shortcut: "⌃⌘N",
                        systemImage: "sparkles.rectangle.stack",
                        isPrimary: false,
                        theme: theme
                    ) {
                        viewModel.openNewProjectSheet()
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
                        title: "New Git Project…",
                        subtitle: "Scaffold a repo with tailored README, defaults & AI setup",
                        shortcut: "⌃⌘N",
                        systemImage: "sparkles.rectangle.stack",
                        isPrimary: true,
                        theme: theme
                    ) {
                        viewModel.openNewProjectSheet()
                    }

                    WelcomeActionCard(
                        title: "Open Folder…",
                        subtitle: "Explore diagrams, specs, and Git changes",
                        shortcut: "⇧⌘O",
                        systemImage: "folder.badge.plus",
                        isPrimary: false,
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
                }
            }
        }
    }

    // MARK: - Recent Workspaces

    @ViewBuilder
    private var recentWorkspacesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center) {
                sectionLabel("RECENT")
                Spacer()
                Button("Clear") {
                    viewModel.clearRecentWorkspaces()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.tertiaryText)
                .pointingHandCursor()
            }

            VStack(spacing: 4) {
                ForEach(filteredRecentWorkspaces) { entry in
                    WelcomeRecentWorkspaceRow(
                        entry: entry,
                        abbreviatedPath: abbreviatedPath(entry.path),
                        theme: theme,
                        onOpen: {
                            viewModel.openFolder(at: URL(fileURLWithPath: entry.path, isDirectory: true), autoSelectFirstDiagramIfCleanUntitled: false)
                        },
                        onOpenNewWindow: {
                            viewModel.onRequestOpenFolderInNewWindow?(URL(fileURLWithPath: entry.path, isDirectory: true))
                        }
                    )
                }
            }
        }
    }

    // MARK: - File Types

    @ViewBuilder
    private var fileTypesSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 10) {
                sectionLabel("NEW FILE")

                Spacer(minLength: 8)

                allTemplatesMenu
            }

            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 170, maximum: 220), spacing: 10)],
                alignment: .leading,
                spacing: 10
            ) {
                ForEach(AppFileTypeCategory.allCases) { category in
                    let categoryBuiltIns = builtInTemplates.filter { category.matches($0.kind) }
                    let categoryCustoms = customTemplates.filter { category.matches($0.kind) }

                    WelcomeFileTypeCard(
                        category: category,
                        builtInTemplates: categoryBuiltIns,
                        customTemplates: categoryCustoms,
                        theme: theme,
                        onCreateBlank: {
                            category.createBlank(using: viewModel)
                        },
                        onSelectTemplate: { template in
                            viewModel.createFromTemplate(template)
                        },
                        onManageTemplates: {
                            viewModel.openTemplateManager()
                        },
                        onOpenSQLConsole: category == .sql ? {
                            viewModel.createBlankSQLConsole()
                        } : nil,
                        onImportEFMigrations: category == .sql ? {
                            viewModel.importEFMigrationsPanel()
                        } : nil
                    )
                }
            }

            Text("Click a file type to start blank — right-click a card or click ▾ for templates.")
                .font(.system(size: 11))
                .foregroundStyle(theme.tertiaryText)
        }
    }

    private var allTemplatesMenu: some View {
        Menu {
            if !customTemplates.isEmpty {
                Section("Custom Templates") {
                    ForEach(customTemplates) { template in
                        Button {
                            viewModel.createFromTemplate(template)
                        } label: {
                            Label(template.name, systemImage: template.kind.systemImage)
                        }
                    }
                }
                Divider()
            }

            ForEach(AppFileTypeCategory.allCases) { category in
                let matches = builtInTemplates.filter { category.matches($0.kind) }
                if matches.count > 1 {
                    Menu("\(category.title) (\(category.extensionLabel))") {
                        ForEach(matches) { template in
                            Button {
                                viewModel.createFromTemplate(template)
                            } label: {
                                Label(template.name, systemImage: template.kind.systemImage)
                            }
                        }
                    }
                } else if let single = matches.first {
                    Button {
                        viewModel.createFromTemplate(single)
                    } label: {
                        Label(single.name, systemImage: single.kind.systemImage)
                    }
                }
            }

            Divider()

            Button {
                viewModel.openTemplateManager()
            } label: {
                Label("Manage Templates…", systemImage: "slider.horizontal.3")
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 11, weight: .medium))
                Text("Templates")
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .semibold))
            }
            .foregroundStyle(theme.secondaryText)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(theme.controlBackground)
            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: theme.cornerRadius)
                    .stroke(theme.hairline, lineWidth: 1)
            )
            .fixedSize()
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .pointingHandCursor()
        .help("Create a file from built-in or custom templates")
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

private struct WelcomeRecentWorkspaceRow: View {
    let entry: RecentWorkspaceEntry
    let abbreviatedPath: String
    let theme: StudioThemeColors
    let onOpen: () -> Void
    let onOpenNewWindow: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onOpen) {
                HStack(spacing: 9) {
                    Image(systemName: "folder")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(theme.accent)
                        .frame(width: 18)

                    Text(entry.name)
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)

                    Text(abbreviatedPath)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(theme.tertiaryText)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Spacer(minLength: 4)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandCursor()

            if isHovering {
                Button(action: onOpenNewWindow) {
                    Image(systemName: "macwindow.badge.plus")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(theme.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(theme.accent.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .buttonStyle(.plain)
                .pointingHandCursor()
                .help("Open in New Window")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isHovering ? theme.cardHeaderBackground : theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius)
                .stroke(isHovering ? theme.accent.opacity(0.55) : theme.hairline, lineWidth: 1)
        )
        .onHover { hovering in
            isHovering = hovering
        }
    }
}

private struct WelcomeFileTypeCard: View {
    let category: AppFileTypeCategory
    let builtInTemplates: [DiagramTemplate]
    let customTemplates: [DiagramTemplate]
    let theme: StudioThemeColors
    let onCreateBlank: () -> Void
    let onSelectTemplate: (DiagramTemplate) -> Void
    let onManageTemplates: () -> Void
    let onOpenSQLConsole: (() -> Void)?
    let onImportEFMigrations: (() -> Void)?

    @State private var isCardHovering = false
    @State private var isMenuHovering = false

    private var iconColor: Color {
        category.iconColor(theme: theme)
    }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onCreateBlank) {
                HStack(spacing: 10) {
                    Image(systemName: category.systemImage)
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundStyle(iconColor)
                        .frame(width: 26, height: 26)
                        .background(iconColor.opacity(0.13))
                        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(category.title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(theme.primaryText)
                            .lineLimit(1)

                        Text(category.extensionLabel)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(theme.tertiaryText)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)
                }
                .padding(.leading, 11)
                .padding(.trailing, 8)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .pointingHandCursor()
            .help("Create \(category.blankLabel)")

            Rectangle()
                .fill(theme.hairline.opacity(0.75))
                .frame(width: 1, height: 20)

            Menu {
                templateMenuContent
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(isMenuHovering ? theme.accent : theme.secondaryText)
                    .frame(width: 28, height: 42)
                    .contentShape(Rectangle())
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .onHover { hovering in
                isMenuHovering = hovering
            }
            .pointingHandCursor()
            .help("Templates for \(category.title)")
        }
        .background(isCardHovering || isMenuHovering ? theme.cardHeaderBackground : theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius + 1))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius + 1)
                .stroke(isCardHovering || isMenuHovering ? theme.accent.opacity(0.7) : theme.hairline, lineWidth: 1)
        )
        .onHover { hovering in
            isCardHovering = hovering
        }
        .contextMenu {
            templateMenuContent
        }
    }

    @ViewBuilder
    private var templateMenuContent: some View {
        Button {
            onCreateBlank()
        } label: {
            Label(category.blankLabel, systemImage: "doc")
        }

        if let onOpenSQLConsole {
            Button {
                onOpenSQLConsole()
            } label: {
                Label("SQL Query Console (.sql)", systemImage: "terminal")
            }
        }

        if let onImportEFMigrations {
            Button {
                onImportEFMigrations()
            } label: {
                Label("Import EF Core Migrations…", systemImage: "arrow.down.doc")
            }
        }

        if !builtInTemplates.isEmpty {
            Divider()
            Section("Templates") {
                ForEach(builtInTemplates) { template in
                    Button {
                        onSelectTemplate(template)
                    } label: {
                        Label(template.name, systemImage: template.kind.systemImage)
                    }
                }
            }
        }

        if !customTemplates.isEmpty {
            Divider()
            Section("Custom Templates") {
                ForEach(customTemplates) { template in
                    Button {
                        onSelectTemplate(template)
                    } label: {
                        Label(template.name, systemImage: template.kind.systemImage)
                    }
                }
            }
        }

        Divider()

        Button {
            onManageTemplates()
        } label: {
            Label("Manage Templates…", systemImage: "slider.horizontal.3")
        }
    }
}
