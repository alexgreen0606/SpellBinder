import SwiftData
import SwiftUI

/// Everything directly inside a node, or at the top level of the collection: nodes first, then cards. The
/// top level also has the most valuable cards above that.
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

    /// By name, then printing.
    private static let cardOrder = [
        SortDescriptor(\CollectionCard.printedName),
        SortDescriptor(\CollectionCard.setName),
        SortDescriptor(\CollectionCard.collectorNumber),
        SortDescriptor(\CollectionCard.finishName),
        SortDescriptor(\CollectionCard.languageCode),
    ]

    /// How much further in a section's header usually is than its content. Sections without margins have to
    /// add it to theirs to line up with the others.
    static let headerInset: CGFloat = 20

    /// `nil` for the top level.
    let parent: CollectionNode?

    @Environment(\.modelContext) private var modelContext
    @Environment(CollectionNavigator.self) private var navigator
    @Query private var nodes: [CollectionNode]
    @Query private var cards: [CollectionCard]
    @State private var cardPresenter = CollectionCardPresenter()
    @State private var isSelecting = false
    @State private var selection = Selection()
    @State private var deletion: CollectionDeletion?
    @State private var isConfirmingDeletion = false
    /// The list's global frame, including the parts behind the bars.
    @State private var frame = CGRect.zero
    /// The items to choose a new place for, while the sheet for that is open.
    @State private var transferredItems: CollectionItems?

    init(parent: CollectionNode?) {
        self.parent = parent
        _nodes = Query(filter: CollectionNode.isChild(of: parent))
        _cards = Query(filter: CollectionCard.isInside(parent), sort: Self.cardOrder)
    }

    var body: some View {
        let sortedNodes = nodes.inManualOrder()
        ScrollViewReader { reader in
            // Has no selection otherwise, because a node's row would stay highlighted after going back.
            List(selection: isSelecting ? $selection.nodeIDs : nil) {
                if parent == nil {
                    // Its cards can be from anywhere in the collection, so they can't be selected here.
                    TreasuresSection()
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
                if !cards.isEmpty {
                    cardGrid
                }
            }
            .environment(\.editMode, .constant(isSelecting ? .active : .inactive))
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
            .task(id: revealedCardIndex) {
                await scrollToRevealedCard(with: reader)
            }
        }
        .collectionCardDetail(cardPresenter, stacks: cards.map { CollectionCardStack($0) })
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
            Button("Delete", systemImage: "trash") {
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
            && cards.allSatisfy { selection.cardQuantities[$0.id] != nil }
    }

    /// Where the card is that this list should scroll to, if it has it.
    private var revealedCardIndex: Int? {
        navigator.revealedCardID.flatMap { id in
            cards.firstIndex { $0.uuid == id }
        }
    }

    private func scrollToRevealedCard(with reader: ScrollViewProxy) async {
        guard let index = revealedCardIndex else { return }
        // The list can only scroll once it has the card's row.
        try? await Task.sleep(for: .milliseconds(50))
        guard !Task.isCancelled else { return }
        reader.scrollTo(index - index % CollectionCardGridRow.columnCount, anchor: .center)
        navigator.revealedCardID = nil
    }

    private var cardGrid: some View {
        let columnCount = CollectionCardGridRow.columnCount
        let rowStarts = Array(stride(from: 0, to: cards.count, by: columnCount))
        return Section {
            ForEach(rowStarts, id: \.self) { start in
                CollectionCardGridRow(
                    // The list can still ask for a row right after its cards are deleted.
                    cards: cards.dropFirst(start).prefix(columnCount),
                    selection: isSelecting ? $selection.cardQuantities : nil
                )
                .padding(.horizontal)
                .padding(.vertical, 6)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            // Each card has its own toggle.
            .selectionDisabled()
        } header: {
            if nodes.isEmpty {
                header
                    .padding(.leading, Self.headerInset)
            }
        }
        // Otherwise the section's rounded corners would cut off the cards in its corners.
        .listSectionMargins(.horizontal, 0)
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
            Button("Add Card", systemImage: "rectangle.portrait") {
                navigator.sheet = .card(destination: parent)
            }
            Divider()
            ForEach(CollectionKind.allCases, id: \.self) { kind in
                Button("Add \(kind.name)", systemImage: kind.systemImage) {
                    navigator.sheet = .node(kind, parent: parent)
                }
            }
            Divider()
            Button("Import from ManaBox", systemImage: "square.and.arrow.down") {
                navigator.sheet = .manaBoxImport(destination: parent)
            }
        }
    }
}
