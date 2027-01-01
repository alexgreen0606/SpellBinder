import SwiftUI

/// The selected variant of a card on one half, and a small grid of the first other ones on the other. If there are more than
/// fit, the grid's last place says how many.
///
/// Tapping the selected card shows it large, so it needs `largeCard`. Tapping another one selects it, and the two trade places.
/// Tapping the last place opens a form with every variant, so it needs `cardVariantForm`.
///
/// The two halves are equally tall. How much of the width each one gets depends on the labels, so it can change a little along
/// with the selection.
struct CardVariantsView: View {
    /// Everything that `selection` can be, in order. Has to include at least the ones that fit in the small grid.
    let variants: [LargeCardItem]
    /// How many variants there are, including any that haven't loaded.
    let totalCount: Int
    /// Whether the first variants are still on the way. The small grid has placeholders until then. Use
    /// `CardVariantPresenter.loadImages` before this changes, or the cards start out blank.
    let isLoading: Bool
    let selection: LargeCardItem
    let width: CGFloat
    /// The selected variant's image, if it has loaded somewhere else.
    let placeholder: Image?
    let isSelectionHidden: Bool
    let namespace: Namespace.ID
    /// Called when the user taps another variant. Use `CardVariantPresenter.swap` to select it.
    let onSelect: (LargeCardItem) -> Void
    /// Called with the frame of the selected variant's case in global coordinates whenever it moves.
    let onSelectionMove: (CGRect) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(CardPresenter.self) private var cardPresenter
    @Environment(CardVariantPresenter.self) private var variantPresenter
    @Environment(FlippedCards.self) private var flippedCards: FlippedCards?
    private var labelHeight = GradedCardLabelHeight()

    init(
        variants: [LargeCardItem],
        totalCount: Int,
        isLoading: Bool,
        selection: LargeCardItem,
        width: CGFloat,
        placeholder: Image?,
        isSelectionHidden: Bool,
        namespace: Namespace.ID,
        onSelect: @escaping (LargeCardItem) -> Void,
        onSelectionMove: @escaping (CGRect) -> Void
    ) {
        self.variants = variants
        self.totalCount = totalCount
        self.isLoading = isLoading
        self.selection = selection
        self.width = width
        self.placeholder = placeholder
        self.isSelectionHidden = isSelectionHidden
        self.namespace = namespace
        self.onSelect = onSelect
        self.onSelectionMove = onSelectionMove
    }

    private typealias Place = CardVariantMetrics.Place

    private struct PlacedVariant: Identifiable {
        struct ID: Hashable {
            let variantID: UUID
            /// Only if the user prefers less motion. The card then fades between its places, instead of sliding.
            let place: Place?
        }

        let id: ID
        let variant: LargeCardItem
        let place: Place
    }

    private struct Contents {
        /// Every card that's on screen, starting with the selected one.
        let placedVariants: [PlacedVariant]
        let shownInGrid: [LargeCardItem]
        /// How many others don't fit in the grid.
        let hiddenCount: Int
    }

    private var contents: Contents {
        let shownInGrid = isLoading ? [] : variantPresenter.gridVariants(from: variants, selectedID: selection.id)
        let hasMore = !isLoading && variants.count - 1 > shownInGrid.count
        let placedVariants = [(selection, Place.selection)] + shownInGrid.enumerated().map { ($1, .grid($0)) }
        return Contents(
            placedVariants: placedVariants.map { variant, place in
                PlacedVariant(
                    id: PlacedVariant.ID(variantID: variant.id, place: reduceMotion ? place : nil),
                    variant: variant,
                    place: place
                )
            },
            shownInGrid: shownInGrid,
            hiddenCount: hasMore ? totalCount - 1 - shownInGrid.count : 0
        )
    }

