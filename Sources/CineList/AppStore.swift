import AppKit
import SwiftUI
import CineCore
import ImageIO

enum SectionPage: String, CaseIterable, Identifiable {
    case home, library, watchlist, diary, recaps, collections, rankings, statistics, achievements
    var id: String { rawValue }
    var title: String { switch self { case .home: localized("Обзор"); case .library: localized("Библиотека"); case .watchlist: localized("Хочу посмотреть"); case .diary: localized("Дневник"); case .recaps: localized("Сюжеты"); case .collections: localized("Подборки и франшизы"); case .rankings: localized("Рейтинги"); case .statistics: localized("Статистика"); case .achievements: localized("Достижения") } }
    var icon: String { switch self { case .home: "house"; case .library: "square.grid.2x2"; case .watchlist: "bookmark"; case .diary: "calendar"; case .recaps: "book.closed"; case .collections: "rectangle.stack"; case .rankings: "list.number"; case .statistics: "chart.bar.xaxis"; case .achievements: "seal" } }
}
enum SheetRoute: Identifiable {
    case movie(Movie), search, watch(WatchEvent, Bool), collection(FilmCollection), achievement(Achievement), tonight, settings, addToCollection(UUID), franchise(UUID?, String, Int?), rating(UUID), award(UUID), pickWatch, franchisePreview(TMDBCollectionDetails, UUID?), plannedMovie(Movie, Priority), recap(UUID)
    case movieBatch(Set<UUID>)
    var id: String { switch self { case .movie(let m): "movie\(m.id)"; case .search: "search"; case .watch(let e, _): "watch\(e.id)"; case .collection(let c): "collection\(c.id)"; case .achievement(let a): "achievement\(a.id)"; case .tonight: "tonight"; case .settings: "settings"; case .addToCollection(let id): "add-to-\(id)"; case .franchise(let id, let query, let source): "franchise-\(id?.uuidString ?? query)-\(source ?? 0)"; case .rating(let id): "rating-\(id)"; case .award(let id): "award-\(id)"; case .pickWatch: "pick-watch"; case .franchisePreview(let source, let id): "preview-\(source.id)-\(id?.uuidString ?? "new")"; case .plannedMovie(let movie, _): "planned-\(movie.id)"; case .recap(let id): "recap-\(id)"; case .movieBatch: "movie-batch" } }
}
typealias DerivedState = LibrarySnapshot

