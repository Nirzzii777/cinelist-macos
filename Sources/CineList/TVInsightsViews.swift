import SwiftUI
import CineCore

struct TVStatisticsView: View {
    @EnvironmentObject var tv: TVStore
    private var stats: TVStatistics { tv.data.statistics }
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 25) {
            VStack(spacing: 0) {
                ArchiveMetrics(items: [(localized("Просмотрены сериалы"), String(stats[.series])), (localized("Разные серии"), String(stats[.episodes])),
                                       (localized("Закрытые сезоны"), String(stats[.seasons])), (localized("Повторы"), String(stats[.rewatches]))])
                ArchiveMetrics(items: [(localized("Дни просмотра"), String(stats[.days])), (localized("Дней подряд"), String(stats[.streak])),
                                       (localized("Серий за день"), String(stats[.marathon])),
                                       (localized("Средняя оценка"), stats.averageRating.map { $0.formatted(.number.precision(.fractionLength(2))) } ?? "—")])
            }
            VStack(alignment: .leading, spacing: 15) {
                Text(localized("Время просмотра")).font(.title3.weight(.semibold))
                ArchiveMetrics(items: [(localized("Известная длительность"), localized("\(stats.knownMinutes / 60) ч \(stats.knownMinutes % 60) м")),
                                       (localized("По средней длительности"), localized("~\(stats.estimatedMinutes / 60) ч \(stats.estimatedMinutes % 60) м"))])
                Text(localized("Сеансы без хронометража: \(stats.unknownRuntime). Просмотры без даты: \(stats.undated). Средняя оценка — по уникальным просмотренным сериалам; пропуски исключены.")).font(.caption).secondaryText()
            }.panel()
            VStack(alignment: .leading, spacing: 14) { Text(localized("Ваши жанры")).font(.title3.weight(.semibold)); if stats.byGenre.isEmpty { Text(localized("Жанры появятся после первого просмотра.")).font(.callout).secondaryText() }; ForEach(Array(stats.byGenre.prefix(10)), id: \.0) { name, count in bar(name, count: count, max: stats.byGenre.first?.1 ?? 1) } }.panel()
            VStack(alignment: .leading, spacing: 14) { Text(localized("Серии по месяцам")).font(.title3.weight(.semibold)); if stats.byMonth.isEmpty { Text(localized("Для календаря нужны просмотры с датами.")).font(.callout).secondaryText() }; ForEach(Array(stats.byMonth.prefix(12)), id: \.0) { month, count in bar(month, count: count, max: stats.byMonth.map(\.1).max() ?? 1) } }.panel()
            VStack(alignment: .leading, spacing: 14) { Text(localized("Сейчас в библиотеке")).font(.title3.weight(.semibold)); ForEach(TVStatus.allCases, id: \.self) { status in HStack { Label(status.title, systemImage: status.icon); Spacer(); Text("\(tv.archive.series.filter { $0.status == status }.count)").monospacedDigit() }.font(.callout) } }.panel()
        }.padding(28) }
    }
    private func bar(_ name: String, count: Int, max: Int) -> some View { HStack(spacing: 14) { Text(name).font(.caption).frame(width: 130, alignment: .leading); ProgressView(value: Double(count), total: Double(Swift.max(1, max))).tint(Palette.tmdb); Text("\(count)").font(.caption).monospacedDigit().frame(width: 40, alignment: .trailing) } }
}

