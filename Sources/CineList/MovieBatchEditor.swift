import SwiftUI
import CineCore

struct MovieBatchEditor: View {
    private enum Operation: CaseIterable {
        case tag, priority, collection

        var title: String {
            switch self {
            case .tag: localized("Добавить тег")
            case .priority: localized("Сменить приоритет")
            case .collection: localized("Добавить в подборку")
            }
        }
    }

    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss
    let movieIDs: Set<UUID>
    @State private var operation = Operation.tag
    @State private var tagName = ""
    @State private var priority = Priority.normal
    @State private var collectionID: UUID?

    var body: some View {
        let action = action
        let plan = action.flatMap { try? MovieBatchPlan(action: $0, movieIDs: movieIDs, in: store.archive) }
        let count = plan?.changeCount ?? 0
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                Text(localized("Массовые действия")).font(.title2.weight(.semibold))
                Picker(localized("Действие"), selection: $operation) {
                    ForEach(Operation.allCases, id: \.self) { Text($0.title).tag($0) }
                }.pickerStyle(.segmented).labelsHidden()
                actionFields
            }.padding(24).frame(maxWidth: .infinity, alignment: .leading).disabled(store.saving)

            Divider()
            if let plan {
                HStack {
                    Text(localized("Предпросмотр")).font(.headline)
                    Spacer()
                    Text(localized("Изменится \(count) из \(plan.rows.count)")).monospacedDigit().secondaryText()
                }.padding(.horizontal, 24).padding(.vertical, 14)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(plan.rows) { row in
                            previewRow(row, action: plan.action)
                            Divider()
                        }
                    }.padding(.horizontal, 24)
                }
            } else {
                let prompt = action == nil
                    ? localized("Укажите тег или подборку, чтобы увидеть изменения.")
                    : localized("Проверьте параметры и выбор фильмов.")
                Text(prompt).secondaryText().multilineTextAlignment(.center)
                    .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            HStack {
                if store.saving { ProgressView().controlSize(.small) }
                Spacer()
                Button(localized("Отмена")) { dismiss() }.keyboardShortcut(.cancelAction).disabled(store.saving)
                Button(localized("Применить")) {
                    guard let plan else { return }
                    Task {
                        if await store.commit(localized("Изменения сохранены"), { archive in
                            try plan.apply(to: &archive)
                        }) {
                            dismiss()
                        }
                    }
                }.buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.defaultAction)
                    .disabled(count == 0 || store.saving)
            }.padding(18)
        }.frame(width: 640, height: 510)
            .background(Palette.background).interactiveDismissDisabled(store.saving)
    }

    private var action: MovieBatchPlan.Action? {
        switch operation {
        case .tag:
            let tag = Facet.local(tagName, kind: "tag")
            return tag.name.isEmpty ? nil : .addTag(tag)
        case .priority:
            return .setPriority(priority)
        case .collection:
            return collectionID.map(MovieBatchPlan.Action.addToCollection)
        }
    }

    @ViewBuilder private var actionFields: some View {
        switch operation {
        case .tag:
            let tags = store.data.index.tags.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            HStack {
                TextField(localized("Название тега"), text: $tagName).textFieldStyle(.roundedBorder)
                Menu(localized("Теги библиотеки")) {
                    ForEach(tags) { tag in Button(tag.name) { tagName = tag.name } }
                }.fixedSize().disabled(tags.isEmpty)
            }
            if tagName.contains(",") && !tags.contains(where: { $0.name.folded == tagName.folded }) {
                Text(localized("Введите один тег без запятых.")).font(.caption).foregroundStyle(Palette.error)
            }
        case .priority:
            Picker(localized("Новый приоритет"), selection: $priority) {
                ForEach(Priority.allCases, id: \.self) { Text($0.title).tag($0) }
            }.fixedSize(horizontal: true, vertical: false)
        case .collection:
            let collections = store.archive.collections.filter { !$0.isRanking }.sorted {
                $0.title.localizedStandardCompare($1.title) == .orderedAscending
            }
            Picker(localized("Подборка"), selection: $collectionID) {
                Text(localized("Выберите подборку")).tag(UUID?.none)
                ForEach(collections) { Text($0.title).tag(Optional($0.id)) }
            }.disabled(collections.isEmpty)
            if collections.isEmpty {
                Text(localized("Создайте подборку в разделе «Коллекции».")).font(.caption).secondaryText()
            }
        }
    }

    private func previewRow(_ row: MovieBatchPlan.Row, action: MovieBatchPlan.Action) -> some View {
        HStack(spacing: 12) {
            Image(systemName: row.effect.changesMovie ? "checkmark.circle.fill" : "minus.circle")
                .foregroundStyle(row.effect.changesMovie ? Palette.accent : Palette.secondary)
                .accessibilityHidden(true)
            Text(row.title).font(.callout.weight(.medium)).lineLimit(2)
            if let year = row.year { Text(String(year)).font(.caption).secondaryText() }
            Spacer(minLength: 8)
            Text(effectTitle(row.effect, action: action)).font(.caption).secondaryText()
        }.padding(.vertical, 10).accessibilityElement(children: .combine)
    }

    private func effectTitle(_ effect: MovieBatchPlan.Effect, action: MovieBatchPlan.Action) -> String {
        switch effect {
        case .change:
            return operation == .tag ? localized("Тег будет добавлен") : localized("Будет добавлен в подборку")
        case .changePriority(let current):
            guard case .setPriority(let next) = action else { return "" }
            return "\(current.title) → \(next.title)"
        case .alreadyApplied:
            switch operation {
            case .tag: return localized("Тег уже есть")
            case .priority: return localized("Без изменений")
            case .collection: return localized("Уже в подборке")
            }
        case .notQueued:
            return localized("Нет в «Хочу посмотреть»")
        }
    }
}
