import Foundation
import Testing
import CSQLite
@testable import CineCore

final class CriteriaMigrationTests {
    private var directories: [URL] = []
    deinit { for dir in directories { try? FileManager.default.removeItem(at: dir) } }
    private func legacy() throws -> (URL, Archive) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("CINELIST-legacy-\(UUID())"); directories.append(dir)
        var a = try DomainTests().fixture(); a.events[0].note = "Сеанс: сохранить"; a.watchlist = [WatchlistEntry(movieID: a.movies[0].id, note: "Очередь: сохранить")]
        var collection = FilmCollection(title: "Мой порядок"); collection.entries = a.movies.reversed().map { CollectionEntry(movieID: $0.id, note: "Позиция: сохранить") }; a.collections = [collection]
        a.achievements = SeedData.achievements(); _ = RuleEngine.reconcile(&a)
        do { let repo = try SQLiteRepository(directory: dir); try repo.save(a); try repo.checkpoint() }
        try withDB(dir) { db in
            for row in try rows(db, "SELECT id,payload FROM movies") {
                var payload = try JSONSerialization.jsonObject(with: Data(row[1].utf8)) as! [String: Any]
                payload["note"] = "Старый отзыв: \(row[0])\n\nАбзац 🎬"; payload["spoiler"] = true
                let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
                let escaped = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "'", with: "''")
                try sql(db, "UPDATE movies SET payload='\(escaped)' WHERE id='\(row[0])'")
            }
            try sql(db, "UPDATE meta SET value='1' WHERE key='schema'"); try sql(db, "PRAGMA user_version=1")
        }
        return (dir, a)
    }
    @Test func migrationRemovesOnlyReviewKeysAndPreservesExactOtherRows() throws {
        let (dir, expected) = try legacy()
        let before = try tables(dir)
        let repo = try SQLiteRepository(directory: dir)
        expectEqual(repo.removedReviewCount, 3); expectEqual(try repo.load(), expected)
        let after = try tables(dir)
        for table in ["events", "watchlist", "collections", "collection_entries", "achievements", "records"] { expectEqual(after[table], before[table], table) }
        for (old, new) in zip(before["movies"]!, after["movies"]!) {
            expectEqual(Array(old.prefix(5)), Array(new.prefix(5)))
            var payload = try JSONSerialization.jsonObject(with: Data(old[5].utf8)) as! [String: Any]
            payload.removeValue(forKey: "note"); payload.removeValue(forKey: "spoiler")
            let actual = try JSONSerialization.jsonObject(with: Data(new[5].utf8)) as! NSDictionary
            expectTrue(actual.isEqual(to: payload))
        }
        let backup = try #require(repo.migrationBackupURL)
        try withDB(backup.deletingLastPathComponent(), filename: backup.lastPathComponent) { db in
            expectEqual(try rows(db, "SELECT * FROM movies ORDER BY 1,2"), before["movies"])
            expectEqual(try rows(db, "PRAGMA user_version"), [["1"]])
        }
        let metaBefore = before["meta"]!.filter { $0[0] != "schema" }, metaAfter = after["meta"]!.filter { $0[0] != "schema" }
        expectEqual(metaAfter, metaBefore)
        try withDB(dir) { db in expectEqual(try rows(db, "PRAGMA user_version"), [["4"]]) }
    }
    @Test func reopeningNeverRepeatsMigrationOrRecreatesReviews() throws {
        let (dir, expected) = try legacy()
        do { let repo = try SQLiteRepository(directory: dir); expectEqual(try repo.load(), expected) }
        let before = try tables(dir)
        let again = try SQLiteRepository(directory: dir); expectNil(again.migrationBackupURL); expectEqual(again.removedReviewCount, 0)
        expectEqual(try again.load(), expected); try again.save(expected)
        expectEqual(try tables(dir), before); expectEqual(again.lastSaveChangedRows, 0)
    }
    @Test func failedValidationLeavesEveryReviewAndOtherRowUntouched() throws {
        let (dir, _) = try legacy()
        try withDB(dir) { db in
            let row = try rows(db, "SELECT id,payload FROM movies LIMIT 1")[0]
            var payload = try JSONSerialization.jsonObject(with: Data(row[1].utf8)) as! [String: Any]; payload["rating"] = 99
            let data = try JSONSerialization.data(withJSONObject: payload)
            let value = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "'", with: "''")
            try sql(db, "UPDATE movies SET payload='\(value)' WHERE id='\(row[0])'")
        }
        let before = try tables(dir)
        expectThrows(try SQLiteRepository(directory: dir)); expectEqual(try tables(dir), before)
        try withDB(dir) { db in expectEqual(try rows(db, "PRAGMA user_version"), [["1"]]) }
    }
    @Test func newerSchemaIsNeverMigratedOrWritten() throws {
        let (dir, _) = try legacy(); try withDB(dir) { try sql($0, "PRAGMA user_version=5") }
        let before = try tables(dir)
        expectThrows(try SQLiteRepository(directory: dir)); expectEqual(try tables(dir), before)
    }
    @Test func versionTwoDropsOnlyCriteriaWithoutRecalculatingAnyGeneralScore() throws {
        let (dir, expected) = try legacy()
        try withDB(dir) { db in
            for row in try rows(db, "SELECT id,payload FROM movies") {
                var payload = try JSONSerialization.jsonObject(with: Data(row[1].utf8)) as! [String: Any]
                payload.removeValue(forKey: "note"); payload.removeValue(forKey: "spoiler")
                payload["scorecard"] = ["scores": ["story": 20, "music": 20, "acting": 20], "usesForOverall": true]
                let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
                let value = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "'", with: "''")
                try sql(db, "UPDATE movies SET payload='\(value)' WHERE id='\(row[0])'")
            }
            try sql(db, "UPDATE meta SET value='2' WHERE key='schema'"); try sql(db, "PRAGMA user_version=2")
        }
        let before = try tables(dir), repo = try SQLiteRepository(directory: dir)
        expectEqual(repo.removedScorecardCount, 3); expectEqual(repo.removedReviewCount, 0)
        expectEqual(try repo.load(), expected)
        let after = try tables(dir)
        for table in ["events", "watchlist", "collections", "collection_entries", "achievements", "records"] { expectEqual(after[table], before[table], table) }
        for (old, new) in zip(before["movies"]!, after["movies"]!) {
            expectEqual(Array(old.prefix(5)), Array(new.prefix(5)))
            var payload = try JSONSerialization.jsonObject(with: Data(old[5].utf8)) as! [String: Any]; payload.removeValue(forKey: "scorecard")
            let actual = try JSONSerialization.jsonObject(with: Data(new[5].utf8)) as! NSDictionary
            expectTrue(actual.isEqual(to: payload))
        }
    }
    @Test func versionThreeAddsOnlyMissingAwardsAndKeepsExistingDefinitionsAndRecords() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("CINELIST-v3-\(UUID())"); directories.append(dir)
        var a = try DomainTests().fixture()
        var classic = Array(SeedData.achievements().prefix(11)); classic[0].title = "Сохранённое название"
        var custom = Achievement(title: "Свой маршрут"); custom.conditions[0].target = 1
        a.achievements = classic + [custom]
        let record = AchievementRecord(achievementID: custom.id, ruleVersion: 1, firstObserved: .distantPast, notified: false); a.records = [record]
        a.watchlist = [WatchlistEntry(movieID: a.movies[1].id, priority: .low, note: "Не менять")]
        var collection = FilmCollection(title: "Мой порядок"); collection.entries = a.movies.reversed().map { CollectionEntry(movieID: $0.id, note: "Сохранить") }; a.collections = [collection]
        do { let repo = try SQLiteRepository(directory: dir); try repo.save(a); try repo.checkpoint() }
        try withDB(dir) { db in try sql(db, "UPDATE meta SET value='3' WHERE key='schema'"); try sql(db, "PRAGMA user_version=3") }
        let before = try tables(dir), repo = try SQLiteRepository(directory: dir), loaded = try repo.load()
        expectEqual(repo.installedAchievementCount, 139)
        expectEqual(loaded.movies, a.movies); expectEqual(loaded.events, a.events); expectEqual(loaded.watchlist, a.watchlist); expectEqual(loaded.collections, a.collections); expectEqual(loaded.settings, a.settings)
        for old in a.achievements { expectEqual(loaded.achievements.first { $0.id == old.id }, old) }
        expectEqual(loaded.records.first { $0.id == record.id }, record)
        let newIDs = Set(loaded.achievements.map(\.id)).subtracting(a.achievements.map(\.id))
        expectTrue(loaded.records.filter { newIDs.contains($0.achievementID) }.allSatisfy(\.notified))
        expectEqual(loaded.records.filter { newIDs.contains($0.achievementID) }.count, repo.initialAwardCount)
        let after = try tables(dir)
        for table in ["movies", "events", "watchlist", "collections", "collection_entries"] { expectEqual(after[table], before[table], table) }
        let again = try SQLiteRepository(directory: dir); expectEqual(again.installedAchievementCount, 0); expectEqual(try again.load(), loaded)
    }
    private func withDB<T>(_ dir: URL, filename: String = "Library.sqlite", _ body: (OpaquePointer) throws -> T) throws -> T {
        var db: OpaquePointer?; guard sqlite3_open(dir.appendingPathComponent(filename).path, &db) == SQLITE_OK, let db else { throw CineError.storage("Test SQLite open") }
        defer { sqlite3_close(db) }; return try body(db)
    }
    private func sql(_ db: OpaquePointer, _ sql: String) throws {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw CineError.storage(String(cString: sqlite3_errmsg(db))) }
    }
    private func rows(_ db: OpaquePointer, _ sql: String) throws -> [[String]] {
        var s: OpaquePointer?; guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK else { throw CineError.storage("Test SQL prepare") }
        defer { sqlite3_finalize(s) }; var output: [[String]] = []
        while sqlite3_step(s) == SQLITE_ROW { output.append((0..<sqlite3_column_count(s)).map { sqlite3_column_text(s, $0).map { String(cString: $0) } ?? "" }) }
        return output
    }
    private func tables(_ dir: URL) throws -> [String: [[String]]] {
        try withDB(dir) { db in
            var output: [String: [[String]]] = [:]
            for table in ["meta", "movies", "events", "watchlist", "collections", "collection_entries", "achievements", "records"] { output[table] = try rows(db, "SELECT * FROM \(table) ORDER BY 1,2") }
            return output
        }
    }
}
