import Foundation
import SwiftData

/// A card in the collection or the lists, and any other copies of it that are shown together with it.
struct CollectionCardStack: Identifiable {
    let card: CollectionCard
    /// Includes `card`.
    var copies: [CollectionCard]

    init(_ card: CollectionCard) {
        self.card = card
        copies = [card]
    }

    /// Has the copies that were added last first.
    private init(copies: [CollectionCard]) {
        self.copies = copies.sorted { first, second in
            let dates = (first.dateAdded ?? .distantPast, second.dateAdded ?? .distantPast)
            return dates.0 == dates.1 ? first.uuid.uuidString > second.uuid.uuidString : dates.0 > dates.1
        }
        // The oldest one, so that adding more doesn't change the stack's ID.
        card = self.copies[self.copies.count - 1]
    }

    /// Puts copies of the same card together if they're also in the same place, where the first of them is.
    static func stacks(of cards: [CollectionCard]) -> [CollectionCardStack] {
        var groups: [[CollectionCard]] = []
        /// The groups with each card, one for every place.
        var indices: [CollectionCard.CopyID: [Int]] = [:]
        for card in cards {
            guard let id = card.copyID else {
                groups.append([card])
                continue
            }
            if let index = indices[id]?.first(where: { groups[$0][0].place == card.place }) {
                groups[index].append(card)
            } else {
                indices[id, default: []].append(groups.count)
                groups.append([card])
            }
        }
        return groups.map { CollectionCardStack(copies: $0) }
    }

    /// Puts copies of the same card together if they're also in the same place. Sorted by the names of the places.
    static func stacksByPlace(of cards: [CollectionCard]) -> [CollectionCardStack] {
        Dictionary(grouping: cards, by: \.place)
            .values
            .flatMap { stacks(of: $0) }
            .sorted { first, second in
                let names = [first, second].map { $0.card.place.name }
                let order = names[0].localizedStandardCompare(names[1])
                // Keeps the ones in places with the same name in the same order.
                return order == .orderedSame
                    ? first.id.uuidString < second.id.uuidString
                    : order == .orderedAscending
            }
    }

    /// The copies with `copyID` in each place of a library.
    static func stacks(
        matching copyID: CollectionCard.CopyID,
        in library: CardLibrary,
        among cards: [CollectionCard]
    ) -> [CollectionCardStack] {
        stacksByPlace(of: cards.filter { $0.copyID == copyID && $0.library == library })
    }

    var id: UUID { card.uuid }

    var quantity: Int { copies.reduce(0) { $0 + $1.quantity } }

    var isInOneLanguage: Bool { copies.allSatisfy { $0.language == card.language } }

    /// The same for every copy.
    var isFavorite: Bool { copies.contains(where: \.isFavorite) }

    /// Every copy.
    var items: CollectionItems {
        CollectionItems(copies: copies.map { CollectionItems.Copies(card: $0, quantity: $0.quantity) })
    }

    /// Every copy of the card in the same place, including ones that aren't part of this stack.
    var withAllCopiesInPlace: CollectionCardStack {
        guard let copyID = card.copyID,
              let printings = try? card.modelContext?.fetch(
                  FetchDescriptor(predicate: CollectionCard.isPrinting(withID: copyID.printingID))
              )
        else { return self }
        let copies = printings.filter { $0.copyID == copyID && $0.place == card.place }
        return copies.isEmpty ? self : CollectionCardStack(copies: copies)
    }

    /// How many copies to take of each card to get `quantity` in total, starting with the first ones.
    func quantities(upTo quantity: Int) -> [CollectionCard.ID: Int] {
        var remaining = quantity
        var quantities: [CollectionCard.ID: Int] = [:]
        for card in copies where remaining > 0 {
            quantities[card.id] = min(card.quantity, remaining)
            remaining -= card.quantity
        }
        return quantities
    }

    /// Changes how many copies there are in total, and returns the cards that are left. They keep the date that they were
    /// added. Only the ones that were added last become more or fewer.
    @discardableResult
    func setQuantity(_ newQuantity: Int, in context: ModelContext) -> [CollectionCard] {
        let addedQuantity = newQuantity - quantity
        let removedQuantities = quantities(upTo: max(-addedQuantity, 0))
        copies.first?.quantity += max(addedQuantity, 0)
        return copies.filter { copy in
            let removedQuantity = removedQuantities[copy.id] ?? 0
            guard removedQuantity < copy.quantity else {
                context.delete(copy)
                return false
            }
            copy.quantity -= removedQuantity
            return true
        }
    }

    /// Makes every copy in the same library a favorite, or none of them, even the ones in other places.
    func setFavorite(_ isFavorite: Bool, in context: ModelContext) {
        for copy in copies {
            // The others are usually done along with the first one.
            if copy.isFavorite != isFavorite {
                copy.setFavorite(isFavorite, in: context)
            }
        }
        // Autosaving can take a while. If this fails, it still tries again.
        try? context.save()
    }

    /// The quantity should only show in the place where the copies are kept.
    func details(with prices: CardPrices, showsQuantity: Bool = false) -> GradedCardDetails {
        GradedCardDetails(
            setCode: card.setCode,
            setName: card.setName,
            collectorNumber: card.collectorNumber,
            caseFinish: card.finish,
            prices: [
                GradedCardDetails.FinishPrice(
                    finish: card.finish == .regular ? nil : card.finish.name(with: card.foilTreatment),
                    price: prices.price(of: card)
                ),
            ],
            language: isInOneLanguage ? card.language : nil,
            quantity: showsQuantity ? quantity : 1
        )
    }

    func largeCardItem(with prices: CardPrices, showsQuantity: Bool = false) -> LargeCardItem {
        LargeCardItem(
            id: id,
            name: card.printedName,
            url: card.imageURL,
            largeURL: card.largeImageURL,
            back: card.back,
            details: details(with: prices, showsQuantity: showsQuantity),
            variantDetails: GradedCardDetails(variantOf: card, prices: prices.prices(ofVariant: card)),
            summary: CardSummary(of: card)
        )
    }
}
