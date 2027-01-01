import SwiftData
import SwiftUI

/// A sheet with everything about a card. Shows the same for every printing of it, except for which variant is
/// selected.
///
/// Loads the first printings when it appears, along with anything else that wasn't already known. The rest load once the user
/// opens the form with all of them.
struct CardDetailsView: View {
    /// A card that's being added to something.
    private struct Addition: Identifiable {
        let card: TappedCard
        /// Brings just that card to the sheet, if its variants haven't loaded yet or there are no others.
        var flight: CardFlight?

        var id: UUID { card.id }
    }

    /// The space on both sides of the sections.
    private static let margin: CGFloat = 16

    /// The printing that the sheet was opened from.
    let item: LargeCardItem
    /// That printing's image, if it has loaded.
    let image: Image?
    /// Brings that printing to its place among the variants.
    let flight: CardFlight
    /// Whether there's a button to add the card to something. Not in front of something that's already for that.
    let allowsAdding: Bool
    /// Closes this along with the screen that opened it, to show something else. Just closes this if it's `nil`.
    let onLeave: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(CardPrices.self) private var prices
    @Environment(CollectionNavigator.self) private var navigator
    /// Every copy of any printing that the user owns.
    @Query private var ownedCards: [CollectionCard]
    /// The printings that have loaded, in the order of `CardPrintingOrder`.
    @State private var printings: [LargeCardItem] = []
    /// What the printings have in common, once the first ones have loaded.
    @State private var loadedFacts: CardFacts?
    /// Where to load more from, if there are any.
    @State private var nextPrintings: URL?
    /// How many there are, including the ones that haven't loaded.
    @State private var totalPrintingCount = 0
    /// Whether the last page that was asked for didn't load.
    @State private var didFailToLoadPrintings = false
    @State private var isLoadingRemainingPrintings = false
    /// How often a sheet asked for the rest.
    @State private var remainingLoadCount = 0
    /// The variant that's shown next to the grid of the others. Starts with `item`.
    @State private var selectedID: UUID
    /// Shows a variant large. Its details are already open.
    @State private var cardPresenter = CardPresenter(showsDetailsButton: false)
    @State private var variantPresenter = CardVariantPresenter()
    @Namespace private var variantNamespace
    @State private var addition: Addition?
    @Namespace private var addNamespace
    /// Whether that's in front of the button that it zoomed out of.
    @State private var isAddButtonCovered = false
    @Environment(FlippedCards.self) private var flippedCards: FlippedCards?
    private var labelHeight = GradedCardLabelHeight()

    init(
        item: LargeCardItem,
        image: Image?,
        flight: CardFlight,
        allowsAdding: Bool,
        onLeave: (() -> Void)? = nil
    ) {
        let item = item.asVariant
        self.item = item
        self.image = image
        self.flight = flight
        self.allowsAdding = allowsAdding
        self.onLeave = onLeave
        _selectedID = State(initialValue: item.id)
        _ownedCards = Query(filter: CollectionCard.isPrinting(of: item.summary.oracleID, in: .collection))
    }

    private var summary: CardSummary { item.summary }

