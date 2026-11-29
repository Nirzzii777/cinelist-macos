import SwiftUI
import CineCore

struct PlotRecapsView: View {
    @EnvironmentObject var store: AppStore
    @State private var missingOnly = false
    @State private var selection: UUID?
    private var movies: [Movie] {
        let query = store.search.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.archive.movies.filter { movie in
            guard store.data.watched.contains(movie.id) else { return false }
            let recap = store.data.plotRecapByMovie[movie.id]
            return (!missingOnly || recap == nil) && (query.isEmpty || [movie.title, movie.originalTitle, recap?.text ?? ""].contains { $0.localizedStandardContains(query) })
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
    var body: some View {
        let matches = movies
        let current = matches.first { $0.id == selection }
            ?? matches.first { store.data.plotRecapByMovie[$0.id] != nil }
            ?? matches.first
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(localized("Фильмы")).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(matches.count)").font(.caption).monospacedDigit().secondaryText()
                }.padding(.horizontal, 12).padding(.top, 15)
                Toggle(localized("Без пересказа"), isOn: $missingOnly).toggleStyle(.checkbox)
                    .font(.caption).padding(12)
                Divider()
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(matches) { movie in
                            Button { selection = movie.id } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 8) {
                                    Text(movie.title).font(.system(size: 12, weight: current?.id == movie.id ? .semibold : .regular))
                                        .lineLimit(2).multilineTextAlignment(.leading)
                                    Spacer(minLength: 4)
                                    if store.data.plotRecapByMovie[movie.id] == nil {
                                        Image(systemName: "plus.circle").font(.caption).secondaryText()
                                    } else {
                                        Text(movie.year.map(String.init) ?? "").font(.caption2).monospacedDigit().secondaryText()
                                    }
                                }.padding(.vertical, 9).padding(.horizontal, 8)
                                    .background(current?.id == movie.id ? Palette.accent.opacity(0.12) : .clear, in: RoundedRectangle(cornerRadius: 4))
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityAddTraits(current?.id == movie.id ? .isSelected : [])
                        }
                    }.padding(5)
                }
            }.frame(width: 215).background(Palette.surface)
            Divider()
            if let current {
                ScrollView { reader(current) }.id(current.id)
            } else {
                EmptyState(icon: "book.closed", title: store.data.watched.isEmpty ? localized("Нет просмотренных фильмов") : localized("Фильмы не найдены"),
                           detail: store.data.watched.isEmpty ? localized("Запишите просмотр, чтобы сохранить сюжет фильма.") : localized("Измените запрос или отключите фильтр «Без пересказа»."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).padding(24)
            }
        }
    }
    private func reader(_ movie: Movie) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .top, spacing: 16) {
                PosterView(movie: movie, directory: store.directory, pixelSize: 180).frame(width: 53)
                VStack(alignment: .leading, spacing: 6) {
                    Text(movie.title).font(.system(size: 24, weight: .semibold))
                    Text(movie.subtitle).font(.callout).secondaryText()
                    Button(localized("Открыть фильм")) { store.show(movie.id) }.buttonStyle(.link)
                }
                Spacer(minLength: 0)
            }
            Divider()
            if let recap = store.data.plotRecapByMovie[movie.id] {
                Label(localized("Со спойлерами"), systemImage: "eye.slash").font(.caption).foregroundStyle(Palette.accent)
                PlotRecapText(recap: recap)
                HStack {
                    PlotRecapSources(recap: recap)
                    Spacer()
                    Button(localized("Изменить")) { store.sheet = .recap(movie.id) }
                }.controlSize(.small)
            } else {
                EmptyState(icon: "book.closed", title: localized("Сюжет ещё не записан"), detail: localized("Сохраните главные события и объяснение финала."),
                           action: localized("Добавить сюжет")) { store.sheet = .recap(movie.id) }
            }
        }.padding(24).frame(maxWidth: 724, alignment: .leading).frame(maxWidth: .infinity)
    }
}

