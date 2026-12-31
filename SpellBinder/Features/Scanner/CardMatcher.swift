import CoreGraphics
import Foundation

/// Finds the printing of a card that was scanned.
nonisolated enum CardMatcher {
    /// How closely a name has to match, from 0 to 1.
    private static let minimumSimilarity = 0.7

    /// `picture` is of the upright card. It decides between printings that the text can't tell apart, like on old cards.
    ///
    /// If the query `isConfirmed`, because the text was read twice, the set and number are enough. Some names can't be read,
    /// like those in other languages. If it `isFinal`, the name is enough, even if the set and number don't match it.
    ///
    /// Use the same `pacer` for looking up many cards in a row.
    @concurrent
    static func printing(
        for query: CardRecognition.Query,
        picture: CGImage,
        pacer: RequestPacer? = nil
    ) async throws -> ScryfallClient.CardResult? {
        let text = query.text
        let numberedPrintings = try await printingsWithNumber(in: text, pacer: pacer)
        let mostSimilar = numberedPrintings.max { similarity(of: $0, to: text) < similarity(of: $1, to: text) }
        if let mostSimilar, similarity(of: mostSimilar, to: text) >= minimumSimilarity {
            return mostSimilar
        }
        if query.isConfirmed, let likeliest = numberedPrintings.first {
            return likeliest
        }
        // They were probably misread, so another try can still find the right printing.
        guard query.isFinal || text.setCode == nil || text.number == nil,
              let card = try await cardWithName(in: text, pacer: pacer)
        else { return nil }
        return try await printing(of: card, matching: text, picture: picture, pacer: pacer)
    }

    private static func similarity(of card: ScryfallClient.CardResult, to text: CardText) -> Double {
        text.similarity(to: [card.name, card.printedName])
    }

    /// The likeliest one goes first.
    private static func printingsWithNumber(
        in text: CardText,
        pacer: RequestPacer?
    ) async throws -> [ScryfallClient.CardResult] {
        guard let setCode = text.setCode?.lowercased(), let number = text.number else { return [] }
        // Tokens have the code of the main set printed on them, but are in one of their own.
        let setCodes = text.isToken ? ["t\(setCode)", setCode] : [setCode, "t\(setCode)"]
        try await pacer?.wait()
        let cards = try await ScryfallClient.cards(matching: setCodes.map { .number(number, setCode: $0) })
        return setCodes.flatMap { setCode in cards.filter { $0.setCode == setCode } }
    }

    private static func cardWithName(
        in text: CardText,
        pacer: RequestPacer?
    ) async throws -> ScryfallClient.CardResult? {
        // The mana cost can be a line too.
        for line in text.nameLines.filter({ $0.count(where: \.isLetter) > 2 }).prefix(2) {
            try await pacer?.wait()
            if let card = try await ScryfallClient.card(namedLike: line),
               similarity(of: card, to: text) >= minimumSimilarity {
                return card
            }
        }
        return nil
    }

    private static func printing(
        of card: ScryfallClient.CardResult,
        matching text: CardText,
        picture: CGImage,
        pacer: RequestPacer?
    ) async throws -> ScryfallClient.CardResult {
        guard let oracleID = card.oracleID else { return card }
        // Any of these could have been misread, so this goes on with less if nothing matches.
        var searches: [(setCode: String?, number: String?, year: String?)] = []
        if let number = text.number {
            if let year = text.year {
                searches.append((nil, number, year))
            }
            searches.append((nil, number, nil))
        } else if let setCode = text.setCode {
            searches.append((setCode, nil, nil))
        }
        if let year = text.year {
            searches.append((nil, nil, year))
        }
        searches.append((nil, nil, nil))

        for search in searches {
            try await pacer?.wait()
            let printings = try await ScryfallClient.printings(
                oracleID: oracleID,
                setCode: search.setCode,
                number: search.number,
                year: search.year
            )
            if printings.count == 1 { return printings[0] }
            if !printings.isEmpty {
                return await CardPictureComparison.closest(to: picture, in: printings) ?? printings[0]
            }
        }
        return card
    }
}

nonisolated extension CardText {
    /// Whether the set and number are the ones of a printing.
    func identifies(_ printing: ScryfallClient.CardResult) -> Bool {
        guard let setCode = setCode?.lowercased() else { return false }
        return number == printing.collectorNumber && [setCode, "t\(setCode)"].contains(printing.setCode)
    }
}

/// Spreads out requests, because Scryfall limits how often it can be asked.
actor RequestPacer {
    private static let interval = Duration.milliseconds(500)

    private var nextTurn = ContinuousClock.now

    /// Waits until it's time for another request.
    func wait() async throws {
        let turn = max(ContinuousClock.now, nextTurn)
        nextTurn = turn + Self.interval
        try await Task.sleep(until: turn)
    }
}
