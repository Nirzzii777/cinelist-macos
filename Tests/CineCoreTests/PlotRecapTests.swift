import Foundation
import Testing
@testable import CineCore

final class PlotRecapTests {
    private func fixture() throws -> Archive {
        var a = try DomainTests().fixture()
        for i in a.movies.indices { a.movies[i].tmdbID = 1000 + i; a.movies[i].year = 2000 + i }
        return a
    }
    private func recap(_ movie: Movie, text: String = "Герой нашёл друга, раскрыл обман и вернулся домой.") -> MoviePlotRecap {
        MoviePlotRecap(movieID: movie.id, tmdbID: movie.tmdbID, text: text, sources: [PlotRecapSource(title: "Источник", url: "https://example.com/plot")], now: Date(timeIntervalSince1970: 1234))
    }
    private func package(_ movies: [Movie]) -> PlotRecapImportPackage {
        PlotRecapImportPackage(format: "CINELIST-PLOT-RECAPS", version: 1, entries: movies.map { movie in
            PlotRecapImportEntry(movieID: movie.id, tmdbID: movie.tmdbID!, year: movie.year, title: movie.title, text: "Герой раскрыл обман и вернулся домой.", sources: [], completeness: .full)
        })
    }
    @Test func importAddsOnlyWatchedAndPreservesEveryExistingField() throws {
        var a = try fixture(); let original = a
        let count = try package(a.movies).apply(to: &a)
        #expect(count == original.watchedIDs.count)
        #expect(Set((a.plotRecaps ?? []).map(\.movieID)) == original.watchedIDs)
        var withoutRecaps = a; withoutRecaps.plotRecaps = nil
        #expect(withoutRecaps == original)
        let once = a
        #expect(try package(a.movies).apply(to: &a) == 0); #expect(a == once)
    }
    @Test func importFailureIsAtomicAndCannotAttachToAnotherFilm() throws {
        var a = try fixture(); let original = a
        var p = package(a.movies)
        p.entries[1].year = 1999
        #expect(throws: Error.self) { try p.apply(to: &a) }; #expect(a == original)
        p = package(a.movies); p.entries[1].tmdbID = 5
        #expect(throws: Error.self) { try p.apply(to: &a) }; #expect(a == original)
        p = package(a.movies); p.entries.append(p.entries[0])
        #expect(throws: Error.self) { try p.apply(to: &a) }; #expect(a == original)
        p = package(a.movies); p.entries[1].text = "  "
        #expect(throws: Error.self) { try p.apply(to: &a) }; #expect(a == original)
    }
    @Test func editUsesConflictCheckAndImportsNeverReplaceIt() throws {
        var a = try fixture(); let movie = a.movies[0], first = recap(a.movies[0])
        try a.savePlotRecap(first, replacing: nil)
        var edit = first; edit.text = "Мой уточнённый пересказ."; edit.isUserEdited = true
        try a.savePlotRecap(edit, replacing: first); let saved = a
        #expect(throws: Error.self) { try a.savePlotRecap(first, replacing: first) }; #expect(a == saved)
        _ = try package(a.movies).apply(to: &a)
        #expect(a.plotRecaps?.first(where: { $0.movieID == movie.id }) == edit)
        var wrong = edit; wrong.tmdbID = 99
        #expect(throws: Error.self) { try a.savePlotRecap(wrong, replacing: edit) }
    }
    @Test func refreshReplacesMatchingPreparedRecapsAndFillsMissingOnes() throws {
        var a = try fixture()
        let old = recap(a.movies[0])
        try a.savePlotRecap(old, replacing: nil)
        var update = package(a.movies)
        update.version = 2
        update.entries[0].previousRecap = old
        let count = try update.apply(to: &a)
        #expect(count == a.watchedIDs.count)
        #expect(Set((a.plotRecaps ?? []).map(\.movieID)) == a.watchedIDs)
        #expect(a.plotRecaps?.first?.preparedAt == old.preparedAt)
        #expect(a.plotRecaps?.first?.text == update.entries[0].text)
        let saved = a
        #expect(try update.apply(to: &a) == 0)
        #expect(a == saved)
    }
    @Test func refreshDoesNotOverwritePersonalOrConcurrentEdits() throws {
        var a = try fixture()
        let old = recap(a.movies[1])
        try a.savePlotRecap(old, replacing: nil)
        var update = package(a.movies)
        update.version = 2
        update.entries[1].previousRecap = old
        var edit = old
        edit.text = "Правка после создания пакета."
        try a.savePlotRecap(edit, replacing: old)
        let concurrent = a
        #expect(throws: Error.self) { try update.apply(to: &a) }
        #expect(a == concurrent)
        var personal = edit
        personal.isUserEdited = true
        try a.savePlotRecap(personal, replacing: edit)
        update.entries[1].previousRecap = personal
        let edited = a
        #expect(throws: Error.self) { try update.apply(to: &a) }
        #expect(a == edited)
    }
    @Test func unwatchHidesSpoilersWithoutLosingTextAndRewatchRestoresIt() throws {
        var a = try fixture(); let movie = a.movies[0], r = recap(a.movies[0])
        try a.savePlotRecap(r, replacing: nil)
        a.events.removeAll { $0.movieID == movie.id }
        try Validation.archive(a)
        #expect(a.plotRecaps == [r]); #expect(LibrarySnapshot.calculate(a).plotRecapByMovie[movie.id] == nil)
        var edited = r; edited.text = "Новый текст"
        #expect(throws: Error.self) { try a.savePlotRecap(edited, replacing: r) }
        a.events.append(WatchEvent(movieID: movie.id, day: nil))
        #expect(LibrarySnapshot.calculate(a).plotRecapByMovie[movie.id] == r)
        a.movies[0].tmdbID = 54321
        #expect(LibrarySnapshot.calculate(a).plotRecapByMovie[movie.id] == nil)
    }
    @Test func sqliteBackupAndFilmEditsKeepRecapsWithoutRewritingFilmRows() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("CINELIST-recaps-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        var a = try fixture(); let repo = try SQLiteRepository(directory: directory); try repo.save(a)
        let before = LibrarySnapshot.calculate(a), r = recap(a.movies[0])
        try a.savePlotRecap(r, replacing: nil); a.revision += 1; try repo.save(a)
        #expect(repo.lastSaveChangedRows == 2); #expect(try repo.load() == a)
        let after = LibrarySnapshot.calculate(a, previous: before)
        #expect(after.analyticsRevision == before.analyticsRevision); #expect(after.queryRevision == before.queryRevision)
        #expect(after.plotRecapByMovie[r.movieID] == r)
        let backup = try BackupService.encode(archive: a, directory: directory)
        #expect(try BackupService.decode(backup).archive == a)
        var edit = GeneralRatingEdit(a.movies[0]); edit.rating = 17; try a.saveGeneralRating(edit)
        #expect(a.plotRecaps == [r]); a.revision += 1; try repo.save(a)
        a.removeMovie(r.movieID); a.revision += 1; try repo.save(a)
        #expect(try repo.load() == a); #expect(a.plotRecaps == nil)
        #expect(a.movies.count == before.archive.movies.count - 1)
    }
    @Test func oldBackupsDecodeWithoutRecapsAndInvalidLinksAreRejected() throws {
        let a = try fixture(), data = try JSONEncoder().encode(a)
        #expect(!String(decoding: data, as: UTF8.self).contains("plotRecaps"))
        #expect(try JSONDecoder().decode(Archive.self, from: data).plotRecaps == nil)
        var r = recap(a.movies[0]); r.sources[0].url = "file:///etc/passwd"
        #expect(throws: Error.self) { try PlotRecapValidation.recap(r) }
        r = recap(a.movies[0]); r.text = String(repeating: "а", count: 4001)
        #expect(throws: Error.self) { try PlotRecapValidation.recap(r) }
        var invalid = a; invalid.plotRecaps = [recap(a.movies[0]), recap(a.movies[0])]
        #expect(throws: Error.self) { try Validation.archive(invalid) }
    }
}
