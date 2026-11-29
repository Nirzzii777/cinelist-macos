import Foundation

public struct PlotRecapSource: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var title: String
    public var url: String
    public var id: String { url }
    public init(title: String, url: String) { self.title = title; self.url = url }
}
public enum PlotRecapCompleteness: String, Codable, Sendable { case full, premiseOnly }
public struct MoviePlotRecap: Codable, Equatable, Identifiable, Sendable {
    public var movieID: UUID
    public var id: UUID { movieID }
    public var tmdbID: Int?
    public var text: String
    public var sources: [PlotRecapSource]
    public var completeness: PlotRecapCompleteness
    public var preparedAt: Date
    public var updatedAt: Date
    public var isUserEdited: Bool
    public init(movieID: UUID, tmdbID: Int? = nil, text: String = "", sources: [PlotRecapSource] = [], completeness: PlotRecapCompleteness = .full, now: Date = Date()) {
        self.movieID = movieID; self.tmdbID = tmdbID; self.text = text; self.sources = sources; self.completeness = completeness
        preparedAt = now; updatedAt = now; isUserEdited = false
    }
}
extension Archive {
    public mutating func savePlotRecap(_ recap: MoviePlotRecap, replacing expected: MoviePlotRecap?) throws {
        guard let movie = movie(recap.movieID), isWatched(recap.movieID) else { throw CineError.invalid(localized("Пересказ можно добавить только к просмотренному фильму.")) }
        guard recap.tmdbID == nil || recap.tmdbID == movie.tmdbID else { throw CineError.invalid(localized("Пересказ относится к другому фильму TMDB.")) }
        let current = plotRecaps?.first(where: { $0.movieID == recap.movieID })
        guard current == expected else { throw CineError.invalid(localized("Пересказ уже изменился. Откройте его заново, чтобы сохранить свежий текст.")) }
        try PlotRecapValidation.recap(recap)
        guard current != recap else { return }
        if plotRecaps == nil { plotRecaps = [] }
        if let i = plotRecaps?.firstIndex(where: { $0.movieID == recap.movieID }) { plotRecaps?[i] = recap } else { plotRecaps?.append(recap) }
    }
    public mutating func removePlotRecap(_ id: UUID) { plotRecaps?.removeAll { $0.movieID == id }; if plotRecaps?.isEmpty == true { plotRecaps = nil } }
}
public enum PlotRecapValidation {
    public static func recap(_ recap: MoviePlotRecap) throws {
        guard !recap.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, recap.text.count <= 4000,
              recap.tmdbID == nil || recap.tmdbID! > 0, recap.sources.count <= 5, Set(recap.sources.map(\.url)).count == recap.sources.count else { throw CineError.invalid(localized("Пересказ должен содержать текст до 4 000 символов и не больше пяти источников.")) }
        for source in recap.sources {
            guard !source.title.isEmpty, let url = URL(string: source.url), url.scheme == "https", url.host != nil, url.user == nil, url.password == nil else { throw CineError.invalid(localized("Для источника пересказа нужна ссылка HTTPS.")) }
        }
    }
    public static func archive(_ archive: Archive) throws {
        let recaps = archive.plotRecaps ?? []
        guard Set(recaps.map(\.movieID)).count == recaps.count else { throw CineError.invalid(localized("У фильма может быть только один краткий пересказ.")) }
        let movieIDs = Set(archive.movies.map(\.id))
        for recap in recaps { guard movieIDs.contains(recap.movieID) else { throw CineError.invalid(localized("Пересказ ссылается на отсутствующий фильм.")) }; try self.recap(recap) }
    }
}
public struct PlotRecapImportEntry: Codable, Sendable {
    public var movieID: UUID
    public var tmdbID: Int
    public var year: Int?
    public var title: String
    public var text: String
    public var sources: [PlotRecapSource]
    public var completeness: PlotRecapCompleteness
    public var previousRecap: MoviePlotRecap? = nil
}
public struct PlotRecapImportPackage: Codable, Sendable {
    public var format: String
    public var version: Int
    public var entries: [PlotRecapImportEntry]
    public func apply(to archive: inout Archive) throws -> Int {
        guard format == "CINELIST-PLOT-RECAPS", [1, 2].contains(version), Set(entries.map(\.movieID)).count == entries.count else {
            throw CineError.invalid(localized("Некорректный пакет сюжетов."))
        }
        var candidate = archive
        var count = 0
        let watched = archive.watchedIDs, byID = Dictionary(uniqueKeysWithValues: archive.movies.map { ($0.id, $0) })
        for entry in entries {
            guard let movie = byID[entry.movieID], movie.tmdbID == entry.tmdbID, movie.year == entry.year else { throw CineError.invalid(localized("Карточка «\(entry.title)» изменилась. Проверьте соответствие фильма.")) }
            guard watched.contains(entry.movieID) else { continue }
            let current = candidate.plotRecaps?.first(where: { $0.movieID == entry.movieID })
            if version == 1 {
                // Original packages only fill missing recaps.
                guard current == nil else { continue }
            } else {
                if let current, current.text == entry.text, current.sources == entry.sources, current.completeness == entry.completeness {
                    continue
                }
                guard current == entry.previousRecap, current?.isUserEdited != true else {
                    throw CineError.invalid(localized("Сюжет «\(entry.title)» изменился после подготовки обновления."))
                }
            }
            var recap = current ?? MoviePlotRecap(movieID: entry.movieID, tmdbID: entry.tmdbID)
            recap.text = entry.text
            recap.sources = entry.sources
            recap.completeness = entry.completeness
            recap.updatedAt = Date()
            try candidate.savePlotRecap(recap, replacing: current)
            count += 1
        }
        try PlotRecapValidation.archive(candidate)
        archive = candidate
        return count
    }
}
