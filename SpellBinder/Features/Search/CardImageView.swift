import SwiftUI

/// A card's image at standard Magic card proportions. Leaves its space empty while the image loads, or
/// shows the card's name if it fails.
struct CardImageView: View {
    let name: String
    let url: URL?
    /// A sharper image that replaces the one at `url` once it loads.
    var largeURL: URL?
    /// Shown until the image at `url` is ready.
    var placeholder: Image?
    /// Whether it shimmers until then if there's no placeholder, instead of leaving its space empty.
    var shimmers = false
    /// Whether there's an `EmptyCardSlot` behind it until then.
    var isInSlot = false
    /// Called with the image once it loads, and again with the sharper one if there is one.
    var onLoad: (Image) -> Void = { _ in }

    var body: some View {
        AsyncImage(
            url: url,
            transaction: Transaction(animation: shimmers && placeholder == nil ? .easeOut(duration: 0.2) : nil)
        ) { phase in
            if let image = phase.image {
                image.resizable()
                    .onAppear { onLoad(image) }
            } else if url == nil || phase.error != nil {
                Rectangle()
                    .fill(.quaternary)
                    .overlay {
                        Text(name)
                            .font(.caption)
                            .multilineTextAlignment(.center)
                            .padding(4)
                    }
                    .background { slot }
            } else if let placeholder {
                placeholder.resizable()
            } else if shimmers {
                Shimmer()
                    .background { slot }
            } else if isInSlot {
                EmptyCardSlot()
            } else {
                Color.clear
            }
        }
        .overlay {
            if let largeURL {
                AsyncImage(url: largeURL) { image in
                    image.resizable()
                        .onAppear { onLoad(image) }
                } placeholder: {
                    Color.clear
                }
            }
        }
        .asyncImageURLSession(ScryfallClient.session)
        .aspectRatio(CardShape.aspectRatio, contentMode: .fit)
        .clipShape(CardShape())
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityAddTraits(.isImage)
    }

    @ViewBuilder
    private var slot: some View {
        if isInSlot {
            EmptyCardSlot()
        }
    }
}

/// A Magic card's outline, with corners that scale with the card's size.
nonisolated struct CardShape: Shape {
    /// Magic cards measure 63 × 88 mm.
    static let aspectRatio: CGFloat = 63 / 88
    /// Compared to the card's width.
    static let cornerRadius: CGFloat = 0.05

    func path(in rect: CGRect) -> Path {
        Path(roundedRect: rect, cornerRadius: rect.width * Self.cornerRadius)
    }
}