@MainActor final class AppStore: ObservableObject {
    @Published private(set) var data = DerivedState.calculate(Archive())
    @Published private(set) var repository: SQLiteRepository?
    @Published var loading = true
    @Published var startupError: String?
    @Published var saving = false
    @Published var error: String?
    @Published var toast: String?
    @Published var page: SectionPage = .home
    @Published private(set) var mediaMode: MediaMode = .movies
    @Published var selectedMovie: UUID?
    @Published var sheet: SheetRoute?
    @Published var guide: GuideRoute?
    @Published var search = ""
    @Published var filter = MovieFilter()
    @Published var sort: MovieSort = .added
    @Published var visibleMovies: [Movie] = []
    @Published var libraryAnchor: UUID?
    @Published var selectedCollectionID: UUID?
    @Published var selectedRankingID: UUID?
    @Published var celebration: [Achievement] = []
    @Published var achievementFilter = "all"
    @Published var collectionToOpen: UUID?
    @Published var statisticsAnchor: String?
    @Published var focusRequest = 0
    @Published private(set) var mode = "Demo"
    private var searchTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var celebrationTask: Task<Void, Never>?
    private var diagnosticsTask: Task<Void, Never>?
    let tmdb = TMDBClient()
    var archive: Archive { data.archive }
    var directory: URL { repository?.directory ?? URL(fileURLWithPath: NSTemporaryDirectory()) }
    var isDemo: Bool { mode == "Demo" }
    var colorScheme: ColorScheme? { archive.settings.theme == "dark" ? .dark : archive.settings.theme == "light" ? .light : nil }
    var rootDirectory: URL {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--data-root"), args.indices.contains(i + 1) { return URL(fileURLWithPath: args[i + 1], isDirectory: true) }
        if let path = ProcessInfo.processInfo.environment["CINELIST_DATA_ROOT"] { return URL(fileURLWithPath: path, isDirectory: true) }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("CINELIST", isDirectory: true)
    }
    private var isolated: Bool { CommandLine.arguments.contains("--data-root") || ProcessInfo.processInfo.environment["CINELIST_DATA_ROOT"] != nil }
    var tmdbToken: String? { isolated ? nil : TokenStore.read() }
    func saveTMDBToken(_ value: String) throws {
        guard !isolated else { throw CineError.invalid(localized("Изолированный тестовый запуск не изменяет Связку ключей.")) }
        try TokenStore.save(value)
    }
    func runDiagnosticsIfRequested(tv: TVStore? = nil) {
        let args = CommandLine.arguments
        guard diagnosticsTask == nil, args.contains("--ui-audit") || args.contains("--profile-idle") else { return }
        diagnosticsTask = Task {
            if args.contains("--ui-audit-series"), let tv {
                await TVUIAudit.run(self, tv: tv)
            } else {
                await UIAudit.runIfRequested(self, tv: tv)
            }
            await IdleProfile.runIfRequested(self, tv: tv)
        }
    }
    func start() async {
        let args = CommandLine.arguments
        if args.contains("--offline") { await PosterCache.shared.setNetworkAllowed(false) }
        if let index = args.firstIndex(of: "--page"), args.indices.contains(index + 1), let page = SectionPage(rawValue: args[index + 1]) { self.page = page }
        let savedLibrary = isolated ? nil : UserDefaults.standard.string(forKey: "activeLibrary")
        let knownDatabases = ["Personal/Library.sqlite", "Demo/Library.sqlite", "Personal/Series/Series.sqlite", "Demo/Series/Series.sqlite"]
        let firstLaunch = !isolated && savedLibrary == nil && !knownDatabases.contains {
            FileManager.default.fileExists(atPath: rootDirectory.appendingPathComponent($0).path)
        }
        let requested = args.contains("--personal") ? "Personal" : savedLibrary == "Personal" ? "Personal" : "Demo"
        if args.contains("--series") { mediaMode = .series }
        else if !isolated { mediaMode = MediaMode(rawValue: UserDefaults.standard.string(forKey: "activeMediaMode") ?? "movies") ?? .movies }
        await switchLibrary(requested)
        if repository != nil && (firstLaunch || (isolated && args.contains("--show-welcome"))) { guide = .welcome }
    }
    func switchLibrary(_ name: String) async {
        guard !saving else { return }; loading = true; startupError = nil
        let url = rootDirectory.appendingPathComponent(name, isDirectory: true)
        let resources = Resources.bundle.resourceURL!
        let seedLanguage = InterfaceLanguage.current
        do {
            let pair = try await Task.detached(priority: .userInitiated) { () -> (SQLiteRepository, DerivedState) in
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
                let database = url.appendingPathComponent("Library.sqlite")
                if name == "Demo", !FileManager.default.fileExists(atPath: database.path) {
                    let imageDir = url.appendingPathComponent("images")
                    try FileManager.default.createDirectory(at: imageDir, withIntermediateDirectories: true)
                    for image in try FileManager.default.contentsOfDirectory(at: resources, includingPropertiesForKeys: nil) where image.lastPathComponent.hasPrefix("seed-") && image.pathExtension == "png" {
                        let destination = imageDir.appendingPathComponent(image.lastPathComponent)
                        if !FileManager.default.fileExists(atPath: destination.path) { try FileManager.default.copyItem(at: image, to: destination) }
                    }
                    if seedLanguage == .russian, let seed = Resources.bundle.url(forResource: "Seed", withExtension: "sqlite") {
                        try FileManager.default.copyItem(at: seed, to: database)
                    }
                }
                let repository = try SQLiteRepository(directory: url)
                if try !repository.hasStoredContent() {
                    var initial = name == "Demo" ? SeedData.demo(language: seedLanguage) : SeedData.personal()
                    for i in initial.movies.indices {
                        if let poster = initial.movies[i].poster, !FileManager.default.fileExists(atPath: url.appendingPathComponent(poster).path) {
                            initial.movies[i].poster = nil
                        }
                    }
                    _ = RuleEngine.reconcile(&initial); try repository.save(initial)
                }
                return (repository, DerivedState.calculate(try repository.load()))
            }.value
            repository = pair.0; data = pair.1; mode = name
            if !isolated { UserDefaults.standard.set(name, forKey: "activeLibrary") }
            selectedMovie = nil; libraryAnchor = nil; search = ""; filter = MovieFilter(); refreshQuery()
            collectionToOpen = nil; selectedCollectionID = nil; selectedRankingID = nil
            if pair.0.installedAchievementCount > 0 { announce(localized("Добавлено \(pair.0.installedAchievementCount) достижений · уже открыто по вашей истории: \(pair.0.initialAwardCount)")) }
        } catch { self.error = error.localizedDescription; if repository == nil { startupError = error.localizedDescription } }
        loading = false
    }
    @discardableResult func commit(_ message: String, _ change: (inout Archive) throws -> Void) async -> Bool {
        guard !saving, !loading, let repository else { return false }
        saving = true
        do {
            var candidate = archive; try change(&candidate)
            if candidate == archive { saving = false; return true }
            candidate.revision += 1
            let input = candidate, previous = data
            let (state, earned) = try await Task.detached(priority: .userInitiated) {
                var state = DerivedState.calculate(input, previous: previous)
                _ = RuleEngine.reconcile(&state.archive, evaluations: state.achievements)
                var earned: [Achievement] = []
                if state.archive.settings.congratulations {
                    let pendingIDs = Set(state.archive.records.filter { !$0.notified }.map(\.achievementID))
                    earned = state.archive.achievements.filter { $0.enabled && pendingIDs.contains($0.id) && state.achievementByID[$0.id]?.completed == true }
                    for i in state.archive.records.indices { state.archive.records[i].notified = true }
                }
                try repository.save(state.archive)
                return (state, earned)
            }.value
            let queryChanged = state.queryRevision != data.queryRevision
            data = state; if queryChanged { refreshQuery() }; saving = false
            if !earned.isEmpty {
                showCelebration(earned)
            } else if !message.isEmpty { announce(message) }
            return true
        } catch { self.error = error.localizedDescription; saving = false; return false }
    }
    func update(_ message: String = localized("Сохранено"), _ change: @escaping (inout Archive) throws -> Void) { Task { await commit(message, change) } }
    func refreshQuery() {
        searchTask?.cancel()
        let archive = archive, index = data.index, query = search, filter = filter, sort = sort
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let work = Task.detached(priority: .userInitiated) { LibraryQuery.movies(in: archive, search: query, filter: filter, sort: sort, index: index) }
            let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard !Task.isCancelled else { return }; visibleMovies = result
        }
    }
    func selectMedia(_ mode: MediaMode) { guard !saving else { return }; mediaMode = mode; if !isolated { UserDefaults.standard.set(mode.rawValue, forKey: "activeMediaMode") } }
    func openCollection(_ id: UUID) { selectedCollectionID = id; collectionToOpen = id; selectedMovie = nil; page = .collections }
    func showCelebration(_ awards: [Achievement]) {
        celebrationTask?.cancel(); celebration = awards
        celebrationTask = Task { try? await Task.sleep(for: .seconds(8)); if !Task.isCancelled { celebration = [] } }
    }
    func announce(_ text: String) { toastTask?.cancel(); toast = text; toastTask = Task { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { toast = nil } } }
    func show(_ id: UUID) { selectedMovie = id }
    func addWatch(_ id: UUID) { sheet = .watch(WatchEvent(movieID: id, day: .today), false) }
    func toggleFavorite(_ id: UUID) { update { a in if let i = a.movies.firstIndex(where: { $0.id == id }) { a.movies[i].favorite.toggle() } } }
    func toggleQueue(_ id: UUID) { update { a in if a.watchlist.contains(where: { $0.movieID == id }) { a.watchlist.removeAll { $0.movieID == id } } else { a.watchlist.append(WatchlistEntry(movieID: id)) } } }
    func exportBackup() {
        let panel = NSSavePanel(); panel.nameFieldStringValue = "CINELIST-\(Day.today.value).cinelist"; panel.title = localized("Создать резервную копию")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let a = archive, dir = directory
        Task { do { try await Task.detached { try BackupService.encode(archive: a, directory: dir).write(to: url, options: .atomic) }.value; announce(localized("Резервная копия создана")) } catch { self.error = error.localizedDescription } }
    }
    func chooseBackup() async -> BackupEnvelope? {
        let panel = NSOpenPanel(); panel.title = localized("Восстановить библиотеку"); panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do { return try await Task.detached { try BackupService.inspect(url) }.value }
        catch { self.error = error.localizedDescription; return nil }
    }
    func restore(_ envelope: BackupEnvelope) async -> Bool {
        guard !saving, let repository else { return false }; saving = true
        do {
            let state = try await Task.detached { try BackupService.restore(envelope, into: repository); return DerivedState.calculate(try repository.load()) }.value
            data = state; selectedMovie = nil; refreshQuery(); saving = false; announce(localized("Библиотека восстановлена")); return true
        } catch { self.error = error.localizedDescription; saving = false; return false }
    }
    func importPoster() async throws -> String? {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.jpeg, .png, .heic, .tiff]; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        let directory = directory
        return try await Task.detached {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 30 * 1024 * 1024 else { throw CineError.invalid(localized("Выберите изображение до 30 МБ")) }
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1000, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { throw CineError.invalid(localized("Не удалось прочитать изображение")) }
            let rep = NSBitmapImageRep(cgImage: cg)
            guard let data = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.88]) else { throw CineError.invalid(localized("Не удалось сохранить постер")) }
            let path = "images/\(UUID()).jpg"; try data.write(to: directory.appendingPathComponent(path), options: .atomic); return path
        }.value
    }
}

