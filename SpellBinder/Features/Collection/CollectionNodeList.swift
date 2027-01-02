import SwiftData
import SwiftUI

/// Everything directly inside a node, or at the top level of a library: nodes first, then cards. The top
/// level also has the user's favorite cards or grails above that. If the cards are grouped, each group has a section
/// that can be collapsed.
/// Tapping a node opens it, dragging one moves it among the others, and swiping one deletes it. Tapping a card
/// shows it large.
/// While selecting, tapping either one selects it instead.
///
/// While there are filters, it only shows the cards that match them, and the nodes with such a card anywhere inside.
/// While the user is searching, it shows the nodes and cards with matching names instead, no matter how far inside they are.
struct CollectionNodeList: View {
    private struct Selection: Equatable {
        var nodeIDs: Set<CollectionNode.ID> = []
        /// How many copies of each card, for the ones that have any selected. Separate from the nodes,
        /// because the list only knows about its rows, and each has several cards.
        var cardQuantities: [CollectionCard.ID: Int] = [:]

        var isEmpty: Bool { nodeIDs.isEmpty && cardQuantities.isEmpty }
    }

    let place: CardPlace
    /// How to sort the cards here. The nodes are always in the user's own order.
    @Binding var sorting: CardSorting
    @Binding var grouping: CardGrouping
    @Binding var filters: CardFilters
    @Binding var searchText: String
    /// `nil` if the user isn't searching.
    private let search: NameQuery?

    @Environment(\.modelContext) private var modelContext
    @Environment(CollectionNavigator.self) private var navigator
    @Environment(CardPrices.self) private var prices
    @Query private var allNodes: [CollectionNode]
    /// Only sorted as far as `sorting.descriptors` can.
    @Query private var allCards: [CollectionCard]
    /// Every card in the library while the user is searching, in the same order.
    @Query private var libraryCards: [CollectionCard]
    @FocusState private var isSearchFocused: Bool
    @State private var scroller = ListScroller()
    /// The ones while browsing are saved whenever they change. Not in `@AppStorage`, because that wouldn't animate.
    @State private var pageCollapsedGroups: PageCollapsedGroups
    @State private var visibleGroup = VisibleCardGroup()
    @State private var cardPresenter = CardPresenter()
    @State private var favoritePresenter = CardPresenter()
    @State private var keptFavorites = KeptFavorites()
    @State private var isSelecting = false
    @State private var selection = Selection()
    @State private var deletion: CollectionDeletion?
    @State private var isConfirmingDeletion = false
    @State private var export: CollectionExport?
    @State private var isExporting = false
    /// The list's global frame, including the parts behind the bars.
    @State private var frame = CGRect.zero
    /// The items to choose a new place for, while the sheet for that is open.
    @State private var transferredItems: CollectionItems?

    init(
        place: CardPlace,
        sorting: Binding<CardSorting>,
        grouping: Binding<CardGrouping>,
        filters: Binding<CardFilters>,
        searchText: Binding<String>
    ) {
        let search = NameQuery(searchText.wrappedValue)
        let descriptors = sorting.wrappedValue.descriptors
        self.place = place
        _sorting = sorting
        _grouping = grouping
        _pageCollapsedGroups = State(initialValue: PageCollapsedGroups(browsing: CollapsedCardGroups(savedFor: place)))
        _filters = filters
        _searchText = searchText
        self.search = search
        _allNodes = Query(filter: CollectionNode.isDirectly(at: place))
        _allCards = Query(filter: CollectionCard.isDirectly(at: place), sort: descriptors)
        _libraryCards = Query(
            filter: search == nil ? .false : CollectionCard.isAnywhere(in: place.library),
            sort: descriptors
        )
    }

    private var isFiltered: Bool { filters.activeCount > 0 }
    private var isSearching: Bool { search != nil }

    private var collapsedGroups: CollapsedCardGroups { pageCollapsedGroups[isSearching: isSearching] }

