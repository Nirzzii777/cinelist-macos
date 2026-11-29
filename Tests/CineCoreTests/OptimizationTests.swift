import Foundation
import Testing
import CSQLite
@testable import CineCore

final class OptimizationTests {
    private var directories: [URL] = []
    deinit { for path in directories { try? FileManager.default.removeItem(at: path) } }
    private func repository() throws -> SQLiteRepository {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("CINELIST-optimization-\(UUID())")
        directories.append(path); return try SQLiteRepository(directory: path)
    }
    @Test func smallEditPreservesEverythingAndWritesOnlyChangedRows() throws {
        let repo = try repository(); var a = try DomainTests().fixture()
        a.watchlist = [WatchlistEntry(movieID: a.movies[1].id)]
        var collection = FilmCollection(title: "Мой топ", isRanking: true)
        collection.entries = a.movies.reversed().map { CollectionEntry(movieID: $0.id, note: "Заметка к позиции") }
        a.collections = [collection]; a.achievements = SeedData.achievements(); _ = RuleEngine.reconcile(&a)
        try repo.save(a)
        a.movies[0].favorite.toggle(); a.revision += 1
        try repo.save(a)
        expectEqual(repo.lastSaveChangedRows, 2) // One movie and revision, no history/list rewrites.
        expectEqual(try repo.load(), a)
        a.settings.theme = "light"; a.revision += 1; try repo.save(a)
        expectEqual(repo.lastSaveChangedRows, 2)
        expectEqual(try repo.load(), a)
        try repo.save(a); expectEqual(repo.lastSaveChangedRows, 0)
    }
    @Test func reorderingAndDeletingStillPreserveUnrelatedRecords() throws {
        let repo = try repository(); var a = try DomainTests().fixture()
        var collection = FilmCollection(title: "Мой порядок"); collection.entries = a.movies.map { CollectionEntry(movieID: $0.id) }; a.collections = [collection]
        try repo.save(a)
        a.collections[0].entries.reverse(); a.revision += 1; try repo.save(a)
        expectEqual(try repo.load(), a)
        let removed = a.movies[0].id; a.removeMovie(removed); a.revision += 1; try repo.save(a)
        expectEqual(try repo.load(), a)
        let reopened = try SQLiteRepository(directory: repo.directory)
        expectEqual(try reopened.load(), a)
    }
    @Test func tmdbIdentitySwapIsAtomic() throws {
        let repo = try repository(); var a = try DomainTests().fixture()
        a.movies[0].tmdbID = 42; a.movies[1].tmdbID = 43; try repo.save(a)
        a.movies[0].tmdbID = 43; a.movies[1].tmdbID = 42; a.revision += 1
        try repo.save(a); expectEqual(try repo.load(), a)
    }
    @Test func staleWriterCannotEraseAnotherInstanceChanges() throws {
        let first = try repository(); var initial = try DomainTests().fixture(); try first.save(initial)
        let second = try SQLiteRepository(directory: first.directory); var stale = try second.load()
        initial.movies[0].overview = "Изменение из первого окна"; initial.revision += 1; try first.save(initial)
        stale.movies[1].overview = "Изменение из устаревшего окна"; stale.revision += 1
        expectThrows(try second.save(stale))
        expectEqual(try first.load(), initial)
        var fresh = try second.load(); fresh.movies[1].overview = stale.movies[1].overview; fresh.revision += 1; try second.save(fresh)
        expectEqual(try first.load(), fresh)
    }
    @Test func batchedRulesKeepIdenticalValuesAndSampleFilms() throws {
        var a = try DomainTests().fixture(); a.achievements = SeedData.achievements()
        var custom = Achievement(title: "Составное правило"); custom.conditions[0].filter.genres = ["g1", "g3"]
        var other = RuleCondition(metric: .minutes, target: 200); other.period.kind = .bestMonth
        custom.conditions.append(other); a.achievements.append(custom)
        let separate = a.achievements.map { RuleEngine.evaluate($0, in: a) }
        let together = RuleEngine.evaluateAll(in: a)
        expectEqual(together, separate)
        expectEqual(RuleEngine.reconcile(&a), together)
    }
    @Test func indexedFilterRespectsCollectionsAndUnknownValues() throws {
        var a = try DomainTests().fixture(); var collection = FilmCollection(title: "Подборка")
        collection.entries = [CollectionEntry(movieID: a.movies[0].id), CollectionEntry(movieID: a.movies[1].id)]; a.collections = [collection]
        var filter = MovieFilter(); filter.collectionID = collection.id; filter.maxRuntime = 100; filter.watched = true
        let index = ArchiveIndex(a)
        expectEqual(LibraryQuery.movies(in: a, filter: filter, sort: .title, index: index).map(\.id), [a.movies[0].id])
        filter.maxRuntime = nil; filter.genres = ["g2"]
        expectEqual(LibraryQuery.movies(in: a, filter: filter, sort: .title, index: index).map(\.id), [a.movies[0].id, a.movies[1].id])
        expectEqual(LibraryQuery.movies(in: a, search: "ПЕРВЫЙ РЕЖИССЁР", index: index).count, 2)
    }
    @Test func appearanceAndQueueDoNotInvalidateAnalyticsWhileNewWatchesDo() throws {
        var a = try DomainTests().fixture(); a.achievements = SeedData.achievements()
        let initial = LibrarySnapshot.calculate(a)
        a.settings.theme = "light"; a.revision += 1
        let appearance = LibrarySnapshot.calculate(a, previous: initial)
        expectEqual(appearance.analyticsRevision, initial.analyticsRevision)
        expectEqual(appearance.queryRevision, initial.queryRevision)
        expectEqual(appearance.statistics, initial.statistics); expectEqual(appearance.achievements, initial.achievements)
        a.watchlist.append(WatchlistEntry(movieID: a.movies[0].id)); a.revision += 1
        let queue = LibrarySnapshot.calculate(a, previous: appearance)
        expectEqual(queue.analyticsRevision, appearance.analyticsRevision)
        expectEqual(queue.achievements, appearance.achievements)
        a.events.append(WatchEvent(movieID: a.movies[0].id, day: nil)); a.revision += 1
        let watch = LibrarySnapshot.calculate(a, previous: queue)
        expectEqual(watch.statistics.watches, queue.statistics.watches + 1)
        expectEqual(watch.statistics.rewatches, queue.statistics.rewatches + 1)
        expectEqual(watch.achievements, RuleEngine.evaluateAll(in: a))
        expectTrue(watch.analyticsRevision > queue.analyticsRevision)
    }
    @Test func missingSettingsNeverMakeAnExistingLibraryLookEmpty() throws {
        let repo = try repository(); let archive = try DomainTests().fixture(); try repo.save(archive)
        var db: OpaquePointer?
        expectEqual(sqlite3_open(repo.databaseURL.path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        expectEqual(sqlite3_exec(db, "DELETE FROM meta", nil, nil, nil), SQLITE_OK)
        let containsData = try repo.hasStoredContent(); expectTrue(containsData)
        let recovered = try repo.load()
        expectEqual(recovered.movies, archive.movies); expectEqual(recovered.events, archive.events)
    }
}
