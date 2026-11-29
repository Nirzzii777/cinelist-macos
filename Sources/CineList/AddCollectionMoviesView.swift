import SwiftUI
import CineCore

struct AddCollectionMoviesView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    var collection: FilmCollection
    @State private var query = ""
    @State private var selected = Set<UUID>()
    private var existing: Set<UUID> { Set(collection.entries.map(\.movieID)) }
    private var movies: [Movie] { store.archive.movies.filter { (!collection.isRanking || store.data.watched.contains($0.id)) && (query.isEmpty || $0.title.folded.contains(query.folded) || $0.originalTitle.folded.contains(query.folded)) }.sorted { $0.title < $1.title } }
    var body: some View {
        FormShell(title: localized("Добавить фильмы"), subtitle: collection.title, saveTitle: localized("Добавить · \(selected.count)"), canSave: !selected.isEmpty, dirty: !selected.isEmpty, save: save) {
            VStack(alignment: .leading, spacing: 18) {
                TextField(localized("Поиск в вашей библиотеке"), text: $query).textFieldStyle(.roundedBorder)
                HStack { Text(localized("Уже в подборке: \(existing.count)")).font(.caption).secondaryText(); Spacer(); Button(localized("Выбрать найденные")) { selected.formUnion(movies.map(\.id).filter { !existing.contains($0) }) }.font(.caption); Button(localized("Снять выбор")) { selected = [] }.font(.caption) }
                LazyVStack(spacing: 10) {
                    ForEach(movies) { movie in
                        HStack(spacing: 12) {
                            Toggle(isOn: Binding(get: { existing.contains(movie.id) || selected.contains(movie.id) }, set: { if $0 { selected.insert(movie.id) } else { selected.remove(movie.id) } })) { EmptyView() }.labelsHidden().toggleStyle(.checkbox).disabled(existing.contains(movie.id))
                            PosterView(movie: movie, directory: store.directory, pixelSize: 160).frame(width: 34)
                            VStack(alignment: .leading, spacing: 5) { Text(movie.title).font(.callout); Text(movie.subtitle).font(.caption).secondaryText() }
                            Spacer(); if existing.contains(movie.id) { Text(localized("Уже добавлен")).font(.caption).secondaryText() }; RatingBadge(rating: movie.rating, compact: true)
                        }.padding(10).background(Palette.surface, in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                if movies.isEmpty { Text(localized("Фильмы не найдены. Сначала добавьте их в библиотеку или измените поиск.")).font(.callout).secondaryText() }
            }
        }
    }
    private func save() { let ids = store.archive.movies.sorted { $0.title < $1.title }.map(\.id).filter { selected.contains($0) }; Task { if await store.commit(localized("Фильмы добавлены в подборку"), { try $0.addMovies(ids, to: collection.id) }) { dismiss() } } }
}
