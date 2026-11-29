import Foundation

public struct TMDBCollectionSearchResult: Codable, Identifiable, Sendable {
    public var id: Int
    public var name: String
    public var overview: String?
    public var poster_path: String?
    public var imageURL: String? { poster_path.map { "https://image.tmdb.org/t/p/w500\($0)" } }
}
public struct TMDBCollectionPage: Codable, Sendable {
    public var page: Int
    public var total_pages: Int
    public var results: [TMDBCollectionSearchResult]
}
public struct TMDBCollectionPart: Codable, Identifiable, Sendable {
    public var id: Int
    public var title: String
    public var releaseDate: String?
    public var posterPath: String?
    public var overview: String
    public var mediaType: String?
    public var year: Int? { releaseDate.flatMap { Int($0.prefix(4)) } }
    public var imageURL: String? { posterPath.map { "https://image.tmdb.org/t/p/w500\($0)" } }
    public init(id: Int, title: String, releaseDate: String? = nil, posterPath: String? = nil, overview: String = "") {
        self.id = id; self.title = title; self.releaseDate = releaseDate; self.posterPath = posterPath; self.overview = overview
    }
    enum CodingKeys: String, CodingKey { case id, title, name, original_title, original_name, release_date, poster_path, overview, media_type }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? c.decodeIfPresent(String.self, forKey: .name) ?? c.decodeIfPresent(String.self, forKey: .original_title) ?? c.decodeIfPresent(String.self, forKey: .original_name) ?? localized("Фильм \(id)")
        releaseDate = try c.decodeIfPresent(String.self, forKey: .release_date); posterPath = try c.decodeIfPresent(String.self, forKey: .poster_path)
        overview = try c.decodeIfPresent(String.self, forKey: .overview) ?? ""; mediaType = try c.decodeIfPresent(String.self, forKey: .media_type)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self); try c.encode(id, forKey: .id); try c.encode(title, forKey: .title)
        try c.encodeIfPresent(releaseDate, forKey: .release_date); try c.encodeIfPresent(posterPath, forKey: .poster_path)
        try c.encode(overview, forKey: .overview); try c.encodeIfPresent(mediaType, forKey: .media_type)
    }
}
public struct TMDBCollectionDetails: Codable, Sendable {
    public var id: Int
    public var name: String
    public var overview: String
    public var poster_path: String?
    public var parts: [TMDBCollectionPart]
    public init(id: Int, name: String, overview: String = "", posterPath: String? = nil, parts: [TMDBCollectionPart]) {
        self.id = id; self.name = name; self.overview = overview; poster_path = posterPath; self.parts = parts
    }
    public var imageURL: String? { poster_path.map { "https://image.tmdb.org/t/p/w500\($0)" } }
    public var orderedParts: [TMDBCollectionPart] {
        var seen = Set<Int>()
        return parts.filter { ($0.mediaType == nil || $0.mediaType == "movie") && $0.id > 0 && seen.insert($0.id).inserted }.sorted {
            let a = $0.releaseDate.flatMap { $0.isEmpty ? nil : $0 } ?? "9999-99-99"
            let b = $1.releaseDate.flatMap { $0.isEmpty ? nil : $0 } ?? "9999-99-99"
            if a != b { return a < b }; return $0.title == $1.title ? $0.id < $1.id : $0.title < $1.title
        }
    }
}
