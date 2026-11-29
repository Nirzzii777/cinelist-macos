import SwiftUI
import CineCore

struct MovieEditor: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    private let original: Movie
    private let initialQueue: Bool
    private let initialPriority: Priority
    @State private var movie: Movie
    @State private var year = ""
    @State private var runtime = ""
    @State private var genres = ""
    @State private var countries = ""
    @State private var directors = ""
    @State private var tags = ""
    @State private var rating = ""
    @State private var addWatch = false
    @State private var unknownDate = false
    @State private var watchDate = Date()
    @State private var queue = false
    @State private var priority: Priority = .normal
    @State private var originalQueue = false
    @State private var originalPriority: Priority = .normal
    @State private var collectionIDs = Set<UUID>()
    @State private var originalCollectionIDs = Set<UUID>()
    @State private var newCollectionName = ""
    @State private var initialized = false
    @State private var showMetadata = false
    @State private var duplicate = false
    @State private var inlineError: String?
    init(movie: Movie, initialQueue: Bool = false, initialPriority: Priority = .normal) {
        self.initialQueue = initialQueue; self.initialPriority = initialPriority; _queue = State(initialValue: initialQueue); _priority = State(initialValue: initialPriority)
        original = movie; _movie = State(initialValue: movie)
        _year = State(initialValue: movie.year.map(String.init) ?? ""); _runtime = State(initialValue: movie.runtime.map(String.init) ?? "")
        _genres = State(initialValue: movie.genres.map(\.name).joined(separator: ", ")); _countries = State(initialValue: movie.countries.map(\.name).joined(separator: ", "))
        _directors = State(initialValue: movie.directors.map(\.name).joined(separator: ", ")); _tags = State(initialValue: movie.tags.map(\.name).joined(separator: ", "))
        _rating = State(initialValue: movie.rating.map { Rating.text($0) } ?? "")
    }
    private var existing: Bool { store.data.byID[movie.id] != nil }
    private var valid: Bool {
        !movie.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && (year.isEmpty || Int(year).map { (1...9999).contains($0) } == true)
            && (runtime.isEmpty || Int(runtime).map { (1...100000).contains($0) } == true)
            && (rating.isEmpty || (try? Rating.parse(rating)) != nil)
    }
    private var dirty: Bool {
        movie != original || year != (original.year.map(String.init) ?? "") || runtime != (original.runtime.map(String.init) ?? "")
        || rating != (original.rating.map { Rating.text($0) } ?? "") || genres != original.genres.map(\.name).joined(separator: ", ")
        || countries != original.countries.map(\.name).joined(separator: ", ") || directors != original.directors.map(\.name).joined(separator: ", ") || tags != original.tags.map(\.name).joined(separator: ", ") || addWatch || queue != originalQueue || queue && priority != originalPriority || collectionIDs != originalCollectionIDs || !newCollectionName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
    var body: some View {
        FormShell(title: existing ? localized("Редактировать фильм") : localized("Новая история в архиве"), subtitle: localized("Обязательно только название. Остальное можно заполнить позже."), saveTitle: existing ? localized("Сохранить") : localized("Добавить фильм"), canSave: valid, dirty: dirty, save: { attemptSave() }) {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top, spacing: 24) {
                    VStack(spacing: 9) { PosterView(movie: movie, directory: store.directory, pixelSize: 400).frame(width: 122); Button(localized("Выбрать постер…")) { Task { do { if let path = try await store.importPoster() { movie.poster = path; movie.overrides.insert("poster") } } catch { inlineError = error.localizedDescription } } }.controlSize(.small); if movie.poster != nil || movie.remotePoster != nil { Button(localized("Убрать постер")) { movie.poster = nil; movie.remotePoster = nil; movie.overrides.insert("poster") }.buttonStyle(.plain).font(.caption).secondaryText() } }
                    VStack(alignment: .leading, spacing: 16) {
                        FieldLabel(title: localized("Название *")) { TextField(localized("Например, Интерстеллар"), text: $movie.title); if movie.title.isEmpty { Text(localized("Введите название фильма")).font(.caption).foregroundStyle(Palette.error) } }
                        FieldLabel(title: localized("Оригинальное название")) { TextField(localized("Необязательно"), text: $movie.originalTitle) }
                        HStack { FieldLabel(title: localized("Год выхода")) { TextField(localized("Неизвестен"), text: $year); if !year.isEmpty && Int(year).map({ (1...9999).contains($0) }) != true { Text(localized("Год: от 1 до 9999")).font(.caption).foregroundStyle(Palette.error) } }; FieldLabel(title: localized("Длительность, мин")) { TextField(localized("Неизвестна"), text: $runtime); if !runtime.isEmpty && Int(runtime).map({ (1...100000).contains($0) }) != true { Text(localized("Введите положительное число")).font(.caption).foregroundStyle(Palette.error) } } }
                    }
                }
                plan
                VStack(alignment: .leading, spacing: 12) {
                    Label(localized("Сразу в подборки"), systemImage: "rectangle.stack").font(.headline)
                    if store.archive.collections.contains(where: { !$0.isRanking }) {
                        Menu {
                            ForEach(store.archive.collections.filter { !$0.isRanking }) { collection in
                                Button { if collectionIDs.contains(collection.id) { collectionIDs.remove(collection.id) } else { collectionIDs.insert(collection.id) } } label: { Label(collection.title, systemImage: collectionIDs.contains(collection.id) ? "checkmark.circle.fill" : collection.isFranchise ? "film.stack" : "circle") }
                            }
                        } label: { Label(collectionIDs.isEmpty ? localized("Выбрать подборки") : localized("Выбрано: \(collectionIDs.count)"), systemImage: "plus.circle") }
                        if !collectionIDs.isEmpty { Text(store.archive.collections.filter { collectionIDs.contains($0.id) }.map(\.title).joined(separator: " · ")).font(.caption).secondaryText() }
                    }
                    TextField(localized("Или создайте новую подборку при сохранении"), text: $newCollectionName).font(.callout)
                }.panel()
                DisclosureGroup(localized("Описание и метаданные"), isExpanded: $showMetadata) {
                    VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top) { FieldLabel(title: localized("Жанры · через запятую")) { TextField(localized("Драма, фантастика"), text: $genres) }; FieldLabel(title: localized("Страны · через запятую")) { TextField(localized("США, Япония"), text: $countries) } }
                FieldLabel(title: localized("Режиссёры · через запятую")) {
                    TextField(localized("Имя режиссёра"), text: $directors)
                    Menu(localized("Выбрать существующего режиссёра")) { ForEach(knownDirectors) { d in Button(d.name) { if !movie.directors.contains(where: { $0.id == d.id }) { movie.directors.append(d); directors = movie.directors.map(\.name).joined(separator: ", ") } } } }.font(.caption)
                    Text(localized("Чтобы фильмы одного режиссёра учитывались вместе, выберите его из списка.")).font(.caption).secondaryText()
                }
                FieldLabel(title: localized("Описание фильма")) { TextEditor(text: $movie.overview).frame(height: 86).font(.body).padding(5).background(Palette.surface, in: RoundedRectangle(cornerRadius: 6)) }
                FieldLabel(title: localized("Теги · через запятую")) { TextField(localized("Любимое, на большом экране"), text: $tags) }
                if !movie.tags.isEmpty {
                    DisclosureGroup(localized("Цвета тегов")) { ForEach($movie.tags) { $tag in Picker(tag.name, selection: Binding(get: { tag.color ?? "amber" }, set: { tag.color = $0 })) { Text(localized("Янтарный")).tag("amber"); Text(localized("Мятный")).tag("teal"); Text(localized("Голубой")).tag("blue"); Text(localized("Сиреневый")).tag("purple"); Text(localized("Розовый")).tag("rose") } }.padding(.top, 10) }
                }
                    }.padding(.top, 14)
                }
                if let inlineError { Text(inlineError).font(.callout).foregroundStyle(Palette.error) }
                if movie.tmdbID != nil { Text(localized("Изменённые вручную метаданные будут защищены от обновлений TMDB.")).font(.caption).secondaryText() }
            }.textFieldStyle(.roundedBorder)
        }.confirmationDialog(localized("Фильм с таким названием и годом уже есть. Сохранить отдельную карточку?"), isPresented: $duplicate, titleVisibility: .visible) { Button(localized("Сохранить отдельную карточку")) { save() }; Button(localized("Вернуться к форме"), role: .cancel) {} }
            .onAppear {
                guard !initialized else { return }; initialized = true
                let entry = store.archive.watchlist.first { $0.movieID == movie.id }
                queue = entry != nil || !existing && initialQueue; originalQueue = queue; priority = entry?.priority ?? initialPriority; originalPriority = priority
                collectionIDs = Set(store.archive.collections.filter { $0.entries.contains(where: { $0.movieID == movie.id }) }.map(\.id)); originalCollectionIDs = collectionIDs
            }
            .onChange(of: tags) { _, value in movie.tags = facets(value, movie.tags, "tag") }
    }
    private var plan: some View {
        VStack(alignment: .leading, spacing: 17) {
            Label(localized("Моё кино"), systemImage: "heart.text.square").font(.headline)
            HStack(alignment: .top, spacing: 25) { RatingField(value: $rating, title: localized("Общая оценка фильма")); Spacer(); Toggle(localized("В избранное"), isOn: $movie.favorite).toggleStyle(.checkbox).font(.callout) }
            Divider()
            if !existing || !store.data.watched.contains(movie.id) {
                Toggle(localized("Уже посмотрел — записать сеанс"), isOn: $addWatch)
                if addWatch {
                    HStack { Toggle(localized("Не помню дату"), isOn: $unknownDate).font(.caption); if !unknownDate { DatePicker(localized("Когда"), selection: $watchDate, in: ...Date(), displayedComponents: .date).environment(\.locale, InterfaceLanguage.current.locale) } }
                }
            }
            Toggle(localized("Хочу посмотреть"), isOn: $queue)
            if queue {
                PrioritySelector(priority: $priority)
                Text(addWatch ? localized("Останется в очереди для пересмотра.") : localized("Высокий — ближайший сеанс, обычный — в планах, низкий — когда будет настроение.")).font(.caption).secondaryText().lineSpacing(3)
            }
            if let ref = movie.tmdbCollection { Label(localized("Франшиза: ") + ref.name, systemImage: "film.stack").font(.caption).foregroundStyle(Palette.accent) }
        }.panel()
    }
    private var knownDirectors: [Facet] { Array(store.data.index.directors.values).sorted { $0.name < $1.name } }
    private func attemptSave() {
        guard valid else { return }
        if !existing, store.archive.movies.contains(where: { $0.title.folded == movie.title.folded && $0.year == Int(year) }) { duplicate = true } else { save() }
    }
    private func facets(_ text: String, _ current: [Facet], _ kind: String) -> [Facet] {
        var seen = Set<String>()
        return text.split(separator: ",").flatMap { item -> [Facet] in
            let name = item.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            guard !name.isEmpty, seen.insert(name.folded).inserted else { return [] }
            let matches = current.filter { $0.name.folded == name.folded }
            if !matches.isEmpty { return kind == "director" ? matches : [matches[0]] }
            if kind != "director", let existing = store.archive.movies.flatMap({ kind == "genre" ? $0.genres : kind == "country" ? $0.countries : $0.tags }).first(where: { $0.name.folded == name.folded }) { return [existing] }
            return [Facet.local(name, kind: kind)]
        }
    }
    private func save() {
        do {
            var draft = movie; draft.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines); draft.year = Int(year); draft.runtime = Int(runtime); draft.rating = try Rating.parse(rating); if draft.rating != original.rating { draft.setPersonalRating(draft.rating) }
            draft.genres = facets(genres, movie.genres, "genre"); draft.countries = facets(countries, movie.countries, "country"); draft.directors = facets(directors, movie.directors, "director"); draft.tags = facets(tags, movie.tags, "tag")
            if draft.tmdbID != nil {
                let changed: [(String, Bool)] = [("title", draft.title != original.title), ("originalTitle", draft.originalTitle != original.originalTitle), ("year", draft.year != original.year), ("runtime", draft.runtime != original.runtime), ("overview", draft.overview != original.overview), ("genres", draft.genres != original.genres), ("countries", draft.countries != original.countries), ("directors", draft.directors != original.directors)]
                for (key, flag) in changed where flag { draft.overrides.insert(key) }
            }
            draft.updatedAt = Date()
            if let tmdb = draft.tmdbID, let current = store.archive.movies.first(where: { $0.tmdbID == tmdb && $0.id != draft.id }) { dismiss(); store.show(current.id); store.announce(localized("Этот фильм уже в библиотеке")); return }
            let final = draft, day = unknownDate ? nil : Day(date: watchDate), withWatch = addWatch, withQueue = queue
            let queueChanged = !existing ? queue : queue != originalQueue || queue && priority != originalPriority
            let selectedPriority = priority, selectedCollections = collectionIDs, previousCollections = originalCollectionIDs
            let newName = newCollectionName.trimmingCharacters(in: .whitespacesAndNewlines)
            Task {
                if await store.commit(existing ? localized("Изменения сохранены") : localized("Фильм добавлен"), { a in
                    try a.upsertMovie(final)
                    let tagColors = Dictionary(final.tags.map { ($0.id, $0.color) }, uniquingKeysWith: { first, _ in first })
                    for i in a.movies.indices { for j in a.movies[i].tags.indices { let id = a.movies[i].tags[j].id; if let color = tagColors[id] { a.movies[i].tags[j].color = color } } }
                    if withWatch { try a.saveWatch(WatchEvent(movieID: final.id, day: day), updateRating: false, removeFromQueue: false) }
                    if queueChanged { try a.setQueue(final.id, included: withQueue, priority: selectedPriority) }
                    for i in a.collections.indices {
                        let id = a.collections[i].id
                        if selectedCollections.contains(id) && !previousCollections.contains(id) && !a.collections[i].entries.contains(where: { $0.movieID == final.id }) { a.collections[i].entries.append(CollectionEntry(movieID: final.id)); a.collections[i].updatedAt = Date() }
                        if !selectedCollections.contains(id) && previousCollections.contains(id) { a.collections[i].entries.removeAll { $0.movieID == final.id }; a.collections[i].updatedAt = Date() }
                    }
                    if !newName.isEmpty { var collection = FilmCollection(title: newName); collection.kind = .collection; collection.entries = [CollectionEntry(movieID: final.id)]; a.collections.append(collection) }
                }) { dismiss(); store.show(final.id) }
            }
        } catch { inlineError = error.localizedDescription }
    }
}

