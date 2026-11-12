import Foundation

/// UI language. `system` follows the Mac's preferred languages; the others override it at runtime.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, en, ptBR = "pt-BR", es
    var id: String { rawValue }
    var label: String {
        switch self {
        case .system: L("System")
        case .en: "English"
        case .ptBR: "Português (Brasil)"
        case .es: "Español"
        }
    }
}

/// Strings live in Support/Localization/<code>.lproj/Localizable.strings, keyed by the English text.
/// English has no table: a missing key falls back to the key itself.
enum L10n {
    static let supported = ["en", "pt-BR", "es"]
    private static let lock = NSLock()
    private static var cached: (code: String, bundle: Bundle?)?

    /// Resolved language code, e.g. "pt-BR".
    static var code: String {
        let pick = UserDefaults.standard.string(forKey: "language") ?? AppLanguage.system.rawValue
        if pick != AppLanguage.system.rawValue, supported.contains(pick) { return pick }
        return Bundle.preferredLocalizations(from: supported, forPreferences: Locale.preferredLanguages).first ?? "en"
    }

    static var locale: Locale { Locale(identifier: code) }

    static var bundle: Bundle? {
        let code = self.code
        lock.lock(); defer { lock.unlock() }
        if let c = cached, c.code == code { return c.bundle }
        let b = Bundle.main.path(forResource: code, ofType: "lproj").flatMap(Bundle.init(path:))
        cached = (code, b)
        return b
    }
}

/// Localized string for an English key, formatted with the current locale.
func L(_ key: String, _ args: CVarArg...) -> String {
    let text = L10n.bundle?.localizedString(forKey: key, value: key, table: nil) ?? key
    return args.isEmpty ? text : String(format: text, locale: L10n.locale, arguments: args)
}
