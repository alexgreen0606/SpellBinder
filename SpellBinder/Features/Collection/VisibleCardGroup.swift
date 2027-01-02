import SwiftUI
import SwiftUIIntrospect

/// Finds the group whose cards are at the top of a list, right below the bar. A `VisibleGroupChip` says which one that is.
///
/// Only changes when another group gets there, so that scrolling doesn't update anything.
@Observable
final class VisibleCardGroup {
    /// `nil` while the first header is still below the bar.
    fileprivate(set) var id: CardGroup.ID?
    /// How far below the toolbar the bar ends. The cards of a group are right below it once the group's header is mostly above that.
    @ObservationIgnored fileprivate var inset: CGFloat = 0
    @ObservationIgnored fileprivate weak var list: UICollectionView?

    fileprivate func update(_ id: CardGroup.ID?) {
        if id != self.id {
            self.id = id
        }
    }
}

extension VisibleCardGroup {
    /// The last group whose header is mostly above the bottom of the bar. The first row of each group has to be its header.
    ///
    /// The groups have to be the last sections of the list, except for `sectionsAfter` of them.
    fileprivate func listGroup(among groups: [CardGroup], sectionsAfter: Int) -> CardGroup.ID? {
        guard let list else { return nil }
        let top = list.contentOffset.y + list.safeAreaInsets.top + inset
        // There can be hundreds of them.
        var range = 0..<groups.count
        while !range.isEmpty {
            let middle = (range.lowerBound + range.upperBound) / 2
            guard let frame = headerFrame(of: middle, groupCount: groups.count, sectionsAfter: sectionsAfter) else {
                return nil
            }
            // Halfway behind the bar, so that the chip never seems to be late.
            if frame.midY <= top {
                range = (middle + 1)..<range.upperBound
            } else {
                range = range.lowerBound..<middle
            }
        }
        return range.lowerBound > 0 ? groups[range.lowerBound - 1].id : nil
    }

    /// Jumps to where a group's header is right below the bar of a list.
    func scrollList(to id: CardGroup.ID, among groups: [CardGroup], sectionsAfter: Int = 0) {
        guard let list, let group = groups.firstIndex(where: { $0.id == id }) else { return }
        // The list only guesses how tall rows are that it hasn't shown yet, so the header can move once it gets there. That's also why
        // this isn't animated.
        for _ in 0..<3 {
            guard let frame = headerFrame(of: group, groupCount: groups.count, sectionsAfter: sectionsAfter) else { return }
            let offset = frame.minY - list.safeAreaInsets.top - inset
            guard abs(list.contentOffset.y - offset) > 0.5 else { return }
            list.setContentOffset(CGPoint(x: list.contentOffset.x, y: offset), animated: false)
            list.layoutIfNeeded()
        }
    }

    /// `nil` if the list doesn't have the group yet.
    private func headerFrame(of group: Int, groupCount: Int, sectionsAfter: Int) -> CGRect? {
        guard let list else { return nil }
        let firstSection = list.numberOfSections - sectionsAfter - groupCount
        let section = firstSection + group
        guard firstSection >= 0, section < list.numberOfSections, list.numberOfItems(inSection: section) > 0 else {
            return nil
        }
        return list.layoutAttributesForItem(at: IndexPath(item: 0, section: section))?.frame
    }
}

extension View {
    /// Keeps `visibleGroup` up to date for this list. Needs a `CardGroupSection` for each group.
    /// - Parameter sectionsAfter: How many sections the list has below the groups.
    func tracksVisibleGroup(
        _ visibleGroup: VisibleCardGroup,
        among groups: [CardGroup],
        sectionsAfter: Int = 0
    ) -> some View {
        modifier(
            ListGroupTracking(
                visibleGroup: visibleGroup,
                // Without a name, it isn't a group and has no header.
                groups: groups.first?.name == nil ? [] : groups,
                sectionsAfter: sectionsAfter
            )
        )
    }
}

