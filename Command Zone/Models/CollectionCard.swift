import Foundation
import SwiftData

/// Copies of one printing that the user owns, all kept in the same place and added at the same time.
///
/// Adding more of the same card makes another one of these, which `CollectionCardStack` shows together with
/// the others.
///
/// Has the same CloudKit limits as `CollectionNode`.
@Model
final class CollectionCard: CardEntry {
    var uuid: UUID = UUID()
    /// `nil` at the top level of the collection.
    var container: CollectionNode?
    var quantity: Int = 1
    /// When it was added to the collection. Stays the same when it's moved. `nil` if that was before the app
    /// kept track of this.
    var dateAdded: Date?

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
    /// When the printing came out, like `2018-06-08`.
    var releaseDate: String?
    /// The raw value of a `CardRarity`, or one that only a newer version of the app knows.
    var rarityName: String?
    var manaValue: Double?
    /// The letters of the card's colors, like `WU`. Empty if it's colorless.
    var colorCodes: String?
    var imageURL: URL?
    /// A sharper version of the image at `imageURL`.
    var largeImageURL: URL?
    /// Just the artwork.
    var artURL: URL?
    /// Whether the back has images of its own. `nil` if that isn't known yet.
    var hasBackImages: Bool?
    /// Like `imageURL`, but for the back.
    var backImageURL: URL?
    var largeBackImageURL: URL?

    init(
        card: ScryfallClient.CardResult,
        finish: CardFinish,
        language: CardLanguage,
        quantity: Int,
        dateAdded: Date = .now
    ) {
        self.quantity = quantity
        self.dateAdded = dateAdded
        setPrinting(card, finish: finish, language: language)
    }

    /// More copies of the same card, to keep in another place.
    private init(copying card: CollectionCard, quantity: Int) {
        self.quantity = quantity
        dateAdded = card.dateAdded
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
        releaseDate = card.releaseDate
        rarityName = card.rarityName
        manaValue = card.manaValue
        colorCodes = card.colorCodes
        imageURL = card.imageURL
        largeImageURL = card.largeImageURL
        artURL = card.artURL
        hasBackImages = card.hasBackImages
        backImageURL = card.backImageURL
        largeBackImageURL = card.largeBackImageURL
    }

    /// Matches the cards directly inside `node`, or at the top level if it's `nil`.
    static func isInside(_ node: CollectionNode?) -> Predicate<CollectionCard> {
        guard let nodeID = node?.uuid else {
            return #Predicate { $0.container == nil }
        }
        return #Predicate { $0.container?.uuid == nodeID }
    }

    /// Matches every printing of the card with this Scryfall ID, or nothing if it's `nil`.
    static func isPrinting(of oracleID: UUID?) -> Predicate<CollectionCard> {
        guard let oracleID else { return .false }
        return #Predicate { $0.oracleID == oracleID }
    }

    /// Adds copies of a card to `node`, or to the top level if it's `nil`.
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
        context.insert(newCard)
        newCard.container = node
        return newCard
    }

    /// Moves some of the copies to `node`, or to the top level if it's `nil`. Joins them with any that were
    /// added at the same time and are already there.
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

    /// The same card from the same time directly inside `node`, or at the top level if it's `nil`.
    private func match(in node: CollectionNode?, context: ModelContext) -> CollectionCard? {
        guard let printingID, let copyID else { return nil }
        let printings = try? context.fetch(
            FetchDescriptor<CollectionCard>(predicate: #Predicate { $0.printingID == printingID })
        )
        return printings?.first {
            $0.container == node && $0.copyID == copyID && $0.dateAdded == dateAdded
        }
    }

    /// Whether it was saved by an older version of the app that didn't know about every detail.
    var isMissingDetails: Bool {
        largeImageURL == nil || artURL == nil || foilTreatmentName == nil || rarityName == nil || hasBackImages == nil
    }

    /// Turns every copy into another printing, finish, or language.
    func setPrinting(_ card: ScryfallClient.CardResult, finish: CardFinish, language: CardLanguage) {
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

    func updateDetails(from card: ScryfallClient.CardResult) {
        foilTreatmentName = card.foilTreatment?.rawValue ?? ""
        releaseDate = card.releaseDate
        rarityName = card.rarityName
        manaValue = card.manaValue
        colorCodes = card.colorCodes
        let images = card.images
        imageURL = images?.normal
        largeImageURL = images?.large
        artURL = images?.artCrop
        hasBackImages = card.backImages != nil
        backImageURL = card.backImages?.normal
        largeBackImageURL = card.backImages?.large
    }

    /// The same for cards that only differ in where they are and when they were added.
    struct CopyID: Hashable {
        let printingID: UUID
        let finish: CardFinish
        let language: CardLanguage
    }

    /// `nil` if it's unknown which printing it is.
    var copyID: CopyID? {
        printingID.map { CopyID(printingID: $0, finish: finish, language: language) }
    }

    var finish: CardFinish { CardFinish(rawValue: finishName) ?? .regular }
    /// What kind of foil the printing's foil finish is, unless it's the usual one.
    var foilTreatment: FoilTreatment? { foilTreatmentName.flatMap(FoilTreatment.init(rawValue:)) }
    var language: CardLanguage { CardLanguage(code: languageCode) }
}
