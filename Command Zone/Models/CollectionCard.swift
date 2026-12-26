import Foundation
import SwiftData

/// Copies of one printing that the user owns, all kept in the same place.
///
/// Has the same CloudKit limits as `CollectionNode`.
@Model
final class CollectionCard: CardEntry {
    var uuid: UUID = UUID()
    /// `nil` at the top level of the collection.
    var container: CollectionNode?
    var quantity: Int = 1

    /// Scryfall's ID for the printing.
    var printingID: UUID?
    /// Shared by every printing of the same card.
    var oracleID: UUID?
    /// The raw value of `finish`.
    var finishName: String = CardFinish.regular.rawValue
    /// The raw value of `foilTreatment`. Empty if the printing uses the usual foil.
    var foilTreatmentName: String?
    /// The code of `language`.
    var languageCode: String = CardLanguage.english.code

    // Copied from Scryfall, to show and sort cards without loading them.
    var name: String = ""
    var printedName: String = ""
    var setCode: String = ""
    var setName: String = ""
    var collectorNumber: String = ""
    var imageURL: URL?
    /// A sharper version of the image at `imageURL`.
    var largeImageURL: URL?
    /// Just the artwork.
    var artURL: URL?

    init(
        card: ScryfallClient.CardResult,
        finish: CardFinish,
        language: CardLanguage,
        quantity: Int
    ) {
        self.quantity = quantity
        printingID = card.id
        oracleID = card.oracleID
        finishName = finish.rawValue
        languageCode = language.code
        name = card.name
        printedName = card.printedName
        setCode = card.setCode
        setName = card.setName
        collectorNumber = card.collectorNumber
        updateDetails(from: card)
    }

    /// More copies of the same card, to keep in another place.
    private init(copying card: CollectionCard, quantity: Int) {
        self.quantity = quantity
        printingID = card.printingID
        oracleID = card.oracleID
        finishName = card.finishName
        foilTreatmentName = card.foilTreatmentName
        languageCode = card.languageCode
        name = card.name
        printedName = card.printedName
        setCode = card.setCode
        setName = card.setName
        collectorNumber = card.collectorNumber
        imageURL = card.imageURL
        largeImageURL = card.largeImageURL
        artURL = card.artURL
    }

    /// Matches the cards directly inside `node`, or at the top level if it's `nil`.
    static func isInside(_ node: CollectionNode?) -> Predicate<CollectionCard> {
        guard let nodeID = node?.uuid else {
            return #Predicate { $0.container == nil }
        }
        return #Predicate { $0.container?.uuid == nodeID }
    }

    /// Adds copies of a card to `node`, or to the top level if it's `nil`. Raises the quantity if the same
    /// one is already there.
    static func add(
        _ card: ScryfallClient.CardResult,
        finish: CardFinish,
        language: CardLanguage,
        quantity: Int,
        to node: CollectionNode?,
        in context: ModelContext
    ) -> CollectionCard {
        let newCard = CollectionCard(
            card: card,
            finish: finish,
            language: language,
            quantity: quantity
        )
        if let match = newCard.match(in: node, context: context) {
            match.quantity += quantity
            return match
        }
        context.insert(newCard)
        newCard.container = node
        return newCard
    }

    /// Moves some of the copies to `node`, or to the top level if it's `nil`. Joins them with the same card
    /// if it's already there.
    func move(_ movedQuantity: Int, to node: CollectionNode?, in context: ModelContext) {
        guard container != node else { return }
        if let match = match(in: node, context: context) {
            match.quantity += movedQuantity
        } else if movedQuantity < quantity {
            let newCard = CollectionCard(copying: self, quantity: movedQuantity)
            context.insert(newCard)
            newCard.container = node
        } else {
            container = node
            return
        }
        remove(movedQuantity, in: context)
    }

    /// Deletes some of the copies, or the card if there are none left.
    func remove(_ removedQuantity: Int, in context: ModelContext) {
        if removedQuantity < quantity {
            quantity -= removedQuantity
        } else {
            context.delete(self)
        }
    }

    /// The same card directly inside `node`, or at the top level if it's `nil`.
    private func match(in node: CollectionNode?, context: ModelContext) -> CollectionCard? {
        guard let printingID else { return nil }
        let printings = try? context.fetch(
            FetchDescriptor<CollectionCard>(predicate: #Predicate { $0.printingID == printingID })
        )
        return printings?.first {
            $0.container == node && $0.finish == finish && $0.language == language
        }
    }

    /// Whether it was saved by an older version of the app that didn't know about every image or the foil.
    var isMissingDetails: Bool { largeImageURL == nil || artURL == nil || foilTreatmentName == nil }

    func updateDetails(from card: ScryfallClient.CardResult) {
        foilTreatmentName = card.foilTreatment?.rawValue ?? ""
        let images = card.faces.first?.images
        imageURL = images?.normal
        largeImageURL = images?.large
        artURL = images?.artCrop
    }

    var finish: CardFinish { CardFinish(rawValue: finishName) ?? .regular }
    /// What kind of foil the printing's foil finish is, unless it's the usual one.
    var foilTreatment: FoilTreatment? { foilTreatmentName.flatMap(FoilTreatment.init(rawValue:)) }
    var language: CardLanguage { CardLanguage(code: languageCode) }
}
