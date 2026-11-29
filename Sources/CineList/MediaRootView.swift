import SwiftUI
import CineCore

enum MediaMode: String, CaseIterable { case movies, series; var title: String { self == .movies ? localized("Фильмы") : localized("Сериалы") }; var icon: String { self == .movies ? "film" : "tv" } }
struct MediaModePicker: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var tv: TVStore
    var body: some View {
        Picker(localized("Библиотека"), selection: Binding(get: { store.mediaMode }, set: { store.selectMedia($0) })) {
            ForEach(MediaMode.allCases, id: \.self) { mode in Label(mode.title, systemImage: mode.icon).tag(mode) }
        }.labelsHidden().pickerStyle(.segmented).controlSize(.regular).disabled(store.saving || tv.saving || tv.loading)
            .help(localized("Фильмы и сериалы хранятся отдельно: свои оценки, история, очередь и статистика."))
    }
}
struct MediaRootView: View {
    @EnvironmentObject var store: AppStore
    @EnvironmentObject var tv: TVStore
    @Environment(\.locale) private var locale
    var body: some View {
        Group { if store.mediaMode == .movies { RootView() } else { TVRootView() } }
            .sheet(item: $store.guide) { route in
                Group {
                    if route == .connection { TMDBConnectionSheet() } else { WorkspaceGuide(route: route) }
                }.id(locale.identifier)
            }
            .task(id: "\(store.mediaMode.rawValue)|\(store.mode)|\(store.loading)") {
                if store.mediaMode == .series && !store.loading { await tv.open(root: store.rootDirectory, library: store.mode) }
            }
    }
}
