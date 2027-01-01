import SwiftUI

/// The card being added or edited, and how to keep it.
struct CardDraft {
    /// The chosen printing. Changing it resets the finish and language to the new one's defaults.
    var card: ScryfallClient.CardResult? {
        didSet {
            guard let card, card.id != oldValue?.id else { return }
            language = card.language
            finish = card.defaultFinish
        }
    }
    var finish = CardFinish.regular
    var language = CardLanguage.english
    var quantity = 1
    /// Where to keep it.
    var destination: CardPlace

    /// What copies of the card have in common with the ones that are already somewhere. `nil` if there's no card yet.
    var copyID: CollectionCard.CopyID? {
        card.map { CollectionCard.CopyID(printingID: $0.id, finish: finish, language: language) }
    }

    /// The card as it looks in the form. `nil` if there's none yet.
    var item: LargeCardItem? {
        card.map { LargeCardItem($0, finish: finish, language: language) }
    }
}

/// A form for adding a card or editing one. Choosing the card replaces the form with a search, which shows a grid of
/// matching cards, then the tapped card's printings if there are several. It starts with those if there's already a card.
struct CardForm: View {
    static let maxQuantity = 99

    /// Where a card is sliding to.
    private enum Destination {
        case form
        case search
    }

    /// Swaps the search and the form while a card slides between them.
    private static let fade = Animation.easeInOut(duration: 0.3)
    /// How long the card slides.
    static let slideDuration = 0.45

    @Binding var draft: CardDraft
    /// Has to start as `true` if there's no card yet.
    @Binding var isSearching: Bool
    let maxQuantity: Int
    /// The printing that's about to be chosen, once everything about it has loaded. Shows it in the chosen card's place until
    /// then.
    let loadingItem: LargeCardItem?
    /// Brings the card that the form starts with to its place, either in the form or among its variants.
    let flight: CardFlight?
    /// The variants of the card that the search starts with, if they're already known.
    let knownPrintings: CardVariantPicker.KnownPrintings?
    /// The new quantities of matching copies in the destination's library, for the ones that the user changed. The form doesn't show
    /// those copies if it's `nil`.
    let changedQuantities: Binding<[CollectionCardStack.ID: Int]>?
    /// Whether the form is done and about to close. Keeps a card that was just added from appearing among the matching
    /// copies.
    let isClosing: Bool
    /// Shows the chosen card large. Its details shouldn't be able to add it, because the form is already for that.
    let cardPresenter: CardPresenter
    /// Called with the image of the chosen card's front once it loads.
    let onImageLoad: (ScryfallClient.CardResult, Image) -> Void

    @State private var search: CardSearch
    @State private var searchText: String
    /// The search result whose printings are being shown, and where it was tapped.
    @State private var searchedCard: TappedCard?
    /// Whether `searchedCard` is still the one that the search started with, which `knownPrintings` are for.
    @State private var isStartingCard = true
    /// Whether `searchedCard` is the chosen one, which the user wants to change.
    @State private var isChangingCard = false
    /// The chosen card as it looks in the form.
    @State private var formCard: TappedCard?
    /// The latest card to slide between the search and the form.
    @State private var slidingCard: TappedCard?
    /// Search results don't have one.
    @State private var slidingCardHasCase = true
    /// Where `slidingCard` is going, or `nil` once it's there. The search and the form are both on screen
    /// until then.
    @State private var destination: Destination?
    @State private var isChoosingDestination = false
    /// How often the user chose another card or destination. Those can also change in other ways, like when the card loads.
    @State private var changeCount = 0
    @Namespace private var destinationNamespace
    @FocusState private var isSearchFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// If there's a `startingCard`, the search starts with its variants. It's for the name that the card shows, or for its official
    /// one if there are `knownPrintings`.
    init(
        draft: Binding<CardDraft>,
        isSearching: Binding<Bool>,
        maxQuantity: Int = Self.maxQuantity,
        loadingItem: LargeCardItem? = nil,
        startingCard: TappedCard? = nil,
        knownPrintings: CardVariantPicker.KnownPrintings? = nil,
        flight: CardFlight? = nil,
        changedQuantities: Binding<[CollectionCardStack.ID: Int]>? = nil,
        isClosing: Bool = false,
        cardPresenter: CardPresenter,
        onImageLoad: @escaping (ScryfallClient.CardResult, Image) -> Void = { _, _ in }
    ) {
        _draft = draft
        _isSearching = isSearching
        self.maxQuantity = maxQuantity
        self.loadingItem = loadingItem
        self.flight = flight
        self.knownPrintings = knownPrintings
        self.changedQuantities = changedQuantities
        self.isClosing = isClosing
        self.cardPresenter = cardPresenter
        self.onImageLoad = onImageLoad
        let printing = startingCard?.card
        let usesOfficialName = knownPrintings != nil
        // The results for the official name start with a printing that shows that, and not with this one.
        _search = State(
            initialValue: printing.flatMap { usesOfficialName ? nil : CardSearch(startingWith: $0, named: $0.printedName) } ?? CardSearch()
        )
        _searchText = State(initialValue: (usesOfficialName ? printing?.name : printing?.printedName) ?? "")
        _searchedCard = State(initialValue: startingCard)
    }

