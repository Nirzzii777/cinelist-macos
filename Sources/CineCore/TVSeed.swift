import Foundation

public enum TVSeed {
    /// All titles and personal viewing data are fictional; never inserted into Personal.
    public static func demo(language: InterfaceLanguage = .russian) -> TVArchive {
        var archive = TVArchive()
        func sample(_ text: String) -> String { localizedValue(text, language: language) }
        let titles = ["Орбитальная станция", "Архив полуночи", "Город на границе", "Один долгий день", "Семь историй", "Завтра начинается сегодня"]
        let genres = ["Фантастика", "Детектив", "Драма", "Триллер", "Комедия", "Драма"]
        func day(_ offset: Int) -> Day { Day(date: Day.today.utcDate.addingTimeInterval(Double(offset) * 86400)) }
        for i in titles.indices {
            var show = TVSeries(title: sample(titles[i])); show.id = SeedData.id(17001 + i)
            show.originalTitle = ""; show.overview = sample("Вымышленный сериал для знакомства с библиотекой. Попробуйте отметить серии, поставить оценку и выбрать, что смотреть дальше.")
            show.firstAirDate = day(-250 - i * 30); show.typicalRuntime = 40 + i * 3
            show.productionStatus = i == 0 || i == 3 ? "Ended" : "Returning Series"; show.inProduction = !show.ended
            show.genres = [Facet(id: "tv-demo-genre-\(i % 5)", name: sample(genres[i]))]; show.countries = [Facet(id: "country:RU", name: sample("Россия"))]
            show.networks = [sample("Демонстрационный канал")]; show.favorite = i < 2
            for number in 1...(i == 0 || i == 3 ? 1 : 2) {
                var season = TVSeason(number: number, count: i == 3 ? 4 : 6); season.detailsLoaded = true
                for j in season.episodes.indices { season.episodes[j].airDate = day(-100 + number * 15 + j); season.episodes[j].runtime = 40 + i * 3 + j % 3 }
                show.seasons.append(season)
            }
            if i == 1 {
                let upcoming = TVEpisode(season: 2, number: 6, title: sample("Следующая глава"), airDate: day(3), runtime: 43)
                show.seasons[1].episodes[5] = upcoming; show.nextEpisode = upcoming
            }
            archive.series.append(show)
        }
        for i in 0..<4 {
            let show = archive.series[i], count = [6, 8, 3, 4][i]
            for (n, episode) in show.regularEpisodes.prefix(count).enumerated() { try? archive.markEpisode(show.id, key: episode.key, day: day(-12 + n)) }
            archive.series[i].rating = [18, 17, 16, 19][i]
        }
        archive.series[2].status = .paused
        try? archive.setQueue(archive.series[4].id, included: true, priority: .high)
        try? archive.setQueue(archive.series[5].id, included: true, priority: .normal)
        archive.queue[0].note = sample("Начать в выходные")
        var collection = TVCollection(title: sample("Истории на несколько вечеров"))
        collection.id = SeedData.id(17100); collection.detail = sample("Небольшие сериалы и любимые миры — отдельно от коллекций фильмов."); collection.seriesIDs = [archive.series[0].id, archive.series[3].id]
        archive.collections.append(collection)
        let snapshot = TVSnapshot.calculate(archive); _ = TVSnapshot.reconcile(&archive, snapshot: snapshot, notified: true)
        return archive
    }
}
