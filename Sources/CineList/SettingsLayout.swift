import SwiftUI
import CineCore

enum SettingsSection: String, CaseIterable, Identifiable {
    case general, tmdb, backup, about
    var id: Self { self }
    var title: String {
        switch self {
        case .general: localized("Общие")
        case .tmdb: "TMDB"
        case .backup: localized("Резерв")
        case .about: localized("О программе")
        }
    }
    var icon: String {
        switch self {
        case .general: "slider.horizontal.3"
        case .tmdb: "magnifyingglass"
        case .backup: "arrow.down.doc"
        case .about: "info.circle"
        }
    }
}

struct LanguagePreferencePicker: View {
    @AppStorage(InterfaceLanguage.preferenceKey) private var language = InterfaceLanguage.defaultLanguage

    var body: some View {
        Picker(localized("Язык интерфейса"), selection: $language) {
            ForEach(InterfaceLanguage.allCases) { option in
                Text(option.name).tag(option)
            }
        }.pickerStyle(.segmented)
    }
}

struct SettingsLayout<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    var title: String
    @Binding var section: SettingsSection
    @ViewBuilder var content: (SettingsSection) -> Content

    var body: some View {
        VStack(spacing: 0) {
            WorkspaceHeader(title: title) { Button(localized("Готово")) { dismiss() }.keyboardShortcut(.cancelAction) }
            Divider()
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(SettingsSection.allCases) { tab in
                        SidebarLink(title: tab.title, icon: tab.icon, selected: section == tab) { section = tab }
                    }
                    Spacer(minLength: 0)
                }.padding(9).frame(width: 164).background(Palette.sidebar)
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 22) { content(section) }
                        .padding(23).frame(maxWidth: .infinity, alignment: .leading)
                }.id(section)
            }
        }.frame(width: 700, height: 552).background(Palette.surface)
    }
}

struct SettingsGroup<Content: View>: View {
    var title: String
    @ViewBuilder var content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            Divider()
            content()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct AboutArchive: View {
    var body: some View {
        SettingsGroup(title: "CINELIST \(Resources.version)") {
            Text(localized("Личный киноархив для macOS 14 и новее.")).font(.callout)
            Text(localized("Библиотека хранится на этом Mac. Для поиска метаданных и постеров используется TMDB."))
                .font(.callout).secondaryText()
        }
        TMDBAttribution()
    }
}