    /// The ones to show, in order. Goes through every card inside them if there are filters, so don't read this more often than
    /// necessary.
    private var nodes: [CollectionNode] {
        var nodes = allNodes.inManualOrder()
        if let search {
            nodes = nodes.withDescendants.filter { search.matches($0.name) }
        }
        guard isFiltered else { return nodes }
        let matcher = CardFilterMatcher(filters)
        return nodes.filter { node in
            node.containsCard { matcher.matches(prices.filterable($0)) }
        }
    }

    /// The same for the cards.
    private var cards: [CollectionCard] {
        let cards = search.map(foundCards) ?? allCards
        guard isFiltered else { return cards }
        let matcher = CardFilterMatcher(filters)
        return cards.filter { matcher.matches(prices.filterable($0)) }
    }

    /// The cards with matching names, here or further inside.
    private func foundCards(for search: NameQuery) -> [CollectionCard] {
        let cards = libraryCards.filter(search.matches)
        // Everything in the library is somewhere inside its top level.
        guard let parent, !cards.isEmpty else { return cards }
        let nodes = Set([parent].withDescendants)
        return cards.filter { $0.container.map(nodes.contains) ?? false }
    }

    /// Whether some cards may only be left out because not everything about them has loaded yet.
    private var isMissingTraits: Bool {
        allCards.contains(where: prices.isMissingTraits)
            || allNodes.contains { $0.containsCard(where: prices.isMissingTraits) }
    }

    /// `nil` for the top level.
    private var parent: CollectionNode? { place.node }

