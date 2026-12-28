import SwiftData
import SwiftUI

/// A sheet with everything about a card. Shows the same for every printing of it, except for which variant is
/// selected.
///
/// Only has what the app already knows. Everything else has a placeholder.
struct CardDetailsView: View {
    /// The space on both sides of the sections.
    private static let margin: CGFloat = 16

    /// The printing that the sheet was opened from.
    let item: CardCarouselItem
    /// That printing's image, if it has loaded.
    let image: Image?
    /// Brings that printing to its place among the variants.
    let flight: CardFlight

    @Environment(\.dismiss) private var dismiss
    @Environment(CardPrices.self) private var prices
    /// Every copy of any printing that the user owns.
    @Query private var ownedCards: [CollectionCard]
    /// The variant that's shown next to the grid of all of them. Starts with `item`.
    @State private var selectedID: UUID
    /// Shows a variant large. Its details are already open.
    @State private var cardPresenter = CardPresenter(showsDetailsButton: false)
    @State private var gridPresenter = CardVariantGridPresenter()

    init(item: CardCarouselItem, image: Image?, flight: CardFlight) {
        self.item = item
        self.image = image
        self.flight = flight
        _selectedID = State(initialValue: item.id)
        _ownedCards = Query(filter: CollectionCard.isPrinting(of: item.summary.oracleID))
    }

    private var summary: CardSummary { item.summary }

