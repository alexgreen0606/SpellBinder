import SwiftUI

/// A card's image at standard Magic card proportions. Shows a dimmed card back while the image loads,
/// or the card's name if it fails.
struct CardImageView: View {
    let name: String
    let url: URL?
    /// A sharper image that replaces the one at `url` once it loads.
    var largeURL: URL?
    /// Shown instead of the card back until the image at `url` is ready.
    var placeholder: Image?
    /// Called with the image once it loads.
    var onLoad: (Image) -> Void = { _ in }

    var body: some View {
        AsyncImage(url: url) { phase in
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
            } else if let placeholder {
                placeholder.resizable()
            } else {
                Image(.cardBack).resizable()
                    .opacity(0.3)
            }
        }
        .overlay {
            if let largeURL {
                AsyncImage(url: largeURL) { image in
                    image.resizable()
                } placeholder: {
                    Color.clear
                }
            }
        }
        .aspectRatio(CardShape.aspectRatio, contentMode: .fit)
        .clipShape(CardShape())
        .accessibilityElement()
        .accessibilityLabel(name)
        .accessibilityAddTraits(.isImage)
    }
}

/// A Magic card's outline, with corners that scale with the card's size.
struct CardShape: Shape {
    /// Magic cards measure 63 × 88 mm.
    static let aspectRatio: CGFloat = 63 / 88

    nonisolated func path(in rect: CGRect) -> Path {
        Path(roundedRect: rect, cornerRadius: rect.width * 0.05)
    }
}
