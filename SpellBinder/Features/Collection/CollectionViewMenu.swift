import SwiftUI

/// A toolbar button that opens a menu for changing how cards are shown. The menu stays open while
/// making changes, which only apply once it closes.
///
/// A SwiftUI menu would close its submenus after every change, because it's replaced with a new one.
struct CollectionViewMenu: UIViewRepresentable {
    @Binding var sorting: CardSorting
    @Binding var grouping: CardGrouping
    /// What the user can sort and group by.
    var criteria = CardSorting.Criterion.allCases
    var groupings = CardGrouping.allCases

    func makeUIView(context: Context) -> CollectionViewMenuButton {
        let button = CollectionViewMenuButton()
        button.setContentHuggingPriority(.required, for: .horizontal)
        return button
    }

    func updateUIView(_ button: CollectionViewMenuButton, context: Context) {
        button.criteria = criteria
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

/// Everything that the menu can change.
private struct CollectionViewOptions: Equatable {
    var sorting = CardSorting()
    var grouping = CardGrouping.ungrouped
}

final class CollectionViewMenuButton: UIButton {
    private static let sortMenuID = UIMenu.Identifier("sort")
    private static let groupMenuID = UIMenu.Identifier("group")

    fileprivate var criteria: [CardSorting.Criterion] = []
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
            image: UIImage(systemName: "line.3.horizontal.decrease"),
            attributes: .keepsMenuPresented
        ) { _ in
            // TODO: Open the filters.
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
                options: criteria,
                selection: \.sorting.criterion,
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
