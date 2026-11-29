import Foundation
import CryptoKit

public enum AchievementDifficulty: String, Codable, CaseIterable, Sendable {
    case bronze, silver, gold, platinum
    public var title: String { switch self { case .bronze: localized("Бронза"); case .silver: localized("Серебро"); case .gold: localized("Золото"); case .platinum: localized("Платина") } }
    public var rank: Int { Self.allCases.firstIndex(of: self)! }
}
public enum GenreTheme: String, Codable, CaseIterable, Sendable {
    case action, adventure, animation, comedy, crime, drama, fantasy, horror, mystery, romance, scienceFiction, thriller
    public var title: String { localizedValue(sourceTitle) }
    var sourceTitle: String { switch self { case .action: "Боевик"; case .adventure: "Приключения"; case .animation: "Анимация"; case .comedy: "Комедия"; case .crime: "Криминал"; case .drama: "Драма"; case .fantasy: "Фэнтези"; case .horror: "Ужасы"; case .mystery: "Детектив"; case .romance: "Мелодрама"; case .scienceFiction: "Фантастика"; case .thriller: "Триллер" } }
    public var tmdbID: Int { switch self { case .action: 28; case .adventure: 12; case .animation: 16; case .comedy: 35; case .crime: 80; case .drama: 18; case .fantasy: 14; case .horror: 27; case .mystery: 9648; case .romance: 10749; case .scienceFiction: 878; case .thriller: 53 } }
    public func matches(_ movie: Movie) -> Bool {
        movie.genres.contains { $0.id == "tmdb:genre:\(tmdbID)" || $0.name.folded == sourceTitle.folded || $0.name.folded == rawValue.folded || self == .scienceFiction && $0.name.folded == "science fiction" }
    }
}

