import Foundation

public enum MovieSort: String, CaseIterable, Sendable {
    case added, title, year, lastWatch, rating
    public var title: String { switch self { case .added: localized("Недавно добавлены"); case .title: localized("По названию"); case .year: localized("По году выхода"); case .lastWatch: localized("Последний просмотр"); case .rating: localized("По моей оценке") } }
}
public enum LibraryQuery {
    public static func movies(in archive: Archive, search: String = "", filter: MovieFilter = MovieFilter(), sort: MovieSort = .added, index supplied: ArchiveIndex? = nil) -> [Movie] {
        let search = search.folded
        let index = supplied ?? ArchiveIndex(archive)
        return archive.movies.filter { m in
            filter.matches(m, index: index)
            && (search.isEmpty || index.searchable[m.id]?.contains(where: { $0.contains(search) }) == true)
        }.sorted { a, b in
            switch sort {
            case .added: if a.createdAt != b.createdAt { return a.createdAt > b.createdAt }
            case .title: break
            case .year: if a.year != b.year { return optionalDescending(a.year, b.year) }
            case .rating: if a.rating != b.rating { return optionalDescending(a.rating, b.rating) }
            case .lastWatch: if index.lastWatch[a.id] != index.lastWatch[b.id] { return optionalDescending(index.lastWatch[a.id], index.lastWatch[b.id]) }
            }
            let at = index.foldedTitles[a.id]!, bt = index.foldedTitles[b.id]!
            if at != bt { return at < bt }
            return a.id.uuidString < b.id.uuidString
        }
    }
    private static func optionalDescending<T: Comparable>(_ a: T?, _ b: T?) -> Bool {
        guard let a else { return false }; guard let b else { return true }; return a > b
    }
    public static func ranking(_ archive: Archive, releaseYear: Int? = nil, watchedYear: Int? = nil, genre: String? = nil, index supplied: ArchiveIndex? = nil) -> [Movie] {
        let index = supplied ?? ArchiveIndex(archive)
        let eligible = watchedYear.map { index.watchedByYear[$0] ?? [] } ?? index.watched
        return archive.movies.filter { eligible.contains($0.id) && $0.rating != nil && (releaseYear == nil || $0.year == releaseYear) && (genre == nil || $0.genres.contains { $0.id == genre }) }
            .sorted { a, b in
                if a.rating != b.rating { return a.rating! > b.rating! }
                let at = index.foldedTitles[a.id]!, bt = index.foldedTitles[b.id]!
                if at != bt { return at < bt }
                return a.id.uuidString < b.id.uuidString
            }
    }
    public static func tonight(_ archive: Archive, genre: String? = nil, maxRuntime: Int? = nil, priority: Priority? = nil, allowRewatches: Bool = false, index: ArchiveIndex? = nil) -> [Movie] {
        let watched = index?.watched ?? archive.watchedIDs
        let queued = Dictionary(uniqueKeysWithValues: archive.watchlist.map { ($0.movieID, $0) })
        return archive.movies.filter { m in
            guard let q = queued[m.id] else { return false }
            return (allowRewatches || !watched.contains(m.id)) && (priority == nil || q.priority == priority)
                && (genre == nil || m.genres.contains { $0.id == genre }) && (maxRuntime == nil || (m.runtime != nil && m.runtime! <= maxRuntime!))
        }.sorted { a, b in
            let qa = queued[a.id]!, qb = queued[b.id]!
            if qa.priority != qb.priority { return qa.priority.rawValue > qb.priority.rawValue }
            if qa.createdAt != qb.createdAt { return qa.createdAt < qb.createdAt }
            return a.id.uuidString < b.id.uuidString
        }
    }
}

