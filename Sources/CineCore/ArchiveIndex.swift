import Foundation

/// Immutable, in-memory lookup tables for one snapshot. They are never a second
/// persistent store and can be rebuilt from the unchanged version-1 database.
public struct ArchiveIndex: Sendable {
    public let movies: [UUID: Movie]
    public let watched: Set<UUID>
    public let eventsByMovie: [UUID: [WatchEvent]]
    public let lastWatch: [UUID: Day]
    public let watchedByYear: [Int: Set<UUID>]
    public let collectionMovies: [UUID: Set<UUID>]
    public let collections: [UUID: FilmCollection]
    public let foldedTitles: [UUID: String]
    public let searchable: [UUID: [String]]
    public let orderedMovieIDs: [UUID]
    public let genres: [String: Facet]
    public let countries: [String: Facet]
    public let directors: [String: Facet]
    public let tags: [String: Facet]

    public init(_ archive: Archive, includeSearch: Bool = true) {
        movies = Dictionary(uniqueKeysWithValues: archive.movies.map { ($0.id, $0) })
        orderedMovieIDs = archive.movies.map { ($0.id.uuidString, $0.id) }.sorted { $0.0 < $1.0 }.map { $0.1 }
        var events: [UUID: [WatchEvent]] = [:], last: [UUID: Day] = [:], years: [Int: Set<UUID>] = [:]
        for event in archive.events {
            events[event.movieID, default: []].append(event)
            if let day = event.day {
                if last[event.movieID] == nil || day > last[event.movieID]! { last[event.movieID] = day }
                years[day.year, default: []].insert(event.movieID)
            }
        }
        eventsByMovie = events; lastWatch = last; watchedByYear = years; watched = Set(events.keys)
        collections = Dictionary(uniqueKeysWithValues: archive.collections.map { ($0.id, $0) })
        collectionMovies = Dictionary(uniqueKeysWithValues: archive.collections.map { ($0.id, Set($0.entries.map(\.movieID))) })
        var titles: [UUID: String] = [:], search: [UUID: [String]] = [:]
        var gs: [String: Facet] = [:], cs: [String: Facet] = [:], ds: [String: Facet] = [:], ts: [String: Facet] = [:]
        for movie in archive.movies {
            if includeSearch {
                titles[movie.id] = movie.title.folded
                search[movie.id] = [titles[movie.id]!, movie.originalTitle.folded] + movie.directors.map { $0.name.folded }
            }
            for value in movie.genres { gs[value.id] = value }; for value in movie.countries { cs[value.id] = value }
            for value in movie.directors { ds[value.id] = value }; for value in movie.tags { ts[value.id] = value }
        }
        foldedTitles = titles; searchable = search; genres = gs; countries = cs; directors = ds; tags = ts
    }
}
