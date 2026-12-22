import AppKit
import SwiftUI
import TopographCore

struct SQLDDLInspectorView: View {
    @ObservedObject var viewModel: StudioViewModel
    @Environment(\.colorScheme) private var colorScheme

    @State private var newIndexColumns: String = ""
    @State private var newIndexUnique: Bool = false

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private var state: SQLDDLInspectorState {
        viewModel.sqlDDLInspectorState
    }

    private let colorPalette: [String] = [
        "#2563EB", "#0891B2", "#059669", "#7C3AED",
        "#D97706", "#DC2626", "#DB2777", "#475569"
    ]

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Rectangle().fill(theme.hairline).frame(height: 1)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let table = state.selectedTable {
                        tableInspectorContent(table)
                    } else if let rel = state.selectedRelation {
                        relationInspectorContent(rel)
                    } else if let en = state.selectedEnum {
                        enumInspectorContent(en)
                    } else {
                        schemaOverviewContent
                    }
                }
                .padding(14)
            }
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        let title: String
        let icon: String
        if let tbl = state.selectedTable {
            title = tbl.name
            icon = "tablecells"
        } else if state.selectedRelation != nil {
            title = "Foreign Key"
            icon = "arrow.triangle.branch"
        } else if let en = state.selectedEnum {
            title = "Enum: \(en.name)"
            icon = "list.bullet.rectangle"
        } else {
            title = theme.isBlueprint ? "SCHEMA // DDL" : "SQL Schema"
            icon = "cylinder.split.1x2"
        }

        return HStack(spacing: 6) {
            Label(title, systemImage: icon)
                .font(theme.isBlueprint ? .system(size: 12, weight: .bold, design: .monospaced) : .headline)
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Text(state.syntax == .dbml ? "DBML" : state.dialect.shortLabel.uppercased())
                .font(.system(size: 9.5, weight: .bold, design: .monospaced))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(theme.accent.opacity(0.16))
                .foregroundColor(theme.accent)
                .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(theme.toolbarBackground)
    }

    // MARK: - Schema Overview (No Selection)

    @ViewBuilder
    private var schemaOverviewContent: some View {
        SQLInspectorCard(title: "Syntax & Target Dialect", theme: theme) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Source Format")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("Syntax", selection: Binding(
                        get: { state.syntax },
                        set: { viewModel.runSQLDDLAction("setSyntax", payload: ["syntax": $0.rawValue]) }
                    )) {
                        Text("SQL DDL").tag(SQLSchemaSyntax.sql)
                        Text("DBML").tag(SQLSchemaSyntax.dbml)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 148)
                }

                HStack {
                    Text("SQL Dialect")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("Dialect", selection: Binding(
                        get: { state.dialect },
                        set: { viewModel.runSQLDDLAction("setDialect", payload: ["dialect": $0.rawValue]) }
                    )) {
                        ForEach(SQLDialect.allCases) { d in
                            Text(d.displayName).tag(d)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 148)
                }

                Text("Switching format or dialect converts column types, defaults, and constraints automatically.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }

        SQLInspectorCard(title: "Quick Schema Tools", theme: theme) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Button {
                        viewModel.runSQLDDLAction("addTable")
                    } label: {
                        Label("Add Table", systemImage: "plus.rectangle")
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.small)

                    Button {
                        viewModel.runSQLDDLAction("openComposer")
                    } label: {
                        Label("Quick Compose", systemImage: "bolt.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                HStack(spacing: 8) {
                    Button {
                        viewModel.runSQLDDLAction("openFKWizard")
                    } label: {
                        Label("Link FK", systemImage: "link")
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.small)
                    .disabled(state.tableCount < 1)

                    Button {
                        viewModel.runSQLDDLAction("addEnum")
                    } label: {
                        Label("Add Enum", systemImage: "list.bullet")
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.small)
                }

                HStack(spacing: 8) {
                    Button {
                        viewModel.runSQLDDLAction("autoLayout")
                    } label: {
                        Label("Auto-Layout", systemImage: "rectangle.3.group")
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.small)

                    Button {
                        viewModel.runSQLDDLAction("formatAndAutoName")
                    } label: {
                        Label("Format & Name", systemImage: "wand.and.stars")
                            .frame(maxWidth: .infinity)
                    }
                    .controlSize(.small)
                }
            }
        }

        SQLInspectorCard(title: "Canvas Display", theme: theme) {
            VStack(alignment: .leading, spacing: 8) {
                Toggle("Show Column Types", isOn: Binding(
                    get: { state.viewOptions.showTypes },
                    set: { viewModel.runSQLDDLAction("setViewOption", payload: ["showTypes": $0]) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)

                Toggle("Show PK / FK / UQ Badges", isOn: Binding(
                    get: { state.viewOptions.showConstraints },
                    set: { viewModel.runSQLDDLAction("setViewOption", payload: ["showConstraints": $0]) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)

                Toggle("Show Table Indexes", isOn: Binding(
                    get: { state.viewOptions.showIndexes },
                    set: { viewModel.runSQLDDLAction("setViewOption", payload: ["showIndexes": $0]) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)

                Toggle("Show Enum Cards", isOn: Binding(
                    get: { state.viewOptions.showEnums },
                    set: { viewModel.runSQLDDLAction("setViewOption", payload: ["showEnums": $0]) }
                ))
                .toggleStyle(.switch)
                .controlSize(.small)

                HStack {
                    Text("Connectors")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("Routing", selection: Binding(
                        get: { state.viewOptions.routing },
                        set: { viewModel.runSQLDDLAction("setViewOption", payload: ["routing": $0]) }
                    )) {
                        Text("Elbow").tag("orthogonal")
                        Text("Curved").tag("curved")
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 140)
                }
            }
        }

        SQLInspectorCard(title: "Local PG Docker Sandbox", theme: theme) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(viewModel.pgDockerStatus.containerRunning ? Color.green : (viewModel.pgDockerStatus.daemonRunning ? Color.orange : Color.red.opacity(0.85)))
                        .frame(width: 7, height: 7)
                    Text(viewModel.pgDockerStatus.containerRunning ? "Running (:\(viewModel.pgDockerConfig.port))" : (viewModel.pgDockerStatus.daemonRunning ? "Container Stopped" : "Docker Offline"))
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Button {
                        viewModel.refreshPGDockerStatus()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10))
                    }
                    .buttonStyle(.plain)
                    .help("Refresh Docker PostgreSQL status")
                }

                HStack(spacing: 6) {
                    Text("DB")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if viewModel.pgDockerStatus.databases.isEmpty {
                        TextField("sandbox", text: $viewModel.pgSelectedDatabase)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11, design: .monospaced))
                    } else {
                        Picker("Database", selection: $viewModel.pgSelectedDatabase) {
                            ForEach(viewModel.pgDockerStatus.databases, id: \.self) { db in
                                Text(db).tag(db)
                            }
                        }
                        .labelsHidden()
                    }
                }

                HStack(spacing: 6) {
                    if !viewModel.pgDockerStatus.containerRunning {
                        Button(viewModel.pgDockerStatus.daemonRunning ? "Start PG" : "Launch Docker") {
                            if viewModel.pgDockerStatus.daemonRunning {
                                viewModel.startPGDocker()
                            } else {
                                viewModel.openDockerDesktop()
                            }
                        }
                        .controlSize(.small)
                        .frame(maxWidth: .infinity)
                    }
                    Button {
                        viewModel.runActiveSQLInPGDocker(freshDatabase: false)
                    } label: {
                        Label("Run SQL", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(viewModel.isRunningPGQuery)
                }

                HStack(spacing: 6) {
                    Button("Load Fresh DB") {
                        viewModel.runActiveSQLInPGDocker(freshDatabase: true)
                    }
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
                    .disabled(viewModel.isRunningPGQuery)

                    Button("Import EF…") {
                        viewModel.importEFMigrationsPanel()
                    }
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
                }

                if !viewModel.localPGProfiles.isEmpty {
                    Menu {
                        ForEach(viewModel.localPGProfiles) { profile in
                            Button("\(profile.name) (→ \(profile.database))") {
                                viewModel.importEFMigrationProfile(profile)
                            }
                        }
                    } label: {
                        Label("Local Migration Profiles (\(viewModel.localPGProfiles.count))", systemImage: "tray.full")
                            .font(.caption)
                    }
                    .controlSize(.small)
                }
            }
            .onAppear {
                viewModel.reloadLocalPGProfiles()
                viewModel.refreshPGDockerStatus()
            }
        }

        SQLInspectorCard(title: "Interop & Export", theme: theme) {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    viewModel.runSQLDDLAction("openPlantUMLER")
                } label: {
                    Label("Open as PlantUML ER Diagram", systemImage: "point.3.connected.trianglepath.dotted")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.small)
                .disabled(state.tableCount == 0)

                HStack(spacing: 8) {
                    Button("Copy SQL (\(state.dialect.shortLabel))") {
                        viewModel.copyFormattedSQLToClipboard(dialect: state.dialect)
                    }
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)

                    Button("Copy DBML") {
                        viewModel.copyFormattedDBMLToClipboard()
                    }
                    .controlSize(.small)
                    .frame(maxWidth: .infinity)
                }
            }
        }

        SQLInspectorCard(title: "Schema Summary", theme: theme) {
            VStack(alignment: .leading, spacing: 5) {
                summaryRow("Tables", value: "\(state.tableCount)")
                summaryRow("Relations", value: "\(state.relationCount)")
                summaryRow("Enums", value: "\(state.enumCount)")
                summaryRow("Dialect", value: state.dialect.displayName)
                if viewModel.diagramPixelSize != .zero {
                    summaryRow("Canvas", value: "\(Int(viewModel.diagramPixelSize.width)) × \(Int(viewModel.diagramPixelSize.height)) px")
                }
            }
        }
    }

    // MARK: - Table Inspector (Visual Column / Index / FK Builder)

    @ViewBuilder
    private func tableInspectorContent(_ table: SQLDDLInspectorState.TableDetail) -> some View {
        SQLInspectorCard(title: "Table Properties", theme: theme) {
            VStack(alignment: .leading, spacing: 8) {
                SQLCommitTextField(label: "Name", value: table.name) { next in
                    viewModel.runSQLDDLAction("updateTable", payload: ["key": table.key, "name": next])
                }

                HStack(spacing: 8) {
                    SQLCommitTextField(label: "Schema", value: table.schema, placeholder: "public") { next in
                        viewModel.runSQLDDLAction("updateTable", payload: ["key": table.key, "schema": next])
                    }
                    SQLCommitTextField(label: "Group", value: table.group, placeholder: "Domain") { next in
                        viewModel.runSQLDDLAction("updateTable", payload: ["key": table.key, "group": next])
                    }
                }

                SQLCommitTextField(label: "Comment", value: table.note, placeholder: "Table description") { next in
                    viewModel.runSQLDDLAction("updateTable", payload: ["key": table.key, "note": next])
                }

                // Header color palette
                HStack(spacing: 6) {
                    Text("Color")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    ForEach(colorPalette, id: \.self) { hex in
                        let isSelected = table.color.caseInsensitiveCompare(hex) == .orderedSame
                        Button {
                            viewModel.runSQLDDLAction("updateTable", payload: ["key": table.key, "color": hex])
                        } label: {
                            Circle()
                                .fill(ColorHelpers.color(fromHex: hex))
                                .frame(width: 15, height: 15)
                                .overlay(
                                    Circle().stroke(isSelected ? theme.primaryText : Color.clear, lineWidth: 2)
                                )
                        }
                        .buttonStyle(.plain)
                        .pointingHandCursor()
                    }
                }

                HStack(spacing: 8) {
                    Toggle("Collapsed", isOn: Binding(
                        get: { table.collapsed },
                        set: { viewModel.runSQLDDLAction("updateTable", payload: ["key": table.key, "collapsed": $0]) }
                    ))
                    .toggleStyle(.checkbox)
                    .font(.caption)

                    Spacer()

                    Button("Go to Code") {
                        viewModel.navigateToSourceLine(table.line, label: table.name)
                    }
                    .controlSize(.mini)

                    Button(role: .destructive) {
                        viewModel.runSQLDDLAction("deleteSelected")
                    } label: {
                        Image(systemName: "trash")
                    }
                    .controlSize(.mini)
                    .help("Delete Table")
                }
            }
        }

        SQLInspectorCard(title: "Columns (\(table.columns.count))", theme: theme) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Button {
                        viewModel.runSQLDDLAction("addColumn", payload: [
                            "tableKey": table.key,
                            "name": "column_\(table.columns.count + 1)",
                            "type": state.dialect.commonTypes.first(where: { $0.lowercased().contains("char") || $0 == "TEXT" }) ?? "varchar(255)",
                            "notNull": true
                        ])
                    } label: {
                        Label("Add Column", systemImage: "plus")
                    }
                    .controlSize(.small)

                    Button {
                        let prefill = "\(table.name)\n  new_col varchar(120) nn\n"
                        viewModel.runSQLDDLAction("openComposer", payload: ["prefill": prefill])
                    } label: {
                        Label("Quick Add…", systemImage: "bolt.fill")
                    }
                    .controlSize(.small)

                    Spacer()
                }

                ForEach(table.columns) { col in
                    SQLColumnEditorRow(
                        tableKey: table.key,
                        column: col,
                        totalColumns: table.columns.count,
                        availableTypes: state.dialect.commonTypes + state.allEnums,
                        theme: theme,
                        onAction: { action, payload in
                            viewModel.runSQLDDLAction(action, payload: payload)
                        }
                    )
                }
            }
        }

        SQLInspectorCard(title: "Indexes (\(table.indexes.count))", theme: theme) {
            VStack(alignment: .leading, spacing: 8) {
                if table.indexes.isEmpty {
                    Text("No custom indexes yet.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(table.indexes) { idx in
                        HStack(spacing: 6) {
                            Text(idx.unique ? "UQ" : "IX")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .padding(.horizontal, 4)
                                .padding(.vertical, 1.5)
                                .background((idx.unique ? Color.purple : theme.accent).opacity(0.18))
                                .foregroundStyle(idx.unique ? Color.purple : theme.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 3))
                            VStack(alignment: .leading, spacing: 1) {
                                Text("(\(idx.columns.joined(separator: ", ")))")
                                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                                    .lineLimit(1)
                                Text(idx.name)
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Button {
                                viewModel.runSQLDDLAction("deleteIndex", payload: ["tableKey": table.key, "index": idx.index])
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Divider()

                HStack(spacing: 6) {
                    TextField("col1, col2", text: $newIndexColumns)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11, design: .monospaced))

                    Menu {
                        ForEach(table.columns) { c in
                            Button(c.name) {
                                if newIndexColumns.trimmingCharacters(in: .whitespaces).isEmpty {
                                    newIndexColumns = c.name
                                } else {
                                    newIndexColumns += ", \(c.name)"
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "plus.circle")
                            .font(.system(size: 12))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help("Pick column to add to index")
                }

                HStack {
                    Toggle("Unique", isOn: $newIndexUnique)
                        .toggleStyle(.checkbox)
                        .font(.caption)
                    Spacer()
                    Button("Add Index") {
                        let cols = newIndexColumns
                            .split(separator: ",")
                            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty }
                        guard !cols.isEmpty else { return }
                        viewModel.runSQLDDLAction("addIndex", payload: [
                            "tableKey": table.key,
                            "columns": cols,
                            "unique": newIndexUnique
                        ])
                        newIndexColumns = ""
                        newIndexUnique = false
                    }
                    .controlSize(.small)
                    .disabled(newIndexColumns.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }

        SQLInspectorCard(title: "Foreign Keys", theme: theme) {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    viewModel.runSQLDDLAction("openFKWizard", payload: ["fromTable": table.schema.isEmpty ? table.name : "\(table.schema).\(table.name)"])
                } label: {
                    Label("Add Foreign Key…", systemImage: "link.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.small)

                ForEach(table.outgoingRelations) { rel in
                    Button {
                        viewModel.runSQLDDLAction("selectRelation", payload: ["id": rel.id])
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.right")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(theme.accent)
                            Text("\(rel.fromColumns.joined(separator: ",")) → \(rel.otherTable)")
                                .font(.system(size: 11, design: .monospaced))
                                .lineLimit(1)
                            Spacer()
                            Text(rel.cardinality)
                                .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }

                ForEach(table.incomingRelations) { rel in
                    Button {
                        viewModel.runSQLDDLAction("selectRelation", payload: ["id": rel.id])
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.left")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.secondary)
                            Text("\(rel.otherTable).\(rel.fromColumns.joined(separator: ","))")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Spacer()
                            Text(rel.cardinality)
                                .font(.system(size: 9.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Relation Inspector

    @ViewBuilder
    private func relationInspectorContent(_ rel: SQLDDLInspectorState.RelationDetail) -> some View {
        SQLInspectorCard(title: "Relationship Details", theme: theme) {
            VStack(alignment: .leading, spacing: 10) {
                Text("\(rel.fromTable)(\(rel.fromColumns.joined(separator: ", "))) → \(rel.toTable)(\(rel.toColumns.joined(separator: ", ")))")
                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.accent)

                SQLCommitTextField(label: "Constraint", value: rel.name, placeholder: "fk_name") { next in
                    viewModel.runSQLDDLAction("updateRelation", payload: ["id": rel.id, "name": next])
                }

                HStack {
                    Text("Cardinality")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("Cardinality", selection: Binding(
                        get: { rel.cardinality },
                        set: { viewModel.runSQLDDLAction("updateRelation", payload: ["id": rel.id, "cardinality": $0]) }
                    )) {
                        Text("N:1").tag("N:1")
                        Text("1:1").tag("1:1")
                        Text("1:N").tag("1:N")
                        Text("N:M").tag("N:M")
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 156)
                }

                HStack {
                    Text("ON DELETE")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("ON DELETE", selection: Binding(
                        get: { rel.onDelete },
                        set: { viewModel.runSQLDDLAction("updateRelation", payload: ["id": rel.id, "onDelete": $0]) }
                    )) {
                        ForEach(["NO ACTION", "CASCADE", "RESTRICT", "SET NULL"], id: \.self) { act in
                            Text(act).tag(act)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 132)
                }

                HStack {
                    Text("ON UPDATE")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Picker("ON UPDATE", selection: Binding(
                        get: { rel.onUpdate },
                        set: { viewModel.runSQLDDLAction("updateRelation", payload: ["id": rel.id, "onUpdate": $0]) }
                    )) {
                        ForEach(["NO ACTION", "CASCADE", "RESTRICT", "SET NULL"], id: \.self) { act in
                            Text(act).tag(act)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 132)
                }

                Button(role: .destructive) {
                    viewModel.runSQLDDLAction("deleteRelation", payload: ["id": rel.id])
                } label: {
                    Label("Delete Relationship", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.small)
            }
        }
    }

    // MARK: - Enum Inspector

    @ViewBuilder
    private func enumInspectorContent(_ en: SQLDDLInspectorState.EnumDetail) -> some View {
        SQLInspectorCard(title: "Enum Type", theme: theme) {
            VStack(alignment: .leading, spacing: 10) {
                SQLCommitTextField(label: "Name", value: en.name) { next in
                    viewModel.runSQLDDLAction("updateEnum", payload: ["key": en.key, "name": next])
                }

                SQLCommitTextField(
                    label: "Values",
                    value: en.values.joined(separator: ", "),
                    placeholder: "DRAFT, ACTIVE, ARCHIVED"
                ) { next in
                    let parsed = next
                        .split(separator: ",")
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    if !parsed.isEmpty {
                        viewModel.runSQLDDLAction("updateEnum", payload: ["key": en.key, "values": parsed])
                    }
                }

                Button(role: .destructive) {
                    viewModel.runSQLDDLAction("deleteSelected")
                } label: {
                    Label("Delete Enum", systemImage: "trash")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.small)
            }
        }
    }

    private func summaryRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption.weight(.medium))
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }
}

private struct SQLInspectorCard<Content: View>: View {
    let title: String
    let theme: StudioThemeColors
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .tracking(0.6)
                .foregroundStyle(theme.tertiaryText)
            content()
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.cardBackground)
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius + 2))
        .overlay(
            RoundedRectangle(cornerRadius: theme.cornerRadius + 2)
                .stroke(theme.hairline, lineWidth: 1)
        )
    }
}

private struct SQLCommitTextField: View {
    let label: String
    let value: String
    var placeholder: String = ""
    let onCommit: (String) -> Void

    @State private var draft: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            TextField(placeholder.isEmpty ? label : placeholder, text: $draft)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11.5, design: .monospaced))
                .focused($isFocused)
                .onSubmit { commit() }
                .onChange(of: isFocused) { _, focused in
                    if !focused { commit() }
                }
        }
        .onAppear { draft = value }
        .onChange(of: value) { _, next in
            if !isFocused { draft = next }
        }
    }

    private func commit() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != value {
            onCommit(trimmed)
        }
    }
}

private struct SQLColumnEditorRow: View {
    let tableKey: String
    let column: SQLDDLInspectorState.ColumnInfo
    let totalColumns: Int
    let availableTypes: [String]
    let theme: StudioThemeColors
    let onAction: (String, [String: Any]) -> Void

    @State private var nameDraft: String = ""
    @State private var typeDraft: String = ""
    @State private var defaultDraft: String = ""
    @FocusState private var focusedField: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                TextField("column", text: $nameDraft)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, weight: column.pk ? .semibold : .regular, design: .monospaced))
                    .focused($focusedField, equals: "name")
                    .onSubmit { commitName() }

                TextField("type", text: $typeDraft)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 11, design: .monospaced))
                    .frame(width: 96)
                    .focused($focusedField, equals: "type")
                    .onSubmit { commitType() }

                Menu {
                    ForEach(availableTypes, id: \.self) { t in
                        Button(t) {
                            typeDraft = t
                            onAction("updateColumn", ["tableKey": tableKey, "index": column.index, "type": t])
                        }
                    }
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .frame(width: 14, height: 18)
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Pick column data type")
            }

            HStack(spacing: 4) {
                flagPill("PK", active: column.pk, color: .orange) {
                    onAction("updateColumn", ["tableKey": tableKey, "index": column.index, "pk": !column.pk])
                }
                flagPill("NN", active: column.notNull, color: .blue) {
                    onAction("updateColumn", ["tableKey": tableKey, "index": column.index, "notNull": !column.notNull])
                }
                flagPill("UQ", active: column.unique, color: .purple) {
                    onAction("updateColumn", ["tableKey": tableKey, "index": column.index, "unique": !column.unique])
                }
                flagPill("AI", active: column.increment, color: .teal) {
                    onAction("updateColumn", ["tableKey": tableKey, "index": column.index, "increment": !column.increment])
                }

                TextField("default", text: $defaultDraft)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 10, design: .monospaced))
                    .focused($focusedField, equals: "default")
                    .onSubmit { commitDefault() }

                if column.index > 0 {
                    Button {
                        onAction("moveColumn", ["tableKey": tableKey, "index": column.index, "delta": -1])
                    } label: {
                        Image(systemName: "chevron.up").font(.system(size: 9))
                    }
                    .buttonStyle(.plain)
                }

                if column.index < totalColumns - 1 {
                    Button {
                        onAction("moveColumn", ["tableKey": tableKey, "index": column.index, "delta": 1])
                    } label: {
                        Image(systemName: "chevron.down").font(.system(size: 9))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    onAction("deleteColumn", ["tableKey": tableKey, "index": column.index])
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Delete column")
            }
        }
        .padding(7)
        .background(theme.controlBackground.opacity(0.65))
        .clipShape(RoundedRectangle(cornerRadius: theme.cornerRadius))
        .onAppear { syncDrafts() }
        .onChange(of: column) { _, _ in
            if focusedField == nil { syncDrafts() }
        }
        .onChange(of: focusedField) { old, next in
            if old == "name" && next != "name" { commitName() }
            if old == "type" && next != "type" { commitType() }
            if old == "default" && next != "default" { commitDefault() }
        }
    }

    private func syncDrafts() {
        nameDraft = column.name
        typeDraft = column.type
        defaultDraft = column.defaultValue
    }

    private func commitName() {
        let trimmed = nameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && trimmed != column.name {
            onAction("updateColumn", ["tableKey": tableKey, "index": column.index, "name": trimmed])
        }
    }

    private func commitType() {
        let trimmed = typeDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && trimmed != column.type {
            onAction("updateColumn", ["tableKey": tableKey, "index": column.index, "type": trimmed])
        }
    }

    private func commitDefault() {
        let trimmed = defaultDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed != column.defaultValue {
            onAction("updateColumn", ["tableKey": tableKey, "index": column.index, "defaultValue": trimmed])
        }
    }

    private func flagPill(_ title: String, active: Bool, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(active ? color.opacity(0.22) : Color.clear)
                .foregroundStyle(active ? color : theme.tertiaryText)
                .clipShape(RoundedRectangle(cornerRadius: 3))
                .overlay(
                    RoundedRectangle(cornerRadius: 3)
                        .stroke(active ? color.opacity(0.55) : theme.hairline, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .pointingHandCursor()
    }
}