public enum AchievementCatalog {
    public static func expanded() -> [Achievement] {
        var definitions: [Achievement] = []
        func make(_ title: String, _ metric: Metric, _ target: Int, _ category: String, _ icon: String, _ tier: AchievementDifficulty, _ color: String = "amber", edit: (inout RuleCondition) -> Void = { _ in }) {
            var a = Achievement(title: title); a.id = SeedData.id(10000 + definitions.count); a.builtIn = true
            a.category = category; a.icon = icon; a.color = color; a.difficulty = tier
            var c = RuleCondition(metric: metric, target: target); edit(&c); a.conditions = [c]; a.detail = description(c, language: .russian)
            definitions.append(a)
        }
        func ladder(_ values: [Int], _ title: String, _ metric: Metric, _ category: String, _ icon: String, _ color: String = "amber", edit: (inout RuleCondition) -> Void = { _ in }) {
            for (i, value) in values.enumerated() { make("\(title) · \(metric == .minutes ? value / 60 : value)", metric, value, category, icon, AchievementDifficulty.allCases[min(3, i * 4 / max(1, values.count))], color, edit: edit) }
        }
        ladder([5, 20, 25, 75, 150, 250, 500, 750, 1000], "Истории в коллекции", .uniqueMovies, "Путь киномана", "film.stack")
        ladder([10, 25, 50, 100, 250, 500, 1000, 2000], "Билет в кино", .watches, "Путь киномана", "ticket")
        ladder([600, 1500, 3000, 6000, 15000, 30000, 60000], "Часов в других мирах", .minutes, "Путь киномана", "clock", "blue")
        ladder([1, 10, 25, 50, 100], "Вернуться к любимому", .rewatches, "Личный взгляд", "arrow.counterclockwise", "rose")
        ladder([3, 5, 15, 25, 40], "Кинопутешествие", .countries, "Кино без границ", "globe.europe.africa", "teal")
        ladder([5, 10, 25, 50, 100], "Авторские голоса", .directors, "Авторы и эпохи", "person.crop.rectangle", "purple")
        ladder([2, 3, 7, 9], "Сквозь десятилетия", .decades, "Авторы и эпохи", "clock.arrow.circlepath", "purple")
        ladder([3, 5, 10, 15], "Палитра жанров", .genres, "Жанровые миры", "square.stack.3d.up", "blue")
        ladder([3, 10, 15, 25], "Узнаваемый почерк", .directorMaximum, "Авторы и эпохи", "camera", "purple")
        for genre in GenreTheme.allCases {
            ladder([3, 10, 25], genre.sourceTitle, .uniqueMovies, "Жанровые миры", genre == .horror ? "moon.stars" : genre == .animation ? "sparkles" : "film", "teal", edit: { $0.genreTheme = genre })
        }
        ladder([5, 20, 30, 50], "Насыщенный месяц", .uniqueMovies, "Ритм и марафоны", "calendar", "teal", edit: { $0.period.kind = .bestMonth })
        ladder([7, 30, 100, 365], "Дни с кино", .watchDays, "Ритм и марафоны", "calendar.badge.checkmark", "blue")
        ladder([3, 7, 14, 30], "Кино каждый день", .longestStreak, "Ритм и марафоны", "flame", "rose")
        ladder([2, 3, 5], "Большой киновечер", .dayMaximum, "Ритм и марафоны", "popcorn", "rose")
        ladder([5, 20, 50], "Выходные в кино", .weekendWatches, "Ритм и марафоны", "sun.max")
        ladder([10, 25], "Малая форма", .uniqueMovies, "Форматы и открытия", "timer", "blue", edit: { $0.filter.maxRuntime = 40 })
        ladder([3, 10, 25], "Большое полотно", .uniqueMovies, "Форматы и открытия", "rectangle.expand.vertical", "purple", edit: { $0.filter.minRuntime = 180 })
        ladder([5, 15, 30], "Классика до 1980-го", .uniqueMovies, "Авторы и эпохи", "hourglass", "purple", edit: { $0.filter.maxYear = 1979 })
        for (start, end) in [(1980, 1999), (2000, 2009), (2010, 2019), (2020, 2029)] {
            ladder([5, 20], "Кино \(start)–\(end)", .uniqueMovies, "Авторы и эпохи", "film", "blue", edit: { $0.filter.minYear = start; $0.filter.maxYear = end })
        }
        ladder([5, 50, 100, 250], "Собственное мнение", .ratedMovies, "Личный взгляд", "star")
        ladder([5, 15, 30], "Сердце выбирает", .uniqueMovies, "Личный взгляд", "heart", "rose", edit: { $0.filter.favoriteOnly = true })
        ladder([5, 20], "Сильные впечатления", .uniqueMovies, "Личный взгляд", "star.circle", edit: { $0.filter.minRating = 18 })
        ladder([1, 3, 10, 25], "От начала до конца", .completedCollections, "Коллекции и франшизы", "checkmark.seal", "teal")
        ladder([1, 3, 10], "Франшиза целиком", .completedFranchises, "Коллекции и франшизы", "film.stack")
        make("Любопытство без границ", .countries, 5, "Особые маршруты", "globe", .silver, "teal")
        definitions[definitions.count - 1].conditions.append(RuleCondition(metric: .genres, target: 5))
        make("Куратор миров", .uniqueMovies, 50, "Особые маршруты", "trophy", .gold, "purple")
        definitions[definitions.count - 1].conditions += [RuleCondition(metric: .directors, target: 15), RuleCondition(metric: .countries, target: 10)]
        definitions[definitions.count - 2].detail = "Открыть кино пяти стран и пяти жанров."
        definitions[definitions.count - 1].detail = "50 фильмов, 15 режиссёров и 10 стран в вашей истории."
        for i in definitions.indices {
            let key = definitions[i].conditions.map(semanticKey).joined(separator: ";")
            definitions[i].id = stableID(key)
            for j in definitions[i].conditions.indices { definitions[i].conditions[j].id = stableID(key + "|condition|" + String(j)) }
        }
        return definitions
    }
    private static func semanticKey(_ c: RuleCondition) -> String {
        var fields: [String] = [c.metric.rawValue, String(c.target), c.period.kind.rawValue, c.genreTheme?.rawValue ?? ""]
        let numbers: [Int?] = [c.filter.minYear, c.filter.maxYear, c.filter.minRuntime, c.filter.maxRuntime, c.filter.minRating]
        fields += numbers.map { String($0 ?? 0) }; fields.append(String(c.filter.favoriteOnly))
        return fields.joined(separator: "|")
    }
    private static func stableID(_ key: String) -> UUID {
        let h = SHA256.hash(data: Data(("cinelist.achievements.v2|" + key).utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        let s = Array(h)
        return UUID(uuidString: String(s[0..<8]) + "-" + String(s[8..<12]) + "-" + String(s[12..<16]) + "-" + String(s[16..<20]) + "-" + String(s[20..<32]))!
    }
    static func description(_ condition: RuleCondition, language: InterfaceLanguage) -> String {
        let metric = condition.metric.title(in: language)
        var parts = [condition.metric == .minutes
            ? localized("Посвятить кино \(condition.target / 60) часов.", language: language)
            : localized("\(metric): \(condition.target).", language: language)]
        if let genre = condition.genreTheme {
            let name = localizedValue(genre.sourceTitle, language: language).lowercased()
            parts.append(localized("Жанр: \(name).", language: language))
        }
        if condition.period.kind == .bestMonth { parts.append(localized("В одном календарном месяце.", language: language)) }
        if let min = condition.filter.minYear { parts.append(localized("Фильмы от \(min) года.", language: language)) }
        if let max = condition.filter.maxYear { parts.append(localized("До \(max) года включительно.", language: language)) }
        if let min = condition.filter.minRuntime { parts.append(localized("От \(min) минут.", language: language)) }
        if let max = condition.filter.maxRuntime { parts.append(localized("До \(max) минут включительно.", language: language)) }
        if condition.filter.favoriteOnly { parts.append(localized("Из вашего избранного.", language: language)) }
        if condition.filter.minRating != nil { parts.append(localized("Ваша общая оценка не ниже 9.", language: language)) }
        return parts.joined(separator: " ")
    }
    @discardableResult public static func installMissing(into archive: inout Archive) -> Set<UUID> {
        let present = Set(archive.achievements.map(\.id))
        let additions = SeedData.achievements().filter { !present.contains($0.id) }
        archive.achievements.append(contentsOf: additions); return Set(additions.map(\.id))
    }
}

public extension Achievement {
    var displayTitle: String { displayTitle(in: .current) }
    var displayDetail: String { displayDetail(in: .current) }
    var displayCategory: String {
        if builtIn && category == "Исследуя кино" { return localized("Первые открытия") }
        return builtIn ? localizedValue(category) : category
    }

    func displayTitle(in language: InterfaceLanguage) -> String {
        builtIn ? localizedMilestoneTitle(title, language: language) : title
    }

    func displayDetail(in language: InterfaceLanguage) -> String {
        guard builtIn, language == .english else { return detail }
        if difficulty != nil, conditions.count == 1, let condition = conditions.first {
            return AchievementCatalog.description(condition, language: language)
        }
        return localizedValue(detail, language: language)
    }
}

extension Day {
    var utcDate: Date {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let parts = value.split(separator: "-").compactMap { Int($0) }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))!
    }
}