    var body: some View {
        ZStack {
            if !isSearching || destination == .search {
                crossfading(
                    fields
                        .safeAreaBar(edge: .top, spacing: 8) {
                            chosenCardName
                        }
                        .glassPickerHost()
                        .largeCard(cardPresenter) { _ in
                            draft.item
                        },
                    isShown: !isSearching
                )
            }
            if isSearching || destination == .form {
                crossfading(searchView, isShown: isSearching)
            }
        }
        .overlay {
            if destination != nil, let slidingCard, let label = slidingCard.label {
                copy(of: slidingCard, label: label)
            }
        }
        .sensoryFeedback(.selection, trigger: changeCount)
        .onChange(of: isClosing) {
            // The card has to be in its place to fly out of the form.
            destination = nil
        }
    }

    /// Fades a view in or out while a card is sliding, and otherwise shows it right away.
    private func crossfading(_ view: some View, isShown: Bool) -> some View {
        view
            // Only animates the opacity, because the keyboard animates the layout.
            .animation(destination == nil ? nil : Self.fade) { content in
                content.opacity(isShown ? 1 : 0)
            }
            // Without this, the view shifts when the other one appears while the keyboard moves.
            .geometryGroup()
            .allowsHitTesting(isShown)
            .accessibilityHidden(!isShown)
            .transition(
                .asymmetric(
                    insertion: destination == nil ? .identity : .opacity.animation(Self.fade),
                    removal: .identity
                )
            )
    }

    private var searchView: some View {
        // Without the stack, the search bar can lose focus when its results change.
        ZStack {
            searchResults
            if let searchedCard {
                CardVariantPicker(
                    source: searchedCard,
                    hiddenCardID: destination == nil ? nil : slidingCard?.id,
                    flight: flight,
                    knownPrintings: isStartingCard ? knownPrintings : nil,
                    // The results have the card too, along with others that have a similar name.
                    onOnlyPrinting: isChangingCard ? { self.searchedCard = nil } : nil,
                    onMove: { card in
                        slideCard(to: card.frame, label: card.label, in: .search)
                    },
                    onSelect: choose
                )
            }
        }
        .safeAreaBar(edge: .bottom) {
            CardSearchField(
                text: $searchText,
                isFocused: $isSearchFocused,
                // The keyboard would cover some of the variants. The user could be looking for another card, though.
                takesFocus: searchedCard == nil || isChangingCard,
                onCancel: endSearch
            )
                .padding(.horizontal)
                .padding(.bottom, 8)
        }
        .onChange(of: searchText) {
            // It's still the one from before if it only just changed to the chosen card's.
            guard !isChangingCard || searchText != draft.card?.name else { return }
            searchedCard = nil
            isStartingCard = false
            isChangingCard = false
        }
    }

