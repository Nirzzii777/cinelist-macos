import SwiftUI
import CineCore

struct WatchlistView: View {
    @EnvironmentObject var store: AppStore
    private var entries: [WatchlistEntry] {
        let ids = Set(store.visibleMovies.map(\.id))
        return store.archive.watchlist.filter { store.search.isEmpty || ids.contains($0.movieID) }.sorted { $0.priority == $1.priority ? $0.createdAt < $1.createdAt : $0.priority.rawValue > $1.priority.rawValue }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(localized("В очереди: \(entries.count)")).font(.callout).secondaryText()
                    Spacer()
                    Button(localized("Добавить фильм")) { store.sheet = .plannedMovie(Movie(), .normal) }
                    Button { store.sheet = .tonight } label: { Label(localized("На вечер"), systemImage: "shuffle") }.buttonStyle(PrimaryButtonStyle())
                }
                if entries.isEmpty { EmptyState(icon: "bookmark", title: localized("Очередь пуста"), detail: localized("Добавьте фильм в очередь из его карточки.")) }
                LazyVStack(spacing: 8) { ForEach(entries) { entry in if let movie = store.data.byID[entry.movieID] { QueueRow(entry: entry, movie: movie) } } }
            }.padding(24)
        }
    }
}
struct QueueRow: View {
    @EnvironmentObject var store: AppStore
    var entry: WatchlistEntry
    var movie: Movie
    @State private var note = ""
    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            Button { store.show(movie.id) } label: { PosterView(movie: movie, directory: store.directory, pixelSize: 256).frame(width: 65) }.buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 10) {
                Button(movie.title) { store.show(movie.id) }.buttonStyle(.plain).font(.headline)
                Text(movie.subtitle + (store.data.watched.contains(movie.id) ? localized(" · Для пересмотра") : "")).font(.caption).secondaryText()
                TMDBRatingBadge(rating: movie.tmdbRating, compact: true)
                HStack { TextField(localized("Заметка для будущего просмотра"), text: $note).textFieldStyle(.plain).font(.caption); if note != entry.note { Button(localized("Сохранить")) { saveNote() }.controlSize(.small) } }.padding(7).background(Palette.background, in: RoundedRectangle(cornerRadius: 6))
            }
            Spacer(minLength: 5)
            VStack(alignment: .trailing, spacing: 12) {
                Picker(localized("Приоритет"), selection: Binding(get: { entry.priority }, set: { p in store.update { a in if let i = a.watchlist.firstIndex(where: { $0.movieID == movie.id }) { a.watchlist[i].priority = p } } })) { ForEach(Priority.allCases.reversed(), id: \.self) { Text($0.title).tag($0) } }.labelsHidden().frame(width: 100).controlSize(.small)
                HStack { Button(localized("Просмотр")) { store.addWatch(movie.id) }; Button { store.toggleQueue(movie.id) } label: { Image(systemName: "bookmark.slash") }.help(localized("Убрать из очереди")) }.controlSize(.small)
                Text(Day(date: entry.createdAt).display).font(.system(size: 9)).secondaryText()
            }
        }.padding(16).background(Palette.surface, in: RoundedRectangle(cornerRadius: 10)).onAppear { note = entry.note }.onChange(of: entry.note) { _, value in note = value }
    }
    private func saveNote() { store.update { a in if let i = a.watchlist.firstIndex(where: { $0.movieID == movie.id }) { a.watchlist[i].note = note } } }
}
private struct DiaryRequest: Hashable { var revision: Int; var query: DiaryQuery }
struct DiaryView: View {
    @EnvironmentObject var store: AppStore
    @State private var query = DiaryQuery()
    @State private var result = DiaryResult.calculate(Archive())
    @State private var calculating = false
    private var request: DiaryRequest { var q = query; q.search = store.search; return DiaryRequest(revision: store.data.analyticsRevision, query: q) }
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                ArchiveMetrics(items: [
                    (localized("Просмотры"), String(result.watches)),
                    (localized("Фильмы"), String(result.uniqueMovies)),
                    (localized("Часы"), (Double(result.knownMinutes) / 60).formatted(.number.precision(.fractionLength(1)))),
                    (localized("Средняя оценка"), result.averageRating.map { $0.formatted(.number.precision(.fractionLength(2))) } ?? "—")
                ])
                HStack(spacing: 16) {
                    Picker(localized("Месяц"), selection: $query.month) { Text(localized("Вся история")).tag(String?.none); ForEach(result.months, id: \.self) { Text(diaryMonthTitle($0)).tag(Optional($0)) } }.labelsHidden().frame(maxWidth: 250).disabled(query.undatedOnly)
                    Toggle(localized("Без даты"), isOn: $query.undatedOnly).toggleStyle(.checkbox).font(.caption)
                    Toggle(localized("Избранные"), isOn: $query.favoritesOnly).toggleStyle(.checkbox).font(.caption)
                    Spacer(minLength: 0)
                    if calculating { ProgressView().controlSize(.small) }
                    Button(localized("Записать просмотр"), systemImage: "plus") { store.sheet = .pickWatch }.buttonStyle(PrimaryButtonStyle())
                }
                if result.unknownRuntime > 0 { Text(localized("Сеансы без известной длительности: \(result.unknownRuntime). Время рассчитано по текущим данным фильмов.")).font(.caption).secondaryText() }
                if result.sections.isEmpty && !calculating {
                    EmptyState(icon: "calendar", title: store.archive.events.isEmpty ? localized("Нет записей о просмотрах") : localized("Просмотры не найдены"),
                               detail: store.archive.events.isEmpty ? localized("Запишите первый просмотр. Дату можно оставить неизвестной.") : localized("Измените месяц, поиск или фильтры."))
                }
                ForEach(result.sections) { section in
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text(section.id == "unknown" ? localized("Без точной даты") : diaryMonthTitle(section.id)).font(.headline)
                        Spacer()
                        Text(localized("\(section.events.count) просмотров · \(section.knownMinutes / 60) ч")).font(.caption).secondaryText().fixedSize()
                    }.padding(.top, 8)
                    LazyVStack(spacing: 0) {
                        Divider()
                        ForEach(section.events) { event in
                            if let movie = store.data.byID[event.movieID] {
                                WatchRow(event: event, movie: movie)
                                Divider()
                            }
                        }
                    }
                }
            }.padding(24)
        }.task(id: request) {
            calculating = true; let archive = store.archive, index = store.data.index, q = request.query
            try? await Task.sleep(for: .milliseconds(150)); guard !Task.isCancelled else { return }
            let work = Task.detached(priority: .userInitiated) { DiaryResult.calculate(archive, query: q, index: index) }
            let value = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard !Task.isCancelled else { return }; result = value; calculating = false
        }
    }
}

