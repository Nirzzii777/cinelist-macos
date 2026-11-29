import SwiftUI
import CineCore

struct MovieDetailView: View {
    @EnvironmentObject var store: AppStore
    var movie: Movie
    @State private var deleting = false
    @State private var expanded = false
    @State private var refreshing = false
    @State private var findingFranchise = false
    @State private var rating = ""
    @State private var addRatingWatch = false
    private var events: [WatchEvent] { (store.data.index.eventsByMovie[movie.id] ?? []).sorted { ($0.day?.value ?? "") > ($1.day?.value ?? "") } }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                if !movie.overview.isEmpty {
                    Divider()
                    VStack(alignment: .leading, spacing: 9) {
                        Text(localized("О фильме")).font(.headline)
                        Text(movie.overview).font(.system(size: 14)).lineSpacing(5).lineLimit(expanded ? nil : 5).textSelection(.enabled)
                        if movie.overview.count > 350 { Button(expanded ? localized("Свернуть") : localized("Читать полностью")) { expanded.toggle() }.buttonStyle(.link) }
                    }.frame(maxWidth: 724, alignment: .leading)
                }
                if store.data.watched.contains(movie.id) { PlotRecapDetailPanel(movie: movie).id(movie.id) }
                Divider()
                HStack(alignment: .top, spacing: 16) {
                    RatingField(value: $rating, title: localized("Общая оценка фильма"))
                        .frame(maxWidth: 188, alignment: .leading)
                    VStack(alignment: .leading, spacing: 8) {
                        Button(localized("Сохранить оценку")) { saveRating() }.disabled(!rating.isEmpty && (try? Rating.parse(rating)) == nil || store.saving)
                        if !store.data.watched.contains(movie.id) { Toggle(localized("Добавить просмотр без даты"), isOn: $addRatingWatch).font(.caption) }
                    }.padding(.top, 3)
                }
                if !movie.tags.isEmpty { LazyVGrid(columns: [GridItem(.adaptive(minimum: 136), alignment: .leading)], alignment: .leading) { ForEach(movie.tags) { tag in Pill(text: tag.name, icon: "tag", color: Palette.badge(tag.color ?? "amber")) } } }
                if movie.tmdbID != nil {
                    HStack(spacing: 14) {
                        Image(systemName: "film.stack").font(.title2).foregroundStyle(Palette.accent)
                        VStack(alignment: .leading, spacing: 5) { Text(movie.tmdbCollection?.name ?? localized("Продолжение истории")).font(.headline); Text(localized("Найдите другие части и соберите франшизу.")).font(.caption).secondaryText() }
                        Spacer(); Button(findingFranchise ? localized("Проверяем…") : localized("Другие части")) { findFranchise() }.disabled(findingFranchise)
                    }.panel()
                }
                VStack(alignment: .leading, spacing: 14) {
                    SectionHeading(title: localized("В ваших коллекциях"), action: localized("Создать подборку")) { store.sheet = .collection(FilmCollection()) }
                    ForEach(store.archive.collections) { collection in Toggle(isOn: Binding(get: { collection.entries.contains { $0.movieID == movie.id } }, set: { included in
                        if included && collection.isRanking && !store.data.watched.contains(movie.id) { store.error = localized("В ручной топ можно добавить только просмотренный фильм"); return }
                        store.update { a in if let i = a.collections.firstIndex(where: { $0.id == collection.id }) { if included { a.collections[i].entries.append(CollectionEntry(movieID: movie.id)) } else { a.collections[i].entries.removeAll { $0.movieID == movie.id } }; a.collections[i].updatedAt = Date() } }
                    })) { Label(collection.title, systemImage: collection.isRanking ? "list.number" : "rectangle.stack") }.font(.callout) }
                    if store.archive.collections.isEmpty { Text(localized("Создайте первую коллекцию, чтобы собрать фильмы вместе.")).font(.callout).secondaryText() }
                }.panel()
                SectionHeading(title: localized("История просмотров"), subtitle: localized("\(events.count) просмотров · \(max(0, events.count - 1)) повторов"), action: localized("Добавить просмотр")) { store.addWatch(movie.id) }
                if events.isEmpty { Text(localized("Вы ещё не записали ни одного просмотра этого фильма.")).font(.callout).secondaryText() }
                ForEach(events) { WatchRow(event: $0, movie: movie) }
                HStack {
                    if movie.tmdbID != nil && !movie.overrides.isEmpty { Text(localized("Ручные изменения защищены")).font(.caption).secondaryText() }
                    Spacer(); Button(localized("Удалить фильм…"), role: .destructive) { deleting = true }.foregroundStyle(Palette.error)
                }.padding(.top, 12)
            }.padding(24).frame(maxWidth: 1040, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading)
        }.onAppear { rating = movie.rating.map { Rating.text($0) } ?? "" }.onChange(of: movie.rating) { _, value in rating = value.map { Rating.text($0) } ?? "" }
            .confirmationDialog(localized("Удалить «\(movie.title)»? Удалятся \(events.count) просмотров и все связи с коллекциями и очередью."), isPresented: $deleting, titleVisibility: .visible) { Button(localized("Удалить фильм"), role: .destructive) { Task { if await store.commit(localized("Фильм удалён"), { $0.removeMovie(movie.id) }) { store.selectedMovie = nil } } }; Button(localized("Отмена"), role: .cancel) {} }
    }
    private var header: some View {
        HStack(alignment: .top, spacing: 19) {
            PosterView(movie: movie, directory: store.directory, pixelSize: 550).frame(width: 148)
            VStack(alignment: .leading, spacing: 10) {
                Text(movie.title).font(.system(size: 27, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                if !movie.originalTitle.isEmpty && movie.originalTitle != movie.title {
                    Text(movie.originalTitle).font(.callout).secondaryText()
                }
                Text(movie.subtitle).font(.callout).secondaryText()
                Grid(alignment: .leading, horizontalSpacing: 13, verticalSpacing: 6) {
                    info(localized("Режиссёр"), movie.directors.map(\.name).joined(separator: ", "))
                    info(localized("Жанры"), movie.genres.map(\.name).joined(separator: ", "))
                    info(localized("Страны"), movie.countries.map(\.name).joined(separator: ", "))
                }.padding(.vertical, 3)
                if let id = movie.tmdbID, let url = URL(string: "https://www.themoviedb.org/movie/\(id)") {
                    HStack(spacing: 11) {
                        Link(localized("Страница TMDB"), destination: url)
                        Button(refreshing ? localized("Обновляем…") : localized("Обновить"), systemImage: "arrow.clockwise") { refresh() }.disabled(refreshing)
                    }.font(.caption).controlSize(.small)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 9) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { RatingBadge(rating: movie.rating); TMDBRatingBadge(rating: movie.tmdbRating) }
                    VStack(alignment: .leading, spacing: 5) { RatingBadge(rating: movie.rating); TMDBRatingBadge(rating: movie.tmdbRating) }
                }
                Button(localized("Записать просмотр"), systemImage: "plus") { store.addWatch(movie.id) }.buttonStyle(PrimaryButtonStyle()).fixedSize()
                HStack(spacing: 5) {
                    Button { store.toggleQueue(movie.id) } label: { Label(store.archive.watchlist.contains { $0.movieID == movie.id } ? localized("В очереди") : localized("В очередь"), systemImage: "bookmark") }
                    Button { store.toggleFavorite(movie.id) } label: { Image(systemName: movie.favorite ? "heart.fill" : "heart").foregroundStyle(movie.favorite ? Palette.accent : Palette.secondary) }
                        .help(movie.favorite ? localized("Убрать из избранного") : localized("В избранное"))
                    Button { store.sheet = .movie(movie) } label: { Image(systemName: "pencil") }.help(localized("Редактировать фильм"))
                }.controlSize(.small)
            }.frame(width: 206, alignment: .leading)
        }
    }
    @ViewBuilder private func info(_ title: String, _ value: String) -> some View {
        if !value.isEmpty {
            GridRow { Text(title).secondaryText(); Text(value).fixedSize(horizontal: false, vertical: true) }.font(.caption)
        }
    }
    private func saveRating() {
        do { var edit = GeneralRatingEdit(movie); edit.rating = try Rating.parse(rating); let final = edit, withWatch = addRatingWatch
            store.update(localized("Оценка сохранена")) { a in try a.saveGeneralRating(final); if withWatch && !a.isWatched(movie.id) { try a.saveWatch(WatchEvent(movieID: movie.id, day: nil), updateRating: false, removeFromQueue: false) } }
        } catch { store.error = error.localizedDescription }
    }
    private func findFranchise() {
        if let ref = movie.tmdbCollection { store.sheet = .franchise(nil, ref.name, ref.id); return }
        guard let id = movie.tmdbID else { return }; findingFranchise = true
        Task { defer { findingFranchise = false }; do {
            let remote = try await store.tmdb.details(id: id, token: store.tmdbToken ?? "")
            if let ref = remote.tmdbCollection { store.sheet = .franchise(nil, ref.name, ref.id) }
            else { store.sheet = .franchise(nil, movie.title, nil) }
        } catch { store.error = error.localizedDescription } }
    }
    private func refresh() { guard let id = movie.tmdbID else { return }; refreshing = true; Task { defer { refreshing = false }; do { let remote = try await store.tmdb.details(id: id, token: store.tmdbToken ?? ""); _ = await store.commit(localized("Метаданные обновлены"), { a in if let i = a.movies.firstIndex(where: { $0.id == movie.id }) { a.movies[i] = MetadataMerge.apply(remote, to: a.movies[i]) } }) } catch { store.error = error.localizedDescription } } }
}
