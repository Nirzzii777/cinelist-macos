import Foundation

public enum TVStatus: String, Codable, CaseIterable, Sendable {
    case planned, watching, paused, completed, dropped
    public var title: String { switch self { case .planned: localized("В планах"); case .watching: localized("Смотрю"); case .paused: localized("На паузе"); case .completed: localized("Досмотрен"); case .dropped: localized("Брошен") } }
    public var icon: String { switch self { case .planned: "bookmark"; case .watching: "play.circle"; case .paused: "pause.circle"; case .completed: "checkmark.seal"; case .dropped: "stop.circle" } }
    public var color: String { switch self { case .planned: "blue"; case .watching: "teal"; case .paused: "amber"; case .completed: "teal"; case .dropped: "rose" } }
}
public struct TVEpisodeKey: Codable, Hashable, Comparable, Sendable, Identifiable {
    public var season: Int
    public var number: Int
    public var id: String { "\(season):\(number)" }
    public var label: String { String(format: "S%02dE%02d", season, number) }
    public init(season: Int, number: Int) { self.season = season; self.number = number }
    public static func < (a: Self, b: Self) -> Bool { a.season == b.season ? a.number < b.number : a.season < b.season }
}
public struct TVEpisode: Codable, Hashable, Sendable, Identifiable {
    public var key: TVEpisodeKey
    public var id: TVEpisodeKey { key }
    public var tmdbID: Int?
    public var title: String
    public var overview = ""
    public var airDate: Day?
    public var runtime: Int?
    public init(season: Int, number: Int, title: String = "", airDate: Day? = nil, runtime: Int? = nil) {
        key = TVEpisodeKey(season: season, number: number); self.title = title.isEmpty ? localized("Серия \(number)") : title; self.airDate = airDate; self.runtime = runtime
    }
}
public struct TVSeason: Codable, Hashable, Sendable, Identifiable {
    public var number: Int
    public var id: Int { number }
    public var name: String
    public var overview = ""
    public var airDate: Day?
    public var detailsLoaded = false
    public var episodes: [TVEpisode]
    public var title: String { name.isEmpty ? (number == 0 ? localized("Спецвыпуски") : localized("Сезон \(number)")) : name }
    public init(number: Int, count: Int = 0, name: String = "") {
        self.number = number; self.name = name
        episodes = (0..<max(0, min(count, 1000))).map { TVEpisode(season: number, number: $0 + 1) }
    }
}
public struct TVSeries: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var tmdbID: Int?
    public var title: String
    public var originalTitle = ""
    public var overview = ""
    public var firstAirDate: Day?
    public var lastAirDate: Day?
    public var typicalRuntime: Int?
    public var productionStatus = ""
    public var inProduction: Bool?
    public var nextEpisode: TVEpisode?
    public var seasons: [TVSeason] = []
    public var genres: [Facet] = []
    public var countries: [Facet] = []
    public var creators: [Facet] = []
    public var networks: [String] = []
    public var poster: String?
    public var remotePoster: String?
    public var rating: Int?
    public var tmdbRating: Double?
    public var favorite = false
    public var status: TVStatus = .planned
    public var overrides: Set<String> = []
    public var createdAt = Date()
    public var updatedAt = Date()
    public init(title: String = "") { self.title = title }
    public var episodes: [TVEpisode] { seasons.sorted { $0.number < $1.number }.flatMap { $0.episodes.sorted { $0.key < $1.key } } }
    public var regularEpisodes: [TVEpisode] { episodes.filter { $0.key.season > 0 } }
    public var ended: Bool { ["Ended", "Canceled"].contains(productionStatus) }
    public var subtitle: String { [firstAirDate.map { String($0.year) }, localized("Сезонов: \(seasons.filter { $0.number > 0 }.count)"), typicalRuntime.map { localized("~\($0) мин / серия") }].compactMap { $0 }.joined(separator: " · ") }
    public func canWatch(_ episode: TVEpisode, today: Day = .today) -> Bool {
        if let day = episode.airDate { return day <= today }
        if let start = seasons.first(where: { $0.number == episode.key.season })?.airDate, start > today { return false }
        if let firstAirDate, firstAirDate > today { return false }
        if episode.key.season > 0, let next = nextEpisode, let day = next.airDate, day > today, episode.key >= next.key { return false }
        return true
    }
}
public struct TVWatch: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var seriesID: UUID
    public var episode: TVEpisodeKey
    public var day: Day?
    public var note = ""
    public var createdAt = Date()
    public init(seriesID: UUID, episode: TVEpisodeKey, day: Day? = .today) { self.seriesID = seriesID; self.episode = episode; self.day = day }
}
public struct TVQueueEntry: Codable, Equatable, Identifiable, Sendable {
    public var seriesID: UUID
    public var id: UUID { seriesID }
    public var priority: Priority = .normal
    public var note = ""
    public var createdAt = Date()
    public init(seriesID: UUID, priority: Priority = .normal) { self.seriesID = seriesID; self.priority = priority }
}
public struct TVCollection: Codable, Equatable, Identifiable, Sendable {
    public var id = UUID()
    public var title: String
    public var detail = ""
    public var seriesIDs: [UUID] = []
    public var updatedAt = Date()
    public init(title: String = "") { self.title = title }
}
public struct TVAwardRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var firstOpened: Date
    public var notified: Bool
    public init(id: String, firstOpened: Date = Date(), notified: Bool = false) { self.id = id; self.firstOpened = firstOpened; self.notified = notified }
}
public struct TVArchive: Codable, Equatable, Sendable {
    public var format = "CINELIST-SERIES"
    public var schemaVersion = 1
    public var revision = 0
    public var series: [TVSeries] = []
    public var watches: [TVWatch] = []
    public var queue: [TVQueueEntry] = []
    public var collections: [TVCollection] = []
    public var records: [TVAwardRecord] = []
    public var settings = AppSettings()
    public init() {}
    @discardableResult public mutating func upsert(_ value: TVSeries) throws -> UUID {
        if let tmdb = value.tmdbID, let existing = series.first(where: { $0.tmdbID == tmdb && $0.id != value.id }) { return existing.id }
        var candidate = self
        if let i = candidate.series.firstIndex(where: { $0.id == value.id }) { candidate.series[i] = value } else { candidate.series.append(value) }
        try TVValidation.archive(candidate); self = candidate; return value.id
    }
    public mutating func removeSeries(_ id: UUID) {
        series.removeAll { $0.id == id }; watches.removeAll { $0.seriesID == id }; queue.removeAll { $0.seriesID == id }
        for i in collections.indices { collections[i].seriesIDs.removeAll { $0 == id } }
    }
    public mutating func setQueue(_ id: UUID, included: Bool, priority: Priority = .normal) throws {
        guard series.contains(where: { $0.id == id }) else { throw CineError.invalid(localized("Сериал не найден")) }
        if !included { queue.removeAll { $0.seriesID == id } }
        else if let i = queue.firstIndex(where: { $0.seriesID == id }) { queue[i].priority = priority }
        else { queue.append(TVQueueEntry(seriesID: id, priority: priority)) }
    }
    public mutating func markEpisode(_ id: UUID, key: TVEpisodeKey, day: Day? = .today, repeatWatch: Bool = false) throws {
        guard let i = series.firstIndex(where: { $0.id == id }), let episode = series[i].episodes.first(where: { $0.key == key }) else { throw CineError.invalid(localized("Серия не найдена")) }
        guard day == nil || day! <= .today, series[i].canWatch(episode) else { throw CineError.invalid(localized("Нельзя записать просмотр будущей серии или будущую дату")) }
        if !repeatWatch && watches.contains(where: { $0.seriesID == id && $0.episode == key }) { return }
        watches.append(TVWatch(seriesID: id, episode: key, day: day))
        updateStatus(i)
    }
    private mutating func updateStatus(_ i: Int) {
        let id = series[i].id
        if series[i].status == .planned { series[i].status = .watching; series[i].updatedAt = Date(); queue.removeAll { $0.seriesID == id } }
        let regular = series[i].regularEpisodes
        let seen = Set(watches.filter { $0.seriesID == id }.map(\.episode))
        if series[i].ended && !regular.isEmpty && regular.allSatisfy({ seen.contains($0.key) }) { series[i].status = .completed; series[i].updatedAt = Date() }
    }
    @discardableResult public mutating func markSeason(_ id: UUID, number: Int, day: Day? = nil, releasedOnly: Bool = false) throws -> Int {
        guard let show = series.first(where: { $0.id == id }), let season = show.seasons.first(where: { $0.number == number }) else { throw CineError.invalid(localized("Сезон не найден")) }
        guard day == nil || day! <= .today else { throw CineError.invalid(localized("Дата просмотра не может быть в будущем")) }
        let seen = Set(watches.filter { $0.seriesID == id }.map(\.episode))
        let eligible = season.episodes.filter { !seen.contains($0.key) && show.canWatch($0) && (!releasedOnly || $0.airDate.map { $0 <= .today } == true) }
        guard !eligible.isEmpty else { return 0 }
        var candidate = self
        candidate.watches += eligible.map { TVWatch(seriesID: id, episode: $0.key, day: day) }
        if let i = candidate.series.firstIndex(where: { $0.id == id }) { candidate.updateStatus(i) }
        self = candidate; return eligible.count
    }
    public mutating func unmarkEpisode(_ id: UUID, key: TVEpisodeKey) {
        watches.removeAll { $0.seriesID == id && $0.episode == key }
        if let i = series.firstIndex(where: { $0.id == id && $0.status == .completed }) { series[i].status = .watching }
    }
    public mutating func removeWatch(_ id: UUID) {
        guard let watch = watches.first(where: { $0.id == id }) else { return }
        watches.removeAll { $0.id == id }
        if !watches.contains(where: { $0.seriesID == watch.seriesID && $0.episode == watch.episode }), let i = series.firstIndex(where: { $0.id == watch.seriesID && $0.status == .completed }) { series[i].status = .watching }
    }
    public mutating func mergeMetadata(_ remote: TVSeries, into id: UUID) throws {
        guard let i = series.firstIndex(where: { $0.id == id }), series[i].tmdbID == remote.tmdbID else { throw CineError.invalid(localized("TMDB вернул другой сериал")) }
        let old = series[i]; var merged = old
        if !old.overrides.contains("title") { merged.title = remote.title }
        if !old.overrides.contains("originalTitle") { merged.originalTitle = remote.originalTitle }
        if !old.overrides.contains("overview") { merged.overview = remote.overview }
        if !old.overrides.contains("runtime") { merged.typicalRuntime = remote.typicalRuntime }
        if !old.overrides.contains("genres") { merged.genres = remote.genres }
        if !old.overrides.contains("poster") { merged.remotePoster = remote.remotePoster }
        if !old.overrides.contains("dates") { merged.firstAirDate = remote.firstAirDate; merged.lastAirDate = remote.lastAirDate }; merged.productionStatus = remote.productionStatus
        if old.overrides.contains("production") { merged.productionStatus = old.productionStatus; merged.inProduction = old.inProduction } else { merged.inProduction = remote.inProduction }
        merged.nextEpisode = remote.nextEpisode; merged.tmdbRating = remote.tmdbRating
        merged.countries = remote.countries; merged.creators = remote.creators; merged.networks = remote.networks
        for season in remote.seasons {
            if let j = merged.seasons.firstIndex(where: { $0.number == season.number }) {
                var retained = merged.seasons[j]
                let existing = Set(retained.episodes.map(\.key)), additions = season.episodes.filter { !existing.contains($0.key) }
                retained.episodes += additions
                if !additions.isEmpty { retained.detailsLoaded = false }
                if let next = remote.nextEpisode, let k = retained.episodes.firstIndex(where: { $0.key == next.key }) { retained.episodes[k] = next }
                retained.name = season.name; retained.airDate = season.airDate; retained.overview = season.overview; merged.seasons[j] = retained
            } else { merged.seasons.append(season) }
        }
        merged.updatedAt = Date(); var candidate = self; candidate.series[i] = merged; try TVValidation.archive(candidate); self = candidate
    }
    public mutating func mergeSeason(_ incoming: TVSeason, into id: UUID) throws {
        guard let i = series.firstIndex(where: { $0.id == id }), let j = series[i].seasons.firstIndex(where: { $0.number == incoming.number }) else { throw CineError.invalid(localized("Сезон не найден")) }
        var updated = incoming
        let newKeys = Set(incoming.episodes.map(\.key))
        // Never orphan an existing viewing when TMDB changes a season's composition.
        updated.episodes += series[i].seasons[j].episodes.filter { !newKeys.contains($0.key) }
        updated.episodes.sort { $0.key < $1.key }; var candidate = self; candidate.series[i].seasons[j] = updated; candidate.series[i].updatedAt = Date(); try TVValidation.archive(candidate); self = candidate
    }
}

