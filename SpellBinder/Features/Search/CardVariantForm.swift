import SwiftUI

/// Every variant of a card in a grid that can be searched by set. Tapping one chooses it. Always slides down when it closes.
struct CardVariantForm: View {
    let cardName: String
    let variants: [LargeCardItem]
    /// Whether there are more variants to load. Searches need all of them.
    let hasMore: Bool
    let didFailToLoadMore: Bool
    let selectedID: UUID
    /// The images that have already loaded somewhere else, by card ID.
    let images: [UUID: Image]
    /// Called when the form appears, and again if the user wants to try again.
    let onLoadMore: () -> Void
    /// Whether to leave a gap for the variant with an ID, because it's on its way here or somewhere else.
    let isHidden: (UUID) -> Bool
    /// Called with a variant, with the label that it has here, and the frame of its case in global coordinates whenever that
    /// moves.
    let onMove: (LargeCardItem, CGRect) -> Void
    /// Called with the variant and what it looks like here.
    let onSelect: (ExpandedCard) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(FlippedCards.self) private var flippedCards: FlippedCards?
    @State private var windowScene: UIWindowScene?
    @State private var slideDown = SheetSlideDown()
    @State private var searchText = ""

    var body: some View {
        let matches = matches
        NavigationStack {
            ScrollView {
                grid(of: matches)
                LoadMoreFooter(hasMore: hasMore, didFail: didFailToLoadMore, onLoadMore: onLoadMore)
            }
            .contentMargins(.top, CardGrid.topMargin, for: .scrollContent)
            .scrollDismissesKeyboard(.immediately)
            .overlay {
                if matches.isEmpty, !hasMore {
                    ContentUnavailableView.search(text: searchText)
                }
            }
            .debouncedSearchable(text: $searchText, prompt: "Search set names...")
            // Keeps the close button visible while searching.
            .searchPresentationToolbarBehavior(.avoidHidingContent)
            .autocorrectionDisabled()
            .navigationTitle("Variants")
            .navigationSubtitle(cardName)
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) {
                        slideDown.prepare()
                        dismiss()
                    }
                }
            }
        }
        .slidesDown(with: slideDown)
        .onWindowSceneChange { windowScene = $0 }
        .onAppear(perform: onLoadMore)
    }

    private func grid(of variants: [LargeCardItem]) -> some View {
        let columnCount = CardGrid.columns.count
        let lineCounts = variants.labelLineCounts(columnCount: columnCount)
        return LazyVGrid(columns: CardGrid.columns, spacing: CardGrid.spacing) {
            ForEach(Array(variants.enumerated()), id: \.element.id) { index, variant in
                CardVariantButton(
                    variant: variant,
                    labelLineCount: lineCounts[index / columnCount],
                    isSelected: variant.id == selectedID,
                    isHidden: isHidden,
                    placeholder: images[variant.id],
                    onMove: onMove
                ) { variant, image, frame in
                    slideDown.prepare()
                    onSelect(
                        ExpandedCard(
                            item: variant,
                            image: image ?? images[variant.id],
                            isFlipped: flippedCards?.contains(variant.back) ?? false,
                            backImage: flippedCards?.image(of: variant.back),
                            frame: frame,
                            scene: windowScene
                        )
                    )
                }
            }
        }
        .padding(.horizontal)
    }

    /// The ones from sets whose name or code matches what the user typed, in the same order. All of them if there's no text.
    private var matches: [LargeCardItem] {
        let query = SetQuery(searchText)
        return variants.filter { query.rank(name: $0.details.setName, code: $0.details.setCode) != nil }
    }
}

/// Goes below a grid while there are more cards on the way.
struct LoadMoreFooter: View {
    let hasMore: Bool
    let didFail: Bool
    let onLoadMore: () -> Void

    var body: some View {
        if hasMore {
            if didFail {
                Button("Couldn’t load more. Try again.", action: onLoadMore)
                    .padding()
            } else {
                LoadingCardRow()
                    .padding(.horizontal)
                    .padding(.top, CardGrid.spacing)
            }
        }
    }
}

private struct CardVariantButton: View {
    let variant: LargeCardItem
    let labelLineCount: Int
    let isSelected: Bool
    let isHidden: (UUID) -> Bool
    let placeholder: Image?
    let onMove: (LargeCardItem, CGRect) -> Void
    /// Called with the variant, its image if it has loaded, and the frame of its case in global coordinates.
    let onSelect: (LargeCardItem, Image?, CGRect) -> Void

    /// Keeps the frame without updating the view whenever the grid scrolls.
    private final class FrameStorage {
        var frame = CGRect.zero
    }

    @State private var image: Image?
    @State private var storage = FrameStorage()

    var body: some View {
        var variant = variant
        variant.details.labelLineCount = labelLineCount
        return Button { [variant] in
            onSelect(variant, image, storage.frame)
        } label: {
            CardVariantCase(variant: variant, isSelected: isSelected, placeholder: placeholder) { image = $0 }
        }
        .buttonStyle(.plain)
        // Never fades, because it trades places with a copy that looks the same.
        .animation(nil) { content in
            content.opacity(isHidden(variant.id) ? 0 : 1)
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { [variant] frame in
            storage.frame = frame
            onMove(variant, frame)
        }
    }
}
