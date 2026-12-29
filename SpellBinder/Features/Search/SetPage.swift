import SwiftData
import SwiftUI

/// Every card in a set, in the same grid as the user's own cards. Tapping one opens its details.
///
/// While selecting, tapping one selects it instead, to add all of them to something at once.
struct SetPage: View {
    /// Everything that decides which groups there are.
    private struct GroupsID: Equatable {
        let cardCount: Int
        let sorting: CardSorting
        let grouping: CardGrouping
    }

    // Leaves out what's the same for every card in a set.
    private static let criteria = CardSorting.Criterion.allCases.filter {
        ![.dateAdded, .set, .quantity].contains($0)
    }
    private static let groupings = CardGrouping.allCases.filter { $0 != .set }

    let set: ScryfallClient.CardSet

    @Environment(CollectionNavigator.self) private var navigator
    @Environment(CardPrices.self) private var prices
    // Not saved. Cards load by number, so in any other order, they would move around while the rest load.
    @State private var sorting = CardSorting(criterion: .number, direction: .ascending)
    @State private var grouping = CardGrouping.ungrouped
    @State private var setCards: SetCards
    /// How often the user asked to load the cards again.
    @State private var retryCount = 0
    /// Not computed by the view, because sorting thousands of cards takes a moment.
    @State private var groups: [CardGroup] = []
    @State private var collapsedGroups = CollapsedCardGroups()
    @State private var cardPresenter = CardPresenter()
    @State private var isSelecting = false
    /// Has a copy of each selected card.
    @State private var selection: [CollectionCard.ID: Int] = [:]
    @State private var isAdding = false

    init(set: ScryfallClient.CardSet) {
        self.set = set
        _setCards = State(initialValue: SetCards(set))
    }

    var body: some View {
        list
            .cardDetails(cardPresenter)
            .task(id: retryCount) {
                await setCards.load(updating: prices)
            }
            .onChange(
                of: GroupsID(cardCount: setCards.cards.count, sorting: sorting, grouping: grouping),
                initial: true
            ) {
                let cards = setCards.cards.sorted(using: sorting.descriptors)
                groups = grouping.groups(of: sorting.stacks(of: cards, prices: prices), sorting: sorting)
            }
            .overlay {
                if setCards.cards.isEmpty {
                    placeholder
                }
            }
            .sheet(isPresented: $isAdding) {
                AddCardsView(set: set, cards: selectedPrintings) {
                    isSelecting = false
                }
            }
            // Names the back button of the next page. The toolbar shows a larger title instead.
            .navigationTitle(set.name)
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
            .onChange(of: isSelecting) {
                if !isSelecting {
                    selection = [:]
                }
            }
            // For cards and selecting all of them, but not for clearing the selection when it ends.
            .sensoryFeedback(.impact(weight: .light), trigger: selection) { _, _ in isSelecting }
    }

    private var list: some View {
        ScrollViewReader { reader in
            List {
                ForEach(groups) { group in
                    CardGroupSection(
                        group: group,
                        collapsedGroups: $collapsedGroups,
                        selection: isSelecting ? $selection : nil,
                        isAtTop: group.name == nil,
                        catalog: catalog
                    ) {}
                }
                if !setCards.cards.isEmpty {
                    loadingStatus
                }
            }
            // The first cards go just below the toolbar, as far away as search results are.
            .contentMargins(.top, CardGrid.topMargin, for: .scrollContent)
            .onChange(of: sorting) {
                Task {
                    await reader.scrollToFirstCard(of: groups)
                }
            }
            .onChange(of: grouping) {
                Task {
                    await reader.scrollToFirstCard(of: groups)
                }
            }
        }
    }

    /// Goes below the cards until there are no more to load.
    @ViewBuilder
    private var loadingStatus: some View {
        switch setCards.phase {
        case .loading:
            statusRow {
                ProgressView()
                    // A list reuses the row, and then the indicator would stop spinning.
                    .id(setCards.cards.count)
            }
        case .loaded:
            EmptyView()
        case .failed:
            statusRow {
                Button("Couldn’t load more. Try again.") {
                    retryCount += 1
                }
            }
        }
    }

    private func statusRow(@ViewBuilder content: () -> some View) -> some View {
        Section {
            content()
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
        }
    }

    /// What to show while there are no cards.
    @ViewBuilder
    private var placeholder: some View {
        switch setCards.phase {
        case .loading:
            ProgressView()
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
            CollectionViewMenu(
                sorting: $sorting,
                grouping: $grouping,
                criteria: Self.criteria,
                groupings: Self.groupings
            )
        }
        ToolbarSpacer(.fixed, placement: .primaryAction)
        ToolbarItem(placement: .primaryAction) {
            Button("Select", systemImage: "checkmark.circle") {
                withAnimation {
                    isSelecting = true
                }
            }
            .disabled(setCards.cards.isEmpty)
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
                        : Dictionary(uniqueKeysWithValues: setCards.cards.map { ($0.id, 1) })
                }
            }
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

    private var isEverythingSelected: Bool { selection.count == setCards.cards.count }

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
            onOpen: { printing, image, label in
                cardPresenter.openDetails(of: LargeCardItem(printing), image: image, label: label)
            },
            onAdd: add
        )
    }

    /// Opens the sheet for adding a single card.
    private func add(_ printing: ScryfallClient.CardResult) {
        navigator.sheet = .card(
            destination: CardPlace(topLevelOf: .collection),
            card: TappedCard(card: printing, frame: .zero, image: nil)
        )
    }
}
