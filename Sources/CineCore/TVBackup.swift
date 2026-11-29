import Foundation

public struct TVBackupEnvelope: Codable, Sendable {
    public var format = "CINELIST-SERIES-BACKUP"
    public var version = 1
    public var createdAt = Date()
    public var archive: TVArchive
    public var images: [String: Data]
    public init(archive: TVArchive, images: [String: Data]) { self.archive = archive; self.images = images }
}
public enum TVBackup {
    public static func encode(_ archive: TVArchive, directory: URL) throws -> Data {
        try TVValidation.archive(archive); var images: [String: Data] = [:], total = 0
        for path in Set(archive.series.compactMap(\.poster)) {
            try Validation.imagePath(path); let data = try Data(contentsOf: directory.appendingPathComponent(path)); total += data.count
            guard data.count <= 16 * 1024 * 1024, total <= 175 * 1024 * 1024, BackupService.isImage(data) else { throw CineError.invalid(localized("Проверьте размер и формат изображений сериалов")) }
            images[path] = data
        }
        let data = try JSONEncoder().encode(TVBackupEnvelope(archive: archive, images: images))
        guard data.count <= BackupService.maximumSize else { throw CineError.invalid(localized("Копия сериалов превышает 250 МБ")) }; return data
    }
    public static func decode(_ data: Data) throws -> TVBackupEnvelope {
        guard data.count <= BackupService.maximumSize else { throw CineError.invalid(localized("Копия превышает 250 МБ")) }
        guard let envelope = try? JSONDecoder().decode(TVBackupEnvelope.self, from: data), envelope.format == "CINELIST-SERIES-BACKUP", envelope.version == 1 else { throw CineError.invalid(localized("Выберите резервную копию сериалов .cinelist-series. Копия фильмов сюда не подходит.")) }
        try TVValidation.archive(envelope.archive); var total = 0
        for (path, image) in envelope.images {
            try Validation.imagePath(path); total += image.count
            guard image.count <= 16 * 1024 * 1024, total <= 175 * 1024 * 1024, BackupService.isImage(image) else { throw CineError.invalid(localized("Некорректное изображение в копии сериалов")) }
        }
        guard Set(envelope.archive.series.compactMap(\.poster)).isSubset(of: Set(envelope.images.keys)) else { throw CineError.invalid(localized("В копии сериалов не хватает постеров")) }
        return envelope
    }
    public static func restore(_ envelope: TVBackupEnvelope, into repository: TVRepository) throws {
        let checked = try decode(JSONEncoder().encode(envelope)), current = try repository.load()
        let recovery = repository.directory.appendingPathComponent("Recovery")
        try FileManager.default.createDirectory(at: recovery, withIntermediateDirectories: true)
        try encode(current, directory: repository.directory).write(to: recovery.appendingPathComponent("BeforeRestore-\(UUID()).cinelist-series"), options: .atomic)
        var candidate = checked.archive, written: [URL] = [], remapping: [String: String] = [:]
        do {
            for (path, data) in checked.images {
                let newPath = "images/\(UUID()).\(URL(fileURLWithPath: path).pathExtension)"
                let destination = repository.directory.appendingPathComponent(newPath)
                try data.write(to: destination, options: .atomic); written.append(destination); remapping[path] = newPath
            }
            for i in candidate.series.indices { if let path = candidate.series[i].poster { candidate.series[i].poster = remapping[path] } }
            candidate.revision = current.revision + 1; try repository.save(candidate)
        } catch { for url in written { try? FileManager.default.removeItem(at: url) }; throw error }
    }
}
