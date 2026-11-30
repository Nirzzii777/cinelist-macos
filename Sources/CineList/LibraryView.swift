import SwiftUI
import CineCore

struct LibraryView: View {
    @EnvironmentObject var store: AppStore
    @State private var filtersOpen = false
    @State private var selection: Set<UUID>?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Picker(localized("Статус просмотра"), selection: $store.filter.watched) {
                    Text(localized("Все")).tag(Bool?.none)
                    Text(localized("Просмотрены")).tag(Bool?.some(true))
                    Text(localized("Не просмотрены")).tag(Bool?.some(false))
                }.labelsHidden().pickerStyle(.segmented).frame(width: 246)
                Spacer(minLength: 8)
                Button { filtersOpen.toggle() } label: { Label(localized("Фильтры"), systemImage: store.filter.isEmpty ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") }.popover(isPresented: $filtersOpen, arrowEdge: .bottom) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack { Text(localized("Фильтры библиотеки")).font(.headline); Spacer(); Button(localized("Готово")) { filtersOpen = false } }
                        ScrollView { FilterEditor(filter: $store.filter).padding(.trailing, 4) }
                        Button(localized("Сбросить все")) { store.filter = MovieFilter() }
                    }.padding(22).frame(width: 480, height: 580)
                }
                Toggle(isOn: $store.filter.favoriteOnly) { Image(systemName: store.filter.favoriteOnly ? "heart.fill" : "heart") }
                    .toggleStyle(.button).help(localized("Только избранные")).accessibilityLabel(localized("Только избранные"))
                Picker(localized("Сортировка"), selection: $store.sort) { ForEach(MovieSort.allCases, id: \.self) { Text($0.title).tag($0) } }.labelsHidden().frame(width: 158)
                Picker(localized("Вид библиотеки"), selection: Binding(get: { store.archive.settings.libraryTable }, set: { value in store.update("") { $0.settings.libraryTable = value } })) { Image(systemName: "square.grid.2x2").tag(false); Image(systemName: "list.bullet").tag(true) }.labelsHidden().pickerStyle(.segmented).frame(width: 70)
            }.controlSize(.small).padding(.horizontal, 24).padding(.vertical, 12)
            Divider()
            selectionBar
            if store.archive.movies.isEmpty {
                EmptyState(title: localized("Библиотека ждёт первый фильм"), detail: localized("Добавьте его вручную или найдите в TMDB."), action: localized("Добавить фильм")) { store.sheet = .movie(Movie()) }; Spacer()
            } else if store.visibleMovies.isEmpty {
                EmptyState(icon: "magnifyingglass", title: localized("Ничего не найдено"), detail: localized("Попробуйте другое название или ослабьте фильтры."), action: localized("Сбросить поиск и фильтры")) { store.search = ""; store.filter = MovieFilter() }; Spacer()
            } else if store.archive.settings.libraryTable {
                Table(store.visibleMovies) {
                    TableColumn(localized("Фильм")) { movie in tableTitle(movie) }.width(min: 160, ideal: 190)
                    TableColumn(localized("Год")) { Text($0.year.map(String.init) ?? "—").secondaryText() }.width(45)
                    TableColumn(localized("Длительность")) { Text($0.runtime.map { localized("\($0) мин") } ?? "—").secondaryText() }.width(90)
                    TableColumn(localized("Моя оценка")) { Text(Rating.text($0.rating)).foregroundStyle(Palette.accent) }.width(80)
                    TableColumn("TMDB") { TMDBRatingBadge(rating: $0.tmdbRating, compact: true) }.width(70)
                    TableColumn(localized("Статус")) { Text(store.data.watched.contains($0.id) ? localized("Просмотрено") : localized("Не просмотрено")).font(.caption).secondaryText() }.width(95)
                }.padding(.horizontal, 18)
            } else {
                ScrollView {
                    MovieGrid(movies: store.visibleMovies, selection: selection, activate: activate)
                        .scrollTargetLayout().padding(.horizontal, 24).padding(.bottom, 24)
                }.scrollPosition(id: $store.libraryAnchor)
            }
        }.onChange(of: store.data.queryRevision) {
            selection = selection?.filter { store.data.byID[$0] != nil }
        }
    }

    private var selectionBar: some View {
        HStack(spacing: 12) {
            if let selection {
                Text(localized("Выбрано фильмов: \(selection.count)")).monospacedDigit().secondaryText()
                Button(localized("Выбрать найденные")) {
                    self.selection?.formUnion(store.visibleMovies.map(\.id))
                }.disabled(store.visibleMovies.isEmpty)
                if !selection.isEmpty {
                    Button(localized("Снять выбор")) { self.selection = [] }.buttonStyle(.link)
                }
                Spacer(minLength: 8)
                Button(localized("Изменить выбранные")) { store.sheet = .movieBatch(selection) }
                    .buttonStyle(PrimaryButtonStyle()).disabled(selection.isEmpty)
                Button(localized("Готово")) { self.selection = nil }
            } else {
                Text(localized("Фильмов: \(store.visibleMovies.count)")).monospacedDigit().secondaryText()
                Spacer()
                if !store.filter.isEmpty {
                    Button(localized("Сбросить фильтры")) { store.filter = MovieFilter() }.buttonStyle(.link)
                }
                Button { selection = [] } label: {
                    Label(localized("Выбрать фильмы"), systemImage: "checkmark.square")
                }.disabled(store.archive.movies.isEmpty)
            }
        }.font(.caption).controlSize(.small).padding(.horizontal, 24).padding(.vertical, 10)
    }

    private func tableTitle(_ movie: Movie) -> some View {
        let isSelected = selection?.contains(movie.id)
        return Button { activate(movie.id) } label: {
            HStack {
                if let isSelected {
                    Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                        .foregroundStyle(isSelected ? Palette.accent : Palette.secondary)
                }
                if movie.favorite {
                    Image(systemName: "heart.fill").foregroundStyle(Palette.accent).font(.caption)
                }
                Text(movie.title).lineLimit(2)
                Spacer(minLength: 0)
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).help(movie.title)
            .accessibilityLabel(movie.title)
            .accessibilityAddTraits(isSelected == true ? [.isSelected] : [])
    }

    private func activate(_ id: UUID) {
        guard let selection else { store.show(id); return }
        if selection.contains(id) { self.selection?.remove(id) }
        else { self.selection?.insert(id) }
    }
}

