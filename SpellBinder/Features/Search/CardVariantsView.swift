import SwiftUI

/// The selected variant of a card on one half, and a small grid of the first variants on the other. Tapping the
/// card shows it large, so it needs `largeCard`. Tapping the grid opens it, so it needs `cardVariantGrid`.
///
/// The two are equally tall. How much of the width each one gets depends on the labels, so it can change a little along with
/// the selection.
struct CardVariantsView: View {
    let variants: [LargeCardItem]
    /// Whether there are more variants on the way, which the small grid waits for.
    let isLoading: Bool
    let selection: LargeCardItem
    let width: CGFloat
    /// The selected variant's image, if it has loaded somewhere else.
    let placeholder: Image?
    let isSelectionHidden: Bool
    /// Called with the frame of the selected variant's case in global coordinates whenever it moves.
    let onSelectionMove: (CGRect) -> Void

    @Environment(CardPresenter.self) private var cardPresenter
    @Environment(CardVariantGridPresenter.self) private var gridPresenter
    private var labelHeight = GradedCardLabelHeight()

    var body: some View {
        let lineCount = gridPresenter.slidingLineCount ?? selection.details.prices.count
        let metrics = CardVariantMetrics(
            width: width,
            variants: variants,
            selectionLineCount: lineCount,
            labelHeight: labelHeight
        )
        HStack(alignment: .top, spacing: CardVariantMetrics.halfSpacing) {
            selectedCard(lineCount: lineCount)
                .frame(width: metrics.selectionWidth)
            grid(metrics)
        }
    }

    private func selectedCard(lineCount: Int) -> some View {
        var variant = selection
        variant.details.labelLineCount = lineCount
        return Button {
            cardPresenter.open(selection.id, image: gridPresenter.images[selection.id] ?? placeholder)
        } label: {
            CardVariantCase(
                variant: variant,
                placeholder: gridPresenter.images[selection.id] ?? placeholder,
                onLoad: { gridPresenter.images[selection.id] = $0 }
            )
        }
        .buttonStyle(.plain)
        .cardSource(selection.id)
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { frame in
            gridPresenter.selectionFrame = frame
            onSelectionMove(frame)
        }
        .opacity(isSelectionHidden || gridPresenter.isSelectionHidden ? 0 : 1)
        // Fades to the next variant when another one is selected.
        .id(selection.id)
        .transition(.opacity)
    }

