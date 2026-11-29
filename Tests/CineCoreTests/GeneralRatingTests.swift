import Foundation
import Testing
@testable import CineCore

final class GeneralRatingTests {
    @Test func generalRatingEditChangesOnlyOneMovieScore() throws {
        var a = try DomainTests().fixture(); let original = a, now = Date(timeIntervalSince1970: 12345)
        var edit = GeneralRatingEdit(a.movies[0]); edit.rating = 17
        try a.saveGeneralRating(edit, now: now)
        var expected = original; expected.movies[0].rating = 17; expected.movies[0].updatedAt = now
        expectEqual(a, expected)
        expectEqual(Statistics.calculate(a).averageRating!, 9.25, accuracy: 0.00001)
    }
    @Test func noChangePreservesEverythingAndClearingIsExplicit() throws {
        var a = try DomainTests().fixture(); let original = a
        try a.saveGeneralRating(GeneralRatingEdit(a.movies[0])); expectEqual(a, original)
        var clear = GeneralRatingEdit(a.movies[0]); clear.rating = nil
        try a.saveGeneralRating(clear); expectNil(a.movies[0].rating); expectEqual(a.events, original.events)
    }
    @Test func invalidAndConflictingEditsCannotOverwriteRatings() throws {
        var a = try DomainTests().fixture()
        for value in [0, 1, 21, Int.max] { var edit = GeneralRatingEdit(a.movies[0]); edit.rating = value; let before = a; expectThrows(try a.saveGeneralRating(edit)); expectEqual(a, before) }
        var edit = GeneralRatingEdit(a.movies[0]); edit.rating = 17
        a.movies[0].rating = 20; let newer = a
        expectThrows(try a.saveGeneralRating(edit)); expectEqual(a, newer)
        a.removeMovie(edit.movieID); expectThrows(try a.saveGeneralRating(edit))
    }
    @Test func addingViewingKeepsGeneralRatingAndDoesNotCreateAnotherScore() throws {
        var a = try DomainTests().fixture(); let score = a.movies[0].rating
        let event = WatchEvent(movieID: a.movies[0].id, day: nil)
        try a.saveViewing(event, removeFromQueue: false)
        expectEqual(a.movies[0].rating, score); expectNil(a.events.last?.rating)
        var edit = GeneralRatingEdit(a.movies[0]); edit.rating = 18
        let next = WatchEvent(movieID: a.movies[0].id, day: .today)
        try a.saveViewing(next, filmRating: edit, removeFromQueue: false)
        expectEqual(a.movies[0].rating, 18); expectNil(a.events.last?.rating)
    }
    @Test func editingViewingPreservesHistoricalFieldsWhileChangingOnlyGeneralScore() throws {
        var a = try DomainTests().fixture(); let otherEvents = Array(a.events.dropFirst())
        var event = a.events[0]; let historicalScore = event.rating; event.note = "Сохранённая заметка"
        var edit = GeneralRatingEdit(a.movies[0]); edit.rating = 19
        try a.saveViewing(event, filmRating: edit, removeFromQueue: false)
        expectEqual(a.movies[0].rating, 19); expectEqual(a.events[0].rating, historicalScore)
        expectEqual(a.events[0].note, event.note); expectEqual(Array(a.events.dropFirst()), otherEvents)
    }
    @Test func failedViewingDoesNotPartiallyChangeTheGeneralRating() throws {
        var a = try DomainTests().fixture(); let before = a
        var edit = GeneralRatingEdit(a.movies[0]); edit.rating = 17
        let future = WatchEvent(movieID: a.movies[0].id, day: try Day("9999-01-01"))
        expectThrows(try a.saveViewing(future, filmRating: edit, removeFromQueue: true)); expectEqual(a, before)
        let other = WatchEvent(movieID: a.movies[1].id, day: nil)
        expectThrows(try a.saveViewing(other, filmRating: edit, removeFromQueue: true)); expectEqual(a, before)
    }
    @Test func oldBackupCriteriaNeverReplaceItsSavedGeneralRating() throws {
        var a = try DomainTests().fixture(); a.events[0].note = "Сохранить заметку"
        var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(BackupEnvelope(archive: a, images: [:]))) as! [String: Any]
        var archive = object["archive"] as! [String: Any]; archive["schemaVersion"] = 2
        var movies = archive["movies"] as! [[String: Any]]
        movies[0]["scorecard"] = ["scores": ["story": 20, "music": 20, "acting": 20], "usesForOverall": true]
        archive["movies"] = movies; object["archive"] = archive
        let decoded = try BackupService.decode(JSONSerialization.data(withJSONObject: object))
        expectEqual(decoded.archive, a)
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(decoded.archive.movies[0])) as! [String: Any]
        expectNil(encoded["scorecard"]); expectEqual(decoded.archive.movies[0].rating, 15)
    }
    @Test func exactHalfPointGeneralRatingsSurviveSQLiteAndBackup() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("CINELIST-general-rating-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        var a = try DomainTests().fixture(); let repo = try SQLiteRepository(directory: dir); try repo.save(a)
        var edit = GeneralRatingEdit(a.movies[0]); edit.rating = 17; try a.saveGeneralRating(edit); a.revision += 1; try repo.save(a)
        expectEqual(repo.lastSaveChangedRows, 2); expectEqual(try repo.load(), a)
        let copy = try BackupService.decode(BackupService.encode(archive: a, directory: dir))
        expectEqual(copy.archive, a)
    }
}
