import SwiftUI

/// Moves the cards of a `CardVariantsView` to their places in a grid of all variants, while the sheet with that zooms open behind
/// them.
///
/// They're copies in a window of their own on the way, because nothing else can be above both the sheet and the screen that
/// opens it.
@Observable
final class CardVariantSpread {
    struct Card: Identifiable {
        var item: LargeCardItem
        let image: Image?
        let isSelected: Bool
        /// In global coordinates. Where it starts, then where it goes.
        var placement: CardPlacement.Placement

        var id: UUID { item.id }
    }

    /// About as long as the sheet takes to zoom open.
    private static let animation = Animation.spring(duration: 0.45, bounce: 0.1)

    fileprivate private(set) var cards: [Card] = []
    /// The cards that know where to go.
    fileprivate private(set) var movingIDs: Set<UUID> = []
    /// Whether the originals can disappear, because the copies start to move. They cover the originals by then.
    private var hidesOriginals = false
    /// Whether the cards are visible in the sheet, behind the copies.
    private var hasLanded = false
    /// Whether the selected card gets a checkmark on its way.
    fileprivate private(set) var marksSelection = false
    @ObservationIgnored private var window: UIWindow?

    /// Whether the card has to be hidden in the place where it started.
    func isHiddenAtStart(_ cardID: UUID) -> Bool { hidesOriginals && !hasLanded && isFlying(cardID) }

    /// Whether the card has to be hidden in the sheet.
    func isHiddenInSheet(_ cardID: UUID) -> Bool { !hasLanded && isFlying(cardID) }

    private func isFlying(_ cardID: UUID) -> Bool { cards.contains { $0.id == cardID } }

    /// Covers the cards with copies, then calls `open`, which has to open the sheet. That has to tell each card where to move.
    func start(
        _ cards: [Card],
        marksSelection: Bool,
        in scene: UIWindowScene,
        flippedCards: FlippedCards?,
        open: @escaping () -> Void
    ) {
        end()
        self.cards = cards
        self.marksSelection = marksSelection
        let window = UIWindow(
            floating: UIHostingController(rootView: SpreadCards(spread: self).environment(flippedCards)),
            in: scene,
            // The originals can be blurred behind a toolbar, and the copies would suddenly appear in front of that.
            fadesIn: true
        )
        self.window = window
        Task {
            try? await Task.sleep(for: .seconds(CardFlight.gridHandoverDuration))
            guard self.window === window else { return }
            open()
            // In case the sheet never says where to go.
            try? await Task.sleep(for: .seconds(1))
            if self.window === window, movingIDs.isEmpty {
                await finish()
            }
        }
    }

    /// Moves the card to its place in the sheet. Can be called again if that moves in the meantime. `labelLineCount` is how many
    /// prices its label has room for there.
    func move(_ cardID: UUID, to frame: CGRect, labelLineCount: Int) {
        guard !hasLanded, frame.width > 0, let index = cards.firstIndex(where: { $0.id == cardID }) else { return }
        if movingIDs.isEmpty, let window {
            window.finishFadingIn()
            Task {
                // The sheet can take a little longer than the cards.
                try? await Task.sleep(for: .seconds(0.6))
                if self.window === window {
                    await finish()
                }
            }
        }
        movingIDs.insert(cardID)
        hidesOriginals = true
        withAnimation(Self.animation) {
            cards[index].item.details.labelLineCount = labelLineCount
            cards[index].placement = CardPlacement.Placement(origin: frame.origin, width: frame.width, scale: 1)
        }
    }

    /// Shows the real cards, then removes the copies, which look the same.
    func finish() async {
        guard let window, !hasLanded else { return }
        hasLanded = true
        // The two are in different windows, which don't always update in the same frame.
        try? await Task.sleep(for: .milliseconds(100))
        if self.window === window {
            end()
        }
    }

    /// Removes the copies right away, wherever they are.
    func end() {
        window?.isHidden = true
        window = nil
        cards = []
        movingIDs = []
        hidesOriginals = false
        hasLanded = false
    }
}

private struct SpreadCards: View {
    let spread: CardVariantSpread

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(spread.cards) { card in
                CardVariantCase(
                    variant: card.item,
                    isSelected: spread.marksSelection && card.isSelected && spread.movingIDs.contains(card.id),
                    placeholder: card.image
                ) { _ in }
                    .modifier(CardPlacement(card.placement))
                    // It starts out much larger than the others.
                    .zIndex(card.isSelected ? 1 : 0)
            }
        }
        // The same limit as for the small grid.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
