import SwiftUI
import CineCore

struct TVSettingsView: View {
    @EnvironmentObject private var store: AppStore
    @EnvironmentObject private var tv: TVStore
    @State private var section = SettingsSection.general
    @State private var backup: TVBackupEnvelope?
    @State private var confirmRestore = false

    var body: some View {
        SettingsLayout(title: localized("Настройки сериалов"), section: $section) { tab in
            switch tab {
            case .general: general
            case .tmdb: TMDBConnectionPanel()
            case .backup: backupSettings
            case .about: AboutArchive()
            }
        }
        .confirmationDialog(localized("Заменить библиотеку сериалов?"), isPresented: $confirmRestore, titleVisibility: .visible) {
            Button(localized("Восстановить сериалы"), role: .destructive) {
                if let backup { Task { if await tv.restore(backup) { self.backup = nil } } }
            }
            Button(localized("Отмена"), role: .cancel) { backup = nil }
        } message: {
            if let backup {
                Text(localized("В копии \(backup.archive.series.count) сериалов, \(backup.archive.watches.count) просмотров серий и \(backup.archive.collections.count) подборок."))
            }
        }
    }

    private var general: some View {
        Group {
            SettingsGroup(title: store.isDemo ? localized("Демоархив сериалов") : localized("Мой архив сериалов")) {
                Text(store.isDemo ? localized("Вымышленные сериалы и серии для знакомства с дневником и прогрессом.") : localized("Ваши сериалы, сезоны и прогресс на этом Mac."))
                    .font(.callout).secondaryText()
                HStack {
                    Button(store.isDemo ? localized("Открыть мой архив") : localized("Открыть демоархив")) {
                        Task { await store.switchLibrary(store.isDemo ? "Personal" : "Demo") }
                    }.disabled(tv.saving || tv.loading || store.loading || store.saving)
                    Button(localized("Показать папку данных")) { NSWorkspace.shared.activateFileViewerSelecting([tv.directory]) }
                        .disabled(tv.repository == nil)
                }
            }
            SettingsGroup(title: localized("Внешний вид")) {
                LanguagePreferencePicker()
                Picker(localized("Тема"), selection: setting(\.theme)) {
                    Text(localized("Системная")).tag("system")
                    Text(localized("Светлая")).tag("light")
                    Text(localized("Тёмная")).tag("dark")
                }.pickerStyle(.segmented)
                Toggle(localized("Поздравлять с достижениями"), isOn: setting(\.congratulations))
            }
        }
    }

    private var backupSettings: some View {
        SettingsGroup(title: localized("Резервная копия сериалов")) {
            Text(localized("Файл .cinelist-series содержит сериалы, сезоны, просмотры серий, очередь и постеры."))
                .font(.callout).secondaryText()
            Button(localized("Создать резервную копию…")) { tv.exportBackup() }.buttonStyle(PrimaryButtonStyle())
            Button(localized("Восстановить из копии…")) {
                Task { backup = await tv.chooseBackup(); confirmRestore = backup != nil }
            }.disabled(tv.saving)
            Text(localized("Восстановление применяется к открытой библиотеке сериалов. Текущая версия сохранится в папке Recovery."))
                .font(.caption).secondaryText()
        }
    }

    private func setting<Value>(_ key: WritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(get: { tv.archive.settings[keyPath: key] }, set: { value in
            tv.update("") { $0.settings[keyPath: key] = value }
        })
    }
}
