import Foundation
import Testing
@testable import CineCore

private final class StubProtocol: URLProtocol {
    static let lock = NSLock()
    static var handler: ((URLRequest) throws -> (Int, Data, Double))?
    static var requests = 0
    private let stateLock = NSLock()
    private var stopped = false
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.lock(); Self.requests += 1; let handler = Self.handler; Self.lock.unlock()
        do {
            let (status, data, delay) = try handler!(request)
            DispatchQueue.global().asyncAfter(deadline: .now() + delay) { [self] in
                stateLock.lock(); defer { stateLock.unlock() }; guard !stopped else { return }
                let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
                client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed); client?.urlProtocol(self, didLoad: data); client?.urlProtocolDidFinishLoading(self)
            }
        } catch { client?.urlProtocol(self, didFailWithError: error) }
    }
    override func stopLoading() { stateLock.lock(); stopped = true; stateLock.unlock() }
}
@Suite(.serialized)
final class NetworkTests {
    private let page = Data("{\"page\":1,\"total_pages\":1,\"results\":[{\"id\":42,\"title\":\"Фильм\",\"original_title\":\"Movie\",\"overview\":\"Тест\",\"release_date\":\"2000-01-01\",\"poster_path\":null}]}".utf8)
    private func client(_ handler: @escaping (URLRequest) throws -> (Int, Data, Double)) -> TMDBClient {
        StubProtocol.lock.lock(); StubProtocol.handler = handler; StubProtocol.requests = 0; StubProtocol.lock.unlock()
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [StubProtocol.self]
        return TMDBClient(session: URLSession(configuration: config))
    }
    @Test func testSearchUsesMovieEndpointBearerAndRussianLanguage() async throws {
        let data = page
        let service = client { request in
            expectEqual(request.url?.path, "/3/search/movie"); expectEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture-only")
            expectTrue(request.url!.absoluteString.contains("ru-RU")); return (200, data, 0)
        }
        let result = try await service.search(query: "Фильм", year: 2000, token: "fixture-only")
        expectEqual(result.results.first?.id, 42); expectEqual(result.results.first?.year, 2000)
    }
    @Test func testReadAccessTokenValidationForSetup() async throws {
        let valid = client { request in
            expectEqual(request.httpMethod, "GET")
            expectEqual(request.url?.path, "/3/authentication")
            expectEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture-only")
            return (200, Data("{\"success\":true}".utf8), 0)
        }
        try await valid.check(token: "fixture-only")

        let rejected = client { _ in (401, Data(), 0) }
        do {
            try await rejected.check(token: "fixture-only")
            fail()
        } catch {
            expectTrue(error.localizedDescription.contains("API Read Access Token"))
        }
    }
    @Test func testInvalidTokenRateLimitAndNetworkFailure() async {
        for (status, message) in [(401, "Токен"), (429, "Слишком много"), (500, "недоступен")] {
            let service = client { _ in (status, Data(), 0) }
            do { _ = try await service.search(query: "film", year: nil, token: "fixture-only"); fail() } catch { expectTrue(error.localizedDescription.contains(message)) }
        }
        let service = client { _ in throw URLError(.notConnectedToInternet) }
        do { _ = try await service.search(query: "film", year: nil, token: "fixture-only"); fail() } catch { expectTrue(error.localizedDescription.contains("соединения")) }
    }
    @Test func testTimeoutHasActionableError() async {
        let service = client { _ in throw URLError(.timedOut) }
        do { _ = try await service.search(query: "film", year: nil, token: "fixture-only"); fail() } catch { expectTrue(error.localizedDescription.contains("вовремя")) }
    }
    @Test func testRequestDeduplicationAndCache() async throws {
        let data = page; let service = client { _ in (200, data, 0.03) }
        async let first = service.search(query: "film", year: nil, token: "fixture-only")
        async let second = service.search(query: "film", year: nil, token: "fixture-only")
        let (a, b) = try await (first, second); expectEqual(a.results.first?.id, b.results.first?.id)
        _ = try await service.search(query: "film", year: nil, token: "fixture-only")
        let count = StubProtocol.lock.withLock { StubProtocol.requests }; expectEqual(count, 1)
    }
    @Test func testCancelledSearchDoesNotReturnStaleResponse() async throws {
        let data = page; let service = client { _ in (200, data, 0.05) }
        let task = Task { try await service.search(query: "old", year: nil, token: "fixture-only") }
        try await Task.sleep(for: .milliseconds(10)); task.cancel()
        do { _ = try await task.value; fail("Cancelled response must not reach UI") } catch is CancellationError {} catch { fail("\(error)") }
        let fresh = try await service.search(query: "new", year: nil, token: "fixture-only"); expectEqual(fresh.results.count, 1)
    }
    @Test func testEmptyAndMalformedResponses() async throws {
        let service = client { _ in (200, Data("{\"page\":1,\"total_pages\":0,\"results\":[]}".utf8), 0) }
        let result = try await service.search(query: "nothing", year: nil, token: "fixture-only"); expectTrue(result.results.isEmpty)
        let bad = client { _ in (200, Data("not-json".utf8), 0) }
        do { _ = try await bad.search(query: "bad", year: nil, token: "fixture-only"); fail() } catch { expectTrue(error.localizedDescription.contains("прочитать")) }
    }
    @Test func collectionsUseSearchAndDetailsEndpoints() async throws {
        let data = Data(#"{"page":1,"total_pages":1,"results":[{"id":10,"name":"Серия","overview":"","poster_path":null}]}"#.utf8)
        let service = client { request in
            expectEqual(request.url?.path, "/3/search/collection")
            expectEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture-only")
            expectTrue(request.url!.absoluteString.contains("ru-RU")); expectTrue(request.url!.absoluteString.contains("include_adult=false"))
            return (200, data, 0)
        }
        let found = try await service.searchCollections(query: "Серия", token: "fixture-only")
        expectEqual(found.results.first?.id, 10)
        _ = try await service.searchCollections(query: "Серия", token: "fixture-only")
        expectEqual(StubProtocol.lock.withLock { StubProtocol.requests }, 1)
        let detail = client { request in
            expectEqual(request.url?.path, "/3/collection/10")
            return (200, Data(#"{"id":10,"name":"Серия","overview":"","parts":[{"id":42,"name":"Часть","media_type":"movie","release_date":"2000-01-01"}]}"#.utf8), 0)
        }
        expectEqual(try await detail.collectionDetails(id: 10, token: "fixture-only").orderedParts.first?.title, "Часть")
    }
    @Test func movieDetailsIncludeCollectionAndKeepPersonalRatingEmpty() async throws {
        let service = client { _ in
            let data = Data(#"{"id":42,"title":"Фильм","original_title":"Movie","release_date":"2000-01-01","runtime":100,"overview":"","genres":[],"production_countries":[],"credits":{"crew":[]},"belongs_to_collection":{"id":10,"name":"Серия","poster_path":"/series.jpg"}}"#.utf8)
            return (200, data, 0)
        }
        let movie = try await service.details(id: 42, token: "fixture-only")
        expectEqual(movie.tmdbCollection?.id, 10); expectEqual(movie.tmdbCollection?.name, "Серия"); expectNil(movie.rating)
    }
    @Test func collectionFetchSkipsExistingMoviesAndStartsAtMostThreeRequests() async throws {
        let service = client { request in
            let id = Int(request.url!.lastPathComponent)!
            let data = Data("{\"id\":\(id),\"title\":\"Part\",\"original_title\":\"Part\",\"overview\":\"\",\"genres\":[],\"production_countries\":[],\"credits\":{\"crew\":[]}}".utf8)
            return (200, data, 0.08)
        }
        let source = TMDBCollectionDetails(id: 10, name: "Series", parts: (80...86).map { TMDBCollectionPart(id: $0, title: "Part \($0)") })
        let task = Task { try await service.prepareCollectionMovies(source, selected: Set(80...86), knownIDs: [80], token: "fixture-only") }
        try await Task.sleep(for: .milliseconds(20))
        let started = StubProtocol.lock.withLock { StubProtocol.requests }
        expectTrue(started <= 3); expectTrue(started > 0)
        let movies = try await task.value
        expectEqual(movies.count, 6); expectEqual(Set(movies.compactMap(\.tmdbID)), Set(81...86))
    }
    @Test func TVSearchUsesItsOwnEndpointIdentityYearAndCache() async throws {
        let moviePage = page
        let tvPage = Data(#"{"page":1,"total_pages":2,"results":[{"id":42,"name":"Сериал","original_name":"Series","overview":"","first_air_date":"2020-02-01","vote_average":8.237}]}"#.utf8)
        let service = client { request in
            expectEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fixture-only")
            expectTrue(request.url!.absoluteString.contains("ru-RU"))
            if request.url?.path == "/3/search/tv" {
                expectTrue(request.url!.absoluteString.contains("first_air_date_year=2020")); return (200, tvPage, 0)
            }
            expectEqual(request.url?.path, "/3/search/movie"); return (200, moviePage, 0)
        }
        let tv = try await service.searchTV(query: "Сериал", year: 2020, token: "fixture-only")
        expectEqual(tv.results.first?.name, "Сериал"); expectEqual(tv.results.first?.year, 2020)
        _ = try await service.searchTV(query: "Сериал", year: 2020, token: "fixture-only")
        let movie = try await service.search(query: "Сериал", year: 2020, token: "fixture-only"); expectEqual(movie.results.first?.title, "Фильм")
        expectEqual(StubProtocol.lock.withLock { StubProtocol.requests }, 2)
        await service.clearCache(); _ = try await service.searchTV(query: "Сериал", year: 2020, token: "fixture-only")
        expectEqual(StubProtocol.lock.withLock { StubProtocol.requests }, 3)
    }
    @Test func TVDetailsKeepPersonalRatingEmptyAndBuildSeasonOutlineWithoutFetchingAllEpisodes() async throws {
        let service = client { request in
            expectEqual(request.url?.path, "/3/tv/42")
            return (200, Data(#"{"id":42,"name":"Сериал","original_name":"Series","first_air_date":"2020-01-01","overview":"Тест","episode_run_time":[45],"vote_average":7.837,"status":"Returning Series","origin_country":["US"],"genres":[{"id":18,"name":"Драма"}],"seasons":[{"season_number":0,"episode_count":1},{"season_number":1,"episode_count":2},{"season_number":2,"episode_count":3}],"next_episode_to_air":{"id":400,"season_number":2,"episode_number":2,"name":"Будущая серия","air_date":"9999-01-01","runtime":44}}"#.utf8), 0)
        }
        let series = try await service.tvDetails(id: 42, token: "fixture-only")
        expectEqual(series.tmdbID, 42); expectNil(series.rating); expectEqual(series.tmdbRating, 7.837)
        expectEqual(series.regularEpisodes.count, 5); expectEqual(series.seasons.count, 3)
        expectFalse(series.seasons[0].detailsLoaded); expectFalse(series.canWatch(series.seasons[2].episodes[2]))
        expectEqual(StubProtocol.lock.withLock { StubProtocol.requests }, 1)
    }
    @Test func TVSeasonLoadsDatesTitlesRuntimeAndRejectsWrongSeason() async throws {
        let service = client { request in
            expectEqual(request.url?.path, "/3/tv/42/season/1")
            return (200, Data(#"{"season_number":1,"name":"Первый сезон","episodes":[{"id":100,"season_number":1,"episode_number":1,"name":"Начало","air_date":"2020-01-01","runtime":48},{"id":101,"season_number":1,"episode_number":2,"name":null,"air_date":"9999-01-01","runtime":null}]}"#.utf8), 0)
        }
        let season = try await service.tvSeason(id: 42, number: 1, token: "fixture-only")
        expectTrue(season.detailsLoaded); expectEqual(season.episodes[0].title, "Начало"); expectEqual(season.episodes[0].runtime, 48)
        expectEqual(season.episodes[1].title, "Серия 2"); expectEqual(season.episodes[1].airDate?.value, "9999-01-01")
        let wrong = client { _ in (200, Data(#"{"season_number":2,"episodes":[]}"#.utf8), 0) }
        do { _ = try await wrong.tvSeason(id: 42, number: 1, token: "fixture-only"); fail() } catch { expectTrue(error.localizedDescription.contains("сезон")) }
    }
    @Test func TVRequestsRespectCancellationAndRejectMismatchedSeries() async throws {
        let wrong = client { _ in (200, Data(#"{"id":43,"name":"Другой сериал"}"#.utf8), 0) }
        do { _ = try await wrong.tvDetails(id: 42, token: "fixture-only"); fail() } catch { expectTrue(error.localizedDescription.contains("некорректный")) }
        let slow = client { _ in (200, Data(), 0.2) }
        let task = Task { try await slow.tvSeason(id: 42, number: 1, token: "fixture-only") }; task.cancel()
        do { _ = try await task.value; fail() } catch is CancellationError {} catch { fail("Expected cancellation, got \(error)") }
    }
    @Test func collectionFailureAndCancellationAreReportedWithoutPartialImport() async throws {
        let source = TMDBCollectionDetails(id: 10, name: "Series", parts: [TMDBCollectionPart(id: 81, title: "One"), TMDBCollectionPart(id: 82, title: "Two")])
        let service = client { _ in (500, Data(), 0) }
        do { _ = try await service.prepareCollectionMovies(source, selected: [81,82], knownIDs: [], token: "fixture-only"); fail() } catch { expectTrue(error.localizedDescription.contains("недоступен")) }
        let slow = client { _ in (200, Data(), 0.2) }
        let task = Task { try await slow.collectionDetails(id: 10, token: "fixture-only") }; task.cancel()
        do { _ = try await task.value; fail() } catch is CancellationError {} catch { fail("Expected cancellation") }
    }

}
