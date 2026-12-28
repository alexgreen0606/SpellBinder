import SwiftData
import SwiftUI

/// Everything directly inside a node, or at the top level of the collection: nodes first, then cards. The
/// top level also has the most valuable cards above that. If the cards are grouped, each group has a section
/// that can be collapsed.
/// Tapping a node opens it, dragging one moves it among the others, and swiping one deletes it. Tapping a card
/// shows it large.
/// While selecting, tapping either one selects it instead.
struct CollectionNodeList: View {
    private struct Selection: Equatable {
        var nodeIDs: Set<CollectionNode.ID> = []
        /// How many copies of each card, for the ones that have any selected. Separate from the nodes,
        /// because the list only knows about its rows, and each has several cards.
        var cardQuantities: [CollectionCard.ID: Int] = [:]

        var isEmpty: Bool { nodeIDs.isEmpty && cardQuantities.isEmpty }
    }

    /// A row that the list can scroll to.
    private enum Row: Hashable {
        case node(CollectionNode.ID)
        case groupHeader(CardGroup.ID)
        /// The one that starts with the card at this index of a group.
        case cards(groupID: CardGroup.ID, start: Int)
    }

    /// `nil` for the top level.
    let parent: CollectionNode?
    /// How to sort the cards here. The nodes are always in the user's own order.
    @Binding var sorting: CardSorting
    @Binding var grouping: CardGrouping

    @Environment(\.modelContext) private var modelContext
    @Environment(CollectionNavigator.self) private var navigator
    @Environment(CardPrices.self) private var prices
    @Query private var nodes: [CollectionNode]
    /// Only sorted as far as `sorting.descriptors` can.
    @Query private var cards: [CollectionCard]
    /// Saved whenever it changes. Not in `@AppStorage`, because that wouldn't animate.
    @State private var collapsedGroups: CollapsedCardGroups
    @State private var cardPresenter = CardPresenter()
    @State private var crownJewelPresenter = CardPresenter()
    @State private var isSelecting = false
    @State private var selection = Selection()
    @State private var deletion: CollectionDeletion?
    @State private var isConfirmingDeletion = false
    /// The list's global frame, including the parts behind the bars.
    @State private var frame = CGRect.zero
    /// The items to choose a new place for, while the sheet for that is open.
    @State private var transferredItems: CollectionItems?

    init(parent: CollectionNode?, sorting: Binding<CardSorting>, grouping: Binding<CardGrouping>) {
        self.parent = parent
        _sorting = sorting
        _grouping = grouping
        _collapsedGroups = State(initialValue: CollapsedCardGroups(savedFor: parent))
        _nodes = Query(filter: CollectionNode.isChild(of: parent))
        _cards = Query(filter: CollectionCard.isInside(parent), sort: sorting.wrappedValue.descriptors)
    }

