import SwiftUI
import CineCore

struct AchievementsView: View {
    @EnvironmentObject var store: AppStore
    private var filter: String { store.achievementFilter }
    @State private var category = ""
    @State private var search = ""
    @State private var deleteID: UUID?
    private var enabled: [Achievement] { store.archive.achievements.filter(\.enabled) }
    private var completed: Int { enabled.filter { store.data.achievementByID[$0.id]?.completed == true }.count }
    private var categories: [String] { Set(store.archive.achievements.map(\.displayCategory)).sorted() }
    private var visible: [Achievement] {
        store.archive.achievements.filter { a in
            let result = store.data.achievementByID[a.id]
            guard category.isEmpty || a.displayCategory == category, search.isEmpty || a.displayTitle.folded.contains(search.folded) || a.displayDetail.folded.contains(search.folded) else { return false }
            switch filter { case "completed": return a.enabled && result?.completed == true; case "progress": return a.enabled && result?.completed != true; case "custom": return !a.builtIn; default: return true }
        }.sorted {
            let a = store.data.achievementByID[$0.id], b = store.data.achievementByID[$1.id]
            if a?.completed != b?.completed { return a?.completed != true }
            let af = a?.fraction(mode: $0.mode) ?? 0, bf = b?.fraction(mode: $1.mode) ?? 0
            if af != bf { return af > bf }
            if $0.difficulty?.rank != $1.difficulty?.rank { return ($0.difficulty?.rank ?? 0) < ($1.difficulty?.rank ?? 0) }
            return $0.title == $1.title ? $0.id.uuidString < $1.id.uuidString : $0.title < $1.title
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                ArchiveMetrics(items: [
                    (localized("Открыто"), String(completed)),
                    (localized("Доступно"), String(enabled.count)),
                    (localized("Свои достижения"), String(store.archive.achievements.filter { !$0.builtIn }.count))
                ])
                HStack(spacing: 12) {
                    Picker(localized("Категория"), selection: $category) {
                        Text(localized("Все категории")).tag("")
                        ForEach(categories, id: \.self) { Text($0).tag($0) }
                    }.labelsHidden().frame(maxWidth: 180)
                    TextField(localized("Найти достижение"), text: $search).textFieldStyle(.roundedBorder).frame(maxWidth: 210)
                    Spacer()
                    Button(localized("Новое достижение"), systemImage: "plus") { store.sheet = .achievement(Achievement()) }.buttonStyle(PrimaryButtonStyle())
                }.controlSize(.small)
                HStack {
                    Picker(localized("Статус"), selection: $store.achievementFilter) {
                        Text(localized("Все")).tag("all")
                        Text(localized("Открытые")).tag("completed")
                        Text(localized("В процессе")).tag("progress")
                        Text(localized("Мои")).tag("custom")
                    }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 340)
                    Spacer()
                    Text(localized("Наград: \(visible.count)")).font(.caption).secondaryText()
                }.controlSize(.small)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 18, alignment: .top)], alignment: .leading, spacing: 18) {
                    ForEach(visible) { achievement in
                        VStack(alignment: .leading, spacing: 14) {
                            Button { store.sheet = .award(achievement.id) } label: { AchievementCard(achievement: achievement, result: store.data.achievementByID[achievement.id], archive: store.archive) }.buttonStyle(.plain)
                            HStack {
                                if !achievement.builtIn { Text(localized("Личное достижение")).font(.caption2).secondaryText() }
                                Spacer()
                                Menu {
                                    if !achievement.builtIn { Button(localized("Изменить")) { store.sheet = .achievement(achievement) }; Button(achievement.enabled ? localized("Отключить") : localized("Включить")) { store.update { a in if let i = a.achievements.firstIndex(where: { $0.id == achievement.id }) { a.achievements[i].enabled.toggle() } } } }
                                    Button(localized("Создать на основе")) { var copy = achievement; copy.id = UUID(); copy.builtIn = false; copy.title = achievement.displayTitle + localized(" · мой маршрут"); copy.detail = achievement.displayDetail; copy.category = achievement.displayCategory; copy.ruleVersion = 1; copy.createdAt = Date(); store.sheet = .achievement(copy) }
                                    if !achievement.builtIn { Button(localized("Удалить…"), role: .destructive) { deleteID = achievement.id } }
                                } label: { Image(systemName: "ellipsis").frame(width: 20) }.menuStyle(.borderlessButton).fixedSize()
                            }
                        }.panel()
                    }
                }
                if visible.isEmpty { EmptyState(icon: "seal", title: localized("Достижения не найдены"), detail: localized("Измените категорию, статус или поисковый запрос.")) }
                Text(localized("Прогресс следует за архивом. Дата открытия — день, когда приложение зафиксировало результат. Если изменить историю, выполнение может измениться; повторное поздравление для той же награды не показывается.")).font(.caption).secondaryText().lineSpacing(4)
            }.padding(28)
        }.confirmationDialog(localized("Удалить своё достижение?"), isPresented: Binding(get: { deleteID != nil }, set: { if !$0 { deleteID = nil } }), titleVisibility: .visible) {
            Button(localized("Удалить"), role: .destructive) { if let id = deleteID { store.update(localized("Достижение удалено")) { a in a.achievements.removeAll { $0.id == id }; a.records.removeAll { $0.achievementID == id } } } }; Button(localized("Отмена"), role: .cancel) {}
        }
    }

}

