import SwiftUI
import CineCore

struct TVSeriesEditor: View {
    @EnvironmentObject var tv: TVStore
    @Environment(\.dismiss) private var dismiss
    let original: TVSeries
    @State private var series: TVSeries
    @State private var score: String
    @State private var year: String
    @State private var runtime: String
    @State private var genres: String
    @State private var queued = false
    @State private var priority: Priority = .normal
    @State private var seasonCount = "1"
    @State private var episodeCount = ""
    @State private var watchedAll = false
    @State private var initialQueue = false
    @State private var initialPriority: Priority = .normal
    @State private var error: String?
    init(series: TVSeries) {
        original = series; _series = State(initialValue: series); _score = State(initialValue: series.rating.map { Rating.text($0) } ?? "")
        _year = State(initialValue: series.firstAirDate.map { String($0.year) } ?? ""); _runtime = State(initialValue: series.typicalRuntime.map(String.init) ?? "")
        _genres = State(initialValue: series.genres.map(\.name).joined(separator: ", "))
    }
    private var existing: Bool { tv.data.byID[series.id] != nil }
    private var valid: Bool {
        !tv.saving && !series.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (score.isEmpty || (try? Rating.parse(score)) != nil)
        && (year.isEmpty || Int(year).map { (1...9999).contains($0) } == true) && (runtime.isEmpty || Int(runtime).map { (1...10000).contains($0) } == true)
        && (episodeCount.isEmpty || Int(episodeCount).map { (1...1000).contains($0) } == true && Int(seasonCount).map { (1...100).contains($0) } == true)
    }
    private var dirty: Bool { series != original || score != (original.rating.map { Rating.text($0) } ?? "") || runtime != (original.typicalRuntime.map(String.init) ?? "") || year != (original.firstAirDate.map { String($0.year) } ?? "") || genres != original.genres.map(\.name).joined(separator: ", ") || queued != initialQueue || priority != initialPriority || !episodeCount.isEmpty || watchedAll }
    var body: some View {
        FormShell(title: existing ? localized("Редактировать сериал") : localized("Новый сериал"), subtitle: localized("Одна личная оценка, своя очередь и прогресс по сериям."), saveTitle: existing ? localized("Сохранить") : localized("Добавить сериал"), canSave: valid, dirty: dirty, save: save) {
            VStack(alignment: .leading, spacing: 22) {
                HStack(alignment: .top, spacing: 22) {
                    VStack(spacing: 10) { TVPoster(series: series, pixels: 400).frame(width: 110); Button(localized("Выбрать постер…")) { Task { do { if let path = try await tv.importPoster() { series.poster = path; series.overrides.insert("poster") } } catch { self.error = error.localizedDescription } } }.font(.caption) }
                    VStack(alignment: .leading, spacing: 16) {
                        FieldLabel(title: localized("Название *")) { TextField(localized("Название сериала"), text: $series.title) }
                        FieldLabel(title: localized("Оригинальное название")) { TextField(localized("Необязательно"), text: $series.originalTitle) }
                        HStack { FieldLabel(title: localized("Год начала")) { TextField(localized("Неизвестен"), text: $year) }; FieldLabel(title: localized("Минут в серии, примерно")) { TextField(localized("Неизвестно"), text: $runtime) } }
                    }
                }
                VStack(alignment: .leading, spacing: 18) {
                    Text(localized("Мои сериалы")).font(.title3.weight(.semibold))
                    HStack(alignment: .top) { RatingField(value: $score, title: localized("Моя общая оценка")); Spacer(); VStack(alignment: .trailing, spacing: 12) { Toggle(localized("В избранное"), isOn: $series.favorite); TMDBRatingBadge(rating: series.tmdbRating, compact: true) } }
                    Picker(localized("Мой статус"), selection: $series.status) { ForEach(TVStatus.allCases, id: \.self) { Text($0.title).tag($0) } }
                    Toggle(localized("Хочу посмотреть"), isOn: $queued)
                    if queued { PrioritySelector(priority: $priority) }
                }.panel()
                if series.seasons.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(localized("Состав сезонов — необязательно")).font(.headline)
                        Text(localized("Если пока не знаете количество серий, оставьте поле пустым. Сезоны можно добавить позже.")).font(.caption).secondaryText()
                        HStack { FieldLabel(title: localized("Сезонов")) { TextField("1", text: $seasonCount) }; FieldLabel(title: localized("Серий в каждом сезоне")) { TextField(localized("Пока не знаю"), text: $episodeCount) } }
                    }.panel()
                } else { Label(localized("Сезонов: \(series.seasons.filter { $0.number > 0 }.count) · основных серий: \(series.regularEpisodes.count)"), systemImage: "rectangle.stack").font(.callout).secondaryText() }
                if !existing { Toggle(localized("Уже посмотрел все доступные серии · дата неизвестна"), isOn: $watchedAll).font(.callout); Text(localized("Будущие серии пропускаются. Спецвыпуски отмечаются отдельно.")).font(.caption).secondaryText() }
                DisclosureGroup(localized("Дополнительные сведения")) {
                    VStack(alignment: .leading, spacing: 15) {
                        FieldLabel(title: localized("Жанры через запятую")) { TextField(localized("Драма, комедия…"), text: $genres) }
                        FieldLabel(title: localized("О сериале")) { TextEditor(text: $series.overview).frame(height: 100).padding(5) }
                        Picker(localized("Выпуск сериала"), selection: $series.productionStatus) { Text(localized("Не указан")).tag(""); Text(localized("Продолжается")).tag("Returning Series"); Text(localized("Завершён")).tag("Ended"); Text(localized("Закрыт")).tag("Canceled"); if !["", "Returning Series", "Ended", "Canceled"].contains(series.productionStatus) { Text(series.productionTitle).tag(series.productionStatus) } }
                        Text(localized("Мой статус описывает ваши планы. Отметки отдельных серий ведутся в карточке сериала.")).font(.caption).secondaryText()
                    }.padding(.top, 15)
                }
                if let error { Text(error).font(.caption).foregroundStyle(Palette.error) }
            }.textFieldStyle(.roundedBorder)
        }.onAppear { if let entry = tv.archive.queue.first(where: { $0.seriesID == series.id }) { queued = true; initialQueue = true; priority = entry.priority; initialPriority = entry.priority } }
    }
    private func save() {
        do {
            var final = series; final.title = final.title.trimmingCharacters(in: .whitespacesAndNewlines); final.rating = try Rating.parse(score); final.typicalRuntime = Int(runtime)
            if year != (original.firstAirDate.map { String($0.year) } ?? "") { final.firstAirDate = Int(year).flatMap { try? Day(String(format: "%04d-01-01", $0)) }; final.overrides.insert("dates") }
            let names = genres.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }; var seen = Set<String>()
            final.genres = names.filter { seen.insert($0.folded).inserted }.map { name in original.genres.first(where: { $0.name.folded == name.folded }) ?? Facet.local(name, kind: "genre") }
            if final.tmdbID != nil {
                if final.productionStatus != original.productionStatus { final.overrides.insert("production") }
                for (key, changed) in [("title", final.title != original.title), ("originalTitle", final.originalTitle != original.originalTitle), ("overview", final.overview != original.overview), ("runtime", final.typicalRuntime != original.typicalRuntime), ("genres", final.genres != original.genres)] where changed { final.overrides.insert(key) }
            }
            if final.seasons.isEmpty, let count = Int(episodeCount), let seasons = Int(seasonCount) { final.seasons = (1...seasons).map { number in var s = TVSeason(number: number, count: count); s.detailsLoaded = true; return s } }
            if let id = final.tmdbID, let current = tv.archive.series.first(where: { $0.tmdbID == id && $0.id != final.id }) { dismiss(); tv.show(current.id); tv.announce(localized("Этот сериал уже есть в библиотеке")); return }
            final.updatedAt = Date(); let draft = final, includeQueue = queued, chosenPriority = priority, completed = watchedAll, wasExisting = existing
            Task {
                if await tv.commit(localized("Сериал сохранён"), { a in
                    if wasExisting, let current = a.series.first(where: { $0.id == draft.id }), current != original { throw CineError.invalid(localized("Сериал изменился, пока форма была открыта. Откройте редактор заново.")) }
                    _ = try a.upsert(draft)
                    if completed {
                        for number in draft.seasons.filter({ $0.number > 0 }).map(\.number) { try a.markSeason(draft.id, number: number, day: nil) }
                        let seen = Set(a.watches.filter { $0.seriesID == draft.id }.map(\.episode))
                        if !draft.regularEpisodes.isEmpty && draft.regularEpisodes.allSatisfy({ seen.contains($0.key) }), let i = a.series.firstIndex(where: { $0.id == draft.id }) { a.series[i].status = .completed }
                    }
                    try a.setQueue(draft.id, included: includeQueue, priority: chosenPriority)
                }) { dismiss(); tv.show(draft.id) }
            }
        } catch { self.error = error.localizedDescription }
    }
}

