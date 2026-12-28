import SwiftUI

/// The selected variant of a card on one half, and a small grid of the first variants on the other. Tapping the
/// card shows it large, so it needs `cardCarousel`. Tapping the grid opens it, so it needs `cardVariantGrid`.
struct CardVariantsView: View {
    let variants: [CardCarouselItem]
    let selection: CardCarouselItem
    let width: CGFloat
    /// The selected variant's image, if it has loaded somewhere else.
    let placeholder: Image?
    let isSelectionHidden: Bool
    /// Called with the frame of the selected variant's case in global coordinates whenever it moves.
    let onSelectionMove: (CGRect) -> Void

    @Environment(CardPresenter.self) private var cardPresenter
    @Environment(CardVariantGridPresenter.self) private var gridPresenter
    @ScaledMetric(relativeTo: .caption2) private var labelHeight = GradedCardMetrics.labelHeight

    var body: some View {
        let metrics = CardVariantMetrics(width: width, labelHeight: labelHeight)
        HStack(alignment: .top, spacing: CardVariantMetrics.halfSpacing) {
            selectedCard
                .frame(width: metrics.selectionWidth)
            grid(metrics)
        }
    }

    private var selectedCard: some View {
        Button {
            cardPresenter.open(selection.id, image: gridPresenter.images[selection.id] ?? placeholder)
        } label: {
            CardVariantCase(variant: selection, images: gridPresenter, placeholder: placeholder)
        }
        .buttonStyle(.plain)
        .cardSource(selection.id)
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { frame in
            onSelectionMove(frame)
        }
        .opacity(isSelectionHidden ? 0 : 1)
        // Fades to the next variant when another one is selected.
        .id(selection.id)
        .transition(.opacity)
    }

    private func grid(_ metrics: CardVariantMetrics) -> some View {
        Button {
            gridPresenter.isOpen = true
        } label: {
            CardVariantGrid(
                variants: Array(variants.prefix(CardVariantMetrics.previewCount)),
                metrics: metrics,
                images: gridPresenter
            )
            .allowsHitTesting(false)
            // It's the open grid, just smaller, so that it can zoom between the two.
            .scaleEffect(metrics.previewScale, anchor: .topLeading)
            .frame(
                width: metrics.previewSize.width,
                height: metrics.previewSize.height,
                alignment: .topLeading
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { frame in
            gridPresenter.previewFrame = frame
        }
        .opacity(gridPresenter.isPreviewHidden ? 0 : 1)
        .accessibilityElement()
        .accessibilityLabel("All Variants")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            gridPresenter.isOpen = true
        }
    }
}

/// Opens a small grid of variants over the whole screen.
@Observable
final class CardVariantGridPresenter {
    fileprivate(set) var isOpen = false {
        didSet {
            if isOpen {
                isPreviewHidden = true
            }
        }
    }
    /// The small grid is hidden while the open one zooms, so they look like the same one.
    fileprivate(set) var isPreviewHidden = false
    /// Where the small grid is, in global coordinates. Not observed, because it's only needed when zooming.
    @ObservationIgnored fileprivate(set) var previewFrame = CGRect.zero
    /// The images that have loaded anywhere, by card ID, so that no variant starts out blank when it's already
    /// visible somewhere else. Not observed, because every view also loads its own.
    @ObservationIgnored fileprivate(set) var images: [UUID: Image] = [:]
}

extension View {
    /// Lets `presenter` open the grid of a `CardVariantsView` that has the same variants and width.
    func cardVariantGrid(
        _ presenter: CardVariantGridPresenter,
        variants: [CardCarouselItem],
        selection: Binding<UUID>,
        width: CGFloat
    ) -> some View {
        environment(presenter)
            .fullScreenCover(isPresented: Binding { presenter.isOpen } set: { presenter.isOpen = $0 }) {
                OpenCardVariantGrid(
                    presenter: presenter,
                    variants: variants,
                    selection: selection,
                    width: width
                )
                // The same limit as for the small grid.
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .presentationBackground(.clear)
            }
            // The grid animates itself.
            .transaction(value: presenter.isOpen) { transaction in
                transaction.disablesAnimations = true
            }
    }
}

/// Every variant in a grid that scrolls over the dimmed screen. Tapping one selects it, and tapping anywhere else
/// keeps the selection. Both close the grid.
///
/// It zooms out of the small grid when it appears, and back into it on close.
private struct OpenCardVariantGrid: View {
    let presenter: CardVariantGridPresenter
    let variants: [CardCarouselItem]
    @Binding var selection: UUID
    let width: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .caption2) private var labelHeight = GradedCardMetrics.labelHeight
    @State private var isZoomed = false
    /// The variants that aren't in the small grid stay hidden while it zooms.
    @State private var showsEveryVariant = false
    @State private var isScrolled = false
    /// Whether the grid fades while it zooms back, because it no longer looks like the small one.
    @State private var isFading = false
    @State private var isClosing = false