struct AchievementCard: View {
    var achievement: Achievement
    var result: AchievementResult?
    var archive: Archive
    var body: some View {
        let earned = achievement.enabled && result?.completed == true
        let color = Palette.badge(achievement.color)
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .top) {
                AchievementMedallion(icon: achievement.icon, color: color, earned: earned)
                Spacer()
                VStack(alignment: .trailing, spacing: 8) { Text(achievement.difficulty?.title.uppercased() ?? localized("КЛАССИКА")).font(.system(size: 8, weight: .bold)).tracking(1.1).foregroundStyle(color); Image(systemName: !achievement.enabled ? "pause.circle" : earned ? "checkmark.circle.fill" : "circle.dotted").foregroundStyle(earned ? Palette.success : Palette.secondary) }
            }
            Text(achievement.displayCategory.uppercased()).font(.system(size: 8)).tracking(1).secondaryText()
            Text(achievement.displayTitle).font(.system(size: 17, weight: .semibold)).multilineTextAlignment(.leading).lineLimit(2).frame(height: 42, alignment: .topLeading)
            Text(achievement.displayDetail).font(.system(size: 12)).lineSpacing(3).secondaryText().multilineTextAlignment(.leading).lineLimit(3).frame(height: 51, alignment: .topLeading)
            if result?.needsSetup == true { Label(localized("Нужно настроить условие"), systemImage: "exclamationmark.circle").font(.caption).foregroundStyle(Palette.accent) }
            else {
                ProgressView(value: result?.fraction(mode: achievement.mode) ?? 0).tint(color)
                HStack { Text(!achievement.enabled ? localized("Пауза") : earned ? localized("Открыто") : localized("В процессе")).font(.caption).foregroundStyle(earned ? Palette.success : Palette.secondary); Spacer(); if let condition = result?.conditions.first { Text("\(min(condition.value, condition.target)) / \(condition.target)").font(.caption).monospacedDigit().secondaryText() } }
            }
            if achievement.conditions.count > 1 { Text(achievement.mode == .all ? localized("Нужны все \(achievement.conditions.count) условия") : localized("Достаточно одного условия")).font(.system(size: 9)).secondaryText() }
        }.frame(maxWidth: .infinity, alignment: .leading).opacity(achievement.enabled ? 1 : 0.55)
    }
}

