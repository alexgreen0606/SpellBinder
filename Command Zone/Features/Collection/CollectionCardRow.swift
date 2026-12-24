import SwiftUI

/// A card in the collection: its artwork, printing, value, and the number of copies. Tapping it shows it
/// large.
struct CollectionCardRow: View {
    let card: CollectionCard

    @Environment(CollectionCardPresenter.self) private var presenter
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Button {
            // Only the artwork has loaded, not the whole card.
            presenter.open(card, image: nil)
        } label: {
            content
        }
        .buttonStyle(.plain)
    }

    private var content: some View {
        HStack(spacing: 12) {
            art
            VStack(alignment: .leading, spacing: 2) {
                Text(card.printedName)
                Text(details)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                CollectionCardValue(card: card)
            }
            .lineLimit(dynamicTypeSize.isAccessibilitySize ? nil : 1)
            Spacer(minLength: 0)
            Text(verbatim: "×\(card.quantity)")
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .accessibilityLabel("Quantity: \(card.quantity)")
        }
        .contentShape(.rect)
    }

    private var art: some View {
        Rectangle()
            .fill(.quaternary)
            .overlay {
                AsyncImage(url: card.artURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.clear
                }
            }
            // About as tall as the text next to it. Doesn't grow with it, to leave room for larger text.
            .frame(width: 80, height: 60)
            .clipShape(.rect(cornerRadius: 8))
            .collectionCardSource(card, isWholeCard: false)
            .accessibilityHidden(true)
    }

    /// Leaves out the finish and language if they're the usual ones.
    private var details: String {
        var details = ["\(card.setName) #\(card.collectorNumber)"]
        if card.finish != .regular {
            details.append(String(localized: card.finish.name))
        }
        if card.language != .english {
            details.append(card.language.name)
        }
        return details.joined(separator: " · ")
    }
}