struct PlotRecapDetailPanel: View {
    @EnvironmentObject var store: AppStore
    var movie: Movie
    @State private var revealed = false
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(systemName: "book.closed").font(.title2).foregroundStyle(Palette.accent)
                VStack(alignment: .leading, spacing: 5) {
                    Text(localized("Вспомнить сюжет")).font(.headline)
                    Text(localized("Ключевые события и концовка · спойлеры")).font(.caption).secondaryText()
                }
                Spacer(minLength: 12)
                if store.data.plotRecapByMovie[movie.id] != nil {
                    Button(revealed ? localized("Скрыть сюжет") : localized("Показать сюжет")) { revealed.toggle() }.controlSize(.small)
                } else {
                    Button(localized("Добавить сюжет")) { store.sheet = .recap(movie.id) }.controlSize(.small)
                }
            }
            if revealed, let recap = store.data.plotRecapByMovie[movie.id] {
                Divider().opacity(0.5)
                PlotRecapText(recap: recap)
                HStack { PlotRecapSources(recap: recap); Spacer(); Button(localized("Изменить")) { store.sheet = .recap(movie.id) }.buttonStyle(.plain).foregroundStyle(Palette.accent) }.font(.caption)
            }
        }.panel()
    }
}

private struct PlotRecapText: View {
    var recap: MoviePlotRecap
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if recap.completeness == .premiseOnly {
                Label(localized("Пока записана только завязка"), systemImage: "info.circle").font(.caption).foregroundStyle(Palette.accent)
            }
            if let ending = recap.text.range(of: "\n\nОбъяснение финала\n") ?? recap.text.range(of: "\n\nEnding explained\n") {
                paragraph(String(recap.text[..<ending.lowerBound]))
                Divider()
                Text(localized("Объяснение финала")).font(.headline)
                paragraph(String(recap.text[ending.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines))
            } else {
                paragraph(recap.text)
            }
        }
    }
    private func paragraph(_ text: String) -> some View {
        Text(verbatim: text).font(.system(size: 15)).lineSpacing(6).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
    }
}
private struct PlotRecapSources: View {
    var recap: MoviePlotRecap
    var body: some View {
        HStack(spacing: 10) {
            if !recap.sources.isEmpty {
                Menu { ForEach(recap.sources) { source in if let url = URL(string: source.url) { Link(source.title, destination: url) } } } label: { Label(localized("Источники"), systemImage: "link") }.menuStyle(.borderlessButton).fixedSize()
            }
            if recap.isUserEdited { Text(localized("Изменено вами")).secondaryText() }
        }
    }
}

struct PlotRecapEditor: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    var movie: Movie
    var original: MoviePlotRecap?
    @State private var text: String
    init(movie: Movie, original: MoviePlotRecap?) { self.movie = movie; self.original = original; _text = State(initialValue: original?.text ?? "") }
    var body: some View {
        FormShell(title: localized("Вспомнить сюжет"), subtitle: movie.title,
                  canSave: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && text.count <= 4000 && store.data.watched.contains(movie.id),
                  dirty: text != (original?.text ?? ""), save: save) {
            VStack(alignment: .leading, spacing: 14) {
                Label(localized("Этот текст содержит спойлеры и концовку"), systemImage: "eye.slash").font(.callout).foregroundStyle(Palette.accent)
                Text(localized("Достаточно нескольких предложений: кто герой, что произошло и чем всё закончилось.")).font(.callout).secondaryText()
                TextEditor(text: $text).font(.system(size: 14)).scrollContentBackground(.hidden).padding(12).frame(minHeight: 210).background(Palette.surface, in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).stroke(Palette.border))
                Text(localized("\(text.count) / 4 000 символов")).font(.caption).foregroundStyle(text.count > 4000 ? Palette.error : Palette.secondary)
                if let original { PlotRecapSources(recap: original).font(.caption) }
            }
        }
    }
    private func save() {
        var recap = original ?? MoviePlotRecap(movieID: movie.id, tmdbID: movie.tmdbID)
        recap.text = text.trimmingCharacters(in: .whitespacesAndNewlines); recap.updatedAt = Date(); recap.isUserEdited = true
        // Preserve an unconfirmed ending label when editing a premise-only text.
        let edit = recap, expected = original
        Task { if await store.commit(localized("Сюжет сохранён"), { try $0.savePlotRecap(edit, replacing: expected) }) { dismiss() } }
    }
}
