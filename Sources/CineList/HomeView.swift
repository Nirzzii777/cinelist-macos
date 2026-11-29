import SwiftUI
import CineCore

struct HomeView: View {
    @EnvironmentObject private var store: AppStore

    private var queued: [Movie] { store.data.tonight }
    private var featured: Movie? { queued.first ?? store.data.recentMovies.first ?? store.archive.movies.first }
    private var latestEvents: [WatchEvent] { Array(store.data.diaryEvents.prefix(5)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                ArchiveMetrics(items: [
                    (localized("В библиотеке"), "\(store.archive.movies.count)"),
                    (localized("Просмотрено"), "\(store.data.watched.count)"),
                    (localized("В очереди"), "\(store.archive.watchlist.count)")
                ])
                if let featured {
                    DashboardColumns {
                        feature(featured)
                    } trailing: {
                        activity
                    }
                    if queued.count > 1 { queueShelf }
                } else {
                    EmptyArchive(onManual: { store.sheet = .movie(Movie()) }, onSearch: { store.sheet = .search })
                }
            }.padding(24).frame(maxWidth: 1190, alignment: .leading).frame(maxWidth: .infinity)
        }
    }

    private func feature(_ movie: Movie) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            SectionHeading(title: queued.isEmpty ? localized("Из библиотеки") : localized("Первый в очереди"),
                           action: queued.isEmpty ? localized("Библиотека") : localized("Вся очередь")) {
                store.page = queued.isEmpty ? .library : .watchlist
            }
            HStack(alignment: .center, spacing: 19) {
                PosterView(movie: movie, directory: store.directory, pixelSize: 320)
                    .frame(width: 125).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 9) {
                    Text(movie.title).font(.system(size: 24, weight: .semibold))
                        .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                    Text(movie.subtitle).font(.callout).secondaryText()
                    if !movie.overview.isEmpty {
                        Text(movie.overview).font(.callout).secondaryText()
                            .lineLimit(3).padding(.vertical, 3)
                    }
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { featureActions(movie) }
                        VStack(alignment: .leading, spacing: 8) { featureActions(movie) }
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.panel()
        }
    }

    @ViewBuilder private func featureActions(_ movie: Movie) -> some View {
        Button(localized("Карточка фильма")) { store.show(movie.id) }.buttonStyle(PrimaryButtonStyle()).fixedSize()
        if !queued.isEmpty {
            Button(localized("Выбор на вечер"), systemImage: "shuffle") { store.sheet = .tonight }.fixedSize()
        }
    }

    private var activity: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionHeading(title: localized("Последние просмотры"), action: localized("Дневник")) { store.page = .diary }
            Divider()
            if latestEvents.isEmpty {
                PanelHint(text: localized("Запишите просмотр в карточке фильма, чтобы он появился в дневнике."))
            }
            ForEach(latestEvents) { event in
                if let movie = store.data.byID[event.movieID] {
                    Button { store.show(movie.id) } label: {
                        HStack(spacing: 11) {
                            PosterView(movie: movie, directory: store.directory, pixelSize: 96).frame(width: 28)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(movie.title).font(.callout.weight(.medium)).lineLimit(1)
                                Text(event.day?.display ?? localized("Без даты")).font(.caption).secondaryText()
                            }
                            Spacer(minLength: 4)
                            if let rating = movie.rating {
                                Text(Rating.text(rating)).font(.callout.weight(.semibold)).monospacedDigit().foregroundStyle(Palette.accent)
                                    .accessibilityLabel(localized("Оценка \(Rating.text(rating))"))
                            }
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Divider()
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private var queueShelf: some View {
        VStack(alignment: .leading, spacing: 13) {
            SectionHeading(title: localized("Дальше в очереди"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12, alignment: .top)], alignment: .leading, spacing: 8) {
                ForEach(Array(queued.dropFirst().prefix(4))) { movie in
                    Button { store.show(movie.id) } label: {
                        HStack(spacing: 9) {
                            PosterView(movie: movie, directory: store.directory, pixelSize: 120).frame(width: 38)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(movie.title).font(.subheadline.weight(.medium)).lineLimit(2)
                                Text(movie.subtitle).font(.caption).secondaryText().lineLimit(1)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.padding(8).background(Palette.surface, in: RoundedRectangle(cornerRadius: 5))
                            .multilineTextAlignment(.leading).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}

struct ArchiveMetrics: View {
    var items: [(label: String, value: String)]
    var body: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 0) {
                ForEach(items.indices, id: \.self) { index in
                    if index > 0 { Divider().frame(height: 36) }
                    VStack(alignment: .leading, spacing: 5) {
                        Text(items[index].value).font(.system(size: 28, weight: .medium)).monospacedDigit()
                        Text(items[index].label).font(.caption).secondaryText()
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 15)
                        .padding(.vertical, 13)
                }
            }
            Divider()
        }.background(Palette.surface.opacity(0.6))
    }
}

struct DashboardColumns<Leading: View, Trailing: View>: View {
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 23) {
                leading().frame(minWidth: 335, maxWidth: 510, alignment: .leading)
                trailing().frame(minWidth: 266, maxWidth: .infinity, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 25) {
                leading()
                trailing()
            }
        }
    }
}

struct EmptyArchive: View {
    var onManual: () -> Void
    var onSearch: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(localized("Архив пока пуст")).font(.title2.weight(.semibold))
            Text(localized("Добавьте фильм или сериал, чтобы записать просмотр, поставить оценку или сохранить его в очередь."))
                .font(.callout).secondaryText().frame(maxWidth: 425, alignment: .leading)
            HStack {
                Button(localized("Добавить вручную"), action: onManual).buttonStyle(PrimaryButtonStyle())
                Button(localized("Найти в TMDB"), action: onSearch)
            }.padding(.top, 2)
        }.frame(maxWidth: .infinity, alignment: .leading).panel()
    }
}

struct PanelHint: View {
    var text: String
    var body: some View { Text(text).font(.callout).secondaryText().fixedSize(horizontal: false, vertical: true) }
}