struct TVWatchEditor: View {
    @EnvironmentObject var tv: TVStore
    @Environment(\.dismiss) private var dismiss
    var seriesID: UUID
    var key: TVEpisodeKey
    var repeatWatch = false
    var existing: TVWatch?
    @State private var date: Date
    @State private var unknown: Bool
    @State private var note: String
    init(seriesID: UUID, key: TVEpisodeKey, repeatWatch: Bool = false, existing: TVWatch? = nil) {
        self.seriesID = seriesID; self.key = key; self.repeatWatch = repeatWatch; self.existing = existing
        _date = State(initialValue: existing?.day?.date ?? Date()); _unknown = State(initialValue: existing != nil && existing?.day == nil); _note = State(initialValue: existing?.note ?? "")
    }
    var body: some View {
        FormShell(title: existing != nil ? localized("Изменить просмотр серии") : repeatWatch ? localized("Пересмотр серии") : localized("Записать просмотр"), subtitle: "\(tv.data.byID[seriesID]?.title ?? localized("Сериал")) · \(key.label)", canSave: !tv.saving, dirty: true, save: save) {
            VStack(alignment: .leading, spacing: 20) {
                Text(tv.data.episodeBySeries[seriesID]?[key]?.title ?? key.label).font(.title2)
                Toggle(localized("Не помню дату"), isOn: $unknown)
                if !unknown { DatePicker(localized("Календарный день"), selection: $date, in: ...Date(), displayedComponents: .date).environment(\.locale, InterfaceLanguage.current.locale) }
                FieldLabel(title: localized("Заметка к просмотру — необязательно")) { TextEditor(text: $note).frame(height: 130).padding(5) }
                Text(localized("Общая оценка сериала остаётся одной. Просмотр влияет на прогресс сезона и дневник сериалов.")).font(.callout).secondaryText()
            }
        }
    }
    private func save() {
        let day = unknown ? nil : Day(date: date), text = note
        Task { if await tv.commit(localized("Просмотр серии сохранён"), { a in
            if let existing {
                guard let i = a.watches.firstIndex(where: { $0.id == existing.id }), a.watches[i] == existing else { throw CineError.invalid(localized("Запись просмотра изменилась. Откройте её заново.")) }
                a.watches[i].day = day; a.watches[i].note = text
            } else {
                let count = a.watches.count; try a.markEpisode(seriesID, key: key, day: day, repeatWatch: repeatWatch)
                guard a.watches.count == count + 1 else { throw CineError.invalid(localized("Серия уже отмечена. Для ещё одного просмотра выберите «Записать повтор».")) }; a.watches[count].note = text
            }
        }) { dismiss() } }
    }
}

