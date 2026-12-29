import Foundation

/// What the label and badge of a graded card say.
///
/// There are three ways to show a card, depending on what it stands for:
/// - A real copy, like in the collection, is in a case with its own finish, value, and language. See `init(copyOf:)`.
/// - A variant that a copy could be of, like in a set, is in a case with the values of all its finishes. See
///   `init(variant:)`.
/// - A card in general, no matter which variant, like in search results, is just the card. It has no case, so there are no
///   details either.
struct GradedCardDetails {
    /// What a copy is worth, or a variant in one of its finishes. Each has a line in the label.
    struct FinishPrice {
        /// `nil` for a copy in the regular finish. A variant says that too, because it can have several.
        let finish: LocalizedStringResource?
        /// In US dollars. `nil` if nobody knows.
        let price: Decimal?
    }

    let setCode: String
    let setName: String
    let collectorNumber: String
    /// What the case looks like. For a variant, it's only foil if there's no regular finish.
    let caseFinish: CardFinish
    /// Just one for a copy. Never empty.
    let prices: [FinishPrice]
    /// `nil` for a variant, or if there are several copies in different languages.
    var language: CardLanguage?
    /// Only for cards that are shown in the place where they're kept. There's no badge if it's 1.
    var quantity = 1
    /// How many prices the small label has room for. The ones next to it need the same, or the cards wouldn't line up.
    var labelLineCount = 1
}

extension GradedCardDetails {
    init(copyOf card: ScryfallClient.CardResult, finish: CardFinish, language: CardLanguage) {
        self.init(
            setCode: card.setCode,
            setName: card.setName,
            collectorNumber: card.collectorNumber,
            caseFinish: finish,
            prices: [
                FinishPrice(finish: finish == .regular ? nil : card.name(of: finish), price: card.prices[finish]),
            ],
            language: language
        )
    }

    init(variant card: ScryfallClient.CardResult) {
        self.init(
            variant: card.setCode,
            setName: card.setName,
            collectorNumber: card.collectorNumber,
            finishes: card.finishes,
            prices: card.prices,
            foilTreatment: card.foilTreatment
        )
    }

    /// The variant that the user's own card is a copy of, as far as that's known without loading it.
    init(variantOf card: CollectionCard, prices: [CardFinish: Decimal]) {
        self.init(
            variant: card.setCode,
            setName: card.setName,
            collectorNumber: card.collectorNumber,
            finishes: CardFinish.allCases.filter { $0 == card.finish || prices[$0] != nil },
            prices: prices,
            foilTreatment: card.foilTreatment
        )
    }

    private init(
        variant setCode: String,
        setName: String,
        collectorNumber: String,
        finishes: [CardFinish],
        prices: [CardFinish: Decimal],
        foilTreatment: FoilTreatment?
    ) {
        self.init(
            setCode: setCode,
            setName: setName,
            collectorNumber: collectorNumber,
            caseFinish: finishes.contains(.regular) ? .regular : finishes.first ?? .regular,
            prices: (finishes.isEmpty ? [.regular] : CardFinish.allCases.filter(finishes.contains)).map { finish in
                FinishPrice(finish: finish.name(with: foilTreatment), price: prices[finish])
            }
        )
        labelLineCount = self.prices.count
    }
}