struct TVAchievementsView: View {
    @EnvironmentObject var tv: TVStore
    @State private var category = ""
    @State private var status = "all"
    @State private var query = ""
    private var earned: Int { TVAward.catalog.filter { tv.data.awardValue($0) >= $0.target }.count }
    private var awards: [TVAward] { TVAward.catalog.filter {
        (category.isEmpty || $0.displayCategory == category) && (query.isEmpty || $0.displayTitle.folded.contains(query.folded) || $0.displayDetail.folded.contains(query.folded)) && (status == "all" || (tv.data.awardValue($0) >= $0.target) == (status == "earned"))
    }.sorted {
        let a = tv.data.awardValue($0) >= $0.target, b = tv.data.awardValue($1) >= $1.target
        if a != b { return !a }
        let first = Double(tv.data.awardValue($0)) / Double($0.target), second = Double(tv.data.awardValue($1)) / Double($1.target)
        return first == second ? $0.id < $1.id : first > second
    } }
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 24) {
            ArchiveMetrics(items: [(localized("Открыто"), String(earned)), (localized("Всего достижений"), String(TVAward.catalog.count))])
            HStack { Picker(localized("Категория"), selection: $category) { Text(localized("Все категории")).tag(""); ForEach(Set(TVAward.catalog.map(\.displayCategory)).sorted(), id: \.self) { Text($0).tag($0) } }.labelsHidden().frame(width: 190); Picker(localized("Статус"), selection: $status) { Text(localized("Все")).tag("all"); Text(localized("Открытые")).tag("earned"); Text(localized("В пути")).tag("progress") }.pickerStyle(.segmented).frame(maxWidth: 300); Spacer() }
            TextField(localized("Найти достижение сериалов"), text: $query).textFieldStyle(.roundedBorder)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 18)], spacing: 18) { ForEach(awards) { award in
                Button { tv.sheet = .award(award.id) } label: { TVAwardCard(award: award) }.buttonStyle(.plain)
            } }
            if awards.isEmpty { Text(localized("Награды не найдены — попробуйте другую категорию.")).font(.callout).secondaryText() }
        }.padding(28) }
    }
}
private struct TVAwardCard: View {
    @EnvironmentObject var tv: TVStore
    var award: TVAward
    private var value: Int { tv.data.awardValue(award) }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { AchievementMedallion(icon: award.icon, color: Palette.badge(award.color), earned: value >= award.target, size: 58); Spacer(); Text(award.difficulty.title.uppercased()).font(.system(size: 8, weight: .bold)).tracking(1).foregroundStyle(Palette.badge(award.color)) }
            Text(award.displayCategory.uppercased()).font(.system(size: 8, weight: .medium)).tracking(1).secondaryText()
            Text(award.displayTitle).font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 42, alignment: .topLeading)
            Text(award.displayDetail).font(.caption).secondaryText().lineLimit(3).frame(minHeight: 40, alignment: .topLeading)
            ProgressView(value: Double(min(value, award.target)), total: Double(award.target)).tint(value >= award.target ? Palette.tmdb : Palette.secondary)
            HStack { Text(value >= award.target ? localized("Награда открыта") : localized("В пути")); Spacer(); Text("\(min(value, award.target)) / \(award.target)").monospacedDigit() }.font(.caption).foregroundStyle(value >= award.target ? Palette.tmdb : Palette.secondary)
        }.padding(20).background(Palette.surface, in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(value >= award.target ? Palette.badge(award.color).opacity(0.55) : Palette.border.opacity(0.5)))
    }
}
struct TVAwardDetail: View {
    @EnvironmentObject var tv: TVStore
    @Environment(\.dismiss) private var dismiss
    var award: TVAward
    var body: some View { VStack(alignment: .leading, spacing: 22) {
        HStack { Text(localized("Достижение сериалов")).font(.title2); Spacer(); Button(localized("Готово")) { dismiss() } }
        TVAwardCard(award: award)
        if let record = tv.archive.records.first(where: { $0.id == award.id }) { Label(localized("Впервые открыто: \(Day(date: record.firstOpened).display)"), systemImage: "calendar").font(.callout).secondaryText() }
        Text(localized("Прогресс рассчитывается по сериалам. Просмотры фильмов сюда не входят. Изменение истории может изменить выполнение; дата первого открытия сохраняется.")).font(.callout).secondaryText().lineSpacing(4)
    }.padding(28).frame(width: 580).background(Palette.background) }
}

