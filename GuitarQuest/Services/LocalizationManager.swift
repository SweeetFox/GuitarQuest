import SwiftUI
import Observation

enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case english = "en"
    case russian = "ru"

    var id: String { rawValue }
    var locale: Locale { Locale(identifier: rawValue) }

    /// Always shown in its own language.
    var nativeName: String {
        switch self {
        case .english: "English"
        case .russian: "Русский"
        }
    }

    var flag: String {
        switch self {
        case .english: "🇬🇧"
        case .russian: "🇷🇺"
        }
    }
}

/// Instant in-app language switching on top of String Catalogs.
///
/// Xcode compiles `Localizable.xcstrings` into `en.lproj` / `ru.lproj` inside the app bundle.
/// We resolve strings against the selected `.lproj` sub-bundle, so switching does not require
/// an app restart and is independent of the system language. Because this class is `@Observable`,
/// every view that called `t(_:)` re-renders when `language` changes.
@MainActor
@Observable
final class LocalizationManager {
    private static let storageKey = "app.language"

    private(set) var language: AppLanguage
    private(set) var bundle: Bundle

    init(language: AppLanguage? = nil) {
        let stored = UserDefaults.standard.string(forKey: Self.storageKey).flatMap(AppLanguage.init(rawValue:))
        let initial = language ?? stored ?? Self.systemDefault
        self.language = initial
        self.bundle = Self.bundle(for: initial)
    }

    /// Instantly switches the UI language and persists the choice.
    func setLanguage(_ newValue: AppLanguage) {
        guard newValue != language else { return }
        bundle = Self.bundle(for: newValue)
        language = newValue
        UserDefaults.standard.set(newValue.rawValue, forKey: Self.storageKey)
    }

    var locale: Locale { language.locale }

    /// Supports interpolation & plurals: `loc.t("streak.days \(count)")` → key "streak.days %lld".
    func t(_ value: String.LocalizationValue) -> String {
        String(localized: value, bundle: bundle, locale: language.locale)
    }

    /// For keys stored in data (e.g. `Lesson.titleKey`).
    func t(key: String) -> String {
        String(localized: String.LocalizationValue(key), bundle: bundle, locale: language.locale)
    }

    private static var systemDefault: AppLanguage {
        Locale.preferredLanguages.first?.hasPrefix("ru") == true ? .russian : .english
    }

    private static func bundle(for language: AppLanguage) -> Bundle {
        guard let path = Bundle.main.path(forResource: language.rawValue, ofType: "lproj"),
              let bundle = Bundle(path: path) else { return .main }
        return bundle
    }
}
