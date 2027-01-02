import Foundation

/// The back of a card that has another picture there instead of the usual back.
struct CardBack {
    let printingID: UUID
    let url: URL
    /// A sharper version of the image at `url`.
    let largeURL: URL?
}

/// Scryfall's pictures of the back that most cards have.
nonisolated enum UsualCardBack {
    static let url = url(size: "normal")
    /// A sharper version.
    static let largeURL = url(size: "large")

    private static func url(size: String) -> URL {
        URL(string: "https://backs.scryfall.io/\(size)/0/a/0aeebaf5-8c7d-4636-9e82-8c27447861f7.jpg")!
    }
}

extension ScryfallClient.CardResult {
    /// `nil` if it's the same as on most cards.
    var back: CardBack? {
        backImages.map { CardBack(printingID: id, url: $0.normal, largeURL: $0.large) }
    }
}

extension CollectionCard {
    /// `nil` if it's the same as on most cards, or if it's unknown which printing it is.
    var back: CardBack? {
        guard let printingID, let backImageURL else { return nil }
        return CardBack(printingID: printingID, url: backImageURL, largeURL: largeBackImageURL)
    }
}
