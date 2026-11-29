import SwiftUI
import CineCore

struct TVDetailView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var tv: TVStore
    var series: TVSeries
    @State private var selectedSeason: Int?
    @State private var rating = ""
    @State private var deleting = false
    @State private var refreshing = false
    @State private var loadingSeason = false
    @State private var seasonError: String?
    @State private var requestID = UUID()
    @State private var manualTask: Task<Void, Never>?
    private var season: TVSeason? { series.seasons.first { $0.number == selectedSeason } ?? series.seasons.first(where: { $0.number > 0 }) ?? series.seasons.first }
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 20) {
            introduction
            Divider()
            TVProgressLine(series: series).frame(maxWidth: 510, alignment: .leading)
            if let upcoming = tv.data.progress[series.id]?.upcoming {
                Label(localized("Следом выходит \(upcoming.key.label) · \(upcoming.airDate?.display ?? localized("Дата не указана"))"), systemImage: "calendar")
                    .font(.callout).foregroundStyle(Palette.tmdb)
            }
            HStack(spacing: 20) {
                RatingField(value: $rating, title: localized("Моя общая оценка сериала"))
                Button(localized("Сохранить оценку")) { saveRating() }.disabled(!rating.isEmpty && (try? Rating.parse(rating)) == nil)
                Spacer(minLength: 0)
                Picker(localized("Мой статус"), selection: Binding(get: { series.status }, set: { value in tv.update { a in if let i = a.series.firstIndex(where: { $0.id == series.id }) { a.series[i].status = value; a.series[i].updatedAt = Date() } } })) { ForEach(TVStatus.allCases, id: \.self) { Text($0.title).tag($0) } }.frame(width: 160)
            }
            if !series.overview.isEmpty { DisclosureGroup(localized("О сериале")) { Text(series.overview).font(.callout).lineSpacing(5).frame(maxWidth: 724, alignment: .leading).padding(.top, 12) } }
            Divider()
            seasonHeader
            if let season {
                if !season.detailsLoaded && series.tmdbID != nil {
                    HStack { VStack(alignment: .leading, spacing: 6) { Text(localized("Названия и даты серий")).font(.headline); Text(localized("Состав сезона уже доступен. Загрузите подробности из TMDB, чтобы видеть названия, даты и точную длительность.")).font(.caption).secondaryText() }; Spacer(); Button(loadingSeason ? localized("Загружаем…") : localized("Загрузить")) { manualTask?.cancel(); manualTask = Task { await loadSeason() } }.disabled(loadingSeason) }.panel()
                }
                if let error = seasonError { HStack { Label(error, systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(Palette.error); Spacer(); Button(localized("Повторить")) { manualTask = Task { await loadSeason() } }.disabled(loadingSeason) }.panel() }
                ForEach(season.episodes.sorted { $0.key < $1.key }) { TVEpisodeRow(series: series, episode: $0) }
                if season.episodes.isEmpty { Text(localized("Состав сезона ещё не указан. Нажмите «Изменить сезон», чтобы добавить серии.")).font(.callout).secondaryText() }
            } else { EmptyState(icon: "rectangle.stack", title: localized("Добавьте первый сезон"), detail: localized("Укажите количество серий вручную или обновите метаданные TMDB."), action: localized("Добавить сезон")) { tv.sheet = .season(series.id) } }
            if !series.networks.isEmpty { Text(localized("Каналы и платформы: ") + series.networks.joined(separator: ", ")).font(.caption).secondaryText() }
            HStack { Text(localized("Спецвыпуски отмечаются отдельно и не влияют на процент основных сезонов.")).font(.caption).secondaryText(); Spacer(); Button(localized("Удалить сериал…"), role: .destructive) { deleting = true }.foregroundStyle(Palette.error) }
        }.padding(28).frame(maxWidth: 1100, alignment: .leading).frame(maxWidth: .infinity) }
            .onAppear { rating = series.rating.map { Rating.text($0) } ?? ""; if selectedSeason == nil { selectedSeason = tv.data.progress[series.id]?.next?.key.season ?? series.seasons.filter { $0.number > 0 }.map(\.number).min() ?? series.seasons.first?.number } }
            .onChange(of: series.rating) { _, value in rating = value.map { Rating.text($0) } ?? "" }
            .task(id: "\(series.id)-\(selectedSeason ?? -1)-\(season?.detailsLoaded ?? false)") { if series.tmdbID != nil && season?.detailsLoaded == false && store.tmdbToken != nil { await loadSeason() } }
            .onDisappear { manualTask?.cancel() }
            .confirmationDialog(localized("Удалить «\(series.title)» и его историю просмотров?"), isPresented: $deleting, titleVisibility: .visible) { Button(localized("Удалить сериал"), role: .destructive) { Task { if await tv.commit(localized("Сериал удалён"), { $0.removeSeries(series.id) }) { tv.selected = nil } } }; Button(localized("Отмена"), role: .cancel) {} }
    }
    private var introduction: some View {
        HStack(alignment: .top, spacing: 26) {
            TVPoster(series: series, pixels: 550).frame(width: 148)
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) { Text(series.title).font(.system(size: 27, weight: .semibold)).fixedSize(horizontal: false, vertical: true); Spacer(); Button { tv.favorite(series.id) } label: { Image(systemName: series.favorite ? "heart.fill" : "heart").foregroundStyle(series.favorite ? Palette.accent : Palette.secondary) }.help(localized("Избранное")) }
                if !series.originalTitle.isEmpty && series.originalTitle != series.title { Text(series.originalTitle).font(.callout).secondaryText() }
                Text(series.subtitle).font(.caption).secondaryText()
                HStack(spacing: 12) { RatingBadge(rating: series.rating); TMDBRatingBadge(rating: series.tmdbRating) }
                HStack(spacing: 12) { Text(series.productionTitle).font(.caption).secondaryText(); if let id = series.tmdbID { Link(localized("Страница TMDB"), destination: URL(string: "https://www.themoviedb.org/tv/\(id)")!).font(.caption) } }
                if !series.genres.isEmpty { Text(series.genres.map(\.name).joined(separator: " · ")).font(.caption).secondaryText() }
                if !series.creators.isEmpty { Text(localized("Создатели: ") + series.creators.map(\.name).joined(separator: ", ")).font(.caption).secondaryText() }
                ViewThatFits(in: .horizontal) { actions; VStack(alignment: .leading, spacing: 9) { continueButton; HStack { queueButton; editButton } } }
                if series.tmdbID != nil { Button(refreshing ? localized("Обновляем…") : localized("Обновить сериал из TMDB")) { refresh() }.font(.caption).disabled(refreshing || loadingSeason) }
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
    private var actions: some View { HStack(spacing: 9) { continueButton; queueButton; editButton } }
    private var continueButton: some View { Button { tv.markNext(series.id) } label: { Label(tv.data.progress[series.id]?.next.map { localized("Продолжить \($0.key.label)") } ?? localized("Всё отмечено"), systemImage: "play.fill") }.buttonStyle(PrimaryButtonStyle()).disabled(tv.data.progress[series.id]?.next == nil) }
    private var queueButton: some View { Button(tv.archive.queue.contains { $0.seriesID == series.id } ? localized("В очереди") : localized("В очередь")) { tv.queued(series.id) } }
    private var editButton: some View { Button { tv.sheet = .editor(series) } label: { Image(systemName: "pencil") }.disabled(refreshing || loadingSeason).help(localized("Редактировать сериал")) }
    private var seasonHeader: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack { Text(localized("Сезоны и серии")).font(.title2.weight(.medium)); Spacer(); Button(localized("Добавить сезон")) { tv.sheet = .season(series.id) } }
            if let season {
                HStack {
                    Picker(localized("Сезон"), selection: Binding(get: { self.season?.number ?? 1 }, set: { selectedSeason = $0; seasonError = nil })) { ForEach(series.seasons.sorted { $0.number == 0 ? false : $1.number == 0 ? true : $0.number < $1.number }) { Text($0.title).tag($0.number) } }.labelsHidden().frame(maxWidth: 250)
                    Spacer()
                    Menu(localized("Отметить сезон")) {
                        Button(localized("Просмотрен · дата неизвестна")) { markSeason(season.number, day: nil) }
                        Button(localized("Просмотрен сегодня")) { markSeason(season.number, day: .today) }
                        Button(localized("Только вышедшие · сегодня")) { markSeason(season.number, day: .today, releasedOnly: true) }.disabled(!season.detailsLoaded)
                    }.disabled(season.episodes.isEmpty)
                    Menu { Button(localized("Изменить состав сезона")) { tv.sheet = .editSeason(series.id, season.number) }; if series.tmdbID != nil { Button(localized("Обновить названия и даты")) { manualTask = Task { await loadSeason() } }.disabled(loadingSeason) } } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).fixedSize()
                }
                Text(localized("Галочка отмечает серию сегодня. В меню серии можно указать другую дату или записать повтор. Будущие выпуски не отмечаются.")).font(.caption).secondaryText()
            }
        }
    }
    private func saveRating() { do { let score = try Rating.parse(rating); tv.update(localized("Оценка сериала сохранена")) { a in if let i = a.series.firstIndex(where: { $0.id == series.id }) { a.series[i].rating = score; a.series[i].updatedAt = Date() } } } catch { tv.error = error.localizedDescription } }
    private func markSeason(_ number: Int, day: Day?, releasedOnly: Bool = false) { tv.update(localized("Сезон отмечен; будущие и уже просмотренные серии сохранены")) { try $0.markSeason(series.id, number: number, day: day, releasedOnly: releasedOnly) } }
    private func loadSeason() async {
        guard let id = series.tmdbID, let number = season?.number else { return }
        guard let token = store.tmdbToken, !token.isEmpty else { seasonError = localized("Подключите TMDB в настройках сериалов."); return }
        let marker = UUID(); requestID = marker; loadingSeason = true; seasonError = nil
        defer { if requestID == marker { loadingSeason = false } }
        do { let season = try await store.tmdb.tvSeason(id: id, number: number, token: token); try Task.checkCancellation(); guard requestID == marker else { return }; _ = await tv.commit(localized("Данные сезона обновлены"), { try $0.mergeSeason(season, into: series.id) }) }
        catch is CancellationError {} catch { if requestID == marker { seasonError = error.localizedDescription } }
    }
    private func refresh() {
        guard let id = series.tmdbID else { return }; refreshing = true
        manualTask = Task { defer { refreshing = false }; do { let remote = try await store.tmdb.tvDetails(id: id, token: store.tmdbToken ?? ""); try Task.checkCancellation(); _ = await tv.commit(localized("Сериал обновлён; оценки и прогресс сохранены"), { try $0.mergeMetadata(remote, into: series.id) }) } catch is CancellationError {} catch { tv.error = error.localizedDescription } }
    }
}
private struct TVEpisodeRow: View {
    @EnvironmentObject var tv: TVStore
    var series: TVSeries
    var episode: TVEpisode
    @State private var confirming = false
    private var seen: Bool { tv.data.seen[series.id]?.contains(episode.key) == true }
    private var count: Int { tv.data.watchesBySeries[series.id]?.filter { $0.episode == episode.key }.count ?? 0 }
    var body: some View {
        HStack(spacing: 14) {
            Button { if seen { confirming = true } else { tv.update(localized("Серия просмотрена")) { try $0.markEpisode(series.id, key: episode.key) } } } label: { Image(systemName: seen ? "checkmark.circle.fill" : "circle").font(.system(size: 23, weight: .light)).foregroundStyle(seen ? Palette.tmdb : Palette.secondary) }.buttonStyle(.plain).disabled(!seen && !series.canWatch(episode)).accessibilityLabel("\(episode.key.label): \(seen ? localized("просмотрено") : localized("отметить просмотренной"))")
            Text(episode.key.label).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(Palette.tmdb).frame(width: 66)
            VStack(alignment: .leading, spacing: 5) { Text(episode.title).font(.callout); Text([episode.airDate?.display ?? localized("Дата выхода не указана"), episode.runtime.map { localized("\($0) мин") }].compactMap { $0 }.joined(separator: " · ")).font(.caption).secondaryText() }.frame(maxWidth: .infinity, alignment: .leading)
            if !series.canWatch(episode) && !seen { Label(localized("Ожидается"), systemImage: "clock").font(.caption).secondaryText() }
            if count > 1 { Text("×\(count)").font(.caption).secondaryText() }
            Menu { Button(seen ? localized("Записать повтор…") : localized("Указать дату просмотра…")) { tv.sheet = .episode(series.id, episode.key, seen) }.disabled(!series.canWatch(episode)); if seen { Button(localized("Снять отметку и удалить просмотры этой серии"), role: .destructive) { confirming = true } } } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).fixedSize()
        }.padding(16).background(Palette.surface, in: RoundedRectangle(cornerRadius: 10))
            .confirmationDialog(localized("Снять отметку \(episode.key.label)? Будут удалены записи этой серии: \(count)."), isPresented: $confirming, titleVisibility: .visible) { Button(localized("Снять отметку"), role: .destructive) { tv.update { $0.unmarkEpisode(series.id, key: episode.key) } }; Button(localized("Отмена"), role: .cancel) {} }
    }
}
