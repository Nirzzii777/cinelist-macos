import Foundation
import CSQLite

/// The database is the only persistent source of library data. JSON columns hold
/// versioned value objects; indexed relational keys enforce identity and links.
public final class SQLiteRepository: @unchecked Sendable {
    public let directory: URL
    public let databaseURL: URL
    private let lock = NSRecursiveLock()
    private var db: OpaquePointer?
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private var persisted: Archive?
    private var persistedDataVersion: String?
    private var metadataKeys: Set<String> = []
    private var changedRows = 0
    public private(set) var migrationBackupURL: URL?
    public private(set) var removedReviewCount = 0
    public private(set) var removedScorecardCount = 0
    public private(set) var installedAchievementCount = 0
    public private(set) var initialAwardCount = 0
    public var lastSaveChangedRows: Int { lock.lock(); defer { lock.unlock() }; return changedRows }
    public init(directory: URL) throws {
        self.directory = directory; self.databaseURL = directory.appendingPathComponent("Library.sqlite")
        encoder.outputFormatting = [.sortedKeys]
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("images"), withIntermediateDirectories: true)
        guard sqlite3_open_v2(databaseURL.path, &db, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            if let db { sqlite3_close(db) }; db = nil
            throw CineError.storage(localized("Не удалось открыть базу. Данные не удалены."))
        }
        do {
            sqlite3_busy_timeout(db, 5000)
            try execute("PRAGMA foreign_keys=ON")
            let version = try query("PRAGMA user_version").first?.first ?? "0"
            guard ["0", "1", "2", "3", "4"].contains(version) else {
                let recovery = directory.appendingPathComponent("BeforeMigration-\(Int(Date().timeIntervalSince1970)).sqlite")
                try copyDatabase(to: recovery)
                throw CineError.storage(localized("База версии \(version) новее приложения. Сохранена копия перед миграцией: \(recovery.lastPathComponent). Исходная база не изменена."))
            }
            try execute("PRAGMA journal_mode=WAL")
            try execute("""
                CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS movies(id TEXT PRIMARY KEY, tmdb_id INTEGER UNIQUE, title TEXT NOT NULL, year INTEGER, rating INTEGER, payload TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS events(id TEXT PRIMARY KEY, movie_id TEXT NOT NULL REFERENCES movies(id) ON DELETE CASCADE, day TEXT, payload TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS watchlist(movie_id TEXT PRIMARY KEY REFERENCES movies(id) ON DELETE CASCADE, payload TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS collections(id TEXT PRIMARY KEY, payload TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS collection_entries(collection_id TEXT REFERENCES collections(id) ON DELETE CASCADE, movie_id TEXT REFERENCES movies(id) ON DELETE CASCADE, position INTEGER NOT NULL, note TEXT NOT NULL, PRIMARY KEY(collection_id,movie_id), UNIQUE(collection_id,position));
                CREATE TABLE IF NOT EXISTS achievements(id TEXT PRIMARY KEY, payload TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS records(id TEXT PRIMARY KEY, achievement_id TEXT REFERENCES achievements(id) ON DELETE CASCADE, payload TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS plot_recaps(movie_id TEXT PRIMARY KEY REFERENCES movies(id) ON DELETE CASCADE, payload TEXT NOT NULL);
                CREATE INDEX IF NOT EXISTS movie_title ON movies(title);
                CREATE INDEX IF NOT EXISTS movie_year ON movies(year);
                CREATE INDEX IF NOT EXISTS movie_rating ON movies(rating);
                CREATE INDEX IF NOT EXISTS event_movie_day ON events(movie_id,day);
                CREATE INDEX IF NOT EXISTS event_day ON events(day);
                """)
            let existingUnversioned = version == "0" ? try hasStoredContent() : false
            if ["1", "2", "3"].contains(version) || existingUnversioned {
                try migrateToModernization()
            } else if version == "0" { try execute("PRAGMA user_version=4") }
        } catch { sqlite3_close(db); db = nil; throw error }
    }
    deinit { sqlite3_close(db) }
    public func hasStoredContent() throws -> Bool {
        // Missing settings must never cause an existing library to be seeded over.
        try !query("SELECT 1 FROM meta UNION ALL SELECT 1 FROM movies UNION ALL SELECT 1 FROM events UNION ALL SELECT 1 FROM collections UNION ALL SELECT 1 FROM achievements UNION ALL SELECT 1 FROM watchlist UNION ALL SELECT 1 FROM records LIMIT 1").isEmpty
    }

    public func load() throws -> Archive {
        lock.lock(); defer { lock.unlock() }
        try execute("BEGIN DEFERRED")
        do {
            let version = try dataVersion()
            let archive = try readArchive()
            try execute("COMMIT")
            persisted = archive; persistedDataVersion = version
            return archive
        } catch { try? execute("ROLLBACK"); throw error }
    }
    private func readArchive() throws -> Archive {
        var archive = Archive()
        archive.movies = try objects("movies", Movie.self)
        archive.events = try objects("events", WatchEvent.self)
        archive.watchlist = try objects("watchlist", WatchlistEntry.self)
        archive.collections = try objects("collections", FilmCollection.self)
        let collectionIndices = Dictionary(uniqueKeysWithValues: archive.collections.enumerated().map { ($0.element.id.uuidString, $0.offset) })
        let entries = try query("SELECT collection_id,movie_id,note FROM collection_entries ORDER BY position")
        for row in entries {
            guard let i = collectionIndices[row[0]], let id = UUID(uuidString: row[1]) else { throw CineError.storage(localized("Повреждена связь коллекции")) }
            archive.collections[i].entries.append(CollectionEntry(movieID: id, note: row[2]))
        }
        archive.achievements = try objects("achievements", Achievement.self)
        archive.records = try objects("records", AchievementRecord.self)
        let recaps = try objects("plot_recaps", MoviePlotRecap.self); archive.plotRecaps = recaps.isEmpty ? nil : recaps
        let meta = try query("SELECT key,value FROM meta")
        for row in meta {
            if row[0] == "settings" { archive.settings = try decoder.decode(AppSettings.self, from: Data(row[1].utf8)) }
            if row[0] == "revision" { archive.revision = Int(row[1]) ?? 0 }
        }
        try Validation.archive(archive)
        metadataKeys = Set(meta.map { $0[0] })
        return archive
    }

    public func save(_ archive: Archive) throws {
        lock.lock(); defer { lock.unlock() }
        try execute("BEGIN IMMEDIATE")
        do {
            let version = try dataVersion()
            if let previous = persistedDataVersion, previous != version {
                throw CineError.storage(localized("Библиотека изменена другим экземпляром приложения. Перезапустите CINELIST, чтобы получить свежие данные. Ваши записи сохранены."))
            }
            let old = try persisted ?? readArchive()
            let start = sqlite3_total_changes64(db)
            if persisted != nil && old == archive {
                try execute("COMMIT"); changedRows = 0; return
            }
            try Validation.archive(archive)
            let movies = RowChanges(old.movies, archive.movies)
            let events = RowChanges(old.events, archive.events)
            let watchlist = RowChanges(old.watchlist, archive.watchlist)
            let collections = RowChanges(old.collections, archive.collections)
            let achievements = RowChanges(old.achievements, archive.achievements)
            let records = RowChanges(old.records, archive.records)
            let recaps = RowChanges(old.plotRecaps ?? [], archive.plotRecaps ?? [])
            // Only explicit removals are deleted. Unchanged rows, images, UUIDs and
            // payloads stay in place; all changes still share a single transaction.
            try insert("DELETE FROM records WHERE id=?", records.removed.map { [$0] })
            try insert("DELETE FROM plot_recaps WHERE movie_id=?", recaps.removed.map { [$0.uuidString] })
            try insert("DELETE FROM achievements WHERE id=?", achievements.removed.map { [$0.uuidString] })
            try insert("DELETE FROM collections WHERE id=?", collections.removed.map { [$0.uuidString] })
            try insert("DELETE FROM watchlist WHERE movie_id=?", watchlist.removed.map { [$0.uuidString] })
            try insert("DELETE FROM events WHERE id=?", events.removed.map { [$0.uuidString] })
            try insert("DELETE FROM movies WHERE id=?", movies.removed.map { [$0.uuidString] })
            // Free changed external IDs before upserts, allowing a valid backup to
            // exchange two IDs without a transient UNIQUE violation.
            try insert("UPDATE movies SET tmdb_id=NULL WHERE id=?", movies.updated.filter { movie in
                guard let previous = movies.before[movie.id] else { return false }
                return previous.tmdbID != nil && previous.tmdbID != movie.tmdbID
            }.map { [$0.id.uuidString] })
            try insert("INSERT INTO movies VALUES(?,?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET tmdb_id=excluded.tmdb_id,title=excluded.title,year=excluded.year,rating=excluded.rating,payload=excluded.payload", movies.updated.map { m in
                [m.id.uuidString, m.tmdbID.map(String.init), m.title.folded, m.year.map(String.init), m.rating.map(String.init), try json(m)]
            })
            try insert("INSERT INTO events VALUES(?,?,?,?) ON CONFLICT(id) DO UPDATE SET movie_id=excluded.movie_id,day=excluded.day,payload=excluded.payload", events.updated.map { [$0.id.uuidString, $0.movieID.uuidString, $0.day?.value, try json($0)] })
            try insert("INSERT INTO watchlist VALUES(?,?) ON CONFLICT(movie_id) DO UPDATE SET payload=excluded.payload", watchlist.updated.map { [$0.movieID.uuidString, try json($0)] })
            let changedHeaders = collections.updated.filter { collection in
                guard var previous = collections.before[collection.id] else { return true }
                var bare = collection; bare.entries = []; previous.entries = []; return bare != previous
            }
            try insert("INSERT INTO collections VALUES(?,?) ON CONFLICT(id) DO UPDATE SET payload=excluded.payload", changedHeaders.map { c in var bare = c; bare.entries = []; return [c.id.uuidString, try json(bare)] })
            let changedEntries = collections.updated.filter { $0.entries != collections.before[$0.id]?.entries }
            try insert("DELETE FROM collection_entries WHERE collection_id=?", changedEntries.map { [$0.id.uuidString] })
            try insert("INSERT INTO collection_entries VALUES(?,?,?,?)", changedEntries.flatMap { c in c.entries.enumerated().map { [c.id.uuidString, $0.element.movieID.uuidString, String($0.offset), $0.element.note] } })
            try insert("INSERT INTO achievements VALUES(?,?) ON CONFLICT(id) DO UPDATE SET payload=excluded.payload", achievements.updated.map { [$0.id.uuidString, try json($0)] })
            try insert("INSERT INTO records VALUES(?,?,?) ON CONFLICT(id) DO UPDATE SET achievement_id=excluded.achievement_id,payload=excluded.payload", records.updated.map { [$0.id, $0.achievementID.uuidString, try json($0)] })
            try insert("INSERT INTO plot_recaps VALUES(?,?) ON CONFLICT(movie_id) DO UPDATE SET payload=excluded.payload", recaps.updated.map { [$0.movieID.uuidString, try json($0)] })
            var meta: [[String?]] = []
            if !metadataKeys.contains("settings") || old.settings != archive.settings { meta.append(["settings", try json(archive.settings)]) }
            if !metadataKeys.contains("revision") || old.revision != archive.revision { meta.append(["revision", String(archive.revision)]) }
            if !metadataKeys.contains("schema") { meta.append(["schema", "4"]) }
            try insert("INSERT INTO meta VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", meta)
            try execute("COMMIT")
            changedRows = Int(sqlite3_total_changes64(db) - start)
            persisted = archive; persistedDataVersion = version
            metadataKeys = ["settings", "revision", "schema"]
        } catch { try? execute("ROLLBACK"); throw error }
    }

    private func dataVersion() throws -> String { try query("PRAGMA data_version").first?.first ?? "" }

    private func migrateToModernization() throws {
        let recovery = directory.appendingPathComponent("Recovery", isDirectory: true)
        try FileManager.default.createDirectory(at: recovery, withIntermediateDirectories: true)
        let backup = recovery.appendingPathComponent("BeforeModernization-\(UUID()).sqlite")
        let beforeVersion = try dataVersion()
        try copyDatabase(to: backup)
        try execute("BEGIN IMMEDIATE")
        do {
            guard try dataVersion() == beforeVersion else {
                throw CineError.storage(localized("Библиотека изменилась во время подготовки обновления. Откройте её ещё раз: исходные данные сохранены."))
            }
            // Validate first. Retired fields are removed without recalculating or
            // assigning any film rating, timestamp, viewing or other entity.
            var modern = try readArchive()
            let newDefinitionIDs = AchievementCatalog.installMissing(into: &modern)
            let evaluations = RuleEngine.evaluateAll(in: modern)
            let now = Date()
            let newRecords = modern.achievements.compactMap { definition -> AchievementRecord? in
                guard newDefinitionIDs.contains(definition.id), definition.enabled, evaluations.first(where: { $0.id == definition.id })?.completed == true else { return nil }
                return AchievementRecord(achievementID: definition.id, ruleVersion: definition.ruleVersion, firstObserved: now, notified: true)
            }
            modern.records.append(contentsOf: newRecords); try Validation.archive(modern)
            var updates: [[String?]] = [], removed = 0, removedCards = 0
            for row in try query("SELECT id,payload FROM movies") {
                guard var payload = try JSONSerialization.jsonObject(with: Data(row[1].utf8)) as? [String: Any] else { throw CineError.storage(localized("Повреждена карточка фильма. Обновление отменено.")) }
                if let text = payload["note"] as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { removed += 1 }
                let hadNote = payload.removeValue(forKey: "note") != nil
                let hadSpoiler = payload.removeValue(forKey: "spoiler") != nil
                let hadCard = payload.removeValue(forKey: "scorecard") != nil
                if hadCard { removedCards += 1 }
                if hadNote || hadSpoiler || hadCard {
                    let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
                    updates.append([String(decoding: data, as: UTF8.self), row[0]])
                }
            }
            try insert("UPDATE movies SET payload=? WHERE id=?", updates)
            try insert("INSERT INTO achievements VALUES(?,?)", modern.achievements.filter { newDefinitionIDs.contains($0.id) }.map { [$0.id.uuidString, try json($0)] })
            try insert("INSERT INTO records VALUES(?,?,?)", newRecords.map { [$0.id, $0.achievementID.uuidString, try json($0)] })
            try insert("INSERT INTO meta VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", [["schema", "4"]])
            try execute("PRAGMA user_version=4")
            _ = try readArchive()
            try execute("COMMIT")
            migrationBackupURL = backup; removedReviewCount = removed
            removedScorecardCount = removedCards
            installedAchievementCount = newDefinitionIDs.count; initialAwardCount = newRecords.count
        } catch { try? execute("ROLLBACK"); throw error }
    }

    public func checkpoint() throws { lock.lock(); defer { lock.unlock() }; try execute("PRAGMA wal_checkpoint(TRUNCATE)") }
    private func json<T: Encodable>(_ object: T) throws -> String { String(decoding: try encoder.encode(object), as: UTF8.self) }
    private func objects<T: Decodable>(_ table: String, _ type: T.Type) throws -> [T] {
        try query("SELECT payload FROM \(table) ORDER BY rowid").map { try decoder.decode(type, from: Data($0[0].utf8)) }
    }
    private func execute(_ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw failure() }
    }
    private func query(_ sql: String) throws -> [[String]] {
        lock.lock(); defer { lock.unlock() }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw failure() }
        defer { sqlite3_finalize(statement) }
        var rows: [[String]] = []
        while true {
            let status = sqlite3_step(statement)
            if status == SQLITE_DONE { return rows }
            guard status == SQLITE_ROW else { throw failure() }
            rows.append((0..<sqlite3_column_count(statement)).map { i in sqlite3_column_text(statement, i).map { String(cString: $0) } ?? "" })
        }
    }
    private func insert(_ sql: String, _ rows: [[String?]]) throws {
        guard !rows.isEmpty else { return }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw failure() }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for row in rows {
            sqlite3_reset(statement); sqlite3_clear_bindings(statement)
            for (i, value) in row.enumerated() {
                let status: Int32
                if let value { status = sqlite3_bind_text(statement, Int32(i + 1), value, -1, transient) }
                else { status = sqlite3_bind_null(statement, Int32(i + 1)) }
                guard status == SQLITE_OK else { throw failure() }
            }
            guard sqlite3_step(statement) == SQLITE_DONE else { throw failure() }
        }
    }
    private func failure() -> CineError { .storage(localized("Ошибка SQLite: \(db.map { String(cString: sqlite3_errmsg($0)) } ?? localized("база закрыта"))")) }
    private func copyDatabase(to url: URL) throws {
        var target: OpaquePointer?
        guard sqlite3_open(url.path, &target) == SQLITE_OK else { sqlite3_close(target); throw failure() }
        defer { sqlite3_close(target) }
        guard let backup = sqlite3_backup_init(target, "main", db, "main") else { throw failure() }
        let result = sqlite3_backup_step(backup, -1)
        sqlite3_backup_finish(backup)
        guard result == SQLITE_DONE else { throw failure() }
    }
}

private struct RowChanges<Element: Identifiable & Equatable> {
    let before: [Element.ID: Element]
    let updated: [Element]
    let removed: [Element.ID]
    init(_ old: [Element], _ new: [Element]) {
        // Swift arrays share storage between snapshots. Identical arrays compare
        // without walking/allocating dictionaries for 20k unchanged events.
        if old == new { before = [:]; updated = []; removed = []; return }
        let previous = Dictionary(uniqueKeysWithValues: old.map { ($0.id, $0) })
        before = previous
        let ids = Set(new.map(\.id))
        updated = new.filter { previous[$0.id] != $0 }
        removed = old.compactMap { ids.contains($0.id) ? nil : $0.id }
    }
}
