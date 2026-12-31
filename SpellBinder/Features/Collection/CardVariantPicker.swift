import SwiftUI

/// A grid of every printing of a card with the same name to choose from. Leaves out the ones that show another name, like
/// “Morgul-Knife” for “Shadowspear”. Chooses the card itself if it's the only one with its name.
///
/// The card stays where it was tapped while its printings load, or in the grid's first place if it wasn't on screen
/// yet. Then it slides to its place in the grid as the other printings slide out from behind it.
struct CardVariantPicker: View {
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
        onSelect: @escaping (TappedCard) -> Void
    ) {
        tappedCard = source
        self.hiddenCardID = hiddenCardID
        self.flight = flight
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
        content
            .task {
                await load()
            }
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
                onMove: { _, frame in
                    firstFrame = frame
                    flight?.land(at: frame)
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
    private func waitForCard(since start: ContinuousClock.Instant) async {
        await flight?.waitUntilEnd()
        if tappedCard.label == nil, !tappedCard.frame.isEmpty {
            try? await Task.sleep(until: start + .seconds(CardGridItem.caseDuration + 0.05))
        }
    }

    private func load() async {
        let card = tappedCard.card
        let start = ContinuousClock.now
        guard let oracleID = card.oracleID else {
            await waitForCard(since: start)
            onSelect(source)
            return
        }

        phase = .loading
        do {
            let printings = try await ScryfallClient.allPrintings(oracleID: oracleID)
            await waitForCard(since: start)
            guard !Task.isCancelled else { return }
            let variants = printings.filter { $0.printedName == card.printedName }
            if variants.count > 1 {
                phase = .loaded(ScryfallClient.CardPage(data: variants, nextPage: nil))
            } else {
                onSelect(source)
            }
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed
        }
    }
}
