import SwiftUI
import CineCore

enum GuideRoute: String, Identifiable {
    case welcome, reference, connection
    var id: String { rawValue }
}

struct WorkspaceGuide: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let route: GuideRoute
    @State private var choosingLibrary = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 18) {
                Image(systemName: "film").font(.system(size: 27)).foregroundStyle(Palette.accent)
                    .frame(width: 52, height: 52).background(Palette.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                VStack(alignment: .leading, spacing: 7) {
                    Text(route == .welcome ? localized("Начало работы с CINELIST") : localized("Как пользоваться CINELIST"))
                        .font(.system(size: 23, weight: .semibold)).accessibilityAddTraits(.isHeader)
                    Text(localized("Личный архив фильмов и сериалов на этом Mac.")).font(.callout).secondaryText()
                }
                Spacer(minLength: 0)
                LanguagePreferencePicker().labelsHidden().frame(width: 148).controlSize(.small)
            }.padding(24)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    guideRow("film.stack", localized("Выберите библиотеку"), localized("Демоархив уже заполнен примерами. Мой архив создаётся пустым. Переключатель находится внизу боковой панели."))
                    Divider()
                    guideRow("plus.rectangle", localized("Добавьте фильм или сериал"), localized("Нажмите «Добавить» в верхней панели. Можно заполнить карточку вручную или найти её в TMDB."))
                    Divider()
                    guideRow("calendar", localized("Запишите просмотр"), localized("В карточке фильма нажмите «Записать просмотр». У сериала можно отмечать отдельные серии. Даты и оценки видны в дневнике."))
                    Divider()
                    guideRow("book.closed", localized("Сохраните впечатления"), localized("Заметки к просмотру остаются в дневнике. Пересказ с концовкой можно добавить в «Сюжеты» после просмотра фильма."))
                    Divider()
                    guideRow("arrow.down.doc", localized("Сделайте резервную копию"), localized("Откройте «Настройки → Резерв». У фильмов и сериалов отдельные файлы копий."))
                }.padding(22)
            }
            Divider()
            HStack(spacing: 10) {
                Button(localized("Настроить TMDB")) { openConnection() }
                Spacer()
                if route == .welcome {
                    Button(localized("Посмотреть демо")) { dismiss() }.keyboardShortcut(.cancelAction)
                    Button(localized("Начать свой архив")) { choosePersonal() }.buttonStyle(PrimaryButtonStyle())
                } else {
                    Button(localized("Готово")) { dismiss() }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
                }
            }.disabled(choosingLibrary).padding(17)
        }
        .frame(width: 626, height: 562).background(Palette.surface)
    }

    private func guideRow(_ icon: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon).font(.system(size: 16)).frame(width: 24).foregroundStyle(Palette.accent).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(.headline)
                Text(detail).font(.callout).secondaryText().fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    private func openConnection() {
        store.guide = .connection
    }

    private func choosePersonal() {
        choosingLibrary = true
        Task {
            await store.switchLibrary("Personal")
            choosingLibrary = false
            if !store.isDemo { dismiss() }
        }
    }
}

struct TMDBConnectionSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WorkspaceHeader(title: localized("Подключить TMDB")) {
                Button(localized("Готово")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            Divider()
            ScrollView { TMDBConnectionPanel().padding(24) }
        }.frame(width: 628, height: 445).background(Palette.surface)
    }
}

struct TMDBConnectionPanel: View {
    @EnvironmentObject private var store: AppStore
    var onConnect: ((String) -> Void)? = nil
    @State private var draft = ""
    @State private var saved = false
    @State private var checking = false
    @State private var feedback: String?
    @State private var failed = false
    @State private var work: Task<Void, Never>?

    private var candidate: String { draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(localized("Поиск и метаданные")).font(.headline)
                Spacer()
                Label(saved ? localized("Токен сохранён") : localized("Токен не настроен"), systemImage: saved ? "checkmark.circle" : "key")
                    .font(.caption).foregroundStyle(saved ? Palette.success : Palette.secondary)
            }
            Text(localized("TMDB находит фильмы и сериалы, подставляет постеры и описания. Ручное добавление и дневник доступны сразу."))
                .font(.callout).secondaryText().fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 9) {
                Text(localized("Войдите в аккаунт TMDB и откройте настройки API. Если токена ещё нет, заполните форму для доступа разработчика."))
                Link(destination: URL(string: "https://www.themoviedb.org/settings/api")!) {
                    Label(localized("Открыть настройки API на TMDB"), systemImage: "arrow.up.right")
                }
                Text(localized("Скопируйте значение из поля API Read Access Token и вставьте его ниже. CINELIST проверит подключение и сохранит токен в Связке ключей Mac."))
            }.font(.callout).fixedSize(horizontal: false, vertical: true)

            FieldLabel(title: saved ? localized("Новый API Read Access Token") : "API Read Access Token") {
                SecureField(localized("Вставьте токен"), text: $draft).textFieldStyle(.roundedBorder).disabled(checking)
                    .onSubmit { connect() }
            }
            HStack {
                Button(checking ? localized("Проверяем…") : localized("Проверить и сохранить"), action: connect)
                    .buttonStyle(PrimaryButtonStyle()).disabled(candidate.isEmpty || checking)
                if checking { ProgressView().controlSize(.small).accessibilityLabel(localized("Проверка TMDB")) }
                Spacer()
                if saved { Button(localized("Удалить токен"), role: .destructive, action: disconnect).disabled(checking) }
            }
            if let feedback {
                Label(feedback, systemImage: failed ? "exclamationmark.circle" : "checkmark.circle")
                    .font(.callout).foregroundStyle(failed ? Palette.error : Palette.success)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { saved = !(store.tmdbToken ?? "").isEmpty }
        .onDisappear { work?.cancel() }
    }

    private func connect() {
        guard !candidate.isEmpty, !checking else { return }
        let token = candidate
        checking = true
        feedback = nil
        work = Task {
            defer { checking = false }
            do {
                try await store.tmdb.check(token: token)
                try Task.checkCancellation()
                try store.saveTMDBToken(token)
                await store.tmdb.clearCache()
                draft = ""
                saved = true
                failed = false
                feedback = localized("Подключение работает. Токен сохранён.")
                onConnect?(token)
            } catch is CancellationError {
                return
            } catch {
                failed = true
                feedback = error.localizedDescription
            }
        }
    }

    private func disconnect() {
        do {
            try store.saveTMDBToken("")
            draft = ""
            saved = false
            failed = false
            feedback = localized("Токен удалён.")
            Task { await store.tmdb.clearCache() }
        } catch {
            failed = true
            feedback = error.localizedDescription
        }
    }
}

struct TMDBAttribution: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let url = Resources.bundle.url(forResource: "tmdb-logo", withExtension: "svg"), let logo = NSImage(contentsOf: url) {
                Image(nsImage: logo).resizable().scaledToFit().frame(width: 107).accessibilityLabel("TMDB")
            }
            Text("This product uses the TMDB API but is not endorsed or certified by TMDB.").font(.caption).secondaryText()
            Link("The Movie Database", destination: URL(string: "https://www.themoviedb.org")!).font(.caption)
        }
    }
}
