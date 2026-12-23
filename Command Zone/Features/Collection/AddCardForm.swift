import SwiftUI

/// The card being added to the collection, and how to add it.
struct CardDraft {
    /// The chosen printing.
    var card: ScryfallClient.CardResult?
    var isFoil = false
    var quantity = 1
}

/// A form for adding a card. Choosing the card replaces the form with a search, which shows a grid of
/// matching cards, then the tapped card's printings if several share its name. Starts with the search
/// if there's no card yet.
struct AddCardForm: View {
    /// Where a card is sliding to.
    private enum Destination {
        case form
        case search
    }

    /// Swaps the search and the form while a card slides between them.
    private static let fade = Animation.easeInOut(duration: 0.3)

    @Binding var draft: CardDraft

    @State private var search = CardSearch()
    @State private var searchText = ""
    @State private var isSearching: Bool
    /// The search result whose printings are being shown, and where it was tapped.
    @State private var searchedCard: TappedCard?
    /// The chosen card, while it's shown large.
    @State private var enlargedCard: TappedCard?
    @State private var isChosenCardHidden = false
    /// The chosen card as it looks in the form.
    @State private var formCard: TappedCard?
    /// The latest card to slide between the search and the form.
    @State private var slidingCard: TappedCard?
    /// Where `slidingCard` is going, or `nil` once it's there. The search and the form are both on screen
    /// until then.
    @State private var destination: Destination?
    @FocusState private var isSearchFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(draft: Binding<CardDraft>) {
        _draft = draft
        _isSearching = State(initialValue: draft.wrappedValue.card == nil)
    }

    var body: some View {
        ZStack {
            if !isSearching || destination == .search {
                crossfading(
                    fields
                        .safeAreaBar(edge: .top, spacing: 8) {
                            chosenCardNames
                        }
                        .cardDetail($enlargedCard, isSourceHidden: $isChosenCardHidden) { printing in
                            draft.card = printing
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
                    onSelect: choose
                )
            }
        }
        .safeAreaBar(edge: .bottom) {
            CardSearchField(text: $searchText, isFocused: $isSearchFocused, onCancel: endSearch)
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
            CardImageView(
                name: tappedCard.card.printedName,
                url: tappedCard.card.faces.first?.images.normal,
                placeholder: tappedCard.image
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

    /// The chosen card's names and set. Tapping it starts a search.
    private var chosenCardNames: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: beginSearch) {
                VStack(alignment: .leading, spacing: 0) {
                    if let card = draft.card {
                        Text(card.printedName)
                        if card.printedName != card.name {
                            Text(card.name)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("Search card name")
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

            if let card = draft.card {
                Text(verbatim: "\(card.setName) #\(card.collectorNumber)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 16)
            }
        }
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
        ) { card, frame, image in
            isSearchFocused = false
            searchedCard = TappedCard(card: card, frame: frame, image: image)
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
                Toggle("Foil", isOn: $draft.isFoil)
            } header: {
                // A row would clip the card to the section's rounded corners.
                if let card = draft.card {
                    chosenCardImage(card)
                        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 20, trailing: 0))
                }
            }
            Section {
                Stepper(value: $draft.quantity, in: 1...99) {
                    LabeledContent("Quantity", value: draft.quantity, format: .number)
                }
            }
            Section {
                placeholderLink("Destination")
            }
        }
        .formStyle(.grouped)
    }

    /// The card at the size it has in a grid. Tapping it shows it large.
    private func chosenCardImage(_ card: ScryfallClient.CardResult) -> some View {
        LazyVGrid(columns: CardGrid.columns) {
            CardGridItem(
                card: card,
                placeholder: card.id == slidingCard?.id ? slidingCard?.image : nil
            ) { frame, image in
                withTransaction(\.disablesAnimations, true) {
                    enlargedCard = TappedCard(card: card, frame: frame, image: image)
                }
            } onMove: { frame in
                enlargedCard?.frame = frame
                formCard = TappedCard(
                    card: card,
                    frame: frame,
                    image: card.id == formCard?.id ? formCard?.image : nil
                )
                slideCard(to: frame, in: .form)
            } onLoad: { image in
                if card.id == formCard?.id {
                    formCard?.image = image
                }
            }
            // Forgets the previous card's image.
            .id(card.id)
            .opacity(isChosenCardHidden || destination != nil ? 0 : 1)
        }
    }

    /// A link to a page that hasn't been built yet.
    private func placeholderLink(_ title: LocalizedStringKey) -> some View {
        NavigationLink(title) {
            ContentUnavailableView("Coming Soon", systemImage: "hammer")
                .navigationTitle(title)
                .toolbarTitleDisplayMode(.inline)
        }
    }
}
