import Foundation
import CineCore

enum OptimizationBenchmark {
    static func run(directory: URL) throws {
        guard !directory.path.contains("/Application Support/") else { throw CineError.invalid("Используйте отдельную тестовую папку") }
        let repository = try SQLiteRepository(directory: directory)
        var archive = SeedData.personal()
        for i in 0..<5000 {
            var movie = Movie(title: "Фильм \(i)")
            movie.id = SeedData.id(10000 + i); movie.year = 1950 + i % 76
            movie.runtime = i % 11 == 0 ? nil : 90 + i % 90; movie.rating = 2 + i % 19
            movie.createdAt = Date(timeIntervalSince1970: 1500000000 + Double(i))
            movie.directors = [Facet(id: "d:\(i % 200)", name: "Режиссёр \(i % 200)")]
            movie.genres = [Facet(id: "g:\(i % 10)", name: "Жанр \(i % 10)")]
            movie.countries = [Facet(id: "c:\(i % 30)", name: "Страна \(i % 30)")]
            archive.movies.append(movie)
            for j in 0..<4 {
                var event = WatchEvent(movieID: movie.id, day: j == 0 ? nil : Day(date: Date(timeIntervalSince1970: 1600000000 + Double(i * 1000 + j * 86400))))
                event.id = SeedData.id(30000 + i * 4 + j); archive.events.append(event)
            }
        }
        func measure(_ name: String, _ operation: () throws -> Void) rethrows {
            let start = ProcessInfo.processInfo.systemUptime
            try operation()
            print(String(format: "%@: %.6f s", name, ProcessInfo.processInfo.systemUptime - start))
        }
        try measure("initial_save") { try repository.save(archive) }
        try measure("load") { archive = try repository.load() }
        try measure("10_single_movie_edits") {
            for _ in 0..<10 { archive.movies[0].favorite.toggle(); archive.revision += 1; try repository.save(archive) }
        }
        try measure("10_settings_edits") {
            for _ in 0..<10 { archive.settings.theme = archive.settings.theme == "dark" ? "light" : "dark"; archive.revision += 1; try repository.save(archive) }
        }
        try measure("10_unchanged_saves") { for _ in 0..<10 { try repository.save(archive) } }
        measure("11_achievement_evaluations") { _ = archive.achievements.map { RuleEngine.evaluate($0, in: archive) } }
        measure("11_achievements_shared_index") { _ = RuleEngine.evaluateAll(in: archive) }
        measure("statistics") { _ = Statistics.calculate(archive) }
        measure("10_library_sorts") { for _ in 0..<10 { _ = LibraryQuery.movies(in: archive, sort: .title) } }
        let snapshot = LibrarySnapshot.calculate(archive)
        measure("10_settings_snapshots") {
            var previous = snapshot
            for _ in 0..<10 { archive.settings.theme = archive.settings.theme == "dark" ? "light" : "dark"; archive.revision += 1; previous = LibrarySnapshot.calculate(archive, previous: previous) }
        }
        try repository.save(archive)
        let loaded = try repository.load()
        guard loaded == archive else { throw CineError.invalid("Проверка сохранности снимка не пройдена") }
        print("round_trip: exact; movies=\(loaded.movies.count), watches=\(loaded.events.count)")
    }
}
