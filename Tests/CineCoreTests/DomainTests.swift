import Foundation
import Testing
@testable import CineCore

final class DomainTests {
    func fixture() throws -> Archive {
        var a = Archive()
        var one = Movie(title: "Альфа"); one.id = SeedData.id(1); one.year = 1999; one.runtime = 90; one.rating = 15; one.favorite = true
        one.genres = [Facet(id: "g1", name: "Драма"), Facet(id: "g2", name: "Фантастика")]
        one.countries = [Facet(id: "us", name: "США")]; one.directors = [Facet(id: "d1", name: "Первый режиссёр")]
        one.tags = [Facet(id: "t1", name: "Любимое")]
        var two = Movie(title: "Бета"); two.id = SeedData.id(2); two.year = 2001; two.genres = [Facet(id: "g2", name: "Фантастика")]
        two.countries = [Facet(id: "jp", name: "Япония")]; two.directors = one.directors
        var three = Movie(title: "Гамма"); three.id = SeedData.id(3); three.year = 1975; three.runtime = 30; three.rating = 20
        three.genres = [Facet(id: "g3", name: "Короткометражный")]; three.countries = [Facet(id: "fr", name: "Франция"), Facet(id: "uk", name: "Великобритания")]; three.directors = [Facet(id: "d2", name: "Другой режиссёр")]
        a.movies = [one, two, three]
        a.events = [WatchEvent(movieID: one.id, day: try Day("2020-01-01"), rating: 10), WatchEvent(movieID: one.id, day: try Day("2020-01-31"), rating: 18), WatchEvent(movieID: two.id, day: try Day("2020-02-01")), WatchEvent(movieID: two.id, day: nil), WatchEvent(movieID: three.id, day: try Day("2020-01-31"), rating: 20)]
        return a
    }
    @Test func testOneMovieTwoWatches() throws {
        var a = Archive(); let m = Movie(title: "Фильм"); a.movies = [m]; a.events = [WatchEvent(movieID: m.id, day: nil), WatchEvent(movieID: m.id, day: .today)]
        let s = Statistics.calculate(a); expectEqual(s.uniqueMovies, 1); expectEqual(s.watches, 2); expectEqual(s.rewatches, 1)
    }
    @Test func testRatingCommaDotAndInvalidValues() throws {
        expectEqual(try Rating.parse("7,5"), 15); expectEqual(try Rating.parse(" 7.5 "), 15)
        expectNil(try Rating.parse(""))
        for value in ["0", "0.5", "10.5", "7.3", "-1", "NaN", "inf", "abc", "7,5,0"] { expectThrows(try Rating.parse(value), value) }
    }
    @Test func testAverageExcludesNullUsesUniqueMovies() throws {
        let s = Statistics.calculate(try fixture()); expectEqual(s.averageRating!, 8.75, accuracy: 0.00001); expectEqual(s.unratedMovies, 1)
        var a = Archive(); a.movies = [Movie(title: "Без оценки")]; a.events = [WatchEvent(movieID: a.movies[0].id, day: nil)]; expectNil(Statistics.calculate(a).averageRating)
    }
    @Test func testWatchRatingIndependentAndExplicitUpdate() throws {
        var a = try fixture(); var e = a.events[0]; e.rating = 4
        try a.saveWatch(e, updateRating: false, removeFromQueue: false); expectEqual(a.movies[0].rating, 15)
        try a.saveWatch(e, updateRating: true, removeFromQueue: false); expectEqual(a.movies[0].rating, 4)
        a.events.removeAll(); expectEqual(a.movies[0].rating, 4); expectTrue(LibraryQuery.ranking(a).isEmpty)
    }
    @Test func testRankingEligibilityAndStableTies() throws {
        var a = try fixture(); var unseen = Movie(title: "ААА"); unseen.rating = 20; a.movies.append(unseen)
        a.movies[0].rating = 20; a.movies[2].title = a.movies[0].title
        let ids = LibraryQuery.ranking(a).map(\.id); expectEqual(ids, [a.movies[0].id, a.movies[2].id]); a.movies.reverse(); expectEqual(LibraryQuery.ranking(a).map(\.id), ids)
        expectEqual(LibraryQuery.ranking(a, watchedYear: 2020).count, 2); expectTrue(LibraryQuery.ranking(a, watchedYear: 2021).isEmpty)
    }
    @Test func testUnknownDateAndCalendarPeriod() throws {
        let a = try fixture(); var p = Period(); p.kind = .year; p.year = 2020
        let s = Statistics.calculate(a, period: p); expectEqual(s.watches, 4); expectEqual(s.undatedEvents, 1)
        expectNil(a.events[3].day)
    }
    @Test func testDaySurvivesTimeZonesAndRejectsInvalidDate() throws {
        let day = try Day("2020-02-29")
        let data = try JSONEncoder().encode(day)
        let old = NSTimeZone.default; defer { NSTimeZone.default = old }
        for offset in [-43200, 0, 50400] { NSTimeZone.default = TimeZone(secondsFromGMT: offset)!; expectEqual(try JSONDecoder().decode(Day.self, from: data).value, "2020-02-29") }
        for invalid in ["2021-02-29", "2020-13-01", "2020-04-31", "2020-1-01", "2020-1-001", "nonsense"] { expectThrows(try Day(invalid)) }
    }
    @Test func testUnknownRuntimeIsNotZeroAndKnownTimeCountsRepeats() throws {
        let a = try fixture(); var f = MovieFilter(); f.maxRuntime = 100
        expectFalse(f.matches(a.movies[1], in: a)); expectTrue(f.matches(a.movies[0], in: a))
        let s = Statistics.calculate(a); expectEqual(s.knownMinutes, 210); expectEqual(s.unknownRuntimeEvents, 2)
    }
    @Test func testDuplicateTMDBAndSameTitleDifferentYears() throws {
        var a = Archive(); var m = Movie(title: "Одинаковое имя"); m.tmdbID = 42; m.year = 2000; try a.upsertMovie(m)
        var duplicate = Movie(title: "Другое имя"); duplicate.tmdbID = 42; expectEqual(try a.upsertMovie(duplicate), m.id); expectEqual(a.movies.count, 1)
        var separate = Movie(title: m.title); separate.year = 2020; try a.upsertMovie(separate); expectEqual(a.movies.count, 2)
    }
    @Test func testMetadataMergePreservesPersonalDataAndOverrides() throws {
        var local = try fixture().movies[0]; local.overrides = ["title", "runtime", "poster"]; local.poster = "images/local.jpg"
        var remote = Movie(title: "Новое название"); remote.runtime = 170; remote.year = 2005; remote.tmdbID = 42; remote.tmdbRating = 8
        let result = MetadataMerge.apply(remote, to: local)
        expectEqual(result.id, local.id); expectEqual(result.title, local.title); expectEqual(result.runtime, 90); expectEqual(result.poster, local.poster)
        expectEqual(result.rating, 15); expectTrue(result.favorite); expectEqual(result.tags, local.tags); expectEqual(result.year, 2005)
    }
    @Test func testEveryAchievementMetric() throws {
        var a = try fixture(); var collection = FilmCollection(title: "Все"); collection.entries = a.movies.map { CollectionEntry(movieID: $0.id) }; a.collections.append(collection)
        let controls: [(Metric, Int)] = [(.uniqueMovies, 3), (.watches, 5), (.rewatches, 2), (.minutes, 210), (.countries, 4), (.directors, 2), (.genres, 3), (.decades, 3), (.ratedMovies, 2), (.collectionComplete, 3), (.directorMaximum, 2)]
        for (metric, expected) in controls { var definition = Achievement(title: "Тест"); var condition = RuleCondition(metric: metric, target: 100); condition.collectionID = collection.id; definition.conditions = [condition]; expectEqual(RuleEngine.evaluate(definition, in: a).conditions[0].value, expected, metric.rawValue) }
    }
    @Test func testMultipleFiltersORWithinANDTogether() throws {
        let a = try fixture(); var f = MovieFilter(); f.genres = ["g1", "g3"]; f.countries = ["us", "jp"]; expectTrue(f.matches(a.movies[0], in: a)); expectFalse(f.matches(a.movies[2], in: a))
        f.minRating = 16; expectFalse(f.matches(a.movies[0], in: a)); expectFalse(f.matches(a.movies[1], in: a))
    }
    @Test func testANDORConditionsAndInclusiveBoundaries() throws {
        let a = try fixture(); var definition = Achievement(title: "Тест"); var one = RuleCondition(metric: .uniqueMovies, target: 2); one.period.kind = .dates; one.period.start = try Day("2020-01-01"); one.period.end = try Day("2020-01-31")
        let two = RuleCondition(metric: .minutes, target: 1000); definition.conditions = [one, two]
        expectEqual(RuleEngine.evaluate(definition, in: a).conditions[0].value, 2); expectFalse(RuleEngine.evaluate(definition, in: a).completed)
        definition.mode = .any; expectTrue(RuleEngine.evaluate(definition, in: a).completed)
    }
    @Test func testBestMonthDoesNotCombineMonthsAndDirectorMaximumUsesUnique() throws {
        let a = try fixture(); var definition = Achievement(title: "Тест"); definition.conditions[0].period.kind = .bestMonth
        expectEqual(RuleEngine.evaluate(definition, in: a).conditions[0].value, 2)
        definition.conditions[0].metric = .directorMaximum; definition.conditions[0].period.kind = .allTime
        expectEqual(RuleEngine.evaluate(definition, in: a).conditions[0].value, 2)
    }
    @Test func testSinceCreationUsesWatchDayNotInsertionTime() throws {
        let a = try fixture(); var d = Achievement(title: "Тест"); d.createdAt = try Day("2020-01-31").date; d.conditions[0].period.kind = .sinceCreation
        expectEqual(RuleEngine.evaluate(d, in: a).conditions[0].value, 3)
    }
    @Test func testEmptyCollectionAndChangingMembership() throws {
        var a = try fixture(); let collection = FilmCollection(title: "Пустая"); a.collections = [collection]
        var d = Achievement(title: "Всё"); d.conditions[0].metric = .collectionComplete; d.conditions[0].collectionID = collection.id
        expectFalse(RuleEngine.evaluate(d, in: a).completed)
        a.collections[0].entries = [CollectionEntry(movieID: a.movies[0].id)]; expectTrue(RuleEngine.evaluate(d, in: a).completed)
        let m = Movie(title: "Не просмотрен"); a.movies.append(m); a.collections[0].entries.append(CollectionEntry(movieID: m.id)); expectFalse(RuleEngine.evaluate(d, in: a).completed)
        a.collections.removeAll(); expectTrue(RuleEngine.evaluate(d, in: a).needsSetup)
    }
    @Test func testDeletedFilterSourceNeedsSetup() throws {
        let a = try fixture(); var d = Achievement(title: "Удалённый тег"); d.conditions[0].filter.tags = ["missing"]
        expectTrue(RuleEngine.evaluate(d, in: a).needsSetup)
    }
    @Test func testRevokeAndRegainDoesNotDuplicateRecord() throws {
        var a = try fixture(); var d = Achievement(title: "Три истории"); d.conditions[0].target = 3; a.achievements = [d]
        expectTrue(RuleEngine.reconcile(&a)[0].completed); expectEqual(a.records.count, 1); a.records[0].notified = true
        let events = a.events; a.events.removeAll(); expectFalse(RuleEngine.reconcile(&a)[0].completed); expectEqual(a.records.count, 1)
        a.events = events; expectTrue(RuleEngine.reconcile(&a)[0].completed); expectEqual(a.records.count, 1); expectTrue(a.records[0].notified)
        a.achievements[0].ruleVersion += 1; _ = RuleEngine.reconcile(&a); expectEqual(a.records.count, 2)
    }
    @Test func testCascadeMovieDeletion() throws {
        var a = try fixture(); let id = a.movies[0].id; a.watchlist = [WatchlistEntry(movieID: id)]; var c = FilmCollection(title: "К"); c.entries = [CollectionEntry(movieID: id)]; a.collections = [c]
        a.removeMovie(id); expectFalse(a.events.contains { $0.movieID == id }); expectTrue(a.watchlist.isEmpty); expectTrue(a.collections[0].entries.isEmpty); try Validation.archive(a)
    }
    @Test func testTonightExcludesWatchedAndUnknownRuntime() throws {
        var a = try fixture(); a.watchlist = a.movies.map { WatchlistEntry(movieID: $0.id) }
        expectTrue(LibraryQuery.tonight(a).isEmpty); expectEqual(LibraryQuery.tonight(a, maxRuntime: 100, allowRewatches: true).count, 2)
    }
    @Test func testInvalidRulesRejected() {
        var d = Achievement(title: ""); expectThrows(try Validation.achievement(d)); d.title = "Тест"; d.conditions[0].target = 0; expectThrows(try Validation.achievement(d))
        d.conditions = Array(repeating: RuleCondition(), count: 6); expectThrows(try Validation.achievement(d))
    }
}
