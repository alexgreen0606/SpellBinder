import SwiftUI

/// The cards that the user has turned around. They show their back everywhere until the user turns them around again or
/// quits the app.
@Observable
final class FlippedCards {
    /// By the printing's ID, so that every copy of a card shows the same side.
    private var printingIDs: Set<UUID> = []
    /// The backs of the cards that have been turned around, by the printing's ID. Keeps those from starting out blank
    /// when they appear somewhere else. Not observed, because every view also loads its own.
    @ObservationIgnored private var images: [UUID: Image] = [:]

    func contains(_ back: CardBack?) -> Bool {
        back.map { printingIDs.contains($0.printingID) } ?? false
    }

    /// Turns a card around. `image` is the one of its back, if it has loaded.
    func flip(_ back: CardBack, image: Image?) {
        printingIDs.formSymmetricDifference([back.printingID])
        if let image {
            images[back.printingID] = image
        }
    }

    func image(of back: CardBack?) -> Image? {
        back.flatMap { images[$0.printingID] }
    }

    /// Only keeps it if the card is turned around, because there could be any number of others.
    fileprivate func didLoad(_ image: Image, of back: CardBack) {
        if contains(back) {
            images[back.printingID] = image
        }
    }
}

/// A `CardImageView` of the side of a card that the user has turned to.
struct CardSidesView: View {
    let name: String
    let url: URL?
    /// A sharper image of the front.
    var largeURL: URL?
    let back: CardBack?
    /// Whether a card without a `back` shows the usual one. `nil` if it can't be turned to that.
    var showsUsualBack: Bool?
    /// Whether to have the back ready before the card is turned around, with its sharper image.
    var preloadsBack = false
    /// Shown until the front is ready, instead of a shimmer.
    var placeholder: Image?
    /// Turn this off if something around the card already shows that the front is loading.
    var shimmers = true
    /// Whether there's an `EmptyCardSlot` behind it until either side is ready.
    var isInSlot = false
    /// Called with the image of the front once it loads, and again with the sharper one if there is one.
    var onLoad: (Image) -> Void = { _ in }
    /// Called if the front doesn't load.
    var onFail: () -> Void = {}
    /// The same as `onLoad` for the back.
    var onBackLoad: (Image) -> Void = { _ in }

    @Environment(FlippedCards.self) private var flippedCards: FlippedCards?

    var body: some View {
        let isFlipped = back == nil ? showsUsualBack ?? false : flippedCards?.contains(back) ?? false
        let backImage = flippedCards?.image(of: back)
        FlippableCard(isFlipped: isFlipped) {
            CardImageView(
                name: name,
                url: url,
                largeURL: largeURL,
                placeholder: placeholder,
                shimmers: shimmers,
                isInSlot: isInSlot,
                onLoad: onLoad,
                onFail: onFail
            )
        } back: {
            // Stays after the card is turned back, so that it can be seen turning.
            if let back, preloadsBack || isFlipped || backImage != nil {
                CardImageView(
                    name: name,
                    url: back.url,
                    largeURL: preloadsBack ? back.largeURL : nil,
                    placeholder: backImage,
                    isInSlot: isInSlot
                ) { image in
                    flippedCards?.didLoad(image, of: back)
                    onBackLoad(image)
                }
            } else if back == nil, showsUsualBack != nil {
                CardImageView(
                    name: name,
                    url: UsualCardBack.url,
                    largeURL: UsualCardBack.largeURL,
                    onLoad: onBackLoad
                )
            }
        }
    }
}

/// A card that turns around when `isFlipped` changes in an animation. Fades between the sides instead if the user
/// prefers less motion.
struct FlippableCard<Front: View, Back: View>: View {
    let isFlipped: Bool
    @ViewBuilder let front: Front
    /// Has to have the same size as `front`. Can be empty if the card never flips.
    @ViewBuilder let back: Back

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            front
                .modifier(CardSide(turn: isFlipped ? 1 : 0, isTurning: !reduceMotion))
                .accessibilityHidden(isFlipped)
            back
                .modifier(CardSide(turn: isFlipped ? 0 : 1, isTurning: !reduceMotion))
                .accessibilityHidden(!isFlipped)
        }
    }
}

/// One side of a card that's turning around. It gets narrower until its edge faces the viewer, and stays invisible
/// from there, which is when the other side starts to get wider.
private struct CardSide: ViewModifier, Animatable {
    /// How far the side has turned away, from 0 to 1.
    var turn: CGFloat
    /// Whether it gets narrower, or only fades.
    let isTurning: Bool

    nonisolated var animatableData: CGFloat {
        get { turn }
        set { turn = newValue }
    }

    func body(content: Content) -> some View {
        if isTurning {
            content
                // How wide a turning card looks from the front. A width of 0 isn't valid.
                .scaleEffect(x: max(0.001, abs(cos(turn * .pi))))
                .opacity(turn < 0.5 ? 1 : 0)
        } else {
            content
                .opacity(1 - turn)
        }
    }
}