struct WatchEditor: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let original: WatchEvent
    let editing: Bool
    let originalMovie: Movie?
    @State private var event: WatchEvent
    @State private var unknown: Bool
    @State private var date: Date
    @State private var rating: String
    @State private var removeQueue: Bool
    init(event: WatchEvent, editing: Bool, movie: Movie?) {
        original = event; self.editing = editing; originalMovie = movie
        _event = State(initialValue: event); _unknown = State(initialValue: event.day == nil)
        _date = State(initialValue: event.day?.date ?? Date())
        _rating = State(initialValue: movie?.rating.map { Rating.text($0) } ?? "")
        _removeQueue = State(initialValue: !editing)
    }
    private var dirty: Bool { event != original || unknown != (original.day == nil) || (!unknown && Day(date: date) != original.day) || rating != (originalMovie?.rating.map { Rating.text($0) } ?? "") || removeQueue != !editing }
    var body: some View {
        FormShell(title: editing ? localized("Редактировать просмотр") : localized("Ещё один сеанс"), subtitle: originalMovie?.title ?? localized("Фильм"), canSave: originalMovie != nil && (rating.isEmpty || (try? Rating.parse(rating)) != nil), dirty: dirty, save: save) {
            VStack(alignment: .leading, spacing: 24) {
                Toggle(localized("Не помню дату просмотра"), isOn: $unknown)
                if !unknown { DatePicker(localized("Календарный день"), selection: $date, in: ...Date(), displayedComponents: .date).environment(\.locale, InterfaceLanguage.current.locale) }
                Text(unknown ? localized("Просмотр засчитается в общую историю. Он не попадёт в календарные периоды.") : localized("Сохранённый день не изменится при смене часового пояса.")).font(.caption).secondaryText()
                RatingField(value: $rating, title: localized("Общая оценка фильма"))
                Text(localized("Одна оценка фильма — в карточке, библиотеке и дневнике. Её можно изменить здесь.")).font(.caption).secondaryText()
                FieldLabel(title: localized("Впечатления от этого сеанса")) { TextEditor(text: $event.note).frame(height: 150).padding(8).font(.body) }
                if store.archive.watchlist.contains(where: { $0.movieID == event.movieID }) { Toggle(localized("Убрать из «Хочу посмотреть» после сохранения"), isOn: $removeQueue) }
            }.textFieldStyle(.roundedBorder)
        }
    }
    private func save() {
        do {
            guard let originalMovie else { return }
            var edit = GeneralRatingEdit(originalMovie); edit.rating = try Rating.parse(rating)
            var final = event; final.day = unknown ? nil : Day(date: date); final.updatedAt = Date()
            let e = final, change = edit.hasChanges ? edit : nil, remove = removeQueue
            Task { if await store.commit(localized("Просмотр сохранён"), { try $0.saveViewing(e, filmRating: change, removeFromQueue: remove) }) { dismiss() } }
        } catch { store.error = error.localizedDescription }
    }
}
