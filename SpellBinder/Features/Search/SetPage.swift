import SwiftData
import SwiftUI

/// Every card in a set, in the same grid as the user's own cards. Tapping one shows it large, with buttons for its details and to
/// add it.
///
/// While selecting, tapping one selects it instead, to add all of them to something at once.
struct SetPage: View {
    /// Everything that decides which groups there are.
    private struct GroupsID: Equatable {
        /// Changes along with the filters.
        let cards: ObjectIdentifier
        let cardCount: Int
        let searchText: String
        let sorting: CardSorting
        let grouping: CardGrouping
    }

    private struct LoadID: Equatable {
        let filters: CardFilters
        let retryCount: Int
    }

    // Leaves out what's the same for every card in a set.
    private static let groupings = CardGrouping.allCases.filter { $0 != .set }

    let set: ScryfallClient.CardSet

    @Environment(CollectionNavigator.self) private var navigator
    @Environment(CardPrices.self) private var prices
    // Not saved. Cards load by number, so in any other order, they would move around while the rest load.
    @State private var sorting = CardSorting(criterion: .set)
    @State private var grouping = CardGrouping.ungrouped
    @State private var filters = CardFilters()
    /// Stays, so that the cards are right back once there are no more filters.
    @State private var allCards: SetCards
    /// The ones that match the filters, if there are any.
    @State private var matchingCards: SetCards?
    /// How often the user asked to load the cards again.
    @State private var retryCount = 0
    @State private var scroller = ListScroller()
    @State private var searchText = ""
    @FocusState private var isSearchFocused: Bool
    /// The ones to show, which the search finds if there is one. Not computed by the view, because searching and sorting
    /// thousands of cards takes a moment.
    @State private var cards: [CollectionCard] = []
    /// Has all of those.
    @State private var groups: [CardGroup] = []
    @State private var pageCollapsedGroups = PageCollapsedGroups()
    @State private var visibleGroup = VisibleCardGroup()
    @State private var cardPresenter = CardPresenter()
    @State private var isSelecting = false
    /// Has a copy of each selected card.
    @State private var selection: [CollectionCard.ID: Int] = [:]
    @State private var isAdding = false

    init(set: ScryfallClient.CardSet) {
        self.set = set
        _allCards = State(initialValue: SetCards(set))
    }

    private var setCards: SetCards { matchingCards ?? allCards }

    private var isSearching: Bool { NameQuery(searchText) != nil }

    private var collapsedGroups: CollapsedCardGroups { pageCollapsedGroups[isSearching: isSearching] }

    /// Whether the user can use the whole page, including its search bar.
    private var isInFront: Bool {
        cardPresenter.presentation == nil && !cardPresenter.isShowingDetails && navigator.sheet == nil && !isSelecting && !isAdding
    }

    private var shownFilters: Binding<CardFilters> {
        Binding {
            filters
        } set: { newFilters in
            filters = newFilters
            matchingCards = newFilters.terms.isEmpty ? nil : SetCards(set, filters: newFilters)
        }
    }