    /// Shimmers as a whole until the variants and their images are there.
    private func grid(_ metrics: CardVariantMetrics) -> some View {
        let preview = Array(variants.prefix(CardVariantMetrics.previewCount))
        let hasImages = !isLoading && preview.allSatisfy { gridPresenter.loadedPreviewIDs.contains($0.id) }
        return Button {
            gridPresenter.isOpen = true
        } label: {
            ZStack(alignment: .topLeading) {
                if !isLoading {
                    CardVariantGrid(
                        variants: preview,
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
                    .opacity(gridPresenter.isPreviewReady ? 1 : 0)
                }
                if !gridPresenter.isPreviewReady {
                    Shimmer()
                        .clipShape(.rect(cornerRadius: 6))
                        .transition(.opacity)
                }
            }
            .frame(width: metrics.previewSize.width, height: metrics.previewSize.height)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!gridPresenter.isPreviewReady)
        .onChange(of: hasImages, initial: true) {
            if hasImages {
                gridPresenter.showPreview()
            }
        }
        .task(id: isLoading) {
            guard !isLoading else { return }
            // Some images can take long or never load. Those shimmer on their own from then on.
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled {
                gridPresenter.showPreview()
            }
        }
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { frame in
            gridPresenter.previewFrame = frame
        }
        .opacity(gridPresenter.isPreviewHidden ? 0 : 1)
        .accessibilityElement()
        .accessibilityLabel(gridPresenter.isPreviewReady ? "All Variants" : "Loading Variants")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            if gridPresenter.isPreviewReady {
                gridPresenter.isOpen = true
            }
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
    /// Whether the small grid is there, instead of something that stands in for all of it.
    fileprivate private(set) var isPreviewReady = false
    /// The variants in the small grid whose images have loaded.
    fileprivate(set) var loadedPreviewIDs: Set<UUID> = []
    /// The small grid is hidden while the open one zooms, so they look like the same one.
    fileprivate(set) var isPreviewHidden = false
    /// Where the small grid is, in global coordinates. Not observed, because it's only needed when zooming.
    @ObservationIgnored fileprivate(set) var previewFrame = CGRect.zero
    /// The selected variant is hidden while another one slides into its place.
    fileprivate(set) var isSelectionHidden = false
    /// How many prices that one has. Makes the right amount of space for it before it arrives.
    fileprivate(set) var slidingLineCount: Int?
    /// Where the selected variant's case is, in global coordinates. Not observed either.
    @ObservationIgnored fileprivate(set) var selectionFrame = CGRect.zero
    /// The images of the variants in the small grid and of any that have been selected, by card ID. Keeps those from
    /// starting out blank when they appear somewhere else. Not observed, because every view also loads its own.
    @ObservationIgnored fileprivate(set) var images: [UUID: Image] = [:]

    fileprivate func showPreview() {
        guard !isPreviewReady else { return }
        withAnimation(.easeOut(duration: 0.25)) {
            isPreviewReady = true
        }
    }
}

extension View {
    /// Lets `presenter` open the grid of a `CardVariantsView` that has the same variants and width.
    func cardVariantGrid(
        _ presenter: CardVariantGridPresenter,
        variants: [LargeCardItem],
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

/// Every variant in a grid that scrolls over the dimmed screen. Tapping one selects it, which slides it into the
/// place of the selected one, and tapping anywhere else keeps the selection. Both close the grid.
///
/// It zooms out of the small grid when it appears, and back into it on close.
private struct OpenCardVariantGrid: View {
    /// The same for any number of variants, so that they always start in the same place.
    private static let topPadding: CGFloat = 16

    let presenter: CardVariantGridPresenter
    let variants: [LargeCardItem]
    @Binding var selection: UUID
    let width: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(FlippedCards.self) private var flippedCards: FlippedCards?
    private var labelHeight = GradedCardLabelHeight()
    @State private var isZoomed = false
    /// The variants that aren't in the small grid stay hidden while it zooms.
    @State private var showsEveryVariant = false
    @State private var isScrolled = false
    /// Whether the grid fades while it zooms back, because it no longer looks like the small one.
    @State private var isFading = false
    @State private var isClosing = false
    /// The variant on its way to the place of the selected one.
    @State private var slidingVariant: TappedVariant?
    /// Where its case is, in global coordinates.
    @State private var slidingFrame = CGRect.zero
    /// The variant that left a gap in the grid.
    @State private var hiddenID: UUID?

    /// The sizes once `slidingVariant` is selected, if there is one.
    private var metrics: CardVariantMetrics {
        let selectedVariant = slidingVariant?.item ?? variants.first { $0.id == selection }
        return CardVariantMetrics(
            width: width,
            variants: variants,
            selectionLineCount: selectedVariant?.details.prices.count ?? 1,
            labelHeight: labelHeight
        )
    }

    var body: some View {
        let metrics = metrics
        GeometryReader { geometry in
            let frame = geometry.frame(in: .global)
            let origin = CGPoint(x: (frame.width - width) / 2, y: Self.topPadding)
            let scale = isZoomed || reduceMotion ? 1 : metrics.previewScale

            ScrollView {
                CardVariantGrid(
                    variants: variants,
                    metrics: metrics,
                    images: presenter,
                    selectedID: selection,
                    hiddenID: hiddenID,
                    hidesRest: !showsEveryVariant,
                    onSelect: select
                )
                .frame(maxWidth: .infinity)
                .padding(.top, Self.topPadding)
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
                    // Its left edge can still move while a variant slides into the place next to it.
                    width: presenter.previewFrame.maxX - metrics.previewSize.width - frame.minX - origin.x * scale,
                    height: presenter.previewFrame.minY - frame.minY - origin.y * scale
                )
            )
            .opacity(isZoomed || !(isFading || reduceMotion) ? 1 : 0)

            if let slidingVariant {
                slidingCase(slidingVariant)
                    .modifier(SlidingFrame(frame: slidingFrame.offsetBy(dx: -frame.minX, dy: -frame.minY)))
            }
        }
        .background {
            LargeCardBackdrop()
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

    /// A copy of the variant that grows to the size of the selected one on its way there.
    private func slidingCase(_ variant: TappedVariant) -> some View {
        GradedCard(details: variant.item.details) {
            let isFlipped = flippedCards?.contains(variant.item.back) ?? false
            if let image = isFlipped ? flippedCards?.image(of: variant.item.back) : variant.image {
                // An image that loads on the way wouldn't grow along with the case.
                image.resizable()
                    .aspectRatio(CardShape.aspectRatio, contentMode: .fit)
                    .clipShape(CardShape())
            } else {
                CardImageView(
                    name: variant.item.name,
                    url: isFlipped ? variant.item.back?.url : variant.item.url,
                    isInSlot: true
                )
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transition(.identity)
        // It has to be in the grid's place first, or there's nothing to animate from.
        .onAppear {
            slide(variant)
        }
    }

    private func select(_ variant: TappedVariant) {
        guard !isClosing, slidingVariant == nil else { return }
        if reduceMotion {
            withAnimation(.smooth(duration: 0.35)) {
                selection = variant.item.id
            }
            close()
        } else if variant.item.id == selection {
            close()
        } else {
            slidingFrame = variant.frame
            slidingVariant = variant
            hiddenID = variant.item.id
        }
    }

    private func slide(_ variant: TappedVariant) {
        withAnimation(.easeOut(duration: 0.2)) {
            presenter.isSelectionHidden = true
        }
        let lineCount = variant.item.details.prices.count
        // The place isn't always as large as it was for the last one.
        let destination = CGRect(origin: presenter.selectionFrame.origin, size: metrics.selectionSize)
        withAnimation(.spring(duration: 0.45, bounce: 0.15)) {
            slidingFrame = destination
            slidingVariant?.item.details.labelLineCount = lineCount
            presenter.slidingLineCount = lineCount
        } completion: {
            selection = variant.item.id
            presenter.slidingLineCount = nil
            presenter.isSelectionHidden = false
            presenter.isPreviewHidden = false
            presenter.isOpen = false
        }
        close()
    }

    /// If a variant is sliding, the grid stays open until that's done.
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
            hiddenID = nil
            if isFading {
                presenter.isPreviewHidden = false
            }
        } completion: {
            guard slidingVariant == nil else { return }
            presenter.isPreviewHidden = false
            presenter.isOpen = false
        }
    }
}

/// Puts a case in a frame that can animate. Lays it out again at every step, because the label's text would move
/// to its final place right away otherwise.
private struct SlidingFrame: ViewModifier, Animatable {
    var frame: CGRect

    nonisolated var animatableData: CGRect.AnimatableData {
        get { frame.animatableData }
        set { frame.animatableData = newValue }
    }

    func body(content: Content) -> some View {
        content
            .frame(width: frame.width)
            .position(x: frame.midX, y: frame.midY)
    }
}

/// A variant that was tapped in the grid.
private struct TappedVariant {
    var item: LargeCardItem
    /// Its image, if it has loaded.
    let image: Image?
    /// Where its case is, in global coordinates.
    let frame: CGRect
}

/// Variants in rows at their full size. The ones in the same row are equally tall.
private struct CardVariantGrid: View {
    let variants: [LargeCardItem]
    let metrics: CardVariantMetrics
    let images: CardVariantGridPresenter
    var selectedID: UUID?
    /// The variant to leave a gap for.
    var hiddenID: UUID?
    /// Whether the variants that don't fit in the small grid are invisible.
    var hidesRest = false
    var onSelect: (TappedVariant) -> Void = { _ in }

    var body: some View {
        let lineCounts = CardVariantMetrics.lineCounts(of: variants)
        LazyVGrid(
            columns: Array(
                repeating: GridItem(.fixed(metrics.caseWidth), spacing: CardVariantMetrics.spacing),
                count: CardVariantMetrics.columnCount
            ),
            spacing: CardVariantMetrics.spacing
        ) {
            ForEach(Array(variants.enumerated()), id: \.element.id) { index, variant in
                CardVariantButton(
                    variant: variant,
                    labelLineCount: lineCounts[index / CardVariantMetrics.columnCount],
                    images: images,
                    keepsImage: index < CardVariantMetrics.previewCount,
                    onSelect: onSelect
                )
                .accessibilityAddTraits(variant.id == selectedID ? .isSelected : [])
                .opacity(
                    variant.id == hiddenID || (hidesRest && index >= CardVariantMetrics.previewCount) ? 0 : 1
                )
            }
        }
        .frame(width: metrics.width)
    }
}

/// A variant in a grid.
private struct CardVariantButton: View {
    let variant: LargeCardItem
    let labelLineCount: Int
    let images: CardVariantGridPresenter
    /// Whether to share the image as soon as it loads, instead of when the variant is selected. Basic lands have too
    /// many variants to keep every image.
    let keepsImage: Bool
    let onSelect: (TappedVariant) -> Void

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
            if let image {
                images.images[variant.id] = image
            }
            let image = image ?? images.images[variant.id]
            onSelect(TappedVariant(item: variant, image: image, frame: storage.frame))
        } label: {
            CardVariantCase(variant: variant, placeholder: images.images[variant.id]) { newImage in
                image = newImage
                if keepsImage {
                    images.images[variant.id] = newImage
                    images.loadedPreviewIDs.insert(variant.id)
                }
            }
        }
        .buttonStyle(.plain)
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { frame in
            storage.frame = frame
        }
    }
}

private struct CardVariantCase: View {
    let variant: LargeCardItem
    /// Shown until the variant's image loads.
    let placeholder: Image?
    let onLoad: (Image) -> Void

    var body: some View {
        GradedCard(details: variant.details) {
            CardSidesView(
                name: variant.name,
                url: variant.url,
                back: variant.back,
                placeholder: placeholder,
                shimmers: true,
                isInSlot: true,
                onLoad: onLoad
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
    /// The height of the selected variant's label.
    private let selectionLabelHeight: CGFloat
    /// The height of the labels in each row of the small grid.
    private let previewLabelHeights: [CGFloat]

    init(
        width: CGFloat,
        variants: [LargeCardItem],
        selectionLineCount: Int,
        labelHeight: GradedCardLabelHeight
    ) {
        self.width = width
        selectionLabelHeight = labelHeight(lineCount: selectionLineCount)
        let lineCounts = Self.lineCounts(of: variants.prefix(Self.previewCount))
        previewLabelHeights = (0..<Self.previewCount / Self.columnCount).map { row in
            // The rest are often like the last one, so not much moves once they load.
            labelHeight(lineCount: row < lineCounts.count ? lineCounts[row] : lineCounts.last ?? 1)
        }
    }

    /// How many prices the labels in each row need room for.
    static func lineCounts(of variants: some Collection<LargeCardItem>) -> [Int] {
        let lineCounts = variants.map(\.details.prices.count)
        return stride(from: 0, to: lineCounts.count, by: columnCount).map { start in
            lineCounts[start..<min(start + columnCount, lineCounts.count)].max() ?? 1
        }
    }

    /// The width of a case in the open grid.
    var caseWidth: CGFloat {
        (width - Self.spacing * CGFloat(Self.columnCount - 1)) / CGFloat(Self.columnCount)
    }

    /// The height of the small grid's rows in the open one.
    private var openPreviewHeight: CGFloat {
        let caseHeights = previewLabelHeights.map { caseHeight(forWidth: caseWidth, labelHeight: $0) }
        return caseHeights.reduce(0, +) + CGFloat(caseHeights.count - 1) * Self.spacing
    }

    /// Makes the selected variant exactly as tall as the small grid, which takes up the rest of the width.
    var selectionWidth: CGFloat {
        // A case's height grows with its width at a steady rate, and the small grid's width with its height.
        let emptyCaseHeight = caseHeight(forWidth: 0, labelHeight: selectionLabelHeight)
        let gridProportion = width / openPreviewHeight
        return (width - Self.halfSpacing - gridProportion * emptyCaseHeight)
            / (1 + gridProportion / CardShape.aspectRatio)
    }

    var selectionSize: CGSize {
        CGSize(
            width: selectionWidth,
            height: caseHeight(forWidth: selectionWidth, labelHeight: selectionLabelHeight)
        )
    }

    var previewSize: CGSize {
        CGSize(width: width * previewScale, height: selectionSize.height)
    }

    /// How large the small grid is compared to the open one.
    var previewScale: CGFloat {
        selectionSize.height / openPreviewHeight
    }

    /// Not `GradedCardMetrics.caseHeight`, because `selectionWidth` needs this to be linear, even if there's no room for a card.
    private func caseHeight(forWidth width: CGFloat, labelHeight: CGFloat) -> CGFloat {
        let padding = GradedCardMetrics.padding
        return (width - 2 * padding) / CardShape.aspectRatio + labelHeight + 3 * padding
    }
}
