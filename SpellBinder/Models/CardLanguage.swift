import Foundation

/// A language that cards are printed in.
nonisolated struct CardLanguage: Hashable, Sendable {
    static let english = CardLanguage(code: "en")

    /// Scryfall's code for the language, which isn't always the standard one.
    let code: String

    /// The language's name in the user's own language.
    var name: String {
        switch code {
        // These have no standard two-letter code, so the system might not know them.
        case "ph": "Phyrexian"
        case "qya": "Quenya"
        default: Locale.current.localizedString(forIdentifier: standardCode) ?? code.uppercased()
        }
    }

    /// The code that's printed on the cards themselves, in capital letters. It isn't always the same as `code`.
    var printedCode: String {
        switch code {
        case "es": "SP"
        case "ja": "JP"
        case "ko": "KR"
        case "zhs": "CS"
        case "zht": "CT"
        case "grc": "AG"
        case "tlh": "KL"
        default: code.uppercased()
        }
    }

    private var standardCode: String {
        switch code {
        case "zhs": "zh-Hans"
        case "zht": "zh-Hant"
        default: code
        }
    }
}