    // TODO: Load what's missing from Scryfall, and replace the placeholders with it.
    var body: some View {
        let variants = variants
        let selection = variants.first { $0.id == selectedID } ?? item
        GeometryReader { geometry in
            let contentWidth = max(1, geometry.size.width - 2 * Self.margin)
            NavigationStack {
                List {
                    overviewSection
                    variantsSection(variants, selection: selection, width: contentWidth)
                    copiesSection
                    commanderSection
                    moreSection
                    linksSection
                }
                .navigationTitle("Card Details")
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) {
                            dismiss()
                        }
                    }
                }
            }
            .softToolbars()
            .cardVariantGrid(gridPresenter, variants: variants, selection: $selectedID, width: contentWidth)
        }
        .cardCarousel(cardPresenter) { [selection] }
    }

    // MARK: - Overview

    /// Cards with two faces need the type line, text, and stats of both.
    private var overviewSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(summary.name)
                    .font(.title2.bold())
                    .accessibilityAddTraits(.isHeader)
                PlaceholderText("Type Line")
            }
            PlaceholderRow("Mana Cost")
            LabeledContent("Colors") {
                colors
            }
            PlaceholderText("Rules Text")
            // Only for creatures. Planeswalkers have loyalty instead, and battles have defense.
            PlaceholderRow("Power / Toughness")
        }
    }

    @ViewBuilder
    private var colors: some View {
        if let colors = summary.colors {
            if colors.isEmpty {
                Text("Colorless")
            } else {
                HStack(spacing: 4) {
                    ForEach(colors, id: \.self) { color in
                        Image(color.symbol)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 22, height: 22)
                            .accessibilityLabel(Text(color.name))
                    }
                }
            }
        } else {
            MissingValue()
        }
    }

    // MARK: - Variants

    /// The printing that the sheet was opened from and any others that the user owns, newest first, which is
    /// how Scryfall sorts them too.
    private var variants: [CardCarouselItem] {
        // Keeps the finish and language that it was opened with.
        var openedVariant = item
        openedVariant.details.quantity = 1

        var printingIDs = Set([summary.printingID])
        let otherVariants = ownedCards
            .filter { $0.printingID != nil && printingIDs.insert($0.printingID).inserted }
            .map { CollectionCardStack($0).carouselItem(with: prices) }
        let variants = [openedVariant] + otherVariants
        return variants.sorted { first, second in
            let dates = (first.summary.releaseDate ?? "", second.summary.releaseDate ?? "")
            guard dates.0 == dates.1 else { return dates.0 > dates.1 }
            // Keeps the ones that came out together in the same order.
            let numbers = [first, second].map { "\($0.details.setCode) \($0.details.collectorNumber)" }
            return numbers[0].localizedStandardCompare(numbers[1]) == .orderedAscending
        }
    }

    private func variantsSection(
        _ variants: [CardCarouselItem],
        selection: CardCarouselItem,
        width: CGFloat
    ) -> some View {
        Section {
            CardVariantsView(
                variants: variants,
                selection: selection,
                width: width,
                placeholder: selection.id == item.id ? image : nil,
                isSelectionHidden: selection.id == item.id && flight.isFlying
            ) { frame in
                if selection.id == item.id {
                    flight.land(at: frame)
                }
            }
            // Any larger, and the labels wouldn't fit above the cards.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .frame(maxWidth: .infinity)
            // Rows are clipped to the section's rounded corners. This keeps those away from the cards and badges.
            .padding(.vertical, 8)
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
        .listSectionSeparator(.hidden)
        .listSectionMargins(.horizontal, 0)
    }

    // MARK: - Your copies

    /// The user's copies, with the ones that are the same and in the same place together.
    private var ownedStacks: [CollectionCardStack] {
        Dictionary(grouping: ownedCards, by: \.container)
            .values
            .flatMap { CollectionCardStack.stacks(of: $0) }
            .sorted { first, second in
                let names = [first, second].map { DestinationLabel.name(of: $0.card.container) }
                let order = names[0].localizedStandardCompare(names[1])
                // Keeps the ones in places with the same name in the same order.
                return order == .orderedSame
                    ? first.id.uuidString < second.id.uuidString
                    : order == .orderedAscending
            }
    }

    private var copiesSection: some View {
        Section("Your Copies") {
            let stacks = ownedStacks
            if stacks.isEmpty {
                Text("None in your collection")
                    .foregroundStyle(.secondary)
            }
            ForEach(stacks) { stack in
                LabeledContent {
                    Text(stack.quantity, format: .number)
                        .monospacedDigit()
                        .accessibilityLabel("Quantity: \(stack.quantity)")
                } label: {
                    DestinationLabel(node: stack.card.container)
                    printingDescription(of: stack.card)
                }
            }
        }
    }

    private func printingDescription(of card: CollectionCard) -> Text {
        let printing = "\(card.setCode.uppercased()) #\(card.collectorNumber)"
        let finish = String(localized: card.finish.name(with: card.foilTreatment))
        let details = [printing, finish] + (card.language == .english ? [] : [card.language.name])
        return Text(verbatim: details.joined(separator: " · "))
    }

    // MARK: - Other details

    private var commanderSection: some View {
        Section("Commander") {
            // Includes the symbols in the rules text, so it can differ from the card's colors.
            PlaceholderRow("Color Identity")
            PlaceholderRow("Legality")
            PlaceholderRow("Game Changer")
            PlaceholderRow("EDHREC Rank")
        }
    }

    private var moreSection: some View {
        Section("More") {
            PlaceholderRow("Rulings")
            PlaceholderRow("Other Formats")
            // Tokens that it makes, and cards that it melds or partners with.
            PlaceholderRow("Related Cards")
            PlaceholderRow("Reserved List")
        }
    }

    private var linksSection: some View {
        Section("Links") {
            PlaceholderRow("Scryfall")
            PlaceholderRow("EDHREC")
            PlaceholderRow("TCGplayer")
        }
    }
}

/// A row for something that the app doesn't load yet.
private struct PlaceholderRow: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        LabeledContent(title) {
            MissingValue()
        }
    }
}

/// Stands in for text that the app doesn't load yet, and says what will be there.
private struct PlaceholderText: View {
    let description: LocalizedStringKey

    init(_ description: LocalizedStringKey) {
        self.description = description
    }

    var body: some View {
        Text(description)
            .foregroundStyle(.tertiary)
    }
}

private struct MissingValue: View {
    var body: some View {
        Text(verbatim: "–")
            .foregroundStyle(.tertiary)
            .accessibilityLabel("Not available yet")
    }
}