private struct ListGroupTracking: ViewModifier {
    let visibleGroup: VisibleCardGroup
    let groups: [CardGroup]
    let sectionsAfter: Int

    func body(content: Content) -> some View {
        content
            .introspect(.list, on: .iOS(.v27)) { [visibleGroup] list in
                visibleGroup.list = list
            }
            .onScrollGeometryChange(for: CardGroup.ID?.self) { [visibleGroup, groups, sectionsAfter] _ in
                visibleGroup.listGroup(among: groups, sectionsAfter: sectionsAfter)
            } action: { [visibleGroup] _, id in
                visibleGroup.update(id)
            }
            .onHeaderInsetChange { inset in
                visibleGroup.inset = inset
                visibleGroup.update(visibleGroup.listGroup(among: groups, sectionsAfter: sectionsAfter))
            }
    }
}

// MARK: - Chip

/// What there is to say about a group of cards.
struct CardGroupSummary {
    let name: String
    /// How many copies there are in the group.
    let quantity: Int
    /// How many of them are selected.
    var selectedQuantity = 0
    /// What all the copies are worth in US dollars, if that's known and matters.
    var value: Decimal?

    var accessibilityValue: Text {
        let cards = selectedQuantity > 0
            ? Text("\(selectedQuantity) of \(quantity) selected")
            : Text("Cards: \(quantity)")
        return value.map { Text("\(cards), Value: \($0, format: .currency(code: "USD"))") } ?? cards
    }
}

/// The number of cards in a group, and how many of them are selected.
struct CardGroupCount: View {
    let summary: CardGroupSummary

    var body: some View {
        HStack(spacing: 3) {
            Image(.card)
                .imageScale(.small)
            Group {
                if summary.selectedQuantity > 0 {
                    Text("\(summary.selectedQuantity) of \(summary.quantity)")
                } else {
                    Text(summary.quantity, format: .number)
                }
            }
            .monospacedDigit()
        }
        .lineLimit(1)
    }
}

/// A glass chip about the group whose cards are right below the bar. Tapping it should scroll to the top of that group.
///
/// While there's no such group, it has the `placeholder` instead, or isn't there if that's empty.
struct VisibleGroupChip<Placeholder: View>: View {
    let visibleGroup: VisibleCardGroup
    /// Returns `nil` if the group's cards are hidden, because then something else is there.
    let summary: (CardGroup.ID) -> CardGroupSummary?
    let onTap: (CardGroup.ID) -> Void
    let hasPlaceholder: Bool
    @ViewBuilder let placeholder: Placeholder

    var body: some View {
        let id = visibleGroup.id
        let summary = id.flatMap(summary)
        let shownID = summary == nil ? nil : id
        ZStack {
            if let shownID, let summary {
                chip(isInteractive: true) {
                    label(for: summary)
                        .id(shownID)
                        .transition(.opacity)
                }
                .onTapGesture { onTap(shownID) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(summary.name)
                .accessibilityValue(summary.accessibilityValue)
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Scrolls to the top of this group")
                .accessibilityAction { onTap(shownID) }
                .transition(.opacity)
            } else if hasPlaceholder {
                chip(isInteractive: false) {
                    placeholder
                        // Its numbers would be cut off when they get longer.
                        .fixedSize()
                }
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.12), value: shownID)
    }

    private func chip(isInteractive: Bool, @ViewBuilder content: () -> some View) -> some View {
        ZStack(content: content)
            .glassChip(height: CollapsingHeaderStyle.barHeight, isInteractive: isInteractive)
    }

    private func label(for summary: CardGroupSummary) -> some View {
        HStack(spacing: 10) {
            Text(summary.name)
                .fontWeight(.semibold)
            HStack(spacing: 10) {
                CardGroupCount(summary: summary)
                if let value = summary.value {
                    Text(value, format: .cardValue)
                        .monospacedDigit()
                }
            }
            .layoutPriority(1)
        }
    }
}