func diaryMonthTitle(_ key: String) -> String {
    guard let day = try? Day(key + "-01") else { return key }
    return day.date.formatted(.dateTime.month(.wide).year().locale(InterfaceLanguage.current.locale)).capitalized
}
struct WatchRow: View {
    @EnvironmentObject var store: AppStore
    var event: WatchEvent
    var movie: Movie
    @State private var deleting = false
    @State private var showNote = false
    var body: some View {
        HStack(alignment: .center, spacing: 15) {
            Text(event.day?.display ?? localized("Без даты")).font(.caption).monospacedDigit().secondaryText().frame(width: 76, alignment: .leading)
            Button { store.show(movie.id) } label: { PosterView(movie: movie, directory: store.directory, pixelSize: 160).frame(width: 42) }.buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 7) {
                Button(movie.title) { store.show(movie.id) }.buttonStyle(.plain).font(.system(size: 15, weight: .semibold)).multilineTextAlignment(.leading).lineLimit(2)
                Text(movie.subtitle).font(.caption).secondaryText()
                HStack(spacing: 9) {
                    if (store.data.index.eventsByMovie[movie.id]?.count ?? 0) > 1 { Label(localized("\(store.data.index.eventsByMovie[movie.id]?.count ?? 0) сеанса"), systemImage: "arrow.counterclockwise").font(.system(size: 9)).secondaryText() }
                    if movie.favorite { Image(systemName: "heart.fill").font(.system(size: 9)).foregroundStyle(Palette.accent) }
                    if !event.note.isEmpty { Button { showNote.toggle() } label: { Label(localized("Заметка к сеансу"), systemImage: "text.bubble").font(.system(size: 10)) }.buttonStyle(.plain).foregroundStyle(Palette.secondary).popover(isPresented: $showNote) { ScrollView { Text(verbatim: event.note).font(.body).lineSpacing(5).textSelection(.enabled).frame(width: 320, alignment: .leading).padding(20) }.frame(maxHeight: 400) } }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 7) {
                Button { store.sheet = .rating(movie.id) } label: { RatingBadge(rating: movie.rating) }.buttonStyle(.plain).help(localized("Изменить общую оценку фильма"))
                TMDBRatingBadge(rating: movie.tmdbRating, compact: true)
            }
            Menu { Button(localized("Редактировать сеанс")) { store.sheet = .watch(event, true) }; Button(localized("Ещё один просмотр")) { store.addWatch(movie.id) }; Button(localized("Удалить сеанс…"), role: .destructive) { deleting = true } } label: { Image(systemName: "ellipsis").frame(width: 12) }.menuStyle(.borderlessButton).fixedSize()
        }.padding(.horizontal, 11).padding(.vertical, 9).background(Palette.surface.opacity(0.48))
            .confirmationDialog(localized("Удалить этот просмотр? Общая оценка фильма сохранится."), isPresented: $deleting, titleVisibility: .visible) { Button(localized("Удалить просмотр"), role: .destructive) { store.update(localized("Просмотр удалён")) { a in a.events.removeAll { $0.id == event.id } } }; Button(localized("Отмена"), role: .cancel) {} }
    }
}

