import SwiftUI
import CineCore

enum TVSearch {
    static func matches(_ show: TVSeries, _ query: String) -> Bool {
        let words = query.folded.split(whereSeparator: \.isWhitespace)
        if words.isEmpty { return true }
        let text = ([show.title, show.originalTitle] + show.genres.map(\.name) + show.creators.map(\.name) + show.networks).joined(separator: " ").folded
        return words.allSatisfy { text.contains($0) }
    }
}
struct TVHomeView: View {
    @EnvironmentObject private var tv: TVStore
    private var queued: [TVSeries] { tv.archive.queue.prefix(4).compactMap { tv.data.byID[$0.seriesID] } }
    private var continuing: [TVSeries] {
        tv.archive.series.filter { $0.status == .watching && tv.data.progress[$0.id]?.next != nil }.sorted {
            lastWatch($0) > lastWatch($1)
        }
    }
    private var upcoming: [TVSeries] {
        tv.archive.series.filter { tv.data.progress[$0.id]?.upcoming != nil }.sorted {
            (tv.data.progress[$0.id]?.upcoming?.airDate?.value ?? "") < (tv.data.progress[$1.id]?.upcoming?.airDate?.value ?? "")
        }
    }
    private func lastWatch(_ show: TVSeries) -> Date {
        tv.data.watchesBySeries[show.id]?.map(\.createdAt).max() ?? show.createdAt
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                ArchiveMetrics(items: [
                    (localized("Сериалов"), "\(tv.archive.series.count)"),
                    (localized("Просмотрено серий"), "\(tv.data.statistics[.episodes])"),
                    (localized("Закрыто сезонов"), "\(tv.data.statistics[.seasons])"),
                    (localized("В очереди"), "\(tv.archive.queue.count)")
                ])
                if let series = continuing.first ?? tv.archive.series.first {
                    DashboardColumns {
                        feature(series)
                    } trailing: {
                        releaseSchedule
                    }
                    if continuing.count > 1 {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionHeading(title: localized("Смотрю сейчас"), action: localized("В библиотеку")) {
                                tv.status = .watching
                                tv.page = .library
                            }
                            ForEach(Array(continuing.dropFirst().prefix(5))) { TVSeriesRow(series: $0) }
                        }
                    }
                    if !queued.isEmpty { queueShelf }
                } else {
                    EmptyArchive(onManual: { tv.sheet = .editor(TVSeries()) }, onSearch: { tv.sheet = .search })
                }
            }.padding(24).frame(maxWidth: 1190, alignment: .leading).frame(maxWidth: .infinity)
        }
    }

    private func feature(_ series: TVSeries) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            SectionHeading(title: continuing.isEmpty ? localized("Из библиотеки") : localized("Продолжить просмотр"),
                           action: localized("Библиотека")) { tv.status = nil; tv.page = .library }
            HStack(spacing: 19) {
                TVPoster(series: series, pixels: 320).frame(width: 116).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 9) {
                    Text(series.title).font(.system(size: 24, weight: .semibold)).lineLimit(3)
                    Text(series.subtitle).font(.callout).secondaryText()
                    if let next = tv.data.progress[series.id]?.next, series.status == .watching {
                        Text([next.key.label, next.title].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.callout).lineLimit(2)
                        Button(localized("Записать просмотр"), systemImage: "play") { tv.markNext(series.id) }
                            .buttonStyle(PrimaryButtonStyle())
                        Button(localized("Карточка сериала")) { tv.show(series.id) }.buttonStyle(.plain).foregroundStyle(Palette.accent)
                    } else {
                        Button(localized("Карточка сериала")) { tv.show(series.id) }.buttonStyle(PrimaryButtonStyle())
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.panel()
            Button(localized("Выбрать сериал на вечер"), systemImage: "shuffle") { tv.sheet = .tonight }
        }
    }

    private var releaseSchedule: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(title: localized("Ближайшие серии"))
            Divider()
            if upcoming.isEmpty { PanelHint(text: localized("Даты появятся, когда в сохранённых сезонах будут указаны будущие серии.")) }
            ForEach(Array(upcoming.prefix(5))) { series in
                if let episode = tv.data.progress[series.id]?.upcoming {
                    Button { tv.show(series.id) } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(series.title).font(.callout.weight(.medium)).lineLimit(1)
                                Text(episode.key.label).font(.caption).secondaryText()
                            }
                            Spacer()
                            if let date = episode.airDate { Text(date.display).font(.caption).monospacedDigit().secondaryText() }
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Divider()
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var queueShelf: some View {
        VStack(alignment: .leading, spacing: 13) {
            SectionHeading(title: localized("В очереди"), action: localized("Вся очередь")) { tv.page = .watchlist }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], alignment: .leading, spacing: 8) {
                ForEach(queued) { series in
                    Button { tv.show(series.id) } label: {
                        HStack(spacing: 10) {
                            TVPoster(series: series, pixels: 120).frame(width: 38)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(series.title).font(.subheadline.weight(.medium)).lineLimit(2)
                                Text(series.status.title).font(.caption).secondaryText()
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.padding(8).background(Palette.surface, in: RoundedRectangle(cornerRadius: 5))
                            .multilineTextAlignment(.leading).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}
struct TVLibraryView: View {
    @EnvironmentObject var tv: TVStore
    private var series: [TVSeries] {
        tv.archive.series.filter { (tv.status == nil || $0.status == tv.status) && (!tv.favoritesOnly || $0.favorite) && TVSearch.matches($0, tv.search) }.sorted {
            switch tv.sort {
            case "title": return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            case "rating": if $0.rating != $1.rating { return ($0.rating ?? -1) > ($1.rating ?? -1) }; return $0.title < $1.title
            case "progress": return (tv.data.progress[$0.id]?.fraction ?? 0) > (tv.data.progress[$1.id]?.fraction ?? 0)
            default: return $0.createdAt > $1.createdAt
            }
        }
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Picker(localized("Статус"), selection: $tv.status) { Text(localized("Все статусы")).tag(TVStatus?.none); ForEach(TVStatus.allCases, id: \.self) { Text($0.title).tag(Optional($0)) } }.labelsHidden().frame(width: 140)
                Spacer(minLength: 4)
                Toggle(isOn: $tv.favoritesOnly) { Image(systemName: tv.favoritesOnly ? "heart.fill" : "heart") }
                    .toggleStyle(.button).help(localized("Только избранные")).accessibilityLabel(localized("Только избранные"))
                Picker(localized("Сортировка"), selection: $tv.sort) { Text(localized("Недавно добавлены")).tag("recent"); Text(localized("По названию")).tag("title"); Text(localized("По моей оценке")).tag("rating"); Text(localized("По прогрессу")).tag("progress") }.labelsHidden().frame(width: 160)
                Picker(localized("Вид"), selection: Binding(get: { tv.archive.settings.libraryTable }, set: { value in tv.update("") { $0.settings.libraryTable = value } })) { Image(systemName: "square.grid.2x2").tag(false); Image(systemName: "list.bullet").tag(true) }.labelsHidden().pickerStyle(.segmented).frame(width: 70)
            }.controlSize(.small).padding(.horizontal, 24).padding(.vertical, 12)
            Divider()
            HStack {
                Text(localized("Сериалов: \(series.count)")).monospacedDigit().secondaryText()
                Spacer()
                if tv.status != nil || tv.favoritesOnly {
                    Button(localized("Сбросить фильтры")) { tv.status = nil; tv.favoritesOnly = false }.buttonStyle(.link)
                }
            }.font(.caption).padding(.horizontal, 24).padding(.vertical, 12)
            if tv.archive.series.isEmpty { EmptyState(icon: "tv", title: localized("Библиотека пуста"), detail: localized("Добавьте сериал вручную или найдите его в TMDB."), action: localized("Добавить сериал")) { tv.sheet = .editor(TVSeries()) }; Spacer() }
            else if series.isEmpty { EmptyState(icon: "magnifyingglass", title: localized("Нет подходящих сериалов"), detail: localized("Измените поиск или сбросьте фильтры."), action: localized("Сбросить")) { tv.search = ""; tv.status = nil; tv.favoritesOnly = false }; Spacer() }
            else if tv.archive.settings.libraryTable {
                Table(series) {
                    TableColumn(localized("Сериал")) { show in Button(show.title) { tv.show(show.id) }.buttonStyle(.plain) }.width(min: 145, ideal: 190)
                    TableColumn(localized("Статус")) { Text($0.status.title).font(.caption) }.width(75)
                    TableColumn(localized("Серии")) { show in Text("\(tv.data.progress[show.id]?.watched ?? 0) / \(tv.data.progress[show.id]?.total ?? 0)").monospacedDigit() }.width(70)
                    TableColumn(localized("Моя")) { Text(Rating.text($0.rating)).foregroundStyle(Palette.accent) }.width(45)
                    TableColumn("TMDB") { TMDBRatingBadge(rating: $0.tmdbRating, compact: true) }.width(70)
                }.padding(.horizontal, 18)
            } else { ScrollView { TVGrid(series: series).padding(.horizontal, 28).padding(.bottom, 28) } }
        }
    }
}
struct TVWatchlistView: View {
    @EnvironmentObject var tv: TVStore
    private var entries: [TVQueueEntry] { tv.archive.queue.filter { tv.data.byID[$0.seriesID].map { TVSearch.matches($0, tv.search) } ?? false }.sorted { $0.priority == $1.priority ? $0.createdAt < $1.createdAt : $0.priority.rawValue > $1.priority.rawValue } }
    var body: some View {
        ScrollView { LazyVStack(alignment: .leading, spacing: 16) {
            HStack { Text(localized("\(entries.count) сериалов в ваших планах")).font(.callout).secondaryText(); Spacer(); Button(localized("Что на вечер?")) { tv.sheet = .tonight } }
            if entries.isEmpty { EmptyState(icon: "bookmark", title: localized("Новые истории впереди"), detail: localized("Добавьте сериал и включите «Хочу посмотреть» с нужным приоритетом."), action: localized("Найти сериал")) { tv.sheet = .search } }
            ForEach(entries) { entry in if let series = tv.data.byID[entry.seriesID] { TVQueueRow(series: series, entry: entry) } }
        }.padding(28) }
    }
}
private struct TVQueueRow: View {
    @EnvironmentObject var tv: TVStore
    var series: TVSeries
    var entry: TVQueueEntry
    @State private var note = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TVSeriesRow(series: series)
            HStack {
                TextField(localized("Заметка к плану"), text: $note).textFieldStyle(.roundedBorder)
                if note != entry.note { Button(localized("Сохранить")) { let text = note; tv.update { a in if let i = a.queue.firstIndex(where: { $0.seriesID == entry.seriesID }) { a.queue[i].note = text } } } }
                Picker(localized("Приоритет"), selection: Binding(get: { entry.priority }, set: { value in tv.update { try $0.setQueue(series.id, included: true, priority: value) } })) { ForEach(Priority.allCases.reversed(), id: \.self) { Text($0.title).tag($0) } }.labelsHidden().frame(width: 115)
                Button { tv.queued(series.id) } label: { Image(systemName: "bookmark.slash") }.help(localized("Убрать из очереди"))
            }.font(.caption).padding(.horizontal, 16).padding(.bottom, 14)
        }.background(Palette.surface, in: RoundedRectangle(cornerRadius: 12)).onAppear { note = entry.note }.onChange(of: entry.note) { _, value in note = value }
    }
}
struct TVDiaryView: View {
    @EnvironmentObject var tv: TVStore
    @State private var month = ""
    @State private var undated = false
    private var watches: [TVWatch] { tv.archive.watches.filter { watch in
        guard let show = tv.data.byID[watch.seriesID] else { return false }
        let episode = tv.data.episodeBySeries[watch.seriesID]?[watch.episode]
        let query = tv.search.folded
        return (month.isEmpty || watch.day?.value.hasPrefix(month) == true) && (!undated || watch.day == nil) && (query.isEmpty || TVSearch.matches(show, query) || (episode?.title.folded.contains(query) ?? false) || watch.episode.label.folded.contains(query) || watch.note.folded.contains(query))
    }.sorted { $0.day == $1.day ? $0.createdAt > $1.createdAt : ($0.day?.value ?? "") > ($1.day?.value ?? "") } }
    private var months: [String] { Set(tv.archive.watches.compactMap { $0.day.map { String($0.value.prefix(7)) } }).sorted(by: >) }
    private var groups: [(String, [TVWatch])] {
        let dictionary = Dictionary(grouping: watches) { $0.day.map { String($0.value.prefix(7)) } ?? "" }
        return dictionary.keys.sorted(by: >).map { ($0, dictionary[$0]!) }
    }
    var body: some View {
        ScrollView { LazyVStack(alignment: .leading, spacing: 14) {
            ArchiveMetrics(items: [(localized("Просмотры серий"), String(tv.archive.watches.count)), (localized("Дни просмотра"), String(tv.data.statistics[.days])), (localized("Повторы"), String(tv.data.statistics[.rewatches]))])
            HStack { Picker(localized("Период"), selection: $month) { Text(localized("Вся история")).tag(""); ForEach(months, id: \.self) { Text($0).tag($0) } }.labelsHidden().frame(width: 180).disabled(undated); Toggle(localized("Без даты"), isOn: $undated).onChange(of: undated) { _, value in if value { month = "" } }; Spacer() }
            if watches.isEmpty { EmptyState(icon: "calendar", title: localized("Нет записей о просмотрах"), detail: localized("Отметьте просмотр в карточке сериала.")) }
            ForEach(groups, id: \.0) { group in
                HStack {
                    Text(group.0.isEmpty ? localized("Без точной даты") : diaryMonthTitle(group.0)).font(.headline)
                    Spacer()
                    Text(localized("\(group.1.count) просмотров")).font(.caption).secondaryText()
                }.padding(.top, 8)
                LazyVStack(spacing: 0) {
                    Divider()
                    ForEach(group.1) { watch in
                        if let show = tv.data.byID[watch.seriesID] {
                            TVDiaryRow(watch: watch, series: show)
                            Divider()
                        }
                    }
                }
            }
        }.padding(24) }
    }
}
private struct TVDiaryRow: View {
    @EnvironmentObject var tv: TVStore
    var watch: TVWatch
    var series: TVSeries
    @State private var deleting = false
    var body: some View {
        HStack(spacing: 16) {
            Text(watch.day?.display ?? localized("Без даты")).font(.caption).monospacedDigit().secondaryText().frame(width: 76, alignment: .leading)
            TVPoster(series: series, pixels: 160).frame(width: 42)
            VStack(alignment: .leading, spacing: 7) { Button(series.title) { tv.show(series.id) }.buttonStyle(.plain).font(.headline); Text("\(watch.episode.label) · \(tv.data.episodeBySeries[series.id]?[watch.episode]?.title ?? localized("Серия"))").font(.callout).secondaryText(); if !watch.note.isEmpty { Text(watch.note).font(.caption).secondaryText().lineLimit(2) } }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(spacing: 6) { RatingBadge(rating: series.rating); TMDBRatingBadge(rating: series.tmdbRating, compact: true) }
            Menu { Button(localized("Изменить дату и заметку")) { tv.sheet = .editWatch(watch) }; Button(localized("Удалить просмотр"), role: .destructive) { deleting = true } } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).fixedSize()
        }.padding(.horizontal, 11).padding(.vertical, 9).background(Palette.surface.opacity(0.48))
            .confirmationDialog(localized("Удалить запись о просмотре \(watch.episode.label)?"), isPresented: $deleting, titleVisibility: .visible) { Button(localized("Удалить просмотр"), role: .destructive) { tv.update { $0.removeWatch(watch.id) } }; Button(localized("Отмена"), role: .cancel) {} }
    }
}
struct TVRankingsView: View {
    @EnvironmentObject var tv: TVStore
    private var ranked: [TVSeries] { tv.archive.series.filter { $0.rating != nil && TVSearch.matches($0, tv.search) }.sorted { $0.rating == $1.rating ? $0.title < $1.title : ($0.rating ?? 0) > ($1.rating ?? 0) } }
    var body: some View { ScrollView { LazyVStack(alignment: .leading, spacing: 16) {
        if ranked.isEmpty { EmptyState(icon: "star", title: localized("Здесь будут ваши фавориты"), detail: localized("Поставьте сериалу общую оценку в его карточке.")) }
        ForEach(Array(ranked.enumerated()), id: \.element.id) { index, show in HStack(spacing: 12) { Text(String(format: "%02d", index + 1)).font(.system(size: 24, weight: .light, design: .rounded)).foregroundStyle(Palette.accent).frame(width: 35); TVSeriesRow(series: show) } }
    }.padding(28) } }
}
struct TVTonightView: View {
    @EnvironmentObject var tv: TVStore
    @Environment(\.dismiss) private var dismiss
    @State private var minutes = 60
    @State private var unknown = false
    private var choices: [TVSeries] { tv.archive.series.filter { show in
        guard [.planned, .watching].contains(show.status), let next = tv.data.progress[show.id]?.next else { return false }
        return (next.runtime ?? show.typicalRuntime).map { $0 <= minutes } ?? unknown
    }.sorted { priority($0) > priority($1) } }
    private func priority(_ show: TVSeries) -> Int { tv.archive.queue.first(where: { $0.seriesID == show.id })?.priority.rawValue ?? 1 }
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack { Text(localized("Одна серия на вечер")).font(.title2); Spacer(); Button(localized("Готово")) { dismiss() } }
            Text(localized("Следующие серии из ваших планов и текущего просмотра. Будущие выпуски исключены.")).font(.callout).secondaryText()
            Picker(localized("Есть времени"), selection: $minutes) { Text(localized("30 минут")).tag(30); Text(localized("60 минут")).tag(60); Text(localized("90 минут")).tag(90); Text(localized("120 минут")).tag(120) }.pickerStyle(.segmented)
            Toggle(localized("Включать серии без известной длительности"), isOn: $unknown).font(.caption)
            ScrollView { LazyVStack(spacing: 14) { if choices.isEmpty { EmptyState(icon: "moon.stars", title: localized("Пока ничего подходящего"), detail: localized("Увеличьте время или добавьте сериал с составом сезонов.")) }; ForEach(choices) { show in Button { dismiss(); tv.show(show.id) } label: { HStack { TVPoster(series: show, pixels: 160).frame(width: 48); VStack(alignment: .leading, spacing: 8) { Text(show.title).font(.headline); Text(tv.data.progress[show.id]?.next?.key.label ?? "").font(.caption).secondaryText() }; Spacer(); Text((tv.data.progress[show.id]?.next?.runtime ?? show.typicalRuntime).map { localized("~\($0) мин") } ?? localized("Время неизвестно")).font(.caption).foregroundStyle(Palette.tmdb) }.panel() }.buttonStyle(.plain) } } }
        }.padding(24).frame(width: 680, height: 650).background(Palette.background)
    }
}
