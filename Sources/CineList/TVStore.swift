import AppKit
import SwiftUI
import CineCore
import ImageIO

enum TVPage: String, CaseIterable, Identifiable {
    case home, library, watchlist, diary, collections, rankings, statistics, achievements
    var id: String { rawValue }
    var title: String { switch self { case .home: localized("Обзор"); case .library: localized("Библиотека"); case .watchlist: localized("Хочу посмотреть"); case .diary: localized("Дневник серий"); case .collections: localized("Подборки"); case .rankings: localized("Мои рейтинги"); case .statistics: localized("Статистика"); case .achievements: localized("Достижения") } }
    var icon: String { SectionPage(rawValue: rawValue)?.icon ?? "tv" }
}
enum TVSheet: Identifiable {
    case editor(TVSeries), search, settings, episode(UUID, TVEpisodeKey, Bool), editWatch(TVWatch), season(UUID), editSeason(UUID, Int), collection(TVCollection), award(String), tonight
    var id: String { switch self { case .editor(let s): "editor-\(s.id)"; case .editWatch(let w): "watch-edit-\(w.id)"; case .editSeason(let id, let n): "season-edit-\(id)-\(n)"; case .award(let id): "award-\(id)"; case .tonight: "tonight"; case .search: "search"; case .settings: "settings"; case .episode(let id, let key, let repeatWatch): "watch-\(id)-\(key.id)-\(repeatWatch)"; case .season(let id): "season-\(id)"; case .collection(let c): "collection-\(c.id)" } }
}
@MainActor final class TVStore: ObservableObject {
    @Published private(set) var data = TVSnapshot.calculate(TVArchive())
    @Published private(set) var repository: TVRepository?
    @Published var loading = false
    @Published var saving = false
    @Published var error: String?
    @Published var startupError: String?
    @Published var toast: String?
    @Published var page: TVPage = .home
    @Published var selected: UUID?
    @Published var sheet: TVSheet?
    @Published var search = ""
    @Published var status: TVStatus?
    @Published var favoritesOnly = false
    @Published var sort = "recent"
    @Published var focusRequest = 0
    @Published var celebration: [TVAward] = []
    private var openGeneration = 0
    private var toastTask: Task<Void, Never>?
    private var celebrationTask: Task<Void, Never>?
    var archive: TVArchive { data.archive }
    var directory: URL { repository?.directory ?? URL(fileURLWithPath: NSTemporaryDirectory()) }
    var colorScheme: ColorScheme? { archive.settings.theme == "dark" ? .dark : archive.settings.theme == "light" ? .light : nil }
    func open(root: URL, library: String) async {
        let directory = root.appendingPathComponent(library).appendingPathComponent("Series", isDirectory: true)
        guard !saving, repository?.directory != directory || startupError != nil else { return }
        let seedLanguage = InterfaceLanguage.current
        openGeneration += 1; let generation = openGeneration; loading = true; startupError = nil
        if repository?.directory != directory { repository = nil; data = TVSnapshot.calculate(TVArchive()); selected = nil }
        do {
            let result = try await Task.detached(priority: .userInitiated) { () -> (TVRepository, TVSnapshot) in
                let repository = try TVRepository(directory: directory)
                if try !repository.hasStoredContent() {
                    try Task.checkCancellation()
                    try repository.save(library == "Demo" ? TVSeed.demo(language: seedLanguage) : TVArchive())
                }
                return (repository, TVSnapshot.calculate(try repository.load()))
            }.value
            guard generation == openGeneration else { return }
            repository = result.0; data = result.1; selected = nil; search = ""; status = nil; favoritesOnly = false
        } catch { if generation == openGeneration { startupError = error.localizedDescription } }
        if generation == openGeneration { loading = false }
    }
    @discardableResult func commit(_ message: String = localized("Сохранено"), _ change: @escaping (inout TVArchive) throws -> Void) async -> Bool {
        guard !saving, !loading, let repository else { return false }; saving = true
        do {
            var candidate = archive; try change(&candidate)
            if candidate == archive { saving = false; return true }
            candidate.revision += 1; let input = candidate, previous = data
            let (snapshot, awards) = try await Task.detached(priority: .userInitiated) { () -> (TVSnapshot, [TVAward]) in
                var snapshot = TVSnapshot.calculate(input, previous: previous)
                let earned = TVSnapshot.reconcile(&snapshot.archive, snapshot: snapshot, notified: true)
                try repository.save(snapshot.archive); return (snapshot, earned)
            }.value
            data = snapshot; saving = false
            if !awards.isEmpty && snapshot.archive.settings.congratulations { showAwards(awards) }
            else if !message.isEmpty { announce(message) }
            return true
        } catch { saving = false; self.error = error.localizedDescription; return false }
    }
    func update(_ message: String = localized("Сохранено"), _ change: @escaping (inout TVArchive) throws -> Void) { Task { await commit(message, change) } }
    func announce(_ value: String) { toastTask?.cancel(); toast = value; toastTask = Task { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { toast = nil } } }
    func showAwards(_ awards: [TVAward]) { celebrationTask?.cancel(); celebration = awards; celebrationTask = Task { try? await Task.sleep(for: .seconds(8)); if !Task.isCancelled { celebration = [] } } }
    func show(_ id: UUID) { selected = id }
    func markNext(_ id: UUID) { if let next = data.progress[id]?.next { sheet = .episode(id, next.key, false) } }
    func favorite(_ id: UUID) { update("") { if let i = $0.series.firstIndex(where: { $0.id == id }) { $0.series[i].favorite.toggle() } } }
    func queued(_ id: UUID) { update { archive in try archive.setQueue(id, included: !archive.queue.contains(where: { $0.seriesID == id })) } }
    func exportBackup() {
        let panel = NSSavePanel(); panel.nameFieldStringValue = "CINELIST-Series-\(Day.today.value).cinelist-series"; panel.title = localized("Резервная копия сериалов")
        guard panel.runModal() == .OK, let url = panel.url else { return }; let archive = archive, directory = directory
        Task { do { try await Task.detached { try TVBackup.encode(archive, directory: directory).write(to: url, options: .atomic) }.value; announce(localized("Копия сериалов создана")) } catch { self.error = error.localizedDescription } }
    }
    func chooseBackup() async -> TVBackupEnvelope? {
        let panel = NSOpenPanel(); panel.title = localized("Выберите копию сериалов .cinelist-series"); panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }
        do { return try await Task.detached { let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? Int.max; guard size <= BackupService.maximumSize else { throw CineError.invalid(localized("Копия превышает 250 МБ")) }; return try TVBackup.decode(Data(contentsOf: url)) }.value }
        catch { self.error = error.localizedDescription; return nil }
    }
    func restore(_ backup: TVBackupEnvelope) async -> Bool {
        guard !saving, let repository else { return false }; saving = true
        do {
            let data = try await Task.detached { try TVBackup.restore(backup, into: repository); return TVSnapshot.calculate(try repository.load()) }.value
            self.data = data; selected = nil; saving = false; announce(localized("Библиотека сериалов восстановлена")); return true
        } catch { saving = false; self.error = error.localizedDescription; return false }
    }
    func importPoster() async throws -> String? {
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.jpeg, .png, .heic, .tiff]; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return nil }; let directory = directory
        return try await Task.detached {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 30 * 1024 * 1024, let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1000, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { throw CineError.invalid(localized("Выберите изображение до 30 МБ")) }
            guard let data = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.88]) else { throw CineError.invalid(localized("Не удалось подготовить постер")) }
            let path = "images/\(UUID()).jpg"; try data.write(to: directory.appendingPathComponent(path), options: .atomic); return path
        }.value
    }
}
