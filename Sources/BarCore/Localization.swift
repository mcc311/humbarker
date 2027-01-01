import Foundation

/// Finds the translated text. Keys are the Traditional Chinese text, translations are in lang/<language>.lproj/Localizable.strings.
/// Where one Chinese text needs two translations, the second key ends in # and a word.
public enum Localization {
    public static let names = [("zh-Hant", "繁體中文"), ("zh-Hans", "简体中文"), ("en", "English"), ("ja", "日本語"), ("ko", "한국어"), ("es", "Español"),
                               ("fr", "Français"), ("de", "Deutsch"), ("it", "Italiano"), ("pt-BR", "Português (Brasil)"), ("ru", "Русский")]
    private static let setting = "language"

    /// Empty follows the system.
    public static var language: String {
        get { UserDefaults.standard.string(forKey: setting) ?? "" }
        set { UserDefaults.standard.set(newValue.isEmpty ? nil : newValue, forKey: setting) }
    }

    static func text(_ key: String) -> String {
        let language = language
        let chosen = language.isEmpty ? nil : Bundle.main.path(forResource: language, ofType: "lproj").flatMap(Bundle.init(path:))
        return (chosen ?? .main).localizedString(forKey: key, value: nil, table: nil)
    }
}

public func L(_ key: String, _ values: Any...) -> String {
    let text = Localization.text(key)
    return values.isEmpty ? text : String(format: text, arguments: values.map { "\($0)" as NSString })
}
