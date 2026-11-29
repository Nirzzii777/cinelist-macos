import SwiftUI
import CineCore

struct RatingBadge: View {
    var rating: Int?
    var compact = false
    private var color: Color { rating == nil ? Palette.secondary : Palette.accent }
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if !compact { Text(localized("Моя оценка")).font(.caption2).secondaryText() }
            HStack(spacing: 5) {
                Image(systemName: "star.fill").font(.system(size: compact ? 9 : 11))
                Text(Rating.text(rating)).font(.system(size: compact ? 13 : 22, weight: .semibold)).monospacedDigit()
            }
        }.foregroundStyle(color).padding(.horizontal, compact ? 7 : 10).padding(.vertical, compact ? 4 : 6)
            .background(color.opacity(0.1), in: RoundedRectangle(cornerRadius: 4))
            .accessibilityElement(children: .ignore).accessibilityLabel(localized("Моя оценка: \(Rating.text(rating))"))
    }
}

struct TMDBRatingBadge: View {
    var rating: Double?
    var compact = false
    private var available: Bool { rating.map { $0.isFinite && $0 > 0 && $0 <= 10 } ?? false }
    private var value: String {
        guard available, let rating else { return compact ? "—" : rating == 0 ? localized("Нет оценок") : localized("Нет данных") }
        return rating.formatted(.number.precision(.fractionLength(1)).locale(InterfaceLanguage.current.locale))
    }
    private var color: Color { available ? Palette.tmdb : Palette.secondary }
    var body: some View {
        Group {
            if compact {
                HStack(spacing: 5) { Text("TMDB").font(.caption2); Text(value).font(.system(size: 12, weight: .semibold)).monospacedDigit() }
            } else {
                VStack(alignment: .leading, spacing: 3) {
                    Text(localized("Оценка TMDB")).font(.caption2).secondaryText()
                    HStack(alignment: .firstTextBaseline, spacing: 3) { Text(value).font(.system(size: available ? 22 : 13, weight: .semibold)).monospacedDigit(); if available { Text("/ 10").font(.caption2) } }
                }
            }
        }.foregroundStyle(color).padding(.horizontal, compact ? 7 : 10).padding(.vertical, compact ? 4 : 6)
            .background(color.opacity(0.09), in: RoundedRectangle(cornerRadius: 4))
            .accessibilityElement(children: .ignore).accessibilityLabel(localized("Оценка пользователей TMDB: \(available ? value + localized(" из 10") : rating == 0 ? localized("пока нет оценок") : localized("нет данных"))"))
            .help(available ? localized("Сохранённая средняя оценка пользователей TMDB по шкале от 0 до 10. Обновляется кнопкой «Обновить из TMDB» в карточке фильма.") : rating == 0 ? localized("Пользователи TMDB ещё не оценили этот фильм.") : localized("Рейтинг TMDB не загружен. Для фильма из TMDB используйте «Обновить из TMDB» в его карточке."))
    }
}

struct AchievementMedallion: View {
    var icon: String
    var color: Color
    var earned: Bool
    var size: CGFloat = 60
    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [color.opacity(earned ? 0.3 : 0.1), Palette.surface], startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().stroke(color.opacity(earned ? 0.7 : 0.2), lineWidth: 1).padding(3)
            Circle().stroke(color.opacity(0.15), style: StrokeStyle(lineWidth: 1, dash: [2, 5])).padding(8)
            Image(systemName: icon).font(.system(size: size * 0.34, weight: .medium)).symbolRenderingMode(.hierarchical).foregroundStyle(earned ? color : Palette.secondary)
            if earned { Image(systemName: "checkmark.seal.fill").font(.system(size: size * 0.24)).foregroundStyle(color).background(Palette.surface, in: Circle()).offset(x: size * 0.33, y: size * 0.33) }
        }.frame(width: size, height: size).shadow(color: color.opacity(earned ? 0.12 : 0), radius: 12, y: 4).accessibilityHidden(true)
    }
}

