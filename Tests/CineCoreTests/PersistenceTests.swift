import Foundation
import Testing
@testable import CineCore

final class PersistenceTests {
    private var directories: [URL] = []
    deinit { for directory in directories { try? FileManager.default.removeItem(at: directory) }; directories = [] }
    private func repository() throws -> SQLiteRepository {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("CINELIST-tests-\(UUID())")
        directories.append(dir); return try SQLiteRepository(directory: dir)
    }
    @Test func testSQLiteRoundTripAndManualOrderAfterReopen() throws {
        let repository = try repository(); var a = try DomainTests().fixture(); var c = FilmCollection(title: "Ручной топ", isRanking: true); c.entries = a.movies.reversed().map { CollectionEntry(movieID: $0.id, note: "Позиция") }; a.collections = [c]
        var d = Achievement(title: "Моё правило"); d.conditions[0].filter.minYear = 1970; a.achievements = [d]; _ = RuleEngine.reconcile(&a); a.revision = 42
        try repository.save(a); try repository.checkpoint()
        let reopened = try SQLiteRepository(directory: repository.directory); let b = try reopened.load()
        expectEqual(a, b); expectEqual(b.collections[0].entries.map(\.movieID), c.entries.map(\.movieID)); expectEqual(b.revision, 42)
    }
    @Test func testFailedValidationDoesNotReplaceDatabase() throws {
        let repository = try repository(); let a = try DomainTests().fixture(); try repository.save(a)
        var damaged = a; damaged.events[0].movieID = UUID(); expectThrows(try repository.save(damaged)); expectEqual(try repository.load(), a)
        damaged = a; damaged.movies[0].rating = 0; expectThrows(try repository.save(damaged)); expectEqual(try repository.load(), a)
    }
    @Test func testBackupRoundTripPreservesAllDataAndImageBytes() throws {
        let source = try repository(), destination = try repository(); var a = try DomainTests().fixture()
        let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
        expectTrue(BackupService.isImage(png))
        a.movies[0].poster = "images/user.png"; try png.write(to: source.directory.appendingPathComponent("images/user.png"))
        var c = FilmCollection(title: "Моя коллекция"); c.entries = a.movies.reversed().map { CollectionEntry(movieID: $0.id) }; c.cover = "images/user.png"; a.collections = [c]
        var d = Achievement(title: "Правило"); d.conditions[0].target = 1; a.achievements = [d]; _ = RuleEngine.reconcile(&a)
        try source.save(a); let data = try BackupService.encode(archive: a, directory: source.directory)
        expectFalse(String(decoding: data, as: UTF8.self).contains("Bearer"))
        let envelope = try BackupService.decode(data); try BackupService.restore(envelope, into: destination); var restored = try destination.load()
        expectEqual(try Data(contentsOf: destination.directory.appendingPathComponent(restored.movies[0].poster!)), png)
        expectEqual(restored.movies.map(\.id), a.movies.map(\.id)); expectEqual(restored.collections[0].entries, a.collections[0].entries); expectEqual(restored.events, a.events); expectEqual(restored.achievements, a.achievements); expectEqual(restored.records, a.records)
        restored.movies[0].poster = a.movies[0].poster; restored.collections[0].cover = a.collections[0].cover; restored.revision = a.revision; expectEqual(restored, a)
        let recovery = try FileManager.default.contentsOfDirectory(at: destination.directory.appendingPathComponent("Recovery"), includingPropertiesForKeys: nil); expectEqual(recovery.count, 1)
    }
    @Test func testCorruptUnsupportedAndTraversalBackupLeaveLibraryUntouched() throws {
        let repo = try repository(); let a = try DomainTests().fixture(); try repo.save(a)
        expectThrows(try BackupService.decode(Data("damaged".utf8)))
        var envelope = BackupEnvelope(archive: a, images: [:]); envelope.version = 99
        expectThrows(try BackupService.decode(JSONEncoder().encode(envelope)))
        envelope.version = 1; envelope.images = ["images/../../escape.png": Data([0x89])]
        expectThrows(try BackupService.restore(envelope, into: repo)); expectEqual(try repo.load(), a)
        envelope.images = ["images/fake.png": Data([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])]
        expectThrows(try BackupService.restore(envelope, into: repo)); expectEqual(try repo.load(), a)
    }
    @Test func testMissingImageRejected() throws {
        var a = try DomainTests().fixture(); a.movies[0].poster = "images/absent.png"
        expectThrows(try BackupService.decode(JSONEncoder().encode(BackupEnvelope(archive: a, images: [:]))))
    }
    @Test func testSeedIsValidAndReadyForTesting() throws {
        let a = SeedData.demo(); try Validation.archive(a); expectEqual(a.movies.count, 32); expectEqual(a.achievements.filter(\.builtIn).count, 150); expectTrue(a.events.count > 25); expectFalse(a.watchlist.isEmpty); expectTrue(a.collections.contains(where: \.isRanking))
    }
}
