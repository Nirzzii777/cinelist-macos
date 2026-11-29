import SwiftUI
import CineCore

struct TVSearchView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var tv: TVStore
    @Environment(\.dismiss) private var dismiss
    @State private var token = ""
    @State private var query = ""
    @State private var year = ""
    @State private var results: [TMDBTVResult] = []
    @State private var page = 1
    @State private var totalPages = 1
    @State private var loading = false
    @State private var choosing: Int?
    @State private var error: String?
    @State private var actionTask: Task<Void, Never>?
    private var validYear: Bool { year.isEmpty || Int(year).map { (1000...9999).contains($0) } == true }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack { VStack(alignment: .leading, spacing: 5) { Text(localized("Найти сериал в TMDB")).font(.title2.weight(.semibold)); Text(localized("Отдельный поиск сериалов. Фильмы сюда не попадают.")).font(.callout).secondaryText() }; Spacer(); Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(.plain).keyboardShortcut(.cancelAction) }
            if token.isEmpty {
                ScrollView { TMDBConnectionPanel { newToken in token = newToken }.padding(2) }
                Button(localized("Добавить сериал вручную")) { tv.sheet = .editor(TVSeries()) }
            } else {
                HStack { Image(systemName: "magnifyingglass").secondaryText(); TextField(localized("Название сериала"), text: $query).textFieldStyle(.roundedBorder); TextField(localized("Год начала"), text: $year).textFieldStyle(.roundedBorder).frame(width: 105); if loading { ProgressView().controlSize(.small) } }
                if !validYear { Text(localized("Введите год начала от 1000 до 9999 или оставьте пустым.")).font(.caption).foregroundStyle(Palette.error) }
                if let error { Label(error, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(Palette.error) }
                ScrollView { LazyVStack(spacing: 14) {
                    if results.isEmpty && !loading { EmptyState(icon: "tv", title: query.count < 2 ? localized("Какой сериал ищем?") : localized("Сериалы не найдены"), detail: localized("Введите русское или оригинальное название. При необходимости уточните год начала.")) }
                    ForEach(results) { result in
                        HStack(alignment: .top, spacing: 15) {
                            TVPoster(series: preview(result)).frame(width: 65)
                            VStack(alignment: .leading, spacing: 7) { Text(result.name).font(.headline); Text([result.original_name, result.year.map(String.init)].compactMap { $0 }.joined(separator: " · ")).font(.caption).secondaryText(); Text(result.overview ?? "").font(.caption).secondaryText().lineLimit(3); TMDBRatingBadge(rating: result.vote_average, compact: true) }.frame(maxWidth: .infinity, alignment: .leading)
                            Button(tv.archive.series.contains(where: { $0.tmdbID == result.id }) ? localized("Открыть") : localized("Выбрать")) { choose(result) }.disabled(choosing != nil)
                            if choosing == result.id { ProgressView().controlSize(.small) }
                        }.padding(14).background(Palette.surface, in: RoundedRectangle(cornerRadius: 12))
                    }
                    if page < totalPages && !results.isEmpty { Button(localized("Показать ещё")) { more() }.disabled(loading) }
                } }
            }
            Text("This product uses the TMDB API but is not endorsed or certified by TMDB.").font(.system(size: 9)).secondaryText()
        }.padding(24).frame(width: 730, height: 690).background(Palette.background)
            .onAppear { token = store.tmdbToken ?? "" }
            .task(id: "\(query)|\(year)|\(token.hashValue)") {
                actionTask?.cancel(); results = []; page = 1; totalPages = 1; error = nil; loading = false
                guard !token.isEmpty, validYear, query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 else { return }
                loading = true; defer { if !Task.isCancelled { loading = false } }
                do { try await Task.sleep(for: .milliseconds(350)); let value = try await store.tmdb.searchTV(query: query, year: Int(year), token: token); try Task.checkCancellation(); results = value.results; totalPages = value.total_pages }
                catch is CancellationError {} catch { if !Task.isCancelled { self.error = error.localizedDescription } }
            }.onDisappear { actionTask?.cancel() }
    }
    private func preview(_ result: TMDBTVResult) -> TVSeries { var s = TVSeries(title: result.name); s.remotePoster = result.imageURL; return s }
    private func choose(_ result: TMDBTVResult) {
        if let existing = tv.archive.series.first(where: { $0.tmdbID == result.id }) { dismiss(); tv.show(existing.id); tv.announce(localized("Этот сериал уже в библиотеке")); return }
        choosing = result.id; actionTask?.cancel()
        actionTask = Task {
            defer { choosing = nil }
            do { let series = try await store.tmdb.tvDetails(id: result.id, token: token); try Task.checkCancellation(); tv.sheet = .editor(series) }
            catch is CancellationError {} catch { self.error = error.localizedDescription }
        }
    }
    private func more() {
        let query = query, year = Int(year), next = page + 1; loading = true
        actionTask = Task { defer { loading = false }; do { let value = try await store.tmdb.searchTV(query: query, year: year, page: next, token: token); try Task.checkCancellation(); var seen = Set(results.map(\.id)); results += value.results.filter { seen.insert($0.id).inserted }; page = next; totalPages = value.total_pages } catch is CancellationError {} catch { self.error = error.localizedDescription } }
    }
}
