import SwiftUI
import CineCore

struct TasteInsightsView: View {
    @EnvironmentObject var store: AppStore
    var insights: TasteInsights
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SectionHeading(title: localized("Мой вкус в кино"), subtitle: localized("Текущие личные оценки фильмов, просмотренных в выбранный период"))
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    Label(localized("Самый насыщенный месяц"), systemImage: "calendar").font(.headline)
                    if let month = insights.busiestMonth {
                        Text(month.name).font(.system(size: 27, weight: .medium, design: .rounded)).foregroundStyle(Palette.accent)
                        Text(localized("\(month.count) сеансов в выбранном периоде")).font(.callout)
                        Text(localized("Повторные просмотры учитываются. При равенстве выбран более поздний месяц.")).font(.caption).secondaryText().lineSpacing(3)
                    } else { Text(localized("Появится после первого просмотра с датой.")).font(.callout).secondaryText() }
                }.frame(maxWidth: .infinity, alignment: .leading).panel()
            }
            Text(localized("Средние оценки ниже рассчитаны по уникальным просмотренным фильмам. Показываем группы с 3 и более оценками; фильмы без оценки не снижают среднее.")).font(.caption).secondaryText().lineSpacing(3)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 290), spacing: 18, alignment: .top)], alignment: .leading, spacing: 18) {
                averages(localized("Любимые режиссёры"), insights.directors, directors: true)
                averages(localized("Любимые жанры"), insights.genres, directors: false)
            }.id("averages")
            VStack(alignment: .leading, spacing: 16) {
                Text(localized("Кино каких десятилетий вы смотрите")).font(.headline)
                if insights.decades.isEmpty { Text(localized("Здесь появятся десятилетия просмотренных фильмов.")).font(.callout).secondaryText() }
                ForEach(insights.decades) { decade in
                    HStack(spacing: 14) {
                        Text(decade.title).font(.caption).frame(width: 110, alignment: .leading)
                        GeometryReader { proxy in
                            RoundedRectangle(cornerRadius: 3).fill(Palette.accent.opacity(0.65))
                                .frame(width: max(3, proxy.size.width * CGFloat(decade.movieCount) / CGFloat(max(1, insights.decades.map(\.movieCount).max() ?? 1))))
                        }.frame(height: 6)
                        Text("\(decade.movieCount)").font(.caption).monospacedDigit().frame(width: 30, alignment: .trailing)
                        Text(decade.averageRating.map(score) ?? "—").font(.caption).foregroundStyle(Palette.accent).monospacedDigit().frame(width: 34, alignment: .trailing)
                    }.accessibilityElement(children: .ignore).accessibilityLabel(localized("\(decade.title): \(decade.movieCount) фильмов; средняя оценка \(decade.averageRating.map(score) ?? localized("не указана"))"))
                }
                if !insights.decades.isEmpty { Text(localized("Справа — число фильмов и средняя моя оценка. Десятилетие определено по году выхода фильма.")).font(.caption).secondaryText() }
            }.panel().id("decades")
        }
    }
    private func averages(_ title: String, _ groups: [RatingInsight], directors: Bool) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.headline)
            if groups.isEmpty { Text(localized("Нужно оценить хотя бы 3 просмотренных фильма одного \(directors ? localized("режиссёра") : localized("жанра")).")).font(.callout).secondaryText().lineSpacing(3) }
            ForEach(Array(groups.prefix(8))) { group in
                Button {
                    var filter = MovieFilter(); filter.watched = true
                    if directors { filter.directors = [group.id] } else { filter.genres = [group.id] }
                    store.search = ""; store.filter = filter; store.sort = .rating; store.libraryAnchor = nil; store.selectedMovie = nil; store.page = .library
                } label: {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) { Text(group.name).font(.callout).lineLimit(2); Text(localized("Оценено \(group.ratedCount) из \(group.movieCount) фильмов")).font(.caption2).secondaryText() }
                        Spacer(minLength: 4)
                        Text(score(group.averageRating)).font(.system(size: 20, weight: .medium, design: .rounded)).foregroundStyle(Palette.accent).monospacedDigit()
                        Image(systemName: "chevron.right").font(.caption2).secondaryText()
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help(localized("Открыть эти фильмы в библиотеке"))
            }
        }.frame(maxWidth: .infinity, alignment: .leading).panel()
    }
    private func score(_ value: Double) -> String { String(format: "%.2f", value).replacingOccurrences(of: ".", with: ",") }
}

struct LibraryProgressView: View {
    @EnvironmentObject var store: AppStore
    @State private var allCollections = false
    private var progress: LibraryProgress { store.data.progress }
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SectionHeading(title: localized("Коллекции и планы"), subtitle: localized("Вся библиотека · эти показатели не зависят от периода выше"))
            HStack(alignment: .top, spacing: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    Label(localized("Сколько кино впереди"), systemImage: "bookmark").font(.headline)
                    Text(localized("\(progress.queueMinutes / 60) ч \(progress.queueMinutes % 60) м")).font(.system(size: 27, weight: .medium, design: .rounded)).foregroundStyle(Palette.accent)
                    Text(localized("\(progress.queueCount) фильмов в очереди · у \(progress.queueUnknownRuntime) длительность не указана")).font(.caption).secondaryText().lineSpacing(3)
                    Button(localized("Выбрать фильм на вечер →")) { store.sheet = .tonight }.buttonStyle(.plain).foregroundStyle(Palette.accent).font(.callout)
                }.frame(maxWidth: .infinity, alignment: .leading).panel()
            }
            VStack(alignment: .leading, spacing: 16) {
                Text(localized("Ваш путь по коллекциям")).font(.headline)
                if progress.collections.isEmpty { Text(localized("Создайте коллекцию — здесь появится прогресс её просмотра.")).font(.callout).secondaryText() }
                ForEach(Array(progress.collections.prefix(allCollections ? Int.max : 6))) { collection in
                    Button { store.openCollection(collection.id) } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack { Text(collection.title).font(.callout).lineLimit(2); Spacer(minLength: 8); Text("\(collection.watched) / \(collection.total)").font(.caption).monospacedDigit().foregroundStyle(Palette.accent); if collection.total > 0 && collection.watched == collection.total { Image(systemName: "checkmark.circle.fill").foregroundStyle(Palette.success) } else { Image(systemName: "chevron.right").font(.caption).secondaryText() } }
                            ProgressView(value: collection.fraction).tint(Palette.accent)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).help(localized("Открыть коллекцию"))
                }
                if progress.collections.count > 6 { Button(allCollections ? localized("Свернуть") : localized("Все коллекции (\(progress.collections.count))")) { allCollections.toggle() }.buttonStyle(.plain).foregroundStyle(Palette.accent) }
                Text(localized("Каждый фильм учитывается один раз. Ручные топы в этот список не входят.")).font(.caption).secondaryText()
            }.panel()
        }
    }
}
