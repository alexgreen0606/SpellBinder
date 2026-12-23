import SwiftUI

/// A grid of every printing of a card to choose from. Chooses the card itself if it's the only printing
/// with its name, like one that's named after another character.
///
/// The card stays where it was tapped while its printings load. Then it slides to its place in the
/// grid as the other printings slide out from behind it.
struct CardVariantPicker: View {
    private enum Phase {
        case loading
        case loaded(ScryfallClient.CardPage)
        case failed
    }

    /// The tapped card.
    let source: TappedCard
    /// The card to leave a gap for while it's shown elsewhere.
    let hiddenCardID: UUID?
    let onSelect: (TappedCard) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase = Phase.loading
    @State private var isStacked = true
    @State private var showsProgress = false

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
                hiddenCardID: hiddenCardID,
                stack: source,
                isStacked: true,
                onSelect: { _, _, _ in }
            )
            .scrollDisabled(true)
            .overlay {
                progress
            }
        case .loaded(let page):
            CardGrid(
                firstPage: page,
                hiddenCardID: hiddenCardID,
                stack: source,
                isStacked: isStacked
            ) { variant, frame, image in
                onSelect(TappedCard(card: variant, frame: frame, image: image))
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

    /// Only appears if loading takes a while.
    private var progress: some View {
        ProgressView()
            .padding()
            .background(.regularMaterial, in: .circle)
            .opacity(showsProgress ? 1 : 0)
            .onAppear {
                withAnimation(.default.delay(0.5)) {
                    showsProgress = true
                }
            }
    }

    private func load() async {
        let card = source.card
        guard let oracleID = card.oracleID else {
            onSelect(source)
            return
        }

        phase = .loading
        do {
            let printings = try await ScryfallClient.allPrintings(oracleID: oracleID)
            guard !Task.isCancelled else { return }
            if printings.count(where: { $0.printedName == card.printedName }) > 1 {
                phase = .loaded(ScryfallClient.CardPage(data: printings, nextPage: nil))
            } else {
                onSelect(source)
            }
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed
        }
    }
}
