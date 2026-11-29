import Foundation
import CryptoKit
import ImageIO

public final class PosterThumbnail: @unchecked Sendable {
    public let image: CGImage
    public var byteCount: Int { image.bytesPerRow * image.height }
    init(_ image: CGImage) { self.image = image }
}

/// A bounded cache of decoded pixels, not compressed files that each view would
/// decode again. All file reads and ImageIO work stay off the main actor.
public actor PosterCache {
    public static let shared = PosterCache()
    public struct Diagnostics: Sendable {
        public let decodes: Int
        public let hits: Int
        public let cachedBytes: Int
        public let cachedImages: Int
        public let peakDownloads: Int
    }
    private struct Cached { var value: PosterThumbnail; var age: UInt64 }
    private struct Pending { let id: UUID; let task: Task<PosterThumbnail?, Never>; var readers: Set<UUID> }
    private let costLimit: Int
    private let countLimit: Int
    private let session: URLSession
    private let downloads = DownloadPermits(limit: 4)
    private var memory: [String: Cached] = [:]
    private var pending: [String: Pending] = [:]
    private var cost = 0
    private var clock: UInt64 = 0
    private var decodes = 0
    private var hits = 0
    private var activeDownloads = 0
    private var peakDownloads = 0
    private var networkAllowed = true
    public func setNetworkAllowed(_ allowed: Bool) { networkAllowed = allowed }

    public init(costLimit: Int = 32 * 1024 * 1024, countLimit: Int = 96, session: URLSession? = nil) {
        self.costLimit = max(0, costLimit); self.countLimit = max(0, countLimit)
        if let session { self.session = session } else {
            let config = URLSessionConfiguration.ephemeral
            config.httpMaximumConnectionsPerHost = 4
            config.timeoutIntervalForRequest = 15
            config.urlCache = nil
            self.session = URLSession(configuration: config)
        }
    }
    public func diagnostics() -> Diagnostics {
        Diagnostics(decodes: decodes, hits: hits, cachedBytes: cost, cachedImages: memory.count, peakDownloads: peakDownloads)
    }
    public func image(local: URL?, remote: String?, directory: URL, pixelSize: Int = 600) async -> PosterThumbnail? {
        guard !Task.isCancelled, local != nil || remote != nil else { return nil }
        let pixels = [160, 256, 400, 600, 800, 1200].first { $0 >= pixelSize } ?? 1200
        let key = "\(directory.path)|\(local?.path ?? "")|\(remote ?? "")|\(pixels)"
        clock &+= 1
        if var entry = memory[key] {
            hits += 1; entry.age = clock; memory[key] = entry; return entry.value
        }
        let reader = UUID(), requestID: UUID, task: Task<PosterThumbnail?, Never>
        if var entry = pending[key] {
            entry.readers.insert(reader); pending[key] = entry; task = entry.task; requestID = entry.id
        } else {
            requestID = UUID()
            task = Task { await self.fetch(local: local, remote: remote, directory: directory, pixels: pixels) }
            pending[key] = Pending(id: requestID, task: task, readers: [reader])
        }
        let result = await withTaskCancellationHandler {
            await task.value
        } onCancel: { Task { await self.release(key, requestID: requestID, reader: reader) } }
        let current = pending[key]?.id == requestID
        if !Task.isCancelled, current, let result { remember(result, key: key) }
        release(key, requestID: requestID, reader: reader)
        return Task.isCancelled || !current ? nil : result
    }
    private func release(_ key: String, requestID: UUID, reader: UUID) {
        guard var entry = pending[key], entry.id == requestID else { return }
        entry.readers.remove(reader)
        if entry.readers.isEmpty { entry.task.cancel(); pending[key] = nil } else { pending[key] = entry }
    }
    private func remember(_ thumbnail: PosterThumbnail, key: String) {
        if let old = memory.removeValue(forKey: key) { cost -= old.value.byteCount }
        guard thumbnail.byteCount <= costLimit, countLimit > 0 else { return }
        while cost + thumbnail.byteCount > costLimit || memory.count >= countLimit {
            guard let oldest = memory.min(by: { $0.value.age < $1.value.age }) else { break }
            cost -= oldest.value.value.byteCount; memory[oldest.key] = nil
        }
        clock &+= 1; memory[key] = Cached(value: thumbnail, age: clock); cost += thumbnail.byteCount
    }
    private func decode(_ url: URL, pixels: Int) -> PosterThumbnail? {
        guard !Task.isCancelled, let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels
              ] as CFDictionary) else { return nil }
        decodes += 1
        return PosterThumbnail(image)
    }
    private func fetch(local: URL?, remote: String?, directory: URL, pixels: Int) async -> PosterThumbnail? {
        if let local, FileManager.default.fileExists(atPath: local.path), let image = decode(local, pixels: pixels) { return image }
        guard !Task.isCancelled, let remote, let url = URL(string: remote), url.scheme == "https", url.host == "image.tmdb.org", url.path.hasPrefix("/t/p/") else { return nil }
        let digest = SHA256.hash(data: Data(remote.utf8)).map { String(format: "%02x", $0) }.joined()
        let cache = directory.appendingPathComponent("Cache", isDirectory: true)
        let file = cache.appendingPathComponent(digest + ".jpg")
        if FileManager.default.fileExists(atPath: file.path), let image = decode(file, pixels: pixels) { return image }
        guard networkAllowed else { return nil }
        guard await downloads.acquire() else { return nil }
        guard !Task.isCancelled else { await downloads.release(); return nil }
        activeDownloads += 1; peakDownloads = max(peakDownloads, activeDownloads)
        var request = URLRequest(url: url); request.timeoutInterval = 15
        let response = try? await session.data(for: request)
        activeDownloads -= 1; await downloads.release()
        guard !Task.isCancelled, let (data, response) = response, let http = response as? HTTPURLResponse,
              http.statusCode == 200, data.count <= 8 * 1024 * 1024, BackupService.isImage(data) else { return nil }
        do {
            try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            return decode(file, pixels: pixels)
        } catch { return nil }
    }
    public func clear(directory: URL) {
        let prefix = directory.path + "|"
        for key in Array(memory.keys) where key.hasPrefix(prefix) {
            if let entry = memory.removeValue(forKey: key) { cost -= entry.value.byteCount }
        }
        for key in Array(pending.keys) where key.hasPrefix(prefix) { pending.removeValue(forKey: key)?.task.cancel() }
        try? FileManager.default.removeItem(at: directory.appendingPathComponent("Cache"))
    }
}

private actor DownloadPermits {
    private let limit: Int
    private var active = 0
    private var waiters: [(UUID, CheckedContinuation<Bool, Never>)] = []
    init(limit: Int) { self.limit = limit }
    func acquire() async -> Bool {
        guard !Task.isCancelled else { return false }
        if active < limit { active += 1; return true }
        let id = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                if Task.isCancelled { continuation.resume(returning: false) }
                else { waiters.append((id, continuation)) }
            }
        } onCancel: { Task { await self.cancel(id) } }
    }
    private func cancel(_ id: UUID) {
        guard let i = waiters.firstIndex(where: { $0.0 == id }) else { return }
        waiters.remove(at: i).1.resume(returning: false)
    }
    func release() {
        if waiters.isEmpty { active -= 1 } else { waiters.removeFirst().1.resume(returning: true) }
    }
}
