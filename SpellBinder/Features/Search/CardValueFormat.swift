import Foundation

/// Shows what a card, or everything in a node, is worth in as little space as possible: $0.35, $5, $132, or $1.25K.
nonisolated struct CardValueFormat: FormatStyle {
    var locale = Locale.autoupdatingCurrent

    func format(_ value: Decimal) -> String {
        let style = Decimal.FormatStyle.Currency(code: "USD", locale: locale)
        let roundedValue = value.rounded()
        if roundedValue >= 1000 {
            return max(value, 1000)
                .formatted(style.notation(.compactName).precision(.fractionLength(0...2)))
        }
        let isWhole = value >= 100 || value == roundedValue
        return value.formatted(style.precision(.fractionLength(isWhole ? 0 : 2)))
    }

    func locale(_ locale: Locale) -> CardValueFormat {
        CardValueFormat(locale: locale)
    }
}

nonisolated extension FormatStyle where Self == CardValueFormat {
    static var cardValue: CardValueFormat { CardValueFormat() }
}

nonisolated private extension Decimal {
    func rounded() -> Decimal {
        var value = self
        var result = Decimal()
        NSDecimalRound(&result, &value, 0, .plain)
        return result
    }
}
