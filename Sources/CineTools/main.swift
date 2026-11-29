import Foundation
import CineCore

do {
    let args = CommandLine.arguments
    if args.count == 4 && args[1] == "import-recaps" {
        let directory = URL(fileURLWithPath: args[2], isDirectory: true)
        guard FileManager.default.fileExists(atPath: directory.appendingPathComponent("Library.sqlite").path) else { throw CineError.invalid("Для добавления сюжетов выберите существующую библиотеку фильмов.") }
        let repository = try SQLiteRepository(directory: directory)
        var archive = try repository.load()
        let package = try JSONDecoder().decode(PlotRecapImportPackage.self, from: Data(contentsOf: URL(fileURLWithPath: args[3])))
        let recapCount = archive.plotRecaps?.count ?? 0
        let changed = try package.apply(to: &archive)
        if changed > 0 { archive.revision += 1; try repository.save(archive) }
        let total = archive.plotRecaps?.count ?? 0
        let added = total - recapCount
        print("Добавлено сюжетов: \(added). Обновлено: \(changed - added). Всего: \(total). Просмотренных фильмов: \(archive.watchedIDs.count).")
    } else if args.count > 2 && ["rating-report", "migrate-single-rating", "modernize"].contains(args[1]) {
        let repository = try SQLiteRepository(directory: URL(fileURLWithPath: args[2], isDirectory: true))
        let archive = try repository.load(), start = Date()
        let state = LibrarySnapshot.calculate(archive)
        let report: [String: Any] = [
            "schema": archive.schemaVersion, "movies": archive.movies.count, "watches": archive.events.count,
            "rated_movies": archive.movies.filter { $0.rating != nil }.count,
            "watched_rated_movies": archive.movies.filter { state.watched.contains($0.id) && $0.rating != nil }.count,
            "removed_scorecards": repository.removedScorecardCount,
            "installed_achievements": repository.installedAchievementCount,
            "initial_awards": repository.initialAwardCount,
            "built_in_achievements": archive.achievements.filter(\.builtIn).count,
            "franchises": archive.collections.filter(\.isFranchise).count,
            "removed_reviews": repository.removedReviewCount,
            "migration_backup": repository.migrationBackupURL?.path ?? "",
            "collections": archive.collections.count, "queue": state.progress.queueCount,
            "snapshot_ms": Date().timeIntervalSince(start) * 1000
        ]
        let json = try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        print(String(decoding: json, as: UTF8.self))
    } else if args.count > 2 && args[1] == "benchmark-optimization" {
        try OptimizationBenchmark.run(directory: URL(fileURLWithPath: args[2], isDirectory: true))
    } else if args.count > 2 && args[1] == "series-benchmark" {
        try TVBenchmark.run(directory: URL(fileURLWithPath: args[2], isDirectory: true))
    } else if args.count > 2 && args[1] == "seed" {
        let dir = URL(fileURLWithPath: args[2], isDirectory: true)
        let repository = try SQLiteRepository(directory: dir)
        let data = SeedData.demo()
        try repository.save(data); try repository.checkpoint()
        print("Seed: \(data.movies.count) movies, \(data.events.count) watches, \(data.achievements.count) achievements → \(repository.databaseURL.path)")
    } else if args.count > 2 && args[1] == "art" {
        try PosterArt.generate(into: URL(fileURLWithPath: args[2], isDirectory: true))
        print("Generated original offline poster illustrations and app icon")
    } else if args.count > 2 && args[1] == "benchmark" {
        let dir = URL(fileURLWithPath: args[2], isDirectory: true)
        let repository = try SQLiteRepository(directory: dir)
        var a = SeedData.personal()
        let start = Date()
        for i in 0..<5000 {
            var movie = Movie(title: "Фильм \(i)"); movie.runtime = i % 11 == 0 ? nil : 90 + i % 90; movie.year = 1950 + i % 76; movie.rating = 2 + i % 19
            movie.directors = [Facet(id: "director:\(i % 200)", name: "Режиссёр \(i % 200)")]
            a.movies.append(movie)
            for j in 0..<4 { a.events.append(WatchEvent(movieID: movie.id, day: j == 0 ? nil : Day(date: Date().addingTimeInterval(-Double(i * 10000 + j * 86400))))) }
        }
        let built = Date()
        try repository.save(a)
        let saved = Date(); let loaded = try repository.load(); let read = Date()
        let stats = Statistics.calculate(loaded)
        let results = loaded.achievements.map { RuleEngine.evaluate($0, in: loaded) }
        let ranked = LibraryQuery.ranking(loaded)
        let calculated = Date()
        print("5000 movies / 20000 events. Fixture \(built.timeIntervalSince(start))s; save \(saved.timeIntervalSince(built))s; load \(read.timeIntervalSince(saved))s; statistics + 11 achievements + ranking \(calculated.timeIntervalSince(read))s")
        print("Verified: \(stats.uniqueMovies) unique, \(stats.watches) watches, \(stats.rewatches) repeats, \(ranked.count) ranked, \(results.count) rules")
    } else { print("CineTools seed <directory> | benchmark <isolated-directory> | rating-report <isolated-copy-directory> | migrate-single-rating <library-directory> | modernize <library-directory> | import-recaps <library-directory> <package.json>") }
} catch { fputs("\(error.localizedDescription)\n", stderr); exit(1) }
