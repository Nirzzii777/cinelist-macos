import AppKit
import Darwin
import CineCore

/// Opt-in developer measurement, permitted only with an isolated library.
@MainActor enum IdleProfile {
    static func runIfRequested(_ store: AppStore, tv: TVStore? = nil) async {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--profile-idle"), args.indices.contains(i + 1), args.contains("--data-root") else { return }
        do {
            try await Task.sleep(for: .seconds(5))
            let start = cpuSeconds(), clock = ProcessInfo.processInfo.systemUptime
            try await Task.sleep(for: .seconds(10))
            let elapsed = ProcessInfo.processInfo.systemUptime - clock, cpu = cpuSeconds() - start
            var usage = rusage(); getrusage(RUSAGE_SELF, &usage)
            let cache = await PosterCache.shared.diagnostics()
            var record: [String: Any] = [
                "version": Resources.version, "page": store.page.rawValue, "movies": store.archive.movies.count, "watches": store.archive.events.count,
                "sample_seconds": elapsed, "cpu_seconds": cpu, "average_cpu_percent_one_core": cpu / elapsed * 100,
                "peak_resident_mb": Double(usage.ru_maxrss) / 1048576,
                "decoded_posters": cache.decodes, "poster_cache_hits": cache.hits,
                "poster_cache_mb": Double(cache.cachedBytes) / 1048576,
                "offline": args.contains("--offline")
            ]
            if store.mediaMode == .series, let tv {
                record["media"] = "series"; record["page"] = tv.page.rawValue
                record["series"] = tv.archive.series.count; record["episode_watches"] = tv.archive.watches.count
                record.removeValue(forKey: "movies"); record.removeValue(forKey: "watches")
            } else { record["media"] = "movies" }
            let url = URL(fileURLWithPath: args[i + 1])
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONSerialization.data(withJSONObject: record, options: [.prettyPrinted, .sortedKeys]).write(to: url, options: .atomic)
            print("Idle profile: \(String(format: "%.3f", cpu / elapsed * 100))% CPU over \(String(format: "%.1f", elapsed)) s")
            if args.contains("--quit-after-profile") { exit(EXIT_SUCCESS) }
        } catch { store.error = error.localizedDescription }
    }
    private static func cpuSeconds() -> Double {
        var usage = rusage(); getrusage(RUSAGE_SELF, &usage)
        return Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec) + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1000000
    }
}
