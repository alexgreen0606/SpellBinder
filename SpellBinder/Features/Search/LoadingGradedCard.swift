import SwiftUI

/// A card from Scryfall in its case. The case shimmers until the image of the card's front is there, so that it appears
/// together with everything that the label says. If the image doesn't load, the card's name takes its place.
struct LoadingGradedCard: View {
    /// The images that have loaded since the app was opened. Cards that appear again with one of these don't wait for it,
    /// because it's only a moment until it's back, and the whole case would flicker while scrolling.
    private static var loadedURLs: Set<URL> = []

    let details: GradedCardDetails
    /// `nil` while the card can't be selected.
    let isSelected: Bool?
    let name: String
    let url: URL?
    let back: CardBack?
    /// Shown until the image is ready. There's nothing to wait for with this.
    let placeholder: Image?
    /// Called with the image once it loads.
    let onLoad: (Image) -> Void

    @State private var isLoaded: Bool

    init(
        details: GradedCardDetails,
        isSelected: Bool? = nil,
        name: String,
        url: URL?,
        back: CardBack?,
        placeholder: Image? = nil,
        onLoad: @escaping (Image) -> Void = { _ in }
    ) {
        self.details = details
        self.isSelected = isSelected
        self.name = name
        self.url = url
        self.back = back
        self.placeholder = placeholder
        self.onLoad = onLoad
        _isLoaded = State(initialValue: url.map(Self.loadedURLs.contains) ?? true)
    }

    private var isReady: Bool { isLoaded || placeholder != nil }

    var body: some View {
        GradedCard(details: details, isSelected: isSelected) {
            CardSidesView(
                name: name,
                url: url,
                back: back,
                placeholder: placeholder,
                // The whole case does.
                shimmers: isReady,
                isInSlot: true,
                onLoad: { image in
                    if let url {
                        Self.loadedURLs.insert(url)
                    }
                    show()
                    onLoad(image)
                },
                onFail: show
            )
        }
        .opacity(isReady ? 1 : 0)
        .overlay {
            if !isReady {
                Shimmer()
                    .clipShape(GradedCardShape())
                    .transition(.opacity)
                // Everything else is hidden from VoiceOver until then.
                Color.clear
                    .accessibilityElement()
                    .accessibilityLabel(name)
            }
        }
        .contentShape(GradedCardShape())
    }

    private func show() {
        guard !isLoaded else { return }
        withAnimation(.easeOut(duration: 0.2)) {
            isLoaded = true
        }
    }
}
