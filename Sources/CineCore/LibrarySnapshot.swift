import Foundation

public struct LibrarySnapshot: Sendable {
    public var archive: Archive
    public var statistics: Statistics
    public var achievements: [AchievementResult]
    public var achievementByID: [UUID: AchievementResult]
    public var collectionSummaries: [UUID: CollectionSummary]
    public var plotRecapByMovie: [UUID: MoviePlotRecap]
    public var byID: [UUID: Movie]
    public var watched: Set<UUID>
    public var ranking: [Movie]
    public var index: ArchiveIndex
    public var recentMovies: [Movie]
    public var tonight: [Movie]
    public var diaryEvents: [WatchEvent]
    public var taste: TasteInsights
    public var progress: LibraryProgress
    public var analyticsRevision: Int
    public var queryRevision: Int
    public static func calculate(_ archive: Archive, previous: LibrarySnapshot? = nil) -> LibrarySnapshot {
        let moviesChanged = previous?.archive.movies != archive.movies
        let eventsChanged = previous?.archive.events != archive.events
        let collectionsChanged = previous?.archive.collections != archive.collections
        let metricsChanged = moviesChanged || eventsChanged
        let indexChanged = metricsChanged || collectionsChanged
        let rulesChanged = indexChanged || previous?.archive.achievements != archive.achievements
        let index = indexChanged ? ArchiveIndex(archive) : previous!.index
        let diary = eventsChanged ? archive.events.sorted {
            if $0.day != $1.day { return ($0.day?.value ?? "") > ($1.day?.value ?? "") }
            return $0.createdAt > $1.createdAt
        } : previous!.diaryEvents
        var seen = Set<UUID>()
        let recent = metricsChanged ? diary.compactMap { event -> Movie? in
            guard seen.insert(event.movieID).inserted else { return nil }; return index.movies[event.movieID]
        }.prefix(4).map { $0 } : previous!.recentMovies
        let queueChanged = metricsChanged || previous?.archive.watchlist != archive.watchlist
        let awards = rulesChanged ? RuleEngine.evaluateAll(in: archive, index: index) : previous!.achievements
        return LibrarySnapshot(archive: archive,
                            statistics: metricsChanged ? .calculate(archive) : previous!.statistics,
                            achievements: awards,
                            achievementByID: rulesChanged ? Dictionary(uniqueKeysWithValues: awards.map { ($0.id, $0) }) : previous!.achievementByID,
                            collectionSummaries: indexChanged ? Dictionary(uniqueKeysWithValues: archive.collections.map { ($0.id, CollectionSummary.calculate($0, index: index)) }) : previous!.collectionSummaries,
                            plotRecapByMovie: Dictionary(uniqueKeysWithValues: (archive.plotRecaps ?? []).filter { recap in index.watched.contains(recap.movieID) && (recap.tmdbID == nil || recap.tmdbID == index.movies[recap.movieID]?.tmdbID) }.map { ($0.movieID, $0) }),
                            byID: index.movies, watched: index.watched,
                            ranking: metricsChanged ? LibraryQuery.ranking(archive, index: index) : previous!.ranking,
                            index: index, recentMovies: recent,
                            tonight: queueChanged ? LibraryQuery.tonight(archive, index: index) : previous!.tonight,
                            diaryEvents: diary,
                            taste: metricsChanged ? TasteInsights.calculate(archive) : previous!.taste,
                            progress: queueChanged || collectionsChanged ? LibraryProgress.calculate(archive, index: index) : previous!.progress,
                            analyticsRevision: (previous?.analyticsRevision ?? 0) + (metricsChanged ? 1 : 0),
                            queryRevision: (previous?.queryRevision ?? 0) + (indexChanged ? 1 : 0))
    }
}

