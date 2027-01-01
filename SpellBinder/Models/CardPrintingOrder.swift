import Foundation

/// The order that a card's printings are in everywhere: newest first. The ones that came out together are sorted by their set's
/// name, then by number.
nonisolated struct CardPrintingOrder: Comparable {
    /// Like `2018-06-08`.
    let releaseDate: String
    let setName: String
    let collectorNumber: String

    static func < (first: CardPrintingOrder, second: CardPrintingOrder) -> Bool {
        guard first.releaseDate == second.releaseDate else { return first.releaseDate > second.releaseDate }
        let order = first.setName.localizedStandardCompare(second.setName)
        guard order == .orderedSame else { return order == .orderedAscending }
        return first.collectorNumber.localizedStandardCompare(second.collectorNumber) == .orderedAscending
    }
}

extension ScryfallClient.CardResult {
    var printingOrder: CardPrintingOrder {
        CardPrintingOrder(releaseDate: releaseDate, setName: setName, collectorNumber: collectorNumber)
    }
}

extension LargeCardItem {
    var printingOrder: CardPrintingOrder {
        CardPrintingOrder(
            releaseDate: summary.releaseDate ?? "",
            setName: details.setName,
            collectorNumber: details.collectorNumber
        )
    }
}