    var body: some View {
        list
            .largeCard(cardPresenter, actions: LargeCardActions(onAdd: add)) {
                largeCardPages
            }
            .task(id: LoadID(filters: filters, retryCount: retryCount)) {
                await setCards.load(updating: prices)
            }
            .onChange(
                of: GroupsID(
                    cards: ObjectIdentifier(setCards),
                    cardCount: setCards.cards.count,
                    searchText: searchText,
                    sorting: sorting,
                    grouping: grouping
                ),
                initial: true
            ) {
                let search = NameQuery(searchText)
                cards = setCards.cards
                    .filter { search?.matches($0) ?? true }
                    .sorted(using: sorting.descriptors)
                groups = grouping.groups(of: sorting.stacks(of: cards, prices: prices), sorting: sorting)
            }
            .overlay {
                if setCards.cards.isEmpty {
                    placeholder
                } else if cards.isEmpty, isLoaded {
                    ContentUnavailableView(
                        "No Results for “\(searchText)”",
                        systemImage: "magnifyingglass",
                        description: filters.activeCount > 0 ? Text(NoMatchingCardsView.hint) : nil
                    )
                }
            }
            .collapsingHeader(activeCount: filters.activeCount + (isSearching ? 1 : 0)) {
                // Without capturing them, the chip wouldn't notice when they change.
                CollectionContentsChip(
                    nodes: [],
                    cards: cards,
                    // Only matters for nodes.
                    isSearching: false,
                    filters: filters,
                    visibleGroup: visibleGroup
                ) { [collapsedGroups, groups, selection] id in
                    collapsedGroups.contains(id)
                        ? nil
                        : groups.first { $0.id == id }?.summary(
                            selection: isSelecting ? selection : nil,
                            prices: prices
                        )
                } onTapGroup: { id in
                    visibleGroup.scrollList(to: id, among: groups, sectionsAfter: sectionsAfterGroups)
                }
            } header: {
                VStack(alignment: .leading, spacing: 8) {
                    PageSearchBar(
                        name: set.name,
                        text: $searchText,
                        isFocused: $isSearchFocused,
                        // The selection would lose whatever another search doesn't find.
                        isLocked: isSelecting
                    )
                    CollectionViewChips(
                        sorting: $sorting,
                        grouping: $grouping,
                        filters: shownFilters,
                        scope: .set,
                        groupings: Self.groupings,
                        onOpen: { isSearchFocused = false }
                    )
                    // The selection would lose whatever other filters hide.
                    .disabled(isSelecting)
                }
            } button: {
                CollapsedViewChips()
            }
            .sheet(isPresented: $isAdding) {
                AddCardsView(set: set, cards: selectedPrintings) {
                    isSelecting = false
                }
            }
            // Names the back button of the next page. The toolbar shows a larger title instead.
            .navigationTitle(set.name)
            .navigationSubtitle(set.releaseDate.map { Text($0, format: .dateTime.year().month().day()) } ?? Text(verbatim: ""))
            .toolbarTitleDisplayMode(.inline)
            // Keeps the title on the left, next to the back button.
            .toolbarRole(.editor)
            .navigationBarBackButtonHidden(isSelecting)
            .toolbar {
                ToolbarItem(placement: .title) {
                    PageTitle(set.name)
                }
                if isSelecting {
                    selectionToolbar
                } else {
                    toolbar
                }
            }
            .onChange(of: isInFront) {
                // Otherwise the keyboard would come back along with the page.
                if !isInFront {
                    isSearchFocused = false
                }
            }
            .onChange(of: isSelecting) {
                if !isSelecting {
                    selection = [:]
                }
            }
            // For cards and selecting all of them, but not for clearing the selection when it ends.
            .sensoryFeedback(.impact(weight: .light), trigger: selection) { _, _ in isSelecting }
    }

    private var list: some View {
        List {
            ForEach(groups) { group in
                CardGroupSection(
                    group: group,
                    collapsedGroups: $pageCollapsedGroups[isSearching: isSearching],
                    selection: isSelecting ? $selection : nil,
                    isAtTop: group.name == nil,
                    catalog: catalog
                ) {}
            }
            loadingStatus
        }
        // An empty list would be white otherwise.
        .scrollContentBackground(.hidden)
        .background(Color(uiColor: .systemGroupedBackground))
        .belowCollapsingHeader()
        .scrollDismissesKeyboard(.immediately)
        .listScroller(scroller)
        .tracksVisibleGroup(visibleGroup, among: groups, sectionsAfter: sectionsAfterGroups)
        .onChange(of: searchText) {
            pageCollapsedGroups.didChangeSearch()
            scroller.scrollToTop()
        }
        .onChange(of: sorting, scroller.scrollToTopAfterUpdate)
        .onChange(of: grouping) {
            pageCollapsedGroups.didChangeGrouping()
            scroller.scrollToTopAfterUpdate()
        }
    }

    /// There's one for the `loadingStatus`.
    private var sectionsAfterGroups: Int { setCards.phase == .loaded ? 0 : 1 }

    /// Goes below the cards until there are no more to load.
    @ViewBuilder
    private var loadingStatus: some View {
        switch setCards.phase {
        case .loading:
            loadingRows(count: setCards.cards.isEmpty ? LoadingCardGrid.rowCount : 1)
        case .loaded:
            EmptyView()
        case .failed:
            if !setCards.cards.isEmpty {
                statusRow {
                    Button("Couldn’t load more. Try again.") {
                        retryCount += 1
                    }
                }
            }
        }
    }

