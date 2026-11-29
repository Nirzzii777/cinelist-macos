import Foundation
import Testing
@testable import CineCore

struct InterfaceLanguageTests {
    @Test func interfaceStringsUseTheRequestedLanguage() {
        #expect(localized("Обзор", language: .english) == "Overview")
        #expect(localized("Обзор", language: .russian) == "Обзор")
        #expect(localized("Фильмов: \(32)", language: .english) == "Movies: 32")
        #expect(localized("Фильмов: \(32)", language: .russian) == "Фильмов: 32")
    }

    @Test func bilingualDemoUsesTheSameFixturesAndCorrectMovieDescriptions() {
        let russian = SeedData.demo(language: .russian)
        let english = SeedData.demo(language: .english)
        #expect(russian.movies.map(\.id) == english.movies.map(\.id))
        #expect(russian.watchedIDs == english.watchedIDs)
        #expect(russian.achievements.map(\.id) == english.achievements.map(\.id))
        #expect(russian.movies.filter { $0.overview.contains("Нора и Хэ Сон") }.map(\.originalTitle) == ["Past Lives"])
        #expect(english.movies.filter { $0.overview.contains("Nora and Hae Sung") }.map(\.title) == ["Past Lives"])
        #expect(english.plotRecaps?.first?.text.contains("Ending explained") == true)
        #expect(TVSeed.demo(language: .english).series.contains { $0.title == "Midnight Archive" })
    }

    @Test func builtInAchievementsTranslateWithoutAffectingTheirRules() {
        let definitions = SeedData.achievements()
        let russianText = #"[А-Яа-яЁё]"#
        for achievement in definitions {
            #expect(achievement.displayTitle(in: .english).range(of: russianText, options: .regularExpression) == nil)
            #expect(achievement.displayDetail(in: .english).range(of: russianText, options: .regularExpression) == nil)
        }
        var movie = Movie(title: "Fixture")
        movie.genres = [Facet(id: "manual", name: "Фантастика")]
        #expect(GenreTheme.scienceFiction.matches(movie))
        movie.genres = [Facet(id: "manual", name: "Science fiction")]
        #expect(GenreTheme.scienceFiction.matches(movie))
    }
}
