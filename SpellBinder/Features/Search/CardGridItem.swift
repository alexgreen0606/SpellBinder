import SwiftUI

/// A tappable card in a grid that reports where it is on screen, so it can be animated from there.
struct CardGridItem: View {
    let card: ScryfallClient.CardResult
    /// What the label says, or `nil` for just the card, without a case.
    let label: GradedCardDetails?
    /// Whether it appears as just the card, which then moves into the case. Starts in the same place as a card without one.
    var startsWithoutCase = false
    /// Shown until the image of the card's front loads.
    var placeholder: Image?
    /// Called with the frame in global coordinates, and the image of the card's front if that has loaded.
    let onSelect: (CGRect, Image?) -> Void
    /// Called with the new frame in global coordinates whenever it moves.
    let onMove: (CGRect) -> Void
    /// Called with the image of the card's front once it loads.
    var onLoad: (Image) -> Void = { _ in }

    @State private var frame = CGRect.zero
    @State private var image: Image?
    @State private var hasCase = false
    private var labelHeight = GradedCardLabelHeight()

    /// How long the card takes to move into its case.
    static let caseDuration = 0.3

    var body: some View {
        Button {
            onSelect(frame, image)
        } label: {
            if let label {
                if startsWithoutCase {
                    cardMovingIntoCase(label)
                } else {
                    LoadingGradedCard(
                        details: label,
                        name: card.printedName,
                        url: card.images?.normal,
                        back: card.back,
                        placeholder: placeholder,
                        onLoad: didLoad
                    )
                }
            } else {
                sides
                    .contentShape(CardShape())
            }
        }
        .buttonStyle(.plain)
        .cardSource(card.id)
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { newFrame in
            frame = newFrame
            onMove(newFrame)
        }
    }

    private func cardMovingIntoCase(_ label: GradedCardDetails) -> some View {
        let labelHeight = labelHeight(lineCount: label.labelLineCount)
        return GradedCard(details: label) {
            EmptyCardSlot()
                .aspectRatio(CardShape.aspectRatio, contentMode: .fit)
        }
        .opacity(hasCase ? 1 : 0)
        .overlay(alignment: .bottom) {
            sides
                .visualEffect { [hasCase] content, proxy in
                    // Without a case, the card is as wide as the case, and at the top of it.
                    let padding = GradedCardMetrics.padding
                    let width = proxy.size.width + 2 * padding
                    let center = labelHeight + 2 * padding + proxy.size.height / 2
                    return content
                        .scaleEffect(hasCase ? 1 : width / max(proxy.size.width, 1))
                        .offset(y: hasCase ? 0 : width / CardShape.aspectRatio / 2 - center)
                }
                .padding(GradedCardMetrics.padding)
        }
        .onAppear {
            withAnimation(.smooth(duration: Self.caseDuration)) {
                hasCase = true
            }
        }
    }

    private var sides: some View {
        CardSidesView(
            name: card.printedName,
            url: card.images?.normal,
            back: card.back,
            placeholder: placeholder,
            isInSlot: true,
            onLoad: didLoad
        )
    }

    private func didLoad(_ newImage: Image) {
        image = newImage
        onLoad(newImage)
    }
}
