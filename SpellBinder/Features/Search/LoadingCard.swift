import SwiftUI

/// Shimmers in the place of a card that isn't known yet. Once it is, its own view shimmers until its image is there.
struct LoadingCard: View {
    let hasCase: Bool
    /// How many prices there probably are on the case's label.
    let labelLineCount: Int

    private var labelHeight = GradedCardLabelHeight()

    init(hasCase: Bool = true, labelLineCount: Int = 1) {
        self.hasCase = hasCase
        self.labelLineCount = labelLineCount
    }

    var body: some View {
        Group {
            if hasCase {
                VStack(spacing: GradedCardMetrics.padding) {
                    Color.clear
                        .frame(height: labelHeight(lineCount: labelLineCount))
                    Color.clear
                        .aspectRatio(CardShape.aspectRatio, contentMode: .fit)
                }
                .padding(GradedCardMetrics.padding)
                .background { Shimmer() }
                .clipShape(GradedCardShape())
            } else {
                Shimmer()
                    .aspectRatio(CardShape.aspectRatio, contentMode: .fit)
                    .clipShape(CardShape())
            }
        }
        .accessibilityHidden(true)
    }
}

/// A row of a card grid whose cards are on the way.
struct LoadingCardRow: View {
    var hasCase = true
    var labelLineCount = 1

    var body: some View {
        HStack(spacing: CardGrid.spacing) {
            ForEach(CardGrid.columns.indices, id: \.self) { _ in
                LoadingCard(hasCase: hasCase, labelLineCount: labelLineCount)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Loading Cards")
    }
}

/// Fills the screen until the first cards of a `CardGrid` are there, which then take the same places.
struct LoadingCardGrid: View {
    /// Enough for any screen.
    static let rowCount = 6

    var hasCases = true

    var body: some View {
        ScrollView {
            VStack(spacing: CardGrid.spacing) {
                ForEach(0..<Self.rowCount, id: \.self) { _ in
                    LoadingCardRow(hasCase: hasCases)
                }
            }
            .padding(.horizontal)
            .accessibilityElement()
            .accessibilityLabel("Loading Cards")
        }
        .belowCollapsingHeader()
        .scrollDisabled(true)
    }
}
