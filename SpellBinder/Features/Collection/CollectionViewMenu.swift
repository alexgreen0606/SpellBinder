import SwiftUI

/// A toolbar button that opens a menu for changing how cards are shown. The menu stays open while
/// making changes, which only apply once it closes.
///
/// A SwiftUI menu would close its submenus after every change, because it's replaced with a new one.
struct CollectionViewMenu: UIViewRepresentable {
    @Binding var sorting: CardSorting
    @Binding var grouping: CardGrouping
    /// What the user can group by.
    var groupings = CardGrouping.allCases
    /// How many filters there are.
    var filterCount = 0
    /// Opens the filters.
    var onFilter: (() -> Void)?

    func makeUIView(context: Context) -> CollectionViewMenuButton {
        let button = CollectionViewMenuButton()
        button.setContentHuggingPriority(.required, for: .horizontal)
        return button
    }

    func updateUIView(_ button: CollectionViewMenuButton, context: Context) {
        button.filterCount = filterCount
        button.onFilter = onFilter
        button.groupings = groupings
        button.options = CollectionViewOptions(sorting: sorting, grouping: grouping)
        button.onChange = { options in
            if options.sorting != sorting {
                sorting = options.sorting
            }
            if options.grouping != grouping {
                grouping = options.grouping
            }
        }
    }
}

/// The same menu with filters, for a toolbar. Has a badge with how many there are.
struct CollectionViewMenuItem: ToolbarContent {
    let placement: ToolbarItemPlacement
    @Binding var sorting: CardSorting
    @Binding var grouping: CardGrouping
    let filterCount: Int
    let onFilter: () -> Void

    private static let size: CGFloat = 44

    var body: some ToolbarContent {
        ToolbarItem(placement: placement) {
            CollectionViewMenu(
                sorting: $sorting,
                grouping: $grouping,
                filterCount: filterCount,
                onFilter: onFilter
            )
            .frame(width: Self.size, height: Self.size)
            .glassBackground(in: .circle)
            .overlay(alignment: .topTrailing) {
                if filterCount > 0 {
                    badge
                }
            }
        }
        // The toolbar's own glass would turn the badge into the color of the icon.
        .sharedBackgroundVisibility(.hidden)
    }

    private var badge: some View {
        Text(filterCount, format: .number)
            .font(.system(size: 12))
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(.red, in: .capsule)
            .offset(x: 4, y: -4)
            .allowsHitTesting(false)
            // The button says it instead.
            .accessibilityHidden(true)
    }
}

/// Everything that the menu can change.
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

final class CollectionViewMenuButton: UIButton {
    private static let sortMenuID = UIMenu.Identifier("sort")
    private static let groupMenuID = UIMenu.Identifier("group")

    fileprivate var filterCount = 0 {
        didSet {
            accessibilityValue = filterCount > 0 ? String(localized: "Filters: \(filterCount)") : nil
        }
    }
    fileprivate var onFilter: (() -> Void)?
    /// Whether to open the filters once the menu has closed.
    private var opensFilters = false
    fileprivate var groupings: [CardGrouping] = []
    fileprivate var options = CollectionViewOptions()
    /// What's chosen in the menu, while it's open.
    private var draftOptions: CollectionViewOptions?
    fileprivate var onChange: ((CollectionViewOptions) -> Void)?

    fileprivate init() {
        super.init(frame: .zero)
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage(systemName: "slider.horizontal.3")
        // Like the toolbar's other buttons.
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
            textStyle: .body,
            scale: .large
        ).applying(UIImage.SymbolConfiguration(weight: .medium))
        configuration.baseForegroundColor = .label
        // The toolbar has its own.
        configuration.contentInsets = .zero
        self.configuration = configuration
        accessibilityLabel = String(localized: "View Options")
        // Only makes the button open a menu. The real one is made every time it opens.
        menu = UIMenu()
        showsMenuAsPrimaryAction = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Fills the toolbar's glass circle, which is larger than the button.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let size = 44.0
        return bounds
            .insetBy(dx: min((bounds.width - size) / 2, 0), dy: min((bounds.height - size) / 2, 0))
            .contains(point)
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        draftOptions = options
        return UIContextMenuConfiguration(actionProvider: { [weak self] _ in
            self.map { UIMenu(children: [$0.sortMenu, $0.groupMenu, $0.filterAction]) }
        })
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
        defer {
            if opensFilters {
                opensFilters = false
                onFilter?()
            }
        }
        guard let draftOptions else { return }
        self.draftOptions = nil
        if draftOptions != options {
            onChange?(draftOptions)
        }
    }

    private var groupMenu: UIMenu {
        UIMenu(
            title: String(localized: "Group"),
            image: UIImage(systemName: "square.grid.3x1.below.line.grid.1x2"),
            identifier: Self.groupMenuID,
            children: groupSections
        )
    }

    private var filterAction: UIAction {
        UIAction(
            title: String(localized: "Filter"),
            subtitle: filterCount > 0 ? String(localized: "\(filterCount) Active") : nil,
            image: UIImage(systemName: "line.3.horizontal.decrease"),
            // TODO: Open the filters of the collection, the lists, and sets.
            attributes: onFilter == nil ? .keepsMenuPresented : []
        ) { [weak self] _ in
            self?.opensFilters = true
        }
    }

    private var sortMenu: UIMenu {
        UIMenu(
            title: String(localized: "Sort"),
            image: UIImage(systemName: "arrow.up.arrow.down"),
            identifier: Self.sortMenuID,
            children: sortSections
        )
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
            guard let self else { return menu }
            return switch menu.identifier {
            case Self.sortMenuID: menu.replacingChildren(sortSections)
            case Self.groupMenuID: menu.replacingChildren(groupSections)
            default: menu
            }
        }
    }
}