struct TVSeasonEditor: View {
    @EnvironmentObject var tv: TVStore
    @Environment(\.dismiss) private var dismiss
    var seriesID: UUID
    var existingNumber: Int?
    @State private var number = "1"
    @State private var count = ""
    @State private var name = ""
    init(seriesID: UUID, number: Int? = nil) { self.seriesID = seriesID; existingNumber = number }
    var body: some View {
        FormShell(title: existingNumber == nil ? localized("Добавить сезон") : localized("Изменить сезон"), subtitle: tv.data.byID[seriesID]?.title ?? localized("Сериал"), canSave: !tv.saving && Int(number).map { (0...10000).contains($0) } == true && Int(count).map { (1...1000).contains($0) } == true, save: save) {
            VStack(alignment: .leading, spacing: 22) {
                FieldLabel(title: localized("Номер сезона · 0 для спецвыпусков")) { TextField("1", text: $number).disabled(existingNumber != nil) }
                FieldLabel(title: localized("Название — необязательно")) { TextField(localized("Сезон \(number)"), text: $name) }
                FieldLabel(title: localized("Количество серий")) { TextField(localized("Например, 8"), text: $count) }
                Text(localized("Существующие названия, даты и просмотры сохранятся. Уменьшить сезон ниже уже просмотренной серии нельзя.")).font(.callout).secondaryText()
            }.textFieldStyle(.roundedBorder)
        }.onAppear {
            if let season = tv.data.byID[seriesID]?.seasons.first(where: { $0.number == existingNumber }) { number = String(season.number); count = String(season.episodes.count); name = season.name }
            else { number = String((tv.data.byID[seriesID]?.seasons.map(\.number).max() ?? 0) + 1) }
        }
    }
    private func save() {
        guard let n = Int(number), let total = Int(count) else { return }; let title = name
        Task { if await tv.commit(localized("Сезон сохранён"), { a in
            guard let i = a.series.firstIndex(where: { $0.id == seriesID }) else { throw CineError.invalid(localized("Сериал не найден")) }
            if existingNumber == nil && a.series[i].seasons.contains(where: { $0.number == n }) { throw CineError.invalid(localized("Сезон с таким номером уже есть")) }
            guard !a.watches.contains(where: { $0.seriesID == seriesID && $0.episode.season == n && $0.episode.number > total }) else { throw CineError.invalid(localized("Сначала проверьте просмотры: уменьшение удалит уже просмотренные серии")) }
            let old = a.series[i].seasons.first { $0.number == n }; var updated = TVSeason(number: n, count: total, name: title)
            updated.detailsLoaded = old?.detailsLoaded ?? true; updated.airDate = old?.airDate; updated.overview = old?.overview ?? ""
            let byKey = Dictionary(uniqueKeysWithValues: (old?.episodes ?? []).map { ($0.key, $0) }); updated.episodes = updated.episodes.map { byKey[$0.key] ?? $0 }
            if let j = a.series[i].seasons.firstIndex(where: { $0.number == n }) { a.series[i].seasons[j] = updated } else { a.series[i].seasons.append(updated) }; a.series[i].updatedAt = Date()
        }) { dismiss() } }
    }
}

