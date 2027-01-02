import SwiftUI
import SwiftUIIntrospect

/// Whether a page's header is expanded, and how much room there is for it above the content of the scroll view.
@Observable
private final class CollapsingHeaderState {
    private(set) var isExpanded = false
    /// How much more space the header takes up than the bar alone. Is 0 until it's expanded for the first time.
    private(set) var height: CGFloat = 0
    /// The room for the header. Only moves the content if that's at the top. Further down, the header goes in front of it.
    private(set) var reservedHeight: CGFloat = 0
    @ObservationIgnored weak var scrollView: UIScrollView?

    /// How far below the toolbar the bar or the expanded header ends.
    var inset: CGFloat { CollapsingHeaderStyle.barInset + (isExpanded ? height : 0) }

    /// How far up the page was scrolled at most since the header expanded.
    @ObservationIgnored private var expandedOffset: CGFloat = 0
    @ObservationIgnored private var updatingRoom: Task<Void, Never>?

    func toggle() {
        withAnimation(.snappy) {
            isExpanded.toggle()
        }
        expandedOffset = .infinity
        updateRoom()
    }

    func didMeasure(_ height: CGFloat) {
        guard height > 0, height != self.height else { return }
        withAnimation(.snappy) {
            self.height = height
        }
        expandedOffset = .infinity
        updateRoom()
    }

    /// `offset` is how far the page is scrolled down.
    func didScroll(to offset: CGFloat) {
        guard isExpanded else { return }
        if offset < expandedOffset || scrollView?.isTracking != true {
            expandedOffset = offset
        } else if offset > expandedOffset + 12 {
            // The user is done with it.
            toggle()
        }
    }

    private func updateRoom() {
        updatingRoom?.cancel()
        updatingRoom = Task { [weak self] in
            // The content can't move on its own while the user is moving it.
            while let scrollView = self?.scrollView, scrollView.isTracking || scrollView.isDecelerating {
                try? await Task.sleep(for: .milliseconds(30))
                guard !Task.isCancelled else { return }
            }
            guard !Task.isCancelled, let self else { return }
            reserve(isExpanded ? height : 0)
        }
    }

    /// Changes the room and slides the content to its new place.
    ///
    /// A list would jump there instead, even in an animation. Animating the room itself would lay out every visible card again for
    /// each frame, which is too slow. So this changes it at once, scrolls to where the content doesn't seem to have moved, and then
    /// animates just the scrolling.
    private func reserve(_ newHeight: CGFloat) {
        let addedHeight = newHeight - reservedHeight
        guard addedHeight != 0 else { return }
        guard let scrollView, let window = scrollView.window else {
            reservedHeight = newHeight
            return
        }
        let oldOffset = scrollView.contentOffset.y
        let oldTop = -scrollView.adjustedContentInset.top
        // A list guesses the heights of rows that it hasn't shown yet, so only what's on screen says how far it really moved.
        let list = scrollView as? UICollectionView
        let item = list?.indexPathsForVisibleItems.min()
        func itemTop() -> CGFloat? {
            item.flatMap { list?.layoutAttributesForItem(at: $0)?.frame.minY }
        }
        let oldItemTop = itemTop()
        reservedHeight = newHeight
        window.layoutIfNeeded()

        /// Where nothing seems to have moved.
        let start: CGFloat
        let end: CGFloat
        if list != nil {
            // The room is a part of the content. Scrolled down, the list already stays where it is.
            let addedTop = if let oldItemTop, let newItemTop = itemTop() { newItemTop - oldItemTop } else { addedHeight }
            start = oldOffset + addedTop
            end = scrollView.contentOffset.y
        } else {
            // The room is around the content.
            let newTop = -scrollView.adjustedContentInset.top
            start = oldOffset
            end = oldOffset <= oldTop + 0.5 ? newTop : max(oldOffset, newTop)
        }
        scrollView.contentOffset.y = start
        guard abs(end - start) > 0.5 else { return }
        UIView.animate(.snappy) {
            scrollView.contentOffset.y = end
        }
    }
}

enum CollapsingHeaderStyle {
    /// The height of everything in the bar.
    static let barHeight: CGFloat = 32
    fileprivate static let barMargin: CGFloat = 4
    /// The space that the bar takes up below the toolbar.
    static let barInset = barMargin + barHeight
}

extension View {
    /// Puts a bar below the toolbar, above the content of this view's scroll view. It has `leading` on the left, and a button on the
    /// right that expands into `header`. That fills the whole width, and pushes `leading` below it. It's collapsed at first, and again
    /// once the user scrolls down.
    ///
    /// The scroll view needs `belowCollapsingHeader`.
    /// - Parameters:
    ///   - activeCount: How many of the things in the header do something. A badge on the button says so while they're hidden.
    ///   - header: Needs a `CollapseHeaderButton` in its first row.
    ///   - button: What the button looks like, without its glass.
    func collapsingHeader(
        activeCount: Int,
        @ViewBuilder leading: () -> some View,
        @ViewBuilder header: () -> some View,
        @ViewBuilder button: () -> some View
    ) -> some View {
        modifier(
            CollapsingHeader(
                activeCount: activeCount,
                leading: leading(),
                header: header(),
                button: button()
            )
        )
    }

