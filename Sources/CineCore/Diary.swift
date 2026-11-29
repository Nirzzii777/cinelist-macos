import Foundation

public struct DiaryQuery: Hashable, Sendable {
    public var search = ""
    public var month: String?
    public var undatedOnly = false
    public var favoritesOnly = false
    public init() {}
}
public struct DiarySection: Identifiable, Sendable {
    public var id: String
    public var events: [WatchEvent]
    public var knownMinutes: Int
}
public struct DiaryResult: Sendable {
    public var sections: [DiarySection]
    public var watches: Int
    public var uniqueMovies: Int
    public var knownMinutes: Int
    public var unknownRuntime: Int
    public var averageRating: Double?
    public var months: [String]
    public static func calculate(_ archive: Archive, query: DiaryQuery = DiaryQuery(), index supplied: ArchiveIndex? = nil) -> DiaryResult {
        let index = supplied ?? ArchiveIndex(archive), words = query.search.folded.split(whereSeparator: \.isWhitespace).map(String.init)
        let selected = archive.events.filter { event in
            guard !Task.isCancelled, let movie = index.movies[event.movieID] else { return false }
            if query.undatedOnly && event.day != nil { return false }
            if !query.undatedOnly, let month = query.month, event.day?.month != month { return false }
            if query.favoritesOnly && !movie.favorite { return false }
            let fields = (index.searchable[movie.id] ?? []) + [event.note.folded]
            return words.allSatisfy { word in fields.contains { $0.contains(word) } }
        }.sorted {
            if $0.day != $1.day { return ($0.day?.value ?? "") > ($1.day?.value ?? "") }
            if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
            return $0.id.uuidString < $1.id.uuidString
        }
        let grouped = Dictionary(grouping: selected) { $0.day?.month ?? "unknown" }
        let keys = grouped.keys.sorted { a, b in if a == "unknown" { return false }; if b == "unknown" { return true }; return a > b }
        let sections = keys.map { key in DiarySection(id: key, events: grouped[key]!, knownMinutes: grouped[key]!.reduce(0) { $0 + (index.movies[$1.movieID]?.runtime ?? 0) }) }
        let ids = Set(selected.map(\.movieID)), scores = ids.compactMap { index.movies[$0]?.rating }
        return DiaryResult(sections: sections, watches: selected.count, uniqueMovies: ids.count,
                           knownMinutes: sections.reduce(0) { $0 + $1.knownMinutes }, unknownRuntime: selected.filter { index.movies[$0.movieID]?.runtime == nil }.count,
                           averageRating: scores.isEmpty ? nil : Double(scores.reduce(0, +)) / Double(scores.count) / 2,
                           months: Set(archive.events.compactMap { $0.day?.month }).sorted(by: >))
    }
}

extension AchievementResult {
    public func fraction(mode: RuleMode) -> Double {
        guard !conditions.isEmpty, !needsSetup else { return 0 }
        return mode == .all ? conditions.map(\.fraction).min() ?? 0 : conditions.map(\.fraction).max() ?? 0
    }
}
