import AppKit
import SwiftUI
import TopographCore

struct DatabaseNavigatorSidebarView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme

    @State private var searchQuery: String = ""
    @State private var expandedDatabases: Set<String> = []
    @State private var expandedSchemas: Set<String> = []
    @State private var expandedTables: Set<String> = []
    @State private var hoveredTableID: String?

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private var needle: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var body: some View {
        VStack(spacing: 0) {
            statusAndToolbar
            Rectangle().fill(theme.hairline).frame(height: 1)
            searchBar
            Rectangle().fill(theme.hairline).frame(height: 1)
            treeScrollView
        }
        .background(theme.sidebarBackground)
        .onAppear {
            if !viewModel.pgDockerStatus.containerRunning {
                viewModel.refreshPGDockerStatus()
            } else {
                expandedDatabases.insert(viewModel.pgSelectedDatabase)
                if viewModel.activePGCatalog == nil {
                    viewModel.refreshPGCatalog(for: viewModel.pgSelectedDatabase, force: false)
                }
            }
        }
        .onChange(of: viewModel.pgSelectedDatabase) { _, newDB in
            if !newDB.isEmpty {
                expandedDatabases.insert(newDB)
            }
        }
    }

    private var statusAndToolbar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle()
                    .fill(
                        viewModel.pgDockerStatus.containerRunning
                            ? Color.green
                            : (viewModel.pgDockerStatus.daemonRunning ? Color.orange : Color.red.opacity(0.85))
                    )
                    .frame(width: 7, height: 7)

                Text(
                    viewModel.pgDockerStatus.containerRunning
                        ? "PG :\(viewModel.pgDockerConfig.port)"
                        : (viewModel.pgDockerStatus.daemonRunning ? "Stopped" : "Docker Offline")
                )
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.primaryText)

                Spacer()

                if viewModel.isLoadingPGCatalog {
                    ProgressView().controlSize(.mini)
                }

                if viewModel.pgDockerStatus.containerRunning {
                    Button {
                        viewModel.stopPGDocker()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 9))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(theme.secondaryText)
                    .help("Stop PostgreSQL Container")
                } else {
                    Button {
                        if viewModel.pgDockerStatus.daemonRunning {
                            viewModel.startPGDocker()
                        } else {
                            viewModel.openDockerDesktop()
                        }
                    } label: {
                        Text(viewModel.pgDockerStatus.daemonRunning ? "Start" : "Docker")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }

                Button {
                    viewModel.refreshPGDockerStatus()
                    if viewModel.pgDockerStatus.containerRunning {
                        viewModel.refreshPGCatalog(for: viewModel.pgSelectedDatabase, force: true)
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5))
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.secondaryText)
                .help("Refresh Databases & Schema")
            }

            HStack(spacing: 6) {
                Button {
                    viewModel.createBlankSQLConsole()
                } label: {
                    Label("Console", systemImage: "terminal")
                        .font(.system(size: 10.5, weight: .medium))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .help("Open a new SQL Query Console")

                Menu {
                    if viewModel.localPGProfiles.isEmpty {
                        Button("No local profiles configured") {}.disabled(true)
                    } else {
                        ForEach(viewModel.localPGProfiles) { profile in
                            Menu(profile.name) {
                                Button("Load Fresh into PG (\(profile.database))") {
                                    viewModel.loadPGProfileIntoDocker(profile, fresh: true)
                                }
                                Button("Open DDL in ER Diagram") {
                                    viewModel.importEFMigrationProfile(profile)
                                }
                                Button("Diff vs. Live PG DB (\(profile.database))") {
                                    viewModel.diffEFProfileAgainstPGDatabase(profile)
                                }
                            }
                        }
                    }
                    Divider()
                    Button("Import EF Core Migrations Folder…") {
                        viewModel.importEFMigrationsPanel()
                    }
                } label: {
                    Label("Profiles", systemImage: "tray.and.arrow.down")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .controlSize(.small)
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Load or open local migration profiles")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(theme.toolbarBackground)
    }

    private var searchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 10.5))
                .foregroundStyle(theme.secondaryText)
            TextField("Filter schemas, tables, columns…", text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 11.5))
            if !searchQuery.isEmpty {
                Button {
                    searchQuery = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.secondaryText)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(theme.controlBackground.opacity(0.65))
    }

    @ViewBuilder
    private var treeScrollView: some View {
        if !viewModel.pgDockerStatus.containerRunning {
            VStack(spacing: 10) {
                Image(systemName: "cylinder.split.1x2")
                    .font(.system(size: 28))
                    .foregroundStyle(theme.secondaryText.opacity(0.6))
                Text(viewModel.pgDockerStatus.daemonRunning ? "PostgreSQL container is stopped" : "Docker Desktop is offline")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.primaryText)
                Text("Start the local sandbox to browse schemas, tables, columns, and run SQL queries.")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryText)
                    .multilineTextAlignment(.center)
                Button(viewModel.pgDockerStatus.daemonRunning ? "Start PostgreSQL" : "Launch Docker Desktop") {
                    if viewModel.pgDockerStatus.daemonRunning {
                        viewModel.startPGDocker()
                    } else {
                        viewModel.openDockerDesktop()
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
            .padding(18)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 1) {
                    ForEach(viewModel.pgDockerStatus.databases, id: \.self) { db in
                        databaseRow(db)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    @ViewBuilder
    private func databaseRow(_ db: String) -> some View {
        let isActive = db == viewModel.pgSelectedDatabase
        let isExpanded = expandedDatabases.contains(db)
        let catalog = viewModel.pgCatalogsByDatabase[db]

        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(theme.secondaryText)
                    .frame(width: 12)

                Image(systemName: "cylinder.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(isActive ? theme.accent : theme.secondaryText)

                Text(db)
                    .font(.system(size: 12, weight: isActive ? .semibold : .regular))
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if let catalog {
                    Text("\(catalog.tableCount)")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(theme.secondaryText)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(theme.controlBackground)
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4.5)
            .background(isActive ? theme.accent.opacity(0.14) : Color.clear)
            .contentShape(Rectangle())
            .onTapGesture {
                viewModel.selectPGDatabase(db)
                if expandedDatabases.contains(db) {
                    expandedDatabases.remove(db)
                } else {
                    expandedDatabases.insert(db)
                    viewModel.refreshPGCatalog(for: db, force: false)
                }
            }
            .contextMenu {
                Button("Set Active Database") {
                    viewModel.selectPGDatabase(db)
                    expandedDatabases.insert(db)
                }
                Button("New SQL Console") {
                    viewModel.selectPGDatabase(db)
                    viewModel.createBlankSQLConsole()
                }
                Divider()
                Button("Visualize as ER Diagram") {
                    viewModel.visualizePGSchemaAsER(database: db)
                }
                Button("Diff Active SQL vs. Live DB") {
                    viewModel.diffActiveSQLAgainstPGDatabase(database: db)
                }
                Divider()
                Button("Refresh Schema") {
                    expandedDatabases.insert(db)
                    viewModel.refreshPGCatalog(for: db, force: true)
                }
            }

            if isExpanded {
                if let catalog {
                    let filteredSchemas = filteredSchemas(in: catalog)
                    if filteredSchemas.isEmpty {
                        Text(needle.isEmpty ? "No user schemas" : "No matches")
                            .font(.system(size: 10.5))
                            .foregroundStyle(theme.secondaryText)
                            .padding(.leading, 30)
                            .padding(.vertical, 3)
                    } else {
                        ForEach(filteredSchemas) { schema in
                            schemaRow(schema, database: db)
                        }
                    }
                } else {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text("Loading schema…")
                            .font(.system(size: 10.5))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .padding(.leading, 30)
                    .padding(.vertical, 4)
                }
            }
        }
    }

    private func filteredSchemas(in catalog: PGDatabaseCatalog) -> [PGSchemaNode] {
        guard !needle.isEmpty else { return catalog.schemas }
        return catalog.schemas.compactMap { schema in
            if schema.name.lowercased().contains(needle) {
                return schema
            }
            let matchingTables = schema.tables.filter { table in
                table.name.lowercased().contains(needle) ||
                table.displayQualifiedName.lowercased().contains(needle) ||
                table.columns.contains(where: { $0.name.lowercased().contains(needle) })
            }
            guard !matchingTables.isEmpty else { return nil }
            return PGSchemaNode(id: schema.id, name: schema.name, tables: matchingTables)
        }
    }

    @ViewBuilder
    private func schemaRow(_ schema: PGSchemaNode, database: String) -> some View {
        let isExpanded = expandedSchemas.contains(schema.id) || !needle.isEmpty
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(theme.secondaryText)
                    .frame(width: 11)
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.teal)
                Text(schema.name)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text("\(schema.tables.count)")
                    .font(.system(size: 9.5, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)
            }
            .padding(.leading, 18)
            .padding(.trailing, 8)
            .padding(.vertical, 3.5)
            .contentShape(Rectangle())
            .onTapGesture {
                if expandedSchemas.contains(schema.id) {
                    expandedSchemas.remove(schema.id)
                } else {
                    expandedSchemas.insert(schema.id)
                }
            }
            .contextMenu {
                Button("Visualize Schema as ER Diagram") {
                    viewModel.visualizePGSchemaAsER(database: database, schema: schema.name)
                }
                Button("Diff Active SQL vs. Schema") {
                    viewModel.diffActiveSQLAgainstPGDatabase(database: database, schema: schema.name)
                }
            }

            if isExpanded {
                ForEach(schema.tables) { table in
                    tableRow(table, database: database)
                }
            }
        }
    }

    @ViewBuilder
    private func tableRow(_ table: PGTableNode, database: String) -> some View {
        let colMatchesOnly = !needle.isEmpty && !table.name.lowercased().contains(needle) && !table.schema.lowercased().contains(needle)
        let isExpanded = expandedTables.contains(table.id) || colMatchesOnly
        let isHovered = hoveredTableID == table.id

        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 5) {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.system(size: 8, weight: .semibold))
                    .foregroundStyle(theme.secondaryText)
                    .frame(width: 10)
                    .onTapGesture {
                        toggleTable(table.id)
                    }

                Image(systemName: table.tableType.contains("VIEW") ? "eye.square" : "tablecells")
                    .font(.system(size: 10.5))
                    .foregroundStyle(table.tableType.contains("VIEW") ? Color.purple : Color.blue)

                Text(table.name)
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer(minLength: 4)

                if isHovered {
                    Button {
                        viewModel.previewTableData(schema: table.schema, table: table.name, database: database)
                    } label: {
                        Image(systemName: "eye")
                            .font(.system(size: 10))
                            .foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.plain)
                    .help("Preview Data (LIMIT \(viewModel.pgPreviewRowLimit))")

                    Button {
                        viewModel.insertTextAtEditorCursor(table.qualifiedName)
                    } label: {
                        Image(systemName: "arrow.right.doc.on.clipboard")
                            .font(.system(size: 9.5))
                            .foregroundStyle(theme.secondaryText)
                    }
                    .buttonStyle(.plain)
                    .help("Insert table name at cursor")
                }
            }
            .padding(.leading, 30)
            .padding(.trailing, 8)
            .padding(.vertical, 3)
            .background(isHovered ? theme.controlBackground.opacity(0.65) : Color.clear)
            .contentShape(Rectangle())
            .onHover { hovering in
                if hovering {
                    hoveredTableID = table.id
                } else if hoveredTableID == table.id {
                    hoveredTableID = nil
                }
            }
            .onTapGesture(count: 2) {
                viewModel.insertTextAtEditorCursor(table.qualifiedName)
            }
            .onTapGesture(count: 1) {
                toggleTable(table.id)
            }
            .contextMenu {
                Button("Preview Data (LIMIT \(viewModel.pgPreviewRowLimit))") {
                    viewModel.previewTableData(schema: table.schema, table: table.name, database: database)
                }
                Button("Generate SELECT in New Console") {
                    viewModel.openTableSelectInNewConsole(table: table, database: database)
                }
                Button("Count Rows") {
                    viewModel.countTableRows(schema: table.schema, table: table.name, database: database)
                }
                Divider()
                Button("Insert Table Name") {
                    viewModel.insertTextAtEditorCursor(table.qualifiedName)
                }
                Button("Copy Table Name") {
                    viewModel.copyTextWithStatus(table.qualifiedName, label: table.displayQualifiedName)
                }
            }

            if isExpanded {
                let cols = needle.isEmpty || !colMatchesOnly
                    ? table.columns
                    : table.columns.filter { $0.name.lowercased().contains(needle) }
                ForEach(cols) { col in
                    columnRow(col)
                }
            }
        }
    }

    private func toggleTable(_ id: String) {
        if expandedTables.contains(id) {
            expandedTables.remove(id)
        } else {
            expandedTables.insert(id)
        }
    }

    private func columnRow(_ col: PGColumnNode) -> some View {
        HStack(spacing: 5) {
            if col.isPrimaryKey {
                Image(systemName: "key.fill")
                    .font(.system(size: 8.5))
                    .foregroundStyle(.orange)
                    .frame(width: 11)
                    .help("Primary Key")
            } else if let fk = col.foreignKeyTarget {
                Image(systemName: "link")
                    .font(.system(size: 8.5))
                    .foregroundStyle(.blue)
                    .frame(width: 11)
                    .help("FK → \(fk)")
            } else {
                Circle()
                    .fill(theme.secondaryText.opacity(0.35))
                    .frame(width: 4, height: 4)
                    .frame(width: 11)
            }

            Text(col.name)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)

            Spacer(minLength: 4)

            if !col.isNullable {
                Text("NN")
                    .font(.system(size: 8, weight: .bold, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)
                    .padding(.horizontal, 3)
                    .background(theme.controlBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 2))
            }

            Text(col.dataType)
                .font(.system(size: 9.5, design: .monospaced))
                .foregroundStyle(theme.secondaryText)
                .lineLimit(1)
        }
        .padding(.leading, 46)
        .padding(.trailing, 8)
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) {
            viewModel.insertTextAtEditorCursor(PGSQLStatementHelper.quoteIdent(col.name))
        }
        .help(col.foreignKeyTarget.map { "\(col.name): \(col.dataType) • FK → \($0)" } ?? "\(col.name): \(col.dataType)")
    }
}
