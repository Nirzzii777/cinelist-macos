import Foundation
import Testing
import ImageIO
@testable import CineCore

@Suite(.serialized)
final class PosterCacheTests {
    private var directories: [URL] = []
    deinit { for path in directories { try? FileManager.default.removeItem(at: path) } }
    private func folder() throws -> URL {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("CINELIST-posters-\(UUID())")
        try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true); directories.append(path); return path
    }
    private func poster(_ folder: URL, _ name: String = "poster.jpg") throws -> URL {
        let path = folder.appendingPathComponent(name)
        let context = CGContext(data: nil, width: 600, height: 900, bitsPerComponent: 8, bytesPerRow: 2400, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.2, green: 0.3, blue: 0.4, alpha: 1)); context.fill(CGRect(x: 0, y: 0, width: 600, height: 900))
        let output = CGImageDestinationCreateWithURL(path as CFURL, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(output, context.makeImage()!, nil)
        guard CGImageDestinationFinalize(output) else { throw CineError.invalid("Не создана тестовая картинка") }
        return path
    }
    @Test func listThumbnailIsSmallerAndRepeatedViewDoesNotDecodeAgain() async throws {
        let dir = try folder(), path = try poster(dir), cache = PosterCache()
        let original = try Data(contentsOf: path)
        let large = try #require(await cache.image(local: path, remote: nil, directory: dir, pixelSize: 600))
        let small = try #require(await cache.image(local: path, remote: nil, directory: dir, pixelSize: 160))
        let reused = try #require(await cache.image(local: path, remote: nil, directory: dir, pixelSize: 160))
        expectTrue(small === reused); expectTrue(small.byteCount < large.byteCount / 8)
        expectTrue(max(small.image.width, small.image.height) <= 160)
        let diagnostics = await cache.diagnostics(); expectEqual(diagnostics.decodes, 2); expectEqual(diagnostics.hits, 1)
        expectEqual(try Data(contentsOf: path), original)
    }
    @Test func decodedCacheHasHardMemoryBudgetAndEvictsOldest() async throws {
        let dir = try folder(), source = try poster(dir), cache = PosterCache(costLimit: 1200000, countLimit: 2)
        for i in 0..<3 {
            let path = dir.appendingPathComponent("copy\(i).jpg"); try FileManager.default.copyItem(at: source, to: path)
            _ = await cache.image(local: path, remote: nil, directory: dir)
        }
        let diagnostics = await cache.diagnostics(); expectTrue(diagnostics.cachedBytes <= 1200000); expectEqual(diagnostics.cachedImages, 1)
        _ = await cache.image(local: dir.appendingPathComponent("copy0.jpg"), remote: nil, directory: dir)
        let after = await cache.diagnostics(); expectEqual(after.decodes, 4)
    }
    @Test func simultaneousConsumersShareOneDownloadAndDecode() async throws {
        let dir = try folder(), fixture = try Data(contentsOf: poster(dir)), cache = networkCache(data: fixture)
        await withTaskGroup(of: PosterThumbnail?.self) { group in
            for _ in 0..<12 { group.addTask { await cache.image(local: nil, remote: "https://image.tmdb.org/t/p/w500/shared.jpg", directory: dir) } }
            for await value in group { expectTrue(value != nil) }
        }
        let diagnostics = await cache.diagnostics(); expectEqual(diagnostics.decodes, 1)
        expectEqual(PosterProtocol.counts().requests, 1)
    }
    @Test func parallelDownloadsAreBounded() async throws {
        let dir = try folder(), fixture = try Data(contentsOf: poster(dir)), cache = networkCache(data: fixture)
        await withTaskGroup(of: PosterThumbnail?.self) { group in
            for i in 0..<12 { group.addTask { await cache.image(local: nil, remote: "https://image.tmdb.org/t/p/w500/\(i).jpg", directory: dir) } }
            for await value in group { expectTrue(value != nil) }
        }
        let diagnostics = await cache.diagnostics(); expectTrue(diagnostics.peakDownloads <= 4)
        expectTrue(PosterProtocol.counts().peak <= 4); expectEqual(PosterProtocol.counts().requests, 12)
    }
    @Test func leavingScreenCancelsDownloadsAndWaitingRequests() async throws {
        let dir = try folder(), fixture = try Data(contentsOf: poster(dir)), cache = networkCache(data: fixture, delay: 0.3)
        let tasks = (0..<12).map { i in Task { await cache.image(local: nil, remote: "https://image.tmdb.org/t/p/w500/\(i).jpg", directory: dir) } }
        try await Task.sleep(for: .milliseconds(30)); tasks.forEach { $0.cancel() }
        for task in tasks { expectNil(await task.value) }
        try await Task.sleep(for: .milliseconds(30))
        let counts = PosterProtocol.counts(); expectEqual(counts.active, 0); expectTrue(counts.requests <= 4)
    }
    private func networkCache(data: Data, delay: Double = 0.04) -> PosterCache {
        PosterProtocol.configure(data, delay: delay)
        let config = URLSessionConfiguration.ephemeral; config.protocolClasses = [PosterProtocol.self]
        return PosterCache(session: URLSession(configuration: config))
    }
}

private final class PosterProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var data = Data()
    private static var delay: Double = 0
    private static var requests = 0, active = 0, peak = 0
    private let stateLock = NSLock()
    private var finished = false
    static func configure(_ data: Data, delay: Double) {
        lock.withLock { self.data = data; self.delay = delay; requests = 0; active = 0; peak = 0 }
    }
    static func counts() -> (requests: Int, active: Int, peak: Int) { lock.withLock { (requests, active, peak) } }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let response = Self.lock.withLock { () -> (Data, Double) in Self.requests += 1; Self.active += 1; Self.peak = max(Self.peak, Self.active); return (Self.data, Self.delay) }
        DispatchQueue.global().asyncAfter(deadline: .now() + response.1) { [self] in
            stateLock.lock(); defer { stateLock.unlock() }; guard !finished else { return }; finished = true
            Self.lock.withLock { Self.active -= 1 }
            let header = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "image/jpeg"])!
            client?.urlProtocol(self, didReceive: header, cacheStoragePolicy: .notAllowed); client?.urlProtocol(self, didLoad: response.0); client?.urlProtocolDidFinishLoading(self)
        }
    }
    override func stopLoading() {
        stateLock.lock(); defer { stateLock.unlock() }; guard !finished else { return }; finished = true
        Self.lock.withLock { Self.active -= 1 }
    }
}
