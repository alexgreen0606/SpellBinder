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
        updateImages(from: card)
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
        let printingID = card.id
        let printings = try? context.fetch(
            FetchDescriptor<CollectionCard>(predicate: #Predicate { $0.printingID == printingID })
        )
        let match = printings?.first {
            $0.container == node && $0.finish == finish && $0.language == language
        }
        if let match {
            match.quantity += quantity
            return match
        }

        let newCard = CollectionCard(
            card: card,
            finish: finish,
            language: language,
            quantity: quantity
        )
        context.insert(newCard)
        newCard.container = node
        return newCard
    }

    /// Whether it was saved by an older version of the app that didn't know about every image.
    var isMissingImages: Bool { largeImageURL == nil || artURL == nil }

    func updateImages(from card: ScryfallClient.CardResult) {
        let images = card.faces.first?.images
        imageURL = images?.normal
        largeImageURL = images?.large
        artURL = images?.artCrop
    }

    var finish: CardFinish { CardFinish(rawValue: finishName) ?? .regular }
    var language: CardLanguage { CardLanguage(code: languageCode) }
}
