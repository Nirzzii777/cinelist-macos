import Foundation

public struct TMDBTVResult: Codable, Identifiable, Sendable {
    public var id: Int
    public var name: String
    public var original_name: String?
    public var overview: String?
    public var first_air_date: String?
    public var poster_path: String?
    public var vote_average: Double?
    public var year: Int? { first_air_date.flatMap { Int($0.prefix(4)) } }
    public var imageURL: String? { poster_path.map { "https://image.tmdb.org/t/p/w500\($0)" } }
}
public struct TMDBTVPage: Codable, Sendable {
    public var page: Int
    public var total_pages: Int
    public var results: [TMDBTVResult]
}
private struct TVRemoteEpisode: Decodable {
    var id: Int?
    var name: String?
    var season_number: Int
    var episode_number: Int
    var air_date: String?
    var runtime: Int?
    var overview: String?
    var episode: TVEpisode {
        var result = TVEpisode(season: season_number, number: episode_number, title: name ?? "", airDate: air_date.flatMap { try? Day($0) }, runtime: runtime.flatMap { $0 > 0 ? $0 : nil })
        result.tmdbID = id; result.overview = overview ?? ""; return result
    }
}
extension TMDBClient {
    public func searchTV(query: String, year: Int? = nil, page: Int = 1, token: String) async throws -> TMDBTVPage {
        guard !token.isEmpty else { throw CineError.network(localized("Добавьте API Read Access Token в настройках")) }
        let language = InterfaceLanguage.current
        let key = "\(language.rawValue)|\(query.folded)|\(year ?? 0)|\(page)|\(token.hashValue)"
        if let cached = tvSearchCache[key], Date().timeIntervalSince(cached.0) < 300 { try Task.checkCancellation(); return cached.1 }
        var items = [URLQueryItem(name: "query", value: query), URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "include_adult", value: "false")]
        if let year { items.append(URLQueryItem(name: "first_air_date_year", value: String(year))) }
        let stamp = generation
        let value = try await request("search/tv", items: items, token: token, as: TMDBTVPage.self, language: language)
        try Task.checkCancellation()
        if stamp == generation { if tvSearchCache.count >= 32 { tvSearchCache.removeAll() }; tvSearchCache[key] = (Date(), value) }
        return value
    }
    public func tvDetails(id: Int, token: String) async throws -> TVSeries {
        struct Named: Decodable { var id: Int; var name: String }
        struct Summary: Decodable { var season_number: Int; var episode_count: Int?; var name: String?; var overview: String?; var air_date: String? }
        struct Detail: Decodable {
            var id: Int; var name: String; var original_name: String?; var overview: String?; var first_air_date: String?; var last_air_date: String?
            var status: String?; var in_production: Bool?; var episode_run_time: [Int]?; var next_episode_to_air: TVRemoteEpisode?
            var vote_average: Double?; var poster_path: String?; var genres: [Named]?; var origin_country: [String]?; var networks: [Named]?; var created_by: [Named]?; var seasons: [Summary]?
        }
        guard id > 0 else { throw CineError.invalid(localized("Некорректный ID сериала")) }
        let language = InterfaceLanguage.current
        let value = try await request("tv/\(id)", token: token, as: Detail.self, language: language)
        guard value.id == id, (value.seasons?.count ?? 0) <= 300, (value.seasons ?? []).reduce(0, { $0 + max(0, $1.episode_count ?? 0) }) <= 50000 else { throw CineError.network(localized("TMDB вернул некорректный или слишком большой сериал")) }
        var show = TVSeries(title: value.name.isEmpty ? value.original_name ?? localized("Сериал \(id)") : value.name); show.tmdbID = value.id; show.originalTitle = value.original_name ?? ""; show.overview = value.overview ?? ""
        show.firstAirDate = value.first_air_date.flatMap { try? Day($0) }; show.lastAirDate = value.last_air_date.flatMap { try? Day($0) }
        show.productionStatus = value.status ?? ""; show.inProduction = value.in_production; show.nextEpisode = value.next_episode_to_air?.episode
        show.typicalRuntime = value.episode_run_time?.first(where: { $0 > 0 }); show.tmdbRating = value.vote_average
        show.remotePoster = value.poster_path.map { "https://image.tmdb.org/t/p/w500\($0)" }
        show.genres = (value.genres ?? []).map { Facet(id: "tmdb:genre:\($0.id)", name: $0.name) }
        show.creators = (value.created_by ?? []).map { Facet(id: "tmdb:person:\($0.id)", name: $0.name) }
        show.countries = (value.origin_country ?? []).map { Facet(id: "country:\($0)", name: language.locale.localizedString(forRegionCode: $0) ?? $0) }
        show.networks = (value.networks ?? []).map(\.name)
        for s in value.seasons ?? [] {
            guard s.season_number >= 0, (0...1000).contains(s.episode_count ?? 0) else { throw CineError.network(localized("Неподдерживаемый состав сезона")) }
            var season = TVSeason(number: s.season_number, count: s.episode_count ?? 0, name: s.name ?? "")
            season.overview = s.overview ?? ""; season.airDate = s.air_date.flatMap { try? Day($0) }
            // The series endpoint supplies counts; episode dates are fetched on demand.
            if let next = show.nextEpisode { for i in season.episodes.indices where season.episodes[i].key == next.key { season.episodes[i] = next } }
            show.seasons.append(season)
        }
        var checked = TVArchive(); checked.series = [show]; try TVValidation.archive(checked); return show
    }
    public func tvSeason(id: Int, number: Int, token: String) async throws -> TVSeason {
        struct Detail: Decodable { var season_number: Int; var name: String?; var overview: String?; var air_date: String?; var episodes: [TVRemoteEpisode] }
        guard id > 0, number >= 0 else { throw CineError.invalid(localized("Некорректный номер сериала или сезона")) }
        let value = try await request("tv/\(id)/season/\(number)", token: token, as: Detail.self)
        guard value.season_number == number, value.episodes.count <= 1000, value.episodes.allSatisfy({ $0.season_number == number && $0.episode_number > 0 }), Set(value.episodes.map(\.episode_number)).count == value.episodes.count else { throw CineError.network(localized("TMDB вернул другой или некорректный сезон")) }
        var season = TVSeason(number: number, name: value.name ?? ""); season.detailsLoaded = true
        season.overview = value.overview ?? ""; season.airDate = value.air_date.flatMap { try? Day($0) }; season.episodes = value.episodes.map(\.episode).sorted { $0.key < $1.key }
        return season
    }
}
