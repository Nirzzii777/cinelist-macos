import Foundation

public enum CineError: LocalizedError {
    case invalid(String), storage(String), network(String)
    public var errorDescription: String? {
        switch self { case .invalid(let s), .storage(let s), .network(let s): return s }
    }
}

public struct Day: Codable, Hashable, Comparable, Sendable, CustomStringConvertible {
    public let value: String
    public init(_ value: String) throws {
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard value.count == 10, parts.count == 3, String(format: "%04d-%02d-%02d", parts[0], parts[1], parts[2]) == value, (1...9999).contains(parts[0]),
              (1...12).contains(parts[1]), (1...31).contains(parts[2]) else { throw CineError.invalid(localized("Некорректная дата")) }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let c = DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)
        guard let date = calendar.date(from: c), calendar.component(.month, from: date) == parts[1],
              calendar.component(.day, from: date) == parts[2] else { throw CineError.invalid(localized("Такого календарного дня нет")) }
        self.value = value
    }
    public init(date: Date, timeZone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        value = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    public static var today: Day { Day(date: Date()) }
    public var year: Int { Int(value.prefix(4))! }
    public var month: String { String(value.prefix(7)) }
    public var description: String { value }
    public var display: String {
        let parts = value.split(separator: "-")
        if InterfaceLanguage.current == .english { return "\(parts[1])/\(parts[2])/\(parts[0])" }
        return "\(parts[2]).\(parts[1]).\(parts[0])"
    }
    public var date: Date {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = .current
        let p = value.split(separator: "-").compactMap { Int($0) }
        return cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))!
    }
    public static func < (lhs: Day, rhs: Day) -> Bool { lhs.value < rhs.value }
    public init(from decoder: Decoder) throws { try self.init(decoder.singleValueContainer().decode(String.self)) }
    public func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(value) }
}

public enum Rating {
    public static func parse(_ text: String) throws -> Int? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { return nil }
        guard let value = Double(text.replacingOccurrences(of: ",", with: ".")), value.isFinite,
              (1...10).contains(value), (value * 2).rounded() == value * 2 else {
            throw CineError.invalid(localized("Оценка — от 1 до 10 с шагом 0,5"))
        }
        return Int(value * 2)
    }
    public static func text(_ halves: Int?) -> String {
        guard let halves else { return "—" }
        guard !halves.isMultiple(of: 2) else { return String(halves / 2) }
        let separator = InterfaceLanguage.current == .english ? "." : ","
        return "\(halves / 2)\(separator)5"
    }
}

public struct Facet: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var color: String?
    public init(id: String, name: String) { self.id = id; self.name = name }
    public static func local(_ name: String, kind: String) -> Facet {
        let clean = name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return Facet(id: kind == "director" ? "local:\(UUID())" : "\(kind):\(clean.folded)", name: clean)
    }
}

public extension String {
    var folded: String { folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "ru_RU")).trimmingCharacters(in: .whitespacesAndNewlines) }
}

public struct Movie: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var tmdbID: Int?
    public var tmdbCollection: TMDBCollectionReference?
    public var title = ""
    public var originalTitle = ""
    public var year: Int?
    public var runtime: Int?
    public var overview = ""
    public var poster: String?
    public var remotePoster: String?
    public var genres: [Facet] = []
    public var countries: [Facet] = []
    public var directors: [Facet] = []
    public var tags: [Facet] = []
    public var rating: Int?
    public var tmdbRating: Double?
    public var favorite = false
    public var overrides: Set<String> = []
    public var createdAt = Date()
    public var updatedAt = Date()
    public init(title: String = "") { self.title = title }
    public mutating func setPersonalRating(_ rating: Int?) { self.rating = rating }
    public var subtitle: String { [year.map(String.init), runtime.map { localized("\($0) мин") }].compactMap { $0 }.joined(separator: " · ") }
}

public struct WatchEvent: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var movieID: UUID
    public var day: Day?
    public var rating: Int?
    public var note = ""
    public var createdAt = Date()
    public var updatedAt = Date()
    public init(movieID: UUID, day: Day?, rating: Int? = nil, note: String = "") {
        self.movieID = movieID; self.day = day; self.rating = rating; self.note = note
    }
}

