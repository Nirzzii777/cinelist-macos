import SwiftUI
import CineCore

@MainActor final class SearchState: ObservableObject {
    @Published var results: [TMDBSearchResult] = []
    @Published var loading = false
    @Published var message: String?
    @Published var hasSearched = false
    @Published var page = 0
    @Published var totalPages = 0
    private var work: Task<Void, Never>?
    private var generation = UUID()
    func cancel() { generation = UUID(); work?.cancel(); loading = false }
    func search(_ query: String, year: Int?, client: TMDBClient, token: String, nextPage: Bool = false) {
        work?.cancel(); let version = UUID(); generation = version
        let requestedPage = nextPage ? page + 1 : 1
        if !nextPage { results = []; hasSearched = false }
        message = nil
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { loading = false; return }
        loading = true
        work = Task {
            do {
                if !nextPage { try await Task.sleep(for: .milliseconds(350)) }
                let response = try await client.search(query: query, year: year, page: requestedPage, token: token)
                guard !Task.isCancelled, version == generation else { return }
                if nextPage { let known = Set(results.map(\.id)); results += response.results.filter { !known.contains($0.id) } } else { results = response.results }
                page = response.page; totalPages = min(500, response.total_pages); hasSearched = true; loading = false
            } catch is CancellationError { if version == generation { loading = false } }
            catch { guard version == generation else { return }; loading = false; message = error.localizedDescription; hasSearched = true }
        }
    }
}
struct TMDBSearchView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var state = SearchState()
    @State private var query = ""
    @State private var year = ""
    @State private var token = ""
    @State private var choosing: Int?
    @State private var selectionTask: Task<Void, Never>?
    @FocusState private var focused: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack { VStack(alignment: .leading, spacing: 6) { Text(localized("Найти фильм в TMDB")).font(.title2.weight(.semibold)); Text(localized("Поиск в интернете · только фильмы, без сериалов")).font(.callout).secondaryText() }; Spacer(); Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(.plain).keyboardShortcut(.cancelAction) }
            if token.isEmpty {
                ScrollView {
                    TMDBConnectionPanel { newToken in token = newToken; focused = true }.padding(2)
                }
                Button(localized("Добавить фильм вручную")) { store.sheet = .movie(Movie()) }
            } else {
                HStack { Image(systemName: "magnifyingglass").secondaryText(); TextField(localized("Название фильма"), text: $query).focused($focused).textFieldStyle(.roundedBorder); TextField(localized("Год"), text: $year).textFieldStyle(.roundedBorder).frame(width: 75); Button(localized("Найти")) { run() }.disabled(query.isEmpty || !validYear) }
                if !validYear { Text(localized("Укажите год от 1 до 9999 или оставьте поле пустым")).font(.caption).foregroundStyle(Palette.error) }
                if let message = state.message { VStack(alignment: .leading, spacing: 12) { Label(message, systemImage: "exclamationmark.circle").foregroundStyle(Palette.accent); Button(localized("Повторить поиск")) { run() } }.padding(16).background(Palette.surface, in: RoundedRectangle(cornerRadius: 9)) }
                ScrollView {
                    LazyVStack(spacing: 14) {
                        if !state.hasSearched && !state.loading { EmptyState(icon: "magnifyingglass", title: localized("Какой фильм ищем?"), detail: localized("Введите русское или оригинальное название. При необходимости уточните год.")) }
                        if state.hasSearched && state.results.isEmpty && state.message == nil { EmptyState(icon: "magnifyingglass", title: localized("Ничего не найдено"), detail: localized("Проверьте название или попробуйте поиск без года.")) }
                        ForEach(state.results) { result in
                            HStack(alignment: .top, spacing: 16) {
                                PosterView(movie: posterMovie(result), directory: store.directory, pixelSize: 256).frame(width: 70)
                                VStack(alignment: .leading, spacing: 7) { Text(result.title).font(.headline); Text("\(result.original_title) · \(result.year.map(String.init) ?? localized("Год неизвестен"))").font(.caption).secondaryText(); Text(result.overview).font(.caption).secondaryText().lineLimit(3) }
                                TMDBRatingBadge(rating: result.vote_average, compact: true)
                                Spacer(minLength: 6)
                                Button(store.archive.movies.contains(where: { $0.tmdbID == result.id }) ? localized("Открыть") : localized("Выбрать")) { choose(result) }.disabled(choosing != nil)
                                if choosing == result.id { ProgressView().controlSize(.small) }
                            }.padding(14).background(Palette.surface, in: RoundedRectangle(cornerRadius: 10))
                        }
                        if state.loading { ProgressView(localized("Ищем в TMDB…")).padding(20) }
                        if !state.loading && state.page < state.totalPages { Button(localized("Загрузить ещё")) { run(next: true) }.padding(12) }
                    }
                }
            }
            Text("This product uses the TMDB API but is not endorsed or certified by TMDB.").font(.system(size: 9)).secondaryText()
        }.padding(24).frame(width: 730, height: 690).background(Palette.background)
            .onAppear { token = store.tmdbToken ?? ""; focused = true }
            .onChange(of: query) { _, _ in run() }.onChange(of: year) { _, _ in run() }
            .onDisappear { state.cancel(); selectionTask?.cancel() }
    }
    private var validYear: Bool { year.isEmpty || Int(year).map { (1...9999).contains($0) } == true }
    private func run(next: Bool = false) { guard validYear else { state.cancel(); state.results = []; return }; state.search(query, year: Int(year), client: store.tmdb, token: token, nextPage: next) }
    private func posterMovie(_ result: TMDBSearchResult) -> Movie { var m = Movie(title: result.title); m.remotePoster = result.imageURL; return m }
    private func choose(_ result: TMDBSearchResult) {
        if let current = store.archive.movies.first(where: { $0.tmdbID == result.id }) { dismiss(); store.show(current.id); store.announce(localized("Этот фильм уже в библиотеке")); return }
        choosing = result.id
        selectionTask?.cancel()
        selectionTask = Task {
            do {
                let movie = try await store.tmdb.details(id: result.id, token: token)
                guard !Task.isCancelled else { return }
                choosing = nil; store.sheet = .movie(movie)
            } catch is CancellationError { choosing = nil }
            catch { guard !Task.isCancelled else { return }; choosing = nil; state.message = error.localizedDescription }
        }
    }
}