public struct CountBucket: Identifiable, Equatable, Sendable {
    public var name: String
    public var count: Int
    public var id: String { name }
}
public struct Statistics: Equatable, Sendable {
    public var uniqueMovies: Int
    public var watches: Int
    public var rewatches: Int
    public var averageRating: Double?
    public var unratedMovies: Int
    public var knownMinutes: Int
    public var unknownRuntimeEvents: Int
    public var undatedEvents: Int
    public var months: [CountBucket]
    public var years: [CountBucket]
    public var ratings: [CountBucket]
    public var genres: [CountBucket]
    public var countries: [CountBucket]
    public var directors: [CountBucket]
    public static func calculate(_ archive: Archive, period: Period = Period()) -> Statistics {
        let events = archive.events.filter { period.contains($0.day, created: .distantPast) }
        let ids = Set(events.map(\.movieID))
        let movies = archive.movies.filter { ids.contains($0.id) }
        let byID = Dictionary(uniqueKeysWithValues: movies.map { ($0.id, $0) })
        let scores = movies.compactMap(\.rating)
        func buckets(_ keys: [String]) -> [CountBucket] {
            Dictionary(keys.map { ($0, 1) }, uniquingKeysWith: +).map { CountBucket(name: $0.key, count: $0.value) }
                .sorted { $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count }
        }
        return Statistics(uniqueMovies: movies.count, watches: events.count, rewatches: max(0, events.count - movies.count),
                          averageRating: scores.isEmpty ? nil : Double(scores.reduce(0, +)) / Double(scores.count) / 2,
                          unratedMovies: movies.count - scores.count,
                          knownMinutes: events.reduce(0) { $0 + (byID[$1.movieID]?.runtime ?? 0) },
                          unknownRuntimeEvents: events.filter { byID[$0.movieID]?.runtime == nil }.count,
                          undatedEvents: archive.events.filter { $0.day == nil }.count,
                          months: buckets(events.compactMap { $0.day?.month }).sorted { $0.name < $1.name },
                          years: buckets(events.compactMap { $0.day.map { String($0.year) } }).sorted { $0.name < $1.name },
                          ratings: buckets(scores.map { Rating.text($0) }),
                          genres: buckets(movies.flatMap { Set($0.genres.map(\.name)) }),
                          countries: buckets(movies.flatMap { Set($0.countries.map(\.name)) }),
                          directors: buckets(movies.flatMap { Set($0.directors.map { "\($0.name) [\($0.id)]" }) }).map { bucket in
                              CountBucket(name: String(bucket.name.split(separator: "[").first ?? "").trimmingCharacters(in: .whitespaces), count: bucket.count)
                          })
    }
}

