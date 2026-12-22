import AppKit
import Foundation
import TopographCore

extension StudioViewModel {
    // MARK: - JSON / Adjacent Data Document Helpers

    public func attachJSONDataBridge(_ bridge: JSONDataBridge?) {
        self.jsonDataBridge = bridge
    }

    public func createBlankJSONDocument() {
        guard confirmDiscardUntitledIfDirty() else { return }
        syncActiveBufferDirtyState()
        clearNavigationHistory()
        let code = JSONDataSupport.blankJSON
        suggestedUntitledStem = "data"
        jsonDataFlavor = .json
        openGeneratedContent(code, stem: "data", preferredMode: .jsonData, status: "New JSON document (.json)")
    }

    public func createBlankHTTPDocument() {
        guard confirmDiscardUntitledIfDirty() else { return }
        syncActiveBufferDirtyState()
        clearNavigationHistory()
        let code = JSONDataSupport.starterHTTPRequests
        suggestedUntitledStem = "requests"
        jsonDataFlavor = .http
        openGeneratedContent(code, stem: "requests", preferredMode: .jsonData, status: "New HTTP Requests (.http)")
    }

    public func handleJSONDataRendered(flavor: StructuredDataFlavor, nodeCount: Int, durationMs: Int) {
        guard documentMode == .jsonData else { return }
        jsonDataFlavor = flavor
        jsonDataNodeCount = nodeCount
        renderDurationMs = durationMs
        syntaxError = nil
        engineErrorMessage = nil
        isRendering = false
    }

    public func handleJSONDataError(_ error: DiagramSyntaxError) {
        guard documentMode == .jsonData else { return }
        syntaxError = error
        isRendering = false
    }

    public func handleJSONDataCodeChanged(_ newCode: String, action: String) {
        guard documentMode == .jsonData else { return }
        if action == "convertToYAML" {
            jsonDataFlavor = .yaml
        } else if action == "convertToJSON" {
            jsonDataFlavor = .json
        }
        updateCodeFromEditor(newCode)
        showTransientStatus("Applied \(action)")
    }

    public func runJSONDataAction(_ action: String, argument: String? = nil) {
        guard documentMode == .jsonData else { return }
        jsonDataBridge?.runAction(action, argument: argument)
    }