    var body: some View {
        let nodes = nodes
        let cards = cards
        let groups = grouping.groups(of: sorting.stacks(of: cards, prices: prices), sorting: sorting)
        let revealedRow = revealedRow(in: groups)
        ScrollViewReader { reader in
            // Has no selection otherwise, because a node's row would stay highlighted after going back.
            List(selection: isSelecting ? $selection.nodeIDs : nil) {
                // They would also be among the results.
                if parent == nil, !isSearching {
                    // Its cards can be from anywhere in the library, so they can't be selected here.
                    FavoritesSection(
                        library: place.library,
                        presenter: favoritePresenter,
                        keptFavorites: keptFavorites,
                        filters: filters
                    )
                        .selectionDisabled()
                        .disabled(isSelecting)
                }
                if !nodes.isEmpty {
                    Section {
                        ForEach(nodes) { node in
                            NavigationLink(value: node) {
                                CollectionNodeRow(node: node, filters: filters, listFrame: frame)
                            }
                        }
                        // Hides the drag handles that rows would have while selecting. There's no telling where a node should go
                        // among the ones that the filters hide, and search results can be from different places.
                        .onMove(perform: isSelecting || isFiltered || isSearching ? nil : { source, destination in
                            nodes.move(from: source, to: destination)
                            try? modelContext.save()
                        })
                    } header: {
                        header
                    }
                }
                if grouping != .ungrouped, nodes.isEmpty, parent == nil, !groups.isEmpty {
                    // The groups have their own headers.
                    Section {
                    } header: {
                        cardGridHeader
                    }
                    .listSectionMargins(.horizontal, 0)
                }
                ForEach(groups) { group in
                    let isBelowHeader = group.name == nil && nodes.isEmpty
                    CardGroupSection(
                        group: group,
                        collapsedGroups: $pageCollapsedGroups[isSearching: isSearching],
                        selection: isSelecting ? $selection.cardQuantities : nil,
                        // Only the top level has a header.
                        isAtTop: isBelowHeader && parent != nil
                    ) {
                        if isBelowHeader {
                            cardGridHeader
                        }
                    }
                }
            }
            // An empty list would be white otherwise.
            .scrollContentBackground(.hidden)
            .background(Color(uiColor: .systemGroupedBackground))
            .environment(\.editMode, .constant(isSelecting ? .active : .inactive))
            .belowCollapsingHeader()
            .scrollDismissesKeyboard(.immediately)
            .listScroller(scroller)
            .tracksVisibleGroup(visibleGroup, among: groups)
            .onGeometryChange(for: CGRect.self) { geometry in
                let frame = geometry.frame(in: .global)
                let insets = geometry.safeAreaInsets
                return CGRect(
                    x: frame.minX,
                    y: frame.minY - insets.top,
                    width: frame.width,
                    height: frame.height + insets.top + insets.bottom
                )
            } action: { frame in
                self.frame = frame
            }
            .task(id: revealedRow) {
                await reveal(revealedRow, in: groups, with: reader)
            }
            .task(id: navigator.revealedID) {
                await showRevealedCard()
            }
            .onChange(of: searchText) {
                pageCollapsedGroups.didChangeSearch()
                scroller.scrollToTop()
            }
            .onChange(of: filters, scroller.scrollToTopAfterUpdate)
            .onChange(of: sorting, scroller.scrollToTopAfterUpdate)
            .onChange(of: grouping) {
                pageCollapsedGroups.didChangeGrouping()
                scroller.scrollToTopAfterUpdate()
            }
        }
        .collectionLargeCard(cardPresenter, library: place.library) {
            groups.filter { !collapsedGroups.contains($0) }
        }
        .background {
            if parent == nil {
                LargeFavoriteCard(
                    library: place.library,
                    presenter: favoritePresenter,
                    keptFavorites: keptFavorites,
                    filters: filters
                )
            }
        }
        .overlay {
            if isSearching {
                if nodes.isEmpty, groups.isEmpty {
                    ContentUnavailableView(
                        "No Results for “\(searchText)”",
                        systemImage: "magnifyingglass",
                        description: isFiltered ? Text(NoMatchingCardsView.hint) : nil
                    )
                }
            } else if isFiltered {
                if nodes.isEmpty, groups.isEmpty {
                    NoMatchingCardsView(isMissingDetails: isMissingTraits)
                }
            } else if isEmpty {
                ContentUnavailableView(
                    "No Cards Yet",
                    systemImage: place.systemImage
                )
            }
        }
        .collapsingHeader(activeCount: filters.activeCount + (isSearching ? 1 : 0)) {
            CollectionContentsChip(
                nodes: nodes,
                cards: cards,
                isSearching: isSearching,
                filters: filters,
                visibleGroup: visibleGroup
            ) { id in
                collapsedGroups.contains(id)
                    ? nil
                    : groups.first { $0.id == id }?.summary(
                        selection: isSelecting ? selection.cardQuantities : nil,
                        prices: prices
                    )
            } onTapGroup: { id in
                visibleGroup.scrollList(to: id, among: groups)
            }
        } header: {
            VStack(alignment: .leading, spacing: 8) {
                PageSearchBar(
                    // The name of a library isn't one that the user chose.
                    name: parent?.name ?? String(localized: place.library.name).localizedLowercase,
                    text: $searchText,
                    isFocused: $isSearchFocused,
                    // The selection would lose whatever another search doesn't find.
                    isLocked: isSelecting
                )
                CollectionViewChips(
                    sorting: $sorting,
                    grouping: $grouping,
                    filters: $filters.animation(),
                    scope: .owned,
                    onOpen: { isSearchFocused = false }
                )
                // The selection would lose whatever other filters hide.
                .disabled(isSelecting)
            }
        } button: {
            CollapsedViewChips()
        }
        .sheet(item: $transferredItems) { items in
            TransferView(items: items, from: items.place ?? place) {
                isSelecting = false
            }
        }
        .collectionExporter(export, isPresented: $isExporting)
        .navigationBarBackButtonHidden(isSelecting)
        .toolbar {
            if isSelecting {
                selectionToolbar
            } else {
                toolbar
            }
        }
        .onChange(of: pageCollapsedGroups.browsing) {
            pageCollapsedGroups.browsing.save(for: place)
        }
        .onChange(of: isInFront) {
            // Otherwise the keyboard would come back along with the page.
            if !isInFront {
                isSearchFocused = false
            }
        }
        .onChange(of: isSelecting) {
            if !isSelecting {
                selection = Selection()
            }
        }
        // For nodes, cards, and selecting all of them, but not for clearing the selection when it ends.
        .sensoryFeedback(.impact(weight: .light), trigger: selection) { _, _ in isSelecting }
    }

