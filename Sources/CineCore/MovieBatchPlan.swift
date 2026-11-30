import Foundation

public struct MovieBatchPlan: Sendable {
    public enum Action: Equatable, Sendable {
        case addTag(Facet)
        case setPriority(Priority)
        case addToCollection(UUID)
    }

    public enum Effect: Equatable, Sendable {
        case change
        case changePriority(from: Priority)
        case alreadyApplied
        case notQueued

        public var changesMovie: Bool {
            switch self {
            case .change, .changePriority: true
            case .alreadyApplied, .notQueued: false
            }
        }
    }

    public struct Row: Equatable, Identifiable, Sendable {
        public let id: UUID
        public let title: String
        public let year: Int?
        public let effect: Effect
    }

    public let action: Action
    public let rows: [Row]
    public var changeCount: Int { rows.lazy.filter { $0.effect.changesMovie }.count }
    private let collectionTitle: String?

    public init(action requested: Action, movieIDs: Set<UUID>, in archive: Archive) throws {
        let selected = archive.movies.filter { movieIDs.contains($0.id) }
        guard !selected.isEmpty, selected.count == movieIDs.count else {
            throw CineError.invalid(localized("Проверьте выбор фильмов в библиотеке."))
        }

        var action = requested
        var collectionTitle: String?
        let effect: (Movie) -> Effect
        switch requested {
        case .addTag(let tag):
            let normalized = Facet.local(tag.name, kind: "tag")
            let existing = archive.movies.lazy.flatMap(\.tags).first {
                $0.id == tag.id || $0.name.folded == normalized.name.folded
            }
            guard !normalized.name.isEmpty, existing != nil || !normalized.name.contains(",") else {
                throw CineError.invalid(localized("Введите один тег без запятых."))
            }
            let tag = existing ?? normalized
            action = .addTag(tag)
            let name = tag.name.folded
            effect = { movie in
                movie.tags.contains { $0.id == tag.id || $0.name.folded == name } ? .alreadyApplied : .change
            }
        case .setPriority(let priority):
            let queue = Dictionary(uniqueKeysWithValues: archive.watchlist.map { ($0.movieID, $0.priority) })
            effect = { movie in
                guard let current = queue[movie.id] else { return .notQueued }
                return current == priority ? .alreadyApplied : .changePriority(from: current)
            }
        case .addToCollection(let id):
            guard let collection = archive.collections.first(where: { $0.id == id && !$0.isRanking }) else {
                throw CineError.invalid(localized("Подборка больше не найдена"))
            }
            collectionTitle = collection.title
            let members = Set(collection.entries.map(\.movieID))
            effect = { members.contains($0.id) ? .alreadyApplied : .change }
        }

        self.action = action
        self.collectionTitle = collectionTitle
        rows = selected.sorted { lhs, rhs in
            let order = lhs.title.localizedStandardCompare(rhs.title)
            if order != .orderedSame { return order == .orderedAscending }
            if lhs.year != rhs.year { return (lhs.year ?? 0) < (rhs.year ?? 0) }
            return lhs.id.uuidString < rhs.id.uuidString
        }.map { Row(id: $0.id, title: $0.title, year: $0.year, effect: effect($0)) }
    }

    public func apply(to archive: inout Archive) throws {
        guard let current = try? MovieBatchPlan(action: action, movieIDs: Set(rows.map(\.id)), in: archive),
              current.action == action, current.rows == rows, current.collectionTitle == collectionTitle else {
            throw CineError.invalid(localized("Библиотека изменилась. Проверьте предпросмотр и повторите."))
        }
        let changed = rows.filter { $0.effect.changesMovie }.map(\.id)
        guard !changed.isEmpty else { return }

        switch action {
        case .addTag(let tag):
            let ids = Set(changed)
            let updatedAt = Date()
            for index in archive.movies.indices where ids.contains(archive.movies[index].id) {
                archive.movies[index].tags.append(tag)
                archive.movies[index].updatedAt = updatedAt
            }
        case .setPriority(let priority):
            let ids = Set(changed)
            for index in archive.watchlist.indices where ids.contains(archive.watchlist[index].movieID) {
                archive.watchlist[index].priority = priority
            }
        case .addToCollection(let id):
            try archive.addMovies(changed, to: id)
        }
    }
}
