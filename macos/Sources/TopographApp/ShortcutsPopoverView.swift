import SwiftUI

struct ShortcutCheatItem: Identifiable {
    let id = UUID()
    let keys: String
    let label: String
}

struct ShortcutCheatGroup: Identifiable {
    let id: String
    let title: String
    let items: [ShortcutCheatItem]
}

struct ShortcutsPopoverView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme
    @State private var query: String = ""

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private static let allGroups: [ShortcutCheatGroup] = [
        ShortcutCheatGroup(
            id: "files",
            title: "Files & Windows",
            items: [
                ShortcutCheatItem(keys: "⌘N", label: "New Diagram"),
                ShortcutCheatItem(keys: "⇧⌘N", label: "New Window"),
                ShortcutCheatItem(keys: "⌥⌘N", label: "New File in Folder…"),
                ShortcutCheatItem(keys: "⌘O", label: "Open File…"),
                ShortcutCheatItem(keys: "⇧⌘O", label: "Open Folder…"),
                ShortcutCheatItem(keys: "⌥⇧⌘O", label: "Open Folder in New Window…"),
                ShortcutCheatItem(keys: "⌘P", label: "Quick Open File…"),
                ShortcutCheatItem(keys: "⌘S", label: "Save Active File"),
                ShortcutCheatItem(keys: "⇧⌘S", label: "Save As…"),
                ShortcutCheatItem(keys: "⌥⌘S", label: "Save All"),
                ShortcutCheatItem(keys: "⌘W / ⇧⌘W", label: "Close Tab / Window"),
                ShortcutCheatItem(keys: "⇧⌘C", label: "Copy Diagram as JPEG"),
                ShortcutCheatItem(keys: "⇧⌘E", label: "Export High-Res JPEG…")
            ]
        ),
        ShortcutCheatGroup(
            id: "editing",
            title: "Editing & Search",
            items: [
                ShortcutCheatItem(keys: "⌘F", label: "Find in Editor"),
                ShortcutCheatItem(keys: "⌥⌘F", label: "Find & Replace"),
                ShortcutCheatItem(keys: "⌘G", label: "Find Next"),
                ShortcutCheatItem(keys: "⌥⌘G", label: "Find Previous"),
                ShortcutCheatItem(keys: "⌘E", label: "Use Selection for Find"),
                ShortcutCheatItem(keys: "⌘J", label: "Jump to Selection"),
                ShortcutCheatItem(keys: "⇧⌘F", label: "Search in Workspace"),
                ShortcutCheatItem(keys: "⌃Space", label: "Trigger Autocomplete"),
                ShortcutCheatItem(keys: "⌥⌘/ / ⌘D", label: "Toggle Comment / Duplicate"),
                ShortcutCheatItem(keys: "⌥↑ / ⌥↓", label: "Move Line Up / Down"),
                ShortcutCheatItem(keys: "Tab / ⇧Tab", label: "Indent / Dedent Lines"),
                ShortcutCheatItem(keys: "⇧⌘B / ⌘I", label: "Markdown Bold / Italic"),
                ShortcutCheatItem(keys: "⇧⌘K / ⌘K", label: "Markdown Code / Link")
            ]
        ),
        ShortcutCheatGroup(
            id: "view",
            title: "View & Commands",
            items: [
                ShortcutCheatItem(keys: "⇧⌘P", label: "Command Palette…"),
                ShortcutCheatItem(keys: "⇧⌘I", label: "Workspace Lint Diagnostics…"),
                ShortcutCheatItem(keys: "⌘B", label: "Toggle Files Sidebar"),
                ShortcutCheatItem(keys: "⌘1 / ⌘2 / ⌘3", label: "Editor / Preview / Inspector"),
                ShortcutCheatItem(keys: "⇧⌘M", label: "Whole Screen Diagram"),
                ShortcutCheatItem(keys: "⌥⌘T", label: "Cycle Appearance Theme"),
                ShortcutCheatItem(keys: "⌘[ / ⌘]", label: "Navigate Back / Forward"),
                ShortcutCheatItem(keys: "⇧⌘L", label: "Locate File in Sidebar"),
                ShortcutCheatItem(keys: "⌘+ / ⌘- / ⌘0 / ⌘9", label: "Zoom In / Out / 100% / Fit")
            ]
        ),
        ShortcutCheatGroup(
            id: "compare-sql-git",
            title: "Compare, SQL, Git & Help",
            items: [
                ShortcutCheatItem(keys: "⌥⌘D", label: "Compare with Git HEAD"),
                ShortcutCheatItem(keys: "⌥⇧⌘D", label: "Compare with File…"),
                ShortcutCheatItem(keys: "⇧⌘D", label: "Database Navigator"),
                ShortcutCheatItem(keys: "⌘↩", label: "Run SQL Statement at Cursor"),
                ShortcutCheatItem(keys: "⇧⌘↩", label: "Run Full SQL Script"),
                ShortcutCheatItem(keys: "⇧⌘G", label: "Source Control Sidebar"),
                ShortcutCheatItem(keys: "⇧⌘U", label: "Git Push to Remote"),
                ShortcutCheatItem(keys: "⇧⌘T", label: "Manage Templates…"),
                ShortcutCheatItem(keys: "⌘/", label: "Keyboard Shortcuts"),
                ShortcutCheatItem(keys: "⇧⌘/", label: "Topograph Manual"),
                ShortcutCheatItem(keys: "⌘,", label: "Settings")
            ]
        )
    ]

    private var filteredGroups: [ShortcutCheatGroup] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return Self.allGroups }
        return Self.allGroups.compactMap { group in
            let matches = group.items.filter {
                $0.label.lowercased().contains(needle) || $0.keys.lowercased().contains(needle) || group.title.lowercased().contains(needle)
            }
            guard !matches.isEmpty else { return nil }
            return ShortcutCheatGroup(id: group.id, title: group.title, items: matches)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "keyboard")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.accent)
                Text("Keyboard Shortcuts")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.primaryText)
                Spacer()
                Button {
                    viewModel.isShortcutsSheetPresented = false
                    viewModel.onRequestOpenManual?("shortcuts-troubleshooting")
                } label: {
                    Label("Open Manual", systemImage: "book.closed")
                        .font(.system(size: 11, weight: .medium))
                }
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(theme.toolbarBackground)

            Rectangle().fill(theme.hairline).frame(height: 1)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 10.5))
                    .foregroundStyle(theme.tertiaryText)
                TextField("Filter shortcuts…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11.5))
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 10.5))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(theme.cardHeaderBackground)

            Rectangle().fill(theme.hairline).frame(height: 1)

            ScrollView {
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 14, alignment: .top), GridItem(.flexible(), spacing: 14, alignment: .top)],
                    alignment: .leading,
                    spacing: 14
                ) {
                    ForEach(filteredGroups) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(group.title.uppercased())
                                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                                .tracking(0.7)
                                .foregroundStyle(theme.tertiaryText)

                            VStack(spacing: 4) {
                                ForEach(group.items) { item in
                                    HStack(spacing: 8) {
                                        Text(item.label)
                                            .font(.system(size: 11))
                                            .foregroundStyle(theme.primaryText)
                                            .lineLimit(1)
                                        Spacer(minLength: 4)
                                        Text(item.keys)
                                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(theme.secondaryText)
                                            .padding(.horizontal, 5)
                                            .padding(.vertical, 2)
                                            .background(theme.controlBackground)
                                            .clipShape(RoundedRectangle(cornerRadius: 3))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 3)
                                                    .stroke(theme.hairline, lineWidth: 0.75)
                                            )
                                    }
                                }
                            }
                            .padding(8)
                            .background(theme.cardBackground)
                            .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
                            .overlay(
                                RoundedRectangle(cornerRadius: theme.cornerRadius)
                                    .stroke(theme.hairline, lineWidth: 1)
                            )
                        }
                    }
                }
                .padding(14)
            }
        }
        .frame(width: 560, height: 460)
        .background(theme.windowBackground)
        .preferredColorScheme(viewModel.appearanceTheme.preferredColorScheme)
    }
}