public struct ConditionResult: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var value: Int
    public var target: Int
    public var needsSetup: String?
    public var movieIDs: [UUID]
    public var completed: Bool { needsSetup == nil && target > 0 && value >= target }
    public var fraction: Double { target > 0 ? min(1, Double(value) / Double(target)) : 0 }
}
public struct AchievementResult: Identifiable, Equatable, Sendable {
    public var id: UUID
    public var conditions: [ConditionResult]
    public var completed: Bool
    public var needsSetup: Bool { conditions.contains { $0.needsSetup != nil } }
}
private struct RuleFactKey: Hashable {
    var metric: Metric
    var filter: MovieFilter
    var period: Period
    var collectionID: UUID?
    var theme: GenreTheme?
    var since: Day?
}
private struct RuleFact { var value: Int; var issue: String?; var movieIDs: [UUID] }
private final class RuleFacts { var values: [RuleFactKey: RuleFact] = [:] }
public enum RuleEngine {
    public static func evaluateAll(in archive: Archive, index supplied: ArchiveIndex? = nil) -> [AchievementResult] {
        let index = supplied ?? ArchiveIndex(archive, includeSearch: false)
        let facts = RuleFacts()
        return archive.achievements.map { evaluate($0, in: archive, index: index, facts: facts) }
    }
    public static func evaluate(_ definition: Achievement, in archive: Archive, index supplied: ArchiveIndex? = nil) -> AchievementResult {
        evaluate(definition, in: archive, index: supplied ?? ArchiveIndex(archive, includeSearch: false), facts: RuleFacts())
    }
    private static func evaluate(_ definition: Achievement, in archive: Archive, index: ArchiveIndex, facts: RuleFacts) -> AchievementResult {
        let movies = index.movies
        let conditions = definition.conditions.map { c -> ConditionResult in
            let key = RuleFactKey(metric: c.metric, filter: c.filter, period: c.period, collectionID: c.collectionID, theme: c.genreTheme, since: c.period.kind == .sinceCreation ? Day(date: definition.createdAt) : nil)
            if let fact = facts.values[key] {
                let target = c.metric == .collectionComplete ? c.collectionID.flatMap { index.collections[$0]?.entries.count } ?? 0 : c.target
                return ConditionResult(id: c.id, value: fact.value, target: target, needsSetup: fact.issue, movieIDs: fact.movieIDs)
            }
            var issue: String?
            let filterIDs: [(Set<String>, [String: Facet])] = [
                (c.filter.genres, index.genres), (c.filter.countries, index.countries),
                (c.filter.directors, index.directors), (c.filter.tags, index.tags)
            ]
            if filterIDs.contains(where: { selected, known in selected.contains { known[$0] == nil } }) { issue = localized("Источник фильтра удалён. Настройте условие.") }
            if let id = c.filter.collectionID, index.collections[id] == nil { issue = localized("Коллекция фильтра удалена") }
            let collection = c.collectionID.flatMap { index.collections[$0] }
            if c.metric == .collectionComplete && collection == nil { issue = localized("Выберите существующую коллекцию") }
            let matching: Set<UUID>? = c.filter.isEmpty && c.genreTheme == nil ? nil : Set(archive.movies.filter { c.filter.matches($0, index: index) && (c.genreTheme == nil || c.genreTheme!.matches($0)) }.map(\.id))
            let since = c.period.kind == .sinceCreation ? Day(date: definition.createdAt) : nil
            let events = archive.events.filter { e in
                guard movies[e.movieID] != nil, matching == nil || matching!.contains(e.movieID) else { return false }
                if let since { return e.day.map { $0 >= since } ?? false }
                return c.period.contains(e.day, created: definition.createdAt)
            }
            func count(_ selected: [WatchEvent]) -> Int {
                let ids = Set(selected.map(\.movieID))
                let selectedMovies = ids.compactMap { movies[$0] }
                switch c.metric {
                case .uniqueMovies: return ids.count
                case .watches: return selected.count
                case .rewatches: return max(0, selected.count - ids.count)
                case .minutes: return selected.reduce(0) { $0 + (movies[$1.movieID]?.runtime ?? 0) }
                case .countries: return Set(selectedMovies.flatMap { $0.countries.map(\.id) }).count
                case .directors: return Set(selectedMovies.flatMap { $0.directors.map(\.id) }).count
                case .genres: return Set(selectedMovies.flatMap { $0.genres.map(\.id) }).count
                case .decades: return Set(selectedMovies.compactMap { $0.year.map { $0 / 10 } }).count
                case .ratedMovies: return selectedMovies.filter { $0.rating != nil }.count
                case .collectionComplete: return collection?.entries.filter { ids.contains($0.movieID) }.count ?? 0
                case .watchDays: return Set(selected.compactMap(\.day)).count
                case .dayMaximum: return Dictionary(grouping: selected.compactMap(\.day), by: { $0 }).values.map(\.count).max() ?? 0
                case .weekendWatches:
                    var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 0)!
                    return selected.filter { event in event.day.map { [1, 7].contains(calendar.component(.weekday, from: $0.utcDate)) } ?? false }.count
                case .longestStreak:
                    let dates = Set(selected.compactMap(\.day)).sorted()
                    var best = 0, run = 0, previous: Date?
                    for day in dates {
                        let date = day.utcDate
                        run = previous.map { abs(date.timeIntervalSince($0) - 86400) < 1 } == true ? run + 1 : 1
                        best = max(best, run); previous = date
                    }
                    return best
                case .completedCollections, .completedFranchises:
                    return archive.collections.filter { collection in
                        !collection.isRanking && (c.metric != .completedFranchises || collection.isFranchise)
                            && !collection.entries.isEmpty && collection.entries.allSatisfy { ids.contains($0.movieID) }
                    }.count
                case .directorMaximum:
                    var counts: [String: Int] = [:]
                    for m in selectedMovies { for d in Set(m.directors.map(\.id)) { counts[d, default: 0] += 1 } }
                    return counts.values.max() ?? 0
                }
            }
            let value: Int
            if c.period.kind == .bestMonth {
                let groups = Dictionary(grouping: events.filter { $0.day != nil }, by: { $0.day!.month })
                value = groups.values.map(count).max() ?? 0
            } else { value = count(events) }
            let target = c.metric == .collectionComplete ? (collection?.entries.count ?? 0) : c.target
            if c.metric == .collectionComplete && target == 0 && issue == nil { issue = localized("В коллекции пока нет фильмов") }
            let selectedIDs = Set(events.map(\.movieID))
            let movieIDs = index.orderedMovieIDs.filter { selectedIDs.contains($0) }
            facts.values[key] = RuleFact(value: value, issue: issue, movieIDs: movieIDs)
            return ConditionResult(id: c.id, value: value, target: target, needsSetup: issue, movieIDs: movieIDs)
        }
        let complete = !conditions.isEmpty && !conditions.contains { $0.needsSetup != nil }
            && (definition.mode == .all ? conditions.allSatisfy(\.completed) : conditions.contains(where: \.completed))
        return AchievementResult(id: definition.id, conditions: conditions, completed: complete)
    }
    public static func reconcile(_ archive: inout Archive, now: Date = Date(), evaluations: [AchievementResult]? = nil) -> [AchievementResult] {
        let results = evaluations ?? evaluateAll(in: archive)
        for (definition, result) in zip(archive.achievements, results) where definition.enabled && result.completed {
            if !archive.records.contains(where: { $0.achievementID == definition.id && $0.ruleVersion == definition.ruleVersion }) {
                archive.records.append(AchievementRecord(achievementID: definition.id, ruleVersion: definition.ruleVersion, firstObserved: now, notified: false))
            }
        }
        return results
    }
    public static func describe(_ c: RuleCondition, in archive: Archive) -> String {
        let goal = c.metric == .collectionComplete ? "\(c.metric.title): \(archive.collections.first { $0.id == c.collectionID }?.title ?? localized("не выбрана"))" : localized("\(c.metric.title): не меньше \(c.target)")
        var parts = [goal, c.period.kind.title]
        if let genre = c.genreTheme { parts.append(localized("Жанр: ") + genre.title) }
        if c.period.kind == .dates { parts.append(localized("\(c.period.start.display)–\(c.period.end.display), включительно")) }
        if c.period.kind == .year { parts.append(String(c.period.year)) }
        let groups: [(Set<String>, KeyPath<Movie, [Facet]>, String)] = [(c.filter.genres, \.genres, localized("Жанры")), (c.filter.countries, \.countries, localized("Страны")), (c.filter.directors, \.directors, localized("Режиссёры")), (c.filter.tags, \.tags, localized("Теги"))]
        for (selected, key, title) in groups where !selected.isEmpty {
            let source = archive.movies.flatMap { $0[keyPath: key] }
            parts.append("\(title): " + Set(source.filter { selected.contains($0.id) }.map(\.name)).sorted().joined(separator: ", "))
        }
        if let n = c.filter.minYear { parts.append(localized("Год от \(n)")) }; if let n = c.filter.maxYear { parts.append(localized("Год до \(n)")) }
        if let n = c.filter.minRuntime { parts.append(localized("От \(n) мин")) }; if let n = c.filter.maxRuntime { parts.append(localized("До \(n) мин")) }
        if let n = c.filter.minRating { parts.append(localized("Моя оценка от \(Rating.text(n))")) }; if let n = c.filter.maxRating { parts.append(localized("Моя оценка до \(Rating.text(n))")) }
        if c.filter.favoriteOnly { parts.append(localized("Только избранные")) }
        if let id = c.filter.collectionID { parts.append(localized("В коллекции «\(archive.collections.first { $0.id == id }?.title ?? localized("удалена"))»")) }
        return parts.joined(separator: " · ")
    }
}

