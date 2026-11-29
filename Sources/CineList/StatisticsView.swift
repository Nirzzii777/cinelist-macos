import SwiftUI
import Charts
import CineCore

struct RankingsView: View {
    @EnvironmentObject var store: AppStore
    @State private var manual = false
    @State private var kind = "all"
    @State private var year = Day.today.year
    @State private var genre: String?
    @State private var limit = 10
    private var ranking: [Movie] {
        Array(store.data.ranking.lazy.filter { movie in
            (kind != "release" || movie.year == year)
                && (kind != "watched" || store.data.index.watchedByYear[year]?.contains(movie.id) == true)
                && (kind != "genre" || genre == nil || movie.genres.contains { $0.id == genre })
        }.prefix(limit))
    }
    var body: some View {
        VStack(spacing: 0) {
            Picker(localized("Тип рейтинга"), selection: $manual) { Text(localized("По моим оценкам")).tag(false); Text(localized("Мои ручные топы")).tag(true) }.labelsHidden().pickerStyle(.segmented).frame(width: 330).padding(.vertical, 20)
            if manual { CollectionsView(rankingOnly: true) } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack {
                            Picker(localized("Рейтинг"), selection: $kind) { Text(localized("Лучшие за всё время")).tag("all"); Text(localized("По году выхода")).tag("release"); Text(localized("Просмотрено в году")).tag("watched"); Text(localized("По жанру")).tag("genre") }.labelsHidden()
                            if kind == "release" || kind == "watched" { TextField(localized("Год"), value: $year, format: .number.grouping(.never)).frame(width: 70).textFieldStyle(.roundedBorder) }
                            if kind == "genre" { Picker(localized("Жанр"), selection: $genre) { Text(localized("Все жанры")).tag(String?.none); ForEach(uniqueGenres) { Text($0.name).tag(Optional($0.id)) } }.labelsHidden() }
                            Spacer(); Picker(localized("Показать"), selection: $limit) { Text("10").tag(10); Text("25").tag(25); Text("50").tag(50); Text(localized("Все")).tag(Int.max) }.frame(width: 110)
                        }
                        Text(localized("Текущая общая оценка · только просмотренные фильмы · каждый фильм один раз")).font(.caption).secondaryText()
                        if ranking.isEmpty { EmptyState(icon: "list.number", title: localized("Рейтинг ещё впереди"), detail: localized("Запишите просмотры и поставьте фильмам общие личные оценки. Неоценённые фильмы сюда не попадают.")) }
                        ForEach(Array(ranking.enumerated()), id: \.element.id) { index, movie in
                            Button { store.show(movie.id) } label: { HStack(spacing: 20) { Text(String(format: "%02d", index + 1)).font(.system(size: 26, weight: .light, design: .rounded)).foregroundStyle(index < 3 ? Palette.accent : Palette.secondary).frame(width: 40); PosterView(movie: movie, directory: store.directory, pixelSize: 160).frame(width: 48); VStack(alignment: .leading, spacing: 8) { Text(movie.title).font(.system(size: 15, weight: .semibold)); Text(movie.subtitle + " · " + movie.directors.map(\.name).joined(separator: ", ")).font(.caption).secondaryText() }; Spacer(); VStack(alignment: .trailing, spacing: 4) { Text(Rating.text(movie.rating)).font(.system(size: 23, weight: .medium, design: .rounded)).foregroundStyle(Palette.accent); Text(localized("МОЯ ОЦЕНКА")).font(.system(size: 7)).tracking(1).secondaryText() } }.padding(15).background(Palette.surface, in: RoundedRectangle(cornerRadius: 10)) }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal, 28).padding(.bottom, 28)
                }
            }
        }
    }
    private var uniqueGenres: [Facet] { Array(store.data.index.genres.values).sorted { $0.name < $1.name } }
}