public enum Priority: Int, Codable, CaseIterable, Sendable {
    case low = 0, normal = 1, high = 2
    public var title: String { switch self { case .low: localized("Низкий"); case .normal: localized("Обычный"); case .high: localized("Высокий") } }
}
public struct WatchlistEntry: Codable, Hashable, Identifiable, Sendable {
    public var movieID: UUID
    public var priority: Priority = .normal
    public var note = ""
    public var createdAt = Date()
    public var id: UUID { movieID }
    public init(movieID: UUID, priority: Priority = .normal, note: String = "") { self.movieID = movieID; self.priority = priority; self.note = note }
}
public struct CollectionEntry: Codable, Hashable, Identifiable, Sendable {
    public var movieID: UUID
    public var note = ""
    public var id: UUID { movieID }
    public init(movieID: UUID, note: String = "") { self.movieID = movieID; self.note = note }
}
public struct FilmCollection: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var title = ""
    public var detail = ""
    public var isRanking = false
    public var entries: [CollectionEntry] = []
    public var cover: String?
    public var kind: CollectionKind?
    public var tmdbCollectionID: Int?
    public var remoteCover: String?
    public var createdAt = Date()
    public var updatedAt = Date()
    public init(title: String = "", isRanking: Bool = false) { self.title = title; self.isRanking = isRanking }
    public var isFranchise: Bool { !isRanking && (kind == .franchise || tmdbCollectionID != nil) }
}

public enum CollectionKind: String, Codable, CaseIterable, Sendable {
    case collection, franchise
    public var title: String { self == .franchise ? localized("Франшиза") : localized("Подборка") }
}

public struct MovieFilter: Codable, Hashable, Sendable {
    public var genres: Set<String> = []
    public var countries: Set<String> = []
    public var directors: Set<String> = []
    public var tags: Set<String> = []
    public var collectionID: UUID?
    public var minYear: Int?
    public var maxYear: Int?
    public var minRuntime: Int?
    public var maxRuntime: Int?
    public var minRating: Int?
    public var maxRating: Int?
    public var favoriteOnly = false
    public var unratedOnly = false
    public var watched: Bool?
    public init() {}
    public var isEmpty: Bool { self == MovieFilter() }
    public func matches(_ movie: Movie, in archive: Archive) -> Bool {
        matchesMetadata(movie)
            && (watched == nil || archive.isWatched(movie.id) == watched!)
            && (collectionID == nil || archive.collections.first(where: { $0.id == collectionID })?.entries.contains(where: { $0.movieID == movie.id }) == true)
    }
    public func matches(_ movie: Movie, index: ArchiveIndex) -> Bool {
        matchesMetadata(movie)
            && (watched == nil || index.watched.contains(movie.id) == watched!)
            && (collectionID == nil || index.collectionMovies[collectionID!]?.contains(movie.id) == true)
    }
    private func matchesMetadata(_ movie: Movie) -> Bool {
        func intersects(_ selected: Set<String>, _ values: [Facet]) -> Bool { selected.isEmpty || values.contains { selected.contains($0.id) } }
        func range(_ value: Int?, _ min: Int?, _ max: Int?) -> Bool {
            guard min != nil || max != nil else { return true }
            guard let value else { return false }
            return (min == nil || value >= min!) && (max == nil || value <= max!)
        }
        return intersects(genres, movie.genres) && intersects(countries, movie.countries)
            && intersects(directors, movie.directors) && intersects(tags, movie.tags)
            && range(movie.year, minYear, maxYear) && range(movie.runtime, minRuntime, maxRuntime)
            && range(movie.rating, minRating, maxRating) && (!favoriteOnly || movie.favorite)
            && (!unratedOnly || movie.rating == nil)
    }
}

