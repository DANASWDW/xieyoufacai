import Foundation

enum ProjectLocale: String, CaseIterable {
    case english = "en"
    case traditionalChinese = "zh-Hant"
    case simplifiedChinese = "zh-Hans"

    var nativeName: String {
        switch self {
        case .english: return "English"
        case .traditionalChinese: return "繁體中文"
        case .simplifiedChinese: return "简体中文"
        }
    }

    static func preferred(_ languages: [String]) -> Self {
        for raw in languages {
            let code=raw.lowercased().replacingOccurrences(of:"_",with:"-")
            if code.hasPrefix("zh-hant") || ["zh-tw","zh-hk","zh-mo"].contains(code) { return .traditionalChinese }
            if code == "zh" || code.hasPrefix("zh-") { return .simplifiedChinese }
            if code=="en" || code.hasPrefix("en-") { return .english }
        }
        return .english
    }

    func text(_ english: String, _ traditional: String, _ simplified: String) -> String {
        switch self {
        case .english: return english
        case .traditionalChinese: return traditional
        case .simplifiedChinese: return simplified
        }
    }
}
