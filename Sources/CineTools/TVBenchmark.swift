import Foundation
import CineCore

enum TVBenchmark {
    static func run(directory: URL) throws {
        guard directory.standardizedFileURL.path.contains("/.build/"), !FileManager.default.fileExists(atPath: directory.appendingPathComponent("Series.sqlite").path) else { throw CineError.invalid("Для замера укажите новый отдельный каталог внутри .build") }
        let start = Date(); var archive = TVArchive()
        for i in 0..<200 {
            var show = TVSeries(title: "Тестовый сериал \(i)"); show.typicalRuntime = 45; show.rating = 2 + i % 19
            show.seasons = [TVSeason(number: 1, count: 20), TVSeason(number: 2, count: 20)]
            show.genres = [Facet(id: "genre:\(i % 8)", name: "Жанр \(i % 8)")]
            archive.series.append(show); try archive.markSeason(show.id, number: 1, day: nil)
        }
        let generated = Date(); let repository = try TVRepository(directory: directory); try repository.save(archive)
        let saved = Date(), loaded = try repository.load(), read = Date()
        let snapshot = TVSnapshot.calculate(loaded); var complete = loaded
        _ = TVSnapshot.reconcile(&complete, snapshot: snapshot, notified: true); try repository.save(complete)
        let calculated = Date(); var changed = complete
        try changed.markEpisode(changed.series[0].id, key: .init(season: 2, number: 1), day: nil); changed.revision += 1
        let incrementalStart = Date(); try repository.save(changed); let incremental = Date().timeIntervalSince(incrementalStart)
        let report: [String: Any] = ["series": archive.series.count, "episodes": archive.series.reduce(0) { $0 + $1.episodes.count }, "viewings": archive.watches.count, "awards": TVAward.catalog.count, "generation_ms": generated.timeIntervalSince(start) * 1000, "initial_save_ms": saved.timeIntervalSince(generated) * 1000, "load_ms": read.timeIntervalSince(saved) * 1000, "snapshot_and_awards_ms": calculated.timeIntervalSince(read) * 1000, "incremental_viewing_save_ms": incremental * 1000, "incremental_changed_rows": repository.lastSaveChangedRows, "verified_viewed_series": snapshot.statistics[.series]]
        print(String(decoding: try JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys]), as: UTF8.self))
    }
}
