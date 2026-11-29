import Foundation

public enum SeedData {
    public static func achievements() -> [Achievement] { classicAchievements() + AchievementCatalog.expanded() }
    private static func classicAchievements() -> [Achievement] {
        func make(_ number: Int, _ title: String, _ detail: String, _ icon: String, _ metric: Metric, _ target: Int, color: String = "amber", edit: (inout RuleCondition) -> Void = { _ in }) -> Achievement {
            var a = Achievement(title: title); a.id = id(900 + number); a.builtIn = true; a.detail = detail
            a.icon = icon; a.color = color; a.category = "Исследуя кино"
            var c = RuleCondition(metric: metric, target: target); edit(&c); a.conditions = [c]
            return a
        }
        return [
            make(1, "Первый сеанс", "Каждая история начинается с одного фильма.", "play.rectangle", .uniqueMovies, 1),
            make(2, "Маленькая коллекция", "Посмотреть 10 разных фильмов.", "square.stack", .uniqueMovies, 10),
            make(3, "Киноман", "50 фильмов — 50 новых миров.", "film.stack", .uniqueMovies, 50),
            make(4, "Сотня историй", "Посмотреть 100 разных фильмов.", "sparkles", .uniqueMovies, 100),
            make(5, "Вокруг света", "Открыть кино 10 стран производства.", "globe.europe.africa", .countries, 10, color: "teal"),
            make(6, "Разные эпохи", "Фильмы из 5 разных десятилетий.", "clock.arrow.circlepath", .decades, 5, color: "blue"),
            make(7, "Знакомый почерк", "5 разных фильмов одного режиссёра.", "person.crop.rectangle", .directorMaximum, 5, color: "purple"),
            make(8, "Возвращение к любимому", "5 повторных просмотров суммарно.", "arrow.counterclockwise", .rewatches, 5),
            make(9, "Киномесяц", "10 разных фильмов за один календарный месяц.", "calendar", .uniqueMovies, 10, color: "teal", edit: { $0.period.kind = .bestMonth }),
            make(10, "Свои впечатления", "Оценить 20 просмотренных фильмов.", "star.bubble", .ratedMovies, 20),
            make(11, "Короткая форма", "5 разных фильмов до 40 минут включительно.", "timer", .uniqueMovies, 5, color: "blue", edit: { $0.filter.maxRuntime = 40 })
        ]
    }
    public static func personal() -> Archive { var a = Archive(); a.achievements = achievements(); return a }
    public static func demo(language: InterfaceLanguage = .russian) -> Archive {
        var a = personal()
        func sample(_ text: String) -> String { localizedValue(text, language: language) }
        // Test fixtures: ratings, notes, watch dates and collections are fictional.
        let rows: [(String, String, Int, Int, String, String, String)] = [
            ("Интерстеллар", "Interstellar", 2014, 169, "Фантастика,Драма", "США,Великобритания", "Кристофер Нолан"),
            ("Прибытие", "Arrival", 2016, 116, "Фантастика,Драма", "США", "Дени Вильнёв"),
            ("Начало", "Inception", 2010, 148, "Фантастика,Триллер", "США,Великобритания", "Кристофер Нолан"),
            ("Отель «Гранд Будапешт»", "The Grand Budapest Hotel", 2014, 100, "Комедия,Приключения", "Германия,США", "Уэс Андерсон"),
            ("Амели", "Le Fabuleux Destin d’Amélie Poulain", 2001, 122, "Мелодрама,Комедия", "Франция", "Жан-Пьер Жёне"),
            ("Одержимость", "Whiplash", 2014, 107, "Драма,Музыка", "США", "Дэмьен Шазелл"),
            ("Унесённые призраками", "千と千尋の神隠し", 2001, 125, "Анимация,Фэнтези", "Япония", "Хаяо Миядзаки"),
            ("Паразиты", "기생충", 2019, 132, "Драма,Триллер", "Южная Корея", "Пон Джун-хо"),
            ("Бегущий по лезвию 2049", "Blade Runner 2049", 2017, 164, "Фантастика,Триллер", "США,Канада", "Дени Вильнёв"),
            ("Душа", "Soul", 2020, 100, "Анимация,Музыка", "США", "Пит Доктер"),
            ("Дюна", "Dune", 2021, 155, "Фантастика,Приключения", "США,Канада", "Дени Вильнёв"),
            ("Ла-Ла Ленд", "La La Land", 2016, 128, "Мелодрама,Музыка", "США", "Дэмьен Шазелл"),
            ("Шоу Трумана", "The Truman Show", 1998, 103, "Драма,Комедия", "США", "Питер Уир"),
            ("12 разгневанных мужчин", "12 Angry Men", 1957, 96, "Драма", "США", "Сидни Люмет"),
            ("Сталкер", "Сталкер", 1979, 162, "Фантастика,Драма", "СССР", "Андрей Тарковский"),
            ("Бесподобный мистер Фокс", "Fantastic Mr. Fox", 2009, 87, "Анимация,Приключения", "США,Великобритания", "Уэс Андерсон"),
            ("Мой сосед Тоторо", "となりのトトロ", 1988, 86, "Анимация,Фэнтези", "Япония", "Хаяо Миядзаки"),
            ("Криминальное чтиво", "Pulp Fiction", 1994, 154, "Криминал,Драма", "США", "Квентин Тарантино"),
            ("Вечное сияние чистого разума", "Eternal Sunshine of the Spotless Mind", 2004, 108, "Мелодрама,Фантастика", "США", "Мишель Гондри"),
            ("Путешествие на Луну", "Le Voyage dans la Lune", 1902, 14, "Фантастика,Короткометражный", "Франция", "Жорж Мельес"),
            ("Взлётная полоса", "La Jetée", 1962, 28, "Фантастика,Короткометражный", "Франция", "Крис Маркер"),
            ("Красный шар", "Le Ballon rouge", 1956, 34, "Короткометражный,Фэнтези", "Франция", "Альбер Ламорис"),
            ("Койяанискаци", "Koyaanisqatsi", 1982, 86, "Документальный,Музыка", "США", "Годфри Реджио"),
            ("Идеальные дни", "Perfect Days", 2023, 124, "Драма", "Япония,Германия", "Вим Вендерс"),
            ("Прошлые жизни", "Past Lives", 2023, 106, "Драма,Мелодрама", "США,Южная Корея", "Селин Сон"),
            ("Королевство полной луны", "Moonrise Kingdom", 2012, 94, "Комедия,Приключения", "США", "Уэс Андерсон"),
            ("Маяк", "The Lighthouse", 2019, 109, "Ужасы,Драма", "США,Канада", "Роберт Эггерс"),
            ("Другие", "The Others", 2001, 101, "Ужасы,Триллер", "Испания,США", "Алехандро Аменабар"),
            ("Престиж", "The Prestige", 2006, 130, "Триллер,Драма", "США,Великобритания", "Кристофер Нолан"),
            ("Помни", "Memento", 2000, 113, "Триллер,Драма", "США", "Кристофер Нолан"),
            ("Дюнкерк", "Dunkirk", 2017, 106, "Драма,Военный", "Великобритания,США", "Кристофер Нолан"),
            ("Фильм без метаданных", "", 0, 0, "", "", "")
        ]
        let summaries = [
            "Путешествие за пределы знакомого мира — о времени, выборе и связях, которые оказываются сильнее расстояний.",
            "История о языке, памяти и встрече с тем, что меняет наше представление о времени.",
            "Архитектура сновидений, запутанные воспоминания и одна идея, способная изменить всё.",
            "Безупречная симметрия, стремительная история и целый мир, спрятанный за дверями старого отеля."
        ]
        let base = Day.today.date
        for (i, row) in rows.enumerated() {
            var m = Movie(title: sample(row.0)); m.id = id(i + 1); m.originalTitle = row.1
            m.year = row.2 == 0 ? nil : row.2; m.runtime = row.3 == 0 || i == 30 ? nil : row.3
            func facets(_ text: String, _ kind: String) -> [Facet] {
                text.split(separator: ",").map { Facet(id: "seed:\(kind):\(String($0).folded)", name: sample(String($0))) }
            }
            m.genres = facets(row.4, "genre"); m.countries = facets(row.5, "country"); m.directors = facets(row.6, "director")
            m.overview = i < summaries.count ? summaries[i] : ""
            if m.originalTitle == "Past Lives" {
                m.overview = "Нора и Хэ Сон дружили в Сеуле в детстве. Спустя годы они снова встречаются в Нью-Йорке."
            }
            m.overview = sample(m.overview)
            m.poster = i == 31 ? nil : "images/seed-\(i + 1).png"
            m.createdAt = base.addingTimeInterval(Double(-i) * 86400)
            m.updatedAt = m.createdAt; m.favorite = [0, 1, 3, 5, 6, 13, 14].contains(i)
            if i < 22 || i >= 28 && i <= 30 {
                m.rating = [19, 18, 18, 19, 17, 19, 20, 18, 18, 17, 17, 18, 18, 19, 19, 17, 18, 19, 18, 16, 17, 16][i % 22]
                if i == 19 { m.rating = nil }
                var e = WatchEvent(movieID: m.id, day: i == 14 || i == 20 ? nil : Day(date: base.addingTimeInterval(Double(-(i * 4 + 1)) * 86400)), rating: m.rating)
                e.id = id(100 + i); e.createdAt = m.createdAt
                a.events.append(e)
            }
            if [0, 2, 6, 13, 14].contains(i) {
                var e = WatchEvent(movieID: m.id, day: Day(date: base.addingTimeInterval(Double(-(i + 2)) * 86400)), rating: m.rating, note: sample("При повторном просмотре замечаешь новые детали."))
                e.id = id(200 + i); a.events.append(e)
            }
            if i >= 22 && i <= 27 || i == 8 || i == 31 {
                a.watchlist.append(WatchlistEntry(movieID: m.id, priority: i % 3 == 0 ? .high : .normal, note: i == 23 ? sample("Для спокойного вечера") : ""))
            }
            if i < 4 { m.tags = [Facet(id: "seed:tag:repeat", name: sample("Пересмотреть"))] }
            a.movies.append(m)
        }
        a.plotRecaps = [MoviePlotRecap(
            movieID: id(2),
            text: sample("""
            После появления инопланетных кораблей военные приглашают лингвиста Луизу Бэнкс наладить контакт. Вместе с физиком Иэном она учится понимать круговые знаки пришельцев. Когда неудачный перевод их послания доводит страны до грани войны, Луиза понимает, что пришельцы предлагают людям свой язык. Тот, кто им овладевает, начинает воспринимать время нелинейно.

            Объяснение финала
            Сцены с дочерью показывают будущее Луизы. В одном из таких видений она узнаёт, какие слова помогут остановить конфликт. Луиза решает создать семью с Иэном, зная, что однажды потеряет дочь.
            """),
            now: base
        )]
        var c = FilmCollection(title: sample("За пределами привычного")); c.id = id(700); c.detail = sample("Истории, после которых мир кажется немного другим.")
        c.entries = [0, 1, 2, 8, 10, 14, 18].map { CollectionEntry(movieID: a.movies[$0].id) }
        var short = FilmCollection(title: sample("Маленькие истории")); short.id = id(701); short.detail = sample("Когда для целого мира хватает получаса."); short.entries = [19, 20, 21].map { CollectionEntry(movieID: a.movies[$0].id) }
        var top = FilmCollection(title: sample("Фильмы, которые остаются"), isRanking: true); top.id = id(702); top.detail = sample("Мой личный порядок — независимо от оценок."); top.entries = [6, 0, 14, 3, 5, 13].map { CollectionEntry(movieID: a.movies[$0].id) }
        a.collections = [c, short, top]
        var custom = Achievement(title: sample("Мой золотой фонд")); custom.id = id(950); custom.detail = sample("15 просмотренных фильмов с моей оценкой от 9."); custom.icon = "star.square"; custom.conditions[0].target = 15; custom.conditions[0].filter.minRating = 18
        a.achievements.append(custom)
        _ = RuleEngine.reconcile(&a)
        for i in a.records.indices { a.records[i].notified = true }
        return a
    }
    public static func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "C1AE1157-0000-4000-8000-%012d", n))! }
}