public enum Metric: String, Codable, CaseIterable, Sendable {
    case uniqueMovies, watches, rewatches, minutes, countries, directors, genres, decades, ratedMovies, collectionComplete, directorMaximum
    case watchDays, longestStreak, dayMaximum, weekendWatches, completedCollections, completedFranchises
    public var title: String { title(in: .current) }
    func title(in language: InterfaceLanguage) -> String {
        switch self {
        case .uniqueMovies: localized("Уникальные фильмы", language: language); case .watches: localized("Все просмотры", language: language); case .rewatches: localized("Повторные просмотры", language: language)
        case .minutes: localized("Время просмотра, минуты", language: language); case .countries: localized("Разные страны", language: language); case .directors: localized("Разные режиссёры", language: language)
        case .genres: localized("Разные жанры", language: language); case .decades: localized("Разные десятилетия", language: language); case .ratedMovies: localized("Фильмы с моей оценкой", language: language)
        case .collectionComplete: localized("Вся коллекция", language: language); case .directorMaximum: localized("Фильмы одного режиссёра", language: language)
        case .watchDays: localized("Дни с просмотром", language: language); case .longestStreak: localized("Дни подряд", language: language); case .dayMaximum: localized("Сеансы за один день", language: language)
        case .weekendWatches: localized("Сеансы в выходные", language: language); case .completedCollections: localized("Завершённые коллекции", language: language); case .completedFranchises: localized("Завершённые франшизы", language: language)
        }
    }
}
public enum PeriodKind: String, Codable, CaseIterable, Sendable {
    case allTime, sinceCreation, dates, year, bestMonth
    public var title: String {
        switch self { case .allTime: localized("За всё время"); case .sinceCreation: localized("С создания достижения"); case .dates: localized("Между датами"); case .year: localized("Календарный год"); case .bestMonth: localized("Лучший календарный месяц") }
    }
}
public struct Period: Codable, Hashable, Sendable {
    public var kind: PeriodKind = .allTime
    public var start: Day = .today
    public var end: Day = .today
    public var year = Day.today.year
    public init() {}
    public func contains(_ day: Day?, created: Date) -> Bool {
        if kind == .allTime { return true }
        guard let day else { return false }
        switch kind {
        case .allTime, .bestMonth: return true
        case .sinceCreation: return day >= Day(date: created)
        case .dates: return day >= start && day <= end
        case .year: return day.year == year
        }
    }
}
public struct RuleCondition: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var metric: Metric = .uniqueMovies
    public var target = 10
    public var filter = MovieFilter()
    public var period = Period()
    public var collectionID: UUID?
    public var genreTheme: GenreTheme?
    public init(metric: Metric = .uniqueMovies, target: Int = 10) { self.metric = metric; self.target = target }
}
public enum RuleMode: String, Codable, CaseIterable, Sendable { case all, any
    public var title: String { self == .all ? localized("Выполнить все (AND)") : localized("Хотя бы одно (OR)") }
}
public struct Achievement: Codable, Hashable, Identifiable, Sendable {
    public var id = UUID()
    public var title = ""
    public var detail = ""
    public var icon = "star.circle"
    public var color = "amber"
    public var category = localized("Мои достижения")
    public var builtIn = false
    public var difficulty: AchievementDifficulty?
    public var enabled = true
    public var conditions = [RuleCondition()]
    public var mode: RuleMode = .all
    public var ruleVersion = 1
    public var createdAt = Date()
    public var updatedAt = Date()
    public init(title: String = "") { self.title = title }
}
public struct AchievementRecord: Codable, Equatable, Identifiable, Sendable {
    public var achievementID: UUID
    public var ruleVersion: Int
    public var firstObserved: Date
    public var notified: Bool
    public var id: String { "\(achievementID):\(ruleVersion)" }
}
public struct AppSettings: Codable, Equatable, Sendable {
    public var theme = "dark"
    public var libraryTable = false
    public var cardSize = 170
    public var congratulations = true
    public init() {}
}
public struct Archive: Codable, Equatable, Sendable {
    public var schemaVersion = 4
    public var revision = 0
    public var movies: [Movie] = []
    public var events: [WatchEvent] = []
    public var watchlist: [WatchlistEntry] = []
    public var collections: [FilmCollection] = []
    public var achievements: [Achievement] = []
    public var records: [AchievementRecord] = []
    public var plotRecaps: [MoviePlotRecap]?
    public var settings = AppSettings()
    public init() {}
    public func movie(_ id: UUID) -> Movie? { movies.first { $0.id == id } }
    public func isWatched(_ id: UUID) -> Bool { events.contains { $0.movieID == id } }
    public var watchedIDs: Set<UUID> { Set(events.map(\.movieID)) }
    public mutating func removeMovie(_ id: UUID) {
        movies.removeAll { $0.id == id }; events.removeAll { $0.movieID == id }; watchlist.removeAll { $0.movieID == id }
        removePlotRecap(id)
        for i in collections.indices { collections[i].entries.removeAll { $0.movieID == id } }
    }
    @discardableResult public mutating func upsertMovie(_ movie: Movie) throws -> UUID {
        if let tmdb = movie.tmdbID, let existing = movies.first(where: { $0.tmdbID == tmdb && $0.id != movie.id }) { return existing.id }
        if let i = movies.firstIndex(where: { $0.id == movie.id }) { movies[i] = movie } else { movies.append(movie) }
        return movie.id
    }
    public mutating func saveWatch(_ event: WatchEvent, updateRating: Bool, removeFromQueue: Bool) throws {
        guard let i = movies.firstIndex(where: { $0.id == event.movieID }) else { throw CineError.invalid(localized("Фильм не найден")) }
        if let day = event.day, day > .today { throw CineError.invalid(localized("Дата просмотра не может быть в будущем")) }
        if let n = events.firstIndex(where: { $0.id == event.id }) { events[n] = event } else { events.append(event) }
        if updateRating { movies[i].setPersonalRating(event.rating); movies[i].updatedAt = Date() }
        if removeFromQueue { watchlist.removeAll { $0.movieID == event.movieID } }
    }
}