public enum Validation {
    public static func archive(_ a: Archive) throws {
        guard a.schemaVersion == 4 else { throw CineError.invalid(localized("Версия базы не поддерживается. Текущие данные сохранены.")) }
        try PlotRecapValidation.archive(a)
        guard ["dark", "light", "system"].contains(a.settings.theme), [140, 170, 210].contains(a.settings.cardSize), a.revision >= 0,
              a.movies.count <= 50000, a.events.count <= 500000, a.achievements.count <= 10000 else { throw CineError.invalid(localized("Некорректные настройки или превышен размер библиотеки")) }
        func unique<T: Hashable>(_ values: [T], _ title: String) throws { if Set(values).count != values.count { throw CineError.invalid(localized("Повторяющиеся идентификаторы: \(title)")) } }
        try unique(a.movies.map(\.id), localized("фильмы")); try unique(a.movies.compactMap(\.tmdbID), "TMDB")
        try unique(a.events.map(\.id), localized("просмотры")); try unique(a.watchlist.map(\.movieID), localized("очередь"))
        try unique(a.collections.map(\.id), localized("коллекции")); try unique(a.achievements.map(\.id), localized("достижения")); try unique(a.records.map(\.id), localized("записи достижений"))
        let ids = Set(a.movies.map(\.id))
        let today = Day.today
        func score(_ r: Int?) -> Bool { r == nil || (2...20).contains(r!) }
        for m in a.movies {
            guard !m.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, m.title.count <= 1000, score(m.rating),
                  m.year == nil || (1...9999).contains(m.year!), m.runtime == nil || (1...100000).contains(m.runtime!),
                  m.tmdbID == nil || m.tmdbID! > 0, m.tmdbRating == nil || (m.tmdbRating!.isFinite && (0...10).contains(m.tmdbRating!)) else { throw CineError.invalid(localized("Проверьте название, год, длительность и оценку фильма")) }
            if let p = m.poster { try imagePath(p) }
            if let ref = m.tmdbCollection, ref.id <= 0 { throw CineError.invalid(localized("Некорректная франшиза TMDB")) }
        }
        for e in a.events {
            guard ids.contains(e.movieID), score(e.rating), e.day == nil || e.day! <= today else { throw CineError.invalid(localized("Некорректный просмотр или ссылка на удалённый фильм")) }
        }
        guard a.watchlist.allSatisfy({ ids.contains($0.movieID) }) else { throw CineError.invalid(localized("Повреждена очередь")) }
        for c in a.collections {
            guard !c.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, c.entries.allSatisfy({ ids.contains($0.movieID) }) else { throw CineError.invalid(localized("Повреждена коллекция")) }
            try unique(c.entries.map(\.movieID), localized("состав коллекции"))
            if let cover = c.cover { try imagePath(cover) }
            if let external = c.tmdbCollectionID, external <= 0 || c.isRanking { throw CineError.invalid(localized("Некорректная привязка франшизы")) }
        }
        for d in a.achievements { try achievement(d) }
        let achievementIDs = Set(a.achievements.map(\.id))
        guard a.records.allSatisfy({ achievementIDs.contains($0.achievementID) }) else { throw CineError.invalid(localized("Повреждены записи достижений")) }
    }
    public static func imagePath(_ path: String) throws {
        guard path.hasPrefix("images/"), path.split(separator: "/").count == 2, !path.contains(".."), !path.contains("\\"), !path.contains("\0"), path.count < 180 else { throw CineError.invalid(localized("Небезопасный путь изображения")) }
    }
    public static func achievement(_ d: Achievement) throws {
        guard !d.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, d.title.count <= 500, (1...5).contains(d.conditions.count), Set(d.conditions.map(\.id)).count == d.conditions.count, d.ruleVersion > 0 else { throw CineError.invalid(localized("Нужны название (до 500 символов) и от 1 до 5 отдельных условий")) }
        for c in d.conditions {
            guard c.target > 0 && c.target <= 10000000 else { throw CineError.invalid(localized("Цель должна быть положительным числом")) }
            if c.period.kind == .dates && c.period.start > c.period.end { throw CineError.invalid(localized("Начало периода позже окончания")) }
            if c.period.kind == .year && !(1...9999).contains(c.period.year) { throw CineError.invalid(localized("Укажите календарный год от 1 до 9999")) }
            for (min, max) in [(c.filter.minYear, c.filter.maxYear), (c.filter.minRuntime, c.filter.maxRuntime), (c.filter.minRating, c.filter.maxRating)] {
                if let min, let max, min > max { throw CineError.invalid(localized("Нижняя граница больше верхней")) }
            }
            if c.metric == .collectionComplete && c.collectionID == nil { throw CineError.invalid(localized("Выберите коллекцию для условия")) }
        }
    }
}

public enum MetadataMerge {
    public static func apply(_ remote: Movie, to local: Movie) -> Movie {
        var m = local
        if !m.overrides.contains("title") { m.title = remote.title }
        if !m.overrides.contains("originalTitle") { m.originalTitle = remote.originalTitle }
        if !m.overrides.contains("year") { m.year = remote.year }
        if !m.overrides.contains("runtime") { m.runtime = remote.runtime }
        if !m.overrides.contains("overview") { m.overview = remote.overview }
        if !m.overrides.contains("genres") { m.genres = remote.genres }
        if !m.overrides.contains("countries") { m.countries = remote.countries }
        if !m.overrides.contains("directors") { m.directors = remote.directors }
        if !m.overrides.contains("poster") { m.remotePoster = remote.remotePoster }
        m.tmdbCollection = remote.tmdbCollection
        m.tmdbRating = remote.tmdbRating; m.tmdbID = remote.tmdbID; m.updatedAt = Date()
        return m
    }
}