    /// Puts a bar in the same place as a `collapsingHeader`, but with something on the left that's always there instead of a button. The
    /// scroll view needs the same modifiers as for that.
    func fixedHeader(@ViewBuilder _ header: () -> some View) -> some View {
        modifier(FixedHeader(header: header()))
    }

    /// Makes room for the `collapsingHeader`, if there is one, above the content of this scroll view or list.
    func belowCollapsingHeader() -> some View {
        modifier(BelowCollapsingHeader())
    }

    /// Calls `action` with how far down the bar or the expanded header ends, at first and whenever that changes.
    func onHeaderInsetChange(perform action: @escaping (CGFloat) -> Void) -> some View {
        modifier(HeaderInsetReader(onChange: action))
    }
}

private struct CollapsingHeader<Leading: View, Header: View, Label: View>: ViewModifier {
    let activeCount: Int
    let leading: Leading
    let header: Header
    let button: Label

    private static var rowSpacing: CGFloat { 8 }

    @State private var state = CollapsingHeaderState()

    func body(content: Content) -> some View {
        content
            .environment(state)
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top
            } action: { [state] _, offset in
                state.didScroll(to: offset)
            }
            .overlay(alignment: .top) {
                VStack(alignment: .leading, spacing: Self.rowSpacing) {
                    if state.isExpanded {
                        header
                            .environment(state)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .onGeometryChange(for: CGFloat.self) { geometry in
                                geometry.size.height
                            } action: { [state] height in
                                state.didMeasure(height + Self.rowSpacing)
                            }
                            // Comes out of the button.
                            .transition(.scale(scale: 0.5, anchor: .topTrailing).combined(with: .opacity))
                    }
                    bar
                }
                .padding(.top, CollapsingHeaderStyle.barMargin)
                .padding(.horizontal)
            }
    }

    /// The header pushes it down and takes the place of the button.
    private var bar: some View {
        HStack {
            leading
            Spacer(minLength: 0)
            if !state.isExpanded {
                expandButton
            }
        }
        // Stays the same when there's nothing in it, so that the content doesn't move.
        .frame(minHeight: CollapsingHeaderStyle.barHeight)
    }

    private var expandButton: some View {
        Button(action: state.toggle) {
            button
                .glassChip(height: CollapsingHeaderStyle.barHeight, isInteractive: true)
                .overlay(alignment: .topTrailing) {
                    if activeCount > 0 {
                        badge
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .animation(.snappy, value: activeCount)
        }
        .buttonStyle(.plain)
        .accessibilityValue(activeCount > 0 ? "\(activeCount) Active" : "")
    }

    private var badge: some View {
        Text(activeCount, format: .number)
            .font(.system(size: 12, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(Color.accentColor, in: .capsule)
            .offset(x: 5, y: -5)
            // The button says it instead.
            .accessibilityHidden(true)
    }
}

private struct FixedHeader<Header: View>: ViewModifier {
    let header: Header

    /// Never expands, so there's only room for the bar.
    @State private var state = CollapsingHeaderState()

    func body(content: Content) -> some View {
        content
            .environment(state)
            .overlay(alignment: .top) {
                header
                    .frame(maxWidth: .infinity, minHeight: CollapsingHeaderStyle.barHeight, alignment: .leading)
                    .padding(.top, CollapsingHeaderStyle.barMargin)
                    .padding(.horizontal)
            }
    }
}

/// Hides the header of a `collapsingHeader` again. Goes at the end of the header's first row, which is where the button that showed it
/// was.
struct CollapseHeaderButton: View {
    /// Its width and height. The same as the height of the search bar next to it.
    private static let size: CGFloat = 48

    @Environment(CollapsingHeaderState.self) private var state: CollapsingHeaderState?

    var body: some View {
        Button {
            state?.toggle()
        } label: {
            Image(systemName: "chevron.up")
                .font(.system(size: 19, weight: .medium))
                .frame(width: Self.size, height: Self.size)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Hide Options")
        .glassBackground(in: .circle)
    }
}

private struct BelowCollapsingHeader: ViewModifier {
    @Environment(CollapsingHeaderState.self) private var state: CollapsingHeaderState?

    func body(content: Content) -> some View {
        if let state {
            content
                .contentMargins(
                    .top,
                    CollapsingHeaderStyle.barInset + state.reservedHeight + CardGrid.topMargin,
                    for: .scrollContent
                )
                .introspect(.list, on: .iOS(.v27)) { [state] list in
                    state.scrollView = list
                }
                .introspect(.scrollView, on: .iOS(.v27)) { [state] scrollView in
                    state.scrollView = scrollView
                }
        } else {
            content
        }
    }
}

private struct HeaderInsetReader: ViewModifier {
    let onChange: (CGFloat) -> Void

    @Environment(CollapsingHeaderState.self) private var state: CollapsingHeaderState?

    func body(content: Content) -> some View {
        let inset = state?.inset ?? 0
        content.onChange(of: inset, initial: true) {
            onChange(inset)
        }
    }
}
