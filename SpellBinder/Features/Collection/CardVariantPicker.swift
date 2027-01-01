import SwiftUI

/// A grid of every printing of a card to choose from. Includes the ones that show another name, like “Morgul-Knife” for
/// “Shadowspear”.
///
/// Chooses the card itself if it's the only one, or the only one that shows a name other than the official one. Someone who
/// taps “SpongeBob SquarePants” doesn't want any other “Jodah, the Unifier”.
///
/// The card stays where it was tapped while its printings load, or in the grid's first place if it wasn't on screen
/// yet. Then it slides to its place in the grid as the other printings slide out from behind it. If the printings are already
/// known, the grid just starts with all of them.
struct CardVariantPicker: View {
    /// The printings that the screen before this one has loaded, in the order of `CardPrintingOrder`.
    struct KnownPrintings {
        /// Empty if they weren't there yet.
        var cards: [ScryfallClient.CardResult]
        let hasMore: Bool
        let didFailToLoadMore: Bool
        /// Called when the grid appears, and again if the user wants to try again.
        let onLoadMore: () -> Void
        /// Brings some of the cards to their places in the grid.
        let spread: CardVariantSpread
    }

    private enum Phase {
        case loading
        case loaded(ScryfallClient.CardPage)
        case failed
    }

    /// The tapped card.
    let tappedCard: TappedCard
    /// The card to leave a gap for while it's shown elsewhere.
    let hiddenCardID: UUID?
    /// Brings the card to the grid's first place, if it isn't on screen yet.
    let flight: CardFlight?
    let knownPrintings: KnownPrintings?
    /// Called if the card is the only printing. If it's `nil`, the card gets chosen then, or if no other shows its name.
    let onOnlyPrinting: (() -> Void)?
    /// Called with the card whenever its place moves while the printings load.
    let onMove: (TappedCard) -> Void
    let onSelect: (TappedCard) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase = Phase.loading
    @State private var isStacked = true
    /// Where the grid's first place is, in global coordinates.
    @State private var firstFrame = CGRect.zero

    init(
        source: TappedCard,
        hiddenCardID: UUID?,
        flight: CardFlight? = nil,
        knownPrintings: KnownPrintings? = nil,
        onOnlyPrinting: (() -> Void)? = nil,
        onMove: @escaping (TappedCard) -> Void = { _ in },
        onSelect: @escaping (TappedCard) -> Void
    ) {
        tappedCard = source
        self.hiddenCardID = hiddenCardID
        self.flight = flight
        self.knownPrintings = knownPrintings
        self.onOnlyPrinting = onOnlyPrinting
        self.onMove = onMove
        self.onSelect = onSelect
    }

    /// The tapped card and where it is while its printings load.
    private var source: TappedCard {
        var source = tappedCard
        if source.frame.isEmpty {
            source.frame = firstFrame
        } else if source.label == nil {
            // It got a case in the meantime.
            source.frame.size = firstFrame.size
        }
        source.label = source.label ?? GradedCardDetails(variant: source.card)
        return source
    }

    var body: some View {
        // There's nothing to choose from if it's just one.
        if let knownPrintings, knownPrintings.cards.count > 1 {
            grid(of: knownPrintings)
        } else {
            content
                .task {
                    await load()
                }
        }
    }

    private func grid(of printings: KnownPrintings) -> some View {
        CardGrid(
            firstPage: ScryfallClient.CardPage(data: printings.cards, nextPage: nil),
            hiddenCardID: hiddenCardID,
            isHiddenElsewhere: printings.spread.isHiddenInSheet,
            moreFooter: LoadMoreFooter(
                hasMore: printings.hasMore,
                didFail: printings.didFailToLoadMore,
                onLoadMore: printings.onLoadMore
            ),
            onSelect: { variant in
                // It was tapped before all of them were there.
                printings.spread.end()
                onSelect(variant)
            },
            onMove: { card in
                printings.spread.move(card.id, to: card.frame, labelLineCount: card.label?.labelLineCount ?? 1)
            }
        )
        .onAppear(perform: printings.onLoadMore)
        .onDisappear(perform: printings.spread.end)
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading:
            CardGrid(
                firstPage: ScryfallClient.CardPage(data: [source.card], nextPage: nil),
                hiddenCardID: flight?.isFlying == true ? tappedCard.id : hiddenCardID,
                // Without a frame, it stays in the first place and reports where that is.
                stack: tappedCard,
                isStacked: true,
                onSelect: { _ in },
                onMove: { card in
                    firstFrame = card.frame
                    flight?.land(at: card.frame)
                    onMove(card)
                }
            )
            .scrollDisabled(true)
        case .loaded(let page):
            CardGrid(
                firstPage: page,
                hiddenCardID: hiddenCardID,
                stack: source,
                isStacked: isStacked
            ) { variant in
                onSelect(variant)
            }
            .task {
                // Cards only slide if they're in the grid first, which takes a moment after it scrolls.
                try? await Task.sleep(for: .milliseconds(50))
                withAnimation(reduceMotion ? nil : .spring(duration: 0.55, bounce: 0.15)) {
                    isStacked = false
                }
            }
        case .failed:
            LoadFailedView {
                await load()
            }
        }
    }

    /// The card can only slide on once it's here and in its case.
    private func waitForCard(since start: ContinuousClock.Instant, isSliding: Bool) async {
        await flight?.waitUntilEnd()
        if isSliding {
            try? await Task.sleep(until: start + .seconds(CardForm.slideDuration + 0.1))
        } else if tappedCard.label == nil, !tappedCard.frame.isEmpty {
            try? await Task.sleep(until: start + .seconds(CardGridItem.caseDuration + 0.05))
        }
    }

    /// Whether the card shows another name than the official one, and is the only one that does.
    private func isOnlyChoice(among variants: [ScryfallClient.CardResult]) -> Bool {
        let card = tappedCard.card
        guard knownPrintings == nil, onOnlyPrinting == nil, card.printedName != card.name else { return false }
        return !variants.contains { $0.id != card.id && $0.printedName == card.printedName }
    }

    private func chooseOnlyPrinting() {
        if let onOnlyPrinting {
            onOnlyPrinting()
        } else {
            onSelect(source)
        }
    }

    private func load() async {
        let card = tappedCard.card
        let start = ContinuousClock.now
        // It's on its way here from somewhere else.
        let isSliding = hiddenCardID == card.id
        guard let oracleID = card.oracleID else {
            await waitForCard(since: start, isSliding: isSliding)
            chooseOnlyPrinting()
            return
        }

        phase = .loading
        do {
            let printings = try await ScryfallClient.allPrintings(oracleID: oracleID)
            await waitForCard(since: start, isSliding: isSliding)
            guard !Task.isCancelled else { return }
            let variants = printings.sorted { $0.printingOrder < $1.printingOrder }
            if variants.count > 1, !isOnlyChoice(among: variants) {
                phase = .loaded(ScryfallClient.CardPage(data: variants, nextPage: nil))
            } else {
                chooseOnlyPrinting()
            }
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed
        }
    }
}
