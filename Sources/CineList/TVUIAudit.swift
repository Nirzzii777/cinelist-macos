import SwiftUI
import CineCore

@MainActor enum TVUIAudit {
    static func run(_ store: AppStore, tv: TVStore) async {
        let args = CommandLine.arguments
        guard args.contains("--data-root"), let i = args.firstIndex(of: "--ui-audit"), args.indices.contains(i + 1) else { return }
        let output = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            store.selectMedia(.series)
            for _ in 0..<100 { if tv.repository != nil && !tv.loading { break }; try await Task.sleep(for: .milliseconds(200)) }
            guard tv.repository != nil, tv.archive.series.count >= 4 else { throw CineError.invalid("Для проверки сериалов нужна отдельная демобиблиотека") }
            try await Task.sleep(for: .seconds(1))
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil }) else { throw CineError.invalid("Окно не найдено") }
            let frozenMovies = store.archive
            let first = tv.archive.series[0].id, second = tv.archive.series[1].id
            _ = await tv.commit("", { a in
                if let i = a.series.firstIndex(where: { $0.id == first }) { a.series[i].tmdbRating = 8.237 }
                try a.markEpisode(second, key: .init(season: 2, number: 3), day: nil)
                try a.markEpisode(first, key: .init(season: 1, number: 1), repeatWatch: true)
            })
            tv.celebration = []
            var report: [String] = []
            func record(_ name: String, modal: Bool = false) throws {
                let target = modal ? window.attachedSheet : window
                guard let view = target?.contentView, let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw CineError.invalid("Нет окна \(name)") }
                view.cacheDisplay(in: view.bounds, to: image)
                guard let png = image.representation(using: .png, properties: [:]) else { throw CineError.invalid("Нет изображения \(name)") }
                try png.write(to: output.appendingPathComponent(name + ".png")); report.append(name)
            }
            let quick = args.contains("--ui-audit-quick")
            for theme in quick ? ["dark"] : ["dark", "light"] {
                _ = await tv.commit("", { $0.settings.theme = theme })
                for size in quick ? [CGSize(width: 960, height: 640)] : [CGSize(width: 960, height: 640), CGSize(width: 1280, height: 800)] {
                    window.setContentSize(size)
                    for page in TVPage.allCases {
                        tv.selected = nil; tv.page = page; tv.search = ""; tv.status = nil
                        try await Task.sleep(for: .milliseconds(550)); try record("\(theme)-\(Int(size.width))x\(Int(size.height))-\(page.rawValue)")
                    }
                    tv.show(second); try await Task.sleep(for: .milliseconds(650)); try record("\(theme)-\(Int(size.width))x\(Int(size.height))-detail")
                    scroll(window, fraction: 0.6); try await Task.sleep(for: .milliseconds(350)); try record("\(theme)-\(Int(size.width))x\(Int(size.height))-episodes")
                    tv.selected = nil; tv.page = .library
                    _ = await tv.commit("", { $0.settings.libraryTable = true })
                    try await Task.sleep(for: .milliseconds(550)); try record("\(theme)-\(Int(size.width))x\(Int(size.height))-table")
                    _ = await tv.commit("", { $0.settings.libraryTable = false })
                }
            }
            window.setContentSize(CGSize(width: 1280, height: 800)); _ = await tv.commit("", { $0.settings.theme = "dark" }); tv.selected = nil
            let routes: [(String, TVSheet)] = [
                ("new-series", .editor(TVSeries())), ("edit-series", .editor(tv.data.byID[first]!)),
                ("watch-episode", .episode(second, .init(season: 2, number: 4), false)),
                ("repeat-episode", .episode(first, .init(season: 1, number: 1), true)),
                ("edit-unknown-date", .editWatch(tv.archive.watches.first(where: { $0.day == nil })!)),
                ("new-season", .season(first)), ("edit-season", .editSeason(first, 1)),
                ("new-collection", .collection(TVCollection(title: "Минисериалы на выходные"))),
                ("tmdb-no-token", .search), ("series-settings", .settings), ("tonight", .tonight),
                ("series-award", .award(TVAward.catalog[0].id))
            ]
            for (name, route) in routes {
                tv.sheet = route; try await Task.sleep(for: .milliseconds(650)); try record(name, modal: true)
                tv.sheet = nil; try await Task.sleep(for: .milliseconds(350))
            }
            tv.page = .home
            store.selectMedia(.movies); store.page = .library; store.selectedMovie = nil
            try await Task.sleep(for: .milliseconds(1600)); try record("switch-back-to-films")
            guard await PosterCache.shared.diagnostics().decodes > 0 else { throw CineError.invalid("Постеры фильмов не загрузились после переключения режима") }
            guard store.archive == frozenMovies else { throw CineError.invalid("Проверка изоляции: фильмотека изменилась") }
            store.selectMedia(.series); tv.page = .library
            try await Task.sleep(for: .milliseconds(650)); try record("switch-back-to-series")
            await store.switchLibrary("Personal")
            for _ in 0..<100 { if !tv.loading && tv.repository?.directory.lastPathComponent == "Series" && tv.directory.deletingLastPathComponent().lastPathComponent == "Personal" { break }; try await Task.sleep(for: .milliseconds(150)) }
            guard tv.archive.series.isEmpty else { throw CineError.invalid("Личная тестовая библиотека сериалов должна начинаться пустой") }
            for page in [TVPage.home, .library, .diary, .statistics] { tv.page = page; try await Task.sleep(for: .milliseconds(500)); try record("empty-series-\(page.rawValue)") }
            await store.switchLibrary("Demo")
            for _ in 0..<100 { if !tv.loading && tv.archive.series.count >= 4 { break }; try await Task.sleep(for: .milliseconds(150)) }
            tv.page = .home; tv.showAwards(Array(TVAward.catalog.prefix(2)))
            try await Task.sleep(for: .milliseconds(550)); try record("series-award-celebration"); tv.celebration = []
            let invalid = TVAward.catalog.map(\.icon).filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
            try Set(invalid).sorted().joined(separator: "\n").write(to: output.appendingPathComponent("invalid-symbols.txt"), atomically: true, encoding: .utf8)
            try "Movie archive unchanged after series edits; Demo/Personal series isolated.\n".write(to: output.appendingPathComponent("isolation.txt"), atomically: true, encoding: .utf8)
            try report.joined(separator: "\n").write(to: output.appendingPathComponent("audit.txt"), atomically: true, encoding: .utf8)
            if args.contains("--quit-after-audit") { exit(EXIT_SUCCESS) }
        } catch {
            try? error.localizedDescription.write(to: output.appendingPathComponent("error.txt"), atomically: true, encoding: .utf8)
            if args.contains("--quit-after-audit") { exit(EXIT_FAILURE) }
        }
    }
    private static func scroll(_ window: NSWindow, fraction: CGFloat) {
        func candidates(_ view: NSView) -> [NSScrollView] { (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(candidates) }
        guard let root = window.contentView, let scroll = candidates(root).filter({ $0.bounds.width > 400 }).max(by: { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }), let document = scroll.documentView else { return }
        scroll.contentView.scroll(to: CGPoint(x: 0, y: max(0, document.bounds.height - scroll.contentView.bounds.height) * fraction)); scroll.reflectScrolledClipView(scroll.contentView)
    }
}
