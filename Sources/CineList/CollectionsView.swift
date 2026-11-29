import SwiftUI
import CineCore
import UniformTypeIdentifiers

struct CollectionsView: View {
    @EnvironmentObject var store: AppStore
    var rankingOnly: Bool
    @State private var deleting = false
    @State private var query = ""
    @State private var kind = "all"
    @State private var sort = "recent"
    @State private var onlyUnwatched = false
    private var selected: UUID? { rankingOnly ? store.selectedRankingID : store.selectedCollectionID }
    private var all: [FilmCollection] { store.archive.collections.filter { $0.isRanking == rankingOnly } }
    private var current: FilmCollection? { all.first { $0.id == selected } }
    private var collections: [FilmCollection] {
        all.filter { (query.isEmpty || $0.title.folded.contains(query.folded) || $0.detail.folded.contains(query.folded)) && (kind == "all" || (kind == "franchise" ? $0.isFranchise : !$0.isFranchise)) }.sorted {
            if sort == "progress" {
                let a = store.data.collectionSummaries[$0.id]?.fraction ?? 0, b = store.data.collectionSummaries[$1.id]?.fraction ?? 0
                if a != b { return a > b }
            } else if sort == "recent", $0.updatedAt != $1.updatedAt { return $0.updatedAt > $1.updatedAt }
            return $0.title == $1.title ? $0.id.uuidString < $1.id.uuidString : $0.title < $1.title
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let collection = current { detail(collection) }
                else {
                    if !rankingOnly {
                        ArchiveMetrics(items: [
                            (localized("Подборки"), String(all.filter { !$0.isFranchise }.count)),
                            (localized("Франшизы"), String(all.filter(\.isFranchise).count)),
                            (localized("Просмотрены целиком"), String(all.filter { store.data.collectionSummaries[$0.id]?.fraction == 1 }.count))
                        ])
                    }
                    HStack(spacing: 10) {
                        TextField(localized("Найти подборку"), text: $query).textFieldStyle(.roundedBorder).frame(maxWidth: 240)
                        if !rankingOnly { Picker(localized("Вид"), selection: $kind) { Text(localized("Все")).tag("all"); Text(localized("Франшизы")).tag("franchise"); Text(localized("Подборки")).tag("collection") }.labelsHidden().frame(width: 110) }
                        Picker(localized("Порядок"), selection: $sort) { Text(localized("Недавно изменены")).tag("recent"); Text(localized("По названию")).tag("title"); Text(localized("По прогрессу")).tag("progress") }.labelsHidden().frame(width: 155)
                        Spacer(minLength: 3)
                        if rankingOnly {
                            Button(localized("Новый топ"), systemImage: "plus") { create(.collection) }.buttonStyle(PrimaryButtonStyle())
                        } else {
                            Menu {
                                Button(localized("Новая подборка")) { create(.collection) }
                                Button(localized("Новая франшиза вручную")) { create(.franchise) }
                                Button(localized("Найти франшизу в TMDB")) { store.sheet = .franchise(nil, "", nil) }
                            } label: { Label(localized("Создать"), systemImage: "plus") }.fixedSize()
                        }
                    }.controlSize(.small)
                    if collections.isEmpty {
                        EmptyState(icon: rankingOnly ? "list.number" : "rectangle.stack", title: all.isEmpty ? (rankingOnly ? localized("Топов пока нет") : localized("Коллекций пока нет")) : localized("Подборки не найдены"),
                                   detail: all.isEmpty ? localized("Выберите фильмы из библиотеки для первой подборки.") : localized("Измените поиск или выбранный вид."))
                    }
                    LazyVStack(spacing: 0) {
                        ForEach(collections) { collection in
                            Divider()
                            Button { select(collection.id) } label: { card(collection) }.buttonStyle(.plain)
                                .contextMenu {
                                    Button(localized("Добавить фильмы")) { store.sheet = .addToCollection(collection.id) }
                                    if !collection.isRanking && collection.tmdbCollectionID == nil { Button(collection.isFranchise ? localized("Сделать обычной подборкой") : localized("Отметить как франшизу")) { markFranchise(collection) } }
                                    Button(localized("Редактировать")) { store.sheet = .collection(collection) }
                                }
                        }
                    }
                }
            }.padding(24)
        }.onAppear { if let id = store.collectionToOpen, all.contains(where: { $0.id == id }) { select(id); store.collectionToOpen = nil } }
        .confirmationDialog(localized("Удалить подборку? Все фильмы и просмотры останутся в библиотеке."), isPresented: $deleting, titleVisibility: .visible) {
            Button(localized("Удалить подборку"), role: .destructive) { if let current { store.update(localized("Подборка удалена")) { $0.collections.removeAll { $0.id == current.id } }; select(nil) } }
            Button(localized("Отмена"), role: .cancel) {}
        }
    }
    private func card(_ collection: FilmCollection) -> some View {
        let summary = store.data.collectionSummaries[collection.id]
        return HStack(spacing: 17) {
            CollectionArtwork(collection: collection, height: 58).frame(width: 128)
            VStack(alignment: .leading, spacing: 4) {
                Text(collection.title).font(.subheadline.weight(.semibold)).lineLimit(2)
                if !collection.detail.isEmpty { Text(collection.detail).font(.caption).secondaryText().lineLimit(1) }
            }.frame(maxWidth: .infinity, alignment: .leading).multilineTextAlignment(.leading)
            if !rankingOnly {
                Text(collection.isFranchise ? (collection.tmdbCollectionID == nil ? localized("Франшиза") : localized("Франшиза TMDB")) : localized("Подборка"))
                    .font(.caption).secondaryText().frame(width: 94, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text(localized("\(summary?.watched ?? 0) / \(summary?.total ?? 0) просмотрено")).font(.caption2).monospacedDigit().secondaryText()
                ProgressView(value: summary?.fraction ?? 0).tint(summary?.fraction == 1 ? Palette.success : Palette.accent)
            }.frame(width: 111)
            Image(systemName: "chevron.right").font(.caption2).secondaryText().accessibilityHidden(true)
        }.padding(.horizontal, 10).padding(.vertical, 9).frame(maxWidth: .infinity).contentShape(Rectangle())
    }
    @ViewBuilder private func detail(_ collection: FilmCollection) -> some View {
        let summary = store.data.collectionSummaries[collection.id]
        HStack {
            Button { select(nil) } label: { Label(rankingOnly ? localized("Все топы") : localized("Все подборки"), systemImage: "chevron.left") }.buttonStyle(.plain).foregroundStyle(Palette.accent)
            Spacer(); Button(localized("Редактировать")) { store.sheet = .collection(collection) }
            Menu { if !collection.isRanking && collection.tmdbCollectionID == nil { Button(collection.isFranchise ? localized("Сделать обычной подборкой") : localized("Отметить как франшизу")) { markFranchise(collection) } }; Button(localized("Удалить подборку…"), role: .destructive) { deleting = true } } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).fixedSize()
        }
        HStack(alignment: .top, spacing: 24) {
            CollectionArtwork(collection: collection, height: 185).frame(width: 190)
            VStack(alignment: .leading, spacing: 13) {
                Pill(text: collection.isRanking ? localized("Мой топ") : collection.isFranchise ? localized("Франшиза") : localized("Авторская подборка"), icon: collection.isFranchise ? "film.stack" : "rectangle.stack", color: Palette.accent)
                Text(collection.title).font(.system(size: 29, weight: .medium, design: .serif)).fixedSize(horizontal: false, vertical: true)
                if !collection.detail.isEmpty { Text(collection.detail).font(.callout).secondaryText().lineSpacing(4).lineLimit(4) }
                HStack { Text(localized("\(summary?.watched ?? 0) из \(summary?.total ?? 0) просмотрено")).font(.callout); Spacer(); Text("\(Int((summary?.fraction ?? 0) * 100))%").font(.callout.weight(.semibold)).foregroundStyle(Palette.accent) }
                ProgressView(value: summary?.fraction ?? 0).tint(Palette.accent)
                Text(localized("\((summary?.knownMinutes ?? 0) / 60) ч \((summary?.knownMinutes ?? 0) % 60) м") + ((summary?.unknownRuntime ?? 0) > 0 ? localized(" · без длительности: \(summary?.unknownRuntime ?? 0)") : "")).font(.caption).secondaryText()
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.panel()
        ViewThatFits(in: .horizontal) { actions(collection); VStack(alignment: .leading, spacing: 10) { actions(collection) } }
        if let nextID = summary?.nextMovieID, let movie = store.data.byID[nextID] {
            HStack(spacing: 16) {
                Image(systemName: "play.circle").font(.system(size: 27, weight: .light)).foregroundStyle(Palette.accent)
                VStack(alignment: .leading, spacing: 5) { Text(localized("СЛЕДУЮЩАЯ ИСТОРИЯ")).font(.system(size: 8, weight: .semibold)).tracking(1).secondaryText(); Text(movie.title).font(.headline); Text(movie.subtitle).font(.caption).secondaryText() }
                Spacer(); Button(localized("Записать просмотр")) { store.addWatch(movie.id) }
            }.panel()
        }
        HStack { Text(localized("Фильмы · \(collection.entries.count)")).font(.title3.weight(.semibold)); Spacer(); Toggle(localized("Только непросмотренные"), isOn: $onlyUnwatched).toggleStyle(.checkbox).font(.caption) }
        Text(localized("Порядок ваш: перетаскивайте строки или используйте стрелки.")).font(.caption).secondaryText()
        if collection.entries.isEmpty { EmptyState(icon: "rectangle.stack", title: localized("Добавьте первую часть"), detail: localized("Выберите несколько фильмов из библиотеки за один раз."), action: localized("Добавить фильмы")) { store.sheet = .addToCollection(collection.id) } }
        LazyVStack(spacing: 12) {
            ForEach(Array(collection.entries.enumerated()), id: \.element.id) { index, entry in
                if let movie = store.data.byID[entry.movieID], !onlyUnwatched || !store.data.watched.contains(movie.id) {
                    CollectionMovieRow(collection: collection, entry: entry, movie: movie, index: index)
                        .onDrag { NSItemProvider(object: movie.id.uuidString as NSString) }
                        .onDrop(of: [UTType.text], isTargeted: nil) { providers in
                            guard let provider = providers.first else { return false }
                            _ = provider.loadObject(ofClass: String.self) { value, _ in guard let value, let id = UUID(uuidString: value) else { return }; Task { @MainActor in move(id, to: index, collection: collection.id) } }; return true
                        }
                }
            }
        }
    }
    private func actions(_ collection: FilmCollection) -> some View {
        HStack(spacing: 10) {
            Button { store.sheet = .addToCollection(collection.id) } label: { Label(localized("Добавить фильмы"), systemImage: "plus") }.buttonStyle(PrimaryButtonStyle())
            if !collection.isRanking {
                Button(collection.tmdbCollectionID == nil ? localized("Найти в TMDB") : localized("Другие части")) { store.sheet = .franchise(collection.id, collection.title, collection.tmdbCollectionID) }
                Menu(localized("Непросмотренные в очередь")) { ForEach(Priority.allCases.reversed(), id: \.self) { priority in Button(priority.title) { store.update(localized("Фильмы добавлены в очередь")) { try $0.queueUnwatched(in: collection.id, priority: priority) } } } }.menuStyle(.borderlessButton)
            }
        }.font(.caption)
    }
    private func markFranchise(_ collection: FilmCollection) { store.update(localized("Вид подборки изменён")) { a in if let i = a.collections.firstIndex(where: { $0.id == collection.id }) { a.collections[i].kind = collection.isFranchise ? .collection : .franchise; a.collections[i].updatedAt = Date() } } }
    private func create(_ kind: CollectionKind) { var c = FilmCollection(isRanking: rankingOnly); c.kind = kind; store.sheet = .collection(c) }
    private func select(_ id: UUID?) { if rankingOnly { store.selectedRankingID = id } else { store.selectedCollectionID = id }; onlyUnwatched = false }
    private func move(_ movie: UUID, to target: Int, collection: UUID) { store.update { a in guard let i = a.collections.firstIndex(where: { $0.id == collection }), let from = a.collections[i].entries.firstIndex(where: { $0.movieID == movie }) else { return }; let entry = a.collections[i].entries.remove(at: from); a.collections[i].entries.insert(entry, at: min(target, a.collections[i].entries.count)); a.collections[i].updatedAt = Date() } }
}
struct CollectionMovieRow: View {
    @EnvironmentObject var store: AppStore
    var collection: FilmCollection
    var entry: CollectionEntry
    var movie: Movie
    var index: Int
    @State private var noteOpen = false
    @State private var note = ""
    var body: some View {
        HStack(spacing: 15) {
            Image(systemName: "line.3.horizontal").foregroundStyle(Palette.secondary.opacity(0.6)).help(localized("Перетащить строку"))
            Text(String(format: "%02d", index + 1)).font(.system(size: 22, weight: .light, design: .rounded)).foregroundStyle(Palette.accent).frame(width: 34)
            PosterView(movie: movie, directory: store.directory, pixelSize: 160).frame(width: 44)
            Button { store.show(movie.id) } label: { VStack(alignment: .leading, spacing: 6) { Text(movie.title).font(.headline); Text(movie.subtitle + (store.data.watched.contains(movie.id) ? localized(" · Просмотрено") : "")).font(.caption).secondaryText(); if !entry.note.isEmpty { Text(entry.note).font(.caption).secondaryText().lineLimit(2) }; if collection.isRanking && !store.data.watched.contains(movie.id) { Label(localized("Просмотры удалены. Место сохранено."), systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(Palette.accent) } } }.buttonStyle(.plain)
            Spacer()
            RatingBadge(rating: movie.rating, compact: true)
            if !store.data.watched.contains(movie.id) { Button { store.addWatch(movie.id) } label: { Image(systemName: "play.circle") }.help(localized("Записать просмотр")) }
            Button { note = entry.note; noteOpen = true } label: { Image(systemName: "text.bubble") }.help(localized("Заметка к позиции")).popover(isPresented: $noteOpen) { VStack(spacing: 12) { Text(localized("Заметка к позиции")).font(.headline); TextEditor(text: $note).frame(width: 270, height: 100); Button(localized("Сохранить")) { store.update { a in if let i = a.collections.firstIndex(where: { $0.id == collection.id }), let j = a.collections[i].entries.firstIndex(where: { $0.movieID == movie.id }) { a.collections[i].entries[j].note = note } }; noteOpen = false } }.padding(18) }
            Button { swap(-1) } label: { Image(systemName: "arrow.up") }.disabled(index == 0).help(localized("Поднять выше"))
            Button { swap(1) } label: { Image(systemName: "arrow.down") }.disabled(index == collection.entries.count - 1).help(localized("Опустить ниже"))
        }.buttonStyle(.borderless).padding(14).background(Palette.surface, in: RoundedRectangle(cornerRadius: 10))
    }
    private func swap(_ offset: Int) { store.update { a in guard let i = a.collections.firstIndex(where: { $0.id == collection.id }), let j = a.collections[i].entries.firstIndex(where: { $0.movieID == movie.id }), a.collections[i].entries.indices.contains(j + offset) else { return }; a.collections[i].entries.swapAt(j, j + offset); a.collections[i].updatedAt = Date() } }
}
struct CollectionEditor: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let original: FilmCollection
    @State private var collection: FilmCollection
    @State private var query = ""
    init(collection: FilmCollection) { original = collection; _collection = State(initialValue: collection) }
    var body: some View {
        FormShell(title: collection.isRanking ? localized("Мой ручной топ") : localized("Коллекция фильмов"), subtitle: localized("Фильмы сохранятся в библиотеке при изменении подборки."), canSave: !collection.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, dirty: collection != original, save: save) {
            VStack(alignment: .leading, spacing: 18) {
                FieldLabel(title: localized("Название *")) { TextField(localized("Название подборки"), text: $collection.title) }
                FieldLabel(title: localized("Описание")) { TextEditor(text: $collection.detail).frame(height: 90).padding(5) }
                if !collection.isRanking {
                    Picker(localized("Вид"), selection: Binding(get: { collection.isFranchise ? CollectionKind.franchise : .collection }, set: { collection.kind = $0 })) { ForEach(CollectionKind.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented).disabled(collection.tmdbCollectionID != nil)
                    if collection.tmdbCollectionID != nil { HStack { Label(localized("Связано с TMDB"), systemImage: "link").font(.caption).secondaryText(); Spacer(); Button(localized("Отвязать")) { collection.tmdbCollectionID = nil }.font(.caption) } }
                }
                Button(localized("Выбрать обложку…")) { Task { do { if let path = try await store.importPoster() { collection.cover = path } } catch { store.error = error.localizedDescription } } }
                if collection.cover != nil { Label(localized("Своя обложка выбрана"), systemImage: "photo").font(.caption).secondaryText(); Button(localized("Использовать постеры фильмов")) { collection.cover = nil }.font(.caption) }
                Divider(); Text(localized("Состав · \(collection.entries.count) фильмов")).font(.headline)
                TextField(localized("Найти фильм в библиотеке"), text: $query)
                ScrollView { LazyVStack(alignment: .leading, spacing: 12) { ForEach(store.archive.movies.filter { m in (!collection.isRanking || store.data.watched.contains(m.id) || collection.entries.contains(where: { e in e.movieID == m.id })) && (query.isEmpty || m.title.folded.contains(query.folded)) }.sorted { $0.title < $1.title }) { m in
                    Toggle(isOn: Binding(get: { collection.entries.contains { $0.movieID == m.id } }, set: { selected in if selected { collection.entries.append(original.entries.first(where: { $0.movieID == m.id }) ?? CollectionEntry(movieID: m.id)) } else { collection.entries.removeAll { $0.movieID == m.id } } })) { HStack { Text(m.title); Spacer(); Text(m.year.map(String.init) ?? "—").font(.caption).secondaryText() } }
                }
                } }.frame(height: 250)
                if store.archive.movies.isEmpty { Text(localized("Сначала добавьте фильмы в библиотеку. Пустую коллекцию можно сохранить.")).font(.callout).secondaryText() }
            }.textFieldStyle(.roundedBorder)
        }
    }
    private func save() { var final = collection; final.title = final.title.trimmingCharacters(in: .whitespacesAndNewlines); final.updatedAt = Date(); let c = final; Task { if await store.commit(localized("Подборка сохранена"), { a in if let i = a.collections.firstIndex(where: { $0.id == c.id }) { a.collections[i] = c } else { a.collections.append(c) } }) { dismiss() } } }
}
