import SwiftUI

/// Chips for changing which cards a page shows and how: the number of filters, and what the cards are grouped and sorted by. They
/// open the filter panel and menus. Without any filters or groups, those only have an icon.
struct CollectionViewChips: View {
    private static let filterID = "filter"

    @Binding var sorting: CardSorting
    @Binding var grouping: CardGrouping
    @Binding var filters: CardFilters
    /// Which cards are filtered.
    var scope = CardFilterScope.everything
    /// What the user can group by.
    var groupings = CardGrouping.allCases
    /// Called when any of them opens something.
    var onOpen: () -> Void = {}

    @State private var isFiltering = false
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 8) {
            filterChip
            menuChip(.group)
            menuChip(.sort)
        }
        .cardFilterSheet(
            isPresented: $isFiltering,
            filters: $filters,
            scope: scope,
            zoomingFrom: Self.filterID,
            in: namespace
        )
    }

    private var filterChip: some View {
        Button {
            onOpen()
            isFiltering = true
        } label: {
            HStack(spacing: GlassChipStyle.spacing) {
                Image(systemName: "line.3.horizontal.decrease")
                    .font(.system(size: GlassChipStyle.iconSize))
                if filters.activeCount > 0 {
                    Text(filters.activeCount, format: .number)
                        .monospacedDigit()
                }
            }
            .glassChip(isInteractive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Filter")
        .accessibilityValue("\(filters.activeCount) Active")
        .matchedTransitionSource(id: Self.filterID, in: namespace)
    }

    private func menuChip(_ kind: CollectionMenuButton.Kind) -> some View {
        CollectionMenuChip(
            kind: kind,
            options: CollectionViewOptions(sorting: sorting, grouping: grouping),
            groupings: groupings,
            onOpen: onOpen
        ) { options in
            if options.sorting != sorting {
                sorting = options.sorting
            }
            if options.grouping != grouping {
                grouping = options.grouping
            }
        }
    }
}

/// Just the chip for what the cards are sorted by.
struct CardSortChip: View {
    @Binding var sorting: CardSorting
    /// Called when it opens its menu.
    let onOpen: () -> Void

    var body: some View {
        CollectionMenuChip(
            kind: .sort,
            options: CollectionViewOptions(sorting: sorting),
            groupings: [],
            onOpen: onOpen
        ) { options in
            sorting = options.sorting
        }
    }
}

/// What `CollectionViewChips` and the search bar above them collapse into.
struct CollapsedViewChips: View {
    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
            Image(systemName: "line.3.horizontal.decrease")
            Image(systemName: "square.grid.3x1.below.line.grid.1x2")
            Image(systemName: "arrow.up.arrow.down")
        }
        .fontWeight(.medium)
        .accessibilityElement()
        .accessibilityLabel("Search, Filter, Group, and Sort")
    }
}

/// A chip that opens a menu. The menu stays open while making changes, which only apply once it closes.
///
/// A SwiftUI menu would scroll back to the top after every change, because it's replaced with a new one.
private struct CollectionMenuChip: UIViewRepresentable {
    let kind: CollectionMenuButton.Kind
    let options: CollectionViewOptions
    let groupings: [CardGrouping]
    let onOpen: () -> Void
    let onChange: (CollectionViewOptions) -> Void

    func makeUIView(context: Context) -> CollectionMenuButton {
        CollectionMenuButton(kind: kind)
    }

    func updateUIView(_ button: CollectionMenuButton, context: Context) {
        button.isEnabled = context.environment.isEnabled
        button.onOpen = onOpen
        button.groupings = groupings
        button.options = options
        button.onChange = onChange
    }

    /// Only as wide as it has to be, or less if there's no room for that.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView button: CollectionMenuButton, context: Context) -> CGSize? {
        let width = button.fittingWidth
        return CGSize(width: min(width, proposal.width ?? width), height: GlassChipStyle.height)
    }
}

/// Everything that the menus can change.
private struct CollectionViewOptions: Equatable {
    var sorting = CardSorting()
    var grouping = CardGrouping.ungrouped

    /// Changing it also starts with the direction that makes the most sense for the new one.
    var criterion: CardSorting.Criterion {
        get { sorting.criterion }
        set {
            guard newValue != criterion else { return }
            sorting = CardSorting(criterion: newValue, direction: newValue.usualDirection)
        }
    }
}

private final class CollectionMenuButton: UIButton {
    enum Kind {
        case sort, group
    }

    private static let menuID = UIMenu.Identifier("options")
    private static let symbolConfiguration = UIImage.SymbolConfiguration(pointSize: GlassChipStyle.iconSize)

    private let kind: Kind
    var onOpen: (() -> Void)?
    var groupings: [CardGrouping] = []
    var options = CollectionViewOptions() {
        didSet {
            if options != oldValue {
                showSelection()
            }
        }
    }
    /// What's chosen in the menu, while it's open.
    private var draftOptions: CollectionViewOptions?
    var onChange: ((CollectionViewOptions) -> Void)?