    /// A copy of a card on its way between the search and the form.
    private func copy(of tappedCard: TappedCard, label: GradedCardDetails) -> some View {
        GeometryReader { geometry in
            let origin = geometry.frame(in: .global).origin
            MovingCard(
                details: label,
                isInCase: slidingCardHasCase,
                frame: tappedCard.frame.offsetBy(dx: -origin.x, dy: -origin.y)
            ) {
                CardSidesView(
                    name: tappedCard.card.printedName,
                    url: tappedCard.card.images?.normal,
                    back: tappedCard.card.back,
                    placeholder: tappedCard.image
                )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transition(.identity)
    }

    /// The label of a copy with the chosen finish and language.
    private func label(of card: ScryfallClient.CardResult) -> GradedCardDetails {
        GradedCardDetails(copyOf: card, finish: draft.finish, language: draft.language)
    }

    /// The chosen card's name. Tapping it starts a search.
    private var chosenCardName: some View {
        Button(action: beginSearch) {
            Group {
                if let card = draft.card {
                    Text(card.printedName)
                } else if let loadingItem {
                    Text(loadingItem.name)
                } else {
                    Text("Search card names...")
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassBackground(in: .capsule)
        .padding(.horizontal)
    }

    /// Starts with the variants of the chosen card, if there is one, and its official name. The card slides to its place among them.
    private func beginSearch() {
        searchedCard = nil
        isStartingCard = false
        destination = nil
        isChangingCard = draft.card != nil
        if let card = draft.card {
            search = CardSearch(startingWith: card, named: card.name)
            searchText = card.name
            searchedCard = TappedCard(card: card, frame: .zero, image: formCard?.id == card.id ? formCard?.image : nil)
            if !reduceMotion, let formCard, formCard.id == card.id {
                slidingCard = formCard
                slidingCard?.label = label(of: card)
                slidingCardHasCase = true
                destination = .search
            }
        } else {
            search = CardSearch()
            searchText = ""
        }
        isSearching = true
    }

    private func endSearch() {
        isSearching = false
        isChangingCard = false
        searchedCard = nil
        destination = nil
    }

    /// Ends the search. The card slides into the form.
    private func choose(_ tappedCard: TappedCard) {
        if tappedCard.card.id != draft.card?.id {
            changeCount += 1
        }
        draft.card = tappedCard.card
        slidingCard = tappedCard
        slidingCardHasCase = true
        guard !reduceMotion else {
            endSearch()
            return
        }

        isSearchFocused = false
        destination = .form
        isSearching = false
    }

    /// Slides `slidingCard` to its place, if that's where it's going. `label` is what its case says there, or `nil` if it doesn't
    /// have one.
    private func slideCard(to frame: CGRect, label: GradedCardDetails?, in place: Destination) {
        guard destination == place else { return }
        let frame = label == nil ? MovingCard<CardSidesView>.frame(around: frame) : frame
        withAnimation(.spring(duration: Self.slideDuration, bounce: 0.15)) {
            slidingCard?.frame = frame
            slidingCardHasCase = label != nil
            slidingCard?.label = label ?? slidingCard?.label
        } completion: {
            // The card's place may have moved in the meantime, and the card with it.
            guard destination == place, slidingCard?.frame == frame else { return }
            destination = nil
            if place == .form {
                searchedCard = nil
            }
        }
    }

    /// Fades out around a card once it's tapped, leaving `CardVariantPicker` to show it.
    private var searchResults: some View {
        CardSearchResults(
            search: search,
            query: CardSearch.Query(text: searchText),
            hiddenCardID: searchedCard?.id ?? (destination == .search ? slidingCard?.id : nil)
        ) { tappedCard in
            isSearchFocused = false
            isChangingCard = false
            searchedCard = tappedCard
        } onMove: { card in
            // Otherwise it goes to its variants, which are in front of these.
            if card.id == slidingCard?.id, searchedCard == nil {
                slideCard(to: card.frame, label: nil, in: .search)
            }
        }
        .animation(.easeOut(duration: 0.2)) { content in
            content.opacity(searchedCard == nil ? 1 : 0)
        }
        .allowsHitTesting(searchedCard == nil)
        .accessibilityHidden(searchedCard != nil)
    }

    private var fields: some View {
        Form {
            Section {
            } header: {
                // Rows would clip the card and the glass buttons to the section's rounded corners.
                VStack(alignment: .leading, spacing: 20) {
                    if let card = draft.card {
                        cardRow {
                            chosenCardItem(card)
                        } options: {
                            CardPrintingOptions(card: card, finish: $draft.finish, language: $draft.language)
                        }
                    } else if let loadingItem {
                        cardRow {
                            loadingCardItem(loadingItem)
                        } options: {
                            CardPrintingOptionsPlaceholder()
                        }
                    }
                    QuantityField(title: "Quantity", quantity: $draft.quantity, range: 1...maxQuantity) {
                        Text("Quantity")
                    }
                    destinationButton
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 20, trailing: 0))
            }
            if let changedQuantities, let copyID = draft.copyID {
                MatchingCopiesSection(
                    copyID: copyID,
                    library: draft.destination.library,
                    changedQuantities: changedQuantities,
                    isFrozen: isClosing
                )
            }
        }
        .formStyle(.grouped)
        // Not on the button, because the sheet would get the text style of the header that it's in.
        .sheet(isPresented: $isChoosingDestination) {
            DestinationForm("Destination", destination: draft.destination) { destination in
                if destination != draft.destination {
                    changeCount += 1
                }
                draft.destination = destination
            }
            .navigationTransition(.zoom(sourceID: "destination", in: destinationNamespace))
        }
    }

    /// The card next to the options for its printing.
    private func cardRow(
        @ViewBuilder card: () -> some View,
        @ViewBuilder options: () -> some View
    ) -> some View {
        Grid(horizontalSpacing: CardGrid.spacing, verticalSpacing: 0) {
            GridRow(alignment: .top) {
                card()
                options()
                    .padding(.leading, 8)
                    .gridCellColumns(CardGrid.columns.count - 1)
            }
            // Makes the columns as wide as the ones in a card grid.
            GridRow {
                ForEach(CardGrid.columns.indices, id: \.self) { _ in
                    Color.clear.frame(height: 0)
                }
            }
            .accessibilityHidden(true)
        }
    }

    /// The card at the size it has in a grid. Tapping it shows it large.
    private func chosenCardItem(_ card: ScryfallClient.CardResult) -> some View {
        CardGridItem(
            card: card,
            label: label(of: card),
            placeholder: placeholder(for: card)
        ) { _, image in
            cardPresenter.open(card.id, image: image)
        } onMove: { frame in
            formCard = TappedCard(
                card: card,
                frame: frame,
                image: card.id == formCard?.id ? formCard?.image : nil
            )
            slideCard(to: frame, label: label(of: card), in: .form)
            flight?.land(at: frame, label: label(of: card))
        } onLoad: { image in
            if card.id == formCard?.id {
                formCard?.image = image
            }
            onImageLoad(card, image)
        }
        // Forgets the previous card's image.
        .id(card.id)
        .opacity(destination == nil && flight?.isFlying != true ? 1 : 0)
    }

    /// The chosen card's image, if it has already loaded somewhere else.
    private func placeholder(for card: ScryfallClient.CardResult) -> Image? {
        if card.id == slidingCard?.id {
            return slidingCard?.image
        }
        return card.id == flight?.printingID ? flight?.image : nil
    }

    /// Looks the same as `chosenCardItem` will.
    private func loadingCardItem(_ item: LargeCardItem) -> some View {
        GradedCard(details: item.details) {
            CardSidesView(name: item.name, url: item.url, back: item.back, placeholder: flight?.image, isInSlot: true)
        }
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { frame in
            flight?.land(at: frame)
        }
        .opacity(flight?.isFlying == true ? 0 : 1)
    }

    private var destinationButton: some View {
        DestinationButton(place: draft.destination, sourceID: "destination", namespace: destinationNamespace) {
            isChoosingDestination = true
        }
        // Headers are gray otherwise.
        .foregroundStyle(Color(uiColor: .label))
    }
}