    /// `nil` until they load. They're the same for every printing.
    private var facts: CardFacts? { summary.facts ?? loadedFacts }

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
                .safeAreaInset(edge: .bottom, alignment: .trailing) {
                    if allowsAdding {
                        addButton(selection, variants: variants, width: contentWidth)
                            // The same place that the toolbar would put it in.
                            .padding(.trailing, 28)
                            .padding(.bottom, -6)
                    }
                }
            }
            // Makes the small title easier to read than the soft style does. Also for the pages that this opens.
            .scrollEdgeEffectStyle(.hard, for: .top)
            // There's no close button, so this shows how to close the sheet.
            .presentationDragIndicator(.visible)
            .cardVariantForm(
                variantPresenter,
                cardName: name,
                variants: variants,
                hasMore: nextPrintings != nil,
                didFailToLoadMore: didFailToLoadPrintings,
                selectedID: selectedID,
                namespace: variantNamespace,
                reduceMotion: reduceMotion,
                onLoadMore: loadMore,
                onSelect: select
            )
        }
        .largeCard(cardPresenter) { _ in selection }
        // Not one of the navigator's sheets, because those can't open in front of this one.
        .sheet(item: $addition) {
            isAddButtonCovered = false
        } content: { addition in
            AddCardView(
                destination: CardPlace(topLevelOf: .collection),
                card: addition.card,
                knownPrintings: CardVariantPicker.KnownPrintings(
                    cards: addition.flight == nil ? addableVariants(variants).compactMap(\.printing) : [],
                    hasMore: nextPrintings != nil,
                    didFailToLoadMore: didFailToLoadPrintings,
                    onLoadMore: loadMore,
                    spread: variantPresenter.spread
                ),
                flight: addition.flight,
                isAboveSheet: true
            )
            .navigationTransition(.zoom(sourceID: "add", in: addNamespace))
            .task {
                // Any earlier, and it would show while the other one turns into the sheet.
                try? await Task.sleep(for: .seconds(0.5))
                if !Task.isCancelled {
                    isAddButtonCovered = true
                }
            }
        }
        .onChange(of: addition?.id) {
            // It was closed while the cards were still on their way.
            if addition == nil {
                Task { await variantPresenter.spread.finish() }
            }
        }
        .onChange(of: navigator.visit, leave)
        .task {
            await loadFirstPrintings()
        }
        // Not in the form, because it doesn't have to start over if the user closes that in the meantime.
        .task(id: remainingLoadCount) {
            if remainingLoadCount > 0 {
                await loadRemainingPrintings()
            }
        }
    }

    /// Loads the first printings, which are enough for the small grid. Scryfall also says how many there are in total.
    private func loadFirstPrintings() async {
        guard let oracleID = summary.oracleID else { return }
        didFailToLoadPrintings = false
        do {
            let page = try await ScryfallClient.firstPrintings(oracleID: oracleID)
            var cards = page.data
            // The user's own card can be on a later page, but it can't be added without this.
            if page.nextPage != nil, item.printing == nil, !cards.contains(where: { $0.id == item.id }) {
                cards += (try? await ScryfallClient.cards(ids: [item.id])) ?? []
            }
            // Everything waits for these too, so that it can appear and move into place at once.
            await variantPresenter.loadImages(
                from: variants(including: cards.map { LargeCardItem($0) }.sorted { $0.printingOrder < $1.printingOrder }),
                selectedID: selectedID
            )
            // The grid takes long enough to appear that the card would get stuck on its way. The place where it lands also moves
            // once the text is there.
            await flight.waitUntilEnd()
            guard !Task.isCancelled else { return }
            add(cards, from: page)
        } catch {
            didFailToLoad()
        }
    }

    private func loadMore() {
        if !isLoadingRemainingPrintings {
            remainingLoadCount += 1
        }
    }

    /// Loads all other printings, which only the sheets with all of them need. Only basic lands and a few others have that many.
    private func loadRemainingPrintings() async {
        guard nextPrintings != nil else { return }
        isLoadingRemainingPrintings = true
        defer { isLoadingRemainingPrintings = false }
        didFailToLoadPrintings = false
        do {
            while let nextPrintings {
                let page = try await ScryfallClient.page(at: nextPrintings)
                guard !Task.isCancelled else { return }
                add(page.data, from: page)
                // Scryfall limits how often it can be asked.
                try await Task.sleep(for: .milliseconds(500))
            }
        } catch {
            didFailToLoad()
        }
    }

    private func add(_ cards: [ScryfallClient.CardResult], from page: ScryfallClient.CardPage) {
        // Some may have already loaded.
        let loadedIDs = Set(printings.map(\.id))
        let newPrintings = cards.filter { !loadedIDs.contains($0.id) }.map { LargeCardItem($0) }
        // Scryfall has another order for the ones that came out together.
        let sortedPrintings = (printings + newPrintings).sorted { $0.printingOrder < $1.printingOrder }
        // The text and the small grid can both get another height. This way, everything below them moves just once.
        withAnimation(.smooth(duration: 0.35)) {
            loadedFacts = loadedFacts ?? page.data.first?.facts
            printings = sortedPrintings
            nextPrintings = page.nextPage
            totalPrintingCount = page.totalCards ?? totalPrintingCount
        }
    }

    private func didFailToLoad() {
        // It only gets canceled when the sheet closes.
        guard !Task.isCancelled else { return }
        withAnimation(.easeOut(duration: 0.2)) {
            didFailToLoadPrintings = true
        }
    }

    // MARK: - Adding

    /// Opens the sheet for adding the card, which starts with all of its variants. The sheet zooms out of the button.
    ///
    /// Not in the toolbar, because the sheet often zooms out of the whole toolbar then.
    private func addButton(_ selection: LargeCardItem, variants: [LargeCardItem], width: CGFloat) -> some View {
        // The user's own cards need to load first.
        let printing = selection.printing
        // Filled with the accent color, like the buttons that confirm a sheet.
        let label = Label("Add Card", systemImage: "plus")
            .labelStyle(.iconOnly)
            .font(.title2)
            .foregroundStyle(printing == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.white))
            .frame(width: 48, height: 48)
            .contentShape(.circle)
        let tint = printing == nil ? nil : Color.accentColor
        return Button {
            if let printing {
                add(printing, selection: selection, variants: variants, width: width)
            }
        } label: {
            label
        }
        .buttonStyle(.plain)
        .glassBackground(in: .circle, tint: tint)
        .matchedTransitionSource(id: "add", in: addNamespace) { source in
            source.clipShape(.rect(cornerRadius: 24))
        }
        .disabled(printing == nil)
        // The one that the sheet zooms out of stays hidden until that's gone, but its place can be seen while it slides down.
        .background {
            if isAddButtonCovered {
                label
                    .glassBackground(in: .circle, tint: tint)
                    .accessibilityHidden(true)
            }
        }
        // Any larger, and the icon wouldn't fit.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    /// The variants that have loaded, so that they can be added.
    private func addableVariants(_ variants: [LargeCardItem]) -> [LargeCardItem] {
        variants.filter { $0.printing != nil }
    }

    /// The cards on screen move to their places among the variants in the sheet, which are in the same order. If there's nothing to
    /// choose from yet, it's just the selected one.
    private func add(
        _ printing: ScryfallClient.CardResult,
        selection: LargeCardItem,
        variants: [LargeCardItem],
        width: CGFloat
    ) {
        // It was tapped twice.
        guard addition == nil else { return }
        let placeholder = selection.id == item.id ? image : nil
        let image = variantPresenter.images[selection.id] ?? placeholder
        let card = TappedCard(card: printing, frame: .zero, image: image)
        let addableVariants = addableVariants(variants)
        guard !printings.isEmpty, addableVariants.count > 1 else {
            cardPresenter.fly(selection, image: image, label: selection.details) { _, flight in
                addition = Addition(card: card, flight: flight)
            }
            return
        }
        variantPresenter.openGrid(
            of: addableVariants,
            selection: selection,
            marksSelection: false,
            placeholder: placeholder,
            width: width,
            labelHeight: labelHeight,
            flippedCards: flippedCards,
            // The cards could have scrolled away.
            reduceMotion: reduceMotion || cardPresenter.sourceFrame(of: selection.id) == nil
        ) {
            addition = Addition(card: card)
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
        VStack(spacing: 0) {
            if let titleCost {
                SymbolText(titleCost, style: .titleCost)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            // Looks like a `PageTitle`, but grows with the user's text size, because there's room for that here.
            Text(name)
                .font(.system(.title, design: .rounded, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        // Moves it up into the space for buttons, because there are none.
        .padding(.top, titleCost == nil ? -24 : -34)
    }

    /// What the card costs. `nil` if it's free or has several sides, because each of those has its own cost next to its
    /// name.
    private var titleCost: String? {
        guard let faces = facts?.faces, faces.count == 1, let manaCost = faces[0].manaCost else { return nil }
        return manaCost.isEmpty ? nil : manaCost
    }

    private var largeSubtitle: some View {
        Text(typeLine.isEmpty ? "Legendary Creature" : typeLine)
            .font(.body)
            .foregroundStyle(.secondary)
            .redacted(reason: typeLine.isEmpty ? .placeholder : [])
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            // Moves it closer to the title than the toolbar does.
            .padding(.top, -6)
            .padding(.bottom, 8)
    }

    /// Empty until it loads.
    private var typeLine: String {
        (facts?.faces ?? []).compactMap(\.typeLine).joined(separator: " // ")
    }

    @ViewBuilder
    private var overviewSection: some View {
        let faces = overviewFaces
        // By position, so that they take the places of their placeholders and just change the height.
        ForEach(faces.indices, id: \.self) { index in
            Section {
                // A single row, so that there are no separators.
                VStack(alignment: .leading, spacing: 12) {
                    if let face = faces[index] {
                        if let facts, facts.faces.count > 1 {
                            title(of: face)
                        }
                        text(of: face)
                    } else {
                        // About as much as most cards have, so that not much moves once it loads.
                        Text(verbatim: String(repeating: "Rules text ", count: 12))
                            .redacted(reason: .placeholder)
                            .accessibilityLabel("Loading")
                    }
                }
            }
            // The variants belong to it. They have some space of their own.
            .listSectionSpacing(0)
            .listSectionMargins(.bottom, index == faces.count - 1 ? 0 : 8)
        }
    }

    /// The sides of the card that have something to show. While they load, there's a `nil` for each of them.
    private var overviewFaces: [CardFacts.Face?] {
        guard let facts else {
            // Without an ID, nothing can load.
            guard summary.oracleID != nil else { return [] }
            return Array(repeating: nil, count: Set(summary.name.components(separatedBy: " // ")).count)
        }
        // The toolbar has the rest of what's on a card with just one side.
        return facts.faces.count > 1 ? facts.faces : facts.faces.filter { hasText($0) }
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

    /// Every printing that has loaded, the one that the sheet was opened from, and any others that the user owns, in the
    /// order of `CardPrintingOrder`.
    private var variants: [LargeCardItem] { variants(including: printings) }

    /// The same for any `printings` in that order.
    private func variants(including printings: [LargeCardItem]) -> [LargeCardItem] {
        var variants = printings
        // The rest haven't loaded yet, or Scryfall left them out.
        var ids = Set(printings.map(\.id))
        let ownVariants = ownedCards.map { CollectionCardStack($0).largeCardItem(with: prices).asVariant }
        let missingVariants = ([item] + ownVariants).filter { ids.insert($0.id).inserted }
        for variant in missingVariants {
            let index = variants.firstIndex { variant.printingOrder < $0.printingOrder }
            variants.insert(variant, at: index ?? variants.endIndex)
        }
        return variants
    }

    /// Only until the first ones are there. The rest go below those.
    private var areVariantsLoading: Bool {
        // Without an ID, nothing can load.
        printings.isEmpty && !didFailToLoadPrintings && summary.oracleID != nil
    }

    private func select(_ variantID: UUID) {
        variantPresenter.swap($selectedID, with: variantID, in: variants, reduceMotion: reduceMotion)
    }

    private func variantsSection(
        _ variants: [LargeCardItem],
        selection: LargeCardItem,
        width: CGFloat
    ) -> some View {
        Section {
            CardVariantsView(
                variants: variants,
                // Some of the user's own cards may be on a page that hasn't loaded, so those can't be added to this.
                totalCount: nextPrintings == nil ? variants.count : max(totalPrintingCount, variants.count),
                isLoading: areVariantsLoading,
                selection: selection,
                width: width,
                placeholder: selection.id == item.id ? image : nil,
                isSelectionHidden: selection.id == item.id && flight.isFlying,
                namespace: variantNamespace,
                onSelect: { select($0.id) }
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
            if didFailToLoadPrintings, printings.isEmpty {
                Button("Couldn’t load everything. Try again.") {
                    Task { await loadFirstPrintings() }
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
    private func linksSection(_ selection: LargeCardItem) -> some View {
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

    // MARK: - Owned copies

    /// The user's copies, with the ones that are the same and in the same place together.
    private var copiesSection: some View {
        Section("Owned copies") {
            let stacks = CollectionCardStack.stacksByPlace(of: ownedCards)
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
                            DestinationLabel(place: stack.card.place)
                            printingDescription(of: stack.card)
                        }
                        if canLeave {
                            Image(systemName: "chevron.right")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.tertiary)
                                .accessibilityHidden(true)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                // Not `disabled`, because that would dim it.
                .allowsHitTesting(canLeave)
                .accessibilityRemoveTraits(canLeave ? [] : .isButton)
            }
        }
    }

    /// Whether the owned copies can be opened. Not in front of a form or scanned cards, because leaving would lose those.
    private var canLeave: Bool { allowsAdding }

    /// Closes the details and shows the card where it's kept.
    private func reveal(_ card: CollectionCard) {
        // While the details are still in front, because this doesn't animate.
        navigator.reveal(card)
        leave()
    }

    private func leave() {
        if let onLeave {
            onLeave()
        } else {
            dismiss()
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