struct AchievementDetailView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    var achievement: Achievement
    var body: some View {
        VStack(spacing: 0) {
            HStack { Text(localized("Ваш маршрут")).font(.title2.weight(.semibold)); Spacer(); Button { dismiss() } label: { Image(systemName: "xmark") }.buttonStyle(.plain).keyboardShortcut(.cancelAction) }.padding(24)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    AchievementCard(achievement: achievement, result: store.data.achievementByID[achievement.id], archive: store.archive)
                    ForEach(Array(achievement.conditions.enumerated()), id: \.element.id) { index, condition in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(localized("УСЛОВИЕ \(index + 1)")).font(.system(size: 9, weight: .semibold)).tracking(1).foregroundStyle(Palette.accent)
                            Text(RuleEngine.describe(condition, in: store.archive)).font(.callout).lineSpacing(4)
                            if let result = store.data.achievementByID[achievement.id]?.conditions.first(where: { $0.id == condition.id }) {
                                if let issue = result.needsSetup { Text(issue).font(.caption).foregroundStyle(Palette.accent) }
                                else { ProgressView(value: result.fraction).tint(Palette.badge(achievement.color)); Text(localized("Сейчас \(result.value) · цель \(result.target)")).font(.caption).secondaryText() }
                            }
                        }.panel()
                    }
                    if let record = store.archive.records.first(where: { $0.achievementID == achievement.id && $0.ruleVersion == achievement.ruleVersion }) { Label(localized("Впервые открыто: \(Day(date: record.firstObserved).display)"), systemImage: "calendar.badge.checkmark").font(.callout).secondaryText() }
                }.padding(24)
            }
            Divider(); HStack { Text(achievement.builtIn ? localized("Встроенный маршрут CINELIST") : localized("Создано вами")).font(.caption).secondaryText(); Spacer(); if !achievement.builtIn { Button(localized("Изменить")) { store.sheet = .achievement(achievement) } }; Button(localized("Готово")) { dismiss() }.buttonStyle(PrimaryButtonStyle()) }.padding(18)
        }.frame(width: 650, height: 690).background(Palette.background)
    }
}

struct AwardCelebration: View {
    @EnvironmentObject var store: AppStore
    var body: some View {
        if let award = store.celebration.first {
            HStack(spacing: 16) {
                AchievementMedallion(icon: award.icon, color: Palette.badge(award.color), earned: true, size: 56)
                VStack(alignment: .leading, spacing: 7) { Text(localized("НОВОЕ ДОСТИЖЕНИЕ")).font(.system(size: 8, weight: .bold)).tracking(1.3).foregroundStyle(Palette.accent); Text(award.displayTitle).font(.headline).lineLimit(2); Button(store.celebration.count > 1 ? localized("Ещё \(store.celebration.count - 1) · посмотреть →") : localized("Посмотреть награду →")) { store.achievementFilter = "completed"; store.page = .achievements; store.selectedMovie = nil; store.sheet = .award(award.id); store.celebration = [] }.buttonStyle(.plain).font(.caption).foregroundStyle(Palette.accent) }
                Button { store.celebration = [] } label: { Image(systemName: "xmark").font(.caption) }.buttonStyle(.plain).foregroundStyle(Palette.secondary)
            }.padding(18).frame(width: 360).background(Palette.surface, in: RoundedRectangle(cornerRadius: 15)).overlay(RoundedRectangle(cornerRadius: 15).stroke(Palette.accent.opacity(0.6), lineWidth: 0.7)).shadow(color: .black.opacity(0.15), radius: 20, y: 8)
        }
    }
}

