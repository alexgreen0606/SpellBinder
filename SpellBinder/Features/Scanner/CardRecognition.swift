/// What's known so far about a card that's read several times, and when that's enough to look it up.
nonisolated struct CardRecognition: Sendable {
    /// What to look for. See `CardMatcher` for what these mean.
    struct Query: Sendable {
        let text: CardText
        let isConfirmed: Bool
        let isFinal: Bool
    }

    private(set) var text = CardText()
    /// How many times the card was read, even if there was nothing to read.
    private(set) var readingCount = 0
    /// Whether the last two readings have the same set and number.
    private var isConfirmed = false
    /// The texts that nothing was found for.
    private var failedTexts: Set<CardText> = []

    /// Adds another reading, or `nil` if there was nothing to read.
    mutating func add(_ newText: CardText?) {
        readingCount += 1
        guard let newText else { return }
        isConfirmed = newText.identifiesPrinting && newText.number == text.number && newText.setCode == text.setCode
        text = newText.completed(with: text)
    }

    /// `nil` if it needs another look first. If it `acceptsName`, the set or number can be missing. Old cards don't have
    /// those. If it `isFinal`, they don't have to match the name either.
    func query(acceptsName: Bool, isFinal: Bool) -> Query? {
        guard text.identifiesPrinting || acceptsName else { return nil }
        // The same text can still be enough once it's confirmed.
        guard isConfirmed || isFinal || !failedTexts.contains(text) else { return nil }
        return Query(text: text, isConfirmed: isConfirmed, isFinal: isFinal)
    }

    /// Call this if nothing was found for the latest text.
    mutating func noteFailure() {
        failedTexts.insert(text)
    }
}