struct CollectionArtwork: View {
    @EnvironmentObject var store: AppStore
    var collection: FilmCollection
    var height: CGFloat = 150
    var body: some View {
        GeometryReader { proxy in
            if let cover = collection.cover ?? collection.remoteCover {
                PosterView(movie: artwork(cover), directory: store.directory, pixelSize: 400).frame(width: proxy.size.width, height: height).clipped()
            } else if !collection.entries.isEmpty {
                HStack(spacing: 4) {
                    ForEach(Array(collection.entries.prefix(3))) { entry in
                        if let movie = store.data.byID[entry.movieID] { PosterView(movie: movie, directory: store.directory, pixelSize: 256).frame(width: max(40, (proxy.size.width - 8) / 3), height: height).clipped() }
                    }
                    Spacer(minLength: 0)
                }
            } else {
                RoundedRectangle(cornerRadius: 10).fill(LinearGradient(colors: [Palette.accent.opacity(0.18), Palette.raised], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay { Image(systemName: collection.isFranchise ? "film.stack" : "rectangle.stack").font(.system(size: 36, weight: .ultraLight)).foregroundStyle(Palette.accent) }
            }
        }.frame(height: height).clipShape(RoundedRectangle(cornerRadius: 10)).accessibilityHidden(true)
    }
    private func artwork(_ path: String) -> Movie { var movie = Movie(title: collection.title); if path.hasPrefix("https://") { movie.remotePoster = path } else { movie.poster = path }; return movie }
}

struct PrioritySelector: View {
    @Binding var priority: Priority
    var body: some View {
        HStack(spacing: 8) {
            ForEach(Priority.allCases.reversed(), id: \.self) { value in
                Button { priority = value } label: {
                    HStack(spacing: 6) { Image(systemName: value == .high ? "flame.fill" : value == .normal ? "bookmark.fill" : "leaf"); Text(value.title).fontWeight(priority == value ? .semibold : .regular) }
                        .font(.system(size: 12)).frame(maxWidth: .infinity).padding(.vertical, 11)
                        .foregroundStyle(priority == value ? Palette.accent : Palette.secondary)
                        .background(priority == value ? Palette.accent.opacity(0.12) : Palette.surface, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(priority == value ? Palette.accent.opacity(0.65) : Palette.border, lineWidth: 0.6))
                }.buttonStyle(.plain).accessibilityAddTraits(priority == value ? .isSelected : []).accessibilityLabel(localized("Приоритет: \(value.title)"))
            }
        }
    }
}

struct GeneralRatingEditor: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    var movie: Movie
    @State private var text: String
    init(movie: Movie) { self.movie = movie; _text = State(initialValue: movie.rating.map { Rating.text($0) } ?? "") }
    var body: some View {
        FormShell(title: localized("Ваша оценка"), subtitle: movie.title, canSave: text.isEmpty || (try? Rating.parse(text)) != nil,
                  dirty: text != (movie.rating.map { Rating.text($0) } ?? ""), save: save) {
            VStack(alignment: .leading, spacing: 24) {
                HStack(spacing: 22) { PosterView(movie: movie, directory: store.directory, pixelSize: 256).frame(width: 88); VStack(alignment: .leading, spacing: 12) { Text(movie.title).font(.title2); Text(movie.subtitle).font(.callout).secondaryText(); RatingBadge(rating: movie.rating) } }
                RatingField(value: $text, title: localized("Общая оценка фильма"))
                Text(localized("Одна оценка для карточки, дневника и всех ваших рейтингов.")).font(.callout).secondaryText()
            }.textFieldStyle(.roundedBorder)
        }
    }
    private func save() {
        do { var edit = GeneralRatingEdit(movie); edit.rating = try Rating.parse(text); let final = edit
            Task { if await store.commit(localized("Оценка сохранена"), { try $0.saveGeneralRating(final) }) { dismiss() } }
        } catch { store.error = error.localizedDescription }
    }
}
