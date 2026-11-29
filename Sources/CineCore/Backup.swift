import Foundation
import ImageIO

public struct BackupEnvelope: Codable, Sendable {
    public var format = "CINELIST"
    public var version = 1
    public var createdAt = Date()
    public var archive: Archive
    public var images: [String: Data]
    public init(archive: Archive, images: [String: Data]) { self.archive = archive; self.images = images }
}
public enum BackupService {
    public static let maximumSize = 250 * 1024 * 1024
    public static func encode(archive: Archive, directory: URL) throws -> Data {
        var images: [String: Data] = [:]
        let paths = Set(archive.movies.compactMap(\.poster) + archive.collections.compactMap(\.cover))
        var size = 0
        for path in paths {
            try Validation.imagePath(path)
            let data = try Data(contentsOf: directory.appendingPathComponent(path))
            size += data.count
            guard data.count <= 16 * 1024 * 1024, size <= 175 * 1024 * 1024 else { throw CineError.invalid(localized("Изображения превышают допустимый размер копии (175 МБ)")) }
            images[path] = data
        }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(BackupEnvelope(archive: archive, images: images))
        guard data.count <= maximumSize else { throw CineError.invalid(localized("Резервная копия больше 250 МБ")) }
        return data
    }
    public static func inspect(_ url: URL) throws -> BackupEnvelope {
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true, let size = values.fileSize, size <= maximumSize else { throw CineError.invalid(localized("Выберите файл CINELIST размером до 250 МБ")) }
        return try decode(Data(contentsOf: url))
    }
    public static func decode(_ data: Data) throws -> BackupEnvelope {
        guard data.count <= maximumSize else { throw CineError.invalid(localized("Слишком большой архив")) }
        var envelope: BackupEnvelope
        do { envelope = try JSONDecoder().decode(BackupEnvelope.self, from: data) }
        catch { throw CineError.invalid(localized("Копия повреждена или имеет неизвестный формат. Текущая библиотека сохранена.")) }
        guard envelope.format == "CINELIST", envelope.version == 1 else { throw CineError.invalid(localized("Версия резервной копии не поддерживается")) }
        // Version-1 movie notes are deliberately ignored by the new Movie decoder.
        // All remaining entities, IDs, ratings and images retain their meaning.
        guard [1, 2, 3, 4].contains(envelope.archive.schemaVersion) else { throw CineError.invalid(localized("Версия данных резервной копии не поддерживается")) }
        envelope.archive.schemaVersion = 4
        try Validation.archive(envelope.archive)
        var total = 0
        for (path, image) in envelope.images {
            try Validation.imagePath(path); total += image.count
            guard image.count <= 16 * 1024 * 1024, total <= 175 * 1024 * 1024, isImage(image) else { throw CineError.invalid(localized("Повреждённое или слишком большое изображение в копии")) }
        }
        for path in Set(envelope.archive.movies.compactMap(\.poster) + envelope.archive.collections.compactMap(\.cover)) {
            guard envelope.images[path] != nil else { throw CineError.invalid(localized("В копии отсутствует изображение \(path)")) }
        }
        return envelope
    }
    public static func restore(_ envelope: BackupEnvelope, into repository: SQLiteRepository) throws {
        // Validate again before any mutations. New image names never overwrite existing
        // files; all DB references change together in one SQLite transaction.
        let encoder = JSONEncoder()
        let checked = try decode(encoder.encode(envelope))
        let current = try repository.load()
        let recovery = repository.directory.appendingPathComponent("Recovery", isDirectory: true)
        try FileManager.default.createDirectory(at: recovery, withIntermediateDirectories: true)
        let automatic = recovery.appendingPathComponent("BeforeRestore-\(UUID()).cinelist")
        try encode(archive: current, directory: repository.directory).write(to: automatic, options: .atomic)
        var archive = checked.archive
        var remapping: [String: String] = [:]
        var written: [URL] = []
        do {
            for (path, data) in checked.images {
                let newPath = "images/\(UUID()).\(URL(fileURLWithPath: path).pathExtension)"
                let url = repository.directory.appendingPathComponent(newPath)
                try data.write(to: url, options: .atomic); written.append(url); remapping[path] = newPath
            }
            for i in archive.movies.indices { if let p = archive.movies[i].poster { archive.movies[i].poster = remapping[p] } }
            for i in archive.collections.indices { if let p = archive.collections[i].cover { archive.collections[i].cover = remapping[p] } }
            archive.revision = current.revision + 1
            _ = RuleEngine.reconcile(&archive)
            try repository.save(archive)
        } catch {
            for url in written { try? FileManager.default.removeItem(at: url) }
            throw error
        }
    }
    public static func isImage(_ data: Data) -> Bool {
        let bytes = Array(data.prefix(8))
        guard bytes.starts(with: [0xff, 0xd8, 0xff]) || bytes.starts(with: [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 20000, height <= 20000, width * height <= 25000000 else { return false }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 32] as CFDictionary) != nil
    }
}
