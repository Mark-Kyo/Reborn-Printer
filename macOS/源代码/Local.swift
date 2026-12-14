import Foundation

enum AppLanguage: String, CaseIterable {
    case system, en, zh
    var chinese: Bool {
        switch self {
        case .zh: return true
        case .en: return false
        case .system: return (Bundle.main.preferredLocalizations.first ?? Locale.preferredLanguages.first ?? "en").hasPrefix("zh")
        }
    }
}

func tr(_ zh: String, _ en: String) -> String {
    let preference = UserDefaults.standard.string(forKey:"uiLanguage") ?? "system"
    return (AppLanguage(rawValue:preference) ?? .system).chinese ? zh : en
}
