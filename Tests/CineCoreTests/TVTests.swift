import Foundation
import Testing
import CSQLite
@testable import CineCore

final class TVTests {
    private func fixture() throws -> TVArchive {
        var a = TVArchive(), show = TVSeries(title: "Отдельная история")
        show.tmdbID = 42; show.rating = 17; show.tmdbRating = 7.837; show.favorite = true; show.status = .watching; show.typicalRuntime = 45
        show.genres = [Facet(id: "g:drama", name: "Драма")]; show.countries = [Facet(id: "country:RU", name: "Россия")]
        var season = TVSeason(number: 1, count: 3); season.detailsLoaded = true
        for i in season.episodes.indices { season.episodes[i].airDate = try Day("2020-01-0\(i + 1)") }
        season.episodes[0].runtime = 42
        show.seasons = [season, TVSeason(number: 0, count: 1)]; a.series = [show]; try TVValidation.archive(a); return a
    }
    private func directory() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("CINELIST-TV-tests-\(UUID())") }
    @Test func filmAndTVWithSameTMDBIDNeverIntersect() throws {
        let root = directory(); defer { try? FileManager.default.removeItem(at: root) }
        let movies = try SQLiteRepository(directory: root)
        var film = Archive(), movie = Movie(title: "Фильм"); movie.tmdbID = 42; movie.rating = 19; film.movies = [movie]; film.events = [WatchEvent(movieID: movie.id, day: nil)]
        try movies.save(film); let before = try movies.load()
        let series = try TVRepository(directory: root.appendingPathComponent("Series")); var a = try fixture(); try series.save(a)
        try a.markEpisode(a.series[0].id, key: .init(season: 1, number: 1)); a.revision += 1; try series.save(a)
        #expect(try movies.load() == before); #expect(try series.load() == a)
        #expect(series.databaseURL.lastPathComponent == "Series.sqlite"); #expect(movies.databaseURL != series.databaseURL)
        #expect(Statistics.calculate(before).watches == 1); #expect(TVSnapshot.calculate(a).statistics[.sessions] == 1)
    }
    @Test func progressUsesDistinctRegularEpisodesAndKeepsRepeatsAndSpecials() throws {
        var a = try fixture(); let id = a.series[0].id
        try a.markEpisode(id, key: .init(season: 1, number: 1)); try a.markEpisode(id, key: .init(season: 1, number: 1))
        #expect(a.watches.count == 1)
        try a.markEpisode(id, key: .init(season: 1, number: 1), repeatWatch: true); try a.markEpisode(id, key: .init(season: 0, number: 1))
        let s = TVSnapshot.calculate(a)
        #expect(s.progress[id]?.total == 3); #expect(s.progress[id]?.watched == 1); #expect(s.progress[id]?.next?.key.number == 2)
        #expect(s.statistics[.sessions] == 3); #expect(s.statistics[.episodes] == 2); #expect(s.statistics[.rewatches] == 1)
        #expect(s.statistics.knownMinutes == 84); #expect(s.statistics.estimatedMinutes == 45)
        #expect(a.series[0].rating == 17); #expect(a.series[0].tmdbRating == 7.837)
    }
    @Test func bulkSeasonKeepsExistingDatesNotesAndSkipsFutureEpisodes() throws {
        var a = try fixture(); let id = a.series[0].id
        a.series[0].seasons[0].episodes[2].airDate = try Day("9999-01-01")
        try a.markEpisode(id, key: .init(season: 1, number: 1), day: try Day("2021-02-03")); a.watches[0].note = "Сохранить точно"; let old = a.watches[0]
        #expect(try a.markSeason(id, number: 1, day: nil) == 1); #expect(a.watches[0] == old); #expect(a.watches.count == 2)
        let before = a; #expect(try a.markSeason(id, number: 1, day: nil) == 0); #expect(a == before)
        var b = try fixture(); let original = b
        #expect(throws: Error.self) { try b.markSeason(b.series[0].id, number: 1, day: Day("9999-01-01")) }
        #expect(b == original)
    }
    @Test func futureEpisodesAndUnknownFuturePositionsCannotBeMarked() throws {
        var a = try fixture(); let id = a.series[0].id
        a.series[0].nextEpisode = TVEpisode(season: 1, number: 2, airDate: try Day("9999-01-01"))
        a.series[0].seasons[0].episodes[1].airDate = nil; a.series[0].seasons[0].episodes[2].airDate = nil
        let original = a
        #expect(throws: Error.self) { try a.markEpisode(id, key: .init(season: 1, number: 2)) }; #expect(a == original)
        #expect(throws: Error.self) { try a.markEpisode(id, key: .init(season: 1, number: 3), day: nil) }; #expect(a == original)
        #expect(TVSnapshot.calculate(a).progress[id]?.upcoming?.key.number == 2)
    }
    @Test func releasedOnlyNeverAssumesUnknownDatesAreReleased() throws {
        var a = try fixture(); let id = a.series[0].id
        a.series[0].seasons[0].episodes[1].airDate = nil; a.series[0].seasons[0].episodes[2].airDate = try Day("9999-01-01")
        #expect(try a.markSeason(id, number: 1, day: nil, releasedOnly: true) == 1)
        #expect(a.watches.first?.episode.number == 1)
    }
    @Test func completionAndQueueBehaveAsSeriesProgress() throws {
        var a = try fixture(); let id = a.series[0].id; a.series[0].status = .planned; a.series[0].productionStatus = "Ended"
        try a.setQueue(id, included: true, priority: .high); a.queue[0].note = "Очередь отдельно"; let entry = a.queue[0]
        try a.setQueue(id, included: true, priority: .low); #expect(a.queue[0].createdAt == entry.createdAt); #expect(a.queue[0].note == entry.note)
        try a.markEpisode(id, key: .init(season: 1, number: 1)); #expect(a.series[0].status == .watching); #expect(a.queue.isEmpty)
        try a.markSeason(id, number: 1, day: nil); #expect(a.series[0].status == .completed); #expect(TVSnapshot.calculate(a).progress[id]?.completedSeasons == 1)
        a.unmarkEpisode(id, key: .init(season: 1, number: 2)); #expect(a.series[0].status == .watching); #expect(a.series[0].rating == 17)
    }
    @Test func TVMetadataRefreshRetainsPersonalFieldsAndEpisodeHistory() throws {
        var a = try fixture(); let id = a.series[0].id
        a.series[0].poster = "images/own.jpg"; a.series[0].overrides = ["title", "runtime", "dates"]
        a.series[0].firstAirDate = try Day("2001-01-01")
        try a.markEpisode(id, key: .init(season: 1, number: 3), day: nil); try a.setQueue(id, included: true, priority: .high); let before = a
        var remote = TVSeries(title: "Новое имя"); remote.tmdbID = 42; remote.typicalRuntime = 100; remote.tmdbRating = 9.125; remote.firstAirDate = try Day("2002-01-01"); remote.seasons = [TVSeason(number: 1, count: 1), TVSeason(number: 2, count: 2)]
        try a.mergeMetadata(remote, into: id)
        #expect(a.series[0].title == before.series[0].title); #expect(a.series[0].rating == 17); #expect(a.series[0].favorite)
        #expect(a.series[0].poster == "images/own.jpg"); #expect(a.series[0].typicalRuntime == 45); #expect(a.series[0].firstAirDate == before.series[0].firstAirDate)
        #expect(a.series[0].tmdbRating == 9.125); #expect(a.watches == before.watches); #expect(a.queue == before.queue)
        #expect(a.series[0].seasons.contains { $0.number == 2 }); #expect(a.series[0].seasons[0].episodes.count == 3)
        var season = TVSeason(number: 1, count: 1); season.detailsLoaded = true; season.episodes[0].title = "Настоящее название"
        try a.mergeSeason(season, into: id); #expect(a.series[0].seasons[0].episodes[0].title == "Настоящее название"); #expect(a.watches == before.watches); try TVValidation.archive(a)
    }
    @Test func duplicateImportIsIdempotentAndRemovalIsScoped() throws {
        var a = try fixture(); let original = a
        var duplicate = TVSeries(title: "Дубликат"); duplicate.tmdbID = 42
        #expect(try a.upsert(duplicate) == original.series[0].id); #expect(a == original)
        let id = a.series[0].id; try a.markEpisode(id, key: .init(season: 1, number: 1)); try a.setQueue(id, included: true)
        var collection = TVCollection(title: "Своё"); collection.seriesIDs = [id]; a.collections = [collection]
        a.removeSeries(id); #expect(a.series.isEmpty && a.watches.isEmpty && a.queue.isEmpty); #expect(a.collections[0].seriesIDs.isEmpty); try TVValidation.archive(a)
    }
    @Test func calendarAndStatisticsDistinguishKnownEstimatedUndatedAndLeapDays() throws {
        var a = try fixture(); let id = a.series[0].id
        for (n, date) in ["2024-02-28", "2024-02-29", "2024-03-01"].enumerated() { try a.markEpisode(id, key: .init(season: 1, number: n + 1), day: Day(date)) }
        try a.markEpisode(id, key: .init(season: 1, number: 1), day: nil, repeatWatch: true)
        let s = TVSnapshot.calculate(a).statistics
        #expect(s[.days] == 3 && s[.streak] == 3 && s[.marathon] == 1); #expect(s.undated == 1)
        #expect(s.knownMinutes == 84 && s.estimatedMinutes == 90 && s.unknownRuntime == 0); #expect(s.averageRating == 8.5)
    }
    @Test func awardsAreStableSeparateAndReconcileOnlyOnce() throws {
        var a = try fixture(); #expect(TVAward.catalog.count >= 50); #expect(Set(TVAward.catalog.map(\.id)).count == TVAward.catalog.count)
        try a.markEpisode(a.series[0].id, key: .init(season: 1, number: 1))
        let s = TVSnapshot.calculate(a), first = TVSnapshot.reconcile(&a, snapshot: s, notified: true)
        #expect(!first.isEmpty); let records = a.records
        #expect(TVSnapshot.reconcile(&a, snapshot: s).isEmpty); #expect(a.records == records); #expect(a.records.allSatisfy { $0.notified })
        a.watches = []; let empty = TVSnapshot.calculate(a); #expect(empty.statistics[.episodes] == 0); #expect(a.records == records)
    }
    @Test func repositoryUsesIncrementalWritesAndPreservesAllDataOnReopen() throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        var a = try fixture(); let repo = try TVRepository(directory: dir); try repo.save(a); try repo.save(a); #expect(repo.lastSaveChangedRows == 0)
        try a.markEpisode(a.series[0].id, key: .init(season: 1, number: 1)); a.revision += 1; try repo.save(a); #expect(repo.lastSaveChangedRows == 2)
        let copy = try TVRepository(directory: dir); #expect(try copy.load() == a)
        var invalid = a; invalid.watches[0].seriesID = UUID(); #expect(throws: Error.self) { try repo.save(invalid) }; #expect(try repo.load() == a)
    }
    @Test func staleWriterCannotOverwriteTheNewerLibrary() throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let first = try TVRepository(directory: dir), second = try TVRepository(directory: dir); var a = try fixture(); try first.save(a); let old = try second.load()
        a.series[0].rating = 20; a.revision += 1; try first.save(a)
        #expect(throws: Error.self) { try second.save(old) }; #expect(try first.load() == a)
    }
    @Test func backupRoundTripAndForeignFormatsCannotReplaceSeries() throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let a = try fixture(), repository = try TVRepository(directory: dir); try repository.save(a)
        let envelope = try TVBackup.decode(TVBackup.encode(a, directory: dir)); #expect(envelope.archive == a)
        let filmData = try BackupService.encode(archive: Archive(), directory: dir)
        #expect(throws: Error.self) { try TVBackup.decode(filmData) }
        #expect(throws: Error.self) { try BackupService.decode(TVBackup.encode(a, directory: dir)) }
        try TVBackup.restore(envelope, into: repository); var expected = a; expected.revision += 1; #expect(try repository.load() == expected)
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("Recovery").path).count == 1)
    }
    @Test func malformedLinksNumbersAndSettingsNeverPersist() throws {
        let a = try fixture()
        var b = a; b.series[0].seasons.append(b.series[0].seasons[0]); #expect(throws: Error.self) { try TVValidation.archive(b) }
        b = a; b.series[0].rating = 21; #expect(throws: Error.self) { try TVValidation.archive(b) }
        b = a; b.series[0].poster = "../Library.sqlite"; #expect(throws: Error.self) { try TVValidation.archive(b) }
        b = a; b.settings.theme = "unknown"; #expect(throws: Error.self) { try TVValidation.archive(b) }
    }
    @Test func demoContainsNoRealTMDBIdentityAndNeverSeedsPersonal() throws {
        let demo = TVSeed.demo(); try TVValidation.archive(demo); #expect(demo.series.count == 6); #expect(!demo.watches.isEmpty)
        #expect(demo.series.allSatisfy { $0.tmdbID == nil && $0.tmdbRating == nil }); #expect(TVArchive().series.isEmpty)
    }
    @Test func notYetReleasedSeasonAndDayCacheStayAccurate() throws {
        var a = try fixture(); let id = a.series[0].id
        a.series[0].seasons[0].airDate = try Day("9999-01-01")
        for i in a.series[0].seasons[0].episodes.indices { a.series[0].seasons[0].episodes[i].airDate = nil }
        #expect(try a.markSeason(id, number: 1, day: nil) == 0); #expect(a.watches.isEmpty)
        a.series[0].seasons[0].airDate = nil; a.series[0].seasons[0].episodes[0].airDate = try Day("2024-03-02")
        a.series[0].nextEpisode = a.series[0].seasons[0].episodes[0]
        let first = TVSnapshot.calculate(a, today: try Day("2024-03-01"))
        let second = TVSnapshot.calculate(a, previous: first, today: try Day("2024-03-02"))
        #expect(first.progress[id]?.upcoming?.key.number == 1); #expect(second.progress[id]?.upcoming == nil)
    }
    @Test func newEpisodesInvalidateSeasonDetailsWithoutLosingExistingTitlesOrDates() throws {
        var a = try fixture(); let id = a.series[0].id; a.series[0].seasons[0].episodes[0].title = "Сохранённое название"
        var remote = TVSeries(title: "Сериал"); remote.tmdbID = 42; remote.seasons = [TVSeason(number: 1, count: 4)]
        try a.mergeMetadata(remote, into: id)
        #expect(a.series[0].seasons[0].episodes.count == 4); #expect(!a.series[0].seasons[0].detailsLoaded)
        #expect(a.series[0].seasons[0].episodes[0].title == "Сохранённое название"); #expect(a.series[0].seasons[0].episodes[0].airDate?.value == "2020-01-01")
    }
    @Test func backupImagesAreValidatedRemappedAndNeverOverwriteExistingFiles() throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        let repository = try TVRepository(directory: dir)
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        let path = "images/original.png"; try png.write(to: dir.appendingPathComponent(path))
        var a = try fixture(); a.series[0].poster = path; try repository.save(a)
        let envelope = try TVBackup.decode(TVBackup.encode(a, directory: dir)); try TVBackup.restore(envelope, into: repository)
        let restored = try repository.load(); #expect(restored.series[0].poster != path)
        #expect(try Data(contentsOf: dir.appendingPathComponent(restored.series[0].poster!)) == png); #expect(try Data(contentsOf: dir.appendingPathComponent(path)) == png)
        var broken = envelope; broken.images = [:]; let before = try repository.load()
        #expect(throws: Error.self) { try TVBackup.restore(broken, into: repository) }; #expect(try repository.load() == before)
        broken = envelope; broken.images["images/../bad.png"] = png; #expect(throws: Error.self) { try TVBackup.decode(JSONEncoder().encode(broken)) }
    }
    @Test func futureDatabaseVersionIsRejectedWithoutChangingItsBytes() throws {
        let dir = directory(); defer { try? FileManager.default.removeItem(at: dir) }
        var repository: TVRepository? = try TVRepository(directory: dir); try repository!.save(fixture()); try repository!.checkpoint(); repository = nil
        let path = dir.appendingPathComponent("Series.sqlite"); var db: OpaquePointer?
        #expect(sqlite3_open(path.path, &db) == SQLITE_OK); #expect(sqlite3_exec(db, "PRAGMA user_version=2", nil, nil, nil) == SQLITE_OK); sqlite3_close(db)
        let before = try Data(contentsOf: path)
        #expect(throws: Error.self) { try TVRepository(directory: dir) }; #expect(try Data(contentsOf: path) == before)
    }
}
