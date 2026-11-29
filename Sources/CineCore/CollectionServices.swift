import Foundation

public struct TMDBCollectionReference: Codable, Hashable, Sendable {
    public var id: Int
    public var name: String
    public var posterPath: String?
    public init(id: Int, name: String, posterPath: String? = nil) { self.id = id; self.name = name; self.posterPath = posterPath }
    public var imageURL: String? { posterPath.map { "https://image.tmdb.org/t/p/w500\($0)" } }
}

public struct CollectionSummary: Equatable, Sendable {
    public var total: Int
    public var watched: Int
    public var knownMinutes: Int
    public var unknownRuntime: Int
    public var nextMovieID: UUID?
    public var fraction: Double { total == 0 ? 0 : Double(watched) / Double(total) }
    public static func calculate(_ collection: FilmCollection, index: ArchiveIndex) -> CollectionSummary {
        let movies = collection.entries.compactMap { index.movies[$0.movieID] }
        return CollectionSummary(total: movies.count, watched: movies.filter { index.watched.contains($0.id) }.count,
                                 knownMinutes: movies.reduce(0) { $0 + ($1.runtime ?? 0) }, unknownRuntime: movies.filter { $0.runtime == nil }.count,
                                 nextMovieID: movies.first { !index.watched.contains($0.id) }?.id)
    }
}

extension Archive {
    public mutating func setQueue(_ movieID: UUID, included: Bool, priority: Priority) throws {
        guard movies.contains(where: { $0.id == movieID }) else { throw CineError.invalid(localized("Фильм не найден")) }
        if included {
            if let i = watchlist.firstIndex(where: { $0.movieID == movieID }) { watchlist[i].priority = priority }
            else { watchlist.append(WatchlistEntry(movieID: movieID, priority: priority)) }
        } else { watchlist.removeAll { $0.movieID == movieID } }
    }
    public mutating func addMovies(_ ids: [UUID], to collectionID: UUID) throws {
        guard let i = collections.firstIndex(where: { $0.id == collectionID }) else { throw CineError.invalid(localized("Подборка больше не найдена")) }
        let available = Set(movies.map(\.id)), watched = watchedIDs
        guard ids.allSatisfy({ available.contains($0) && (!collections[i].isRanking || watched.contains($0)) }) else {
            throw CineError.invalid(localized("В ручной топ можно добавлять только просмотренные фильмы из библиотеки"))
        }
        var present = Set(collections[i].entries.map(\.movieID))
        let additions = ids.filter { present.insert($0).inserted }
        guard !additions.isEmpty else { return }
        collections[i].entries.append(contentsOf: additions.map { CollectionEntry(movieID: $0) }); collections[i].updatedAt = Date()
    }
    public mutating func queueUnwatched(in collectionID: UUID, priority: Priority) throws {
        guard let collection = collections.first(where: { $0.id == collectionID }) else { throw CineError.invalid(localized("Подборка не найдена")) }
        let watched = watchedIDs; var queued = Set(watchlist.map(\.movieID))
        for entry in collection.entries where !watched.contains(entry.movieID) && queued.insert(entry.movieID).inserted {
            watchlist.append(WatchlistEntry(movieID: entry.movieID, priority: priority))
        }
    }
    /// Repeated import is additive; existing films and entry notes stay intact.
    @discardableResult public mutating func importFranchise(_ source: TMDBCollectionDetails, selected: Set<Int>, newMovies: [Movie], into destination: UUID? = nil, queueNew: Bool = false, priority: Priority = .normal) throws -> UUID {
        guard source.id > 0, !selected.isEmpty, selected.isSubset(of: Set(source.orderedParts.map(\.id))) else { throw CineError.invalid(localized("Выберите хотя бы один фильм франшизы")) }
        var candidate = self
        let linked = candidate.collections.first { $0.tmdbCollectionID == source.id }
        if let linked, let destination, linked.id != destination { throw CineError.invalid(localized("Эта франшиза уже связана с «\(linked.title)». Откройте её, чтобы добавить части.")) }
        let collectionID = destination ?? linked?.id ?? UUID()
        if let i = candidate.collections.firstIndex(where: { $0.id == collectionID }) {
            guard !candidate.collections[i].isRanking, candidate.collections[i].tmdbCollectionID == nil || candidate.collections[i].tmdbCollectionID == source.id else { throw CineError.invalid(localized("Выберите подборку без другой привязанной франшизы")) }
            candidate.collections[i].kind = .franchise; candidate.collections[i].tmdbCollectionID = source.id
            if candidate.collections[i].remoteCover == nil { candidate.collections[i].remoteCover = source.imageURL }
        } else {
            guard destination == nil else { throw CineError.invalid(localized("Подборка больше не найдена")) }
            var collection = FilmCollection(title: source.name); collection.id = collectionID
            collection.kind = .franchise; collection.tmdbCollectionID = source.id; collection.remoteCover = source.imageURL; collection.detail = source.overview
            candidate.collections.append(collection)
        }
        var known = Dictionary(uniqueKeysWithValues: candidate.movies.compactMap { movie in movie.tmdbID.map { ($0, movie.id) } })
        let supplied = Dictionary(newMovies.compactMap { movie in movie.tmdbID.map { ($0, movie) } }, uniquingKeysWith: { first, _ in first })
        var orderedIDs: [UUID] = []
        for part in source.orderedParts where selected.contains(part.id) {
            if known[part.id] == nil {
                guard var movie = supplied[part.id] else { throw CineError.invalid(localized("Не удалось получить все выбранные фильмы. Повторите импорт.")) }
                movie.tmdbCollection = TMDBCollectionReference(id: source.id, name: source.name, posterPath: source.poster_path)
                candidate.movies.append(movie); known[part.id] = movie.id
                if queueNew { candidate.watchlist.append(WatchlistEntry(movieID: movie.id, priority: priority)) }
            }
            orderedIDs.append(known[part.id]!)
        }
        try candidate.addMovies(orderedIDs, to: collectionID)
        try Validation.archive(candidate); self = candidate; return collectionID
    }
}