struct AchievementEditor: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let original: Achievement
    @State private var achievement: Achievement
    @State private var iconSearch = ""
    @State private var preview: AchievementResult?
    @State private var computing = false
    private let icons = ["star.circle", "film", "film.stack", "play.rectangle", "seal", "globe.europe.africa", "moon.stars", "sun.max", "clock", "timer", "heart", "sparkles", "camera", "eye", "book", "music.note", "person.crop.rectangle", "mountain.2", "leaf", "flame", "bolt", "calendar", "flag", "trophy", "star.square", "square.stack"]
    init(achievement: Achievement) { original = achievement; _achievement = State(initialValue: achievement) }
    private var validationError: String? { do { try Validation.achievement(achievement); return nil } catch { return error.localizedDescription } }
    var body: some View {
        FormShell(title: localized("Конструктор достижений"), subtitle: localized("От одного условия до личного киномарафона. Без кода."), canSave: validationError == nil && !achievement.builtIn, dirty: achievement != original, save: save) {
            VStack(alignment: .leading, spacing: 22) {
                FieldLabel(title: localized("Название *")) { TextField(localized("Например, Месяц ужасов"), text: $achievement.title) }
                FieldLabel(title: localized("Короткое описание")) { TextField(localized("Что для вас значит это достижение"), text: $achievement.detail) }
                HStack { FieldLabel(title: localized("Категория")) { TextField(localized("Мои достижения"), text: $achievement.category) }; Picker(localized("Цвет"), selection: $achievement.color) { Text(localized("Янтарный")).tag("amber"); Text(localized("Мятный")).tag("teal"); Text(localized("Голубой")).tag("blue"); Text(localized("Сиреневый")).tag("purple"); Text(localized("Розовый")).tag("rose") } }
                DisclosureGroup(localized("Иконка · \(achievement.icon)")) {
                    TextField(localized("Поиск символа: film, star, globe…"), text: $iconSearch).padding(.vertical, 8)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 40))], spacing: 8) { ForEach(icons.filter { iconSearch.isEmpty || $0.contains(iconSearch.lowercased()) }, id: \.self) { icon in Button { achievement.icon = icon } label: { Image(systemName: icon).font(.title3).frame(width: 36, height: 36).background(achievement.icon == icon ? Palette.accent.opacity(0.2) : Palette.surface, in: RoundedRectangle(cornerRadius: 7)) }.buttonStyle(.plain).foregroundStyle(Palette.accent).help(icon) } }
                }
                Picker(localized("Уровень"), selection: $achievement.difficulty) { Text(localized("Без уровня")).tag(AchievementDifficulty?.none); ForEach(AchievementDifficulty.allCases, id: \.self) { Text($0.title).tag(Optional($0)) } }
                Toggle(localized("Достижение включено"), isOn: $achievement.enabled)
                Divider()
                Picker(localized("Соединение условий"), selection: $achievement.mode) { ForEach(RuleMode.allCases, id: \.self) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                ForEach($achievement.conditions) { $condition in
                    VStack(alignment: .leading, spacing: 17) {
                        HStack { Text(localized("Условие \((achievement.conditions.firstIndex { $0.id == condition.id } ?? 0) + 1)")).font(.headline); Spacer(); if achievement.conditions.count > 1 { Button { achievement.conditions.removeAll { $0.id == condition.id } } label: { Image(systemName: "trash") }.buttonStyle(.plain).help(localized("Удалить условие")) } }
                        ConditionEditor(condition: $condition)
                        Text(RuleEngine.describe(condition, in: store.archive)).font(.callout).secondaryText().lineSpacing(3)
                    }.panel()
                }
                Button { achievement.conditions.append(RuleCondition()) } label: { Label(localized("Добавить условие"), systemImage: "plus.circle") }.disabled(achievement.conditions.count >= 5)
                if let validationError { Text(validationError).font(.caption).foregroundStyle(Palette.error) }
                HStack { Text(localized("ПРЕДВАРИТЕЛЬНЫЙ ПРОСМОТР")).font(.system(size: 9, weight: .semibold)).tracking(1.4).secondaryText(); Spacer(); if computing { ProgressView().controlSize(.small) } }
                AchievementCard(achievement: achievement, result: preview, archive: store.archive).panel()
                if let c = preview?.conditions.first {
                    let titles = c.movieIDs.prefix(4).compactMap { store.data.byID[$0]?.title }
                    if !titles.isEmpty { Text(localized("Засчитаны, например: ") + titles.joined(separator: ", ")).font(.caption).secondaryText() }
                }
                Text(localized("Сохранение новой версии правила пересчитает прогресс. Уведомления привязаны к версии правила.")).font(.caption).secondaryText()
            }.textFieldStyle(.roundedBorder)
        }.task(id: AchievementPreviewRequest(conditions: achievement.conditions, mode: achievement.mode, createdAt: achievement.createdAt, revision: store.data.queryRevision)) {
            computing = true; let a = achievement, archive = store.archive
            let index = store.data.index
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            let work = Task.detached(priority: .utility) { RuleEngine.evaluate(a, in: archive, index: index) }
            let result = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard !Task.isCancelled else { return }; preview = result; computing = false
        }
    }
    private func save() {
        var final = achievement
        if store.archive.achievements.contains(where: { $0.id == final.id }), final.conditions != original.conditions || final.mode != original.mode { final.ruleVersion += 1 }
        final.updatedAt = Date(); let copy = final
        Task { if await store.commit(localized("Достижение сохранено"), { a in if let i = a.achievements.firstIndex(where: { $0.id == copy.id }) { a.achievements[i] = copy } else { a.achievements.append(copy) } }) { dismiss() } }
    }
}
private struct AchievementPreviewRequest: Hashable {
    var conditions: [RuleCondition]
    var mode: RuleMode
    var createdAt: Date
    var revision: Int
}
struct ConditionEditor: View {
    @EnvironmentObject var store: AppStore
    @Binding var condition: RuleCondition
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Picker(localized("Что считать"), selection: $condition.metric) { ForEach(Metric.allCases, id: \.self) { Text($0.title).tag($0) } }
            if condition.metric == .collectionComplete {
                Picker(localized("Коллекция"), selection: $condition.collectionID) { Text(localized("Выберите коллекцию")).tag(UUID?.none); ForEach(store.archive.collections) { Text($0.title).tag(Optional($0.id)) } }
                Text(localized("Нужно посмотреть каждый фильм из текущего состава. Пустая коллекция не выполняет условие.")).font(.caption).secondaryText()
            } else if condition.metric == .minutes {
                HStack { Text(localized("Не меньше")); TextField(localized("Часы"), value: Binding(get: { condition.target / 60 }, set: { condition.target = min(166666, max(0, $0)) * 60 + condition.target % 60 }), format: .number.grouping(.never)).frame(width: 70); Text(localized("часов")); TextField(localized("Минуты"), value: Binding(get: { condition.target % 60 }, set: { condition.target = (condition.target / 60) * 60 + max(0, min(59, $0)) }), format: .number.grouping(.never)).frame(width: 65); Text(localized("минут")) }
            } else { HStack { Text(localized("Не меньше")); TextField(localized("Цель"), value: $condition.target, format: .number.grouping(.never)).frame(width: 95); Stepper(localized("Цель"), value: $condition.target, in: 1...10000000).labelsHidden() } }
            Picker(localized("Период"), selection: $condition.period.kind) { ForEach(PeriodKind.allCases, id: \.self) { Text($0.title).tag($0) } }
            if condition.period.kind == .dates { HStack { DatePicker(localized("С"), selection: dayBinding($condition.period.start), displayedComponents: .date); DatePicker(localized("по"), selection: dayBinding($condition.period.end), displayedComponents: .date) }.environment(\.locale, InterfaceLanguage.current.locale) }
            if condition.period.kind == .year { TextField(localized("Календарный год"), value: $condition.period.year, format: .number.grouping(.never)) }
            if condition.period.kind == .bestMonth { Text(localized("Будет выбран лучший отдельный календарный месяц, без сложения разных лет.")).font(.caption).secondaryText() }
            if condition.period.kind == .sinceCreation { Text(localized("Учитываются дни просмотров с даты создания достижения; дата внесения записи не используется.")).font(.caption).secondaryText() }
            Picker(localized("Жанровая тема"), selection: $condition.genreTheme) { Text(localized("Любой жанр")).tag(GenreTheme?.none); ForEach(GenreTheme.allCases, id: \.self) { Text($0.title).tag(Optional($0)) } }
            DisclosureGroup(condition.filter.isEmpty ? localized("Фильтры · все фильмы") : localized("Фильтры · настроены")) { FilterEditor(filter: $condition.filter).padding(.top, 12) }
        }
    }
}