    var body: some View {
        let sortedNodes = nodes.inManualOrder()
        let groups = grouping.groups(of: sorting.stacks(of: cards, prices: prices), sorting: sorting)
        let revealedRow = revealedRow(in: groups)
        ScrollViewReader { reader in
            // Has no selection otherwise, because a node's row would stay highlighted after going back.
            List(selection: isSelecting ? $selection.nodeIDs : nil) {
                if parent == nil {
                    // Its cards can be from anywhere in the collection, so they can't be selected here.
                    CrownJewelsSection(presenter: crownJewelPresenter)
                        .selectionDisabled()
                        .disabled(isSelecting)
                }
                if !sortedNodes.isEmpty {
                    Section {
                        ForEach(sortedNodes) { node in
                            NavigationLink(value: node) {
                                CollectionNodeRow(node: node, listFrame: frame)
                            }
                        }
                        // Hides the drag handles that rows would have while selecting.
                        .onMove(perform: isSelecting ? nil : { source, destination in
                            sortedNodes.move(from: source, to: destination)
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
                    cardGrid(of: group)
                }
            }
            .environment(\.editMode, .constant(isSelecting ? .active : .inactive))
            // The first section goes right below the toolbar, which has the title.
            .contentMargins(.top, 0, for: .scrollContent)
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
                await scroll(toRevealed: revealedRow, in: groups, with: reader)
            }
            .onChange(of: sorting) {
                Task {
                    await scrollToFirstCard(of: groups, with: reader)
                }
            }
            .onChange(of: grouping) {
                Task {
                    await scrollToFirstCard(of: groups, with: reader)
                }
            }
        }
        .collectionCardCarousel(cardPresenter) {
            groups.flatMap(\.stacks)
        } items: {
            // Leaves out the ones that are hidden, because they have no place to zoom back into.
            groups.filter { !collapsedGroups.contains($0) }
                .flatMap { group in
                    group.stacks.enumerated().map { index, stack in
                        var item = stack.carouselItem(with: prices, showsQuantity: true)
                        item.column = index % CollectionCardGridRow.columnCount
                        return item
                    }
                }
        }
        .background {
            if parent == nil {
                CrownJewelsCarousel(presenter: crownJewelPresenter)
            }
        }
        .overlay {
            if isEmpty {
                ContentUnavailableView(
                    "No Cards Yet",
                    systemImage: parent?.systemImage ?? "books.vertical"
                )
            }
        }
        .sheet(item: $transferredItems) { items in
            TransferView(items: items, from: parent) {
                isSelecting = false
            }
        }
        .navigationBarBackButtonHidden(isSelecting)
        .toolbar {
            if isSelecting {
                selectionToolbar
            } else {
                toolbar
            }
        }
        .onChange(of: collapsedGroups) {
            collapsedGroups.save(for: parent)
        }
        .onChange(of: isSelecting) {
            if !isSelecting {
                selection = Selection()
            }
        }
        // For nodes, cards, and selecting all of them, but not for clearing the selection when it ends.
        .sensoryFeedback(.impact(weight: .light), trigger: selection) { _, _ in isSelecting }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if parent == nil {
            ToolbarItem(placement: .topBarLeading) {
                Button("Settings", systemImage: "gearshape") {
                    // TODO: Open the settings.
                }
            }
        }
        ToolbarItem(placement: .primaryAction) {
            CollectionViewMenu(sorting: $sorting, grouping: $grouping)
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            optionsMenu
        }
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
            Button("Transfer", systemImage: "arrow.left.arrow.right") {
                transferredItems = selectedItems
            }
            .disabled(selection.isEmpty || !canTransfer)
        }
    }

    private var selectedItems: CollectionItems {
        CollectionItems(
            nodes: nodes.filter { selection.nodeIDs.contains($0.id) },
            copies: cards.compactMap { card in
                selection.cardQuantities[card.id].map {
                    CollectionItems.Copies(card: card, quantity: $0)
                }
            }
        )
    }

    /// Whether there's anywhere else to put the selection. Something inside a node can always go to the top
    /// level, but something at the top level needs a node that isn't selected too.
    private var canTransfer: Bool {
        parent != nil || nodes.contains { !selection.nodeIDs.contains($0.id) }
    }

    /// Goes above the first section. The top level needs it because it has no navigation title.
    @ViewBuilder
    private var header: some View {
        if parent == nil {
            Text("Collection")
        }
    }

    /// The same, but above cards. Lines up with the first one, instead of being further in like the headers of
    /// other sections.
    private var cardGridHeader: some View {
        header
            .padding(.leading)
            .listRowInsets(.leading, 0)
    }

    private var isEmpty: Bool { nodes.isEmpty && cards.isEmpty }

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

    /// The row with the node or card that this list should scroll to, if it has it.
    private func revealedRow(in groups: [CardGroup]) -> Row? {
        guard let id = navigator.revealedID else { return nil }
        if let node = nodes.first(where: { $0.uuid == id }) {
            return .node(node.id)
        }
        for group in groups {
            if let index = group.stacks.firstIndex(where: { $0.copies.contains { $0.uuid == id } }) {
                return .cards(groupID: group.id, start: index - index % CollectionCardGridRow.columnCount)
            }
        }
        return nil
    }

    private func scrollToFirstCard(of groups: [CardGroup], with reader: ScrollViewProxy) async {
        guard let group = groups.first else { return }
        let row = group.name == nil ? Row.cards(groupID: group.id, start: 0) : .groupHeader(group.id)
        // The list doesn't scroll while its rows are changing.
        try? await Task.sleep(for: .milliseconds(50))
        withAnimation {
            reader.scrollTo(row, anchor: .top)
        }
    }

    private func scroll(toRevealed row: Row?, in groups: [CardGroup], with reader: ScrollViewProxy) async {
        guard let row else { return }
        if case .cards(let groupID, _) = row,
           let group = groups.first(where: { $0.id == groupID }),
           collapsedGroups.contains(group) {
            collapsedGroups.toggle(group)
        }
        // The list can only scroll once it has the row.
        try? await Task.sleep(for: .milliseconds(50))
        guard !Task.isCancelled else { return }
        switch row {
        case .node(let id): reader.scrollTo(id, anchor: .center)
        case .groupHeader, .cards: reader.scrollTo(row, anchor: .center)
        }
        navigator.revealedID = nil
    }

    private func cardGrid(of group: CardGroup) -> some View {
        let columnCount = CollectionCardGridRow.columnCount
        let isExpanded = !collapsedGroups.contains(group)
        let rowStarts = Array(stride(from: 0, to: group.stacks.count, by: columnCount))
        return Section {
            Group {
                if let name = group.name {
                    // A row instead of the section's header, because the list can't scroll to those.
                    CardGroupHeader(
                        name: name,
                        quantity: group.quantity,
                        selectedQuantity: isSelecting ? selectedQuantity(of: group) : 0,
                        isExpanded: isExpanded
                    ) {
                        withAnimation {
                            collapsedGroups.toggle(group)
                        }
                    }
                    // Lines up with the cards.
                    .padding(.horizontal)
                    .id(Row.groupHeader(group.id))
                }
                if isExpanded {
                    ForEach(rowStarts, id: \.self) { start in
                        CollectionCardGridRow(
                            // The list can still ask for a row right after its cards are deleted.
                            stacks: group.stacks.dropFirst(start).prefix(columnCount),
                            selection: isSelecting ? $selection.cardQuantities : nil
                        )
                        .padding(.horizontal)
                        .padding(.vertical, 6)
                        .id(Row.cards(groupID: group.id, start: start))
                    }
                }
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            // Each card has its own toggle.
            .selectionDisabled()
        } header: {
            if group.name == nil, nodes.isEmpty {
                cardGridHeader
            }
        }
        // Otherwise the section's rounded corners would cut off the cards in its corners.
        .listSectionMargins(.horizontal, 0)
        .listSectionSpacing(group.name == nil ? .default : .custom(8))
    }

    private func selectedQuantity(of group: CardGroup) -> Int {
        group.stacks.lazy.flatMap(\.copies).reduce(0) { $0 + (selection.cardQuantities[$1.id] ?? 0) }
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
        }
    }

    private var addMenu: some View {
        Menu("Add to Collection", systemImage: "plus") {
            Button("Add Card", image: .card) {
                navigator.sheet = .card(destination: parent)
            }
            Divider()
            ForEach(CollectionKind.allCases, id: \.self) { kind in
                Button("Create \(kind.name)", systemImage: kind.systemImage) {
                    navigator.sheet = .node(kind, parent: parent)
                }
            }
            Divider()
            Button("Import", systemImage: "square.and.arrow.down") {
                navigator.sheet = .manaBoxImport(destination: parent)
            }
        }
    }
}
