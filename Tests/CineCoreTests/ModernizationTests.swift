import Foundation
import Testing
@testable import CineCore

final class ModernizationTests {
    @Test func catalogHas150StableUniqueAwardsWithoutReplacingClassics() throws {
        let first = SeedData.achievements(), second = SeedData.achievements()
        expectEqual(first.count, 150); expectEqual(Set(first.map(\.id)).count, first.count)
        expectEqual(first.map(\.id), second.map(\.id))
        expectEqual(first.suffix(139).map { $0.conditions.map(\.id) }, second.suffix(139).map { $0.conditions.map(\.id) })
        for n in 1...11 { expectTrue(first.contains { $0.id == SeedData.id(900 + n) }) }
        expectTrue(Set(first.map(\.category)).count >= 9)
        for tier in AchievementDifficulty.allCases { expectTrue(first.contains { $0.difficulty == tier }) }
        for definition in first { try Validation.achievement(definition) }
    }
    @Test func catalogInstallationIsAdditiveAndIdempotent() throws {
        var a = try DomainTests().fixture(); var classic = SeedData.achievements()[0]
        classic.title = "Моя сохранённая версия"; classic.enabled = false
        var custom = Achievement(title: "Мой маршрут"); custom.conditions[0].target = 1
        a.achievements = [classic, custom]
        a.records = [AchievementRecord(achievementID: custom.id, ruleVersion: 1, firstObserved: .distantPast, notified: false)]
        let record = a.records, oldClassic = classic
        let ids = AchievementCatalog.installMissing(into: &a)
        expectEqual(ids.count, 149); expectEqual(a.achievements[0], oldClassic); expectEqual(a.achievements[1], custom); expectEqual(a.records, record)
        let installed = a; expectTrue(AchievementCatalog.installMissing(into: &a).isEmpty); expectEqual(a, installed)
    }
    @Test func calendarMetricsCountDaysAndLeapDayStreakWithoutUnknownDates() throws {
        var a = try DomainTests().fixture(); let id = a.movies[0].id
        a.events = ["2020-02-28", "2020-02-28", "2020-02-29", "2020-03-01", "2020-03-05"].map { WatchEvent(movieID: id, day: try! Day($0)) }
        a.events.append(WatchEvent(movieID: id, day: nil))
        let old = NSTimeZone.default; defer { NSTimeZone.default = old }
        for offset in [-43200, 0, 50400] {
            NSTimeZone.default = TimeZone(secondsFromGMT: offset)!
            expectEqual(value(.watchDays, in: a), 4); expectEqual(value(.longestStreak, in: a), 3)
            expectEqual(value(.dayMaximum, in: a), 2); expectEqual(value(.weekendWatches, in: a), 2)
        }
        var d = Achievement(title: "Месяц"); d.conditions = [RuleCondition(metric: .longestStreak, target: 99)]; d.conditions[0].period.kind = .bestMonth
        expectEqual(RuleEngine.evaluate(d, in: a).conditions[0].value, 2)
    }
    @Test func genreThemesWorkForTMDBAndManualFacetsWithoutSetupErrors() throws {
        var a = try DomainTests().fixture(); a.movies[0].genres = [Facet(id: "tmdb:genre:28", name: "Action")]; a.movies[1].genres = [Facet(id: "manual", name: "боевик")]
        var d = Achievement(title: "Боевики"); d.conditions[0].genreTheme = .action; d.conditions[0].target = 2
        let result = RuleEngine.evaluate(d, in: a)
        expectEqual(result.conditions[0].value, 2); expectTrue(result.completed)
        d.conditions[0].genreTheme = .horror
        expectEqual(RuleEngine.evaluate(d, in: a).conditions[0].value, 0); expectFalse(RuleEngine.evaluate(d, in: a).needsSetup)
    }
    @Test func completedCollectionsAndFranchisesIgnoreEmptyAndManualTops() throws {
        var a = try DomainTests().fixture()
        var collection = FilmCollection(title: "Серия"); collection.entries = a.movies.map { CollectionEntry(movieID: $0.id) }; collection.kind = .franchise
        var ordinary = collection; ordinary.id = UUID(); ordinary.kind = .collection
        var ranking = collection; ranking.id = UUID(); ranking.isRanking = true
        a.collections = [collection, ordinary, ranking, FilmCollection(title: "Пустая")]
        expectEqual(value(.completedCollections, in: a), 2); expectEqual(value(.completedFranchises, in: a), 1)
        a.events.removeAll { $0.movieID == a.movies[2].id }
        expectEqual(value(.completedCollections, in: a), 0)
    }
    @Test func batchedExpandedRulesKeepEquivalentIndependentResults() throws {
        var a = try DomainTests().fixture(); a.achievements = SeedData.achievements()
        expectEqual(RuleEngine.evaluateAll(in: a), a.achievements.map { RuleEngine.evaluate($0, in: a) })
    }
    @Test func queuePriorityChangesKeepNoteAndCreationDate() throws {
        var a = try DomainTests().fixture(); let id = a.movies[0].id
        let original = WatchlistEntry(movieID: id, priority: .low, note: "Не удалять эту заметку")
        a.watchlist = [original]; try a.setQueue(id, included: true, priority: .high)
        expectEqual(a.watchlist.count, 1); expectEqual(a.watchlist[0].priority, .high)
        expectEqual(a.watchlist[0].note, original.note); expectEqual(a.watchlist[0].createdAt, original.createdAt)
        try a.setQueue(id, included: true, priority: .high); expectEqual(a.watchlist.count, 1)
    }
    @Test func bulkAddKeepsOrderAndEntryNotesAndRejectsUnwatchedTopAtomically() throws {
        var a = try DomainTests().fixture(); var c = FilmCollection(title: "Подборка")
        c.entries = [CollectionEntry(movieID: a.movies[1].id, note: "Своё место")]; a.collections = [c]
        try a.addMovies([a.movies[0].id, a.movies[1].id, a.movies[0].id, a.movies[2].id], to: c.id)
        expectEqual(a.collections[0].entries.map(\.movieID), [a.movies[1].id, a.movies[0].id, a.movies[2].id]); expectEqual(a.collections[0].entries[0].note, "Своё место")
        a.collections[0].isRanking = true; let unseen = Movie(title: "Ещё не смотрел"); a.movies.append(unseen); let before = a
        expectThrows(try a.addMovies([unseen.id], to: c.id)); expectEqual(a, before)
    }
    @Test func bulkQueueDoesNotChangeExistingPrioritiesOrQueueWatchedFilms() throws {
        var a = try DomainTests().fixture(); let one = Movie(title: "Планы 1"), two = Movie(title: "Планы 2"); a.movies += [one, two]
        var c = FilmCollection(title: "Вечера"); c.entries = [a.movies[0].id, one.id, two.id].map { CollectionEntry(movieID: $0) }; a.collections = [c]
        a.watchlist = [WatchlistEntry(movieID: one.id, priority: .low, note: "Сохранить")]
        try a.queueUnwatched(in: c.id, priority: .high)
        expectEqual(a.watchlist.count, 2); expectEqual(a.watchlist[0].priority, .low); expectEqual(a.watchlist[0].note, "Сохранить")
        expectEqual(a.watchlist[1].movieID, two.id); expectEqual(a.watchlist[1].priority, .high)
    }
    @Test func franchiseImportReusesMoviesAndPreservesPersonalDataAndCollectionOrder() throws {
        var a = try DomainTests().fixture(); a.movies[0].tmdbID = 41
        let originalMovie = a.movies[0]
        var collection = FilmCollection(title: "Моё название"); collection.detail = "Мой текст"; collection.entries = [CollectionEntry(movieID: a.movies[2].id, note: "Первым смотреть это")]; a.collections = [collection]
        let source = TMDBCollectionDetails(id: 10, name: "Официальная серия", parts: [TMDBCollectionPart(id: 41, title: "Другое название", releaseDate: "2001-01-01"), TMDBCollectionPart(id: 42, title: "Новая часть", releaseDate: "2000-01-01")])
        var new = Movie(title: "Новая часть"); new.tmdbID = 42
        let id = try a.importFranchise(source, selected: [41, 42], newMovies: [new], into: collection.id, queueNew: true, priority: .high)
        expectEqual(id, collection.id); expectEqual(a.movies.first { $0.id == originalMovie.id }, originalMovie)
        expectEqual(a.collections[0].title, collection.title); expectEqual(a.collections[0].detail, collection.detail)
        expectEqual(a.collections[0].entries.map(\.movieID), [a.movies[2].id, new.id, originalMovie.id]); expectEqual(a.collections[0].entries[0].note, "Первым смотреть это")
        expectEqual(a.watchlist.first?.movieID, new.id); expectEqual(a.watchlist.first?.priority, .high)
        let before = a; _ = try a.importFranchise(source, selected: [41, 42], newMovies: [])
        expectEqual(a, before)
    }
    @Test func incompleteOrConflictingFranchiseImportLeavesArchiveUntouched() throws {
        var a = try DomainTests().fixture(); let source = TMDBCollectionDetails(id: 10, name: "Серия", parts: [TMDBCollectionPart(id: 42, title: "Часть")]); let before = a
        expectThrows(try a.importFranchise(source, selected: [42], newMovies: [])); expectEqual(a, before)
        var linked = FilmCollection(title: "Уже привязана"); linked.tmdbCollectionID = 10; var other = FilmCollection(title: "Другая"); other.kind = .franchise; a.collections = [linked, other]; let linkedBefore = a
        expectThrows(try a.importFranchise(source, selected: [42], newMovies: [], into: other.id)); expectEqual(a, linkedBefore)
    }
    @Test func collectionAPIParsesBothTitleShapesAndStableReleaseOrder() throws {
        let json = Data(#"{"id":10,"name":"Series","overview":"","parts":[{"id":42,"title":"Позже","release_date":"2001-01-01"},{"id":43,"name":"Раньше","media_type":"movie","release_date":"2000-01-01"},{"id":44,"name":"TV","media_type":"tv"},{"id":42,"title":"Дубликат"},{"id":45,"title":"Без даты"}]}"#.utf8)
        let source = try JSONDecoder().decode(TMDBCollectionDetails.self, from: json)
        expectEqual(source.orderedParts.map(\.id), [43, 42, 45]); expectEqual(source.orderedParts[0].title, "Раньше")
    }
    @Test func diaryFiltersPreserveUnknownDatesAndUseOneCurrentRating() throws {
        var a = try DomainTests().fixture(); a.events[0].note = "Ночной сеанс"
        var query = DiaryQuery(); query.search = "АЛЬФА ночной"; let selected = DiaryResult.calculate(a, query: query)
        expectEqual(selected.watches, 1); expectEqual(selected.averageRating, 7.5)
        query = DiaryQuery(); query.month = "2020-01"; let january = DiaryResult.calculate(a, query: query)
        expectEqual(january.watches, 3); expectEqual(january.uniqueMovies, 2); expectEqual(january.knownMinutes, 210)
        query.undatedOnly = true; let unknown = DiaryResult.calculate(a, query: query)
        expectEqual(unknown.watches, 1); expectEqual(unknown.unknownRuntime, 1); expectNil(unknown.averageRating)
        query = DiaryQuery(); query.favoritesOnly = true; expectEqual(DiaryResult.calculate(a, query: query).watches, 2)
    }
    @Test func newMetadataRoundTripsAndOldFieldsRemainOptional() throws {
        var a = try DomainTests().fixture(); a.movies[0].tmdbCollection = TMDBCollectionReference(id: 10, name: "Серия", posterPath: "/poster.jpg")
        var c = FilmCollection(title: "Серия"); c.kind = .franchise; c.tmdbCollectionID = 10; c.entries = [CollectionEntry(movieID: a.movies[0].id)]; a.collections = [c]
        expectEqual(try JSONDecoder().decode(Archive.self, from: JSONEncoder().encode(a)), a)
        let merged = MetadataMerge.apply(Movie(title: "Обновлённое"), to: a.movies[0]); expectEqual(merged.rating, a.movies[0].rating)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("CINELIST-modern-\(UUID())"); defer { try? FileManager.default.removeItem(at: dir) }
        let repo = try SQLiteRepository(directory: dir); try repo.save(a); expectEqual(try repo.load(), a)
        expectEqual(try BackupService.decode(BackupService.encode(archive: a, directory: dir)).archive, a)
    }
    private func value(_ metric: Metric, in archive: Archive) -> Int { var d = Achievement(title: "Проверка"); d.conditions = [RuleCondition(metric: metric, target: 9999)]; return RuleEngine.evaluate(d, in: archive).conditions[0].value }
}
