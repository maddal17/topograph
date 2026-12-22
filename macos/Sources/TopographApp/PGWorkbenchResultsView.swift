import AppKit
import SwiftUI
import TopographCore

struct PGSelectedCell: Equatable {
    let rowIndex: Int
    let columnIndex: Int
    let columnName: String
    let rawValue: String
}

struct PGWorkbenchResultsView: View {
    @ObservedObject var viewModel: StudioViewModel
    var showDismissButton: Bool = false

    @Environment(\.colorScheme) private var colorScheme
    @State private var filterText: String = ""
    @State private var isValueInspectorVisible: Bool = false
    @State private var selectedCell: PGSelectedCell?
    @State private var sortColumnIndex: Int?
    @State private var sortAscending: Bool = true

    private var theme: StudioThemeColors {
        StudioThemeColors.palette(for: viewModel.appearanceTheme, colorScheme: colorScheme)
    }

    private var filteredAndSortedRows: (rows: [[String]], originalIndices: [Int]) {
        guard let res = viewModel.pgQueryResult, !res.columns.isEmpty else {
            return ([], [])
        }
        let q = filterText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var pairs: [(origIdx: Int, row: [String])] = res.rows.enumerated().compactMap { idx, row in
            if q.isEmpty { return (idx, row) }
            let hit = row.contains { cell in
                let text = (cell == PGDockerRunner.nullSentinel) ? "null" : cell
                return text.lowercased().contains(q)
            }
            return hit ? (idx, row) : nil
        }

        if let sIdx = sortColumnIndex, sIdx >= 0, sIdx < res.columns.count {
            pairs.sort { a, b in
                let av = sIdx < a.row.count ? a.row[sIdx] : PGDockerRunner.nullSentinel
                let bv = sIdx < b.row.count ? b.row[sIdx] : PGDockerRunner.nullSentinel
                let aNull = av == PGDockerRunner.nullSentinel
                let bNull = bv == PGDockerRunner.nullSentinel
                if aNull != bNull { return !aNull } // NULLs last
                if let ad = Double(av), let bd = Double(bv) {
                    return sortAscending ? ad < bd : ad > bd
                }
                let cmp = av.localizedCaseInsensitiveCompare(bv)
                return sortAscending ? cmp == .orderedAscending : cmp == .orderedDescending
            }
        }
        return (pairs.map(\.row), pairs.map(\.origIdx))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerBar
            Divider()

            if viewModel.isRunningPGQuery {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Executing SQL against \(viewModel.pgSelectedDatabase)…")
                        .font(.caption)
                        .foregroundStyle(theme.secondaryText)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                switch viewModel.pgResultsTab {
                case .data:
                    dataTabBody
                case .output:
                    outputTabBody
                case .history:
                    historyTabBody
                }
            }
        }
        .background(theme.windowBackground)
        .onChange(of: viewModel.pgQueryResult?.database) { _, _ in
            sortColumnIndex = nil
            selectedCell = nil
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            // Tab pills
            HStack(spacing: 2) {
                ForEach(PGResultsTab.allCases) { tab in
                    let active = viewModel.pgResultsTab == tab
                    Button {
                        viewModel.pgResultsTab = tab
                    } label: {
                        HStack(spacing: 4) {
                            Text(tab.rawValue)
                                .font(.system(size: 11, weight: active ? .semibold : .medium))
                            if tab == .history && !viewModel.pgQueryHistory.isEmpty {
                                Text("\(viewModel.pgQueryHistory.count)")
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(theme.secondaryText)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(active ? theme.accent.opacity(0.16) : Color.clear)
                        .foregroundStyle(active ? theme.accent : theme.secondaryText)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider().frame(height: 14)

            if let res = viewModel.pgQueryResult {
                Circle()
                    .fill(res.succeeded ? Color.green : Color.red)
                    .frame(width: 7, height: 7)
                Text(res.database.isEmpty ? viewModel.pgSelectedDatabase : res.database)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(theme.primaryText)
                Text("\(res.durationMs) ms")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)
                if !res.columns.isEmpty {
                    let visible = filteredAndSortedRows.rows.count
                    Text(visible == res.rowCount ? "\(res.rowCount) row(s)" : "\(visible)/\(res.rowCount) rows")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(theme.secondaryText)
                }
            } else {
                Text("DB: \(viewModel.pgSelectedDatabase)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(theme.secondaryText)
            }

            Spacer(minLength: 8)

            if viewModel.pgResultsTab == .data, let res = viewModel.pgQueryResult, !res.columns.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "line.3.horizontal.decrease.circle")
                        .font(.system(size: 10.5))
                        .foregroundStyle(theme.secondaryText)
                    TextField("Filter rows…", text: $filterText)
                        .textFieldStyle(.plain)
                        .font(.system(size: 11))
                        .frame(width: 130)
                    if !filterText.isEmpty {
                        Button {
                            filterText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 9.5))
                                .foregroundStyle(theme.secondaryText)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(theme.controlBackground)
                .clipShape(RoundedRectangle(cornerRadius: 4))

                Menu {
                    Button("Copy CSV") { viewModel.copyPGResultAsCSV() }
                    Button("Copy JSON") { viewModel.copyPGResultAsJSON() }
                    Button("Copy Markdown Table") { viewModel.copyPGResultAsMarkdown() }
                    Divider()
                    Button("Save CSV…") { viewModel.exportPGResultToFile(asJSON: false) }
                    Button("Save JSON…") { viewModel.exportPGResultToFile(asJSON: true) }
                } label: {
                    Label("Export", systemImage: "square.and.arrow.up")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .controlSize(.mini)
                .menuStyle(.borderlessButton)
                .fixedSize()

                Button {
                    isValueInspectorVisible.toggle()
                } label: {
                    Image(systemName: "sidebar.right")
                        .font(.system(size: 11))
                        .foregroundStyle(isValueInspectorVisible ? theme.accent : theme.secondaryText)
                }
                .buttonStyle(.plain)
                .help("Toggle Cell / JSONB Value Inspector")
            }

            if showDismissButton {
                Button {
                    viewModel.dismissPGResultsDrawer()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(theme.secondaryText)
                }
                .buttonStyle(.plain)
                .help("Close Results Drawer")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(theme.cardHeaderBackground)
    }

    @ViewBuilder
    private var dataTabBody: some View {
        if let res = viewModel.pgQueryResult, res.succeeded, !res.columns.isEmpty {
            let processed = filteredAndSortedRows
            HStack(spacing: 0) {
                PGNativeDataTableView(
                    columns: res.columns,
                    rows: processed.rows,
                    isDark: theme.isDark,
                    sortColumnIndex: sortColumnIndex,
                    sortAscending: sortAscending,
                    onSortRequested: { colIdx in
                        if sortColumnIndex == colIdx {
                            sortAscending.toggle()
                        } else {
                            sortColumnIndex = colIdx
                            sortAscending = true
                        }
                    },
                    onCellSelected: { cell in
                        selectedCell = cell
                    },
                    onCellDoubleClicked: { cell in
                        selectedCell = cell
                        isValueInspectorVisible = true
                    },
                    onCopyText: { text, label in
                        viewModel.copyTextWithStatus(text, label: label)
                    }
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if isValueInspectorVisible {
                    Divider()
                    valueInspectorPane
                        .frame(width: 280)
                }
            }
        } else if let res = viewModel.pgQueryResult, !res.succeeded {
            outputTabBody
        } else {
            VStack(spacing: 6) {
                Image(systemName: "tablecells")
                    .font(.system(size: 22))
                    .foregroundStyle(theme.secondaryText.opacity(0.55))
                Text(viewModel.pgQueryResult == nil ? "Run a query (⌘↩) or preview a table from the Database Navigator" : "Statement succeeded with no result rows (see Output tab).")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var valueInspectorPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(selectedCell?.columnName ?? "Value Inspector")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .lineLimit(1)
                Spacer()
                if let cell = selectedCell {
                    Text("Row \(cell.rowIndex + 1)")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(theme.secondaryText)
                    Button {
                        let copyVal = cell.rawValue == PGDockerRunner.nullSentinel ? "NULL" : cell.rawValue
                        viewModel.copyTextWithStatus(copyVal, label: cell.columnName)
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 10))
                    }
                    .buttonStyle(.plain)
                    .help("Copy Value")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(theme.toolbarBackground)

            Divider()

            if let cell = selectedCell {
                let isNull = cell.rawValue == PGDockerRunner.nullSentinel
                let display = formattedInspectorValue(cell.rawValue)
                ScrollView {
                    Text(isNull ? "NULL" : display.text)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(isNull ? theme.secondaryText : theme.primaryText)
                        .italic(isNull)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(10)
                }
                Divider()
                HStack {
                    Text(display.isJSON ? "JSONB (pretty)" : (isNull ? "NULL" : "\(cell.rawValue.count) chars"))
                        .font(.system(size: 9.5, design: .monospaced))
                        .foregroundStyle(theme.secondaryText)
                    Spacer()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
            } else {
                Text("Select any cell to inspect its full text or formatted JSONB.")
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .background(theme.inspectorBackground)
    }

    private func formattedInspectorValue(_ raw: String) -> (text: String, isJSON: Bool) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) || (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")),
           let pretty = try? JSONDataFormatter.prettyPrintJSON(trimmed, sortedKeys: false) {
            return (pretty, true)
        }
        return (raw, false)
    }

    @ViewBuilder
    private var outputTabBody: some View {
        if let res = viewModel.pgQueryResult {
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if !res.succeeded {
                        HStack(spacing: 8) {
                            Image(systemName: "xmark.octagon.fill")
                                .foregroundStyle(.red)
                            Text("Execution Failed")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.red)
                            Spacer()
                            if let line = res.errorLine {
                                Button("Jump to Line \(line)") {
                                    viewModel.jumpToLineTrigger = (line, UUID())
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.mini)
                            }
                        }
                        Text(res.errorMessage ?? "PostgreSQL execution failed.")
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.red)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        Text(res.columns.isEmpty ? "Completed in \(res.durationMs) ms." : "Returned \(res.rowCount) row(s) in \(res.durationMs) ms.")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(theme.primaryText)
                    }
                    if !res.notices.isEmpty {
                        Text(res.notices.joined(separator: "\n"))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(theme.secondaryText)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(12)
            }
        } else {
            Text("No output yet.")
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private var historyTabBody: some View {
        if viewModel.pgQueryHistory.isEmpty {
            Text("Executed queries will appear here for quick re-run.")
                .font(.caption)
                .foregroundStyle(theme.secondaryText)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 1) {
                    ForEach(viewModel.pgQueryHistory) { item in
                        HStack(spacing: 8) {
                            Circle()
                                .fill(item.succeeded ? Color.green : Color.red)
                                .frame(width: 6, height: 6)
                            Text(item.database)
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundStyle(theme.accent)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(theme.accent.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 3))

                            Text(item.sql.replacingOccurrences(of: "\n", with: " "))
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(theme.primaryText)
                                .lineLimit(1)
                                .truncationMode(.tail)

                            Spacer(minLength: 6)

                            Text("\(item.durationMs)ms")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(theme.secondaryText)
                            if item.succeeded {
                                Text("\(item.rowCount)r")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(theme.secondaryText)
                            }

                            Button("Open") {
                                viewModel.loadQueryFromHistory(item, autoRun: false)
                            }
                            .controlSize(.mini)
                            .buttonStyle(.bordered)

                            Button {
                                viewModel.loadQueryFromHistory(item, autoRun: true)
                            } label: {
                                Image(systemName: "play.fill")
                                    .font(.system(size: 9))
                            }
                            .controlSize(.mini)
                            .buttonStyle(.borderedProminent)
                            .help("Re-run query")
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(theme.cardBackground.opacity(0.5))
                    }
                }
            }
        }
    }
}

// MARK: - Native AppKit NSTableView (Sortable, Resizable, Fast)

struct PGNativeDataTableView: NSViewRepresentable {
    var columns: [String]
    var rows: [[String]]
    var isDark: Bool
    var sortColumnIndex: Int?
    var sortAscending: Bool
    var onSortRequested: (Int) -> Void
    var onCellSelected: (PGSelectedCell) -> Void
    var onCellDoubleClicked: (PGSelectedCell) -> Void
    var onCopyText: (String, String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = true

        let table = NSTableView()
        table.usesAlternatingRowBackgroundColors = true
        table.gridStyleMask = [.solidVerticalGridLineMask, .solidHorizontalGridLineMask]
        table.rowHeight = 22
        table.intercellSpacing = NSSize(width: 6, height: 1)
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.allowsColumnResizing = true
        table.allowsColumnReordering = false
        table.allowsMultipleSelection = false
        table.delegate = context.coordinator
        table.dataSource = context.coordinator
        table.target = context.coordinator
        table.action = #selector(Coordinator.handleSingleClick)
        table.doubleAction = #selector(Coordinator.handleDoubleClick)

        let menu = NSMenu()
        menu.delegate = context.coordinator
        table.menu = menu

        scroll.documentView = table
        context.coordinator.tableView = table
        context.coordinator.rebuildColumns(columns: columns, rows: rows)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let table = context.coordinator.tableView else { return }

        if context.coordinator.lastColumns != columns {
            context.coordinator.rebuildColumns(columns: columns, rows: rows)
        } else if context.coordinator.lastSortIndex != sortColumnIndex || context.coordinator.lastSortAscending != sortAscending {
            context.coordinator.updateHeaderTitles()
        }
        context.coordinator.lastSortIndex = sortColumnIndex
        context.coordinator.lastSortAscending = sortAscending
        table.reloadData()
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        var parent: PGNativeDataTableView
        weak var tableView: NSTableView?
        var lastColumns: [String] = []
        var lastSortIndex: Int?
        var lastSortAscending: Bool = true
        var numericColumns: Set<Int> = []

        init(parent: PGNativeDataTableView) {
            self.parent = parent
        }

        func rebuildColumns(columns: [String], rows: [[String]]) {
            guard let table = tableView else { return }
            lastColumns = columns
            for existing in Array(table.tableColumns) {
                table.removeTableColumn(existing)
            }

            // Detect numeric columns for right alignment
            numericColumns.removeAll()
            for colIdx in columns.indices {
                let sample = rows.prefix(40).compactMap { r -> String? in
                    guard colIdx < r.count, r[colIdx] != PGDockerRunner.nullSentinel, !r[colIdx].isEmpty else { return nil }
                    return r[colIdx]
                }
                if !sample.isEmpty && sample.allSatisfy({ Double($0) != nil }) {
                    numericColumns.insert(colIdx)
                }
            }

            // Pinned row number column
            let rowNumCol = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("__rownum__"))
            rowNumCol.title = "#"
            rowNumCol.width = max(36, CGFloat(String(max(1, rows.count)).count * 8 + 16))
            rowNumCol.minWidth = 34
            rowNumCol.maxWidth = 80
            table.addTableColumn(rowNumCol)

            for (idx, colName) in columns.enumerated() {
                let col = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("col_\(idx)"))
                col.title = headerTitle(for: colName, index: idx)
                let sampleMaxLen = rows.prefix(60).reduce(colName.count) { acc, row in
                    guard idx < row.count else { return acc }
                    let raw = row[idx] == PGDockerRunner.nullSentinel ? "NULL" : row[idx]
                    return max(acc, min(raw.count, 44))
                }
                col.width = min(max(CGFloat(sampleMaxLen * 7 + 22), 75), 340)
                col.minWidth = 55
                col.maxWidth = 900
                col.resizingMask = .userResizingMask
                table.addTableColumn(col)
            }
        }

        func updateHeaderTitles() {
            guard let table = tableView else { return }
            for (idx, colName) in lastColumns.enumerated() {
                if let col = table.tableColumn(withIdentifier: NSUserInterfaceItemIdentifier("col_\(idx)")) {
                    col.title = headerTitle(for: colName, index: idx)
                }
            }
        }

        private func headerTitle(for name: String, index: Int) -> String {
            guard parent.sortColumnIndex == index else { return name }
            return "\(name) \(parent.sortAscending ? "▲" : "▼")"
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            parent.rows.count
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard let id = tableColumn?.identifier.rawValue else { return nil }
            let isRowNum = id == "__rownum__"
            let cellID = NSUserInterfaceItemIdentifier(isRowNum ? "pg_num_cell" : "pg_data_cell")
            let tf: NSTextField
            if let reused = tableView.makeView(withIdentifier: cellID, owner: nil) as? NSTextField {
                tf = reused
            } else {
                tf = NSTextField(labelWithString: "")
                tf.identifier = cellID
                tf.lineBreakMode = .byTruncatingTail
                tf.cell?.truncatesLastVisibleLine = true
                tf.isEditable = false
                tf.isSelectable = false
            }

            if isRowNum {
                tf.font = .monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)
                tf.textColor = .secondaryLabelColor
                tf.alignment = .right
                tf.stringValue = "\(row + 1)"
                return tf
            }

            guard let colIdx = Int(id.replacingOccurrences(of: "col_", with: "")),
                  row < parent.rows.count else { return tf }
            let rowData = parent.rows[row]
            let raw = colIdx < rowData.count ? rowData[colIdx] : PGDockerRunner.nullSentinel
            let isNull = raw == PGDockerRunner.nullSentinel

            if isNull {
                tf.font = NSFont(name: "Menlo-Italic", size: 11) ?? .monospacedSystemFont(ofSize: 11, weight: .regular)
                tf.textColor = .tertiaryLabelColor
                tf.alignment = .left
                tf.stringValue = "NULL"
            } else {
                tf.font = .monospacedSystemFont(ofSize: 11.2, weight: .regular)
                tf.textColor = .labelColor
                tf.alignment = numericColumns.contains(colIdx) ? .right : .left
                tf.stringValue = raw.replacingOccurrences(of: "\n", with: " ↵ ")
            }
            return tf
        }

        func tableView(_ tableView: NSTableView, didClick tableColumn: NSTableColumn) {
            let id = tableColumn.identifier.rawValue
            guard id.hasPrefix("col_"), let colIdx = Int(id.replacingOccurrences(of: "col_", with: "")) else { return }
            parent.onSortRequested(colIdx)
        }

        private func currentCell(from tableView: NSTableView) -> PGSelectedCell? {
            let row = tableView.clickedRow >= 0 ? tableView.clickedRow : tableView.selectedRow
            let col = tableView.clickedColumn >= 1 ? tableView.clickedColumn - 1 : max(0, tableView.selectedColumn - 1)
            guard row >= 0, row < parent.rows.count, col >= 0, col < parent.columns.count else { return nil }
            let raw = col < parent.rows[row].count ? parent.rows[row][col] : PGDockerRunner.nullSentinel
            return PGSelectedCell(rowIndex: row, columnIndex: col, columnName: parent.columns[col], rawValue: raw)
        }

        @objc func handleSingleClick() {
            guard let table = tableView, let cell = currentCell(from: table) else { return }
            parent.onCellSelected(cell)
        }

        @objc func handleDoubleClick() {
            guard let table = tableView, let cell = currentCell(from: table) else { return }
            parent.onCellDoubleClicked(cell)
        }

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let table = tableView, let cell = currentCell(from: table) else { return }
            table.selectRowIndexes(IndexSet(integer: cell.rowIndex), byExtendingSelection: false)
            parent.onCellSelected(cell)

            let copyCell = NSMenuItem(title: "Copy Cell Value", action: #selector(copyCellAction), keyEquivalent: "")
            copyCell.target = self
            copyCell.representedObject = cell
            menu.addItem(copyCell)

            let copyRowJSON = NSMenuItem(title: "Copy Row as JSON", action: #selector(copyRowJSONAction), keyEquivalent: "")
            copyRowJSON.target = self
            copyRowJSON.representedObject = cell.rowIndex
            menu.addItem(copyRowJSON)

            let copyRowTSV = NSMenuItem(title: "Copy Row as TSV", action: #selector(copyRowTSVAction), keyEquivalent: "")
            copyRowTSV.target = self
            copyRowTSV.representedObject = cell.rowIndex
            menu.addItem(copyRowTSV)

            menu.addItem(.separator())

            let copyColName = NSMenuItem(title: "Copy Column Name (\(cell.columnName))", action: #selector(copyColumnNameAction), keyEquivalent: "")
            copyColName.target = self
            copyColName.representedObject = cell.columnName
            menu.addItem(copyColName)
        }

        @objc private func copyCellAction(_ sender: NSMenuItem) {
            guard let cell = sender.representedObject as? PGSelectedCell else { return }
            let val = cell.rawValue == PGDockerRunner.nullSentinel ? "NULL" : cell.rawValue
            parent.onCopyText(val, cell.columnName)
        }

        @objc private func copyRowJSONAction(_ sender: NSMenuItem) {
            guard let rowIdx = sender.representedObject as? Int, rowIdx < parent.rows.count else { return }
            let row = parent.rows[rowIdx]
            var dict: [String: Any] = [:]
            for (i, name) in parent.columns.enumerated() {
                let raw = i < row.count ? row[i] : PGDockerRunner.nullSentinel
                dict[name] = (raw == PGDockerRunner.nullSentinel) ? NSNull() : raw
            }
            if let data = try? JSONSerialization.data(withJSONObject: dict, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
               let str = String(data: data, encoding: .utf8) {
                parent.onCopyText(str, "row \(rowIdx + 1) as JSON")
            }
        }

        @objc private func copyRowTSVAction(_ sender: NSMenuItem) {
            guard let rowIdx = sender.representedObject as? Int, rowIdx < parent.rows.count else { return }
            let row = parent.rows[rowIdx]
            let line = parent.columns.indices.map { i in
                let raw = i < row.count ? row[i] : PGDockerRunner.nullSentinel
                return raw == PGDockerRunner.nullSentinel ? "NULL" : raw
            }.joined(separator: "\t")
            parent.onCopyText(line, "row \(rowIdx + 1) as TSV")
        }

        @objc private func copyColumnNameAction(_ sender: NSMenuItem) {
            guard let name = sender.representedObject as? String else { return }
            parent.onCopyText(name, "column name")
        }
    }
}
