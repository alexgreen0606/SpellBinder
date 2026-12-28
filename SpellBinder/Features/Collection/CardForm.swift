import SwiftUI

/// The card being added to the collection or edited, and how to keep it.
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
    /// Where to keep it, or `nil` for the top level of the collection.
    var destination: CollectionNode?
}

/// A form for adding a card or editing one. Choosing the card replaces the form with a search, which shows a grid of
/// matching cards, then the tapped card's printings if several share its name.
struct CardForm: View {
    static let maxQuantity = 99

    /// Where a card is sliding to.
    private enum Destination {
        case form
        case search
    }

    /// Swaps the search and the form while a card slides between them.
    private static let fade = Animation.easeInOut(duration: 0.3)

    @Binding var draft: CardDraft
    /// Has to start as `true` if there's no card yet.
    @Binding var isSearching: Bool
    let maxQuantity: Int
    /// Brings the card that the form starts with to its place, either in the form or among its variants.
    let flight: CardFlight?

    @State private var search: CardSearch
    @State private var searchText: String
    /// The search result whose printings are being shown, and where it was tapped.
    @State private var searchedCard: TappedCard?
    /// Shows the chosen card large.
    @State private var cardPresenter = CardPresenter()
    /// The chosen card as it looks in the form.
    @State private var formCard: TappedCard?
    /// The latest card to slide between the search and the form.
    @State private var slidingCard: TappedCard?
    /// Where `slidingCard` is going, or `nil` once it's there. The search and the form are both on screen
    /// until then.
    @State private var destination: Destination?
    @State private var isChoosingDestination = false
    @FocusState private var isSearchFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// If there's a `startingCard`, the search starts with its variants.
    init(
        draft: Binding<CardDraft>,
        isSearching: Binding<Bool>,
        maxQuantity: Int = Self.maxQuantity,
        startingCard: TappedCard? = nil,
        flight: CardFlight? = nil
    ) {
        _draft = draft
        _isSearching = isSearching
        self.maxQuantity = maxQuantity
        self.flight = flight
        _search = State(initialValue: startingCard.map { CardSearch(startingWith: $0.card) } ?? CardSearch())
        _searchText = State(initialValue: startingCard?.card.printedName ?? "")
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
                        .cardCarousel(cardPresenter) {
                            chosenCarouselItems
                        },
                    isShown: !isSearching
                )
            }
            if isSearching || destination == .form {
                crossfading(searchView, isShown: isSearching)
            }
        }
        .overlay {
            if destination != nil, let slidingCard {
                copy(of: slidingCard)
            }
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
                    onSelect: choose
                )
            }
        }
        .safeAreaBar(edge: .bottom) {
            CardSearchField(
                text: $searchText,
                isFocused: $isSearchFocused,
                // The keyboard would cover some of the variants.
                takesFocus: searchedCard == nil,
                onCancel: endSearch
            )
                .padding(.horizontal)
                .padding(.bottom, 8)
        }
        .onChange(of: searchText) {
            searchedCard = nil
        }
    }

    /// A copy of a card on its way between the search and the form.
    private func copy(of tappedCard: TappedCard) -> some View {
        GeometryReader { geometry in
            let origin = geometry.frame(in: .global).origin
            CardGridItem(
                card: tappedCard.card,
                placeholder: tappedCard.image,
                onSelect: { _, _ in },
                onMove: { _ in }
            )
            .frame(width: tappedCard.frame.width, height: tappedCard.frame.height)
            // Without this, an image that loads on the way jumps to where the card is going.
            .geometryGroup()
            .offset(x: tappedCard.frame.minX - origin.x, y: tappedCard.frame.minY - origin.y)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transition(.identity)
    }

    /// The chosen card's name. Tapping it starts a search.
    private var chosenCardName: some View {
        Button(action: beginSearch) {
            Group {
                if let card = draft.card {
                    Text(card.printedName)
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

    /// Starts by searching for the chosen card's name, if there is one. The card slides into the results.
    private func beginSearch() {
        searchedCard = nil
        destination = nil
        if let card = draft.card {
            search = CardSearch(startingWith: card)
            searchText = card.printedName
            if !reduceMotion, let formCard, formCard.id == card.id {
                slidingCard = formCard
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
        searchedCard = nil
        destination = nil
    }

    /// Ends the search. The card slides into the form.
    private func choose(_ tappedCard: TappedCard) {
        draft.card = tappedCard.card
        slidingCard = tappedCard
        guard !reduceMotion else {
            endSearch()
            return
        }

        isSearchFocused = false
        destination = .form
        isSearching = false
    }

    /// Slides `slidingCard` to its place, if that's where it's going.
    private func slideCard(to frame: CGRect, in place: Destination) {
        guard destination == place else { return }
        withAnimation(.spring(duration: 0.45, bounce: 0.15)) {
            slidingCard?.frame = frame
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
        ) { tappedCard, _ in
            isSearchFocused = false
            searchedCard = tappedCard
        } onMove: { card, frame in
            if card.id == slidingCard?.id {
                slideCard(to: frame, in: .search)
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
                destinationButton
            } header: {
                // Rows would clip the card and the glass buttons to the section's rounded corners.
                VStack(spacing: 20) {
                    if let card = draft.card {
                        VStack(alignment: .leading, spacing: 8) {
                            chosenCard(card)
                        }
                    }
                    quantityField
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 20, trailing: 0))
            }
        }
        .formStyle(.grouped)
    }

    /// The quantity in a row of its own, next to the buttons that change it.
    private var quantityField: some View {
        HStack(spacing: 12) {
            LabeledContent("Quantity") {
                Text(draft.quantity, format: .number)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    // Rolls the digits up or down to the new number.
                    .contentTransition(.numericText(value: Double(draft.quantity)))
                    .animation(reduceMotion ? nil : .snappy, value: draft.quantity)
            }
            .padding(.horizontal, FormRowStyle.inset)
            .frame(maxWidth: .infinity, minHeight: FormRowStyle.height)
            .background(FormRowStyle.background, in: .rect(cornerRadius: FormRowStyle.cornerRadius))
            .accessibilityElement(children: .combine)
            GlassStepper(title: "Quantity", value: $draft.quantity, range: 1...maxQuantity)
        }
        .font(.body)
        // Section headers dim the primary style.
        .foregroundStyle(Color.primary)
    }

    /// The card next to the options for its printing.
    private func chosenCard(_ card: ScryfallClient.CardResult) -> some View {
        Grid(horizontalSpacing: CardGrid.spacing, verticalSpacing: 0) {
            GridRow(alignment: .top) {
                chosenCardItem(card)
                CardPrintingOptions(card: card, finish: $draft.finish, language: $draft.language)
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
            finish: draft.finish,
            language: draft.language,
            placeholder: card.id == slidingCard?.id ? slidingCard?.image : nil
        ) { _, image in
            cardPresenter.open(card.id, image: image)
        } onMove: { frame in
            formCard = TappedCard(
                card: card,
                frame: frame,
                image: card.id == formCard?.id ? formCard?.image : nil
            )
            slideCard(to: frame, in: .form)
            flight?.land(at: frame)
        } onLoad: { image in
            if card.id == formCard?.id {
                formCard?.image = image
            }
        }
        // Forgets the previous card's image.
        .id(card.id)
        .opacity(destination == nil && flight?.isFlying != true ? 1 : 0)
    }

    /// Just the chosen card, so there's nothing to swipe to.
    private var chosenCarouselItems: [CardCarouselItem] {
        guard let card = draft.card else { return [] }
        return [
            CardCarouselItem(
                card,
                finish: draft.finish,
                language: draft.language
            )
        ]
    }

    private var destinationButton: some View {
        Button {
            isChoosingDestination = true
        } label: {
            HStack {
                DestinationLabel(node: draft.destination)
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Destination")
        .accessibilityValue(DestinationLabel.name(of: draft.destination))
        .sheet(isPresented: $isChoosingDestination) {
            DestinationForm("Destination", destination: draft.destination) { destination in
                draft.destination = destination
            }
        }
    }
}
