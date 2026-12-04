import Foundation
import Observation

/// AppLanguage.kt: the language chosen in Settings.
enum AppLanguage: String, CaseIterable {
    case system
    case turkish = "tr"
    case english = "en"
}

/// I18n.kt: Turkish strings are keys; the English values live in the Android en.json resource.
enum I18n {
    static let defaultsKey = "app_language"

    private static let dictionary: [String: String] = {
        guard let url = Bundle.main.url(forResource: "en", withExtension: "json")
                ?? Bundle.main.url(forResource: "en", withExtension: "json", subdirectory: "i18n"),
              let data = try? Data(contentsOf: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: String] else {
            return [:]
        }
        return json
    }()

    static var selected: AppLanguage {
        let raw = UserDefaults.standard.string(forKey: defaultsKey)
        return AppLanguage(rawValue: raw ?? "") ?? .system
    }

    /// The phone's first preferred language decides "system"; anything other than Turkish is English.
    /// This mirrors Android's phoneLanguage() != "tr".
    static var isEnglish: Bool {
        switch selected {
        case .english: return true
        case .turkish: return false
        case .system:
            guard let first = Locale.preferredLanguages.first else { return false }
            return !first.hasPrefix("tr")
        }
    }

    static var locale: Locale {
        Locale(identifier: isEnglish ? "en_US" : "tr_TR")
    }

    /// iOS-only texts live in the String Catalog (Resources/Strings.xcstrings, Turkish keys); read from its English
    /// table whatever language the bundle itself runs in.
    private static let catalogEnglish: Bundle? = Bundle.main.path(forResource: "en", ofType: "lproj").flatMap(Bundle.init(path:))

    static func translate(_ tr: String) -> String {
        guard isEnglish else { return tr }
        if let english = dictionary[tr] { return english }
        return catalogEnglish?.localizedString(forKey: tr, value: tr, table: "Strings") ?? tr
    }
}

/// Global translator for Turkish keys; the variadic overload fills {0}, {1}, ...
func t(_ tr: String) -> String {
    I18n.translate(tr)
}

func t(_ tr: String, _ args: Any...) -> String {
    var out = I18n.translate(tr)
    for (index, arg) in args.enumerated() {
        out = out.replacingOccurrences(of: "{\(index)}", with: "\(arg)")
    }
    return out
}

/// Context-sensitive translation: looks up "context:tr" first, then falls back to the plain key.
func tIn(_ context: String, _ tr: String) -> String {
    let key = "\(context):\(tr)"
    let translated = I18n.translate(key)
    return translated == key ? t(tr) : translated
}

/// Runtime language choice. Changing it persists the choice and bumps revision so the app root rebuilds.
@MainActor
@Observable
final class LanguageSettings {
    static let shared = LanguageSettings()

    private(set) var choice: AppLanguage
    private(set) var revision = 0

    init() {
        let raw = UserDefaults.standard.string(forKey: I18n.defaultsKey)
        choice = AppLanguage(rawValue: raw ?? "") ?? .system
        if choice != .system { Self.applyBundleLanguage(choice) }
    }

    var currentLabel: String {
        switch choice {
        case .system: return t("Sistem")
        case .turkish: return t("Türkçe")
        case .english: return "English"
        }
    }

    func set(_ language: AppLanguage) {
        choice = language
        UserDefaults.standard.set(language.rawValue, forKey: I18n.defaultsKey)
        Self.applyBundleLanguage(language)
        revision &+= 1
    }

    /// Apple's own UI (Look Around's badge, the Maps logo) follows the bundle language, read at the next launch.
    private static func applyBundleLanguage(_ language: AppLanguage) {
        switch language {
        case .system: UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        case .turkish: UserDefaults.standard.set(["tr"], forKey: "AppleLanguages")
        case .english: UserDefaults.standard.set(["en"], forKey: "AppleLanguages")
        }
    }
}

/// "1 kart" / "{0} kart": Turkish has no plural, English does ("1 card", "3 cards").
func cardCountText(_ count: Int) -> String {
    count == 1 ? t("1 kart") : t("{0} kart", count)
}
