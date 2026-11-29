import Foundation
import CSQLite

/// Separate database and entities: no movie table or movie repository is accessed here.
public final class TVRepository: @unchecked Sendable {
    public let directory: URL
    public let databaseURL: URL
    private var db: OpaquePointer?
    private let lock = NSRecursiveLock()
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private var persisted: TVArchive?
    private var persistedVersion: String?
    private var metaKeys = Set<String>()
    public private(set) var lastSaveChangedRows = 0
    public init(directory: URL) throws {
        self.directory = directory; databaseURL = directory.appendingPathComponent("Series.sqlite")
        encoder.outputFormatting = [.sortedKeys]
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("images"), withIntermediateDirectories: true)
        guard sqlite3_open_v2(databaseURL.path, &db, SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else {
            sqlite3_close(db); db = nil; throw CineError.storage(localized("Не удалось открыть библиотеку сериалов"))
        }
        do {
            sqlite3_busy_timeout(db, 5000)
            let version = try query("PRAGMA user_version").first?.first ?? "0"
            guard ["0", "1"].contains(version) else { throw CineError.storage(localized("База сериалов новее приложения. Её содержимое сохранено, используйте новую версию CINELIST.")) }
            try execute("PRAGMA foreign_keys=ON; PRAGMA journal_mode=WAL;")
            try execute("""
                CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS series(id TEXT PRIMARY KEY, ordinal INTEGER NOT NULL, tmdb_id INTEGER UNIQUE, payload TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS watches(id TEXT PRIMARY KEY, ordinal INTEGER NOT NULL, series_id TEXT NOT NULL REFERENCES series(id) ON DELETE CASCADE, payload TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS queue(id TEXT PRIMARY KEY, ordinal INTEGER NOT NULL, series_id TEXT NOT NULL UNIQUE REFERENCES series(id) ON DELETE CASCADE, payload TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS collections(id TEXT PRIMARY KEY, ordinal INTEGER NOT NULL, payload TEXT NOT NULL);
                CREATE TABLE IF NOT EXISTS records(id TEXT PRIMARY KEY, ordinal INTEGER NOT NULL, payload TEXT NOT NULL);
                CREATE INDEX IF NOT EXISTS watch_series ON watches(series_id);
                PRAGMA user_version=1;
                """)
        } catch { sqlite3_close(db); db = nil; throw error }
    }
    deinit { sqlite3_close(db) }
    public func hasStoredContent() throws -> Bool {
        lock.lock(); defer { lock.unlock() }
        return try !query("SELECT 1 FROM meta UNION ALL SELECT 1 FROM series UNION ALL SELECT 1 FROM watches UNION ALL SELECT 1 FROM queue UNION ALL SELECT 1 FROM collections UNION ALL SELECT 1 FROM records LIMIT 1").isEmpty
    }
    public func load() throws -> TVArchive {
        lock.lock(); defer { lock.unlock() }; try execute("BEGIN DEFERRED")
        do {
            let version = try dataVersion(), archive = try readArchive()
            try execute("COMMIT"); persisted = archive; persistedVersion = version; return archive
        } catch { try? execute("ROLLBACK"); throw error }
    }
    private func readArchive() throws -> TVArchive {
        var archive = TVArchive()
        archive.series = try objects("series", TVSeries.self); archive.watches = try objects("watches", TVWatch.self)
        archive.queue = try objects("queue", TVQueueEntry.self); archive.collections = try objects("collections", TVCollection.self)
        archive.records = try objects("records", TVAwardRecord.self)
        let meta = try query("SELECT key,value FROM meta"); metaKeys = Set(meta.map { $0[0] })
        for row in meta {
            switch row[0] {
            case "format": archive.format = row[1]
            case "revision": guard let revision = Int(row[1]) else { throw CineError.storage(localized("Повреждена версия библиотеки сериалов")) }; archive.revision = revision
            case "settings": archive.settings = try decoder.decode(AppSettings.self, from: Data(row[1].utf8))
            default: break
            }
        }
        try TVValidation.archive(archive); return archive
    }
    public func save(_ archive: TVArchive) throws {
        lock.lock(); defer { lock.unlock() }; try execute("BEGIN IMMEDIATE")
        do {
            let version = try dataVersion()
            guard persistedVersion == nil || persistedVersion == version else { throw CineError.storage(localized("Библиотека сериалов изменена другим окном. Перезапустите приложение, чтобы сохранить свежие данные.")) }
            let old = try persisted ?? readArchive(); try TVValidation.archive(archive)
            let start = sqlite3_total_changes64(db)
            for (table, before, after) in [
                ("watches", old.watches.map { $0.id.uuidString }, archive.watches.map { $0.id.uuidString }),
                ("queue", old.queue.map { $0.id.uuidString }, archive.queue.map { $0.id.uuidString }),
                ("collections", old.collections.map { $0.id.uuidString }, archive.collections.map { $0.id.uuidString }),
                ("records", old.records.map(\.id), archive.records.map(\.id)),
                ("series", old.series.map { $0.id.uuidString }, archive.series.map { $0.id.uuidString })
            ] {
                let retained = Set(after)
                for id in before where !retained.contains(id) { try write("DELETE FROM \(table) WHERE id=?", [id]) }
            }
            let oldIDs = Dictionary(uniqueKeysWithValues: old.series.map { ($0.id, $0.tmdbID) })
            for show in archive.series where oldIDs[show.id] != nil && oldIDs[show.id]! != show.tmdbID { try write("UPDATE series SET tmdb_id=NULL WHERE id=?", [show.id.uuidString]) }
            try sync("series", old: old.series, new: archive.series, extra: "tmdb_id", value: { $0.tmdbID.map(String.init) })
            try sync("watches", old: old.watches, new: archive.watches, extra: "series_id", value: { $0.seriesID.uuidString })
            try sync("queue", old: old.queue, new: archive.queue, extra: "series_id", value: { $0.seriesID.uuidString })
            try sync("collections", old: old.collections, new: archive.collections)
            try sync("records", old: old.records, new: archive.records)
            let metadata = ["format": archive.format, "revision": String(archive.revision), "settings": try json(archive.settings)]
            let oldMetadata = ["format": old.format, "revision": String(old.revision), "settings": try json(old.settings)]
            for (key, value) in metadata where !metaKeys.contains(key) || oldMetadata[key] != value { try write("INSERT INTO meta VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value", [key, value]) }
            try execute("COMMIT"); lastSaveChangedRows = Int(sqlite3_total_changes64(db) - start)
            metaKeys = Set(metadata.keys); persisted = archive; persistedVersion = version
        } catch { try? execute("ROLLBACK"); throw error }
    }
    public func checkpoint() throws { lock.lock(); defer { lock.unlock() }; try execute("PRAGMA wal_checkpoint(TRUNCATE)") }
    private func sync<T: Encodable & Equatable & Identifiable>(_ table: String, old: [T], new: [T], extra: String? = nil, value: (T) -> String? = { _ in nil }) throws where T.ID: Hashable {
        if old == new { return }
        let previous = Dictionary(uniqueKeysWithValues: old.enumerated().map { ($0.element.id, ($0.offset, $0.element)) })
        let columns = extra.map { "id,ordinal,\($0),payload" } ?? "id,ordinal,payload"
        let placeholders = extra == nil ? "?,?,?" : "?,?,?,?"
        let update = extra.map { "ordinal=excluded.ordinal,\($0)=excluded.\($0),payload=excluded.payload" } ?? "ordinal=excluded.ordinal,payload=excluded.payload"
        for (i, item) in new.enumerated() where previous[item.id]?.0 != i || previous[item.id]?.1 != item {
            var row: [String?] = [String(describing: item.id), String(i)]
            if extra != nil { row.append(value(item)) }; row.append(try json(item))
            try write("INSERT INTO \(table)(\(columns)) VALUES(\(placeholders)) ON CONFLICT(id) DO UPDATE SET \(update)", row)
        }
    }
    private func json<T: Encodable>(_ value: T) throws -> String { String(decoding: try encoder.encode(value), as: UTF8.self) }
    private func objects<T: Decodable>(_ table: String, _ type: T.Type) throws -> [T] { try query("SELECT payload FROM \(table) ORDER BY ordinal,id").map { try decoder.decode(type, from: Data($0[0].utf8)) } }
    private func dataVersion() throws -> String { try query("PRAGMA data_version").first?.first ?? "" }
    private func failure() -> CineError { .storage(localized("SQLite сериалов: \(String(cString: sqlite3_errmsg(db)))")) }
    private func execute(_ sql: String) throws { guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw failure() } }
    private func write(_ sql: String, _ values: [String?]) throws {
        var statement: OpaquePointer?; guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw failure() }; defer { sqlite3_finalize(statement) }
        for (i, value) in values.enumerated() {
            let status: Int32
            if let value { status = sqlite3_bind_text(statement, Int32(i + 1), value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) } else { status = sqlite3_bind_null(statement, Int32(i + 1)) }
            guard status == SQLITE_OK else { throw failure() }
        }
        guard sqlite3_step(statement) == SQLITE_DONE else { throw failure() }
    }
    private func query(_ sql: String) throws -> [[String]] {
        var statement: OpaquePointer?; guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { throw failure() }; defer { sqlite3_finalize(statement) }
        var rows: [[String]] = []
        while true {
            let status = sqlite3_step(statement); if status == SQLITE_DONE { return rows }; guard status == SQLITE_ROW else { throw failure() }
            rows.append((0..<sqlite3_column_count(statement)).map { sqlite3_column_text(statement, $0).map { String(cString: $0) } ?? "" })
        }
    }
}
