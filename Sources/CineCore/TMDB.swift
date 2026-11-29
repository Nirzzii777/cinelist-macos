import Foundation
import Security

public enum TokenStore {
    private static let service = "app.cinelist.tmdb"
    public static func read() -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                   kSecAttrAccount as String: "read-access-token", kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
    public static func save(_ token: String) throws {
        let key: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: "read-access-token"]
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            let status = SecItemDelete(key as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw CineError.storage(localized("Не удалось удалить токен из Связки ключей"))
            }
            return
        }
        let attributes: [String: Any] = [kSecValueData as String: Data(trimmed.utf8), kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let status = SecItemUpdate(key as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var item = key; attributes.forEach { item[$0.key] = $0.value }
            guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw CineError.storage(localized("Не удалось сохранить токен в Связке ключей")) }
        } else if status != errSecSuccess { throw CineError.storage(localized("Связка ключей недоступна (\(status))")) }
    }
}

public struct TMDBSearchResult: Codable, Identifiable, Sendable {
    public var id: Int
    public var title: String
    public var original_title: String
    public var release_date: String?
    public var overview: String
    public var poster_path: String?
    public var vote_average: Double?
    public var year: Int? { release_date.flatMap { Int($0.prefix(4)) } }
    public var imageURL: String? { poster_path.map { "https://image.tmdb.org/t/p/w500\($0)" } }
}
public struct TMDBPage: Codable, Sendable {
    public var page: Int
    public var total_pages: Int
    public var results: [TMDBSearchResult]
}
public actor TMDBClient {
    private let session: URLSession
    private let baseURL: URL
    private var cache: [String: (Date, TMDBPage)] = [:]
    private var pending: [String: Task<TMDBPage, Error>] = [:]
    private var collectionCache: [String: (Date, TMDBCollectionPage)] = [:]
    var tvSearchCache: [String: (Date, TMDBTVPage)] = [:]
    var generation = 0
    public init(session: URLSession = .shared, baseURL: URL = URL(string: "https://api.themoviedb.org/3/")!) { self.session = session; self.baseURL = baseURL }
    public func clearCache() { tvSearchCache.removeAll(); collectionCache.removeAll(); cache.removeAll(); generation += 1; pending.values.forEach { $0.cancel() }; pending.removeAll() }
    public func search(query: String, year: Int?, page: Int = 1, token: String) async throws -> TMDBPage {
        let language = InterfaceLanguage.current
        let key = "\(language.rawValue)|\(query.folded)|\(year ?? 0)|\(page)"
        if let cached = cache[key], Date().timeIntervalSince(cached.0) < 300 { return cached.1 }
        if let task = pending[key] { let result = try await task.value; try Task.checkCancellation(); return result }
        var items = [URLQueryItem(name: "query", value: query), URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "include_adult", value: "false")]
        if let year { items.append(URLQueryItem(name: "year", value: String(year))) }
        let version = generation
        let task = Task { try await self.request("search/movie", items: items, token: token, as: TMDBPage.self, language: language) }
        pending[key] = task
        do {
            let result = try await task.value
            if version == generation { pending[key] = nil; cache[key] = (Date(), result) }
            try Task.checkCancellation()
            return result
        } catch { if version == generation { pending[key] = nil }; throw error }
    }
    public func check(token: String) async throws {
        struct Auth: Decodable { var success: Bool }
        let value = try await request("authentication", token: token, as: Auth.self)
        guard value.success else { throw CineError.network(localized("Токен не принят TMDB")) }
    }
    public func details(id: Int, token: String) async throws -> Movie {
        struct Named: Decodable { var id: Int; var name: String }
        struct Country: Decodable { var iso_3166_1: String; var name: String }
        struct Person: Decodable { var id: Int; var name: String; var job: String }
        struct Credits: Decodable { var crew: [Person] }
        struct CollectionRef: Decodable { var id: Int; var name: String; var poster_path: String? }
        struct Detail: Decodable {
            var id: Int; var title: String; var original_title: String; var release_date: String?; var runtime: Int?
            var belongs_to_collection: CollectionRef?
            var overview: String; var poster_path: String?; var genres: [Named]; var production_countries: [Country]; var credits: Credits; var vote_average: Double?
        }
        let language = InterfaceLanguage.current
        let value = try await request("movie/\(id)", items: [URLQueryItem(name: "append_to_response", value: "credits")], token: token, as: Detail.self, language: language)
        var m = Movie(title: value.title.isEmpty ? value.original_title : value.title)
        m.tmdbCollection = value.belongs_to_collection.map { TMDBCollectionReference(id: $0.id, name: $0.name, posterPath: $0.poster_path) }
        m.tmdbID = value.id; m.originalTitle = value.original_title; m.year = value.release_date.flatMap { Int($0.prefix(4)) }
        m.runtime = value.runtime.flatMap { $0 > 0 ? $0 : nil }; m.overview = value.overview
        m.remotePoster = value.poster_path.map { "https://image.tmdb.org/t/p/w500\($0)" }; m.tmdbRating = value.vote_average
        m.genres = value.genres.map { Facet(id: "tmdb:genre:\($0.id)", name: $0.name) }
        let locale = language.locale
        m.countries = value.production_countries.map { Facet(id: "country:\($0.iso_3166_1)", name: locale.localizedString(forRegionCode: $0.iso_3166_1) ?? $0.name) }
        m.directors = value.credits.crew.filter { $0.job == "Director" }.map { Facet(id: "tmdb:person:\($0.id)", name: $0.name) }
        return m
    }
    public func searchCollections(query: String, page: Int = 1, token: String) async throws -> TMDBCollectionPage {
        guard !token.isEmpty else { throw CineError.network(localized("Добавьте API Read Access Token в настройках")) }
        let language = InterfaceLanguage.current
        let key = "\(language.rawValue)|\(query.folded)|\(page)|\(token.hashValue)"
        if let value = collectionCache[key], Date().timeIntervalSince(value.0) < 300 { try Task.checkCancellation(); return value.1 }
        let result = try await request("search/collection", items: [URLQueryItem(name: "query", value: query), URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "include_adult", value: "false")], token: token, as: TMDBCollectionPage.self, language: language)
        if collectionCache.count >= 32 { collectionCache.removeAll() }
        collectionCache[key] = (Date(), result); return result
    }
    public func collectionDetails(id: Int, token: String) async throws -> TMDBCollectionDetails {
        guard id > 0 else { throw CineError.invalid(localized("Некорректный номер франшизы")) }
        return try await request("collection/\(id)", token: token, as: TMDBCollectionDetails.self)
    }
    public func prepareCollectionMovies(_ source: TMDBCollectionDetails, selected: Set<Int>, knownIDs: Set<Int>, token: String) async throws -> [Movie] {
        let needed = source.orderedParts.filter { selected.contains($0.id) && !knownIDs.contains($0.id) }
        guard needed.count <= 500 else { throw CineError.invalid(localized("Выберите не больше 500 новых фильмов за один импорт")) }
        return try await withThrowingTaskGroup(of: Movie.self) { group in
            var iterator = needed.makeIterator(), result: [Movie] = []
            func add(_ part: TMDBCollectionPart) { group.addTask {
                let movie = try await self.details(id: part.id, token: token)
                guard movie.tmdbID == part.id else { throw CineError.network(localized("TMDB вернул другую карточку. Повторите импорт.")) }
                return movie
            } }
            for _ in 0..<3 { if let part = iterator.next() { add(part) } }
            while let movie = try await group.next() {
                try Task.checkCancellation(); result.append(movie)
                if let part = iterator.next() { add(part) }
            }
            return result
        }
    }
    func request<T: Decodable>(_ path: String, items: [URLQueryItem] = [], token: String, as type: T.Type, language: InterfaceLanguage = .current) async throws -> T {
        guard !token.isEmpty else { throw CineError.network(localized("Добавьте API Read Access Token в настройках")) }
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)!
        components.queryItems = items + [URLQueryItem(name: "language", value: language.tmdbLanguage)]
        var request = URLRequest(url: components.url!); request.timeoutInterval = 20
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            try Task.checkCancellation()
            let (data, response) = try await session.data(for: request)
            try Task.checkCancellation()
            guard let http = response as? HTTPURLResponse else { throw CineError.network(localized("TMDB вернул неизвестный ответ")) }
            switch http.statusCode {
            case 200...299: break
            case 401, 403: throw CineError.network(localized("Токен TMDB не принят. Проверьте API Read Access Token в настройках."))
            case 429: throw CineError.network(localized("Слишком много запросов к TMDB. Повторите через минуту."))
            case 404: throw CineError.network(localized("Запись не найдена в TMDB"))
            default: throw CineError.network(localized("TMDB временно недоступен (\(http.statusCode)). Повторите позже."))
            }
            do { return try JSONDecoder().decode(T.self, from: data) }
            catch { throw CineError.network(localized("Не удалось прочитать ответ TMDB. Повторите запрос позже.")) }
        } catch is CancellationError { throw CancellationError() }
        catch let error as URLError where error.code == .cancelled { throw CancellationError() }
        catch let error as URLError {
            throw CineError.network(error.code == .timedOut ? localized("TMDB не ответил вовремя. Повторите поиск.") : localized("Нет соединения с TMDB. Локальная библиотека доступна."))
        }
    }
}