    init(kind: Kind) {
        self.kind = kind
        super.init(frame: .zero)
        var configuration = UIButton.Configuration.glass()
        configuration.image = UIImage(
            systemName: kind == .sort ? "arrow.up.arrow.down" : "square.grid.3x1.below.line.grid.1x2"
        )
        configuration.preferredSymbolConfigurationForImage = Self.symbolConfiguration
        configuration.imagePadding = GlassChipStyle.spacing
        configuration.baseForegroundColor = .label
        configuration.cornerStyle = .capsule
        configuration.titleLineBreakMode = .byTruncatingTail
        configuration.contentInsets = NSDirectionalEdgeInsets(
            top: 0,
            leading: GlassChipStyle.horizontalPadding,
            bottom: 0,
            trailing: GlassChipStyle.horizontalPadding
        )
        self.configuration = configuration
        accessibilityLabel = kind == .sort ? String(localized: "Sort") : String(localized: "Group")
        // Only makes the button open a menu. The real one is made every time it opens.
        menu = UIMenu()
        showsMenuAsPrimaryAction = true
        showSelection()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Says what's selected. For sorting, only the arrow for the selected direction isn't dimmed.
    private func showSelection() {
        let title: String?
        switch kind {
        case .sort:
            let name = String(localized: options.criterion.name)
            title = name
            // The symbol's first layer is the arrow that points up.
            let colors: [UIColor] = options.sorting.direction == .ascending
                ? [.label, .tertiaryLabel]
                : [.tertiaryLabel, .label]
            configuration?.preferredSymbolConfigurationForImage = Self.symbolConfiguration.applying(
                UIImage.SymbolConfiguration(paletteColors: colors)
            )
            accessibilityValue = "\(name), \(String(localized: options.sorting.direction.name))"
        case .group:
            let name = String(localized: options.grouping.name)
            title = options.grouping == .ungrouped ? nil : name
            accessibilityValue = name
        }
        configuration?.attributedTitle = title.map { title in
            AttributedString(
                title,
                attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: GlassChipStyle.fontSize)])
            )
        }
        invalidateIntrinsicContentSize()
    }

    /// The intrinsic width leaves out the insets if there's only an icon.
    var fittingWidth: CGFloat {
        guard configuration?.attributedTitle == nil else { return intrinsicContentSize.width }
        let icon = configuration?.image?.applyingSymbolConfiguration(Self.symbolConfiguration)
        return (icon?.size.width ?? 0) + 2 * GlassChipStyle.horizontalPadding
    }

    /// Easier to tap than something this small.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: 0, dy: -4).contains(point)
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        draftOptions = options
        return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
            self.map { UIMenu(identifier: Self.menuID, children: $0.sections) }
        })
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willDisplayMenuFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
        onOpen?()
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willEndFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        if let animator {
            animator.addCompletion { [weak self] in
                self?.applyDraft()
            }
        } else {
            applyDraft()
        }
    }

    private func applyDraft() {
        guard let draftOptions else { return }
        self.draftOptions = nil
        if draftOptions != options {
            onChange?(draftOptions)
        }
    }

    private var sections: [UIMenu] {
        switch kind {
        case .sort: sortSections
        case .group: groupSections
        }
    }

    private var sortSections: [UIMenu] {
        [
            section(
                "Direction",
                options: CardSorting.Direction.allCases,
                selection: \.sorting.direction,
                name: \.name
            ),
            section(
                "Sort By",
                options: CardSorting.Criterion.allCases,
                selection: \.criterion,
                name: \.name
            ),
        ]
    }

    private var groupSections: [UIMenu] {
        [section("Group By", options: groupings, selection: \.grouping, name: \.name)]
    }

    /// Options that only one can be selected of.
    private func section<Value: RawRepresentable<String> & Equatable>(
        _ title: LocalizedStringResource,
        options: [Value],
        selection: WritableKeyPath<CollectionViewOptions, Value>,
        name: (Value) -> LocalizedStringResource
    ) -> UIMenu {
        let selectedOption = (draftOptions ?? self.options)[keyPath: selection]
        let actions = options.map { option in
            UIAction(
                title: String(localized: name(option)),
                // Without these, the menu would scroll back to the top when its options are replaced.
                // Includes the title, because there are ways to sort and group with the same name.
                identifier: UIAction.Identifier("\(title.key).\(option.rawValue)"),
                attributes: .keepsMenuPresented,
                state: selectedOption == option ? .on : .off
            ) { [weak self] _ in
                self?.draftOptions?[keyPath: selection] = option
                self?.updateCheckmarks()
            }
        }
        return UIMenu(
            title: String(localized: title),
            identifier: UIMenu.Identifier(title.key),
            options: [.displayInline, .singleSelection],
            children: actions
        )
    }

    /// The menu doesn't move them by itself while it's open.
    private func updateCheckmarks() {
        contextMenuInteraction?.updateVisibleMenu { [weak self] menu in
            guard let self, menu.identifier == Self.menuID else { return menu }
            return menu.replacingChildren(sections)
        }
    }
}
