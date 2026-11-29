import SwiftUI
import CineCore

struct TVPoster: View {
    @EnvironmentObject var tv: TVStore
    var series: TVSeries
    var pixels = 256
    private var artwork: Movie { var m = Movie(title: series.title); m.poster = series.poster; m.remotePoster = series.remotePoster; return m }
    var body: some View {
        if series.poster != nil || series.remotePoster != nil { PosterView(movie: artwork, directory: tv.directory, pixelSize: pixels) }
        else {
            ZStack {
                RoundedRectangle(cornerRadius: 5).fill(Palette.raised)
                Image(systemName: "tv").font(.system(size: 24, weight: .light)).foregroundStyle(Palette.tmdb)
            }.aspectRatio(2 / 3, contentMode: .fit).accessibilityLabel(localized("Постер сериала \(series.title)"))
        }
    }
}
struct TVProgressLine: View {
    @EnvironmentObject var tv: TVStore
    var series: TVSeries
    var body: some View {
        let progress = tv.data.progress[series.id]
        VStack(alignment: .leading, spacing: 7) {
            HStack { Text(localized("\(progress?.watched ?? 0) / \(progress?.total ?? 0) серий")).font(.system(size: 10)).secondaryText(); Spacer(); Text("\(Int((progress?.fraction ?? 0) * 100))%").font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.tmdb) }
            ProgressView(value: progress?.fraction ?? 0).tint(Palette.tmdb)
        }.accessibilityElement(children: .combine)
    }
}
struct TVCard: View {
    @EnvironmentObject var tv: TVStore
    var series: TVSeries
    var body: some View {
        Button { tv.show(series.id) } label: {
            VStack(alignment: .leading, spacing: 7) {
                TVPoster(series: series).overlay(alignment: .topTrailing) {
                    if series.favorite {
                        Image(systemName: "heart.fill").font(.caption2).padding(6).foregroundStyle(.white)
                            .background(.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 4)).padding(6)
                    }
                }
                Text(series.title).font(.system(size: 14, weight: .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                HStack(spacing: 5) {
                    Text(series.status.title)
                    if let year = series.firstAirDate?.year { Text("· \(year)") }
                }.font(.caption).secondaryText()
                TVProgressLine(series: series)
                HStack(spacing: 5) {
                    if series.rating != nil { RatingBadge(rating: series.rating, compact: true) }
                    if series.tmdbRating != nil { TMDBRatingBadge(rating: series.tmdbRating, compact: true) }
                }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).contextMenu {
            Button(localized("Продолжить просмотр"), systemImage: "play") { tv.markNext(series.id) }.disabled(tv.data.progress[series.id]?.next == nil)
            Button(series.favorite ? localized("Убрать из избранного") : localized("В избранное"), systemImage: "heart") { tv.favorite(series.id) }
            Button(localized("Изменить очередь"), systemImage: "bookmark") { tv.queued(series.id) }
            Button(localized("Редактировать"), systemImage: "pencil") { tv.sheet = .editor(series) }
        }
    }
}
struct TVGrid: View {
    var series: [TVSeries]
    var body: some View { LazyVGrid(columns: [GridItem(.adaptive(minimum: 155, maximum: 225), spacing: 20, alignment: .top)], alignment: .leading, spacing: 26) { ForEach(series) { TVCard(series: $0) } } }
}
struct TVSeriesRow: View {
    @EnvironmentObject var tv: TVStore
    var series: TVSeries
    var body: some View {
        HStack(spacing: 16) {
            Button { tv.show(series.id) } label: { TVPoster(series: series, pixels: 160).frame(width: 52) }.buttonStyle(.plain)
            VStack(alignment: .leading, spacing: 8) {
                Button(series.title) { tv.show(series.id) }.buttonStyle(.plain).font(.headline)
                HStack { Pill(text: series.status.title, icon: series.status.icon, color: Palette.badge(series.status.color)); TMDBRatingBadge(rating: series.tmdbRating, compact: true) }
                TVProgressLine(series: series).frame(maxWidth: 290)
            }.frame(maxWidth: .infinity, alignment: .leading)
            RatingBadge(rating: series.rating, compact: true)
            if let next = tv.data.progress[series.id]?.next { Button { tv.markNext(series.id) } label: { Label(next.key.label, systemImage: "play.fill").font(.caption) }.help(localized("Записать просмотр следующей серии")) }
        }.padding(16).background(Palette.surface, in: RoundedRectangle(cornerRadius: 12))
    }
}
extension TVSeries {
    var productionTitle: String { switch productionStatus { case "Ended": localized("Сериал завершён"); case "Canceled": localized("Сериал закрыт"); case "Returning Series": localized("Выходит"); case "In Production": localized("В производстве"); case "Planned": localized("Анонсирован"); case "Pilot": localized("Пилот"); default: localized("Статус выпуска не указан") } }
}
