import SwiftUI
import CineCore

struct TVRootView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var tv: TVStore
    @Environment(\.locale) private var locale
    @FocusState private var searchFocused: Bool
    private var aligned: Bool { tv.repository?.directory == store.rootDirectory.appendingPathComponent(store.mode).appendingPathComponent("Series", isDirectory: true) }
    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                header.disabled(!aligned || tv.loading); Divider()
                Group {
                    if tv.loading || !aligned && tv.startupError == nil { VStack(spacing: 16) { ProgressView(); Text(localized("Открываем библиотеку сериалов…")).secondaryText() }.frame(maxWidth: .infinity, maxHeight: .infinity) }
                    else if let error = tv.startupError { EmptyState(icon: "externaldrive.badge.exclamationmark", title: localized("Не удалось открыть сериалы"), detail: error, action: localized("Повторить")) { Task { await tv.open(root: store.rootDirectory, library: store.mode) } } }
                    else if let id = tv.selected, let series = tv.data.byID[id] { TVDetailView(series: series) }
                    else {
                        switch tv.page {
                        case .home: TVHomeView()
                        case .library: TVLibraryView()
                        case .watchlist: TVWatchlistView()
                        case .diary: TVDiaryView()
                        case .collections: TVCollectionsView()
                        case .rankings: TVRankingsView()
                        case .statistics: TVStatisticsView()
                        case .achievements: TVAchievementsView()
                        }
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity).disabled(tv.saving)
            }.background(Palette.background)
        }.background(Palette.background)
            .overlay(alignment: .bottom) { if let toast = tv.toast { Label(toast, systemImage: "checkmark.circle.fill").font(.callout).padding(.horizontal, 18).padding(.vertical, 12).background(Palette.raised, in: Capsule()).padding(.bottom, 20).allowsHitTesting(false) } }
            .overlay(alignment: .topTrailing) { if let award = tv.celebration.first {
                HStack(spacing: 14) {
                    AchievementMedallion(icon: award.icon, color: Palette.badge(award.color), earned: true, size: 48)
                    VStack(alignment: .leading, spacing: 5) { Text(localized("НОВОЕ ДОСТИЖЕНИЕ В СЕРИАЛАХ")).font(.system(size: 8, weight: .bold)).tracking(0.7); Text(award.displayTitle).font(.headline); Button(localized("Посмотреть награду →")) { tv.page = .achievements; tv.selected = nil; tv.sheet = .award(award.id); tv.celebration = [] }.buttonStyle(.plain).font(.caption) }
                    Button { tv.celebration = [] } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
                }.padding(18).background(Palette.raised, in: RoundedRectangle(cornerRadius: 14)).overlay(RoundedRectangle(cornerRadius: 14).stroke(Palette.tmdb.opacity(0.6))).padding(20)
            } }
            .id(locale.identifier)
            .sheet(item: $tv.sheet) {
                TVSheetHost(route: $0).id(locale.identifier).environmentObject(tv).environmentObject(store)
                    .preferredColorScheme(tv.colorScheme).tint(Palette.accent)
            }
            .alert(localized("Не удалось выполнить действие"), isPresented: Binding(get: { tv.error != nil }, set: { if !$0 { tv.error = nil } })) { Button(localized("Понятно")) { tv.error = nil } } message: { Text(tv.error ?? "") }
            .onChange(of: tv.focusRequest) { _, _ in searchFocused = true }
    }
    private var sidebar: some View {
        WorkspaceSidebar(settings: { tv.sheet = .settings }) {
            SidebarGroup(title: localized("Архив")) {
                ForEach([TVPage.home, .library, .watchlist, .diary], content: sidebarLink)
            }
            SidebarGroup(title: localized("Организация")) {
                ForEach([TVPage.collections, .rankings, .statistics, .achievements], content: sidebarLink)
            }
        }
    }
    private func sidebarLink(_ page: TVPage) -> some View {
        SidebarLink(title: page.title, icon: page.icon,
                    selected: tv.page == page,
                    count: page == .library ? tv.archive.series.count : page == .watchlist ? tv.archive.queue.count : nil) {
            tv.selected = nil
            tv.page = page
        }
    }
    private var header: some View {
        WorkspaceHeader(title: tv.selected == nil ? tv.page.title : localized("Карточка сериала"),
                        back: tv.selected == nil ? nil : { tv.selected = nil }) {
            if [.library, .watchlist, .diary, .rankings].contains(tv.page), tv.selected == nil {
                ArchiveSearchField(query: $tv.search, prompt: localized("Поиск в разделе"), focused: $searchFocused)
            }
            AddMediaMenu(title: localized("Добавить сериал"), search: { tv.sheet = .search }, manual: { tv.sheet = .editor(TVSeries()) })
                .disabled(tv.saving || tv.loading)
        }
    }
}

struct TVSheetHost: View {
    @EnvironmentObject var tv: TVStore
    var route: TVSheet
    var body: some View {
        switch route {
        case .editor(let series): TVSeriesEditor(series: series)
        case .search: TVSearchView()
        case .settings: TVSettingsView()
        case .episode(let id, let key, let repeatWatch): TVWatchEditor(seriesID: id, key: key, repeatWatch: repeatWatch)
        case .editWatch(let watch): TVWatchEditor(seriesID: watch.seriesID, key: watch.episode, existing: watch)
        case .season(let id): TVSeasonEditor(seriesID: id)
        case .editSeason(let id, let number): TVSeasonEditor(seriesID: id, number: number)
        case .collection(let collection): TVCollectionEditor(collection: collection)
        case .award(let id): if let award = TVAward.catalog.first(where: { $0.id == id }) { TVAwardDetail(award: award) }
        case .tonight: TVTonightView()
        }
    }
}