    var body: some View {
        let contents = contents
        let metrics = CardVariantMetrics(
            width: width,
            gridVariants: contents.shownInGrid,
            selectionLineCount: selection.details.prices.count,
            labelHeight: labelHeight
        )
        ZStack(alignment: .topLeading) {
            // Not the card itself, because that can be on its way here.
            Color.clear
                .frame(width: metrics.selectionSize.width, height: metrics.selectionSize.height)
                .onGeometryChange(for: CGRect.self) { proxy in
                    proxy.frame(in: .global)
                } action: { frame in
                    variantPresenter.selectionDidMove(to: frame)
                    onSelectionMove(frame)
                }
                .accessibilityHidden(true)
            ForEach(contents.placedVariants) { placedVariant in
                card(placedVariant, metrics: metrics)
            }
            if contents.hiddenCount > 0 {
                countButton(contents.hiddenCount, frame: metrics.frame(at: CardVariantMetrics.placeCount - 1)) {
                    variantPresenter.openGrid(
                        of: variants,
                        selection: selection,
                        marksSelection: true,
                        placeholder: placeholder,
                        width: width,
                        labelHeight: labelHeight,
                        flippedCards: flippedCards,
                        reduceMotion: reduceMotion
                    ) {
                        variantPresenter.isFormOpen = true
                    }
                }
                    .zIndex(4)
            }
            if isLoading {
                gridPlaceholder(metrics)
                    .transition(.opacity)
                    .zIndex(-1)
            }
        }
        .frame(width: width, height: metrics.gridSize.height, alignment: .topLeading)
    }

    // MARK: - Cards

    /// The same view in every place, so that it slides from one to another.
    private func card(_ placedVariant: PlacedVariant, metrics: CardVariantMetrics) -> some View {
        let place = placedVariant.place
        let isSelection = place == .selection
        let isSwapping = variantPresenter.swappedIDs.contains(placedVariant.variant.id)
        let variant = metrics.labeled(placedVariant.variant, in: place)
        let image = variantPresenter.images[variant.id] ?? (isSelection ? placeholder : nil)
        let isHidden = variantPresenter.isAway(variant.id) || (isSelection && isSelectionHidden)

        return Button { [variant] in
            if isSelection {
                cardPresenter.open(variant.id, image: variantPresenter.images[variant.id] ?? placeholder)
            } else {
                onSelect(variant)
            }
        } label: {
            CardVariantCase(
                variant: variant,
                placeholder: image
            ) { image in
                variantPresenter.didLoad(image, of: placedVariant.variant.id)
            }
        }
        .buttonStyle(.plain)
        .cardSource(variant.id)
        .opacity(isHidden ? 0 : 1)
        .allowsHitTesting(!isHidden)
        .accessibilityHidden(isHidden)
        .accessibilityAddTraits(isSelection ? .isSelected : [])
        .modifier(CardPlacement(metrics.placement(for: place)))
        // The two that swap go over the rest, with the new selection on top.
        .zIndex(isSelection ? 3 : isSwapping ? 2 : 1)
        .transition(
            BehindCount(
                isSliding: !reduceMotion && (isSelection || isSwapping),
                selectionWidth: metrics.selectionSize.width,
                frame: metrics.frame(at: CardVariantMetrics.placeCount - 1)
            )
        )
    }

    // MARK: - Grid

