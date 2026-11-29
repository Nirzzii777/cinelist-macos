import SwiftUI
import CineCore

@main
struct CineListApp: App {
    @StateObject private var store = AppStore()
    @StateObject private var tv = TVStore()
    @AppStorage(InterfaceLanguage.preferenceKey) private var language = InterfaceLanguage.defaultLanguage
    @NSApplicationDelegateAdaptor(CineAppDelegate.self) private var delegate
    var body: some Scene {
        WindowGroup("CINELIST", id: "main") {
            MediaRootView().environmentObject(store).environmentObject(tv)
                .environment(\.locale, language.locale)
                .preferredColorScheme(store.mediaMode == .series ? tv.colorScheme : store.colorScheme).tint(Palette.accent)
                .frame(minWidth: 960, minHeight: 640)
                .task { if store.loading && store.repository == nil { await store.start(); store.runDiagnosticsIfRequested(tv: tv) } }
        }.defaultSize(width: 1280, height: 820).windowToolbarStyle(.unifiedCompact)
            .commands {
                CommandGroup(replacing: .newItem) { Button(store.mediaMode == .series ? localized("Добавить сериал") : localized("Добавить фильм")) { if store.mediaMode == .series { tv.sheet = .editor(TVSeries()) } else { store.sheet = .movie(Movie()) } }.keyboardShortcut("n") }
                CommandGroup(after: .textEditing) { Button(localized("Поиск в разделе")) { if store.mediaMode == .series { tv.selected = nil; tv.page = .library; tv.focusRequest += 1; return }; store.selectedMovie = nil; if ![.watchlist, .diary, .recaps].contains(store.page) { store.page = .library }; store.focusRequest += 1 }.keyboardShortcut("f") }
                CommandGroup(replacing: .help) {
                    Button(localized("Как пользоваться CINELIST")) { store.guide = .reference }
                    Button(localized("Подключить TMDB")) { store.guide = .connection }
                }
            }
        Settings {
            Group { if store.mediaMode == .series { TVSettingsView() } else { SettingsView() } }
                .environmentObject(store).environmentObject(tv)
                .environment(\.locale, language.locale).id(language)
                .preferredColorScheme(store.mediaMode == .series ? tv.colorScheme : store.colorScheme).tint(Palette.accent)
        }
    }
}

final class CineAppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) { NSApp.setActivationPolicy(.regular); if !CommandLine.arguments.contains("--background-test") { NSApp.activate(ignoringOtherApps: true) } }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
