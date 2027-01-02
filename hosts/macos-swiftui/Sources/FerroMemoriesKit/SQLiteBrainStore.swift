import Foundation
import SQLite3

// MARK: - ACID Multi-Process SQLite WAL Store with FTS5 BM25F & Darwin Notifications

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public enum SQLiteStoreError: Error, Sendable, LocalizedError {
    case openFailed(String, String)
    case execFailed(String, String)
    case prepareFailed(String, String)
    case stepFailed(String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let path, let msg): return "SQLite open failed (\(path)): \(msg)"
        case .execFailed(let sql, let msg): return "SQLite exec failed (\(sql.prefix(80))): \(msg)"
        case .prepareFailed(let sql, let msg): return "SQLite prepare failed (\(sql.prefix(80))): \(msg)"
        case .stepFailed(let msg): return "SQLite step failed: \(msg)"
        }
    }
}

public final class SQLiteBrainStore: @unchecked Sendable {
    public let databaseURL: URL?
    private let lock = NSRecursiveLock()
    private var db: OpaquePointer?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private let postsNotifications: Bool

    public static func defaultDatabaseURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".ferro-memories", isDirectory: true)
            .appendingPathComponent("brain.db")
    }

    public init(databaseURL: URL? = SQLiteBrainStore.defaultDatabaseURL(), postsNotifications: Bool = true) throws {
        self.databaseURL = databaseURL
        self.postsNotifications = postsNotifications && (databaseURL != nil)
        let path: String
        if let url = databaseURL {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            path = url.path
        } else {
            path = ":memory:"
        }

        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let rc = sqlite3_open_v2(path, &handle, flags, nil)
        guard rc == SQLITE_OK, let handle else {
            let msg = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "code \(rc)"
            if let handle { sqlite3_close(handle) }
            throw SQLiteStoreError.openFailed(path, msg)
        }
        self.db = handle

        sqlite3_busy_timeout(handle, 5000)
        try exec("PRAGMA foreign_keys = ON;")
        if databaseURL != nil {
            let currentMode = scalarText("PRAGMA journal_mode;")?.lowercased()
            if currentMode != "wal" {
                try? exec("PRAGMA journal_mode = WAL;")
            }
            try exec("PRAGMA synchronous = NORMAL;")
        }
        try migrate()
        try prepareReferenceJournal()
    }

    deinit {
        lock.lock()
        defer { lock.unlock() }
        if let db {
            sqlite3_close(db)
            self.db = nil
        }
    }

    // MARK: - Migrations

    private func migrate() throws {
        try exec("""
        CREATE TABLE IF NOT EXISTS schema_migrations (
            version INTEGER PRIMARY KEY,
            applied_at REAL NOT NULL
        );
        """)

        let currentVersion = scalarInt("SELECT COALESCE(MAX(version), 0) FROM schema_migrations;") ?? 0
        if currentVersion < 1 {
            try withTransaction(notify: false) {
                try exec("""
                CREATE TABLE IF NOT EXISTS atoms (
                    id TEXT PRIMARY KEY,
                    content_hash TEXT NOT NULL,
                    kind TEXT NOT NULL,
                    title TEXT NOT NULL,
                    summary TEXT NOT NULL,
                    body TEXT NOT NULL,
                    vault_id TEXT NOT NULL,
                    ring INTEGER NOT NULL,
                    harness_id TEXT NOT NULL,
                    repo_slug TEXT NOT NULL,
                    valid_as_of_commit TEXT NOT NULL,
                    cited_paths_json TEXT NOT NULL,
                    error_sig TEXT NOT NULL,
                    confidence REAL NOT NULL,
                    synaptic_weight REAL NOT NULL,
                    recall_count INTEGER NOT NULL,
                    pinned INTEGER NOT NULL,
                    corroboration_count INTEGER NOT NULL,
                    trust_tier TEXT NOT NULL,
                    superseded_by TEXT,
                    freshness TEXT NOT NULL,
                    drifted_file_count INTEGER NOT NULL,
                    created_at REAL NOT NULL,
                    last_recalled_at REAL NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_atoms_vault ON atoms(vault_id);
                CREATE INDEX IF NOT EXISTS idx_atoms_repo ON atoms(repo_slug);
                CREATE INDEX IF NOT EXISTS idx_atoms_hash ON atoms(content_hash);
                CREATE INDEX IF NOT EXISTS idx_atoms_freshness ON atoms(freshness);

                CREATE VIRTUAL TABLE IF NOT EXISTS atoms_fts USING fts5(
                    id UNINDEXED,
                    title,
                    summary,
                    body,
                    error_sig,
                    cited_paths,
                    tokenize = "unicode61 tokenchars '_.-/'"
                );

                CREATE TABLE IF NOT EXISTS atom_vectors (
                    atom_id TEXT NOT NULL,
                    embedder_id TEXT NOT NULL,
                    dims INTEGER NOT NULL,
                    quantization TEXT NOT NULL,
                    blob BLOB NOT NULL,
                    scale REAL NOT NULL,
                    updated_at REAL NOT NULL,
                    PRIMARY KEY (atom_id, embedder_id),
                    FOREIGN KEY (atom_id) REFERENCES atoms(id) ON DELETE CASCADE
                );

                CREATE TABLE IF NOT EXISTS graph_edges (
                    id TEXT PRIMARY KEY,
                    from_id TEXT NOT NULL,
                    to_id TEXT NOT NULL,
                    relation TEXT NOT NULL,
                    weight REAL NOT NULL,
                    created_at REAL NOT NULL,
                    UNIQUE(from_id, to_id, relation)
                );
                CREATE INDEX IF NOT EXISTS idx_edges_from ON graph_edges(from_id);
                CREATE INDEX IF NOT EXISTS idx_edges_to ON graph_edges(to_id);

                CREATE TABLE IF NOT EXISTS episodes (
                    id TEXT PRIMARY KEY,
                    harness_id TEXT NOT NULL,
                    repo_slug TEXT NOT NULL,
                    title TEXT NOT NULL,
                    raw_output TEXT NOT NULL,
                    verified_fix INTEGER NOT NULL,
                    error_sig TEXT NOT NULL,
                    cited_path TEXT NOT NULL,
                    byte_offset INTEGER NOT NULL,
                    timestamp REAL NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_episodes_ts ON episodes(timestamp DESC);

                CREATE TABLE IF NOT EXISTS ingest_events (
                    id TEXT PRIMARY KEY,
                    harness_id TEXT NOT NULL,
                    source_path TEXT NOT NULL,
                    repo_slug TEXT NOT NULL,
                    lines_read INTEGER NOT NULL,
                    bytes_read INTEGER NOT NULL,
                    episodes_count INTEGER NOT NULL,
                    fixes_promoted INTEGER NOT NULL,
                    noise_stripped INTEGER NOT NULL,
                    duplicates_folded INTEGER NOT NULL,
                    byte_offset INTEGER NOT NULL,
                    latency_ms REAL NOT NULL,
                    timestamp REAL NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_ingest_ts ON ingest_events(timestamp DESC);

                CREATE TABLE IF NOT EXISTS jsonl_cursors (
                    path TEXT PRIMARY KEY,
                    byte_offset INTEGER NOT NULL,
                    harness_id TEXT NOT NULL,
                    repo_slug TEXT NOT NULL,
                    updated_at REAL NOT NULL
                );

                CREATE TABLE IF NOT EXISTS airlock_envelopes (
                    atom_hash TEXT PRIMARY KEY,
                    payload_json TEXT NOT NULL,
                    approved INTEGER NOT NULL,
                    created_at REAL NOT NULL
                );

                CREATE TABLE IF NOT EXISTS dead_letters (
                    id TEXT PRIMARY KEY,
                    reason TEXT NOT NULL,
                    atom_id TEXT NOT NULL,
                    detail TEXT NOT NULL,
                    timestamp REAL NOT NULL
                );

                CREATE TABLE IF NOT EXISTS route_rules (
                    id TEXT PRIMARY KEY,
                    sort_order INTEGER NOT NULL,
                    rule_json TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS repo_policies (
                    repo_match TEXT PRIMARY KEY,
                    policy_json TEXT NOT NULL
                );

                CREATE TABLE IF NOT EXISTS peers (
                    id TEXT PRIMARY KEY,
                    peer_json TEXT NOT NULL,
                    updated_at REAL NOT NULL
                );

                CREATE TABLE IF NOT EXISTS kv_meta (
                    key TEXT PRIMARY KEY,
                    value TEXT NOT NULL,
                    updated_at REAL NOT NULL
                );

                INSERT OR IGNORE INTO schema_migrations(version, applied_at) VALUES (1, \(Date().timeIntervalSince1970));
                """)
            }
        }

        // Two development lines used version 2 for different changes, so a store can have either half. This completes both.
        if currentVersion < 3 {
            let hasEvidence = scalarInt("SELECT COUNT(*) FROM pragma_table_info('episodes') WHERE name = 'check_evidence';") ?? 0
            try withTransaction(notify: false) {
                // Existing booleans carry no portable evidence.
                if hasEvidence == 0 { try exec("ALTER TABLE episodes ADD COLUMN check_evidence TEXT;") }
                try exec("""
                CREATE TABLE IF NOT EXISTS usage_signals (
                    id TEXT PRIMARY KEY,
                    surface TEXT NOT NULL,
                    event_type TEXT NOT NULL,
                    query TEXT NOT NULL,
                    query_class TEXT NOT NULL,
                    atom_id TEXT NOT NULL,
                    hit_ids_json TEXT NOT NULL,
                    latency_ms REAL NOT NULL,
                    used_tokens INTEGER NOT NULL,
                    budget_tokens INTEGER NOT NULL,
                    created_at REAL NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_usage_signals_ts ON usage_signals(created_at DESC);
                CREATE INDEX IF NOT EXISTS idx_usage_signals_atom ON usage_signals(atom_id);
                CREATE INDEX IF NOT EXISTS idx_usage_signals_event ON usage_signals(event_type);

                CREATE TABLE IF NOT EXISTS engine_policy_revisions (
                    revision INTEGER PRIMARY KEY AUTOINCREMENT,
                    policy_json TEXT NOT NULL,
                    rationale TEXT NOT NULL,
                    trigger TEXT NOT NULL,
                    metrics_before_json TEXT NOT NULL,
                    metrics_after_json TEXT NOT NULL,
                    active INTEGER NOT NULL,
                    frozen INTEGER NOT NULL,
                    created_at REAL NOT NULL
                );

                CREATE TABLE IF NOT EXISTS quarantined_atoms (
                    atom_id TEXT PRIMARY KEY,
                    atom_json TEXT NOT NULL,
                    reason TEXT NOT NULL,
                    noise_score REAL NOT NULL,
                    pattern_signature TEXT NOT NULL,
                    quarantined_at REAL NOT NULL
                );
                CREATE INDEX IF NOT EXISTS idx_quarantined_ts ON quarantined_atoms(quarantined_at DESC);

                CREATE TABLE IF NOT EXISTS learned_noise_patterns (
                    signature TEXT PRIMARY KEY,
                    pattern TEXT NOT NULL,
                    source TEXT NOT NULL,
                    hit_count INTEGER NOT NULL,
                    active INTEGER NOT NULL,
                    created_at REAL NOT NULL
                );

                INSERT OR IGNORE INTO schema_migrations(version, applied_at) VALUES (2, \(Date().timeIntervalSince1970)), (3, \(Date().timeIntervalSince1970));
                """)
            }
        }
    }

    // MARK: - Low-Level SQLite Helpers

    private func lastErrorMessage() -> String {
        guard let db else { return "database closed" }
        return String(cString: sqlite3_errmsg(db))
    }

    private func exec(_ sql: String) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { throw SQLiteStoreError.execFailed(sql, "database closed") }
        var attempts = 0
        while true {
            var errMsg: UnsafeMutablePointer<CChar>?
            let rc = sqlite3_exec(db, sql, nil, nil, &errMsg)
            if rc == SQLITE_OK { return }
            let msg = errMsg.map { String(cString: $0) } ?? lastErrorMessage()
            if let errMsg { sqlite3_free(errMsg) }
            if (rc == SQLITE_BUSY || rc == SQLITE_LOCKED) && attempts < 10 {
                attempts += 1
                usleep(UInt32(5_000 * attempts))
                continue
            }
            throw SQLiteStoreError.execFailed(sql, msg)
        }
    }

    private func scalarText(_ sql: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return nil }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return columnText(stmt, index: 0)
    }

    private func scalarInt(_ sql: String) -> Int? {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { return nil }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return nil }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    private func prepare(_ sql: String) throws -> OpaquePointer {
        guard let db else { throw SQLiteStoreError.prepareFailed(sql, "database closed") }
        var stmt: OpaquePointer?
        let rc = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard rc == SQLITE_OK, let stmt else {
            throw SQLiteStoreError.prepareFailed(sql, lastErrorMessage())
        }
        return stmt
    }

    private func stepDone(_ stmt: OpaquePointer) throws {
        var attempts = 0
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_DONE || rc == SQLITE_ROW { return }
            if (rc == SQLITE_BUSY || rc == SQLITE_LOCKED) && attempts < 10 {
                attempts += 1
                sqlite3_reset(stmt)
                usleep(UInt32(5_000 * attempts))
                continue
            }
            throw SQLiteStoreError.stepFailed(lastErrorMessage())
        }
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

    private func bindBlob(_ stmt: OpaquePointer, index: Int32, data: Data) {
        _ = data.withUnsafeBytes { raw in
            if let base = raw.baseAddress {
                sqlite3_bind_blob(stmt, index, base, Int32(data.count), sqliteTransient)
            } else {
                sqlite3_bind_zeroblob(stmt, index, 0)
            }
        }
    }

    private func columnText(_ stmt: OpaquePointer, index: Int32) -> String {
        guard let ptr = sqlite3_column_text(stmt, index) else { return "" }
        return String(cString: ptr)
    }

    private func columnOptionalText(_ stmt: OpaquePointer, index: Int32) -> String? {
        guard sqlite3_column_type(stmt, index) != SQLITE_NULL,
              let ptr = sqlite3_column_text(stmt, index) else {
            return nil
        }
        return String(cString: ptr)
    }

    private func columnBlob(_ stmt: OpaquePointer, index: Int32) -> Data {
        let len = Int(sqlite3_column_bytes(stmt, index))
        guard len > 0, let ptr = sqlite3_column_blob(stmt, index) else { return Data() }
        return Data(bytes: ptr, count: len)
    }

    public func withTransaction(notify: Bool = true, _ body: () throws -> Void) throws {
        lock.lock()
        var committed = false
        defer {
            lock.unlock()
            if committed && notify && postsNotifications {
                DarwinNotify.post(FerroMemoriesConstants.dbChangedNotification)
            }
        }
        var beginAttempts = 0
        while true {
            do {
                try exec("BEGIN IMMEDIATE;")
                break
            } catch SQLiteStoreError.execFailed(_, let msg) where msg.localizedCaseInsensitiveContains("busy") || msg.localizedCaseInsensitiveContains("locked") {
                beginAttempts += 1
                if beginAttempts >= 20 { throw SQLiteStoreError.execFailed("BEGIN IMMEDIATE;", msg) }
                usleep(UInt32(10_000 * beginAttempts))
            }
        }
        do {
            try body()
            try exec("COMMIT;")
            committed = true
        } catch {
            try? exec("ROLLBACK;")
            throw error
        }
    }

    public func postChangedNotification() {
        if postsNotifications {
            DarwinNotify.post(FerroMemoriesConstants.dbChangedNotification)
        }
    }

    /// Returns SQLite's `PRAGMA data_version`, which increments ONLY when an external
    /// connection modifies the database (unchanged by writes on this connection).
    public func dataVersion() -> Int {
        scalarInt("PRAGMA data_version;") ?? 0
    }

    // MARK: - Atoms & FTS5

    public func upsertAtom(_ atom: MemoryAtom, notify: Bool = true) throws {
        try withTransaction(notify: notify) {
            try upsertAtomUnwrapped(atom)
        }
    }

    public func upsertAtoms(_ atoms: [MemoryAtom], notify: Bool = true) throws {
        guard !atoms.isEmpty else { return }
        try withTransaction(notify: notify) {
            for atom in atoms {
                try upsertAtomUnwrapped(atom)
            }
        }
    }

    private func upsertAtomUnwrapped(_ atom: MemoryAtom) throws {
        let citedJson = (try? encoder.encode(atom.citedPaths)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        let sql = """
        INSERT INTO atoms (
            id, content_hash, kind, title, summary, body, vault_id, ring,
            harness_id, repo_slug, valid_as_of_commit, cited_paths_json, error_sig,
            confidence, synaptic_weight, recall_count, pinned, corroboration_count,
            trust_tier, superseded_by, freshness, drifted_file_count, created_at, last_recalled_at
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            content_hash=excluded.content_hash, kind=excluded.kind, title=excluded.title,
            summary=excluded.summary, body=excluded.body, vault_id=excluded.vault_id,
            ring=excluded.ring, harness_id=excluded.harness_id, repo_slug=excluded.repo_slug,
            valid_as_of_commit=excluded.valid_as_of_commit, cited_paths_json=excluded.cited_paths_json,
            error_sig=excluded.error_sig, confidence=excluded.confidence,
            synaptic_weight=excluded.synaptic_weight, recall_count=excluded.recall_count,
            pinned=excluded.pinned, corroboration_count=excluded.corroboration_count,
            trust_tier=excluded.trust_tier, superseded_by=excluded.superseded_by,
            freshness=excluded.freshness, drifted_file_count=excluded.drifted_file_count,
            created_at=excluded.created_at, last_recalled_at=excluded.last_recalled_at;
        """
        let stmt = try prepare(sql)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: atom.id)
        bindText(stmt, index: 2, value: atom.contentHash)
        bindText(stmt, index: 3, value: atom.kind.rawValue)
        bindText(stmt, index: 4, value: atom.title)
        bindText(stmt, index: 5, value: atom.summary)
        bindText(stmt, index: 6, value: atom.body)
        bindText(stmt, index: 7, value: atom.vaultId)
        sqlite3_bind_int(stmt, 8, Int32(atom.ring.rawValue))
        bindText(stmt, index: 9, value: atom.harnessId)
        bindText(stmt, index: 10, value: atom.repoSlug)
        bindText(stmt, index: 11, value: atom.validAsOfCommit)
        bindText(stmt, index: 12, value: citedJson)
        bindText(stmt, index: 13, value: atom.errorSig)
        sqlite3_bind_double(stmt, 14, atom.confidence)
        sqlite3_bind_double(stmt, 15, atom.synapticWeight)
        sqlite3_bind_int64(stmt, 16, Int64(atom.recallCount))
        sqlite3_bind_int(stmt, 17, atom.pinned ? 1 : 0)
        sqlite3_bind_int64(stmt, 18, Int64(atom.corroborationCount))
        bindText(stmt, index: 19, value: atom.trustTier.rawValue)
        bindOptionalText(stmt, index: 20, value: atom.supersededBy)
        bindText(stmt, index: 21, value: atom.freshness.rawValue)
        sqlite3_bind_int64(stmt, 22, Int64(atom.driftedFileCount))
        sqlite3_bind_double(stmt, 23, atom.createdAt.timeIntervalSince1970)
        sqlite3_bind_double(stmt, 24, atom.lastRecalledAt.timeIntervalSince1970)
        try stepDone(stmt)

        // Sync FTS5 row
        let delFts = try prepare("DELETE FROM atoms_fts WHERE id = ?;")
        defer { sqlite3_finalize(delFts) }
        bindText(delFts, index: 1, value: atom.id)
        try stepDone(delFts)

        let insFts = try prepare("INSERT INTO atoms_fts (id, title, summary, body, error_sig, cited_paths) VALUES (?, ?, ?, ?, ?, ?);")
        defer { sqlite3_finalize(insFts) }
        bindText(insFts, index: 1, value: atom.id)
        bindText(insFts, index: 2, value: atom.title)
        bindText(insFts, index: 3, value: atom.summary)
        bindText(insFts, index: 4, value: atom.body)
        bindText(insFts, index: 5, value: atom.errorSig)
        bindText(insFts, index: 6, value: atom.citedPaths.joined(separator: " "))
        try stepDone(insFts)
    }

    public func deleteAtom(id: String, notify: Bool = true) throws -> Bool {
        var deleted = false
        try withTransaction(notify: notify) {
            let stmt = try prepare("DELETE FROM atoms WHERE id = ?;")
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, index: 1, value: id)
            try stepDone(stmt)
            if let db { deleted = sqlite3_changes(db) > 0 }

            let delFts = try prepare("DELETE FROM atoms_fts WHERE id = ?;")
            defer { sqlite3_finalize(delFts) }
            bindText(delFts, index: 1, value: id)
            try stepDone(delFts)
        }
        return deleted
    }

    public func listAtoms() -> [MemoryAtom] {
        lock.lock()
        defer { lock.unlock() }
        let sql = """
        SELECT id, content_hash, kind, title, summary, body, vault_id, ring,
               harness_id, repo_slug, valid_as_of_commit, cited_paths_json, error_sig,
               confidence, synaptic_weight, recall_count, pinned, corroboration_count,
               trust_tier, superseded_by, freshness, drifted_file_count, created_at, last_recalled_at
        FROM atoms ORDER BY created_at DESC;
        """
        guard let stmt = try? prepare(sql) else { return [] }
        defer { sqlite3_finalize(stmt) }
        var out: [MemoryAtom] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = columnText(stmt, index: 0)
            let hash = columnText(stmt, index: 1)
            let kind = AtomKind(rawValue: columnText(stmt, index: 2)) ?? .openThread
            let title = columnText(stmt, index: 3)
            let summary = columnText(stmt, index: 4)
            let body = columnText(stmt, index: 5)
            let vaultId = columnText(stmt, index: 6)
            let ring = TrustRing(rawValue: Int(sqlite3_column_int(stmt, 7))) ?? .ring1Personal
            let harnessId = columnText(stmt, index: 8)
            let repoSlug = columnText(stmt, index: 9)
            let commit = columnText(stmt, index: 10)
            let citedJson = columnText(stmt, index: 11)
            let cited = (try? decoder.decode([String].self, from: Data(citedJson.utf8))) ?? []
            let errSig = columnText(stmt, index: 12)
            let confidence = sqlite3_column_double(stmt, 13)
            let weight = sqlite3_column_double(stmt, 14)
            let recallCount = Int(sqlite3_column_int64(stmt, 15))
            let pinned = sqlite3_column_int(stmt, 16) != 0
            let corrob = Int(sqlite3_column_int64(stmt, 17))
            let trust = TrustTier(rawValue: columnText(stmt, index: 18)) ?? .selfAuthored
            let supersededBy = columnOptionalText(stmt, index: 19)
            let freshness = FreshnessState(rawValue: columnText(stmt, index: 20)) ?? .fresh
            let driftedCount = Int(sqlite3_column_int64(stmt, 21))
            let createdAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 22))
            let lastRecalledAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 23))

            var atom = MemoryAtom(
                id: id,
                kind: kind,
                title: title,
                summary: summary,
                body: body,
                vaultId: vaultId,
                ring: ring,
                harnessId: harnessId,
                repoSlug: repoSlug,
                validAsOfCommit: commit,
                citedPaths: cited,
                errorSig: errSig,
                confidence: confidence,
                synapticWeight: weight,
                recallCount: recallCount,
                pinned: pinned,
                corroborationCount: corrob,
                trustTier: trust,
                supersededBy: supersededBy,
                freshness: freshness,
                driftedFileCount: driftedCount,
                createdAt: createdAt,
                lastRecalledAt: lastRecalledAt
            )
            atom.contentHash = hash
            out.append(atom)
        }
        return out
    }

    /// Queries SQLite FTS5 BM25F (`atoms_fts`) returning ranked `(atomId, normalizedScore)`.
    public func ftsSearch(query: String, limit: Int = 50) -> [(id: String, score: Double)] {
        let tokens = CodeTokenizer.tokenize(query).filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return [] }
        let safeTerms = tokens.prefix(12).map { tk -> String in
            let escaped = tk.replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(escaped)\"*"
        }
        let matchExpr = safeTerms.joined(separator: " OR ")

        lock.lock()
        defer { lock.unlock() }
        // bm25 weights: id(0), title(3.0), summary(2.0), body(1.0), error_sig(5.0), cited_paths(3.0)
        let sql = "SELECT id, bm25(atoms_fts, 0.0, 3.0, 2.0, 1.0, 5.0, 3.0) AS rank FROM atoms_fts WHERE atoms_fts MATCH ? ORDER BY rank LIMIT ?;"
        guard let stmt = try? prepare(sql) else { return [] }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: matchExpr)
        sqlite3_bind_int(stmt, 2, Int32(max(1, limit)))

        var rows: [(String, Double)] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let id = columnText(stmt, index: 0)
            let rawRank = sqlite3_column_double(stmt, 1) // negative = better in SQLite bm25
            let positive = max(0.0, -rawRank)
            let normalized = positive / (1.0 + positive)
            rows.append((id, normalized))
        }
        return rows
    }

    // MARK: - Atom Vectors

    public func upsertVector(_ record: AtomVectorRecord, notify: Bool = false) throws {
        try withTransaction(notify: notify) {
            let sql = """
            INSERT INTO atom_vectors (atom_id, embedder_id, dims, quantization, blob, scale, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(atom_id, embedder_id) DO UPDATE SET
                dims=excluded.dims, quantization=excluded.quantization,
                blob=excluded.blob, scale=excluded.scale, updated_at=excluded.updated_at;
            """
            let stmt = try prepare(sql)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, index: 1, value: record.atomId)
            bindText(stmt, index: 2, value: record.embedderId)
            sqlite3_bind_int64(stmt, 3, Int64(record.dims))
            bindText(stmt, index: 4, value: record.quantization)
            bindBlob(stmt, index: 5, data: record.blob)
            sqlite3_bind_double(stmt, 6, Double(record.scale))
            sqlite3_bind_double(stmt, 7, record.updatedAt.timeIntervalSince1970)
            try stepDone(stmt)
        }
    }

    public func getVector(atomId: String, embedderId: String) -> AtomVectorRecord? {
        lock.lock()
        defer { lock.unlock() }
        let sql = "SELECT atom_id, embedder_id, dims, quantization, blob, scale, updated_at FROM atom_vectors WHERE atom_id = ? AND embedder_id = ?;"
        guard let stmt = try? prepare(sql) else { return nil }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: atomId)
        bindText(stmt, index: 2, value: embedderId)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return AtomVectorRecord(
            atomId: columnText(stmt, index: 0),
            embedderId: columnText(stmt, index: 1),
            dims: Int(sqlite3_column_int64(stmt, 2)),
            quantization: columnText(stmt, index: 3),
            blob: columnBlob(stmt, index: 4),
            scale: Float(sqlite3_column_double(stmt, 5)),
            updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 6))
        )
    }

    public func listVectors(embedderId: String? = nil) -> [AtomVectorRecord] {
        lock.lock()
        defer { lock.unlock() }
        let sql: String
        if embedderId != nil {
            sql = "SELECT atom_id, embedder_id, dims, quantization, blob, scale, updated_at FROM atom_vectors WHERE embedder_id = ?;"
        } else {
            sql = "SELECT atom_id, embedder_id, dims, quantization, blob, scale, updated_at FROM atom_vectors;"
        }
        guard let stmt = try? prepare(sql) else { return [] }
        defer { sqlite3_finalize(stmt) }
        if let embedderId { bindText(stmt, index: 1, value: embedderId) }
        var out: [AtomVectorRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(AtomVectorRecord(
                atomId: columnText(stmt, index: 0),
                embedderId: columnText(stmt, index: 1),
                dims: Int(sqlite3_column_int64(stmt, 2)),
                quantization: columnText(stmt, index: 3),
                blob: columnBlob(stmt, index: 4),
                scale: Float(sqlite3_column_double(stmt, 5)),
                updatedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 6))
            ))
        }
        return out
    }

    public func deleteVectors(atomId: String) throws {
        try withTransaction(notify: false) {
            let stmt = try prepare("DELETE FROM atom_vectors WHERE atom_id = ?;")
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, index: 1, value: atomId)
            try stepDone(stmt)
        }
    }

    // MARK: - Graph Edges

    public func upsertGraphEdge(_ edge: GraphEdge, notify: Bool = true) throws {
        try withTransaction(notify: notify) {
            let sql = """
            INSERT INTO graph_edges (id, from_id, to_id, relation, weight, created_at)
            VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(from_id, to_id, relation) DO UPDATE SET
                weight=excluded.weight, created_at=excluded.created_at;
            """
            let stmt = try prepare(sql)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, index: 1, value: edge.id)
            bindText(stmt, index: 2, value: edge.fromId)
            bindText(stmt, index: 3, value: edge.toId)
            bindText(stmt, index: 4, value: edge.relation)
            sqlite3_bind_double(stmt, 5, edge.weight)
            sqlite3_bind_double(stmt, 6, edge.createdAt.timeIntervalSince1970)
            try stepDone(stmt)
        }
    }

    public func listGraphEdges(for nodeId: String? = nil) -> [GraphEdge] {
        lock.lock()
        defer { lock.unlock() }
        let sql: String
        if nodeId != nil {
            sql = "SELECT id, from_id, to_id, relation, weight, created_at FROM graph_edges WHERE from_id = ? OR to_id = ? ORDER BY weight DESC;"
        } else {
            sql = "SELECT id, from_id, to_id, relation, weight, created_at FROM graph_edges ORDER BY created_at DESC;"
        }
        guard let stmt = try? prepare(sql) else { return [] }
        defer { sqlite3_finalize(stmt) }
        if let nodeId {
            bindText(stmt, index: 1, value: nodeId)
            bindText(stmt, index: 2, value: nodeId)
        }
        var out: [GraphEdge] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(GraphEdge(
                id: columnText(stmt, index: 0),
                fromId: columnText(stmt, index: 1),
                toId: columnText(stmt, index: 2),
                relation: columnText(stmt, index: 3),
                weight: sqlite3_column_double(stmt, 4),
                createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 5))
            ))
        }
        return out
    }

    public func deleteGraphEdge(id: String, notify: Bool = true) throws -> Bool {
        var deleted = false
        try withTransaction(notify: notify) {
            let stmt = try prepare("DELETE FROM graph_edges WHERE id = ?;")
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, index: 1, value: id)
            try stepDone(stmt)
            if let db { deleted = sqlite3_changes(db) > 0 }
        }
        return deleted
    }

    // MARK: - Episodes

    public func appendEpisodes(_ episodes: [EpisodicTurn], notify: Bool = false) throws {
        guard !episodes.isEmpty else { return }
        try withTransaction(notify: notify) {
            let sql = """
            INSERT OR REPLACE INTO episodes (
                id, harness_id, repo_slug, title, raw_output, verified_fix, error_sig, cited_path, byte_offset, timestamp, check_evidence
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            let stmt = try prepare(sql)
            defer { sqlite3_finalize(stmt) }
            for ep in episodes {
                sqlite3_reset(stmt)
                bindText(stmt, index: 1, value: ep.id)
                bindText(stmt, index: 2, value: ep.harnessId)
                bindText(stmt, index: 3, value: ep.repoSlug)
                bindText(stmt, index: 4, value: ep.title)
                bindText(stmt, index: 5, value: ep.rawOutput)
                sqlite3_bind_int(stmt, 6, ep.verifiedFix ? 1 : 0)
                bindText(stmt, index: 7, value: ep.errorSig)
                bindText(stmt, index: 8, value: ep.citedPath)
                sqlite3_bind_int64(stmt, 9, Int64(bitPattern: ep.byteOffset))
                sqlite3_bind_double(stmt, 10, ep.timestamp.timeIntervalSince1970)
                if let evidence = ep.evidence, ep.verifiedFix {
                    let encoded = try JSONEncoder().encode(evidence)
                    bindText(stmt, index: 11, value: String(decoding: encoded, as: UTF8.self))
                } else {
                    sqlite3_bind_null(stmt, 11)
                }
                try stepDone(stmt)
            }
        }
    }

    public func listEpisodes(limit: Int = 500) -> [EpisodicTurn] {
        lock.lock()
        defer { lock.unlock() }
        let sql = """
        SELECT id, harness_id, repo_slug, title, raw_output, verified_fix, error_sig, cited_path, byte_offset, timestamp, check_evidence
        FROM episodes ORDER BY timestamp DESC LIMIT ?;
        """
        guard let stmt = try? prepare(sql) else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, Int32(max(1, limit)))
        var out: [EpisodicTurn] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(EpisodicTurn(
                id: columnText(stmt, index: 0),
                harnessId: columnText(stmt, index: 1),
                repoSlug: columnText(stmt, index: 2),
                title: columnText(stmt, index: 3),
                rawOutput: columnText(stmt, index: 4),
                verifiedFix: sqlite3_column_int(stmt, 5) != 0,
                errorSig: columnText(stmt, index: 6),
                citedPath: columnText(stmt, index: 7),
                byteOffset: UInt64(bitPattern: sqlite3_column_int64(stmt, 8)),
                timestamp: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 9)),
                evidence: try? JSONDecoder().decode(FixEvidence.self, from: Data(columnText(stmt, index: 10).utf8))
            ))
        }
        return out
    }

    public func episodesCount() -> Int {
        scalarInt("SELECT COUNT(*) FROM episodes;") ?? 0
    }

    // MARK: - Ingest Events & JSONL Cursors

    public func recordIngestEvent(_ ev: IngestEvent, notify: Bool = true) throws {
        try withTransaction(notify: notify) {
            let sql = """
            INSERT OR REPLACE INTO ingest_events (
                id, harness_id, source_path, repo_slug, lines_read, bytes_read,
                episodes_count, fixes_promoted, noise_stripped, duplicates_folded,
                byte_offset, latency_ms, timestamp
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
            """
            let stmt = try prepare(sql)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, index: 1, value: ev.id)
            bindText(stmt, index: 2, value: ev.harnessId)
            bindText(stmt, index: 3, value: ev.sourcePath)
            bindText(stmt, index: 4, value: ev.repoSlug)
            sqlite3_bind_int64(stmt, 5, Int64(ev.linesRead))
            sqlite3_bind_int64(stmt, 6, Int64(ev.bytesRead))
            sqlite3_bind_int64(stmt, 7, Int64(ev.episodesCount))
            sqlite3_bind_int64(stmt, 8, Int64(ev.fixesPromoted))
            sqlite3_bind_int64(stmt, 9, Int64(ev.noiseStripped))
            sqlite3_bind_int64(stmt, 10, Int64(ev.duplicatesFolded))
            sqlite3_bind_int64(stmt, 11, Int64(bitPattern: ev.byteOffset))
            sqlite3_bind_double(stmt, 12, ev.latencyMs)
            sqlite3_bind_double(stmt, 13, ev.timestamp.timeIntervalSince1970)
            try stepDone(stmt)
        }
    }

    public func listIngestEvents(limit: Int = 200) -> [IngestEvent] {
        lock.lock()
        defer { lock.unlock() }
        let sql = """
        SELECT id, harness_id, source_path, repo_slug, lines_read, bytes_read,
               episodes_count, fixes_promoted, noise_stripped, duplicates_folded,
               byte_offset, latency_ms, timestamp
        FROM ingest_events ORDER BY timestamp DESC LIMIT ?;
        """
        guard let stmt = try? prepare(sql) else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int(stmt, 1, Int32(max(1, limit)))
        var out: [IngestEvent] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(IngestEvent(
                id: columnText(stmt, index: 0),
                harnessId: columnText(stmt, index: 1),
                sourcePath: columnText(stmt, index: 2),
                repoSlug: columnText(stmt, index: 3),
                linesRead: Int(sqlite3_column_int64(stmt, 4)),
                bytesRead: Int(sqlite3_column_int64(stmt, 5)),
                episodesCount: Int(sqlite3_column_int64(stmt, 6)),
                fixesPromoted: Int(sqlite3_column_int64(stmt, 7)),
                noiseStripped: Int(sqlite3_column_int64(stmt, 8)),
                duplicatesFolded: Int(sqlite3_column_int64(stmt, 9)),
                byteOffset: UInt64(bitPattern: sqlite3_column_int64(stmt, 10)),
                latencyMs: sqlite3_column_double(stmt, 11),
                timestamp: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 12))
            ))
        }
        return out
    }

    public func getCursor(path: String) -> UInt64 {
        lock.lock()
        defer { lock.unlock() }
        guard let stmt = try? prepare("SELECT byte_offset FROM jsonl_cursors WHERE path = ?;") else { return 0 }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: path)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return UInt64(bitPattern: sqlite3_column_int64(stmt, 0))
    }

    public func setCursor(path: String, offset: UInt64, harnessId: String, repoSlug: String, notify: Bool = false) throws {
        try withTransaction(notify: notify) {
            let sql = """
            INSERT INTO jsonl_cursors (path, byte_offset, harness_id, repo_slug, updated_at)
            VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(path) DO UPDATE SET
                byte_offset=excluded.byte_offset, harness_id=excluded.harness_id,
                repo_slug=excluded.repo_slug, updated_at=excluded.updated_at;
            """
            let stmt = try prepare(sql)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, index: 1, value: path)
            sqlite3_bind_int64(stmt, 2, Int64(bitPattern: offset))
            bindText(stmt, index: 3, value: harnessId)
            bindText(stmt, index: 4, value: repoSlug)
            sqlite3_bind_double(stmt, 5, Date().timeIntervalSince1970)
            try stepDone(stmt)
        }
    }

    // MARK: - Airlock Envelopes & Dead Letters

    public func upsertAirlock(_ env: SynapseEnvelope, notify: Bool = true) throws {
        let json = (try? encoder.encode(env)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        try withTransaction(notify: notify) {
            let sql = """
            INSERT INTO airlock_envelopes (atom_hash, payload_json, approved, created_at)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(atom_hash) DO UPDATE SET
                payload_json=excluded.payload_json, approved=excluded.approved;
            """
            let stmt = try prepare(sql)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, index: 1, value: env.atomHash)
            bindText(stmt, index: 2, value: json)
            sqlite3_bind_int(stmt, 3, env.approved ? 1 : 0)
            sqlite3_bind_double(stmt, 4, Date().timeIntervalSince1970)
            try stepDone(stmt)
        }
    }

    public func listAirlock() -> [SynapseEnvelope] {
        lock.lock()
        defer { lock.unlock() }
        guard let stmt = try? prepare("SELECT payload_json, approved FROM airlock_envelopes ORDER BY created_at DESC;") else { return [] }
        defer { sqlite3_finalize(stmt) }
        var out: [SynapseEnvelope] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let json = columnText(stmt, index: 0)
            let approved = sqlite3_column_int(stmt, 1) != 0
            if var env = try? decoder.decode(SynapseEnvelope.self, from: Data(json.utf8)) {
                env.approved = approved
                out.append(env)
            }
        }
        return out
    }

    public func setAirlockApproved(atomHash: String, approved: Bool, notify: Bool = true) throws -> Bool {
        var updated = false
        try withTransaction(notify: notify) {
            let stmt = try prepare("UPDATE airlock_envelopes SET approved = ? WHERE atom_hash = ?;")
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int(stmt, 1, approved ? 1 : 0)
            bindText(stmt, index: 2, value: atomHash)
            try stepDone(stmt)
            if let db { updated = sqlite3_changes(db) > 0 }
        }
        return updated
    }

    public func deleteAirlock(atomHash: String, notify: Bool = true) throws {
        try withTransaction(notify: notify) {
            let stmt = try prepare("DELETE FROM airlock_envelopes WHERE atom_hash = ?;")
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, index: 1, value: atomHash)
            try stepDone(stmt)
        }
    }

    public func appendDeadLetter(_ entry: DeadLetterEntry, notify: Bool = true) throws {
        try withTransaction(notify: notify) {
            let stmt = try prepare("INSERT OR REPLACE INTO dead_letters (id, reason, atom_id, detail, timestamp) VALUES (?, ?, ?, ?, ?);")
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, index: 1, value: entry.id)
            bindText(stmt, index: 2, value: entry.reason)
            bindText(stmt, index: 3, value: entry.atomId)
            bindText(stmt, index: 4, value: entry.detail)
            sqlite3_bind_double(stmt, 5, entry.timestamp.timeIntervalSince1970)
            try stepDone(stmt)
        }
    }

    public func listDeadLetters() -> [DeadLetterEntry] {
        lock.lock()
        defer { lock.unlock() }
        guard let stmt = try? prepare("SELECT reason, atom_id, detail, timestamp FROM dead_letters ORDER BY timestamp DESC;") else { return [] }
        defer { sqlite3_finalize(stmt) }
        var out: [DeadLetterEntry] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(DeadLetterEntry(
                reason: columnText(stmt, index: 0),
                atomId: columnText(stmt, index: 1),
                detail: columnText(stmt, index: 2),
                timestamp: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 3))
            ))
        }
        return out
    }

    // MARK: - Route Rules & Repo Policies

    public func saveRouteRules(_ rules: [RouteRule], notify: Bool = true) throws {
        try withTransaction(notify: notify) {
            try exec("DELETE FROM route_rules;")
            let stmt = try prepare("INSERT INTO route_rules (id, sort_order, rule_json) VALUES (?, ?, ?);")
            defer { sqlite3_finalize(stmt) }
            for (idx, rule) in rules.enumerated() {
                sqlite3_reset(stmt)
                let json = (try? encoder.encode(rule)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                bindText(stmt, index: 1, value: rule.id)
                sqlite3_bind_int64(stmt, 2, Int64(idx))
                bindText(stmt, index: 3, value: json)
                try stepDone(stmt)
            }
        }
    }

    public func loadRouteRules() -> [RouteRule] {
        lock.lock()
        defer { lock.unlock() }
        guard let stmt = try? prepare("SELECT rule_json FROM route_rules ORDER BY sort_order ASC;") else { return [] }
        defer { sqlite3_finalize(stmt) }
        var out: [RouteRule] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let json = columnText(stmt, index: 0)
            if let rule = try? decoder.decode(RouteRule.self, from: Data(json.utf8)) {
                out.append(rule)
            }
        }
        return out
    }

    public func upsertRepoPolicy(_ policy: RepoPolicy, notify: Bool = true) throws {
        let json = (try? encoder.encode(policy)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        try withTransaction(notify: notify) {
            let stmt = try prepare("INSERT INTO repo_policies (repo_match, policy_json) VALUES (?, ?) ON CONFLICT(repo_match) DO UPDATE SET policy_json=excluded.policy_json;")
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, index: 1, value: policy.repoMatch)
            bindText(stmt, index: 2, value: json)
            try stepDone(stmt)
        }
    }

    public func loadRepoPolicies() -> [RepoPolicy] {
        lock.lock()
        defer { lock.unlock() }
        guard let stmt = try? prepare("SELECT policy_json FROM repo_policies ORDER BY repo_match ASC;") else { return [] }
        defer { sqlite3_finalize(stmt) }
        var out: [RepoPolicy] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let json = columnText(stmt, index: 0)
            if let policy = try? decoder.decode(RepoPolicy.self, from: Data(json.utf8)) {
                out.append(policy)
            }
        }
        return out
    }

    // MARK: - Peers

    public func upsertPeer(_ peer: StoredPeerRecord, notify: Bool = true) throws {
        let json = (try? encoder.encode(peer)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        try withTransaction(notify: notify) {
            let stmt = try prepare("INSERT INTO peers (id, peer_json, updated_at) VALUES (?, ?, ?) ON CONFLICT(id) DO UPDATE SET peer_json=excluded.peer_json, updated_at=excluded.updated_at;")
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, index: 1, value: peer.id)
            bindText(stmt, index: 2, value: json)
            sqlite3_bind_double(stmt, 3, Date().timeIntervalSince1970)
            try stepDone(stmt)
        }
    }

    public func listPeers() -> [StoredPeerRecord] {
        lock.lock()
        defer { lock.unlock() }
        guard let stmt = try? prepare("SELECT peer_json FROM peers ORDER BY updated_at DESC;") else { return [] }
        defer { sqlite3_finalize(stmt) }
        var out: [StoredPeerRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let json = columnText(stmt, index: 0)
            if let peer = try? decoder.decode(StoredPeerRecord.self, from: Data(json.utf8)) {
                out.append(peer)
            }
        }
        return out
    }

    public func deletePeer(id: String, notify: Bool = true) throws -> Bool {
        var deleted = false
        try withTransaction(notify: notify) {
            let stmt = try prepare("DELETE FROM peers WHERE id = ?;")
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, index: 1, value: id)
            try stepDone(stmt)
            if let db { deleted = sqlite3_changes(db) > 0 }
        }
        return deleted
    }

    // MARK: - Key-Value Metadata

    public func setMeta(key: String, value: String, notify: Bool = false) throws {
        try withTransaction(notify: notify) {
            let stmt = try prepare("INSERT INTO kv_meta (key, value, updated_at) VALUES (?, ?, ?) ON CONFLICT(key) DO UPDATE SET value=excluded.value, updated_at=excluded.updated_at;")
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, index: 1, value: key)
            bindText(stmt, index: 2, value: value)
            sqlite3_bind_double(stmt, 3, Date().timeIntervalSince1970)
            try stepDone(stmt)
        }
    }

    public func getMeta(key: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        guard let stmt = try? prepare("SELECT value FROM kv_meta WHERE key = ?;") else { return nil }
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: key)
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return columnText(stmt, index: 0)
    }

    // MARK: - Schema v2: Usage Signals (Ring-0 Local Telemetry)

    public func recordUsageSignal(_ signal: UsageSignalRecord, notify: Bool = false) throws {
        let hitJson = (try? encoder.encode(signal.hitIds)).flatMap { String(data: $0, encoding: .utf8) } ?? "[]"
        try withTransaction(notify: notify) {
            let stmt = try prepare("""
            INSERT INTO usage_signals (
                id, surface, event_type, query, query_class, atom_id, hit_ids_json,
                latency_ms, used_tokens, budget_tokens, created_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO NOTHING;
            """)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, index: 1, value: signal.id)
            bindText(stmt, index: 2, value: signal.surface)
            bindText(stmt, index: 3, value: signal.eventType)
            bindText(stmt, index: 4, value: signal.query)
            bindText(stmt, index: 5, value: signal.queryClass)
            bindText(stmt, index: 6, value: signal.atomId)
            bindText(stmt, index: 7, value: hitJson)
            sqlite3_bind_double(stmt, 8, signal.latencyMs)
            sqlite3_bind_int64(stmt, 9, Int64(signal.usedTokens))
            sqlite3_bind_int64(stmt, 10, Int64(signal.budgetTokens))
            sqlite3_bind_double(stmt, 11, signal.createdAt.timeIntervalSince1970)
            try stepDone(stmt)
        }
    }

    public func recentUsageSignals(limit: Int = 500) -> [UsageSignalRecord] {
        lock.lock()
        defer { lock.unlock() }
        let cap = max(1, min(5000, limit))
        guard let stmt = try? prepare("""
        SELECT id, surface, event_type, query, query_class, atom_id, hit_ids_json,
               latency_ms, used_tokens, budget_tokens, created_at
        FROM usage_signals ORDER BY created_at DESC LIMIT ?;
        """) else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, Int64(cap))
        var out: [UsageSignalRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let hitJson = columnText(stmt, index: 6)
            let hitIds = (try? decoder.decode([String].self, from: Data(hitJson.utf8))) ?? []
            out.append(UsageSignalRecord(
                id: columnText(stmt, index: 0),
                surface: columnText(stmt, index: 1),
                eventType: columnText(stmt, index: 2),
                query: columnText(stmt, index: 3),
                queryClass: columnText(stmt, index: 4),
                atomId: columnText(stmt, index: 5),
                hitIds: hitIds,
                latencyMs: sqlite3_column_double(stmt, 7),
                usedTokens: Int(sqlite3_column_int64(stmt, 8)),
                budgetTokens: Int(sqlite3_column_int64(stmt, 9)),
                createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 10))
            ))
        }
        return out
    }

    // MARK: - Schema v2: Adaptive Engine Policy Revisions

    @discardableResult
    public func savePolicyRevision(_ record: PolicyRevisionRecord, notify: Bool = true) throws -> Int {
        let clampedPolicy = record.policy.clamped()
        let policyJson = (try? encoder.encode(clampedPolicy)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        var newRevision = 0
        try withTransaction(notify: notify) {
            try exec("UPDATE engine_policy_revisions SET active = 0 WHERE active = 1;")
            let stmt = try prepare("""
            INSERT INTO engine_policy_revisions (
                policy_json, rationale, trigger, metrics_before_json, metrics_after_json,
                active, frozen, created_at
            ) VALUES (?, ?, ?, ?, ?, 1, ?, ?);
            """)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, index: 1, value: policyJson)
            bindText(stmt, index: 2, value: record.rationale)
            bindText(stmt, index: 3, value: record.trigger)
            bindText(stmt, index: 4, value: record.metricsBeforeJson)
            bindText(stmt, index: 5, value: record.metricsAfterJson)
            sqlite3_bind_int(stmt, 6, record.frozen ? 1 : 0)
            sqlite3_bind_double(stmt, 7, record.createdAt.timeIntervalSince1970)
            try stepDone(stmt)
            if let db { newRevision = Int(sqlite3_last_insert_rowid(db)) }
        }
        return newRevision
    }

    public func activePolicyRevision() -> PolicyRevisionRecord? {
        lock.lock()
        defer { lock.unlock() }
        guard let stmt = try? prepare("""
        SELECT revision, policy_json, rationale, trigger, metrics_before_json, metrics_after_json,
               active, frozen, created_at
        FROM engine_policy_revisions WHERE active = 1 ORDER BY revision DESC LIMIT 1;
        """) else { return nil }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
        return decodePolicyRevision(stmt)
    }

    public func policyRevisionHistory(limit: Int = 30) -> [PolicyRevisionRecord] {
        lock.lock()
        defer { lock.unlock() }
        let cap = max(1, min(200, limit))
        guard let stmt = try? prepare("""
        SELECT revision, policy_json, rationale, trigger, metrics_before_json, metrics_after_json,
               active, frozen, created_at
        FROM engine_policy_revisions ORDER BY revision DESC LIMIT ?;
        """) else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, Int64(cap))
        var out: [PolicyRevisionRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let rec = decodePolicyRevision(stmt) { out.append(rec) }
        }
        return out
    }

    @discardableResult
    public func activatePolicyRevision(revision: Int, notify: Bool = true) throws -> PolicyRevisionRecord? {
        var found: PolicyRevisionRecord?
        try withTransaction(notify: notify) {
            let check = try prepare("""
            SELECT revision, policy_json, rationale, trigger, metrics_before_json, metrics_after_json,
                   active, frozen, created_at
            FROM engine_policy_revisions WHERE revision = ? LIMIT 1;
            """)
            defer { sqlite3_finalize(check) }
            sqlite3_bind_int64(check, 1, Int64(revision))
            if sqlite3_step(check) == SQLITE_ROW {
                found = decodePolicyRevision(check)
            }
            guard found != nil else { return }
            try exec("UPDATE engine_policy_revisions SET active = 0 WHERE active = 1;")
            let upd = try prepare("UPDATE engine_policy_revisions SET active = 1 WHERE revision = ?;")
            defer { sqlite3_finalize(upd) }
            sqlite3_bind_int64(upd, 1, Int64(revision))
            try stepDone(upd)
        }
        return activePolicyRevision() ?? found
    }

    public func setPolicyFrozen(_ frozen: Bool, notify: Bool = true) throws {
        try withTransaction(notify: notify) {
            let stmt = try prepare("UPDATE engine_policy_revisions SET frozen = ? WHERE active = 1;")
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_int(stmt, 1, frozen ? 1 : 0)
            try stepDone(stmt)
        }
    }

    private func decodePolicyRevision(_ stmt: OpaquePointer) -> PolicyRevisionRecord? {
        let rev = Int(sqlite3_column_int64(stmt, 0))
        let json = columnText(stmt, index: 1)
        let decoded = (try? decoder.decode(EngineTuningPolicy.self, from: Data(json.utf8))) ?? .baseline
        let frozen = sqlite3_column_int(stmt, 7) != 0
        var policy = decoded.clamped()
        policy.frozen = frozen
        return PolicyRevisionRecord(
            revision: rev,
            policy: policy,
            rationale: columnText(stmt, index: 2),
            trigger: columnText(stmt, index: 3),
            metricsBeforeJson: columnText(stmt, index: 4),
            metricsAfterJson: columnText(stmt, index: 5),
            active: sqlite3_column_int(stmt, 6) != 0,
            frozen: frozen,
            createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 8))
        )
    }

    // MARK: - Schema v2: Quarantined Atoms (Reversible Hygiene)

    public func quarantineAtom(_ record: QuarantinedAtomRecord, notify: Bool = true) throws {
        let json = (try? encoder.encode(record.atom)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        try withTransaction(notify: notify) {
            let del = try prepare("DELETE FROM atoms WHERE id = ?;")
            defer { sqlite3_finalize(del) }
            bindText(del, index: 1, value: record.atom.id)
            try stepDone(del)

            let delFts = try prepare("DELETE FROM atoms_fts WHERE id = ?;")
            defer { sqlite3_finalize(delFts) }
            bindText(delFts, index: 1, value: record.atom.id)
            try stepDone(delFts)

            let ins = try prepare("""
            INSERT INTO quarantined_atoms (
                atom_id, atom_json, reason, noise_score, pattern_signature, quarantined_at
            ) VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(atom_id) DO UPDATE SET
                atom_json=excluded.atom_json,
                reason=excluded.reason,
                noise_score=excluded.noise_score,
                pattern_signature=excluded.pattern_signature,
                quarantined_at=excluded.quarantined_at;
            """)
            defer { sqlite3_finalize(ins) }
            bindText(ins, index: 1, value: record.atom.id)
            bindText(ins, index: 2, value: json)
            bindText(ins, index: 3, value: record.reason)
            sqlite3_bind_double(ins, 4, record.noiseScore)
            bindText(ins, index: 5, value: record.patternSignature)
            sqlite3_bind_double(ins, 6, record.quarantinedAt.timeIntervalSince1970)
            try stepDone(ins)
        }
    }

    public func listQuarantinedAtoms(limit: Int = 200) -> [QuarantinedAtomRecord] {
        lock.lock()
        defer { lock.unlock() }
        let cap = max(1, min(1000, limit))
        guard let stmt = try? prepare("""
        SELECT atom_json, reason, noise_score, pattern_signature, quarantined_at
        FROM quarantined_atoms ORDER BY quarantined_at DESC LIMIT ?;
        """) else { return [] }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, Int64(cap))
        var out: [QuarantinedAtomRecord] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let json = columnText(stmt, index: 0)
            guard let atom = try? decoder.decode(MemoryAtom.self, from: Data(json.utf8)) else { continue }
            out.append(QuarantinedAtomRecord(
                atom: atom,
                reason: columnText(stmt, index: 1),
                noiseScore: sqlite3_column_double(stmt, 2),
                patternSignature: columnText(stmt, index: 3),
                quarantinedAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 4))
            ))
        }
        return out
    }

    public func restoreQuarantinedAtom(atomId: String, notify: Bool = true) throws -> MemoryAtom? {
        var restored: MemoryAtom?
        try withTransaction(notify: notify) {
            let sel = try prepare("SELECT atom_json FROM quarantined_atoms WHERE atom_id = ? LIMIT 1;")
            defer { sqlite3_finalize(sel) }
            bindText(sel, index: 1, value: atomId)
            guard sqlite3_step(sel) == SQLITE_ROW else { return }
            let json = columnText(sel, index: 0)
            guard var atom = try? decoder.decode(MemoryAtom.self, from: Data(json.utf8)) else { return }
            // It counts as used today, so the next sleep leaves it alone.
            atom.lastRecalledAt = Date()
            restored = atom

            try upsertAtomUnwrapped(atom)
            let del = try prepare("DELETE FROM quarantined_atoms WHERE atom_id = ?;")
            defer { sqlite3_finalize(del) }
            bindText(del, index: 1, value: atomId)
            try stepDone(del)
        }
        return restored
    }

    public func pruneQuarantinedAtom(atomId: String, notify: Bool = true) throws -> Bool {
        var deleted = false
        try withTransaction(notify: notify) {
            let del = try prepare("DELETE FROM quarantined_atoms WHERE atom_id = ?;")
            defer { sqlite3_finalize(del) }
            bindText(del, index: 1, value: atomId)
            try stepDone(del)
            if let db { deleted = sqlite3_changes(db) > 0 }
        }
        return deleted
    }

    public func pruneAllQuarantined(notify: Bool = true) throws -> Int {
        var deleted = 0
        try withTransaction(notify: notify) {
            try exec("DELETE FROM quarantined_atoms;")
            if let db { deleted = Int(sqlite3_changes(db)) }
        }
        return deleted
    }

    // MARK: - Schema v2: Learned Noise Patterns

    public func upsertLearnedNoisePattern(_ pattern: LearnedNoisePattern, notify: Bool = false) throws {
        try withTransaction(notify: notify) {
            let stmt = try prepare("""
            INSERT INTO learned_noise_patterns (signature, pattern, source, hit_count, active, created_at)
            VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(signature) DO UPDATE SET
                hit_count=learned_noise_patterns.hit_count + 1,
                active=excluded.active;
            """)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, index: 1, value: pattern.signature)
            bindText(stmt, index: 2, value: pattern.pattern)
            bindText(stmt, index: 3, value: pattern.source)
            sqlite3_bind_int64(stmt, 4, Int64(pattern.hitCount))
            sqlite3_bind_int(stmt, 5, pattern.active ? 1 : 0)
            sqlite3_bind_double(stmt, 6, pattern.createdAt.timeIntervalSince1970)
            try stepDone(stmt)
        }
    }

    public func listLearnedNoisePatterns(activeOnly: Bool = true) -> [LearnedNoisePattern] {
        lock.lock()
        defer { lock.unlock() }
        let sql = activeOnly
            ? "SELECT signature, pattern, source, hit_count, active, created_at FROM learned_noise_patterns WHERE active = 1 ORDER BY hit_count DESC;"
            : "SELECT signature, pattern, source, hit_count, active, created_at FROM learned_noise_patterns ORDER BY hit_count DESC;"
        guard let stmt = try? prepare(sql) else { return [] }
        defer { sqlite3_finalize(stmt) }
        var out: [LearnedNoisePattern] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            out.append(LearnedNoisePattern(
                signature: columnText(stmt, index: 0),
                pattern: columnText(stmt, index: 1),
                source: columnText(stmt, index: 2),
                hitCount: Int(sqlite3_column_int64(stmt, 3)),
                active: sqlite3_column_int(stmt, 4) != 0,
                createdAt: Date(timeIntervalSince1970: sqlite3_column_double(stmt, 5))
            ))
        }
        return out
    }

    // MARK: - Schema v2: Storage Telemetry & Adaptive Maintenance

    public func storageTelemetry() -> StorageTelemetrySnapshot {
        lock.lock()
        defer { lock.unlock() }
        let fm = FileManager.default
        var dbBytes: Int64 = 0
        var walBytes: Int64 = 0
        if let url = databaseURL {
            dbBytes = (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
            let walURL = URL(fileURLWithPath: url.path + "-wal")
            walBytes = (try? fm.attributesOfItem(atPath: walURL.path)[.size] as? Int64) ?? 0
        }
        return StorageTelemetrySnapshot(
            dbBytes: dbBytes,
            walBytes: walBytes,
            pageCount: scalarInt("PRAGMA page_count;") ?? 0,
            freelistCount: scalarInt("PRAGMA freelist_count;") ?? 0,
            atomsCount: scalarInt("SELECT COUNT(*) FROM atoms;") ?? 0,
            episodesCount: scalarInt("SELECT COUNT(*) FROM episodes;") ?? 0,
            vectorsCount: scalarInt("SELECT COUNT(*) FROM atom_vectors;") ?? 0,
            quarantinedCount: scalarInt("SELECT COUNT(*) FROM quarantined_atoms;") ?? 0,
            signalsCount: scalarInt("SELECT COUNT(*) FROM usage_signals;") ?? 0
        )
    }

    public func runMaintenance(optimizeFts: Bool = true, checkpointWal: Bool = true) -> MaintenanceReport {
        let t0 = DispatchTime.now().uptimeNanoseconds
        lock.lock()
        defer { lock.unlock() }
        var optOk = false
        var ftsOk = false
        var walOk = false
        if (try? exec("PRAGMA optimize;")) != nil { optOk = true }
        if optimizeFts, (try? exec("INSERT INTO atoms_fts(atoms_fts) VALUES('optimize');")) != nil { ftsOk = true }
        if checkpointWal && databaseURL != nil, (try? exec("PRAGMA wal_checkpoint(PASSIVE);")) != nil { walOk = true }
        let dtMs = Double(DispatchTime.now().uptimeNanoseconds - t0) / 1_000_000.0
        return MaintenanceReport(optimizedSqlite: optOk, optimizedFts: ftsOk, walCheckpointed: walOk, durationMs: dtMs)
    }
}

// Each committed receipt is the import or rejection itself. A crash cannot persist
// a cursor without its corresponding decision. No content or access grants are stored.
extension SQLiteBrainStore {
    private func prepareReferenceJournal() throws {
        try exec("""
        CREATE TABLE IF NOT EXISTS synapse_receipts (
            stream TEXT NOT NULL, sequence INTEGER NOT NULL,
            source TEXT NOT NULL, revision TEXT NOT NULL, notice TEXT NOT NULL,
            disposition TEXT NOT NULL, PRIMARY KEY(stream, sequence)
        );
        CREATE INDEX IF NOT EXISTS synapse_by_source
        ON synapse_receipts(stream, source, revision, disposition);
        """)
    }

    private func referenceKey<T: Encodable>(_ value: T) throws -> String {
        let codec = JSONEncoder()
        codec.outputFormatting = [.sortedKeys]
        return try codec.encode(value).base64EncodedString()
    }

    public func referenceCursor(_ route: ReferenceRoute) throws -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        let stmt = try prepare("SELECT COALESCE(MAX(sequence), 0) FROM synapse_receipts WHERE stream = ?")
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: try referenceKey(route))
        guard sqlite3_step(stmt) == SQLITE_ROW else { throw SQLiteStoreError.stepFailed(lastErrorMessage()) }
        return sqlite3_column_int64(stmt, 0)
    }

    private func history(_ notice: ReferenceNotice) throws -> ReferenceDisposition? {
        let stmt = try prepare("""
        SELECT disposition, notice FROM synapse_receipts
        WHERE stream = ? AND source = ? AND revision = ? AND disposition IN ('imported','withdrawn')
        ORDER BY sequence DESC LIMIT 1
        """)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: try referenceKey(notice.route))
        bindText(stmt, index: 2, value: notice.source.uuidString)
        bindText(stmt, index: 3, value: notice.revision)
        switch sqlite3_step(stmt) {
        case SQLITE_DONE: return nil
        case SQLITE_ROW:
            if columnText(stmt, index: 0) == "withdrawn" { return .withdrawn }
            return columnText(stmt, index: 1) == (try referenceKey(notice)) ? .imported : .duplicate
        default: throw SQLiteStoreError.stepFailed(lastErrorMessage())
        }
    }

    func recordReference(_ notice: ReferenceNotice, accepted: Bool) throws -> ReferenceDisposition {
        var decision = ReferenceDisposition.rejected
        try withTransaction(notify: false) {
            let cursor = try referenceCursor(notice.route)
            if notice.sequence <= cursor {
                let prior = try prepare("SELECT notice FROM synapse_receipts WHERE stream = ? AND sequence = ?")
                defer { sqlite3_finalize(prior) }
                bindText(prior, index: 1, value: try referenceKey(notice.route))
                sqlite3_bind_int64(prior, 2, notice.sequence)
                guard sqlite3_step(prior) == SQLITE_ROW, columnText(prior, index: 0) == (try referenceKey(notice)) else {
                    throw TransportError.invalidPayload("Conflicting receipt")
                }
                decision = .duplicate
                return
            }
            guard notice.sequence == cursor + 1 else { decision = .gap; return }
            if accepted {
                if notice.action == .withdraw {
                    decision = .withdrawn
                } else if try history(notice) == nil {
                    decision = .imported
                }
            }
            let stmt = try prepare("""
            INSERT INTO synapse_receipts(stream, sequence, source, revision, notice, disposition)
            VALUES (?, ?, ?, ?, ?, ?)
            """)
            defer { sqlite3_finalize(stmt) }
            bindText(stmt, index: 1, value: try referenceKey(notice.route))
            sqlite3_bind_int64(stmt, 2, notice.sequence)
            bindText(stmt, index: 3, value: notice.source.uuidString)
            bindText(stmt, index: 4, value: notice.revision)
            bindText(stmt, index: 5, value: try referenceKey(notice))
            bindText(stmt, index: 6, value: decision.rawValue)
            try stepDone(stmt)
        }
        return decision
    }

    public func canResolve<A: SynapseReferenceAuthority>(_ notice: ReferenceNotice, authority: A) throws -> Bool {
        guard notice.action == .share, authority.permits(notice, for: .resolve),
              notice.expires > authority.now, notice.eligible(authority) else { return false }
        lock.lock()
        defer { lock.unlock() }
        return try history(notice) == .imported
    }
}

extension SQLiteBrainStore {
    private func importedReference(at sequence: Int64, route: ReferenceRoute) throws -> ReferenceNotice? {
        lock.lock()
        defer { lock.unlock() }
        let stmt = try prepare("""
        SELECT notice FROM synapse_receipts WHERE stream = ? AND sequence = ? AND disposition = 'imported'
        """)
        defer { sqlite3_finalize(stmt) }
        bindText(stmt, index: 1, value: try referenceKey(route))
        sqlite3_bind_int64(stmt, 2, sequence)
        guard sqlite3_step(stmt) == SQLITE_ROW,
              let data = Data(base64Encoded: columnText(stmt, index: 0)) else { return nil }
        return try JSONDecoder().decode(ReferenceNotice.self, from: data)
    }

    public func reference<A: SynapseReferenceAuthority>(
        at sequence: Int64, route: ReferenceRoute, authority: A
    ) throws -> ReferenceNotice? {
        guard let notice = try importedReference(at: sequence, route: route),
              notice.route == route, notice.sequence == sequence,
              try canResolve(notice, authority: authority) else { return nil }
        return notice
    }
}