struct PickWatchMovieView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    private var movies: [Movie] { store.archive.movies.filter { query.isEmpty || $0.title.folded.contains(query.folded) || $0.originalTitle.folded.contains(query.folded) }.sorted { $0.title < $1.title } }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack { Text(localized("Что вы посмотрели?")).font(.title2.weight(.semibold)); Spacer(); Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(.plain).keyboardShortcut(.cancelAction) }
            TextField(localized("Найти фильм в библиотеке"), text: $query).textFieldStyle(.roundedBorder)
            ScrollView { LazyVStack(spacing: 8) { ForEach(movies) { movie in Button { store.addWatch(movie.id) } label: { HStack(spacing: 14) { PosterView(movie: movie, directory: store.directory, pixelSize: 160).frame(width: 38); VStack(alignment: .leading, spacing: 5) { Text(movie.title).font(.callout); Text(movie.subtitle).font(.caption).secondaryText() }; Spacer(); RatingBadge(rating: movie.rating, compact: true); Image(systemName: "chevron.right").font(.caption).secondaryText() }.padding(10).background(Palette.surface, in: RoundedRectangle(cornerRadius: 9)) }.buttonStyle(.plain) } } }
            if movies.isEmpty { Text(localized("Добавьте фильм в библиотеку или измените поиск.")).font(.callout).secondaryText() }
        }.padding(24).frame(width: 650, height: 640).background(Palette.background)
    }
}

struct TonightView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var genre: String?
    @State private var maxRuntime: Int?
    @State private var priority: Priority?
    @State private var rewatches = false
    @State private var randomID: UUID?
    private var candidates: [Movie] { LibraryQuery.tonight(store.archive, genre: genre, maxRuntime: maxRuntime, priority: priority, allowRewatches: rewatches, index: store.data.index) }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack { VStack(alignment: .leading, spacing: 5) { Text(localized("Сегодня — хороший вечер для кино")).font(.title2.weight(.medium)); Text(localized("Подбор из вашей очереди по заданным условиям")).font(.callout).secondaryText() }; Spacer(); Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(.plain).keyboardShortcut(.cancelAction) }
            HStack {
                Picker(localized("Жанр"), selection: $genre) { Text(localized("Любой")).tag(String?.none); ForEach(uniqueGenres) { Text($0.name).tag(Optional($0.id)) } }
                Picker(localized("Длительность"), selection: $maxRuntime) { Text(localized("Любая")).tag(Int?.none); ForEach([40, 90, 100, 120, 150, 180], id: \.self) { Text(localized("До \($0) мин")).tag(Optional($0)) } }
            }
            HStack { Picker(localized("Приоритет"), selection: $priority) { Text(localized("Любой")).tag(Priority?.none); ForEach(Priority.allCases, id: \.self) { Text($0.title).tag(Optional($0)) } }; Toggle(localized("Разрешить пересмотры"), isOn: $rewatches) }
            Divider()
            ScrollView {
                VStack(spacing: 14) {
                    if candidates.isEmpty { EmptyState(icon: "moon.stars", title: localized("Пока нет подходящего фильма"), detail: localized("Увеличьте длительность, смените жанр или разрешите пересмотры. Фильмы с неизвестной длительностью не проходят заданный максимум.")) }
                    ForEach(displayed) { movie in
                        Button { dismiss(); store.show(movie.id) } label: {
                            HStack(spacing: 16) { PosterView(movie: movie, directory: store.directory, pixelSize: 256).frame(width: 60); VStack(alignment: .leading, spacing: 9) { Text(movie.title).font(.headline); Text(movie.subtitle).font(.caption).secondaryText(); HStack { Pill(text: localized("В вашей очереди"), icon: "bookmark"); if let maxRuntime { Pill(text: localized("До \(maxRuntime) мин")) }; if store.archive.watchlist.first(where: { $0.movieID == movie.id })?.priority == .high { Pill(text: localized("Высокий приоритет"), color: Palette.accent) } } }; Spacer() }.padding(12).background(Palette.surface, in: RoundedRectangle(cornerRadius: 10))
                        }.buttonStyle(.plain)
                    }
                }
            }
            HStack { Text(localized("До 5 совпадений. Случайный выбор — среди подходящих фильмов.")).font(.caption).secondaryText(); Spacer(); Button { randomID = candidates.randomElement()?.id } label: { Label(localized("Случайный выбор"), systemImage: "shuffle") }.buttonStyle(PrimaryButtonStyle()).disabled(candidates.isEmpty) }
        }.padding(24).frame(width: 720, height: 670).background(Palette.background)
            .onChange(of: genre) { _, _ in randomID = nil }.onChange(of: maxRuntime) { _, _ in randomID = nil }.onChange(of: priority) { _, _ in randomID = nil }.onChange(of: rewatches) { _, _ in randomID = nil }
    }
    private var displayed: [Movie] { if let randomID, let movie = candidates.first(where: { $0.id == randomID }) { return [movie] }; return Array(candidates.prefix(5)) }
    private var uniqueGenres: [Facet] { Array(store.data.index.genres.values).sorted { $0.name < $1.name } }
}
