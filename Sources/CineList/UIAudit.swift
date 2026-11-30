import SwiftUI
import CineCore
import Vision

@MainActor enum UIAudit {
    static func runIfRequested(_ store: AppStore, tv: TVStore?) async {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--ui-audit"), args.indices.contains(i + 1) else { return }
        guard args.contains("--data-root") else { store.error = "UI-проверка разрешена только с отдельной тестовой базой (--data-root)."; return }
        let output = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
            try await Task.sleep(for: .seconds(1))
            guard let window = NSApp.windows.first(where: { $0.isVisible && $0.sheetParent == nil && $0.contentView != nil }) else { throw CineError.invalid("Окно не найдено") }
            if args.contains("--ui-audit-public"), let tv {
                try await publicArchive(store, tv: tv, window: window, output: output)
                if args.contains("--quit-after-audit") { exit(EXIT_SUCCESS) }
                return
            }
            if args.contains("--ui-audit-recaps") {
                try await recaps(store, window: window, output: output)
                if args.contains("--quit-after-audit") { exit(EXIT_SUCCESS) }
                return
            }
            if args.contains("--ui-audit-ratings") {
                try await ratings(store, window: window, output: output)
                if args.contains("--quit-after-audit") { exit(EXIT_SUCCESS) }
                return
            }
            if args.contains("--ui-audit-movie-batch") {
                try await movieBatch(store, window: window, output: output)
                if args.contains("--quit-after-audit") { exit(EXIT_SUCCESS) }
                return
            }
            var report: [String] = []
            func record(_ name: String, window target: NSWindow? = nil) throws {
                try capture(target ?? window, to: output.appendingPathComponent(name + ".png")); report.append(name)
            }
            let quick = args.contains("--ui-audit-quick")
            guard store.archive.movies.count >= 3 else { throw CineError.invalid("Для UI-проверки нужна демобиблиотека.") }
            _ = await store.commit("", { a in
                var edit = GeneralRatingEdit(a.movies[0]); edit.rating = 17; try a.saveGeneralRating(edit)
                for i in 0..<3 { a.movies[i].tmdbID = 700001 + i; a.movies[i].tmdbCollection = TMDBCollectionReference(id: 90001, name: "Тестовая франшиза") }
                if let i = a.collections.firstIndex(where: { !$0.isRanking }) { a.collections[i].kind = .franchise }
                a.events.append(WatchEvent(movieID: a.movies[0].id, day: nil, note: "Вымышленная заметка для проверки дневника."))
            })
            for theme in quick ? ["dark"] : ["dark", "light"] {
                _ = await store.commit("", { $0.settings.theme = theme })
                for size in quick ? [CGSize(width: 960, height: 640)] : [CGSize(width: 960, height: 640), CGSize(width: 1280, height: 800), CGSize(width: 1440, height: 900)] {
                    window.setContentSize(size)
                    for page in quick ? [SectionPage.collections, .achievements, .diary, .watchlist] : SectionPage.allCases {
                        store.sheet = nil; store.selectedMovie = nil; store.page = page
                        try await Task.sleep(for: .milliseconds(600))
                        let name = "\(theme)-\(Int(size.width))x\(Int(size.height))-\(page.rawValue)"
                        try record(name)
                    }
                }
            }
            for theme in quick ? ["dark"] : ["dark", "light"] {
                _ = await store.commit("", { $0.settings.theme = theme })
                window.setContentSize(CGSize(width: 960, height: 640)); store.page = .statistics
                try await Task.sleep(for: .milliseconds(500))
                for target in quick ? ["taste"] : ["taste", "averages", "plans"] {
                    store.statisticsAnchor = target
                    try await Task.sleep(for: .milliseconds(500)); try record("\(theme)-statistics-\(target)")
                }
            }
            for theme in quick ? ["dark"] : ["dark", "light"] {
                _ = await store.commit("", { $0.settings.theme = theme }); window.setContentSize(CGSize(width: 960, height: 640))
                store.page = .collections; store.selectedCollectionID = store.archive.collections.first(where: { !$0.isRanking })?.id
                try await Task.sleep(for: .milliseconds(650)); try record("\(theme)-collection-detail")
                store.selectedCollectionID = nil; store.page = .achievements
                try await Task.sleep(for: .milliseconds(500)); scroll(window, fraction: 0.25)
                try await Task.sleep(for: .milliseconds(500)); try record("\(theme)-achievement-cards")
                store.page = .diary; try await Task.sleep(for: .milliseconds(500)); scroll(window, fraction: 0.15)
                try await Task.sleep(for: .milliseconds(500)); try record("\(theme)-diary-timeline")
            }
            store.selectedCollectionID = nil
            window.setContentSize(CGSize(width: 1280, height: 800)); _ = await store.commit("", { $0.settings.theme = "dark" })
            store.page = .library
            if let first = store.archive.movies.first { store.show(first.id); try await Task.sleep(for: .seconds(1)); try record("dark-detail") }
            store.selectedMovie = nil; store.sheet = .achievement(Achievement(title: "Большой киномарафон"))
            try await Task.sleep(for: .seconds(1))
            if let modal = window.attachedSheet { try record("achievement-editor", window: modal) }
            store.sheet = nil
            try await Task.sleep(for: .milliseconds(600))
            let firstCollection = store.archive.collections.first { !$0.isRanking }!
            let preview = TMDBCollectionDetails(id: 90001, name: "Тестовая франшиза", overview: "Предпросмотр трёх частей, уже находящихся в тестовой библиотеке.", parts: Array(store.archive.movies.prefix(3)).map { TMDBCollectionPart(id: $0.tmdbID!, title: $0.title, releaseDate: "\($0.year ?? 2000)-01-01") })
            let routes: [(String, SheetRoute)] = [
                ("manual-editor", .movie(Movie())),
                ("watch-editor", .watch(WatchEvent(movieID: store.archive.movies[0].id, day: nil, rating: 17), false)),
                ("collection-editor", .collection(FilmCollection(title: "Тестовая подборка"))),
                ("tonight", .tonight), ("settings", .settings), ("tmdb-without-token", .search),
                ("new-film-high-priority", .plannedMovie(Movie(title: "Новая история для вечера"), .high)),
                ("collection-add-movies", .addToCollection(firstCollection.id)),
                ("franchise-search-without-token", .franchise(nil, "", nil)),
                ("franchise-preview", .franchisePreview(preview, nil)),
                ("general-rating-editor", .rating(store.archive.movies[0].id)),
                ("achievement-detail", .award(store.archive.achievements[0].id))
            ]
            for (name, route) in routes {
                store.sheet = route; try await Task.sleep(for: .milliseconds(700))
                guard let modal = window.attachedSheet else { throw CineError.invalid("Не открылось окно \(name)") }
                try record(name, window: modal)
                store.sheet = nil; try await Task.sleep(for: .milliseconds(500))
            }
            window.setContentSize(CGSize(width: 960, height: 640))
            store.page = .library; _ = await store.commit("", { $0.settings.libraryTable = true })
            try await Task.sleep(for: .milliseconds(700)); try record("library-table")
            _ = await store.commit("", { $0.settings.libraryTable = false })
            var long = Movie(title: "Очень длинное русское название фильма о невероятном путешествии через все времена, города, воспоминания и истории, которые остаются с нами навсегда")
            long.overview = String(repeating: "Описание для проверки переноса строк. ", count: 60)
            _ = await store.commit("", { try $0.upsertMovie(long) }); store.show(long.id)
            try await Task.sleep(for: .milliseconds(700)); try record("long-title-no-poster")
            store.selectedMovie = nil
            await store.switchLibrary("Personal")
            for page in [SectionPage.home, .library, .statistics] {
                store.page = page; try await Task.sleep(for: .milliseconds(600)); try record("empty-\(page.rawValue)")
            }
            await store.switchLibrary("Demo"); store.page = .home
            store.showCelebration(Array(store.archive.achievements.prefix(2)))
            try await Task.sleep(for: .milliseconds(600)); try record("award-celebration")
            store.celebration = []
            let invalid = Set(store.archive.achievements.map(\.icon)).filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) == nil }
            try invalid.sorted().joined(separator: "\n").write(to: output.appendingPathComponent("invalid-symbols.txt"), atomically: true, encoding: .utf8)
            try report.joined(separator: "\n").write(to: output.appendingPathComponent("audit.txt"), atomically: true, encoding: .utf8)
            print("UI audit completed: \(report.count) live window captures")
            if args.contains("--quit-after-audit") { exit(EXIT_SUCCESS) }
        } catch {
            try? error.localizedDescription.write(to: output.appendingPathComponent("error.txt"), atomically: true, encoding: .utf8)
            if args.contains("--quit-after-audit") { exit(EXIT_FAILURE) }
        }
    }
    private static func publicArchive(_ store: AppStore, tv: TVStore, window: NSWindow, output: URL) async throws {
        guard store.isDemo, store.archive.movies.count == 32, store.tmdbToken == nil else {
            throw CineError.invalid("Для проверки нужна новая демобиблиотека без токена.")
        }
        window.setContentSize(NSSize(width: 1280, height: 800))
        window.center()
        var report: [String] = []
        func record(_ name: String, sheet: Bool = false) async throws -> NSWindow {
            try await Task.sleep(for: .milliseconds(550))
            let target = sheet ? window.attachedSheet : window
            guard let target else { throw CineError.invalid("Не открылось окно \(name)") }
            try capture(target, to: output.appendingPathComponent(name + ".png"))
            report.append(name)
            return target
        }

        let language = InterfaceLanguage.current
        let other = language == .english ? InterfaceLanguage.russian : .english
        let originalArchive = store.archive
        let welcome = try await record("welcome", sheet: true)
        try clickText(other.name, in: welcome)
        let translatedWelcome = try await record("welcome-switched", sheet: true)
        guard InterfaceLanguage.current == other,
              try recognizedText(translatedWelcome).contains(localized("Начало работы с CINELIST", language: other)),
              store.archive == originalArchive else {
            throw CineError.invalid("Language change did not update the welcome window or modified the archive.")
        }
        try clickText(language.name, in: translatedWelcome)
        let restoredWelcome = try await record("welcome-restored", sheet: true)
        guard InterfaceLanguage.current == language else { throw CineError.invalid("Could not restore the original language.") }
        try clickText(localized("Настроить TMDB"), in: restoredWelcome)
        let connection = try await record("connection", sheet: true)
        guard try recognizedText(connection).contains("API Read Access Token") else {
            throw CineError.invalid("В справке не открылась настройка TMDB")
        }
        store.guide = nil
        _ = await store.commit("", { $0.settings.theme = "light" })
        _ = try await record("overview")
        store.page = .library
        _ = try await record("library")
        store.page = .diary
        _ = try await record("diary")
        store.page = .collections
        _ = try await record("collections")
        store.page = .watchlist
        _ = try await record("watchlist")
        store.page = .rankings
        _ = try await record("rankings")
        store.page = .statistics
        _ = try await record("statistics")
        store.page = .achievements
        _ = try await record("achievements")
        store.page = .recaps
        store.search = localizedValue("Прибытие")
        let reader = try await record("reader")
        guard try recognizedText(reader).contains(localized("Объяснение финала")) else {
            throw CineError.invalid("В разделе сюжетов не видно объяснения финала")
        }
        if let movie = store.data.byID[SeedData.id(2)] {
            store.search = ""
            store.show(movie.id)
            let detail = try await record("movie")
            try clickText(localized("Показать сюжет"), in: detail)
            _ = try await record("movie-spoilers")
            guard try recognizedText(detail).contains(localized("Скрыть сюжет")) else { throw CineError.invalid("Сюжет не раскрылся") }
        }
        store.selectedMovie = nil
        store.page = .library
        _ = await store.commit("", { $0.settings.theme = "dark" })
        window.setContentSize(NSSize(width: 960, height: 640))
        _ = try await record("library-compact-dark")
        store.sheet = .search
        _ = try await record("film-tmdb", sheet: true)
        store.sheet = nil
        try await Task.sleep(for: .milliseconds(400))
        store.sheet = .settings
        let settings = try await record("settings", sheet: true)
        try clickText(other.name, in: settings)
        let translatedSettings = try await record("settings-switched", sheet: true)
        guard InterfaceLanguage.current == other,
              try recognizedText(translatedSettings).contains(localized("Язык интерфейса", language: other)) else {
            throw CineError.invalid("Settings did not update to the selected language.")
        }
        try clickText(language.name, in: translatedSettings)
        _ = try await record("settings-restored", sheet: true)
        guard UserDefaults.standard.string(forKey: InterfaceLanguage.preferenceKey) == language.rawValue else {
            throw CineError.invalid("The selected language was not saved.")
        }
        store.sheet = nil
        try await Task.sleep(for: .milliseconds(400))
        store.sheet = .movie(Movie())
        _ = try await record("movie-editor", sheet: true)
        store.sheet = nil
        try await Task.sleep(for: .milliseconds(400))
        window.setContentSize(NSSize(width: 1280, height: 800))
        window.center()
        let films = store.archive
        try await Task.sleep(for: .milliseconds(200))
        try clickText(MediaMode.series.title, in: window)
        for _ in 0..<40 {
            if tv.repository != nil && !tv.loading { break }
            try await Task.sleep(for: .milliseconds(150))
        }
        guard tv.archive.series.count >= 4, store.archive == films else {
            throw CineError.invalid("Не загрузилась отдельная демобиблиотека сериалов")
        }
        _ = await tv.commit("", { $0.settings.theme = "light" })
        _ = try await record("series-overview")
        tv.page = .library
        _ = try await record("series-library")
        tv.page = .watchlist
        _ = try await record("series-watchlist")
        tv.page = .diary
        _ = try await record("series-diary")
        tv.page = .collections
        _ = try await record("series-collections")
        tv.page = .rankings
        _ = try await record("series-rankings")
        tv.page = .statistics
        _ = try await record("series-statistics")
        tv.page = .achievements
        _ = try await record("series-achievements")
        if let series = tv.archive.series.first {
            tv.show(series.id)
            _ = try await record("series-detail")
        }
        tv.sheet = .search
        _ = try await record("series-tmdb", sheet: true)
        tv.sheet = nil
        try await Task.sleep(for: .milliseconds(400))
        tv.sheet = .editor(TVSeries())
        _ = try await record("series-editor", sheet: true)
        tv.sheet = nil
        try await Task.sleep(for: .milliseconds(400))
        store.guide = .welcome
        try await Task.sleep(for: .milliseconds(500))
        guard let welcome = window.attachedSheet else { throw CineError.invalid("Справка не открылась в режиме сериалов") }
        try clickText(localized("Начать свой архив"), in: welcome)
        let personalSeries = store.rootDirectory.appendingPathComponent("Personal").appendingPathComponent("Series", isDirectory: true)
        for _ in 0..<40 {
            if !store.isDemo && tv.repository?.directory == personalSeries && !tv.loading { break }
            try await Task.sleep(for: .milliseconds(150))
        }
        guard !store.isDemo, tv.repository?.directory == personalSeries, store.archive.movies.isEmpty, tv.archive.series.isEmpty else {
            throw CineError.invalid("Демо попало в новый личный архив")
        }
        _ = try await record("new-personal")
        try report.joined(separator: "\n").write(to: output.appendingPathComponent("audit.txt"), atomically: true, encoding: .utf8)
        print("Проверено экранов CINELIST: \(report.count)")
    }

    private static func movieBatch(_ store: AppStore, window: NSWindow, output: URL) async throws {
        guard store.isDemo else { throw CineError.invalid("Batch action audit requires an isolated demo archive.") }
        let movies = [Movie(title: "Batch Audit Atlas"), Movie(title: "Batch Audit Beacon")]
        let selected = Set(movies.map(\.id))
        let queued = WatchlistEntry(movieID: movies[0].id, priority: .low, note: "Audit queue note")
        guard await store.commit("", { archive in
            archive.movies.append(contentsOf: movies)
            archive.watchlist.append(queued)
        }) else { throw CineError.invalid("Could not prepare batch audit movies.") }

        store.page = .library
        store.search = "Batch Audit"
        window.setContentSize(CGSize(width: 960, height: 640))
        for (table, viewName) in [(false, "grid"), (true, "table")] {
            guard await store.commit("", { archive in
                archive.settings.libraryTable = table
                try archive.setQueue(queued.movieID, included: true, priority: .low)
            }) else { throw CineError.invalid("Could not prepare \(viewName) batch audit.") }
            try await Task.sleep(for: .milliseconds(650))
            try clickText(localized("Выбрать фильмы"), in: window)
            try await Task.sleep(for: .milliseconds(300))
            for movie in movies {
                try clickText(movie.title, in: window)
                try await Task.sleep(for: .milliseconds(250))
            }
            try capture(window, to: output.appendingPathComponent("selected-\(viewName).png"))
            try clickText(localized("Изменить выбранные"), in: window)
            try await Task.sleep(for: .milliseconds(550))
            guard case .movieBatch(let ids) = store.sheet, ids == selected, let sheet = window.attachedSheet else {
                throw CineError.invalid("The batch editor did not open for the selected \(viewName) movies.")
            }
            try clickText(localized("Сменить приоритет"), in: sheet)
            try await Task.sleep(for: .milliseconds(400))
            try capture(sheet, to: output.appendingPathComponent("priority-preview-\(viewName).png"))
            let preview = try recognizedText(sheet)
            guard movies.allSatisfy({ preview.contains($0.title) }),
                  preview.contains(localized("Изменится \(1) из \(2)")) else {
                throw CineError.invalid("The preview did not show both movies and one eligible change.")
            }
            try clickText(localized("Применить"), in: sheet)
            try await Task.sleep(for: .milliseconds(850))
            var expected = queued
            expected.priority = .normal
            guard window.attachedSheet == nil,
                  store.archive.watchlist.filter({ selected.contains($0.movieID) }) == [expected] else {
                throw CineError.invalid("The batch priority edit did not preserve the queue entry.")
            }
            try clickText(localized("Готово"), in: window)
        }
        try "Passed grid and table batch action checks.\n".write(to: output.appendingPathComponent("audit.txt"), atomically: true, encoding: .utf8)
    }

    private static func recaps(_ store: AppStore, window: NSWindow, output: URL) async throws {
        guard let movie = store.archive.movies.filter({ store.data.watched.contains($0.id) }).sorted(by: { $0.title.localizedStandardCompare($1.title) == .orderedAscending }).first, let unwatched = store.archive.movies.first(where: { !store.data.watched.contains($0.id) }) else { throw CineError.invalid("Нужны просмотренный и непросмотренный демофильмы.") }
        let fixture = MoviePlotRecap(movieID: movie.id, tmdbID: movie.tmdbID,
                                    text: "Вымышленный сюжет для проверки интерфейса: реставратор находит старую киноплёнку и ищет её автора. Запись приводит его к забытому кинотеатру, который хотят снести. В финале соседи спасают здание, устраивают показ и возвращают городу место для встреч.",
                                    sources: [PlotRecapSource(title: "Тестовый источник", url: "https://example.com/plot")])
        guard await store.commit("", { try $0.savePlotRecap(fixture, replacing: $0.plotRecaps?.first(where: { $0.movieID == movie.id })) }) else { throw CineError.invalid(store.error ?? "Не удалось сохранить тестовый сюжет") }
        store.celebration = []
        var report: [String] = []
        func record(_ name: String, modal: Bool = false) throws {
            try capture(modal ? window.attachedSheet ?? window : window, to: output.appendingPathComponent(name + ".png")); report.append(name)
        }
        for theme in ["dark", "light"] {
            _ = await store.commit("", { $0.settings.theme = theme })
            for size in [CGSize(width: 960, height: 640), CGSize(width: 1280, height: 800)] {
                window.setContentSize(size); store.selectedMovie = nil; store.search = ""; store.page = .recaps
                try await Task.sleep(for: .milliseconds(650)); try record("\(theme)-\(Int(size.width))-recaps")
            }
        }
        _ = await store.commit("", { $0.settings.theme = "dark" })
        store.search = "реставратор"; try await Task.sleep(for: .milliseconds(550)); try record("recap-search-by-text")
        store.search = "несуществующий запрос"; try await Task.sleep(for: .milliseconds(450)); try record("recap-search-empty")
        store.search = ""; store.show(movie.id); try await Task.sleep(for: .milliseconds(650)); scroll(window, fraction: 0.3)
        try await Task.sleep(for: .milliseconds(250)); try record("recap-detail-collapsed")
        guard try recognizedText(window).contains("Показать сюжет") else { throw CineError.invalid("Кнопка сюжета не видна") }
        try clickText("Показать сюжет", in: window)
        try await Task.sleep(for: .milliseconds(450)); try record("recap-detail-revealed")
        let revealed = try recognizedText(window)
        guard revealed.contains("Скрыть сюжет"), revealed.localizedCaseInsensitiveContains("реставратор") else { throw CineError.invalid("Нажатие не раскрыло текст сюжета") }
        store.sheet = .recap(movie.id); try await Task.sleep(for: .milliseconds(650)); try record("recap-editor", modal: true)
        store.sheet = nil; try await Task.sleep(for: .milliseconds(450)); store.show(unwatched.id)
        try await Task.sleep(for: .milliseconds(650)); try record("unwatched-without-spoilers")
        guard store.data.plotRecapByMovie[unwatched.id] == nil else { throw CineError.invalid("Непросмотренному фильму показан сюжет") }
        store.show(movie.id); try await Task.sleep(for: .milliseconds(650)); scroll(window, fraction: 0.3)
        try await Task.sleep(for: .milliseconds(250)); try record("recap-reopened-collapsed")
        guard try recognizedText(window).contains("Показать сюжет") else { throw CineError.invalid("При повторном открытии спойлеры не скрылись") }
        try report.joined(separator: "\n").write(to: output.appendingPathComponent("audit.txt"), atomically: true, encoding: .utf8)
        print("Plot recap audit completed: \(report.count) live window captures")
    }
    private static func click(_ window: NSWindow, at point: NSPoint) throws {
        guard let content = window.contentView, content.bounds.contains(point) else { throw CineError.invalid("Кнопка за пределами тестового окна") }
        window.makeKeyAndOrderFront(nil)
        let local = NSPoint(x: point.x, y: content.isFlipped ? point.y : content.bounds.height - point.y)
        let location = content.convert(local, to: nil)
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            guard let value = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) else { throw CineError.invalid("Не удалось нажать кнопку в тестовом окне") }
            return value
        }
        // Native controls may track synchronously until mouse-up, so enqueue it first.
        NSApp.postEvent(try event(.leftMouseUp), atStart: true)
        NSApp.sendEvent(try event(.leftMouseDown))
    }
    private static func recognizedText(_ window: NSWindow) throws -> String {
        try textObservations(window).compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
    }
    private static func clickText(_ label: String, in window: NSWindow) throws {
        guard let view = window.contentView else { throw CineError.invalid("Нет окна для нажатия") }
        for observation in try textObservations(window) {
            guard let candidate = observation.topCandidates(1).first,
                  let range = candidate.string.range(of: label, options: .caseInsensitive),
                  let match = try candidate.boundingBox(for: range) else { continue }
            let box = match.boundingBox
            try click(window, at: NSPoint(x: box.midX * view.bounds.width, y: (1 - box.midY) * view.bounds.height))
            return
        }
        throw CineError.invalid("Не найдена кнопка «\(label)»")
    }
    private static func textObservations(_ window: NSWindow) throws -> [VNRecognizedTextObservation] {
        guard let content = window.contentView, let image = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { throw CineError.invalid("Нет изображения тестового окна") }
        content.cacheDisplay(in: content.bounds, to: image)
        guard let cgImage = image.cgImage else { throw CineError.invalid("Нет растрового изображения тестового окна") }
        let request = VNRecognizeTextRequest(); request.recognitionLevel = .accurate; request.recognitionLanguages = ["ru-RU", "en-US"]
        try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
        return request.results ?? []
    }
    private static func ratings(_ store: AppStore, window: NSWindow, output: URL) async throws {
        guard store.archive.movies.count >= 3 else { throw CineError.invalid("Для проверки рейтингов нужна демобиблиотека.") }
        _ = await store.commit("", { archive in
            for i in archive.movies.indices {
                archive.movies[i].tmdbID = 700001 + i
                archive.movies[i].tmdbRating = Double(72 + i % 15) / 10
            }
            archive.movies[0].tmdbRating = 8.237
            archive.movies[1].tmdbRating = nil
            archive.movies[2].tmdbRating = 0
            var edit = GeneralRatingEdit(archive.movies[0]); edit.rating = 17; try archive.saveGeneralRating(edit)
            try archive.setQueue(archive.movies[0].id, included: true, priority: .high)
            archive.settings.cardSize = 140
        })
        store.celebration = []
        var report: [String] = []
        func record(_ name: String) throws { try capture(window, to: output.appendingPathComponent(name + ".png")); report.append(name) }
        for theme in ["dark", "light"] {
            _ = await store.commit("", { $0.settings.theme = theme })
            for size in [CGSize(width: 960, height: 640), CGSize(width: 1280, height: 800)] {
                window.setContentSize(size)
                let prefix = "\(theme)-\(Int(size.width))x\(Int(size.height))"
                store.page = .library; store.selectedMovie = nil
                _ = await store.commit("", { $0.settings.libraryTable = false })
                try await Task.sleep(for: .milliseconds(650)); try record(prefix + "-grid")
                _ = await store.commit("", { $0.settings.libraryTable = true })
                try await Task.sleep(for: .milliseconds(650)); try record(prefix + "-table")
                store.show(store.archive.movies[0].id)
                try await Task.sleep(for: .milliseconds(650)); try record(prefix + "-detail")
                store.selectedMovie = nil; store.page = .watchlist
                try await Task.sleep(for: .milliseconds(650)); try record(prefix + "-watchlist")
                store.page = .diary
                try await Task.sleep(for: .milliseconds(650)); scroll(window, fraction: 0.1)
                try await Task.sleep(for: .milliseconds(350)); try record(prefix + "-diary")
            }
        }
        store.page = .library
        for i in [1, 2] {
            store.show(store.archive.movies[i].id)
            try await Task.sleep(for: .milliseconds(650)); try record(i == 1 ? "rating-not-loaded" : "no-tmdb-votes")
        }
        try report.joined(separator: "\n").write(to: output.appendingPathComponent("audit.txt"), atomically: true, encoding: .utf8)
        print("TMDB rating audit completed: \(report.count) live window captures")
    }
    private static func scroll(_ window: NSWindow, fraction: CGFloat) {
        func candidates(_ view: NSView) -> [NSScrollView] { (view as? NSScrollView).map { [$0] } ?? view.subviews.flatMap(candidates) }
        guard let root = window.contentView, let scroll = candidates(root).filter({ $0.bounds.width > 400 }).max(by: { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }), let document = scroll.documentView else { return }
        let maximum = max(0, document.bounds.height - scroll.contentView.bounds.height)
        scroll.contentView.scroll(to: CGPoint(x: 0, y: maximum * fraction)); scroll.reflectScrolledClipView(scroll.contentView)
    }
    private static func capture(_ window: NSWindow, to url: URL) throws {
        guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw CineError.invalid("Не удалось получить изображение окна") }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else { throw CineError.invalid("Не удалось записать скриншот") }
        try png.write(to: url, options: .atomic)
    }
}
