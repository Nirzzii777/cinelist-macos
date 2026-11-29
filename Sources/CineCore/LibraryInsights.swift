import Foundation

public struct RatingInsight: Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var movieCount: Int
    public var ratedCount: Int
    public var averageRating: Double
}
public struct DecadeInsight: Equatable, Identifiable, Sendable {
    public var id: Int
    public var movieCount: Int
    public var ratedCount: Int
    public var averageRating: Double?
    public var title: String { id < 0 ? localized("Год не указан") : "\(id)–\(id + 9)" }
}
public struct CollectionProgress: Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var total: Int
    public var watched: Int
    public var fraction: Double { total == 0 ? 0 : Double(watched) / Double(total) }
}

/// Unique watched films and their current personal ratings, for the selected watch period.
public struct TasteInsights: Equatable, Sendable {
    public var directors: [RatingInsight]
    public var genres: [RatingInsight]
    public var decades: [DecadeInsight]
    public var uniqueMovies: Int
    public var busiestMonth: CountBucket?

    public static func calculate(_ archive: Archive, period: Period = Period()) -> TasteInsights {
        let events = archive.events.filter { period.contains($0.day, created: .distantPast) }
        let ids = Set(events.map(\.movieID))
        let movies = archive.movies.filter { ids.contains($0.id) }
        func ratings(_ key: KeyPath<Movie, [Facet]>) -> [RatingInsight] {
            var groups: [String: (name: String, total: Int, scores: [Int])] = [:]
            for movie in movies {
                var seen = Set<String>()
                for facet in movie[keyPath: key] where seen.insert(facet.id).inserted {
                    var group = groups[facet.id] ?? (facet.name, 0, [])
                    group.total += 1
                    if let score = movie.rating { group.scores.append(score) }
                    groups[facet.id] = group
                }
            }
            return groups.compactMap { id, group in
                guard group.scores.count >= 3 else { return nil }
                return RatingInsight(id: id, name: group.name, movieCount: group.total, ratedCount: group.scores.count,
                                     averageRating: Double(group.scores.reduce(0, +)) / Double(group.scores.count) / 2)
            }.sorted {
                if $0.averageRating != $1.averageRating { return $0.averageRating > $1.averageRating }
                if $0.ratedCount != $1.ratedCount { return $0.ratedCount > $1.ratedCount }
                return $0.name == $1.name ? $0.id < $1.id : $0.name < $1.name
            }
        }
        let groups = Dictionary(grouping: movies) { $0.year.map { ($0 / 10) * 10 } ?? -1 }
        let decades = groups.map { decade, films in
            let scores = films.compactMap(\.rating)
            return DecadeInsight(id: decade, movieCount: films.count, ratedCount: scores.count,
                                 averageRating: scores.isEmpty ? nil : Double(scores.reduce(0, +)) / Double(scores.count) / 2)
        }.sorted { ($0.id < 0 ? Int.max : $0.id) < ($1.id < 0 ? Int.max : $1.id) }
        var monthCounts: [String: Int] = [:]
        for event in events { if let month = event.day?.month { monthCounts[month, default: 0] += 1 } }
        let months: [CountBucket] = monthCounts.map { CountBucket(name: $0.key, count: $0.value) }.sorted {
            $0.count == $1.count ? $0.name > $1.name : $0.count > $1.count
        }
        return TasteInsights(directors: ratings(\.directors), genres: ratings(\.genres), decades: decades,
                             uniqueMovies: movies.count,
                             busiestMonth: months.first)
    }
}

/// Library-wide plans and collection completion are independent of the stats period.
public struct LibraryProgress: Equatable, Sendable {
    public var collections: [CollectionProgress]
    public var queueMinutes: Int
    public var queueUnknownRuntime: Int
    public var queueCount: Int
    public static func calculate(_ archive: Archive, index: ArchiveIndex) -> LibraryProgress {
        let collections = archive.collections.filter { !$0.isRanking }.map { collection in
            let ids = (index.collectionMovies[collection.id] ?? []).filter { index.movies[$0] != nil }
            return CollectionProgress(id: collection.id, title: collection.title, total: ids.count,
                                      watched: ids.intersection(index.watched).count)
        }.sorted {
            // Incomplete collections closest to the finish come first; empty collections last.
            let a = $0.total == 0 ? 2 : $0.watched == $0.total ? 1 : 0
            let b = $1.total == 0 ? 2 : $1.watched == $1.total ? 1 : 0
            if a != b { return a < b }
            if $0.fraction != $1.fraction { return $0.fraction > $1.fraction }
            return $0.title == $1.title ? $0.id.uuidString < $1.id.uuidString : $0.title < $1.title
        }
        let queued = Set(archive.watchlist.map(\.movieID)).compactMap { index.movies[$0] }
        return LibraryProgress(collections: collections, queueMinutes: queued.reduce(0) { $0 + ($1.runtime ?? 0) },
                               queueUnknownRuntime: queued.filter { $0.runtime == nil }.count, queueCount: queued.count)
    }
}