    public func copyTextWithStatus(_ text: String, label: String) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        showTransientStatus("Copied \(label)")
    }

    func scheduleJSONDataPreviewRefresh(debounceNs: UInt64 = 180_000_000) {
        let snapshot = sourceCode
        let urlSnapshot = currentFileURL
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: debounceNs)
            guard let self, self.documentMode == .jsonData, self.sourceCode == snapshot else { return }
            let flavor = JSONDataSupport.detectFlavor(for: urlSnapshot, content: snapshot)
            self.jsonDataFlavor = flavor
            self.syntaxError = JSONDataValidator.validate(snapshot, url: urlSnapshot, flavor: flavor)
            self.webPreviewRevision &+= 1
        }
    }

    // MARK: - EF Core Migrations -> PostgreSQL DDL Copy Image

    public func importEFMigrationsPanel() {
        let panel = NSOpenPanel()
        panel.title = "Import EF Core Migrations / Snapshot to PostgreSQL DDL"
        panel.message = "Select a *ModelSnapshot.cs file or a Migrations folder containing snapshots or .sql scripts."
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = workspaceFolderURL

        if panel.runModal() == .OK, let url = panel.url {
            importEFMigrations(from: url, suggestedStem: url.deletingPathExtension().lastPathComponent)
        }
    }

    public func importEFMigrationProfile(_ profile: PGLocalMigrationProfile) {
        pgSelectedDatabase = profile.database
        importEFMigrations(from: profile.expandedSourceURL, suggestedStem: profile.database)
    }

    public func importEFMigrations(from url: URL, suggestedStem: String = "schema-copy") {
        guard confirmDiscardUntitledIfDirty() else { return }
        do {
            let result = try EFMigrationExtractor.extract(from: url, idempotent: true)
            sqlDDLSyntax = .sql
            sqlDDLDialect = .postgresql
            openGeneratedContent(
                result.sql,
                stem: suggestedStem,
                preferredMode: .sqlDDL,
                status: "Extracted \(result.tableCount) tables, \(result.relationCount) FKs, \(result.enumCount) enums from \(max(1, result.snapshotCount)) source(s)"
            )
            if !isDiagramVisible {
                isDiagramVisible = true
            }
            if !isTextVisible {
                isTextVisible = true
            }
        } catch {
            presentErrorAlert(title: "Migration Extraction Failed", message: error.localizedDescription)
        }
    }

    // MARK: - Local PostgreSQL Docker Sandbox & DBeaver Workbench

    public var activePGCatalog: PGDatabaseCatalog? {
        pgCatalogsByDatabase[pgSelectedDatabase]
    }

    public func createBlankSQLConsole() {
        guard confirmDiscardUntitledIfDirty() else { return }
        syncActiveBufferDirtyState()
        clearNavigationHistory()
        sqlDDLSyntax = .sql
        sqlDDLDialect = .postgresql
        sqlWorkbenchMode = .console
        openGeneratedContent(
            SQLDDLSupport.blankSQLConsole,
            stem: "query-console",
            preferredMode: .sqlDDL,
            status: "New SQL Query Console (⌘↩ Run Statement, ⇧⌘↩ Run Script)"
        )
        sqlWorkbenchMode = .console
        isTextVisible = true
        isDiagramVisible = true
        isInspectorVisible = false
        sidebarTab = .database
        isSidebarVisible = true
        refreshPGDockerStatus()
    }

    public func selectPGDatabase(_ db: String) {
        let trimmed = db.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        pgSelectedDatabase = trimmed
        if pgDockerStatus.containerRunning {
            refreshPGCatalog(for: trimmed, force: false)
        }
    }

    public func refreshPGCatalog(for database: String? = nil, force: Bool = false) {
        let db = (database?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? pgSelectedDatabase
        guard !db.isEmpty else { return }
        if !force && pgCatalogsByDatabase[db] != nil {
            return
        }
        let cfg = pgDockerConfig
        isLoadingPGCatalog = true
        Task { [weak self] in
            let res = await PGDockerRunner.introspectDatabase(db, config: cfg)
            guard let self else { return }
            self.isLoadingPGCatalog = false
            switch res {
            case .success(let catalog):
                self.pgCatalogsByDatabase[db] = catalog
            case .failure(let err):
                self.showTransientStatus("Schema load failed (\(db)): \(err.localizedDescription)", isWarning: true)
            }
        }
    }

    public func reloadLocalPGProfiles() {
        localPGProfiles = PGDockerRunner.loadLocalProfiles()
    }

    public func refreshPGDockerStatus() {
        let cfg = pgDockerConfig
        Task { [weak self] in
            let status = await PGDockerRunner.checkStatus(config: cfg)
            guard let self else { return }
            self.pgDockerStatus = status
            if !status.databases.isEmpty && !status.databases.contains(self.pgSelectedDatabase) {
                self.pgSelectedDatabase = status.databases.contains(cfg.database) ? cfg.database : status.databases[0]
            }
            if status.containerRunning {
                self.refreshPGCatalog(for: self.pgSelectedDatabase, force: false)
            }
        }
    }

    public func startPGDocker() {
        let cfg = pgDockerConfig
        isRunningPGQuery = true
        isPGResultsDrawerVisible = true
        pgResultsTab = .output
        showTransientStatus("Starting PostgreSQL Docker container…")
        Task { [weak self] in
            let res = await PGDockerRunner.startContainer(config: cfg)
            guard let self else { return }
            self.isRunningPGQuery = false
            self.showTransientStatus(res.message, isWarning: !res.ok)
            self.pgQueryResult = PGQueryResult(
                succeeded: res.ok,
                notices: res.ok ? [res.message] : [],
                errorMessage: res.ok ? nil : res.message,
                database: self.pgSelectedDatabase
            )
            self.refreshPGDockerStatus()
        }
    }

    public func stopPGDocker() {
        let cfg = pgDockerConfig
        showTransientStatus("Stopping PostgreSQL Docker container…")
        Task { [weak self] in
            let res = await PGDockerRunner.stopContainer(config: cfg)
            guard let self else { return }
            self.showTransientStatus(res.message, isWarning: !res.ok)
            if res.ok {
                self.pgCatalogsByDatabase.removeAll()
            }
            self.refreshPGDockerStatus()
        }
    }

    public func openDockerDesktop() {
        let appURL = URL(fileURLWithPath: "/Applications/Docker.app")
        if FileManager.default.fileExists(atPath: appURL.path) {
            NSWorkspace.shared.open(appURL)
            showTransientStatus("Launching Docker Desktop…")
        } else {
            showTransientStatus("Docker.app not found in /Applications", isWarning: true)
        }
    }

    public func runCurrentStatementInPGDocker(explain: Bool = false) {
        guard documentMode == .sqlDDL else {
            showTransientStatus("Open a SQL file to execute statements")
            return
        }
        let extracted = PGSQLStatementHelper.extractStatement(in: sourceCode, selectedRange: editorSelectedRange)
        guard !extracted.sql.isEmpty else {
            showTransientStatus("No SQL statement at cursor", isWarning: true)
            return
        }
        let sqlToRun = explain ? "EXPLAIN (ANALYZE, BUFFERS)\n\(extracted.sql)" : extracted.sql
        let lineOffset = explain ? extracted.startLine - 2 : extracted.startLine - 1
        executeAdHocSQL(sqlToRun, database: pgSelectedDatabase, lineOffset: max(0, lineOffset), recordHistory: true)
    }

    public func previewTableData(schema: String, table: String, database: String? = nil) {
        let db = database ?? pgSelectedDatabase
        pgSelectedDatabase = db
        let fq = "\(PGSQLStatementHelper.quoteIdent(schema)).\(PGSQLStatementHelper.quoteIdent(table))"
        let limit = max(1, min(pgPreviewRowLimit, 5000))
        let sql = "SELECT * FROM \(fq) LIMIT \(limit);"
        executeAdHocSQL(sql, database: db, lineOffset: 0, recordHistory: true)
    }

    public func countTableRows(schema: String, table: String, database: String? = nil) {
        let db = database ?? pgSelectedDatabase
        pgSelectedDatabase = db
        let fq = "\(PGSQLStatementHelper.quoteIdent(schema)).\(PGSQLStatementHelper.quoteIdent(table))"
        let sql = "SELECT count(*) AS row_count FROM \(fq);"
        executeAdHocSQL(sql, database: db, lineOffset: 0, recordHistory: true)
    }

    public func openTableSelectInNewConsole(table: PGTableNode, database: String) {
        guard confirmDiscardUntitledIfDirty() else { return }
        syncActiveBufferDirtyState()
        clearNavigationHistory()
        let colList = table.columns.isEmpty
            ? "  *"
            : table.columns.map { "  \(PGSQLStatementHelper.quoteIdent($0.name))" }.joined(separator: ",\n")
        let sql = """
        SELECT
        \(colList)
        FROM \(table.qualifiedName)
        LIMIT \(pgPreviewRowLimit);
        """
        pgSelectedDatabase = database
        sqlDDLSyntax = .sql
        sqlDDLDialect = .postgresql
        openGeneratedContent(sql, stem: table.name, preferredMode: .sqlDDL, status: "SELECT from \(table.displayQualifiedName)")
        sqlWorkbenchMode = .console
        isTextVisible = true
        isDiagramVisible = true
        isInspectorVisible = false
        executeAdHocSQL(sql, database: database, lineOffset: 0, recordHistory: true)
    }

    public func loadPGProfileIntoDocker(_ profile: PGLocalMigrationProfile, fresh: Bool = true) {
        let cfg = pgDockerConfig
        pgSelectedDatabase = profile.database
        isRunningPGQuery = true
        isPGResultsDrawerVisible = true
        pgResultsTab = .output
        showTransientStatus("Extracting & loading \(profile.name) into '\(profile.database)'…")
        Task { [weak self] in
            guard let self else { return }
            do {
                let extracted = try EFMigrationExtractor.extract(from: profile.expandedSourceURL, idempotent: true)
                let status = await PGDockerRunner.checkStatus(config: cfg)
                self.pgDockerStatus = status
                guard status.containerRunning else {
                    self.isRunningPGQuery = false
                    let msg = status.daemonRunning
                        ? "Container '\(cfg.containerName)' is stopped. Click Start first."
                        : "Docker daemon is not running. Launch Docker Desktop first."
                    self.pgQueryResult = PGQueryResult(succeeded: false, errorMessage: msg, database: profile.database)
                    self.showTransientStatus(msg, isWarning: true)
                    return
                }
                let ensure = await PGDockerRunner.ensureDatabase(name: profile.database, config: cfg, fresh: fresh)
                guard ensure.ok else {
                    self.isRunningPGQuery = false
                    self.pgQueryResult = PGQueryResult(succeeded: false, errorMessage: ensure.message, database: profile.database)
                    self.showTransientStatus(ensure.message, isWarning: true)
                    return
                }
                let res = await PGDockerRunner.executeSQL(extracted.sql, database: profile.database, config: cfg)
                self.isRunningPGQuery = false
                self.pgQueryResult = res
                self.pgResultsTab = .output
                if res.succeeded {
                    self.showTransientStatus("Loaded \(profile.database): \(extracted.tableCount) tables, \(extracted.relationCount) FKs")
                    self.refreshPGDockerStatus()
                    self.refreshPGCatalog(for: profile.database, force: true)
                } else {
                    self.showTransientStatus("Load failed: \(res.errorMessage ?? "error")", isWarning: true)
                }
            } catch {
                self.isRunningPGQuery = false
                self.pgQueryResult = PGQueryResult(succeeded: false, errorMessage: error.localizedDescription, database: profile.database)
                self.showTransientStatus(error.localizedDescription, isWarning: true)
            }
        }
    }

    public func insertTextAtEditorCursor(_ text: String) {
        insertTextTrigger = (text, UUID())
    }

    public func loadQueryFromHistory(_ item: PGQueryHistoryItem, autoRun: Bool) {
        pgSelectedDatabase = item.database
        if documentMode == .sqlDDL && sqlWorkbenchMode == .console {
            updateCodeFromEditor(item.sql)
        } else {
            openGeneratedContent(item.sql, stem: "history-query", preferredMode: .sqlDDL, status: "Loaded query from history")
            sqlWorkbenchMode = .console
            isTextVisible = true
            isDiagramVisible = true
            isInspectorVisible = false
        }
        if autoRun {
            executeAdHocSQL(item.sql, database: item.database, lineOffset: 0, recordHistory: true)
        }
    }

    public func runActiveSQLInPGDocker(freshDatabase: Bool = false, targetDatabase: String? = nil) {
        guard documentMode == .sqlDDL else {
            showTransientStatus("Open a SQL file to run against local PostgreSQL Docker")
            return
        }
        let sql = sourceCode
        let dbName = (targetDatabase?.isEmpty == false ? targetDatabase! : pgSelectedDatabase)
        if !freshDatabase {
            executeAdHocSQL(sql, database: dbName, lineOffset: 0, recordHistory: true)
            return
        }
        let cfg = pgDockerConfig
        isRunningPGQuery = true
        isPGResultsDrawerVisible = true
        Task { [weak self] in
            guard let self else { return }
            let status = await PGDockerRunner.checkStatus(config: cfg)
            self.pgDockerStatus = status
            guard status.containerRunning else {
                self.isRunningPGQuery = false
                let msg = status.daemonRunning
                    ? "Container '\(cfg.containerName)' is stopped. Click Start PG first."
                    : "Docker daemon is not running. Start Docker Desktop, then click Start PG."
                self.pgQueryResult = PGQueryResult(succeeded: false, errorMessage: msg, database: dbName)
                self.pgResultsTab = .output
                self.showTransientStatus(msg, isWarning: true)
                return
            }
            let ensure = await PGDockerRunner.ensureDatabase(name: dbName, config: cfg, fresh: true)
            guard ensure.ok else {
                self.isRunningPGQuery = false
                self.pgQueryResult = PGQueryResult(succeeded: false, errorMessage: ensure.message, database: dbName)
                self.pgResultsTab = .output
                self.showTransientStatus(ensure.message, isWarning: true)
                return
            }
            self.executeAdHocSQL(sql, database: dbName, lineOffset: 0, recordHistory: true, refreshCatalogAfter: true)
        }
    }

    private func executeAdHocSQL(
        _ sql: String,
        database: String,
        lineOffset: Int,
        recordHistory: Bool,
        refreshCatalogAfter: Bool = false
    ) {
        let cfg = pgDockerConfig
        isRunningPGQuery = true
        isPGResultsDrawerVisible = true

        Task { [weak self] in
            guard let self else { return }
            let status = await PGDockerRunner.checkStatus(config: cfg)
            self.pgDockerStatus = status
            guard status.containerRunning else {
                self.isRunningPGQuery = false
                let msg = status.daemonRunning
                    ? "Container '\(cfg.containerName)' is stopped. Click Start PG first."
                    : "Docker daemon is not running. Start Docker Desktop, then click Start PG."
                self.pgQueryResult = PGQueryResult(succeeded: false, errorMessage: msg, database: database)
                self.pgResultsTab = .output
                self.showTransientStatus(msg, isWarning: true)
                return
            }

            if !status.databases.contains(database) {
                let ensure = await PGDockerRunner.ensureDatabase(name: database, config: cfg, fresh: false)
                guard ensure.ok else {
                    self.isRunningPGQuery = false
                    self.pgQueryResult = PGQueryResult(succeeded: false, errorMessage: ensure.message, database: database)
                    self.pgResultsTab = .output
                    self.showTransientStatus(ensure.message, isWarning: true)
                    return
                }
            }

            let rawResult = await PGDockerRunner.executeSQL(sql, database: database, config: cfg)
            let mappedLine = rawResult.errorLine.map { max(1, $0 + lineOffset) }
            let result = PGQueryResult(
                succeeded: rawResult.succeeded,
                columns: rawResult.columns,
                rows: rawResult.rows,
                notices: rawResult.notices,
                errorMessage: rawResult.errorMessage,
                errorLine: mappedLine,
                durationMs: rawResult.durationMs,
                rowCount: rawResult.rowCount,
                database: rawResult.database
            )
            self.isRunningPGQuery = false
            self.pgQueryResult = result
            self.pgResultsTab = (result.succeeded && !result.columns.isEmpty) ? .data : .output

            if recordHistory {
                let entry = PGQueryHistoryItem(
                    database: database,
                    sql: sql.trimmingCharacters(in: .whitespacesAndNewlines),
                    succeeded: result.succeeded,
                    durationMs: result.durationMs,
                    rowCount: result.rowCount,
                    errorMessage: result.errorMessage
                )
                self.pgQueryHistory.insert(entry, at: 0)
                if self.pgQueryHistory.count > 50 {
                    self.pgQueryHistory.removeLast(self.pgQueryHistory.count - 50)
                }
            }

            if result.succeeded {
                let detail = result.columns.isEmpty
                    ? "\(result.notices.count) statement(s) OK (\(result.durationMs) ms)"
                    : "\(result.rowCount) row(s) in \(result.durationMs) ms"
                self.showTransientStatus("PG[\(database)]: \(detail)")
                let lower = sql.lowercased()
                if refreshCatalogAfter || lower.contains("create table") || lower.contains("alter table") || lower.contains("drop table") || lower.contains("create schema") || lower.contains("create view") {
                    self.refreshPGDockerStatus()
                    self.refreshPGCatalog(for: database, force: true)
                }
            } else {
                self.showTransientStatus("PG error: \(result.errorMessage ?? "failed")", isWarning: true)
            }
        }
    }

    // MARK: - Result Export Helpers

    public func formatPGResultAsCSV(_ result: PGQueryResult) -> String {
        func esc(_ v: String) -> String {
            let clean = (v == PGDockerRunner.nullSentinel) ? "" : v
            if clean.contains(",") || clean.contains("\"") || clean.contains("\n") || clean.contains("\r") {
                return "\"\(clean.replacingOccurrences(of: "\"", with: "\"\""))\""
            }
            return clean
        }
        var lines: [String] = [result.columns.map(esc).joined(separator: ",")]
        for row in result.rows {
            lines.append(result.columns.indices.map { i in esc(i < row.count ? row[i] : "") }.joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public func formatPGResultAsJSON(_ result: PGQueryResult) -> String {
        let objects: [[String: Any]] = result.rows.map { row in
            var obj: [String: Any] = [:]
            for (idx, col) in result.columns.enumerated() {
                let raw = idx < row.count ? row[idx] : PGDockerRunner.nullSentinel
                if raw == PGDockerRunner.nullSentinel {
                    obj[col] = NSNull()
                } else if (raw.hasPrefix("{") || raw.hasPrefix("[")),
                          let data = raw.data(using: .utf8),
                          let nested = try? JSONSerialization.jsonObject(with: data) {
                    obj[col] = nested
                } else {
                    obj[col] = raw
                }
            }
            return obj
        }
        if let data = try? JSONSerialization.data(withJSONObject: objects, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
           let str = String(data: data, encoding: .utf8) {
            return str + "\n"
        }
        return "[]\n"
    }

    public func formatPGResultAsMarkdown(_ result: PGQueryResult) -> String {
        func cell(_ v: String) -> String {
            if v == PGDockerRunner.nullSentinel { return "NULL" }
            return v.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ")
        }
        var lines: [String] = []
        lines.append("| " + result.columns.map(cell).joined(separator: " | ") + " |")
        lines.append("| " + result.columns.map { _ in "---" }.joined(separator: " | ") + " |")
        for row in result.rows {
            lines.append("| " + result.columns.indices.map { i in cell(i < row.count ? row[i] : PGDockerRunner.nullSentinel) }.joined(separator: " | ") + " |")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public func copyPGResultAsCSV() {
        guard let res = pgQueryResult, !res.columns.isEmpty else { return }
        copyTextWithStatus(formatPGResultAsCSV(res), label: "CSV (\(res.rowCount) rows)")
    }

    public func copyPGResultAsJSON() {
        guard let res = pgQueryResult, !res.columns.isEmpty else { return }
        copyTextWithStatus(formatPGResultAsJSON(res), label: "JSON (\(res.rowCount) rows)")
    }

    public func copyPGResultAsMarkdown() {
        guard let res = pgQueryResult, !res.columns.isEmpty else { return }
        copyTextWithStatus(formatPGResultAsMarkdown(res), label: "Markdown table")
    }

    public func exportPGResultToFile(asJSON: Bool) {
        guard let res = pgQueryResult, !res.columns.isEmpty else { return }
        let panel = NSSavePanel()
        panel.title = asJSON ? "Export Query Results as JSON" : "Export Query Results as CSV"
        panel.nameFieldStringValue = asJSON ? "query-results.json" : "query-results.csv"
        if panel.runModal() == .OK, let url = panel.url {
            let text = asJSON ? formatPGResultAsJSON(res) : formatPGResultAsCSV(res)
            do {
                try text.write(to: url, atomically: true, encoding: .utf8)
                showTransientStatus("Saved \(url.lastPathComponent)")
            } catch {
                presentErrorAlert(title: "Export Failed", message: error.localizedDescription)
            }
        }
    }

    public func dismissPGResultsDrawer() {
        isPGResultsDrawerVisible = false
    }

    // MARK: - Reverse-Engineer ER & Live Schema Diff (Local Docker PG)

    public func visualizePGSchemaAsER(database: String, schema: String? = nil) {
        let db = database.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !db.isEmpty else { return }
        pgSelectedDatabase = db

        let openCatalog: (PGDatabaseCatalog) -> Void = { [weak self] catalog in
            guard let self else { return }
            let ddl = SQLSchemaDiffEngine.generateDDL(from: catalog, schemaFilter: schema)
            let stem = schema.map { "\(db)-\($0)-er" } ?? "\(db)-er"
            self.sqlDDLSyntax = .sql
            self.sqlDDLDialect = .postgresql
            self.openGeneratedContent(
                ddl,
                stem: stem,
                preferredMode: .sqlDDL,
                status: schema.map { "Reverse-engineered \(db).\($0) into ER Diagram" } ?? "Reverse-engineered \(db) (\(catalog.tableCount) tables) into ER Diagram"
            )
            self.sqlWorkbenchMode = .erDiagram
            self.isDiagramVisible = true
            self.isTextVisible = true
        }

        if let cached = pgCatalogsByDatabase[db] {
            openCatalog(cached)
            return
        }

        let cfg = pgDockerConfig
        isLoadingPGCatalog = true
        showTransientStatus("Introspecting '\(db)' for ER diagram…")
        Task { [weak self] in
            let res = await PGDockerRunner.introspectDatabase(db, config: cfg)
            guard let self else { return }
            self.isLoadingPGCatalog = false
            switch res {
            case .success(let catalog):
                self.pgCatalogsByDatabase[db] = catalog
                openCatalog(catalog)
            case .failure(let err):
                self.showTransientStatus("ER reverse-engineer failed (\(db)): \(err.localizedDescription)", isWarning: true)
            }
        }
    }

    public func diffActiveSQLAgainstPGDatabase(database: String? = nil, schema: String? = nil) {
        guard documentMode == .sqlDDL else {
            showTransientStatus("Open a SQL or DBML file to diff against a live PostgreSQL database", isWarning: true)
            return
        }
        let db = (database?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? pgSelectedDatabase
        guard !db.isEmpty else {
            showTransientStatus("Select a PostgreSQL database first", isWarning: true)
            return
        }
        pgSelectedDatabase = db
        let cfg = pgDockerConfig
        let targetSrc = sourceCode
        let targetURL = currentFileURL
        let targetDesc = activeSideDescriptor()
        let baseLabel = schema.map { "PG: \(db).\($0)" } ?? "PG: \(db)"

        isLoadingPGCatalog = true
        showTransientStatus("Introspecting live \(baseLabel) for schema diff…")
        Task { [weak self] in
            let res = await PGDockerRunner.introspectDatabase(db, config: cfg)
            guard let self else { return }
            self.isLoadingPGCatalog = false
            switch res {
            case .success(let catalog):
                self.pgCatalogsByDatabase[db] = catalog
                let baseDDL = SQLSchemaDiffEngine.generateDDL(from: catalog, schemaFilter: schema)
                self.enterCompareMode(
                    baseDescriptor: CompareSideDescriptor(kind: .capturedSnapshot, label: baseLabel),
                    targetDescriptor: targetDesc,
                    baseSource: baseDDL,
                    targetSource: targetSrc,
                    baseFileURL: nil,
                    targetFileURL: targetURL,
                    documentMode: .sqlDDL
                )
            case .failure(let err):
                self.showTransientStatus("Schema diff failed (\(db)): \(err.localizedDescription)", isWarning: true)
            }
        }
    }

    public func diffEFProfileAgainstPGDatabase(_ profile: PGLocalMigrationProfile) {
        let cfg = pgDockerConfig
        pgSelectedDatabase = profile.database
        let targetDDL: String
        do {
            let extracted = try EFMigrationExtractor.extract(from: profile.expandedSourceURL, idempotent: true)
            targetDDL = extracted.sql
        } catch {
            presentErrorAlert(title: "Migration Extraction Failed", message: error.localizedDescription)
            return
        }

        isLoadingPGCatalog = true
        showTransientStatus("Diffing \(profile.name) vs. live PG '\(profile.database)'…")
        Task { [weak self] in
            let res = await PGDockerRunner.introspectDatabase(profile.database, config: cfg)
            guard let self else { return }
            self.isLoadingPGCatalog = false
            switch res {
            case .success(let catalog):
                self.pgCatalogsByDatabase[profile.database] = catalog
                let baseDDL = SQLSchemaDiffEngine.generateDDL(from: catalog)
                self.enterCompareMode(
                    baseDescriptor: CompareSideDescriptor(kind: .capturedSnapshot, label: "PG: \(profile.database)"),
                    targetDescriptor: CompareSideDescriptor(kind: .capturedSnapshot, label: "EF: \(profile.name)"),
                    baseSource: baseDDL,
                    targetSource: targetDDL,
                    baseFileURL: nil,
                    targetFileURL: profile.expandedSourceURL,
                    documentMode: .sqlDDL
                )
            case .failure(let err):
                self.showTransientStatus("Live PG diff failed (\(profile.database)): \(err.localizedDescription)", isWarning: true)
            }
        }
    }

    public func openGeneratedContent(_ code: String, stem: String, preferredMode: DiagramDocumentMode, status: String) {
        suggestedUntitledStem = stem
        if let err = { () -> DiagramSyntaxError? in
            if preferredMode == .sqlDDL { return SQLDDLValidator.validate(code) }
            if preferredMode == .jsonData { return JSONDataValidator.validate(code) }
            return nil
        }() {
            syntaxError = err
        }
        // Use existing template path via temporary DiagramTemplate to avoid exposing private loadFreshContent
        let kind: DiagramKind = {
            switch preferredMode {
            case .sqlDDL: return sqlDDLSyntax == .dbml ? .dbml : .sqlDDL
            case .jsonData: return jsonDataFlavor == .http ? .httpRequest : .jsonData
            default: return .custom
            }
        }()
        let tpl = DiagramTemplate(id: "generated-\(UUID().uuidString)", name: stem, kind: kind, code: code, isBuiltIn: false)
        createFromTemplate(tpl)
        suggestedUntitledStem = stem
        isDirty = true
        showTransientStatus(status)
    }
}
