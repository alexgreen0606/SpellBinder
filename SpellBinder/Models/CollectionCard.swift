import Foundation
import SwiftData

/// Copies of one printing in the collection or the lists, all kept in the same place and added at the same time.
///
/// Adding more of the same card makes another one of these, which `CollectionCardStack` shows together with
/// the others.
///
/// Has the same CloudKit limits as `CollectionNode`.
@Model
final class CollectionCard: CardEntry {
    var uuid: UUID = UUID()
    /// The raw value of `library`. Set `place` instead.
    private(set) var libraryName: String = CardLibrary.collection.rawValue
    /// `nil` at the top level. Set `place` instead.
    var container: CollectionNode?
    var quantity: Int = 1
    /// When it was added. Stays the same when it's moved. `nil` if that was before the app
    /// kept track of this.
    var dateAdded: Date?
    /// Whether it's among the favorites at the top of the collection, or the grails at the top of the lists.
    ///
    /// Always the same for every copy with the same `copyID` in a library, no matter where they are. Use `setFavorite` to change it,
    /// and `shareFavorites` after adding, moving, or changing cards.
    var isFavorite: Bool = false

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
    /// `nil` for cards without any. Counts anything that isn't a number, like `*`, as zero.
    var power: Double?
    var toughness: Double?
    /// Empty if nobody knows.
    var artist: String?
    var imageURL: URL?
    /// A sharper version of the image at `imageURL`.
    var largeImageURL: URL?
    /// Just the artwork.
    var artURL: URL?
    /// Whether the back has images of its own.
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
        isFavorite = card.isFavorite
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
        power = card.power
        toughness = card.toughness
        artist = card.artist
        imageURL = card.imageURL
        largeImageURL = card.largeImageURL
        artURL = card.artURL
        hasBackImages = card.hasBackImages
        backImageURL = card.backImageURL
        largeBackImageURL = card.largeBackImageURL
    }

    var library: CardLibrary { CardLibrary(rawValue: libraryName) ?? .collection }

    /// Where the card is kept. Insert it into a context before changing this.
    var place: CardPlace {
        get { CardPlace(container, in: library) }
        set {
            libraryName = newValue.library.rawValue
            container = newValue.node
        }
    }

    /// Matches the cards directly at `place`.
    static func isDirectly(at place: CardPlace) -> Predicate<CollectionCard> {
        guard let nodeID = place.node?.uuid else {
            let libraryName = place.library.rawValue
            return #Predicate { $0.container == nil && $0.libraryName == libraryName }
        }
        return #Predicate { $0.container?.uuid == nodeID }
    }

    /// Matches every card in a library, no matter where in it.
    static func isAnywhere(in library: CardLibrary) -> Predicate<CollectionCard> {
        let libraryName = library.rawValue
        return #Predicate { $0.libraryName == libraryName }
    }

    /// Matches every printing in a library of the card with this Scryfall ID, or nothing if it's `nil`.
    static func isPrinting(of oracleID: UUID?, in library: CardLibrary) -> Predicate<CollectionCard> {
        guard let oracleID else { return .false }
        let libraryName = library.rawValue
        return #Predicate { $0.oracleID == oracleID && $0.libraryName == libraryName }
    }

    /// Matches the copies of the printing with this Scryfall ID, in any finish, language, and library.
    static func isPrinting(withID printingID: UUID) -> Predicate<CollectionCard> {
        #Predicate { $0.printingID == printingID }
    }

    /// Adds copies of a card to `place`. Use `shareFavorites` afterwards.
    @discardableResult
    static func add(
        _ card: ScryfallClient.CardResult,
        finish: CardFinish,
        language: CardLanguage,
        quantity: Int,
        dateAdded: Date = .now,
        to place: CardPlace,
        in context: ModelContext
    ) -> CollectionCard {
        let newCard = CollectionCard(
            card: card,
            finish: finish,
            language: language,
            quantity: quantity,
            dateAdded: dateAdded
        )
        context.insert(newCard)
        newCard.place = place
        return newCard
    }

    /// Moves some of the copies to `newPlace`. Joins them with any that were added at the same time and are already
    /// there. Returns the card that has them now. Use `shareFavorites` afterwards.
    @discardableResult
    func move(_ movedQuantity: Int, to newPlace: CardPlace, in context: ModelContext) -> CollectionCard {
        guard place != newPlace else { return self }
        // A favorite in the collection isn't a grail in the lists, or the other way around.
        let staysFavorite = isFavorite && newPlace.library == library
        let movedCard: CollectionCard
        if let match = match(at: newPlace, context: context) {
            match.quantity += movedQuantity
            match.isFavorite = match.isFavorite || staysFavorite
            movedCard = match
        } else if movedQuantity < quantity {
            let newCard = CollectionCard(copying: self, quantity: movedQuantity)
            context.insert(newCard)
            newCard.isFavorite = staysFavorite
            newCard.place = newPlace
            movedCard = newCard
        } else {
            isFavorite = staysFavorite
            place = newPlace
            return self
        }
        remove(movedQuantity, in: context)
        return movedCard
    }

    /// Makes this and every other copy in the same library a favorite, or none of them.
    func setFavorite(_ isFavorite: Bool, in context: ModelContext) {
        self.isFavorite = isFavorite
        guard let copyID,
              let printings = try? context.fetch(
                  FetchDescriptor(predicate: Self.isPrinting(withID: copyID.printingID))
              )
        else { return }
        for copy in printings where copy.copyID == copyID && copy.library == library && copy.isFavorite != isFavorite {
            copy.isFavorite = isFavorite
        }
    }

    /// Makes every card in a library a favorite if another copy of it already is one.
    static func shareFavorites(in library: CardLibrary, context: ModelContext) {
        let libraryName = library.rawValue
        let favorites = try? context.fetch(
            FetchDescriptor<CollectionCard>(predicate: #Predicate { $0.isFavorite && $0.libraryName == libraryName })
        )
        let copyIDs = Set((favorites ?? []).compactMap(\.copyID))
        guard !copyIDs.isEmpty else { return }
        let printingIDs: [UUID?] = Array(Set(copyIDs.map(\.printingID)))
        let others = try? context.fetch(
            FetchDescriptor<CollectionCard>(predicate: #Predicate {
                !$0.isFavorite && $0.libraryName == libraryName && printingIDs.contains($0.printingID)
            })
        )
        for card in others ?? [] where card.copyID.map(copyIDs.contains) == true {
            card.isFavorite = true
        }
    }

    /// Deletes some of the copies, or the card if there are none left.
    func remove(_ removedQuantity: Int, in context: ModelContext) {
        if removedQuantity < quantity {
            quantity -= removedQuantity
        } else {
            context.delete(self)
        }
    }

    /// The same card from the same time directly at `place`.
    private func match(at place: CardPlace, context: ModelContext) -> CollectionCard? {
        guard let printingID, let copyID else { return nil }
        let printings = try? context.fetch(
            FetchDescriptor<CollectionCard>(predicate: #Predicate { $0.printingID == printingID })
        )
        return printings?.first {
            $0.place == place && $0.copyID == copyID && $0.dateAdded == dateAdded
        }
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
        foilTreatmentName = card.foilTreatment?.rawValue ?? ""
        releaseDate = card.releaseDate
        rarityName = card.rarityName
        manaValue = card.manaValue
        colorCodes = card.colorCodes
        power = card.power
        toughness = card.toughness
        artist = card.artist ?? ""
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
