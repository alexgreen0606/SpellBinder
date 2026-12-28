import Foundation

/// What the label and badge of a graded card say.
struct GradedCardDetails {
    let setCode: String
    let setName: String
    let collectorNumber: String
    /// The name of the card's finish.
    let treatment: LocalizedStringResource
    /// What one copy is worth in US dollars, if anyone knows.
    let price: Decimal?
    /// `nil` if the copies are in different languages.
    let language: CardLanguage?
    /// Only for cards that are shown in the place where they're kept. There's no badge if it's 1.
    var quantity = 1
}

extension GradedCardDetails {
    /// Uses the printing's default finish and its own language for the ones that are `nil`.
    init(
        of card: ScryfallClient.CardResult,
        finish: CardFinish? = nil,
        language: CardLanguage? = nil
    ) {
        let finish = finish ?? card.defaultFinish
        self.init(
            setCode: card.setCode,
            setName: card.setName,
            collectorNumber: card.collectorNumber,
            treatment: card.name(of: finish),
            price: card.prices[finish],
            language: language ?? card.language
        )
    }
}
