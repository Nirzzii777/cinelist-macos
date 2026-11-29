import SwiftUI
import CineCore

struct FranchiseImportView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    var destination: UUID?
    var sourceID: Int?
    @State private var query: String
    @State private var results: [TMDBCollectionSearchResult] = []
    @State private var source: TMDBCollectionDetails?
    @State private var selected = Set<Int>()
    @State private var tokenValue = ""
    @State private var tokenLoaded = false
    @State private var allowSearch: Bool
    @State private var loading = false
    @State private var importing = false
    @State private var error: String?
    @State private var page = 1
    @State private var totalPages = 1
    @State private var queueNew = true
    @State private var priority: Priority = .normal
    @State private var detailTask: Task<Void, Never>?
    init(destination: UUID? = nil, query: String = "", sourceID: Int? = nil, preview: TMDBCollectionDetails? = nil) {
        self.destination = destination; self.sourceID = sourceID; _allowSearch = State(initialValue: sourceID == nil); _query = State(initialValue: query)
        _source = State(initialValue: preview); _selected = State(initialValue: Set(preview?.orderedParts.map(\.id) ?? []))
    }
    private var known: [Int: UUID] { Dictionary(uniqueKeysWithValues: store.archive.movies.compactMap { movie in movie.tmdbID.map { ($0, movie.id) } }) }
    private var newCount: Int { selected.filter { known[$0] == nil }.count }
    private var token: String { tokenValue }
    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) { Text(source == nil ? localized("Франшизы из TMDB") : localized("Выберите части франшизы")).font(.title2.weight(.semibold)); Text(destination.flatMap { store.data.index.collections[$0]?.title }.map { localized("Добавление в «\($0)»") } ?? localized("Соберите серию целиком, сохранив свои оценки")).font(.callout).secondaryText() }
                Spacer(); Button { dismiss() } label: { Image(systemName: "xmark").frame(width: 25, height: 25) }.buttonStyle(.plain).keyboardShortcut(.cancelAction).disabled(importing)
            }.padding(24)
            Divider()
            if let source { preview(source) }
            else { search }
            if let error { Label(error, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(Palette.error).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.vertical, 12) }
            Divider()
            HStack {
                if importing { ProgressView().controlSize(.small); Text(localized("Получаем описания \(newCount) новых фильмов…")).font(.caption).secondaryText() }
                else if source != nil { Text(localized("Выбрано: \(selected.count) · новых в библиотеке: \(newCount)")).font(.caption).secondaryText() }
                Spacer()
                Button(localized("Отмена")) { dismiss() }.disabled(importing)
                if let source { Button(localized("Добавить выбранные части")) { importSource(source) }.buttonStyle(PrimaryButtonStyle()).disabled(selected.isEmpty || importing || newCount > 0 && token.isEmpty) }
            }.padding(18)
        }.frame(minWidth: 730, idealWidth: 800, maxWidth: 950, minHeight: 480, idealHeight: 720, maxHeight: 850)
            .background(Palette.background).interactiveDismissDisabled(importing)
            .task(id: query + "|" + String(tokenLoaded)) {
                guard tokenLoaded, source == nil, allowSearch else { return }
                detailTask?.cancel(); loading = false; results = []; page = 1; error = nil
                guard query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2, !token.isEmpty else { return }
                loading = true; defer { if !Task.isCancelled { loading = false } }
                do {
                    try await Task.sleep(for: .milliseconds(350)); try Task.checkCancellation()
                    let result = try await store.tmdb.searchCollections(query: query, token: token)
                    try Task.checkCancellation(); results = result.results; totalPages = result.total_pages
                } catch is CancellationError {} catch { if !Task.isCancelled { self.error = error.localizedDescription } }
            }
            .task { tokenValue = store.tmdbToken ?? ""; tokenLoaded = true; if source == nil, let sourceID { load(sourceID) } }
            .onDisappear { detailTask?.cancel() }
    }
    private var search: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack { Image(systemName: "magnifyingglass").secondaryText(); TextField(localized("Гарри Поттер, Такси, Властелин колец…"), text: $query).textFieldStyle(.plain); if loading { ProgressView().controlSize(.small) } }.padding(12).background(Palette.surface, in: RoundedRectangle(cornerRadius: 9))
            if token.isEmpty { EmptyState(icon: "key", title: localized("Подключите TMDB"), detail: localized("Для поиска франшиз нужен сохранённый API Read Access Token."), action: localized("Открыть настройки")) { store.sheet = .settings } }
            else {
                ScrollView {
                    LazyVStack(spacing: 12) {
                        if results.isEmpty && !loading { EmptyState(icon: "film.stack", title: query.count < 2 ? localized("Найдите любимую серию") : localized("Франшизы не найдены"), detail: localized("Попробуйте название на русском или оригинальном языке. Любую более широкую киновселенную можно собрать вручную.")) }
                        ForEach(results) { result in
                            Button { load(result.id) } label: {
                                HStack(spacing: 16) { PosterView(movie: cover(result.name, result.imageURL), directory: store.directory, pixelSize: 256).frame(width: 58); VStack(alignment: .leading, spacing: 7) { Text(result.name).font(.headline); if let overview = result.overview, !overview.isEmpty { Text(overview).font(.caption).secondaryText().lineLimit(2) }; if store.archive.collections.contains(where: { $0.tmdbCollectionID == result.id }) { Label(localized("Уже есть в ваших подборках"), systemImage: "checkmark.circle").font(.caption).foregroundStyle(Palette.success) } }; Spacer(); Image(systemName: "chevron.right").secondaryText() }.padding(14).background(Palette.surface, in: RoundedRectangle(cornerRadius: 10))
                            }.buttonStyle(.plain).disabled(loading)
                        }
                        if page < totalPages, !results.isEmpty { Button(localized("Показать ещё")) { loadMore() }.disabled(loading) }
                    }
                }
            }
        }.padding(24).frame(maxHeight: .infinity)
    }
    private func preview(_ source: TMDBCollectionDetails) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 18) {
                PosterView(movie: cover(source.name, source.imageURL), directory: store.directory, pixelSize: 256).frame(width: 72)
                VStack(alignment: .leading, spacing: 8) { Text(source.name).font(.system(size: 24, weight: .medium, design: .serif)); Text(localized("\(source.orderedParts.count) частей · порядок по дате выхода")).font(.caption).secondaryText(); if !source.overview.isEmpty { Text(source.overview).font(.caption).secondaryText().lineLimit(3) }; Button(localized("Другой поиск")) { self.source = nil; allowSearch = true; query = ""; error = nil }.buttonStyle(.plain).font(.caption).foregroundStyle(Palette.accent).disabled(importing) }
                Spacer(minLength: 0)
            }
            HStack { Button(localized("Выбрать все")) { selected = Set(source.orderedParts.map(\.id)) }; Button(localized("Только имеющиеся")) { selected = Set(source.orderedParts.filter { known[$0.id] != nil }.map(\.id)) }; Button(localized("Снять выбор")) { selected = [] }; Spacer() }.font(.caption).disabled(importing)
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(source.orderedParts) { part in
                        HStack(spacing: 12) {
                            Toggle(isOn: Binding(get: { selected.contains(part.id) }, set: { if $0 { selected.insert(part.id) } else { selected.remove(part.id) } })) { EmptyView() }.labelsHidden().toggleStyle(.checkbox)
                            PosterView(movie: known[part.id].flatMap { store.data.byID[$0] } ?? cover(part.title, part.imageURL), directory: store.directory, pixelSize: 160).frame(width: 33)
                            VStack(alignment: .leading, spacing: 4) { Text(part.title).font(.callout); Text(part.year.map(String.init) ?? localized("Дата выхода неизвестна")).font(.caption).secondaryText() }
                            Spacer(); if let id = known[part.id], let movie = store.data.byID[id] { Pill(text: localized("В библиотеке"), icon: "checkmark", color: Palette.success); RatingBadge(rating: movie.rating, compact: true) } else { Text(localized("Новый фильм")).font(.caption).secondaryText() }
                        }.padding(10).background(Palette.surface, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
            }
            if newCount > 0 {
                Toggle(localized("Новые фильмы — в «Хочу посмотреть»"), isOn: $queueNew)
                if queueNew { PrioritySelector(priority: $priority) }
            }
            Text(localized("Уже добавленные фильмы, ваши оценки и порядок существующей подборки сохранятся. Импорт добавляет только недостающие выбранные части.")).font(.caption).secondaryText().lineSpacing(3)
        }.padding(24).disabled(importing).frame(maxHeight: .infinity)
    }
    private func load(_ id: Int) {
        detailTask?.cancel(); loading = true; error = nil
        detailTask = Task {
            defer { if !Task.isCancelled { loading = false } }
            do { let value = try await store.tmdb.collectionDetails(id: id, token: token); try Task.checkCancellation(); source = value; selected = Set(value.orderedParts.map(\.id)) }
            catch is CancellationError {} catch { if !Task.isCancelled { self.error = error.localizedDescription } }
        }
    }
    private func loadMore() {
        detailTask?.cancel(); loading = true; let next = page + 1, search = query
        detailTask = Task {
            defer { loading = false }
            do { let value = try await store.tmdb.searchCollections(query: search, page: next, token: token); try Task.checkCancellation(); var seen = Set(results.map(\.id)); results += value.results.filter { seen.insert($0.id).inserted }; page = next }
            catch is CancellationError {} catch { self.error = error.localizedDescription }
        }
    }
    private func importSource(_ source: TMDBCollectionDetails) {
        importing = true; error = nil
        let selection = selected, knownIDs = Set(known.keys), queued = queueNew, priority = priority
        detailTask = Task {
            defer { importing = false }
            do {
                let movies = try await store.tmdb.prepareCollectionMovies(source, selected: selection, knownIDs: knownIDs, token: token)
                try Task.checkCancellation(); var id: UUID?
                if await store.commit(localized("Франшиза добавлена"), { a in id = try a.importFranchise(source, selected: selection, newMovies: movies, into: destination, queueNew: queued, priority: priority) }), let id { dismiss(); store.openCollection(id) }
            } catch is CancellationError {} catch { self.error = error.localizedDescription }
        }
    }
    private func cover(_ title: String, _ url: String?) -> Movie { var movie = Movie(title: title); movie.remotePoster = url; return movie }
}
