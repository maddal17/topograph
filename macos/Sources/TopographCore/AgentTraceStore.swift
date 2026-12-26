import Foundation
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public final class AgentTraceStore: @unchecked Sendable {
    public static let shared = AgentTraceStore()

    public let databaseURL: URL
    private let lock = NSLock()
    private var db: OpaquePointer?

    public static func defaultDatabaseURL(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        homeDirectory
            .appendingPathComponent("Library/Application Support/Topograph", isDirectory: true)
            .appendingPathComponent("traces.db", isDirectory: false)
    }

    public init(databaseURL: URL = AgentTraceStore.defaultDatabaseURL()) {
        self.databaseURL = databaseURL.standardizedFileURL
    }

    deinit {
        if let db {
            sqlite3_close(db)
        }
    }

    // MARK: - Connection & Schema

    private func openIfNeeded() -> OpaquePointer? {
        if let db { return db }
        let fm = FileManager.default
        let dir = databaseURL.deletingLastPathComponent()
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

        var handle: OpaquePointer?
        guard sqlite3_open_v2(
            databaseURL.path,
            &handle,
            SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX,
            nil
        ) == SQLITE_OK, let opened = handle else {
            if let handle { sqlite3_close(handle) }
            return nil
        }

        sqlite3_busy_timeout(opened, 3000)
        execute("PRAGMA journal_mode=WAL;", on: opened)
        execute("PRAGMA foreign_keys=ON;", on: opened)

        let schema = """
        CREATE TABLE IF NOT EXISTS sessions (
            session_id TEXT PRIMARY KEY,
            agent TEXT NOT NULL,
            title TEXT NOT NULL,
            model_name TEXT,
            started_at REAL NOT NULL,
            updated_at REAL NOT NULL,
            cwd TEXT,
            workspace_paths_json TEXT NOT NULL,
            transcript_path TEXT,
            artifact_dir TEXT,
            subagent_count INTEGER NOT NULL DEFAULT 0
        );
        CREATE TABLE IF NOT EXISTS session_commits (
            session_id TEXT NOT NULL,
            repo_path TEXT NOT NULL,
            commit_sha TEXT NOT NULL,
            commit_subject TEXT,
            linked_at REAL NOT NULL,
            PRIMARY KEY(session_id, repo_path, commit_sha),
            FOREIGN KEY(session_id) REFERENCES sessions(session_id) ON DELETE CASCADE
        );
        CREATE TABLE IF NOT EXISTS session_files (
            session_id TEXT NOT NULL,
            repo_path TEXT NOT NULL,
            relative_path TEXT NOT NULL,
            canonical_path TEXT NOT NULL,
            PRIMARY KEY(session_id, canonical_path),
            FOREIGN KEY(session_id) REFERENCES sessions(session_id) ON DELETE CASCADE
        );
        CREATE INDEX IF NOT EXISTS idx_sessions_updated ON sessions(updated_at DESC);
        CREATE INDEX IF NOT EXISTS idx_session_commits_sha ON session_commits(commit_sha);
        CREATE INDEX IF NOT EXISTS idx_session_commits_repo ON session_commits(repo_path);
        CREATE INDEX IF NOT EXISTS idx_session_files_canon ON session_files(canonical_path);
        CREATE TABLE IF NOT EXISTS branch_chats (
            chat_id TEXT PRIMARY KEY,
            repo_path TEXT NOT NULL,
            branch_name TEXT NOT NULL,
            title TEXT NOT NULL,
            agent TEXT NOT NULL,
            model TEXT,
            external_session_id TEXT,
            is_primary INTEGER NOT NULL DEFAULT 1,
            mode TEXT NOT NULL DEFAULT 'edit',
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS branch_chat_messages (
            message_id TEXT PRIMARY KEY,
            chat_id TEXT NOT NULL,
            role TEXT NOT NULL,
            text TEXT NOT NULL,
            tool_events_json TEXT NOT NULL DEFAULT '[]',
            attached_context TEXT,
            status TEXT NOT NULL DEFAULT 'done',
            duration_ms INTEGER,
            created_at REAL NOT NULL,
            FOREIGN KEY(chat_id) REFERENCES branch_chats(chat_id) ON DELETE CASCADE
        );
        CREATE INDEX IF NOT EXISTS idx_branch_chats_lookup ON branch_chats(repo_path, branch_name, is_primary DESC, updated_at DESC);
        CREATE INDEX IF NOT EXISTS idx_branch_chat_msgs ON branch_chat_messages(chat_id, created_at ASC);
        """
        execute(schema, on: opened)
        execute("ALTER TABLE branch_chats ADD COLUMN model TEXT;", on: opened)
        execute("ALTER TABLE branch_chats ADD COLUMN context_summary TEXT;", on: opened)
        execute("ALTER TABLE branch_chat_messages ADD COLUMN image_paths_json TEXT;", on: opened)
        db = opened
        return opened
    }

    private func execute(_ sql: String, on handle: OpaquePointer) {
        var errMsg: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(handle, sql, nil, nil, &errMsg) != SQLITE_OK {
            if let errMsg { sqlite3_free(errMsg) }
        }
    }

    // MARK: - Writes

    public func upsertSession(_ record: AgentSessionRecord) {
        lock.lock()
        defer { lock.unlock() }
        guard let handle = openIfNeeded() else { return }

        let safeTitle = SecretRedactor.redact(record.title).redacted
        let wsJSON = (try? JSONSerialization.data(withJSONObject: record.workspacePaths)).flatMap {
            String(data: $0, encoding: .utf8)
        } ?? "[]"

        let sql = """
        INSERT INTO sessions (session_id, agent, title, model_name, started_at, updated_at, cwd, workspace_paths_json, transcript_path, artifact_dir, subagent_count)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(session_id) DO UPDATE SET
            agent = excluded.agent,
            title = CASE WHEN excluded.title != '' THEN excluded.title ELSE sessions.title END,
            model_name = COALESCE(excluded.model_name, sessions.model_name),
            updated_at = MAX(sessions.updated_at, excluded.updated_at),
            cwd = COALESCE(excluded.cwd, sessions.cwd),
            workspace_paths_json = CASE WHEN excluded.workspace_paths_json != '[]' THEN excluded.workspace_paths_json ELSE sessions.workspace_paths_json END,
            transcript_path = COALESCE(excluded.transcript_path, sessions.transcript_path),
            artifact_dir = COALESCE(excluded.artifact_dir, sessions.artifact_dir),
            subagent_count = MAX(sessions.subagent_count, excluded.subagent_count);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }

        bindText(stmt, index: 1, value: record.sessionID)
        bindText(stmt, index: 2, value: record.agent.rawValue)
        bindText(stmt, index: 3, value: safeTitle)
        bindOptionalText(stmt, index: 4, value: record.modelName)
        sqlite3_bind_double(stmt, 5, record.startedAt)
        sqlite3_bind_double(stmt, 6, record.updatedAt)
        bindOptionalText(stmt, index: 7, value: record.cwd)
        bindText(stmt, index: 8, value: wsJSON)
        bindOptionalText(stmt, index: 9, value: record.transcriptPath)
        bindOptionalText(stmt, index: 10, value: record.artifactDir)
        sqlite3_bind_int(stmt, 11, Int32(record.subagentCount))
        sqlite3_step(stmt)

        if !record.commits.isEmpty {
            linkCommitsUnlocked(record.commits, on: handle)
        }
        if !record.files.isEmpty {
            linkFilesUnlocked(record.files, on: handle)
        }
    }

    public func linkCommits(_ commits: [AgentSessionCommit]) {
        guard !commits.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        guard let handle = openIfNeeded() else { return }
        linkCommitsUnlocked(commits, on: handle)
    }

    private func linkCommitsUnlocked(_ commits: [AgentSessionCommit], on handle: OpaquePointer) {
        let sql = """
        INSERT INTO session_commits (session_id, repo_path, commit_sha, commit_subject, linked_at)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(session_id, repo_path, commit_sha) DO UPDATE SET
            commit_subject = COALESCE(excluded.commit_subject, session_commits.commit_subject);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }

        for c in commits {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            bindText(stmt, index: 1, value: c.sessionID)
            bindText(stmt, index: 2, value: c.repoPath)
            bindText(stmt, index: 3, value: c.commitSHA)
            bindOptionalText(stmt, index: 4, value: c.commitSubject.map { SecretRedactor.redact($0).redacted })
            sqlite3_bind_double(stmt, 5, c.linkedAt)
            sqlite3_step(stmt)
        }
    }

    public func linkFiles(_ files: [AgentSessionFile]) {
        guard !files.isEmpty else { return }
        lock.lock()
        defer { lock.unlock() }
        guard let handle = openIfNeeded() else { return }
        linkFilesUnlocked(files, on: handle)
    }

    private func linkFilesUnlocked(_ files: [AgentSessionFile], on handle: OpaquePointer) {
        let sql = """
        INSERT OR REPLACE INTO session_files (session_id, repo_path, relative_path, canonical_path)
        VALUES (?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }

        for f in files {
            sqlite3_reset(stmt)
            sqlite3_clear_bindings(stmt)
            bindText(stmt, index: 1, value: f.sessionID)
            bindText(stmt, index: 2, value: f.repoPath)
            bindText(stmt, index: 3, value: f.relativePath)
            bindText(stmt, index: 4, value: f.canonicalPath)
            sqlite3_step(stmt)
        }
    }

    // MARK: - Reads

    public func sessionCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        guard let handle = openIfNeeded() else { return 0 }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "SELECT COUNT(*) FROM sessions;", -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return 0
        }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    public func session(id: String) -> AgentSessionRecord? {
        lock.lock()
        defer { lock.unlock() }
        guard let handle = openIfNeeded() else { return nil }
        let sql = """
        SELECT session_id, agent, title, model_name, started_at, updated_at, cwd, workspace_paths_json, transcript_path, artifact_dir, subagent_count
        FROM sessions WHERE session_id = ? LIMIT 1;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: id)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        var record = readSessionRow(stmt)
        record.commits = fetchCommitsUnlocked(sessionID: record.sessionID, on: handle)
        record.files = fetchFilesUnlocked(sessionID: record.sessionID, on: handle)
        return record
    }

    public func sessions(
        matchingRepos: [String] = [],
        agent: AgentKind? = nil,
        query: String? = nil,
        limit: Int = 50
    ) -> [AgentSessionRecord] {
        lock.lock()
        defer { lock.unlock() }
        guard let handle = openIfNeeded() else { return [] }

        var clauses: [String] = []
        var bindings: [String] = []
        if let agent {
            clauses.append("agent = ?")
            bindings.append(agent.rawValue)
        }
        if let query, !query.trimmingCharacters(in: .whitespaces).isEmpty {
            clauses.append("(title LIKE ? OR cwd LIKE ? OR session_id LIKE ?)")
            let pattern = "%\(query.trimmingCharacters(in: .whitespaces))%"
            bindings.append(contentsOf: [pattern, pattern, pattern])
        }

        let whereClause = clauses.isEmpty ? "" : "WHERE " + clauses.joined(separator: " AND ")
        let fetchCap = max(limit * 4, 200)
        let sql = """
        SELECT session_id, agent, title, model_name, started_at, updated_at, cwd, workspace_paths_json, transcript_path, artifact_dir, subagent_count
        FROM sessions \(whereClause)
        ORDER BY updated_at DESC
        LIMIT \(fetchCap);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        for (idx, val) in bindings.enumerated() {
            bindText(stmt, index: Int32(idx + 1), value: val)
        }

        let normalizedTargets = matchingRepoPathsNormalized(matchingRepos)
        var results: [AgentSessionRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            var record = readSessionRow(stmt)
            record.commits = fetchCommitsUnlocked(sessionID: record.sessionID, on: handle)
            record.files = fetchFilesUnlocked(sessionID: record.sessionID, on: handle)

            if normalizedTargets.isEmpty || sessionMatchesRepos(record, targets: normalizedTargets) {
                results.append(record)
                if results.count >= limit { break }
            }
        }
        return results
    }

    public func sessions(forCommitSHA sha: String, limit: Int = 20) -> [AgentSessionRecord] {
        let trimmed = sha.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        lock.lock()
        defer { lock.unlock() }
        guard let handle = openIfNeeded() else { return [] }

        let sql = """
        SELECT DISTINCT s.session_id, s.agent, s.title, s.model_name, s.started_at, s.updated_at, s.cwd, s.workspace_paths_json, s.transcript_path, s.artifact_dir, s.subagent_count
        FROM sessions s
        JOIN session_commits c ON c.session_id = s.session_id
        WHERE c.commit_sha LIKE ?
        ORDER BY s.updated_at DESC
        LIMIT \(max(1, limit));
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: "\(trimmed)%")

        var results: [AgentSessionRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            var record = readSessionRow(stmt)
            record.commits = fetchCommitsUnlocked(sessionID: record.sessionID, on: handle)
            record.files = fetchFilesUnlocked(sessionID: record.sessionID, on: handle)
            results.append(record)
        }
        return results
    }

    public func sessions(forFilePath filePath: String, limit: Int = 20) -> [AgentSessionRecord] {
        let canon = WorkspaceScanner.canonicalPath(for: URL(fileURLWithPath: filePath))
        lock.lock()
        defer { lock.unlock() }
        guard let handle = openIfNeeded() else { return [] }

        let sql = """
        SELECT DISTINCT s.session_id, s.agent, s.title, s.model_name, s.started_at, s.updated_at, s.cwd, s.workspace_paths_json, s.transcript_path, s.artifact_dir, s.subagent_count
        FROM sessions s
        JOIN session_files f ON f.session_id = s.session_id
        WHERE f.canonical_path = ?
        ORDER BY s.updated_at DESC
        LIMIT \(max(1, limit));
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: canon)

        var results: [AgentSessionRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            var record = readSessionRow(stmt)
            record.commits = fetchCommitsUnlocked(sessionID: record.sessionID, on: handle)
            record.files = fetchFilesUnlocked(sessionID: record.sessionID, on: handle)
            results.append(record)
        }
        return results
    }

    @discardableResult
    public func scanAndIndexLocalSessions(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        matchingRepos: [String] = [],
        limit: Int = 50
    ) -> [AgentSessionRecord] {
        let discovered = AgentTranscriptParser.discoverLocalSessions(
            homeDirectory: homeDirectory,
            matchingRepoPaths: matchingRepos,
            limit: limit
        )
        for rec in discovered {
            upsertSession(rec)
        }
        return sessions(matchingRepos: matchingRepos, limit: limit)
    }

    public func exportRedactedBundle(sessionID: String, maxTurns: Int = 80) -> [String: Any]? {
        guard let rec = session(id: sessionID) else { return nil }
        let page: AgentTranscriptPage
        if let path = rec.transcriptPath, FileManager.default.fileExists(atPath: path) {
            page = AgentTranscriptParser.readTurns(
                from: URL(fileURLWithPath: path),
                agent: rec.agent,
                sessionID: rec.sessionID,
                offset: 0,
                limit: maxTurns,
                redact: true
            )
        } else {
            page = AgentTranscriptPage(sessionID: rec.sessionID, agent: rec.agent, totalTurns: 0, offset: 0, turns: [], redactionCount: 0)
        }
        var bundle = rec.toDictionary()
        bundle["transcript"] = page.toDictionary()
        bundle["redacted"] = true
        return bundle
    }

    // MARK: - Row & Binding Helpers

    private func readSessionRow(_ stmt: OpaquePointer) -> AgentSessionRecord {
        let sessionID = columnText(stmt, 0) ?? ""
        let agent = AgentKind(rawValue: columnText(stmt, 1) ?? "") ?? .antigravity
        let title = columnText(stmt, 2) ?? ""
        let modelName = columnText(stmt, 3)
        let startedAt = sqlite3_column_double(stmt, 4)
        let updatedAt = sqlite3_column_double(stmt, 5)
        let cwd = columnText(stmt, 6)
        let wsJSON = columnText(stmt, 7) ?? "[]"
        let wsPaths = (wsJSON.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String] }) ?? []
        let transcriptPath = columnText(stmt, 8)
        let artifactDir = columnText(stmt, 9)
        let subagentCount = Int(sqlite3_column_int(stmt, 10))

        return AgentSessionRecord(
            sessionID: sessionID,
            agent: agent,
            title: title,
            modelName: modelName,
            startedAt: startedAt,
            updatedAt: updatedAt,
            cwd: cwd,
            workspacePaths: wsPaths,
            transcriptPath: transcriptPath,
            artifactDir: artifactDir,
            subagentCount: subagentCount
        )
    }

    private func fetchCommitsUnlocked(sessionID: String, on handle: OpaquePointer) -> [AgentSessionCommit] {
        var stmt: OpaquePointer?
        let sql = "SELECT session_id, repo_path, commit_sha, commit_subject, linked_at FROM session_commits WHERE session_id = ? ORDER BY linked_at DESC;"
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: sessionID)
        var out: [AgentSessionCommit] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(AgentSessionCommit(
                sessionID: columnText(stmt, 0) ?? sessionID,
                repoPath: columnText(stmt, 1) ?? "",
                commitSHA: columnText(stmt, 2) ?? "",
                commitSubject: columnText(stmt, 3),
                linkedAt: sqlite3_column_double(stmt, 4)
            ))
        }
        return out
    }

    private func fetchFilesUnlocked(sessionID: String, on handle: OpaquePointer) -> [AgentSessionFile] {
        var stmt: OpaquePointer?
        let sql = "SELECT session_id, repo_path, relative_path, canonical_path FROM session_files WHERE session_id = ? ORDER BY relative_path ASC;"
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: sessionID)
        var out: [AgentSessionFile] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(AgentSessionFile(
                sessionID: columnText(stmt, 0) ?? sessionID,
                repoPath: columnText(stmt, 1) ?? "",
                relativePath: columnText(stmt, 2) ?? "",
                canonicalPath: columnText(stmt, 3) ?? ""
            ))
        }
        return out
    }

    private func matchingRepoPathsNormalized(_ paths: [String]) -> [String] {
        paths.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().standardizedFileURL.path }
            .filter { !$0.isEmpty }
    }

    private func sessionMatchesRepos(_ record: AgentSessionRecord, targets: [String]) -> Bool {
        var candidates = record.workspacePaths
        if let cwd = record.cwd { candidates.append(cwd) }
        candidates.append(contentsOf: record.commits.map(\.repoPath))
        candidates.append(contentsOf: record.files.map(\.repoPath))
        for raw in candidates {
            let norm = URL(fileURLWithPath: raw).resolvingSymlinksInPath().standardizedFileURL.path
            for target in targets {
                if norm == target || norm.hasPrefix(target + "/") || target.hasPrefix(norm + "/") {
                    return true
                }
            }
        }
        return false
    }

    private func bindText(_ stmt: OpaquePointer, index: Int32, value: String) {
        sqlite3_bind_text(stmt, index, value, -1, sqliteTransient)
    }

    private func bindOptionalText(_ stmt: OpaquePointer, index: Int32, value: String?) {
        if let value {
            sqlite3_bind_text(stmt, index, value, -1, sqliteTransient)
        } else {
            sqlite3_bind_null(stmt, index)
        }
    }

    private func columnText(_ stmt: OpaquePointer, _ index: Int32) -> String? {
        guard let ptr = sqlite3_column_text(stmt, index) else { return nil }
        return String(cString: ptr)
    }

    // MARK: - Branch-Scoped Persistent Chats (1 Branch = 1 Primary Chat)

    public func primaryOrCreateChat(
        repoPath: String,
        branchName: String,
        defaultAgent: AgentKind = .antigravity,
        defaultModel: String? = nil,
        title: String? = nil
    ) -> BranchChatThread {
        let normRepo = URL(fileURLWithPath: repoPath).resolvingSymlinksInPath().standardizedFileURL.path
        lock.lock()
        defer { lock.unlock() }
        guard let handle = openIfNeeded() else {
            return BranchChatThread(repoPath: normRepo, branchName: branchName, title: title ?? branchName, agent: defaultAgent, model: defaultModel, isPrimary: true)
        }

        let existing = fetchChatsUnlocked(repoPath: normRepo, branchName: branchName, on: handle)
        if let primary = existing.first(where: { $0.isPrimary }) ?? existing.first {
            return primary
        }

        let cleanModel = defaultModel?.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Date().timeIntervalSince1970
        let thread = BranchChatThread(
            chatID: UUID().uuidString,
            repoPath: normRepo,
            branchName: branchName,
            title: title ?? "Primary Chat",
            agent: defaultAgent,
            model: (cleanModel?.isEmpty == false) ? cleanModel : nil,
            externalSessionID: nil,
            isPrimary: true,
            mode: .edit,
            createdAt: now,
            updatedAt: now
        )
        insertChatUnlocked(thread, on: handle)
        return thread
    }

    public func chats(repoPath: String, branchName: String) -> [BranchChatThread] {
        let normRepo = URL(fileURLWithPath: repoPath).resolvingSymlinksInPath().standardizedFileURL.path
        lock.lock()
        defer { lock.unlock() }
        guard let handle = openIfNeeded() else { return [] }
        return fetchChatsUnlocked(repoPath: normRepo, branchName: branchName, on: handle)
    }

    public func createSecondaryChat(
        repoPath: String,
        branchName: String,
        agent: AgentKind = .antigravity,
        model: String? = nil,
        title: String = "New Chat"
    ) -> BranchChatThread {
        let normRepo = URL(fileURLWithPath: repoPath).resolvingSymlinksInPath().standardizedFileURL.path
        let cleanModel = model?.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Date().timeIntervalSince1970
        let thread = BranchChatThread(
            chatID: UUID().uuidString,
            repoPath: normRepo,
            branchName: branchName,
            title: title,
            agent: agent,
            model: (cleanModel?.isEmpty == false) ? cleanModel : nil,
            externalSessionID: nil,
            isPrimary: false,
            mode: .edit,
            createdAt: now,
            updatedAt: now
        )
        lock.lock()
        defer { lock.unlock() }
        if let handle = openIfNeeded() {
            insertChatUnlocked(thread, on: handle)
        }
        return thread
    }

    public func updateChatMetadata(
        chatID: String,
        agent: AgentKind? = nil,
        model: String? = nil,
        mode: BranchChatMode? = nil,
        externalSessionID: String? = nil,
        title: String? = nil,
        contextSummary: String? = nil
    ) {
        lock.lock()
        defer { lock.unlock() }
        guard let handle = openIfNeeded() else { return }
        let sql = """
        UPDATE branch_chats SET
            agent = COALESCE(?, agent),
            model = COALESCE(?, model),
            mode = COALESCE(?, mode),
            external_session_id = COALESCE(?, external_session_id),
            title = COALESCE(?, title),
            context_summary = COALESCE(?, context_summary),
            updated_at = ?
        WHERE chat_id = ?;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }
        bindOptionalText(stmt, index: 1, value: agent?.rawValue)
        bindOptionalText(stmt, index: 2, value: model)
        bindOptionalText(stmt, index: 3, value: mode?.rawValue)
        bindOptionalText(stmt, index: 4, value: externalSessionID)
        bindOptionalText(stmt, index: 5, value: title)
        bindOptionalText(stmt, index: 6, value: contextSummary)
        sqlite3_bind_double(stmt, 7, Date().timeIntervalSince1970)
        bindText(stmt, index: 8, value: chatID)
        sqlite3_step(stmt)
    }

    public func deleteChat(chatID: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let handle = openIfNeeded() else { return }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, "DELETE FROM branch_chats WHERE chat_id = ?;", -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: chatID)
        sqlite3_step(stmt)
    }

    public func clearMessages(forChatID chatID: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let handle = openIfNeeded() else { return }
        var delStmt: OpaquePointer?
        if sqlite3_prepare_v2(handle, "DELETE FROM branch_chat_messages WHERE chat_id = ?;", -1, &delStmt, nil) == SQLITE_OK, let delStmt {
            defer { sqlite3_finalize(delStmt) }
            bindText(delStmt, index: 1, value: chatID)
            sqlite3_step(delStmt)
        }
        var resetStmt: OpaquePointer?
        if sqlite3_prepare_v2(handle, "UPDATE branch_chats SET external_session_id = NULL, context_summary = NULL, updated_at = ? WHERE chat_id = ?;", -1, &resetStmt, nil) == SQLITE_OK, let resetStmt {
            defer { sqlite3_finalize(resetStmt) }
            sqlite3_bind_double(resetStmt, 1, Date().timeIntervalSince1970)
            bindText(resetStmt, index: 2, value: chatID)
            sqlite3_step(resetStmt)
        }
    }

    public func detachedChats(repoPath: String) -> [BranchChatThread] {
        let normRepo = normalizeChatRepoKey(repoPath)
        lock.lock()
        defer { lock.unlock() }
        guard let handle = openIfNeeded() else { return [] }
        return fetchChatsUnlocked(repoPath: normRepo, branchName: BranchChatThread.detachedBranchKey, on: handle)
    }

    public func createDetachedChat(
        repoPath: String,
        agent: AgentKind = .antigravity,
        model: String? = nil,
        title: String = "New Chat"
    ) -> BranchChatThread {
        let normRepo = normalizeChatRepoKey(repoPath)
        let cleanModel = model?.trimmingCharacters(in: .whitespacesAndNewlines)
        let now = Date().timeIntervalSince1970
        let thread = BranchChatThread(
            chatID: UUID().uuidString,
            repoPath: normRepo,
            branchName: BranchChatThread.detachedBranchKey,
            title: title,
            agent: agent,
            model: (cleanModel?.isEmpty == false) ? cleanModel : nil,
            externalSessionID: nil,
            isPrimary: false,
            mode: .edit,
            createdAt: now,
            updatedAt: now
        )
        lock.lock()
        defer { lock.unlock() }
        if let handle = openIfNeeded() {
            insertChatUnlocked(thread, on: handle)
        }
        return thread
    }

    private func normalizeChatRepoKey(_ repoPath: String) -> String {
        if repoPath == "__global__" || repoPath.isEmpty {
            return "__global__"
        }
        return URL(fileURLWithPath: repoPath).resolvingSymlinksInPath().standardizedFileURL.path
    }

    public func messages(forChatID chatID: String) -> [BranchChatMessage] {
        lock.lock()
        defer { lock.unlock() }
        guard let handle = openIfNeeded() else { return [] }
        let sql = """
        SELECT message_id, chat_id, role, text, tool_events_json, attached_context, status, duration_ms, created_at, image_paths_json
        FROM branch_chat_messages WHERE chat_id = ? ORDER BY created_at ASC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: chatID)
        var out: [BranchChatMessage] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let toolsJSON = columnText(stmt, 4) ?? "[]"
            let tools = (toolsJSON.data(using: .utf8).flatMap { try? JSONDecoder().decode([BranchChatToolEvent].self, from: $0) }) ?? []
            let imagesJSON = columnText(stmt, 9) ?? "[]"
            let images = (imagesJSON.data(using: .utf8).flatMap { try? JSONDecoder().decode([String].self, from: $0) }) ?? []
            let dur: Int? = (sqlite3_column_type(stmt, 7) == SQLITE_NULL) ? nil : Int(sqlite3_column_int(stmt, 7))
            out.append(BranchChatMessage(
                messageID: columnText(stmt, 0) ?? "",
                chatID: columnText(stmt, 1) ?? chatID,
                role: columnText(stmt, 2) ?? "assistant",
                text: columnText(stmt, 3) ?? "",
                toolEvents: tools,
                attachedContext: columnText(stmt, 5),
                imagePaths: images,
                status: columnText(stmt, 6) ?? "done",
                durationMs: dur,
                createdAt: sqlite3_column_double(stmt, 8)
            ))
        }
        return out
    }

    public func upsertMessage(_ message: BranchChatMessage) {
        lock.lock()
        defer { lock.unlock() }
        guard let handle = openIfNeeded() else { return }
        let toolsJSON = (try? JSONEncoder().encode(message.toolEvents)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        let imagesJSON = (try? JSONEncoder().encode(message.imagePaths)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        let sql = """
        INSERT INTO branch_chat_messages (message_id, chat_id, role, text, tool_events_json, attached_context, image_paths_json, status, duration_ms, created_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(message_id) DO UPDATE SET
            text = excluded.text,
            tool_events_json = excluded.tool_events_json,
            image_paths_json = excluded.image_paths_json,
            status = excluded.status,
            duration_ms = excluded.duration_ms;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: message.messageID)
        bindText(stmt, index: 2, value: message.chatID)
        bindText(stmt, index: 3, value: message.role)
        bindText(stmt, index: 4, value: message.text)
        bindText(stmt, index: 5, value: toolsJSON)
        bindOptionalText(stmt, index: 6, value: message.attachedContext)
        bindText(stmt, index: 7, value: imagesJSON)
        bindText(stmt, index: 8, value: message.status)
        if let dur = message.durationMs {
            sqlite3_bind_int(stmt, 9, Int32(dur))
        } else {
            sqlite3_bind_null(stmt, 9)
        }
        sqlite3_bind_double(stmt, 10, message.createdAt)
        sqlite3_step(stmt)

        // Touch parent chat updated_at
        var touchStmt: OpaquePointer?
        if sqlite3_prepare_v2(handle, "UPDATE branch_chats SET updated_at = ? WHERE chat_id = ?;", -1, &touchStmt, nil) == SQLITE_OK, let touchStmt {
            defer { sqlite3_finalize(touchStmt) }
            sqlite3_bind_double(touchStmt, 1, Date().timeIntervalSince1970)
            bindText(touchStmt, index: 2, value: message.chatID)
            sqlite3_step(touchStmt)
        }
    }

    private func insertChatUnlocked(_ chat: BranchChatThread, on handle: OpaquePointer) {
        let sql = """
        INSERT INTO branch_chats (chat_id, repo_path, branch_name, title, agent, model, external_session_id, is_primary, mode, context_summary, created_at, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: chat.chatID)
        bindText(stmt, index: 2, value: chat.repoPath)
        bindText(stmt, index: 3, value: chat.branchName)
        bindText(stmt, index: 4, value: chat.title)
        bindText(stmt, index: 5, value: chat.agent.rawValue)
        bindOptionalText(stmt, index: 6, value: chat.model)
        bindOptionalText(stmt, index: 7, value: chat.externalSessionID)
        sqlite3_bind_int(stmt, 8, chat.isPrimary ? 1 : 0)
        bindText(stmt, index: 9, value: chat.mode.rawValue)
        bindOptionalText(stmt, index: 10, value: chat.contextSummary)
        sqlite3_bind_double(stmt, 11, chat.createdAt)
        sqlite3_bind_double(stmt, 12, chat.updatedAt)
        sqlite3_step(stmt)
    }

    private func fetchChatsUnlocked(repoPath: String, branchName: String, on handle: OpaquePointer) -> [BranchChatThread] {
        let sql = """
        SELECT chat_id, repo_path, branch_name, title, agent, model, external_session_id, is_primary, mode, created_at, updated_at, context_summary
        FROM branch_chats WHERE repo_path = ? AND branch_name = ?
        ORDER BY is_primary DESC, updated_at DESC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: repoPath)
        bindText(stmt, index: 2, value: branchName)
        var out: [BranchChatThread] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let agent = AgentKind(rawValue: columnText(stmt, 4) ?? "") ?? .antigravity
            let rawModel = columnText(stmt, 5)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let model = (rawModel?.isEmpty == false) ? rawModel : nil
            let mode = BranchChatMode(rawValue: columnText(stmt, 8) ?? "") ?? .edit
            let rawSummary = columnText(stmt, 11)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let contextSummary = (rawSummary?.isEmpty == false) ? rawSummary : nil
            out.append(BranchChatThread(
                chatID: columnText(stmt, 0) ?? "",
                repoPath: columnText(stmt, 1) ?? repoPath,
                branchName: columnText(stmt, 2) ?? branchName,
                title: columnText(stmt, 3) ?? "Chat",
                agent: agent,
                model: model,
                externalSessionID: columnText(stmt, 6),
                isPrimary: sqlite3_column_int(stmt, 7) != 0,
                mode: mode,
                contextSummary: contextSummary,
                createdAt: sqlite3_column_double(stmt, 9),
                updatedAt: sqlite3_column_double(stmt, 10)
            ))
        }
        return out
    }
}