    /// Whether the user can use the whole page, including its search bar.
    private var isInFront: Bool {
        navigator.isOpen(place) && navigator.sheet == nil && navigator.scan == nil
            && cardPresenter.presentation == nil && !isSelecting && !isExporting
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if place == CardPlace(topLevelOf: .collection) {
            ToolbarItem(placement: .topBarLeading) {
                Button("Settings", systemImage: "person") {
                    // TODO: Open the settings.
                }
            }
        }
        ToolbarItem(placement: .primaryAction) {
            optionsMenu
        }
        // In the same pill.
        ToolbarItem(placement: .primaryAction) {
            addMenu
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
                    selection = isEverythingSelected ? Selection() : everything
                }
            }
            .font(.toolbarText)
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button(selection.nodeIDs.isEmpty ? "Remove" : "Delete", systemImage: "trash") {
                deletion = CollectionDeletion(of: selectedItems)
                isConfirmingDeletion = true
            }
            .disabled(selection.isEmpty)
            .deleteConfirmation(deletion, isPresented: $isConfirmingDeletion) { deletion in
                withAnimation {
                    deletion.perform(in: modelContext)
                    isSelecting = false
                }
            }
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button("Move", systemImage: "arrow.left.arrow.right") {
                transferredItems = selectedItems
            }
            .disabled(selection.isEmpty || !canTransfer)
        }
    }

    /// Leaves out what's inside a selected node, because that goes wherever the node does.
    private var selectedItems: CollectionItems {
        func isInSelectedNode(_ place: CardPlace) -> Bool {
            isSearching && place.path.contains { selection.nodeIDs.contains($0.id) }
        }
        return CollectionItems(
            nodes: nodes.filter { selection.nodeIDs.contains($0.id) && !isInSelectedNode($0.place) },
            copies: cards.compactMap { card in
                guard !isInSelectedNode(card.place) else { return nil }
                return selection.cardQuantities[card.id].map {
                    CollectionItems.Copies(card: card, quantity: $0)
                }
            }
        )
    }

    /// Whether there's anywhere else to put the selection. Cards can always go to the other library, and something
    /// inside a node can go to the top level, but a node at the top level needs one that isn't selected too.
    private var canTransfer: Bool {
        selection.nodeIDs.isEmpty
            || parent != nil
            || nodes.contains { selection.nodeIDs.contains($0.id) && $0.parent != nil }
            || allNodes.contains { !selection.nodeIDs.contains($0.id) }
    }

    /// Goes above the first section. The top level needs it because it has no navigation title.
    @ViewBuilder
    private var header: some View {
        if parent == nil {
            Text(place.library.name)
        }
    }

    /// The same, but above cards. Lines up with the first one, instead of being further in like the headers of
    /// other sections.
    private var cardGridHeader: some View {
        header
            .padding(.leading)
            .listRowInsets(.leading, 0)
    }

    /// Whether there's nothing here, even without filters.
    private var isEmpty: Bool { allNodes.isEmpty && allCards.isEmpty }

    /// Every node, and every copy of every card.
    private var everything: Selection {
        Selection(
            nodeIDs: Set(nodes.map(\.id)),
            cardQuantities: Dictionary(uniqueKeysWithValues: cards.map { ($0.id, $0.quantity) })
        )
    }

    /// Whether every node and card is selected, even if only some of a card's copies are.
    private var isEverythingSelected: Bool {
        nodes.allSatisfy { selection.nodeIDs.contains($0.id) }
            && sorting.stacks(of: cards, prices: prices).allSatisfy { stack in
                stack.copies.contains { selection.cardQuantities[$0.id] != nil }
            }
    }

    /// Makes sure that a card that the user wants to see isn't left out by the search or the filters. Doesn't look for it if it only
    /// matters where it is on screen.
    private func showRevealedCard() async {
        guard let id = navigator.revealedID, navigator.isOpen(place) else { return }
        if !isSearching {
            guard navigator.revealedPlace == place else {
                // It's further inside, where only a search would find it.
                navigator.didReveal()
                return
            }
            guard isFiltered else { return }
        }
        // A card that was just added or changed takes a moment to get here.
        try? await Task.sleep(for: .milliseconds(200))
        guard !Task.isCancelled, navigator.revealedID == id, !cards.contains(where: { $0.uuid == id }) else { return }
        if navigator.scrollsToRevealed {
            searchText = ""
            let card = allCards.first { $0.uuid == id }
            if isFiltered, card.map({ CardFilterMatcher(filters).matches(prices.filterable($0)) }) != true {
                filters = CardFilters()
            }
        } else {
            navigator.didReveal()
        }
    }

    /// The row with the card that this list should find, if it has it.
    private func revealedRow(in groups: [CardGroup]) -> CardGridRowID? {
        // The results of a search on a page behind this one can have it too.
        guard let id = navigator.revealedID, navigator.isOpen(place) else { return nil }
        for group in groups {
            if let index = group.stacks.firstIndex(where: { $0.copies.contains { $0.uuid == id } }) {
                return .cards(groupID: group.id, start: index - index % CollectionCardGridRow.columnCount)
            }
        }
        return nil
    }

    private func reveal(_ row: CardGridRowID?, in groups: [CardGroup], with reader: ScrollViewProxy) async {
        guard let row else { return }
        let scrolls = navigator.scrollsToRevealed
        if scrolls, case .cards(let groupID, _) = row,
           let group = groups.first(where: { $0.id == groupID }),
           collapsedGroups.contains(group) {
            pageCollapsedGroups[isSearching: isSearching].toggle(group)
        }
        // The list can only scroll once it has the row.
        try? await Task.sleep(for: .milliseconds(50))
        guard !Task.isCancelled else { return }
        let stack = groups.lazy.flatMap(\.stacks).first { stack in
            stack.copies.contains { $0.uuid == navigator.revealedID }
        }
        if scrolls {
            reader.scrollTo(row, anchor: .center)
        }
        guard let stack, await cardPresenter.waitForSource(of: stack.id), scrolls || isOnScreen(stack) else {
            if !Task.isCancelled {
                navigator.didReveal()
            }
            return
        }
        guard !Task.isCancelled else { return }
        navigator.didReveal { [cardPresenter, prices] flight in
            cardPresenter.receive(
                flight,
                for: stack.id,
                label: stack.details(with: prices, showsQuantity: true)
            )
        }
    }

    /// Whether at least half of a stack is on screen, even if it's behind the bars.
    private func isOnScreen(_ stack: CollectionCardStack?) -> Bool {
        guard let stack, let stackFrame = cardPresenter.sourceFrame(of: stack.id) else { return false }
        return frame.contains(CGPoint(x: stackFrame.midX, y: stackFrame.midY))
    }

    private var optionsMenu: some View {
        Menu("Options", systemImage: "ellipsis") {
            Button("Select", systemImage: "checkmark.circle") {
                withAnimation {
                    isSelecting = true
                }
            }
            .disabled(isEmpty)
            // The top level isn't a node, so there's nothing to edit.
            if let parent {
                Button("Edit", systemImage: "pencil") {
                    navigator.sheet = .edit(parent)
                }
            }
            Button("Export", systemImage: "square.and.arrow.up") {
                // Everything that's here, no matter what the filters are.
                export = CollectionExport(
                    of: place,
                    nodes: allNodes,
                    cards: allCards,
                    sorting: sorting,
                    grouping: grouping
                )
                isExporting = true
            }
            .disabled(isEmpty)
        }
    }

    private var addMenu: some View {
        Menu("Add to \(place.library.name)", systemImage: "plus") {
            Button("Scan Cards", systemImage: "camera.viewfinder") {
                navigator.scan = CollectionNavigator.Scan(destination: place)
            }
            Button("Search Cards", systemImage: "magnifyingglass") {
                navigator.sheet = .card(destination: place)
            }
            Button("Import", systemImage: "square.and.arrow.down") {
                navigator.sheet = .cardImport(destination: place)
            }
            Menu("New", systemImage: "plus") {
                ForEach(place.library.kinds, id: \.self) { kind in
                    Button(kind.name, systemImage: kind.systemImage) {
                        navigator.sheet = .node(kind, place: place)
                    }
                }
            }
        }
    }
}
