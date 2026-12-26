import SwiftUI

/// A large card in its case, hovering over the dimmed screen, in a horizontal scroll with others. Tapping anywhere
/// closes it.
///
/// The card zooms out of its place on the presenting screen when the view appears, and the current one
/// zooms back into its own on close. So present this view without an animation and over a clear
/// background.
struct CardCarousel<Footer: View>: View {
    let items: [CardCarouselItem]
    /// The card in the center.
    @Binding var currentID: String?
    /// Finds a card's place on the presenting screen. Only used right before zooming. Fades instead if it
    /// returns `nil`.
    let source: (String) -> CardCarouselSource?
    /// The first card's image if it has already loaded, so the zoom never starts from a blank card.
    let image: Image?
    /// Called with the ID of the card that the presenting screen should hide its copy of, if any.
    let onHideSource: (String?) -> Void
    let onClose: () -> Void
    /// Goes after the last card.
    @ViewBuilder let footer: Footer

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The card that `image` belongs to.
    @State private var firstID: String?
    /// Where the card zooms from, then where it zooms to.
    @State private var currentSource: CardCarouselSource?
    @State private var isZoomed = false
    /// The other cards stay hidden while the current one zooms.
    @State private var showsNeighbors = false
    @State private var isClosing = false

    init(
        items: [CardCarouselItem],
        currentID: Binding<String?>,
        image: Image?,
        source: @escaping (String) -> CardCarouselSource?,
        onHideSource: @escaping (String?) -> Void,
        onClose: @escaping () -> Void,
        @ViewBuilder footer: () -> Footer = { EmptyView() }
    ) {
        self.items = items
        _currentID = currentID
        self.image = image
        self.source = source
        self.onHideSource = onHideSource
        self.onClose = onClose
        self.footer = footer()
        _firstID = State(initialValue: currentID.wrappedValue)
        _currentSource = State(initialValue: currentID.wrappedValue.flatMap(source))
    }

    /// The place to zoom from or to, unless the view should fade instead.
    private var zoomSource: CardCarouselSource? {
        reduceMotion ? nil : currentSource
    }

    var body: some View {
        GeometryReader { geometry in
            let frame = geometry.frame(in: .global)
            // Leaves a sliver of the neighboring cards visible on each side.
            let cardWidth = max(1, min(frame.width - 48, LargeGradedCardMetrics.maxWidth(forHeight: frame.height)))

            carousel(cardWidth: cardWidth, size: frame.size)
                .scaleEffect(isZoomed ? 1 : (zoomSource?.frame.width ?? cardWidth) / cardWidth)
                .offset(isZoomed ? .zero : offset(from: frame))
                .opacity(carouselOpacity)
        }
        .background {
            Color.black
                .opacity(isZoomed ? 0.6 : 0)
                .ignoresSafeArea()
                .onTapGesture(perform: close)
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .onAppear {
            hideSource()
            withAnimation(.spring(duration: 0.4, bounce: 0.15)) {
                isZoomed = true
            } completion: {
                guard !isClosing else { return }
                withAnimation(.easeOut(duration: 0.2)) {
                    showsNeighbors = true
                }
            }
        }
    }

    private func carousel(cardWidth: CGFloat, size: CGSize) -> some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 12) {
                ForEach(items) { item in
                    LargeGradedCard(
                        details: item.details,
                        width: cardWidth,
                        smallWidth: item.id == currentID ? zoomSource?.frame.width : nil,
                        isZoomed: isZoomed
                    ) {
                        CardImageView(
                            name: item.name,
                            url: item.url,
                            largeURL: item.largeURL,
                            // The first card reuses the image that's already on screen.
                            placeholder: item.id == firstID ? image : nil
                        )
                    }
                    // Any larger, and the label wouldn't fit above the card.
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                    .opacity(showsNeighbors || item.id == currentID ? 1 : 0)
                }
                footer
                    // The stack assumes that everything in it is as wide as what it has shown so far.
                    // Anything else moves the current card when others are added before it.
                    .frame(width: cardWidth, alignment: .leading)
                    .opacity(showsNeighbors ? 1 : 0)
            }
            .scrollTargetLayout()
            .frame(height: size.height)
        }
        .contentMargins(.horizontal, (size.width - cardWidth) / 2, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $currentID, anchor: .center)
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .contentShape(.rect)
        .onTapGesture(perform: close)
    }

    /// Stays opaque while zooming, unless there's nowhere to zoom to or the card has to give way to
    /// something else on the presenting screen as it lands.
    private var carouselOpacity: Double {
        isZoomed || zoomSource?.isSameCard == true ? 1 : 0
    }

    private func offset(from frame: CGRect) -> CGSize {
        guard let source = zoomSource?.frame else { return .zero }
        return CGSize(width: source.midX - frame.midX, height: source.midY - frame.midY)
    }

    private func hideSource() {
        onHideSource(zoomSource?.isSameCard == true ? currentID : nil)
    }

    private func close() {
        guard !isClosing else { return }
        isClosing = true
        currentSource = currentID.flatMap(source)
        hideSource()
        withAnimation(.easeOut(duration: 0.1)) {
            showsNeighbors = false
        }
        withAnimation(.smooth(duration: 0.35)) {
            isZoomed = false
        } completion: {
            onHideSource(nil)
            onClose()
        }
    }
}

/// A card's place on the screen behind a `CardCarousel`.
struct CardCarouselSource {
    /// Where the card's case is, in global coordinates.
    let frame: CGRect
    /// Whether the whole card is there. If not, the large card fades as it zooms.
    let isSameCard: Bool
}

struct CardCarouselItem: Identifiable {
    let id: String
    let name: String
    let url: URL?
    /// A sharper version of the image at `url`.
    let largeURL: URL?
    let details: GradedCardDetails
}
