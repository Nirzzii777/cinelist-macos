import Foundation

public struct TVProgress: Sendable {
    public var total: Int
    public var watched: Int
    public var completedSeasons: Int
    public var next: TVEpisode?
    public var upcoming: TVEpisode?
    public var fraction: Double { total == 0 ? 0 : Double(watched) / Double(total) }
}
public enum TVMetric: String, Sendable { case series, episodes, sessions, seasons, completed, minutes, days, streak, marathon, rewatches, rated, favorites, genres, countries, miniSeries }
public struct TVAward: Identifiable, Sendable {
    public var id: String
    public var title: String
    public var detail: String
    public var category: String
    public var icon: String
    public var color: String
    public var difficulty: AchievementDifficulty
    public var metric: TVMetric
    public var target: Int
    public init(metric: TVMetric, target: Int, title: String, detail: String, category: String, icon: String, color: String, difficulty: AchievementDifficulty) {
        id = "tv.\(metric.rawValue).\(target)"; self.metric = metric; self.target = target; self.title = title; self.detail = detail; self.category = category; self.icon = icon; self.color = color; self.difficulty = difficulty
    }
    public var displayTitle: String { localizedMilestoneTitle(title, language: .current) }
    public var displayCategory: String { localizedValue(category) }
    public var displayDetail: String {
        guard InterfaceLanguage.current == .english else { return detail }
        return localized("Цель: \(metric == .minutes ? target / 60 : target). Учитывается только библиотека сериалов.")
    }
    public static let catalog: [TVAward] = {
        var result: [TVAward] = []
        func ladder(_ metric: TVMetric, _ steps: [Int], _ title: String, _ category: String, _ icon: String, _ color: String = "teal", multiplier: Int = 1) {
            for (i, n) in steps.enumerated() {
                result.append(TVAward(metric: metric, target: n * multiplier, title: "\(title) · \(n)", detail: "\(title): \(n). Учитывается только библиотека сериалов.", category: category, icon: icon, color: color, difficulty: AchievementDifficulty.allCases[min(i, 3)]))
            }
        }
        ladder(.series, [1, 3, 10, 25, 50, 100], "Новые истории", "Мир сериалов", "tv")
        ladder(.episodes, [1, 10, 50, 100, 500, 1000], "Разные серии", "Серии и сезоны", "play.rectangle")
        ladder(.seasons, [1, 5, 10, 25, 50, 100], "Сезон закрыт", "Серии и сезоны", "checkmark.seal.fill", "blue")
        ladder(.completed, [1, 3, 10, 25], "История до конца", "Финальные титры", "checkmark.seal", "amber")
        ladder(.minutes, [1, 10, 50, 100, 500], "Часов в историях", "Время и ритм", "clock", "purple", multiplier: 60)
        ladder(.days, [7, 30, 100, 365], "Дни с сериалами", "Время и ритм", "calendar", "blue")
        ladder(.streak, [3, 7, 14, 30], "Дни подряд", "Время и ритм", "flame", "amber")
        ladder(.marathon, [3, 5, 10], "Серий за день", "Марафоны", "play.circle", "rose")
        ladder(.rewatches, [1, 10, 50], "Любимые повторы", "Ещё раз", "arrow.counterclockwise", "purple")
        ladder(.rated, [1, 10, 50], "Собственный взгляд", "Личный вкус", "star", "amber")
        ladder(.favorites, [1, 5, 15], "Особое место", "Личный вкус", "heart", "rose")
        ladder(.genres, [3, 5, 10], "Разные жанры", "Открытия", "square.grid.2x2", "blue")
        ladder(.countries, [3, 5, 10], "Истории без границ", "Открытия", "globe", "teal")
        ladder(.miniSeries, [1, 5, 10], "Короткая история", "Финальные титры", "sparkles", "purple")
        return result
    }()
}
public struct TVStatistics: Sendable {
    public var values: [TVMetric: Int] = [:]
    public var knownMinutes = 0
    public var estimatedMinutes = 0
    public var unknownRuntime = 0
    public var averageRating: Double?
    public var byGenre: [(String, Int)] = []
    public var byMonth: [(String, Int)] = []
    public var undated = 0
    public subscript(_ metric: TVMetric) -> Int { values[metric] ?? 0 }
}
public struct TVSnapshot: Sendable {
    public var archive: TVArchive
    public var asOfDay: Day
    public var byID: [UUID: TVSeries]
    public var watchesBySeries: [UUID: [TVWatch]]
    public var episodeBySeries: [UUID: [TVEpisodeKey: TVEpisode]]
    public var seen: [UUID: Set<TVEpisodeKey>]
    public var progress: [UUID: TVProgress]
    public var statistics: TVStatistics
    public static func calculate(_ archive: TVArchive, previous: TVSnapshot? = nil, today: Day = .today) -> TVSnapshot {
        if let previous, previous.asOfDay == today, previous.archive.series == archive.series, previous.archive.watches == archive.watches {
            var reused = previous; reused.archive = archive; return reused
        }
        let byID = Dictionary(uniqueKeysWithValues: archive.series.map { ($0.id, $0) })
        let watches = Dictionary(grouping: archive.watches, by: \.seriesID)
        var seen: [UUID: Set<TVEpisodeKey>] = [:], progress: [UUID: TVProgress] = [:]
        var stats = TVStatistics(), episodes: [UUID: [TVEpisodeKey: TVEpisode]] = [:]
        for show in archive.series {
            let keys = Set((watches[show.id] ?? []).map(\.episode)); seen[show.id] = keys
            episodes[show.id] = Dictionary(uniqueKeysWithValues: show.episodes.map { ($0.key, $0) })
            let regular = show.regularEpisodes
            let count = regular.filter { keys.contains($0.key) }.count
            let complete = show.seasons.filter { $0.number > 0 && !$0.episodes.isEmpty && $0.episodes.allSatisfy { keys.contains($0.key) } }.count
            var future = regular.filter { $0.airDate.map { $0 > today } == true && !keys.contains($0.key) }
            if let next = show.nextEpisode, next.airDate.map({ $0 > today }) == true, !keys.contains(next.key) { future.append(next) }
            let upcoming = future.sorted { ($0.airDate?.value ?? "", $0.key) < ($1.airDate?.value ?? "", $1.key) }.first
            progress[show.id] = TVProgress(total: regular.count, watched: count, completedSeasons: complete, next: regular.first { !keys.contains($0.key) && show.canWatch($0, today: today) }, upcoming: upcoming)
            stats.values[.seasons, default: 0] += complete
        }
        let watchedIDs = Set(archive.watches.map(\.seriesID)), viewed = archive.series.filter { watchedIDs.contains($0.id) }
        stats.values[.series] = watchedIDs.count
        stats.values[.sessions] = archive.watches.count
        stats.values[.episodes] = seen.values.reduce(0) { $0 + $1.count }
        stats.values[.rewatches] = max(0, archive.watches.count - stats[.episodes])
        stats.values[.completed] = viewed.filter { $0.status == .completed }.count
        stats.values[.miniSeries] = viewed.filter { $0.status == .completed && $0.seasons.filter { $0.number > 0 }.count == 1 }.count
        stats.values[.rated] = viewed.filter { $0.rating != nil }.count
        stats.values[.favorites] = viewed.filter(\.favorite).count
        stats.values[.genres] = Set(viewed.flatMap(\.genres).map(\.id)).count
        stats.values[.countries] = Set(viewed.flatMap(\.countries).map(\.id)).count
        let scores = viewed.compactMap(\.rating); stats.averageRating = scores.isEmpty ? nil : Double(scores.reduce(0, +)) / Double(scores.count) / 2
        var genres: [String: Int] = [:], days: [String: Int] = [:], months: [String: Int] = [:]
        for show in viewed { for genre in Set(show.genres.map(\.name)) { genres[genre, default: 0] += 1 } }
        for watch in archive.watches {
            if let minutes = episodes[watch.seriesID]?[watch.episode]?.runtime { stats.knownMinutes += minutes }
            else if let estimate = byID[watch.seriesID]?.typicalRuntime { stats.estimatedMinutes += estimate }
            else { stats.unknownRuntime += 1 }
            if let day = watch.day { days[day.value, default: 0] += 1; months[String(day.value.prefix(7)), default: 0] += 1 } else { stats.undated += 1 }
        }
        stats.values[.minutes] = stats.knownMinutes + stats.estimatedMinutes
        stats.values[.days] = days.count; stats.values[.marathon] = days.values.max() ?? 0
        var longest = 0, streak = 0; var last: Date?
        for value in days.keys.sorted() {
            if let date = (try? Day(value))?.utcDate { streak = last.map { abs(date.timeIntervalSince($0) - 86400) < 1 } == true ? streak + 1 : 1; longest = max(longest, streak); last = date }
        }
        stats.values[.streak] = longest
        stats.byGenre = genres.map { ($0.key, $0.value) }.sorted { $0.1 == $1.1 ? $0.0 < $1.0 : $0.1 > $1.1 }
        stats.byMonth = months.map { ($0.key, $0.value) }.sorted { $0.0 > $1.0 }
        return TVSnapshot(archive: archive, asOfDay: today, byID: byID, watchesBySeries: watches, episodeBySeries: episodes, seen: seen, progress: progress, statistics: stats)
    }
    public func awardValue(_ award: TVAward) -> Int { statistics[award.metric] }
    public static func reconcile(_ archive: inout TVArchive, snapshot: TVSnapshot, notified: Bool = false) -> [TVAward] {
        let records = Set(archive.records.map(\.id))
        let earned = TVAward.catalog.filter { snapshot.awardValue($0) >= $0.target && !records.contains($0.id) }
        for award in earned { archive.records.append(TVAwardRecord(id: award.id, notified: notified)) }
        return earned
    }
}
