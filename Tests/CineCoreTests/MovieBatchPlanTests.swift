import Foundation
import Testing
@testable import CineCore

struct MovieBatchPlanTests {
    @Test func addsExistingTagWithoutDuplicatingOrReplacingTags() throws {
        var archive = try DomainTests().fixture()
        archive.movies[0].tags[0].color = "teal"
        archive.movies[1].tags = [Facet.local("Фестиваль", kind: "tag")]
        let before = archive
        let selected = Set(archive.movies.prefix(2).map(\.id))
        let input = Facet.local("  ЛЮБИМОЕ  ", kind: "tag")

        let plan = try MovieBatchPlan(action: .addTag(input), movieIDs: selected, in: archive)
        #expect(plan.rows.map(\.effect) == [.alreadyApplied, .change])
        #expect(plan.changeCount == 1)
        try plan.apply(to: &archive)

        var expected = before
        expected.movies[1].tags.append(before.movies[0].tags[0])
        expected.movies[1].updatedAt = archive.movies[1].updatedAt
        #expect(archive == expected)
    }

    @Test func addsNormalizedNewTagAndRejectsMultipleTags() throws {
        var archive = try DomainTests().fixture()
        let selected: Set<UUID> = [archive.movies[1].id, archive.movies[2].id]
        let plan = try MovieBatchPlan(action: .addTag(Facet.local("  Для   вечера ", kind: "tag")), movieIDs: selected, in: archive)
        #expect(plan.changeCount == 2)
        try plan.apply(to: &archive)
        #expect(archive.movies[1].tags == [Facet.local("Для вечера", kind: "tag")])
        #expect(archive.movies[2].tags == archive.movies[1].tags)
        let invalid = MovieBatchPlan.Action.addTag(Facet.local("Один, два", kind: "tag"))
        expectThrows(try MovieBatchPlan(action: invalid, movieIDs: selected, in: archive))
    }

    @Test func changesOnlyQueuedMoviesAndKeepsEntryMetadata() throws {
        var archive = try DomainTests().fixture()
        let ids = archive.movies.map(\.id)
        archive.watchlist = [
            WatchlistEntry(movieID: ids[0], priority: .low, note: "Мой план"),
            WatchlistEntry(movieID: ids[2], priority: .high)
        ]
        var expected = archive
        expected.watchlist[0].priority = .high

        let plan = try MovieBatchPlan(action: .setPriority(.high), movieIDs: Set(ids), in: archive)
        #expect(plan.rows.map(\.effect) == [.changePriority(from: .low), .notQueued, .alreadyApplied])
        try plan.apply(to: &archive)
        #expect(archive == expected)
    }

    @Test func appendsOnlyNewMembersInPreviewOrderAndLeavesEntryNotesIntact() throws {
        var archive = try DomainTests().fixture()
        let ids = archive.movies.map(\.id)
        var franchise = FilmCollection(title: "Франшиза")
        franchise.kind = .franchise
        franchise.entries = [CollectionEntry(movieID: ids[1], note: "Начать с этого")]
        let ranking = FilmCollection(title: "Рейтинг", isRanking: true)
        archive.collections = [franchise, ranking]

        let plan = try MovieBatchPlan(action: .addToCollection(franchise.id), movieIDs: Set(ids), in: archive)
        #expect(plan.rows.map(\.effect) == [.change, .alreadyApplied, .change])
        try plan.apply(to: &archive)
        #expect(archive.collections[0].entries == franchise.entries + [CollectionEntry(movieID: ids[0]), CollectionEntry(movieID: ids[2])])
        #expect(archive.collections[1] == ranking)
        expectThrows(try MovieBatchPlan(action: .addToCollection(ranking.id), movieIDs: Set(ids), in: archive))
    }

    @Test func rejectsAnOutdatedPreviewWithoutWritingAnyOfItsChanges() throws {
        var archive = try DomainTests().fixture()
        let ids = archive.movies.prefix(2).map(\.id)
        archive.watchlist = ids.map { WatchlistEntry(movieID: $0, priority: .low) }
        let plan = try MovieBatchPlan(action: .setPriority(.high), movieIDs: Set(ids), in: archive)
        #expect(plan.changeCount == 2)

        archive.watchlist[1].priority = .normal
        let before = archive
        expectThrows(try plan.apply(to: &archive))
        #expect(archive == before)
    }
}