struct StatisticsView: View {
    @EnvironmentObject var store: AppStore
    @State private var period = Period()
    @State private var calculated: Statistics?
    @State private var calculatedTaste: TasteInsights?
    @State private var calculating = false
    private var stats: Statistics { period.kind == .allTime ? store.data.statistics : calculated ?? store.data.statistics }
    private var taste: TasteInsights { period.kind == .allTime ? store.data.taste : calculatedTaste ?? store.data.taste }
    var body: some View {
      ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    Picker(localized("Период"), selection: $period.kind) { Text(localized("За всё время")).tag(PeriodKind.allTime); Text(localized("Календарный год")).tag(PeriodKind.year); Text(localized("Между датами")).tag(PeriodKind.dates) }.frame(maxWidth: 300)
                    if period.kind == .year { TextField(localized("Год"), value: $period.year, format: .number.grouping(.never)).textFieldStyle(.roundedBorder).frame(width: 75) }
                    Spacer(); if calculating { ProgressView().controlSize(.small) }
                }
                if period.kind == .dates { HStack { DatePicker(localized("С"), selection: dayBinding($period.start), displayedComponents: .date); DatePicker(localized("по"), selection: dayBinding($period.end), displayedComponents: .date) }.environment(\.locale, InterfaceLanguage.current.locale) }
                HStack(spacing: 18) { Button(localized("Обзор")) { proxy.scrollTo("overview", anchor: .top) }; Button(localized("Мой вкус")) { proxy.scrollTo("taste", anchor: .top) }; Button(localized("Коллекции и планы")) { proxy.scrollTo("plans", anchor: .top) } }.buttonStyle(.plain).font(.caption).foregroundStyle(Palette.accent)
                VStack(spacing: 0) {
                    ArchiveMetrics(items: [
                        (localized("Фильмы"), String(stats.uniqueMovies)),
                        (localized("Просмотры"), String(stats.watches)),
                        (localized("Повторы"), String(stats.rewatches))
                    ])
                    ArchiveMetrics(items: [
                        (localized("Средняя оценка"), stats.averageRating.map { $0.formatted(.number.precision(.fractionLength(2))) } ?? "—"),
                        (localized("Время просмотра"), localized("\(stats.knownMinutes / 60) ч \(stats.knownMinutes % 60) м")),
                        (localized("Фильмы без оценки"), String(stats.unratedMovies))
                    ])
                }.id("overview")
                Text(localized("Текущая общая оценка каждого уникального фильма. Время рассчитано по текущей длительности с учётом повторов. У \(stats.unknownRuntimeEvents) просмотров длительность не указана. \(stats.undatedEvents) просмотров без даты учитываются только за всё время.")).font(.caption).secondaryText().lineSpacing(4)
                VStack(alignment: .leading, spacing: 15) {
                    Text(localized("Сеансы по месяцам")).font(.headline)
                    if stats.months.isEmpty { Text(localized("Нет датированных просмотров в выбранном периоде.")).font(.callout).secondaryText() }
                    else { Chart(Array(stats.months.suffix(18))) { bucket in BarMark(x: .value(localized("Месяц"), bucket.name), y: .value(localized("Просмотры"), bucket.count)).foregroundStyle(Palette.accent).cornerRadius(3) }.frame(height: 170).chartYAxis { AxisMarks(position: .leading) }.accessibilityLabel(stats.months.map { localized("\($0.name): \($0.count) просмотров") }.joined(separator: ", "))
                        Text(stats.months.map { "\($0.name): \($0.count)" }.joined(separator: " · ")).font(.system(size: 10)).secondaryText() }
                }.panel()
                TasteInsightsView(insights: taste).id("taste")
                LibraryProgressView().id("plans")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 290), spacing: 18)], alignment: .leading, spacing: 18) {
                    bars(localized("Жанры"), stats.genres); bars(localized("Страны"), stats.countries); bars(localized("Режиссёры"), stats.directors); bars(localized("Распределение общих оценок"), stats.ratings); bars(localized("Просмотры по годам"), stats.years)
                }
                Text(localized("В очереди: \(store.archive.watchlist.count) · В избранном: \(store.archive.movies.filter(\.favorite).count). Один фильм может учитываться в нескольких жанрах и странах.")).font(.caption).secondaryText()
            }.padding(28)
        }.onChange(of: store.statisticsAnchor) { _, target in
            if let target { proxy.scrollTo(target, anchor: .top); store.statisticsAnchor = nil }
        }
      }.task(id: StatisticsRequest(revision: store.data.analyticsRevision, period: period)) {
            if period.kind == .allTime { calculated = nil; calculatedTaste = nil; calculating = false; return }
            calculating = true; let archive = store.archive, p = period
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            let work = Task.detached(priority: .utility) { (Statistics.calculate(archive, period: p), TasteInsights.calculate(archive, period: p)) }
            let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard !Task.isCancelled else { return }; calculated = result.0; calculatedTaste = result.1; calculating = false
        }
    }
    private func bars(_ title: String, _ buckets: [CountBucket]) -> some View {
        VStack(alignment: .leading, spacing: 15) { Text(title).font(.headline); if buckets.isEmpty { Text(localized("Пока нет данных")).font(.callout).secondaryText() }; ForEach(Array(buckets.prefix(8).enumerated()), id: \.offset) { _, bucket in HStack { Text(bucket.name).font(.caption).lineLimit(2).frame(width: 110, alignment: .leading); GeometryReader { proxy in RoundedRectangle(cornerRadius: 2).fill(Palette.accent.opacity(0.7)).frame(width: max(2, proxy.size.width * CGFloat(bucket.count) / CGFloat(max(1, buckets.map(\.count).max() ?? 1)))) }.frame(height: 5); Text("\(bucket.count)").font(.caption).monospacedDigit().frame(width: 25, alignment: .trailing) }.accessibilityElement(children: .combine) } }.frame(maxWidth: .infinity, alignment: .leading).panel()
    }
}
private struct StatisticsRequest: Hashable { var revision: Int; var period: Period }
func dayBinding(_ binding: Binding<Day>) -> Binding<Date> { Binding(get: { binding.wrappedValue.date }, set: { binding.wrappedValue = Day(date: $0) }) }
