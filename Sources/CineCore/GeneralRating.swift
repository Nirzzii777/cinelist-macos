import Foundation

public struct GeneralRatingEdit: Equatable, Sendable {
    public let movieID: UUID
    public let originalRating: Int?
    public var rating: Int?
    public init(_ movie: Movie) {
        movieID = movie.id; originalRating = movie.rating; rating = movie.rating
    }
    public var hasChanges: Bool { rating != originalRating }
}

extension Archive {
    public mutating func saveGeneralRating(_ edit: GeneralRatingEdit, now: Date = Date()) throws {
        guard let i = movies.firstIndex(where: { $0.id == edit.movieID }) else { throw CineError.invalid(localized("Фильм больше не найден в библиотеке.")) }
        guard edit.rating == nil || (2...20).contains(edit.rating!) else { throw CineError.invalid(localized("Оценка — от 1 до 10 с шагом 0,5")) }
        guard movies[i].rating == edit.originalRating else { throw CineError.invalid(localized("Оценка уже изменилась в другом окне. Откройте карточку заново, чтобы увидеть актуальное значение.")) }
        guard edit.hasChanges else { return }
        movies[i].rating = edit.rating; movies[i].updatedAt = now
    }

    /// A new viewing has no separate rating. Existing historical event fields are
    /// preserved when editing a viewing; the only editable rating is the film's.
    public mutating func saveViewing(_ event: WatchEvent, filmRating: GeneralRatingEdit? = nil, removeFromQueue: Bool) throws {
        guard filmRating == nil || filmRating!.movieID == event.movieID else { throw CineError.invalid(localized("Оценка относится к другому фильму.")) }
        var candidate = self
        if let filmRating { try candidate.saveGeneralRating(filmRating) }
        try candidate.saveWatch(event, updateRating: false, removeFromQueue: removeFromQueue)
        self = candidate
    }
}
