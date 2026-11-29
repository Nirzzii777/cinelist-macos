import Foundation

public enum InterfaceLanguage: String, CaseIterable, Identifiable, Sendable {
    case russian = "ru"
    case english = "en"

    public static let preferenceKey = "interfaceLanguage"
    public var id: String { rawValue }
    public var name: String { self == .english ? "English" : "Русский" }
    public var locale: Locale { Locale(identifier: self == .english ? "en_US" : "ru_RU") }
    public var tmdbLanguage: String { self == .english ? "en-US" : "ru-RU" }

    public static let defaultLanguage: Self = {
        if CommandLine.arguments.contains("--data-root") { return .russian }
        if Bundle.main.bundleURL.pathExtension != "app" || UserDefaults.standard.string(forKey: "activeLibrary") != nil {
            return .russian
        }
        return Locale.preferredLanguages.first?.hasPrefix("ru") == true ? .russian : .english
    }()

    public static var current: Self {
        UserDefaults.standard.string(forKey: preferenceKey).flatMap(Self.init(rawValue:)) ?? defaultLanguage
    }

    private static let catalog: Bundle = {
        if let resources = Bundle.main.resourceURL,
           let shipped = Bundle(url: resources.appendingPathComponent("CINELIST_CineCore.bundle")) { return shipped }
        return .module
    }()

    private static let translations = Dictionary(uniqueKeysWithValues: allCases.map { language in
        let folder = catalog.url(forResource: language.rawValue, withExtension: "lproj")
        return (language, folder.flatMap(Bundle.init(url:)) ?? catalog)
    })

    fileprivate var bundle: Bundle { Self.translations[self] ?? Self.catalog }
}

public func localized(_ key: String.LocalizationValue, language: InterfaceLanguage = .current) -> String {
    String(localized: key, bundle: language.bundle, locale: language.locale)
}

/// Translates names already stored in the database for built-in items.
public func localizedValue(_ key: String, language: InterfaceLanguage = .current) -> String {
    language.bundle.localizedString(forKey: key, value: key, table: nil)
}

func localizedMilestoneTitle(_ title: String, language: InterfaceLanguage) -> String {
    guard language == .english else { return title }
    guard let separator = title.range(of: " · ", options: .backwards) else {
        return localizedValue(title, language: language)
    }
    let name = localizedValue(String(title[..<separator.lowerBound]), language: language)
    return name + title[separator.lowerBound...]
}
