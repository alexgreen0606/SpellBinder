import SwiftUI

private extension View {
    /// Shows what's on the page, with the card that it's about below that.
    func cardDetailsPageTitle(_ title: LocalizedStringKey, cardName: String) -> some View {
        navigationTitle(title)
            .navigationSubtitle(cardName)
            .toolbarTitleDisplayMode(.inline)
    }
}

/// The official explanations of how a card works. Loads them when it appears.
struct CardRulingsView: View {
    private enum Phase {
        case loading
        case loaded([ScryfallClient.Ruling])
        case failed
    }

    let cardName: String
    /// Any printing of the card.
    let printingID: UUID

    @State private var phase = Phase.loading

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // The same as behind the list, for when that isn't there.
            .background(Color(uiColor: .systemGroupedBackground), ignoresSafeAreaEdges: .all)
            .cardDetailsPageTitle("Rulings", cardName: cardName)
            .task {
                await load()
            }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .loading:
            ProgressView()
        case .loaded(let rulings):
            List(Array(rulings.enumerated()), id: \.offset) { _, ruling in
                VStack(alignment: .leading, spacing: 6) {
                    SymbolText(ruling.comment)
                    if let date = ruling.date {
                        Text(date, format: .dateTime.year().month().day())
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .overlay {
                if rulings.isEmpty {
                    ContentUnavailableView("No Rulings", systemImage: "text.book.closed")
                }
            }
        case .failed:
            ContentUnavailableView {
                Label("Couldn’t Load Rulings", systemImage: "wifi.exclamationmark")
            } description: {
                Text("Check your connection and try again.")
            } actions: {
                Button("Try Again") {
                    Task { await load() }
                }
            }
        }
    }

    private func load() async {
        if case .loaded = phase { return }
        phase = .loading
        do {
            phase = .loaded(try await ScryfallClient.rulings(printingID: printingID))
        } catch {
            guard !Task.isCancelled else { return }
            phase = .failed
        }
    }
}

/// Whether a card can be in a deck of each format.
struct CardFormatsView: View {
    let cardName: String
    let legalities: [CardFormat: CardLegality]

    var body: some View {
        List(CardFormat.allCases.filter { legalities[$0] != nil }, id: \.self) { format in
            if let legality = legalities[format] {
                LabeledContent {
                    Text(legality.name)
                        .foregroundStyle(legality == .notLegal ? .tertiary : .secondary)
                } label: {
                    Text(format.name)
                }
            }
        }
        .cardDetailsPageTitle("Formats", cardName: cardName)
    }
}

/// The tokens that a card makes and the cards that it's meant to be used with. Their images load when it appears.
struct RelatedCardsView: View {
    let cardName: String
    let cards: [CardFacts.RelatedCard]

    @State private var printings: [UUID: ScryfallClient.CardResult] = [:]
    @State private var isLoading = true

    var body: some View {
        List(cards) { card in
            HStack(spacing: 12) {
                image(of: card)
                    .frame(width: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text(card.name)
                    Text(card.typeLine)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
        }
        .cardDetailsPageTitle("Related Cards", cardName: cardName)
        .task {
            await load()
        }
    }

    @ViewBuilder
    private func image(of card: CardFacts.RelatedCard) -> some View {
        if let printing = printings[card.id] {
            CardImageView(name: card.name, url: printing.images?.normal)
                .accessibilityHidden(true)
        } else if isLoading {
            LoadingCard(hasCase: false)
        } else {
            CardShape()
                .fill(.quaternary)
                .aspectRatio(CardShape.aspectRatio, contentMode: .fit)
        }
    }

    /// The names are enough if this fails.
    private func load() async {
        let ids = cards.prefix(ScryfallClient.maxIDCount).map(\.id)
        let results = (try? await ScryfallClient.cards(ids: ids)) ?? []
        printings = Dictionary(results.map { ($0.id, $0) }) { first, _ in first }
        isLoading = false
    }
}