public enum TVValidation {
    public static func archive(_ a: TVArchive) throws {
        guard a.format == "CINELIST-SERIES", a.schemaVersion == 1, a.revision >= 0 else { throw CineError.invalid(localized("Неподдерживаемый формат сериалов")) }
        func unique<T: Hashable>(_ values: [T]) -> Bool { Set(values).count == values.count }
        guard unique(a.series.map(\.id)), unique(a.series.compactMap(\.tmdbID)), unique(a.watches.map(\.id)), unique(a.queue.map(\.id)), unique(a.collections.map(\.id)), unique(a.records.map(\.id)) else { throw CineError.invalid(localized("В библиотеке сериалов обнаружены дубли")) }
        let byID = Dictionary(uniqueKeysWithValues: a.series.map { ($0.id, $0) })
        var episodes: [UUID: Set<TVEpisodeKey>] = [:]
        for show in a.series {
            guard !show.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, show.title.count <= 1000,
                  show.rating == nil || (2...20).contains(show.rating!), show.tmdbID == nil || show.tmdbID! > 0,
                  show.tmdbRating == nil || show.tmdbRating!.isFinite && (0...10).contains(show.tmdbRating!),
                  show.typicalRuntime == nil || (1...10000).contains(show.typicalRuntime!), unique(show.seasons.map(\.number)), show.seasons.count <= 300, show.seasons.reduce(0, { $0 + $1.episodes.count }) <= 50000 else { throw CineError.invalid(localized("Проверьте название, оценки и сезоны сериала (до 50 000 серий)")) }
            if let next = show.nextEpisode { guard next.key.season >= 0, next.key.number > 0, next.runtime == nil || (1...10000).contains(next.runtime!) else { throw CineError.invalid(localized("Некорректные сведения о следующей серии")) } }
            if let poster = show.poster { try Validation.imagePath(poster) }
            for season in show.seasons {
                guard season.number >= 0, season.number <= 10000, season.episodes.count <= 1000, unique(season.episodes.map(\.key)) else { throw CineError.invalid(localized("Некорректный состав сезона")) }
                for episode in season.episodes {
                    guard episode.key.season == season.number, episode.key.number > 0, episode.key.number <= 10000,
                          episode.runtime == nil || (1...10000).contains(episode.runtime!) else { throw CineError.invalid(localized("Проверьте номер и длительность серии")) }
                }
            }
            episodes[show.id] = Set(show.episodes.map(\.key))
        }
        for watch in a.watches {
            guard episodes[watch.seriesID]?.contains(watch.episode) == true, watch.day == nil || watch.day! <= .today else { throw CineError.invalid(localized("Просмотр ссылается на отсутствующую серию или будущую дату")) }
        }
        guard a.queue.allSatisfy({ byID[$0.seriesID] != nil }), a.collections.allSatisfy({ !$0.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && unique($0.seriesIDs) && $0.seriesIDs.allSatisfy { byID[$0] != nil } }), ["dark", "light", "system"].contains(a.settings.theme) else { throw CineError.invalid(localized("Проверьте очередь, подборки и настройки сериалов")) }
    }
}