    var body: some View {
        let metrics = CardVariantMetrics(width: width, labelHeight: labelHeight)
        GeometryReader { geometry in
            let frame = geometry.frame(in: .global)
            let gridHeight = metrics.gridHeight(forCount: variants.count)
            let topPadding = max(16, (frame.height - gridHeight) / 2)
            let origin = CGPoint(x: (frame.width - width) / 2, y: topPadding)
            let scale = isZoomed || reduceMotion ? 1 : metrics.previewScale

            ScrollView {
                CardVariantGrid(
                    variants: variants,
                    metrics: metrics,
                    images: presenter,
                    selectedID: selection,
                    hidesRest: !showsEveryVariant,
                    onSelect: select
                )
                .frame(maxWidth: .infinity)
                .padding(.top, topPadding)
                .padding(.bottom, 16)
            }
            .scrollClipDisabled()
            .scrollIndicators(showsEveryVariant ? .automatic : .hidden)
            .scrollBounceBehavior(.basedOnSize)
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top > 1
            } action: { _, isScrolled in
                self.isScrolled = isScrolled
            }
            .contentShape(.rect)
            .onTapGesture(perform: close)
            .scaleEffect(scale, anchor: .topLeading)
            .offset(
                isZoomed || reduceMotion ? .zero : CGSize(
                    width: presenter.previewFrame.minX - frame.minX - origin.x * scale,
                    height: presenter.previewFrame.minY - frame.minY - origin.y * scale
                )
            )
            .opacity(isZoomed || !(isFading || reduceMotion) ? 1 : 0)
        }
        .background {
            CardCarouselBackdrop()
                .opacity(isZoomed ? 1 : 0)
                .onTapGesture(perform: close)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
        .onAppear {
            withAnimation(.spring(duration: 0.4, bounce: 0.1)) {
                isZoomed = true
            } completion: {
                guard !isClosing else { return }
                withAnimation(.easeOut(duration: 0.2)) {
                    showsEveryVariant = true
                }
            }
        }
    }

    private func select(_ variantID: UUID) {
        guard !isClosing else { return }
        withAnimation(.smooth(duration: 0.35)) {
            selection = variantID
        }
        close()
    }

    private func close() {
        guard !isClosing else { return }
        isClosing = true
        isFading = isScrolled
        if !isScrolled {
            withAnimation(.easeOut(duration: 0.1)) {
                showsEveryVariant = false
            }
        }
        withAnimation(.smooth(duration: 0.35)) {
            isZoomed = false
            if isFading {
                presenter.isPreviewHidden = false
            }
        } completion: {
            presenter.isPreviewHidden = false
            presenter.isOpen = false
        }
    }
}

/// Variants in rows at their full size.
private struct CardVariantGrid: View {
    let variants: [CardCarouselItem]
    let metrics: CardVariantMetrics
    let images: CardVariantGridPresenter
    var selectedID: UUID?
    /// Whether the variants that don't fit in the small grid are invisible.
    var hidesRest = false
    var onSelect: (UUID) -> Void = { _ in }

    var body: some View {
        LazyVGrid(
            columns: Array(
                repeating: GridItem(.fixed(metrics.caseWidth), spacing: CardVariantMetrics.spacing),
                count: CardVariantMetrics.columnCount
            ),
            spacing: CardVariantMetrics.spacing
        ) {
            ForEach(Array(variants.enumerated()), id: \.element.id) { index, variant in
                Button {
                    onSelect(variant.id)
                } label: {
                    CardVariantCase(variant: variant, images: images)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(variant.id == selectedID ? .isSelected : [])
                .opacity(hidesRest && index >= CardVariantMetrics.previewCount ? 0 : 1)
            }
        }
        .frame(width: metrics.width)
    }
}

private struct CardVariantCase: View {
    let variant: CardCarouselItem
    let images: CardVariantGridPresenter
    /// Shown until the variant's image loads, if it hasn't anywhere yet.
    var placeholder: Image?

    var body: some View {
        GradedCard(details: variant.details) {
            CardImageView(
                name: variant.name,
                url: variant.url,
                placeholder: images.images[variant.id] ?? placeholder,
                onLoad: { images.images[variant.id] = $0 }
            )
        }
    }
}

/// The sizes of a `CardVariantsView` and its open grid.
private struct CardVariantMetrics {
    static let columnCount = 3
    /// As many as there are columns, because then the small grid has almost the same proportions as a single case.
    static let previewCount = columnCount * columnCount
    static let spacing = CardGrid.spacing
    /// The space between the selected variant and the small grid.
    static let halfSpacing: CGFloat = 12

    /// The width of the open grid, and of the selected variant and the small grid together.
    let width: CGFloat
    let labelHeight: CGFloat

    /// The width of a case in the open grid.
    var caseWidth: CGFloat {
        (width - Self.spacing * CGFloat(Self.columnCount - 1)) / CGFloat(Self.columnCount)
    }

    func gridHeight(forCount count: Int) -> CGFloat {
        let rowCount = CGFloat((count + Self.columnCount - 1) / Self.columnCount)
        return rowCount * caseHeight(forWidth: caseWidth) + (rowCount - 1) * Self.spacing
    }

    /// Makes the selected variant exactly as tall as the small grid, which takes up the rest of the width.
    var selectionWidth: CGFloat {
        // A case's height grows with its width at a steady rate, and the small grid's width with its height.
        let emptyCaseHeight = caseHeight(forWidth: 0)
        let gridProportion = width / gridHeight(forCount: Self.previewCount)
        return (width - Self.halfSpacing - gridProportion * emptyCaseHeight)
            / (1 + gridProportion / CardShape.aspectRatio)
    }

    var previewSize: CGSize {
        CGSize(width: width * previewScale, height: caseHeight(forWidth: selectionWidth))
    }

    /// How large the small grid is compared to the open one.
    var previewScale: CGFloat {
        caseHeight(forWidth: selectionWidth) / gridHeight(forCount: Self.previewCount)
    }

    private func caseHeight(forWidth width: CGFloat) -> CGFloat {
        let padding = GradedCardMetrics.padding
        return (width - 2 * padding) / CardShape.aspectRatio + labelHeight + 3 * padding
    }
}