struct TVCollectionsView: View {
    @EnvironmentObject var tv: TVStore
    @State private var selected: UUID?
    @State private var deleting: TVCollection?
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 22) {
            if let collection = tv.archive.collections.first(where: { $0.id == selected }) { detail(collection) }
            else {
                HStack {
                    Text(localized("Подборки: \(tv.archive.collections.count)")).font(.callout).secondaryText()
                    Spacer()
                    Button(localized("Создать подборку"), systemImage: "plus") { tv.sheet = .collection(TVCollection()) }.buttonStyle(PrimaryButtonStyle())
                }
                if tv.archive.collections.isEmpty {
                    EmptyState(icon: "rectangle.stack", title: localized("Подборок пока нет"), detail: localized("Выберите сериалы из библиотеки, чтобы собрать их в подборку."))
                }
                LazyVStack(spacing: 0) {
                    ForEach(tv.archive.collections) { collection in
                        Divider()
                        Button { selected = collection.id } label: {
                            HStack(spacing: 15) {
                                HStack(spacing: 4) {
                                    ForEach(Array(collection.seriesIDs.prefix(3)), id: \.self) { id in
                                        if let series = tv.data.byID[id] { TVPoster(series: series, pixels: 120).frame(width: 34) }
                                    }
                                    if collection.seriesIDs.isEmpty { Image(systemName: "rectangle.stack").foregroundStyle(Palette.tmdb) }
                                }.frame(width: 112, alignment: .leading)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(collection.title).font(.subheadline.weight(.semibold))
                                    if !collection.detail.isEmpty { Text(collection.detail).font(.caption).secondaryText().lineLimit(1) }
                                }.multilineTextAlignment(.leading)
                                Spacer()
                                Text(localized("Сериалов: \(collection.seriesIDs.count)")).font(.caption).secondaryText()
                                Image(systemName: "chevron.right").font(.caption2).secondaryText().accessibilityHidden(true)
                            }.padding(10).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
        }.padding(28) }
            .confirmationDialog(localized("Удалить подборку сериалов? Сами сериалы и просмотры сохранятся."), isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) { Button(localized("Удалить подборку"), role: .destructive) { if let collection = deleting { tv.update { $0.collections.removeAll { $0.id == collection.id } }; selected = nil; deleting = nil } }; Button(localized("Отмена"), role: .cancel) { deleting = nil } }
    }
    private func detail(_ collection: TVCollection) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack { Button(localized("← Все подборки")) { selected = nil }.buttonStyle(.plain).foregroundStyle(Palette.tmdb); Spacer(); Button(localized("Редактировать")) { tv.sheet = .collection(collection) }; Button { deleting = collection } label: { Image(systemName: "trash") }.help(localized("Удалить только подборку")) }
            Text(collection.title).font(.system(size: 30, weight: .medium, design: .serif)); if !collection.detail.isEmpty { Text(collection.detail).font(.callout).secondaryText() }
            if collection.seriesIDs.isEmpty { Text(localized("Добавьте сериалы через «Редактировать».")).font(.callout).secondaryText() }
            ForEach(Array(collection.seriesIDs.enumerated()), id: \.element) { index, id in if let series = tv.data.byID[id] {
                HStack(spacing: 10) { TVSeriesRow(series: series); VStack { Button { move(collection, from: index, by: -1) } label: { Image(systemName: "arrow.up") }.disabled(index == 0); Button { move(collection, from: index, by: 1) } label: { Image(systemName: "arrow.down") }.disabled(index == collection.seriesIDs.count - 1) }.buttonStyle(.plain) }
            } }
        }
    }
    private func move(_ collection: TVCollection, from: Int, by: Int) { tv.update("") { a in guard let i = a.collections.firstIndex(where: { $0.id == collection.id }), a.collections[i].seriesIDs.indices.contains(from), a.collections[i].seriesIDs.indices.contains(from + by) else { return }; a.collections[i].seriesIDs.swapAt(from, from + by); a.collections[i].updatedAt = Date() } }
}
