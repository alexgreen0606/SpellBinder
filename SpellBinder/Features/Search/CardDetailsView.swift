import SwiftData
import SwiftUI

/// A sheet with everything about a card. Shows the same for every printing of it, except for which variant is
/// selected.
///
/// Loads every printing when it appears, along with anything else that wasn't already known.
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
    @Environment(CollectionNavigator.self) private var navigator
    /// Every copy of any printing that the user owns.
    @Query private var ownedCards: [CollectionCard]
    /// The printings that have loaded, in Scryfall's order: newest first.
    @State private var printings: [CardCarouselItem] = []
    @State private var didFailToLoadPrintings = false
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

    /// `nil` until they load. They're the same for every printing.
    private var facts: CardFacts? { summary.facts ?? printings.first?.summary.facts }

    var body: some View {
        let variants = variants
        let selection = variants.first { $0.id == selectedID } ?? item
        GeometryReader { geometry in
            let contentWidth = max(1, geometry.size.width - 2 * Self.margin)
            NavigationStack {
                List {
                    overviewSection
                    variantsSection(variants, selection: selection, width: contentWidth)
                    if let facts {
                        commanderSection(facts)
                        moreSection(facts)
                    }
                    linksSection(selection)
                    // Goes last, because it can be long.
                    copiesSection
                }
                // The first section goes right below the toolbar, which has the card's name.
                .contentMargins(.top, 0, for: .scrollContent)
                .navigationTitle(name)
                .navigationSubtitle(typeLine)
                .toolbarTitleDisplayMode(.large)
                .toolbar {
                    ToolbarItem(placement: .largeTitle) {
                        largeTitle
                    }
                    ToolbarItem(placement: .largeSubtitle) {
                        largeSubtitle
                    }
                }
            }
            // Makes the small title easier to read than the soft style does. Also for the pages that this opens.
            .scrollEdgeEffectStyle(.hard, for: .top)
            // There's no close button, so this shows how to close the sheet.
            .presentationDragIndicator(.visible)
            .cardVariantGrid(gridPresenter, variants: variants, selection: $selectedID, width: contentWidth)
        }
        .cardCarousel(cardPresenter) { [selection] }
        .task {
            await loadPrintings()
        }
    }

    private func loadPrintings() async {
        guard let oracleID = summary.oracleID else { return }
        didFailToLoadPrintings = false
        do {
            // Basic lands have enough printings to take a while, so this shows the ones that are ready.
            try await ScryfallClient.allPrintings(oracleID: oracleID) { page in
                // Some have already loaded if this is another try.
                let loadedIDs = Set(printings.map(\.id))
                withAnimation(.easeOut(duration: 0.2)) {
                    printings += page.filter { !loadedIDs.contains($0.id) }.map { CardCarouselItem($0) }
                }
            }
        } catch {
            guard !Task.isCancelled else { return }
            didFailToLoadPrintings = true
        }
    }

    // MARK: - Overview

    /// The names of both sides, or just one if they're the same, like on a reversible card.
    private var name: String {
        let names = facts?.faces.map(\.name) ?? summary.name.components(separatedBy: " // ")
        return Set(names).count == 1 ? names[0] : names.joined(separator: " // ")
    }

    /// Turns into the toolbar's small title when it scrolls away. Unlike the usual one, it has several lines if the
    /// name is long.
    private var largeTitle: some View {
        NameAndCost {
            Text(name)
                .font(.system(.title, design: .rounded, weight: .heavy))
        } cost: {
            // If there are several sides, each has its own cost next to its name.
            if let faces = facts?.faces, faces.count == 1, let manaCost = faces[0].manaCost, !manaCost.isEmpty {
                SymbolText(manaCost, style: .titleCost)
            }
        }
        // Moves it up into the space for buttons, because there are none.
        .padding(.top, -24)
    }

    private var largeSubtitle: some View {
        Text(typeLine.isEmpty ? "Legendary Creature" : typeLine)
            .font(.body)
            .foregroundStyle(.secondary)
            .redacted(reason: typeLine.isEmpty ? .placeholder : [])
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 8)
    }

    /// Empty until it loads.
    private var typeLine: String {
        (facts?.faces ?? []).compactMap(\.typeLine).joined(separator: " // ")
    }

    @ViewBuilder
    private var overviewSection: some View {
        if let facts {
            // The toolbar has the rest of what's on a card with just one side.
            let faces = facts.faces.count > 1 ? facts.faces : facts.faces.filter { hasText($0) }
            ForEach(faces, id: \.self) { face in
                Section {
                    // A single row, so that there are no separators.
                    VStack(alignment: .leading, spacing: 12) {
                        if facts.faces.count > 1 {
                            title(of: face)
                        }
                        text(of: face)
                    }
                }
                // The variants belong to it. They have some space of their own.
                .listSectionSpacing(0)
                .listSectionMargins(.bottom, face == faces.last ? 0 : 8)
            }
        } else if summary.oracleID != nil {
            // Otherwise nothing can load, because it's unknown which card it is.
            Section {
                // About as much as most cards have, so that not much moves once it loads.
                Text(verbatim: String(repeating: "Rules text ", count: 12))
                    .redacted(reason: .placeholder)
                    .accessibilityLabel("Loading")
            }
            .listSectionSpacing(0)
        }
    }

    /// Tells the sides of a card apart. The toolbar has the same for a card with just one.
    private func title(of face: CardFacts.Face) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            NameAndCost {
                Text(face.name)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
            } cost: {
                if let manaCost = face.manaCost, !manaCost.isEmpty {
                    SymbolText(manaCost, style: .headlineCost)
                }
            }
            if let typeLine = face.typeLine {
                Text(typeLine)
                    .foregroundStyle(.secondary)
            }
        }
    }

    /// Whether `text(of:)` has anything to show.
    private func hasText(_ face: CardFacts.Face) -> Bool {
        face.oracleText?.isEmpty == false || face.stats != nil
    }

    /// The abilities, with the numbers in the corner of the card below them.
    @ViewBuilder
    private func text(of face: CardFacts.Face) -> some View {
        if let oracleText = face.oracleText, !oracleText.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Array(oracleText.split(separator: "\n").enumerated()), id: \.offset) { _, ability in
                    SymbolText(String(ability))
                        // Symbols can make it cut off the last line otherwise.
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        if let stats = face.stats {
            Text(verbatim: stats.text)
                .font(.system(.subheadline, design: .rounded, weight: .heavy))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .accessibilityLabel(stats.spokenText)
        }
    }

    // MARK: - Variants

    /// Every printing that has loaded, the one that the sheet was opened from, and any others that the user owns,
    /// newest first.
    private var variants: [CardCarouselItem] {
        // Keeps the finish and language that it was opened with.
        var openedVariant = item
        openedVariant.details.quantity = 1

        // The user's own copies replace the same printings from Scryfall, because they can have another finish.
        var ownIDs = Set([summary.printingID])
        let ownVariants = [openedVariant] + ownedCards
            .filter { $0.printingID != nil && ownIDs.insert($0.printingID).inserted }
            .map { CollectionCardStack($0).carouselItem(with: prices) }
        var ownVariantsByID = Dictionary(grouping: ownVariants, by: \.summary.printingID).compactMapValues(\.first)
        var variants = printings.map { ownVariantsByID.removeValue(forKey: $0.summary.printingID) ?? $0 }

        // The rest haven't loaded yet, or Scryfall left them out.
        for variant in ownVariantsByID.values.sorted(by: { Self.isOrderedBefore($0, $1) }) {
            let date = variant.summary.releaseDate ?? ""
            let index = variants.firstIndex { ($0.summary.releaseDate ?? "") < date }
            variants.insert(variant, at: index ?? variants.endIndex)
        }
        return variants
    }

    /// Newest first. Keeps the ones that came out together in the same order.
    private static func isOrderedBefore(_ first: CardCarouselItem, _ second: CardCarouselItem) -> Bool {
        let dates = (first.summary.releaseDate ?? "", second.summary.releaseDate ?? "")
        guard dates.0 == dates.1 else { return dates.0 > dates.1 }
        let numbers = [first, second].map { "\($0.details.setCode) \($0.details.collectorNumber)" }
        return numbers[0].localizedStandardCompare(numbers[1]) == .orderedAscending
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
            if didFailToLoadPrintings {
                Button("Couldn’t load everything. Try again.") {
                    Task { await loadPrintings() }
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
        }
        .listSectionSeparator(.hidden)
        .listSectionMargins(.horizontal, 0)
    }

    // MARK: - Other details

    private func commanderSection(_ facts: CardFacts) -> some View {
        Section("Commander") {
            LabeledContent("Color Identity") {
                let codes = facts.colorIdentity.isEmpty ? ["C"] : facts.colorIdentity.map(\.code)
                SymbolText(codes.map { "{\($0)}" }.joined())
            }
            if let legality = facts.legalities[.commander] {
                LabeledContent("Legality") {
                    Text(legality.name)
                }
            }
            LabeledContent("Game Changer") {
                Text(facts.isGameChanger ? "Yes" : "No")
            }
            if let rank = facts.edhrecRank {
                LabeledContent("EDHREC Rank") {
                    Text(verbatim: "#\(rank.formatted())")
                }
            }
        }
    }

    private func moreSection(_ facts: CardFacts) -> some View {
        Section("More") {
            if let printingID = summary.printingID ?? printings.first?.id {
                NavigationLink("Rulings") {
                    CardRulingsView(cardName: name, printingID: printingID)
                }
            }
            NavigationLink("Formats") {
                CardFormatsView(cardName: name, legalities: facts.legalities)
            }
            if !facts.relatedCards.isEmpty {
                NavigationLink {
                    RelatedCardsView(cardName: name, cards: facts.relatedCards)
                } label: {
                    LabeledContent("Related Cards") {
                        Text(facts.relatedCards.count, format: .number)
                    }
                }
            }
            LabeledContent("Reserved List") {
                Text(facts.isReserved ? "Yes" : "No")
            }
        }
    }

    /// The pages about the selected variant, or about any other one until its own have loaded.
    @ViewBuilder
    private func linksSection(_ selection: CardCarouselItem) -> some View {
        let printing = printings.first { $0.summary.printingID == selection.summary.printingID }
        if let links = selection.summary.links ?? printing?.summary.links ?? printings.first?.summary.links {
            Section("Links") {
                linkRow("Scryfall", url: links.scryfall)
                linkRow("EDHREC", url: links.edhrec)
                linkRow("TCGplayer", url: links.tcgplayer)
            }
        }
    }

    @ViewBuilder
    private func linkRow(_ name: String, url: URL?) -> some View {
        if let url {
            Link(destination: url) {
                HStack {
                    Text(verbatim: name)
                        .foregroundStyle(Color.primary)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.footnote.weight(.semibold))
                        // Links would tint the tertiary style.
                        .foregroundStyle(Color(uiColor: .tertiaryLabel))
                }
            }
        }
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
                Button {
                    reveal(stack.card)
                } label: {
                    HStack {
                        LabeledContent {
                            Text(stack.quantity, format: .number)
                                .monospacedDigit()
                                .accessibilityLabel("Quantity: \(stack.quantity)")
                        } label: {
                            DestinationLabel(node: stack.card.container)
                            printingDescription(of: stack.card)
                        }
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }

    /// Closes the details and shows the card where it's kept.
    private func reveal(_ card: CollectionCard) {
        // While the details are still in front, because this doesn't animate.
        navigator.reveal(card)
        if navigator.sheet == nil {
            dismiss()
        } else {
            // The details are in front of another sheet, like the one for adding a card. This closes both at once.
            navigator.sheet = nil
        }
    }

    private func printingDescription(of card: CollectionCard) -> Text {
        let printing = "\(card.setCode.uppercased()) #\(card.collectorNumber)"
        let finish = String(localized: card.finish.name(with: card.foilTreatment))
        let details = [printing, finish] + (card.language == .english ? [] : [card.language.name])
        return Text(verbatim: details.joined(separator: " · "))
    }
}

/// The name of a card with its cost on the right, or below it if the text is very large.
private struct NameAndCost<Name: View, Cost: View>: View {
    @ViewBuilder let name: Name
    @ViewBuilder let cost: Cost

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        layout {
            name
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            cost
                // The name wraps instead.
                .layoutPriority(1)
        }
    }
}

private extension CardFacts.Face {
    /// The numbers in the corner of the card, if it has any. Only one kind of card has each of them.
    var stats: (text: String, spokenText: LocalizedStringKey)? {
        if let power, let toughness {
            return ("\(power) / \(toughness)", "Power: \(power), Toughness: \(toughness)")
        }
        if let loyalty {
            return (loyalty, "Loyalty: \(loyalty)")
        }
        return defense.map { ($0, "Defense: \($0)") }
    }
}
