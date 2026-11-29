import SwiftUI
import CineCore

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @State private var section = SettingsSection.general
    @State private var backup: BackupEnvelope?
    @State private var confirmRestore = false
    @State private var confirmClear = false
    @State private var clearWord = ""

    var body: some View {
        SettingsLayout(title: localized("Настройки фильмов"), section: $section) { tab in
            switch tab {
            case .general: general
            case .tmdb: TMDBConnectionPanel()
            case .backup: backupSettings
            case .about: AboutArchive()
            }
        }
        .confirmationDialog(localized("Заменить библиотеку фильмов?"), isPresented: $confirmRestore, titleVisibility: .visible) {
            Button(localized("Восстановить и заменить"), role: .destructive) {
                if let backup { Task { if await store.restore(backup) { self.backup = nil } } }
            }
            Button(localized("Отмена"), role: .cancel) { backup = nil }
        } message: {
            if let backup {
                Text(localized("В копии \(backup.archive.movies.count) фильмов, \(backup.archive.events.count) просмотров и \(backup.archive.collections.count) подборок. Текущая библиотека сначала сохранится в папке Recovery."))
            }
        }
        .alert(localized("Удалить всю открытую библиотеку?"), isPresented: $confirmClear) {
            TextField(localized("Введите УДАЛИТЬ"), text: $clearWord)
            Button(localized("Сначала создать копию")) { store.exportBackup() }
            Button(localized("Удалить библиотеку"), role: .destructive, action: clearLibrary).disabled(clearWord != localized("УДАЛИТЬ"))
            Button(localized("Отмена"), role: .cancel) {}
        } message: {
            Text(localized("Будут удалены фильмы, просмотры, подборки и собственные достижения в открытой библиотеке. Введите УДАЛИТЬ для подтверждения."))
        }
    }

    private var general: some View {
        Group {
            SettingsGroup(title: store.isDemo ? localized("Демоархив") : localized("Мой архив")) {
                Text(store.isDemo ? localized("Примеры фильмов, оценок и просмотров для знакомства с приложением.") : localized("Ваши фильмы, оценки и просмотры на этом Mac."))
                    .font(.callout).secondaryText()
                HStack {
                    Button(store.isDemo ? localized("Открыть мой архив") : localized("Открыть демоархив")) {
                        Task { await store.switchLibrary(store.isDemo ? "Personal" : "Demo") }
                    }.disabled(store.saving || store.loading)
                    Button(localized("Показать папку данных")) { NSWorkspace.shared.activateFileViewerSelecting([store.directory]) }
                        .disabled(store.repository == nil)
                }
            }
            SettingsGroup(title: localized("Внешний вид")) {
                LanguagePreferencePicker()
                Picker(localized("Тема"), selection: setting(\.theme)) {
                    Text(localized("Системная")).tag("system")
                    Text(localized("Светлая")).tag("light")
                    Text(localized("Тёмная")).tag("dark")
                }.pickerStyle(.segmented)
                Picker(localized("Вид библиотеки"), selection: setting(\.libraryTable)) {
                    Text(localized("Постеры")).tag(false)
                    Text(localized("Таблица")).tag(true)
                }
                Picker(localized("Размер постеров"), selection: setting(\.cardSize)) {
                    Text(localized("Компактный")).tag(140)
                    Text(localized("Обычный")).tag(170)
                    Text(localized("Крупный")).tag(210)
                }
                Toggle(localized("Поздравлять с достижениями"), isOn: setting(\.congratulations))
            }
        }
    }

    private var backupSettings: some View {
        Group {
            SettingsGroup(title: localized("Резервная копия фильмов")) {
                Text(localized("Файл .cinelist содержит фильмы, просмотры, сюжеты, подборки и добавленные изображения."))
                    .font(.callout).secondaryText()
                Button(localized("Создать резервную копию…")) { store.exportBackup() }.buttonStyle(PrimaryButtonStyle())
                Button(localized("Восстановить из копии…")) {
                    Task { backup = await store.chooseBackup(); confirmRestore = backup != nil }
                }.disabled(store.saving)
                Text(localized("Восстановление заменяет открытую библиотеку после подтверждения."))
                    .font(.caption).secondaryText()
            }
            SettingsGroup(title: localized("Хранилище")) {
                Button(localized("Очистить кэш постеров")) {
                    let directory = store.directory
                    Task {
                        await PosterCache.shared.clear(directory: directory)
                        await store.tmdb.clearCache()
                        store.announce(localized("Кэш очищен"))
                    }
                }
                Button(localized("Удалить открытую библиотеку…"), role: .destructive) { clearWord = ""; confirmClear = true }
                    .foregroundStyle(Palette.error)
            }
        }
    }

    private func setting<Value>(_ key: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(get: { store.archive.settings[keyPath: key] }, set: { value in
            store.update("") { $0.settings[keyPath: key] = value }
        })
    }

    private func clearLibrary() {
        store.update(localized("Библиотека очищена")) { archive in
            let previous = archive
            archive = SeedData.personal()
            archive.settings = previous.settings
            archive.revision = previous.revision
        }
        store.selectedMovie = nil
    }
}