    /// In the same places as the rows of a `CardGroupSection`.
    private func loadingRows(count: Int) -> some View {
        Section {
            ForEach(0..<count, id: \.self) { index in
                LoadingCardRow(labelLineCount: 2)
                    .padding(.horizontal)
                    .padding(.top, setCards.cards.isEmpty && index == 0 ? 0 : 6)
                    .padding(.bottom, 6)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .selectionDisabled()
        }
        .listSectionMargins(.horizontal, 0)
    }

    private func statusRow(@ViewBuilder content: () -> some View) -> some View {
        Section {
            content()
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
        }
    }

    /// What to show if there are no cards, unless they're still loading.
    @ViewBuilder
    private var placeholder: some View {
        switch setCards.phase {
        case .loading:
            EmptyView()
        case .loaded where matchingCards != nil:
            NoMatchingCardsView()
        case .loaded:
            ContentUnavailableView("No Cards Yet", systemImage: "rectangle.stack")
        case .failed:
            LoadFailedView {
                retryCount += 1
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button("Select", systemImage: "checkmark.circle") {
                withAnimation {
                    isSelecting = true
                }
            }
            .disabled(cards.isEmpty)
        }
    }

    @ToolbarContentBuilder
    private var selectionToolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button(role: .close) {
                withAnimation {
                    isSelecting = false
                }
            }
        }
        ToolbarItem(placement: .primaryAction) {
            Button(isEverythingSelected ? "Deselect All" : "Select All") {
                withAnimation {
                    selection = isEverythingSelected
                        ? [:]
                        : Dictionary(uniqueKeysWithValues: cards.map { ($0.id, 1) })
                }
            }
            .font(.toolbarText)
            // Would leave out the ones that are still loading.
            .disabled(!isLoaded)
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button("Add Selected Cards", systemImage: "plus", action: addSelectedCards)
            .disabled(selection.isEmpty)
        }
    }

    private var isLoaded: Bool {
        if case .loaded = setCards.phase { true } else { false }
    }

    private var isEverythingSelected: Bool { selection.count == cards.count }

    private var selectedPrintings: [ScryfallClient.CardResult] {
        setCards.cards
            .filter { selection[$0.id] != nil }
            .compactMap { setCards.printing(withID: $0.uuid) }
    }

    /// A single card can be changed before it's added, but several can only go somewhere as they are.
    private func addSelectedCards() {
        let printings = selectedPrintings
        if printings.count == 1 {
            navigator.sheet = .chosenCard(printings[0]) {
                isSelecting = false
            }
        } else {
            isAdding = true
        }
    }

    private var catalog: CardCatalog {
        CardCatalog(
            printing: { setCards.printing(withID: $0.id) },
            onOpen: { printing, image in
                cardPresenter.open(printing.id, image: image)
            },
            onAdd: { add($0) }
        )
    }

    /// Opens the sheet for adding a single card, which starts with all of its variants. The flight takes the card there.
    private func add(_ printing: ScryfallClient.CardResult, image: Image? = nil, flight: CardFlight? = nil) {
        navigator.sheet = .card(
            destination: CardPlace(topLevelOf: .collection),
            card: TappedCard(card: printing, frame: .zero, image: image),
            flight: flight
        )
    }

    private func add(_ card: ExpandedCard, flight: CardFlight) {
        if let printing = card.item.printing {
            add(printing, image: card.image, flight: flight)
        }
    }

    /// Leaves out the groups that are collapsed.
    private var largeCardPages: LargeCardPages {
        let columnCount = CollectionCardGridRow.columnCount
        var pages: [LargeCardPages.Page] = []
        /// The cards in the same row as each one, including itself.
        var rows: [UUID: ArraySlice<CollectionCardStack>] = [:]
        for group in groups where !collapsedGroups.contains(group) {
            for start in stride(from: 0, to: group.stacks.count, by: columnCount) {
                let row = group.stacks[start..<min(start + columnCount, group.stacks.count)]
                for (column, stack) in row.enumerated() {
                    pages.append(LargeCardPages.Page(id: stack.id, column: column))
                    rows[stack.id] = row
                }
            }
        }
        func lineCount(of cardID: UUID) -> Int {
            setCards.printing(withID: cardID).map { GradedCardDetails(variant: $0).labelLineCount } ?? 1
        }
        return LargeCardPages(
            pages: pages,
            labelLineCount: pages.map { lineCount(of: $0.id) }.max()
        ) { cardID in
            guard let printing = setCards.printing(withID: cardID) else { return nil }
            var item = LargeCardItem(printing)
            // The same as in the grid.
            item.details.labelLineCount = rows[cardID]?.map { lineCount(of: $0.id) }.max() ?? 1
            return item
        }
    }
}
