import SwiftUI
import CineCore

struct RootView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.locale) private var locale
    @FocusState private var searchFocused: Bool
    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                header
                Divider()
                Group {
                    if store.loading { VStack(spacing: 15) { ProgressView(); Text(localized("Открываем киноархив…")).secondaryText() }.frame(maxWidth: .infinity, maxHeight: .infinity) }
                    else if let failure = store.startupError { EmptyState(icon: "externaldrive.badge.exclamationmark", title: localized("Библиотека сохранена, но не открылась"), detail: failure, action: localized("Повторить открытие")) { Task { await store.start() } } }
                    else if let id = store.selectedMovie, let movie = store.data.byID[id] { MovieDetailView(movie: movie) }
                    else {
                        switch store.page {
                        case .home: HomeView()
                        case .library: LibraryView()
                        case .watchlist: WatchlistView()
                        case .diary: DiaryView()
                        case .recaps: PlotRecapsView()
                        case .collections: CollectionsView(rankingOnly: false)
                        case .rankings: RankingsView()
                        case .statistics: StatisticsView()
                        case .achievements: AchievementsView()
                        }
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).disabled(store.saving)
            }.background(Palette.background)
        }.background(Palette.background)
            .overlay(alignment: .bottom) {
                if let toast = store.toast {
                    Label(toast, systemImage: "checkmark.circle.fill").font(.callout).padding(.horizontal, 18).padding(.vertical, 12)
                        .background(Palette.raised, in: Capsule()).overlay(Capsule().stroke(Palette.border)).padding(.bottom, 20).shadow(radius: 8).allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topTrailing) { if !store.celebration.isEmpty { AwardCelebration().padding(20).transition(.move(edge: .top).combined(with: .opacity)) } }
            .animation(.easeOut(duration: 0.25), value: store.celebration.map(\.id))
            .id(locale.identifier)
            .sheet(item: $store.sheet) { route in
                SheetHost(route: route).id(locale.identifier).environmentObject(store)
                    .preferredColorScheme(store.colorScheme).tint(Palette.accent)
            }
            .alert(localized("Не удалось выполнить действие"), isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) { Button(localized("Понятно")) { store.error = nil } } message: { Text(store.error ?? "") }
            .onChange(of: store.search) { _, _ in store.refreshQuery() }
            .onChange(of: store.filter) { _, _ in store.refreshQuery() }
            .onChange(of: store.sort) { _, _ in store.refreshQuery() }
            .onChange(of: store.focusRequest) { _, _ in searchFocused = true }
    }
    private var sidebar: some View {
        WorkspaceSidebar(settings: { store.sheet = .settings }) {
            SidebarGroup(title: localized("Архив")) {
                ForEach([SectionPage.home, .library, .watchlist, .diary, .recaps], content: sidebarLink)
            }
            SidebarGroup(title: localized("Организация")) {
                ForEach([SectionPage.collections, .rankings, .statistics, .achievements], content: sidebarLink)
            }
        }
    }
    private func sidebarLink(_ page: SectionPage) -> some View {
        SidebarLink(title: page == .collections ? localized("Коллекции") : page.title, icon: page.icon,
                    selected: store.page == page,
                    count: page == .library ? store.archive.movies.count : page == .watchlist ? store.archive.watchlist.count : nil) {
            store.selectedMovie = nil
            store.page = page
            if page == .collections { store.selectedCollectionID = nil }
        }
    }
    private var header: some View {
        WorkspaceHeader(title: store.selectedMovie == nil ? store.page.title : localized("Карточка фильма"),
                        back: store.selectedMovie == nil ? nil : { store.selectedMovie = nil }) {
            if [.library, .watchlist, .diary, .recaps].contains(store.page), store.selectedMovie == nil {
                ArchiveSearchField(query: $store.search, prompt: localized("Поиск в разделе"), focused: $searchFocused)
            }
            AddMediaMenu(title: localized("Добавить фильм"), search: { store.sheet = .search }, manual: { store.sheet = .movie(Movie()) })
                .disabled(store.saving || store.loading)
        }
    }
}
struct SheetHost: View {
    @EnvironmentObject var store: AppStore
    var route: SheetRoute
    var body: some View {
        Group {
            switch route {
            case .movie(let m): MovieEditor(movie: m)
            case .movieBatch(let ids): MovieBatchEditor(movieIDs: ids)
            case .plannedMovie(let m, let priority): MovieEditor(movie: m, initialQueue: true, initialPriority: priority)
            case .franchisePreview(let source, let destination): FranchiseImportView(destination: destination, preview: source)
            case .search: TMDBSearchView()
            case .watch(let e, let editing): WatchEditor(event: e, editing: editing, movie: store.data.byID[e.movieID])
            case .collection(let c): CollectionEditor(collection: c)
            case .achievement(let a): AchievementEditor(achievement: a)
            case .tonight: TonightView()
            case .settings: SettingsView()
            case .pickWatch: PickWatchMovieView()
            case .addToCollection(let id): if let collection = store.data.index.collections[id] { AddCollectionMoviesView(collection: collection) }
            case .franchise(let destination, let query, let source): FranchiseImportView(destination: destination, query: query, sourceID: source)
            case .rating(let id): if let movie = store.data.byID[id] { GeneralRatingEditor(movie: movie) }
            case .recap(let id): if let movie = store.data.byID[id] { PlotRecapEditor(movie: movie, original: store.data.plotRecapByMovie[id]) }
            case .award(let id): if let award = store.archive.achievements.first(where: { $0.id == id }) { AchievementDetailView(achievement: award) }
            }
        }.alert(localized("Не удалось выполнить действие"), isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) { Button(localized("Понятно")) { store.error = nil } } message: { Text(store.error ?? "") }
    }
}