    /// Says how many variants there are besides the ones in the grid, and opens all of them.
    private func countButton(_ count: Int, frame: CGRect, onOpen: @escaping () -> Void) -> some View {
        let label = GradedCardCase(isSelected: false)
            .overlay {
                Text(verbatim: "+\(count.formatted())")
                    .font(.system(.footnote, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Color.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .contentTransition(.numericText(value: Double(count)))
                    .padding(.horizontal, 4)
            }
            .frame(width: frame.width, height: frame.height)
        return Button(action: onOpen) {
            label
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .matchedTransitionSource(id: CardVariantPresenter.formSourceID, in: namespace)
        // The one that the form zooms out of stays hidden until that's gone, but it can already be seen while it slides down.
        .background {
            label
                .accessibilityHidden(true)
        }
        .accessibilityLabel("All Variants")
        .accessibilityValue("\(count) more")
        .offset(x: frame.minX, y: frame.minY)
    }

    /// An empty case in every place until the variants are there. They shimmer as one, with a single light
    /// that passes over all of them.
    private func gridPlaceholder(_ metrics: CardVariantMetrics) -> some View {
        Shimmer()
            .mask {
                Path { path in
                    for index in 0..<CardVariantMetrics.placeCount {
                        let frame = metrics.frame(at: index)
                        path.addPath(GradedCardShape().path(in: frame))
                    }
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Loading Variants")
    }
}

/// What a `CardVariantsView` shares with its form and the screen that they're in.
@Observable
final class CardVariantPresenter {
    fileprivate static let formSourceID = "variants"

    fileprivate var isFormOpen = false {
        didSet {
            // It was closed while the cards were still on their way.
            if !isFormOpen {
                Task { await spread.finish() }
            }
        }
    }
    /// Takes the cards that are here to a grid of all variants in a sheet while that opens.
    let spread = CardVariantSpread()
    @ObservationIgnored fileprivate weak var windowScene: UIWindowScene?
    /// Takes a variant from the form to the place of the selected one.
    private let flight = CardFlight()
    /// The variant that was last in that flight. Its place stays empty until it's there.
    private var arrivingID: UUID?
    /// The same variant, while the form leaves a gap for it.
    fileprivate private(set) var hiddenFormID: UUID?
    /// The variant that was tapped in the form if it can't fly. Gets selected once the form is gone, so that it can be seen.
    @ObservationIgnored private var chosenID: UUID?
    /// Where the selected variant's case is, in global coordinates. Not observed, because it's only needed for the flight.
    @ObservationIgnored private var selectionFrame = CGRect.zero
    /// The variants in the small grid's places, once the user has selected another one. Until then, it's the first ones.
    private var gridIDs: [UUID] = []
    /// The last two variants that took each other's place.
    fileprivate private(set) var swappedIDs: Set<UUID> = []
    /// The images of the variants that have been in the small grid or selected, by card ID. Keeps those from starting out blank
    /// when they appear somewhere else. Not observed, because every view also loads its own.
    @ObservationIgnored private(set) var images: [UUID: Image] = [:]

    /// The variants that the small grid shows, which never include the selected one. Leaves its last place empty if there are more
    /// than fit.
    fileprivate func gridVariants(from variants: [LargeCardItem], selectedID: UUID) -> [LargeCardItem] {
        let others = variants.filter { $0.id != selectedID }
        let placeCount = CardVariantMetrics.placeCount
        let count = others.count > placeCount ? placeCount - 1 : others.count
        guard !gridIDs.isEmpty else { return Array(others.prefix(count)) }
        let kept = gridIDs.compactMap { id in others.first { $0.id == id } }
        // Usually there's nothing to add, but the user can get another variant in the meantime.
        return Array((kept + others.filter { !gridIDs.contains($0.id) }).prefix(count))
    }

    /// Selects another one of the `variants`. It trades places with the selected one, and nothing else moves. If it isn't in the
    /// small grid, it comes from behind the last place, and the selected one goes there.
    func swap(_ selection: Binding<UUID>, with variantID: UUID, in variants: [LargeCardItem], reduceMotion: Bool) {
        let selectedID = selection.wrappedValue
        guard variantID != selectedID else { return }
        let newGridIDs = gridVariants(from: variants, selectedID: selectedID).map { $0.id == variantID ? selectedID : $0.id }
        swappedIDs = [selectedID, variantID]
        withAnimation(reduceMotion ? .smooth(duration: 0.35) : .spring(duration: 0.45, bounce: 0.15)) {
            gridIDs = newGridIDs
            selection.wrappedValue = variantID
        }
    }

    /// Loads the images of every variant that the small grid is going to show, so that they can all appear at once.
    ///
    /// Leaves out any that don't load, or take too long. Those shimmer in the grid until they're there.
    func loadImages(from variants: [LargeCardItem], selectedID: UUID) async {
        let urls = gridVariants(from: variants, selectedID: selectedID).compactMap { variant in
            images[variant.id] == nil ? variant.url.map { (id: variant.id, url: $0) } : nil
        }
        await withTaskGroup(of: (id: UUID, image: UIImage?)?.self) { group in
            for (id, url) in urls {
                group.addTask { (id, await Self.image(at: url)) }
            }
            group.addTask {
                try? await Task.sleep(for: Self.imageTimeout)
                return nil
            }
            var remainingCount = urls.count
            while remainingCount > 0, let result = await group.next(), let (id, image) = result {
                remainingCount -= 1
                if let image {
                    images[id] = Image(uiImage: image)
                }
            }
            group.cancelAll()
        }
    }

    private nonisolated static let imageTimeout = Duration.seconds(10)

    @concurrent
    private nonisolated static func image(at url: URL) async -> UIImage? {
        guard let (data, _) = try? await ScryfallClient.session.data(from: url) else { return nil }
        // Otherwise it would only be decoded once it's on screen, which could make the animation stutter.
        return await UIImage(data: data)?.byPreparingForDisplay()
    }

    fileprivate func didLoad(_ image: Image, of variantID: UUID) {
        images[variantID] = image
    }

    /// Whether the variant is on its way to a sheet or from the form, so that its place has to be empty.
    fileprivate func isAway(_ variantID: UUID) -> Bool {
        spread.isHiddenAtStart(variantID) || (variantID == arrivingID && flight.isFlying)
    }

    /// Calls `open`, which has to open a sheet with a grid of all `variants`. The cards that are here move to their places in it.
    ///
    /// The ones that are further down in the sheet just stay, and so do all of them if the user prefers less motion.
    /// `placeholder`, `width`, and `labelHeight` are the ones of the `CardVariantsView`.
    func openGrid(
        of variants: [LargeCardItem],
        selection: LargeCardItem,
        marksSelection: Bool,
        placeholder: Image?,
        width: CGFloat,
        labelHeight: GradedCardLabelHeight,
        flippedCards: FlippedCards?,
        reduceMotion: Bool,
        open: @escaping () -> Void
    ) {
        guard !reduceMotion, !selectionFrame.isEmpty, let windowScene else {
            open()
            return
        }
        let gridVariants = gridVariants(from: variants, selectedID: selection.id)
        let metrics = CardVariantMetrics(
            width: width,
            gridVariants: gridVariants,
            selectionLineCount: selection.details.prices.count,
            labelHeight: labelHeight
        )
        // A few rows are enough. There's no room for more on screen.
        let visibleIDs = Set(variants.prefix(CardVariantMetrics.placeCount).map(\.id))
        let placedVariants = [(selection, CardVariantMetrics.Place.selection)]
            + gridVariants.enumerated().map { ($1, .grid($0)) }
        let cards = placedVariants.filter { visibleIDs.contains($0.0.id) }.map { variant, place in
            var placement = metrics.placement(for: place)
            placement.origin.x += selectionFrame.minX
            placement.origin.y += selectionFrame.minY
            return CardVariantSpread.Card(
                item: metrics.labeled(variant, in: place),
                image: images[variant.id] ?? (place == .selection ? placeholder : nil),
                isSelected: place == .selection,
                placement: placement
            )
        }
        guard !cards.isEmpty else {
            open()
            return
        }
        spread.start(
            cards,
            marksSelection: marksSelection,
            in: windowScene,
            flippedCards: flippedCards,
            open: open
        )
    }

    fileprivate func selectionDidMove(to frame: CGRect) {
        selectionFrame = frame
        // How large it is depends on the variant, so it can still change while that's on its way.
        flight.land(at: frame)
    }

    /// Closes the form, while the variant that was tapped there slides to the place of the selected one.
    fileprivate func choose(_ card: ExpandedCard, reduceMotion: Bool, onSelect: @escaping (UUID) -> Void) {
        let variantID = card.item.id
        // It was tapped twice.
        guard isFormOpen, !flight.isFlying else { return }
        spread.end()
        if let image = card.image {
            images[variantID] = image
        }
        guard !reduceMotion, card.scene != nil, !card.frame.isEmpty, !selectionFrame.isEmpty else {
            chosenID = variantID
            isFormOpen = false
            return
        }

        arrivingID = variantID
        flight.start(card, from: .grid(label: card.item.details))
        Task {
            try? await Task.sleep(for: .seconds(CardFlight.gridHandoverDuration))
            hiddenFormID = variantID
            isFormOpen = false
            flight.land(at: selectionFrame)
            onSelect(variantID)
        }
    }

    fileprivate func isHiddenInForm(_ variantID: UUID) -> Bool {
        variantID == hiddenFormID || spread.isHiddenInSheet(variantID)
    }

    fileprivate func formCardDidMove(_ variant: LargeCardItem, to frame: CGRect) {
        spread.move(variant.id, to: frame, labelLineCount: variant.details.labelLineCount)
    }

    fileprivate func didCloseForm(onSelect: (UUID) -> Void) {
        hiddenFormID = nil
        spread.end()
        if let chosenID {
            onSelect(chosenID)
        }
        chosenID = nil
    }
}

extension View {
    /// Lets `presenter` open the form of a `CardVariantsView` that has the same namespace. Calls `onSelect` with the variant
    /// that the user taps there, which slides to its place while the form closes, and `onLoadMore` when it needs the variants that haven't loaded.
    func cardVariantForm(
        _ presenter: CardVariantPresenter,
        cardName: String,
        variants: [LargeCardItem],
        hasMore: Bool,
        didFailToLoadMore: Bool,
        selectedID: UUID,
        namespace: Namespace.ID,
        reduceMotion: Bool,
        onLoadMore: @escaping () -> Void,
        onSelect: @escaping (UUID) -> Void
    ) -> some View {
        environment(presenter)
            .onWindowSceneChange { presenter.windowScene = $0 }
            .sheet(isPresented: Binding { presenter.isFormOpen } set: { presenter.isFormOpen = $0 }) {
                presenter.didCloseForm(onSelect: onSelect)
            } content: {
                CardVariantForm(
                    cardName: cardName,
                    variants: variants,
                    hasMore: hasMore,
                    didFailToLoadMore: didFailToLoadMore,
                    selectedID: selectedID,
                    images: presenter.images,
                    onLoadMore: onLoadMore,
                    isHidden: presenter.isHiddenInForm,
                    onMove: presenter.formCardDidMove
                ) { card in
                    presenter.choose(card, reduceMotion: reduceMotion, onSelect: onSelect)
                }
                .navigationTransition(.zoom(sourceID: CardVariantPresenter.formSourceID, in: namespace))
            }
    }
}

/// Puts a card in a place that can animate. Lays it out again at every step, because the label's text would move to its final
/// place right away otherwise.
struct CardPlacement: ViewModifier, Animatable {
    struct Placement {
        var origin: CGPoint
        /// Before it's scaled.
        var width: CGFloat
        var scale: CGFloat
    }

    var placement: Placement

    init(_ placement: Placement) {
        self.placement = placement
    }

    nonisolated var animatableData: AnimatablePair<CGPoint.AnimatableData, AnimatablePair<CGFloat, CGFloat>> {
        get {
            AnimatablePair(placement.origin.animatableData, AnimatablePair(placement.width, placement.scale))
        }
        set {
            placement.origin.animatableData = newValue.first
            placement.width = newValue.second.first
            placement.scale = newValue.second.second
        }
    }

    func body(content: Content) -> some View {
        content
            .frame(width: max(0, placement.width))
            .fixedSize(horizontal: false, vertical: true)
            .scaleEffect(placement.scale, anchor: .topLeading)
            .offset(x: placement.origin.x, y: placement.origin.y)
    }
}

/// Slides the selected card out from behind the grid's last place, or back there.
private struct BehindCount: Transition {
    /// Whether it slides, or only fades. Not two transitions, because a view keeps the one that it appeared with.
    let isSliding: Bool
    let selectionWidth: CGFloat
    /// Where the last place is.
    let frame: CGRect

    func body(content: Content, phase: TransitionPhase) -> some View {
        // A little smaller than the last place, so that it can't stick out.
        let isBehind = isSliding && !phase.isIdentity
        content
            .scaleEffect(isBehind ? 0.9 * frame.width / max(selectionWidth, 1) : 1, anchor: .topLeading)
            .offset(
                x: isBehind ? frame.minX + 0.05 * frame.width : 0,
                y: isBehind ? frame.minY + 0.05 * frame.height : 0
            )
            .opacity(isSliding || phase.isIdentity ? 1 : 0)
    }
}

/// A variant in its case, in the small grid, next to it, or in the form.
struct CardVariantCase: View {
    let variant: LargeCardItem
    /// Whether there's a checkmark on it.
    var isSelected = false
    /// Shown until the variant's image loads.
    let placeholder: Image?
    let onLoad: (Image) -> Void

    var body: some View {
        GradedCard(details: variant.details, isSelected: isSelected ? true : nil) {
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

/// The sizes of a `CardVariantsView`.
private struct CardVariantMetrics {
    /// Where a card is.
    enum Place: Hashable {
        case selection
        case grid(Int)
    }

    static let columnCount = 3
    /// As many rows as there are columns, because then the small grid has almost the same proportions as a single case.
    static let placeCount = columnCount * columnCount
    private static let spacing = CardGrid.spacing
    /// The space between the selected variant and the small grid.
    private static let halfSpacing: CGFloat = 12

    /// The width of the selected variant and the small grid together.
    let width: CGFloat
    /// The height of the selected variant's label.
    private let selectionLabelHeight: CGFloat
    /// How many prices the labels in each row of the small grid have room for.
    private let lineCounts: [Int]
    /// The heights of the rows before they're scaled.
    private let rowHeights: [CGFloat]
    /// The width of a case in the small grid before it's scaled. The same as in a grid that's as wide as everything here.
    let caseWidth: CGFloat

    init(
        width: CGFloat,
        gridVariants: [LargeCardItem],
        selectionLineCount: Int,
        labelHeight: GradedCardLabelHeight
    ) {
        self.width = width
        selectionLabelHeight = labelHeight(lineCount: selectionLineCount)
        let knownLineCounts = gridVariants.labelLineCounts(columnCount: Self.columnCount)
        // The rest are often like the last one, so not much moves once they load.
        lineCounts = (0..<Self.placeCount / Self.columnCount).map { row in
            row < knownLineCounts.count ? knownLineCounts[row] : knownLineCounts.last ?? selectionLineCount
        }
        let caseWidth = (width - Self.spacing * CGFloat(Self.columnCount - 1)) / CGFloat(Self.columnCount)
        self.caseWidth = caseWidth
        rowHeights = lineCounts.map { Self.caseHeight(forWidth: caseWidth, labelHeight: labelHeight(lineCount: $0)) }
    }

    func lineCount(at index: Int) -> Int { lineCounts[index / Self.columnCount] }

    /// The height of the small grid before it's scaled.
    private var fullGridHeight: CGFloat {
        rowHeights.reduce(0, +) + CGFloat(rowHeights.count - 1) * Self.spacing
    }

    /// Makes the selected variant exactly as tall as the small grid, which takes up the rest of the width.
    var selectionSize: CGSize {
        // A case's height grows with its width at a steady rate, and the small grid's width with its height.
        let emptyCaseHeight = Self.caseHeight(forWidth: 0, labelHeight: selectionLabelHeight)
        let gridProportion = width / fullGridHeight
        let selectionWidth = (width - Self.halfSpacing - gridProportion * emptyCaseHeight)
            / (1 + gridProportion / CardShape.aspectRatio)
        return CGSize(
            width: selectionWidth,
            height: Self.caseHeight(forWidth: selectionWidth, labelHeight: selectionLabelHeight)
        )
    }

    var gridSize: CGSize {
        CGSize(width: width * gridScale, height: selectionSize.height)
    }

    var gridMinX: CGFloat { width - gridSize.width }

    /// How large the small grid is compared to one that's as wide as everything here.
    var gridScale: CGFloat { selectionSize.height / fullGridHeight }

    /// Where a place in the small grid is.
    func frame(at index: Int) -> CGRect {
        let scale = gridScale
        let (row, column) = index.quotientAndRemainder(dividingBy: Self.columnCount)
        let y = rowHeights.prefix(row).reduce(0) { $0 + $1 + Self.spacing }
        return CGRect(
            x: gridMinX + CGFloat(column) * (caseWidth + Self.spacing) * scale,
            y: y * scale,
            width: caseWidth * scale,
            height: rowHeights[row] * scale
        )
    }

    /// The variant with room in its label for as many prices as the ones next to it have.
    func labeled(_ variant: LargeCardItem, in place: Place) -> LargeCardItem {
        var variant = variant
        variant.details.labelLineCount = switch place {
        case .selection: variant.details.prices.count
        case .grid(let index): lineCount(at: index)
        }
        return variant
    }

    /// Relative to the selected variant.
    func placement(for place: Place) -> CardPlacement.Placement {
        switch place {
        case .selection:
            CardPlacement.Placement(origin: .zero, width: selectionSize.width, scale: 1)
        case .grid(let index):
            // Like in a full-size grid, just smaller.
            CardPlacement.Placement(origin: frame(at: index).origin, width: caseWidth, scale: gridScale)
        }
    }

    /// Not `GradedCardMetrics.caseHeight`, because `selectionSize` needs this to be linear, even if there's no room for a card.
    private static func caseHeight(forWidth width: CGFloat, labelHeight: CGFloat) -> CGFloat {
        let padding = GradedCardMetrics.padding
        return (width - 2 * padding) / CardShape.aspectRatio + labelHeight + 3 * padding
    }
}

extension [LargeCardItem] {
    /// How many prices the labels in each row of a grid need room for, so that the cards line up.
    func labelLineCounts(columnCount: Int) -> [Int] {
        stride(from: 0, to: count, by: columnCount).map { start in
            self[start..<Swift.min(start + columnCount, count)].map(\.details.prices.count).max() ?? 1
        }
    }
}