struct TVCollectionEditor: View {
    @EnvironmentObject var tv: TVStore
    @Environment(\.dismiss) private var dismiss
    private let original: TVCollection
    @State private var collection: TVCollection
    @State private var query = ""
    init(collection: TVCollection) { original = collection; _collection = State(initialValue: collection) }
    var body: some View {
        FormShell(title: localized("Подборка сериалов"), subtitle: localized("Состав и порядок относятся только к сериалам."), canSave: !tv.saving && !collection.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, dirty: collection != original, save: save) {
            VStack(alignment: .leading, spacing: 20) {
                FieldLabel(title: localized("Название *")) { TextField(localized("Например, минисериалы на выходные"), text: $collection.title) }
                FieldLabel(title: localized("Описание")) { TextEditor(text: $collection.detail).frame(height: 90).padding(5) }
                TextField(localized("Найти сериал"), text: $query)
                ScrollView { LazyVStack(alignment: .leading, spacing: 13) { ForEach(tv.archive.series.filter { TVSearch.matches($0, query) }.sorted { $0.title < $1.title }) { show in Toggle(show.title, isOn: Binding(get: { collection.seriesIDs.contains(show.id) }, set: { selected in if selected { collection.seriesIDs.append(show.id) } else { collection.seriesIDs.removeAll { $0 == show.id } } })) } } }.frame(height: 240)
                Text(localized("Выбрано сериалов: \(collection.seriesIDs.count)")).font(.caption).secondaryText()
            }.textFieldStyle(.roundedBorder)
        }
    }
    private func save() { var final = collection; final.title = final.title.trimmingCharacters(in: .whitespacesAndNewlines); final.updatedAt = Date(); let draft = final; Task { if await tv.commit(localized("Подборка сериалов сохранена"), { a in if let i = a.collections.firstIndex(where: { $0.id == draft.id }) { a.collections[i] = draft } else { a.collections.append(draft) } }) { dismiss() } } }
}