struct FacetMenu: View {
    var title: String
    var values: [Facet]
    @Binding var selected: Set<String>
    private var options: [Facet] { Array(Dictionary(values.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }).values).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending } }
    var body: some View {
        FieldLabel(title: title) {
            Menu {
                if options.isEmpty { Text(localized("В библиотеке пока нет значений")) }
                ForEach(options) { value in Toggle(isOn: Binding(get: { selected.contains(value.id) }, set: { if $0 { selected.insert(value.id) } else { selected.remove(value.id) } })) { Text(value.name) } }
                if !selected.isEmpty { Divider(); Button(localized("Очистить")) { selected.removeAll() } }
            } label: { HStack { Text(selected.isEmpty ? localized("Любые") : options.filter { selected.contains($0.id) }.map(\.name).joined(separator: ", ")).lineLimit(2); Spacer(minLength: 4); Image(systemName: "chevron.down").font(.caption2) } }.menuStyle(.borderlessButton).padding(8).background(Palette.raised.opacity(0.65), in: RoundedRectangle(cornerRadius: 6))
        }
    }
}
struct BoundsFields: View {
    var title: String
    @Binding var min: Int?
    @Binding var max: Int?
    var body: some View {
        FieldLabel(title: title) { HStack { TextField(localized("От"), value: $min, format: .number.grouping(.never)); Text("—").secondaryText(); TextField(localized("До"), value: $max, format: .number.grouping(.never)) } }
    }
}
struct FilterEditor: View {
    @EnvironmentObject var store: AppStore
    @Binding var filter: MovieFilter
    var includeWatchStatus = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if includeWatchStatus { Picker(localized("Просмотры"), selection: Binding(get: { filter.watched == nil ? 0 : filter.watched! ? 1 : 2 }, set: { filter.watched = $0 == 0 ? nil : $0 == 1 })) { Text(localized("Все")).tag(0); Text(localized("Просмотрено")).tag(1); Text(localized("Не просмотрено")).tag(2) }.pickerStyle(.segmented) }
            HStack(alignment: .top) { FacetMenu(title: localized("Жанры"), values: Array(store.data.index.genres.values), selected: $filter.genres); FacetMenu(title: localized("Страны"), values: Array(store.data.index.countries.values), selected: $filter.countries) }
            FacetMenu(title: localized("Режиссёры"), values: Array(store.data.index.directors.values), selected: $filter.directors)
            FacetMenu(title: localized("Теги"), values: Array(store.data.index.tags.values), selected: $filter.tags)
            BoundsFields(title: localized("Год выхода"), min: $filter.minYear, max: $filter.maxYear)
            BoundsFields(title: localized("Длительность, минуты"), min: $filter.minRuntime, max: $filter.maxRuntime)
            HStack {
                Picker(localized("Моя оценка от"), selection: $filter.minRating) { Text(localized("Любая")).tag(Int?.none); ForEach(2...20, id: \.self) { Text(Rating.text($0)).tag(Optional($0)) } }
                Picker(localized("до"), selection: $filter.maxRating) { Text(localized("Любая")).tag(Int?.none); ForEach(2...20, id: \.self) { Text(Rating.text($0)).tag(Optional($0)) } }
            }
            Toggle(localized("Без моей оценки"), isOn: $filter.unratedOnly)
            Toggle(localized("Только избранные"), isOn: $filter.favoriteOnly)
            Picker(localized("Принадлежит коллекции"), selection: $filter.collectionID) { Text(localized("Любая")).tag(UUID?.none); ForEach(store.archive.collections) { Text($0.title).tag(Optional($0.id)) } }
            Text(localized("Неизвестные значения не проходят заданный диапазон. Оценка — текущая общая оценка фильма.")).font(.caption).secondaryText()
        }.textFieldStyle(.roundedBorder)
    }
}
