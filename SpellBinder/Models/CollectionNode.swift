import Foundation
import SwiftData

/// Something that the user keeps cards in, like a shelf or a box, or a list. Can hold any other node of
/// the same library.
///
/// CloudKit needs every property to be optional or have a default value. Once its schema is in
/// production, properties can be added but not renamed or removed.
@Model
final class CollectionNode: TreeNode {
    typealias Kind = CollectionKind

    var uuid: UUID = UUID()
    /// The raw value of `library`. Set `place` instead.
    private(set) var libraryName: String = CardLibrary.collection.rawValue
    var sortIndex: Double = 0
    var name: String = ""
    var kindName: String = CollectionKind.box.rawValue
    var colorName: String = NodeColor.label.rawValue
    /// The raw value of `cardSorting`, or `nil` if it was never changed.
    var cardSortingName: String?
    /// The raw value of `cardGrouping`, or `nil` if it was never changed.
    var cardGroupingName: String?
    var parent: CollectionNode?
    @Relationship(deleteRule: .cascade, inverse: \CollectionNode.parent)
    var children: [CollectionNode]? = []
    @Relationship(deleteRule: .cascade, inverse: \CollectionCard.container)
    var cards: [CollectionCard]? = []

    init(name: String, kind: CollectionKind, color: NodeColor) {
        self.name = name
        kindName = kind.rawValue
        colorName = color.rawValue
    }

    var library: CardLibrary { CardLibrary(rawValue: libraryName) ?? .collection }

    /// Where the node itself is. Insert it into a context before changing this.
    var place: CardPlace {
        get { CardPlace(parent, in: library) }
        set {
            libraryName = newValue.library.rawValue
            parent = newValue.node
        }
    }

    /// The order of the cards directly inside.
    var cardSorting: CardSorting {
        get { cardSortingName.flatMap(CardSorting.init(rawValue:)) ?? CardSorting() }
        set { cardSortingName = newValue.rawValue }
    }

    /// How the cards directly inside are split into sections.
    var cardGrouping: CardGrouping {
        get { cardGroupingName.flatMap(CardGrouping.init(rawValue:)) ?? .ungrouped }
        set { cardGroupingName = newValue.rawValue }
    }

    /// Whether there's such a card anywhere inside.
    func containsCard(where isMatch: (CollectionCard) -> Bool) -> Bool {
        (cards ?? []).contains(where: isMatch) || (children ?? []).contains { $0.containsCard(where: isMatch) }
    }

    /// Matches the nodes directly at `place`.
    ///
    /// Can't be shared through `TreeNode`: in release builds, SwiftData crashes on predicates that use a
    /// protocol's properties.
    static func isDirectly(at place: CardPlace) -> Predicate<CollectionNode> {
        guard let parentID = place.node?.uuid else {
            let libraryName = place.library.rawValue
            return #Predicate { $0.parent == nil && $0.libraryName == libraryName }
        }
        return #Predicate { $0.parent?.uuid == parentID }
    }
}

extension [CollectionNode] {
    /// These nodes and all the ones inside them, each followed by what's inside it. Everything inside is in the user's own order.
    var withDescendants: [CollectionNode] {
        flatMap { [$0] + ($0.children ?? []).inManualOrder().withDescendants }
    }
}

/// Each library only has some of these.
nonisolated enum CollectionKind: String, NodeKind {
    case group, shelf, binder, box, list

    var name: LocalizedStringResource {
        switch self {
        case .group: "Group"
        case .shelf: "Shelf"
        case .binder: "Binder"
        case .box: "Box"
        case .list: "List"
        }
    }

    var systemImage: String {
        switch self {
        case .group: "rectangle.3.group"
        case .shelf: "books.vertical"
        case .binder: "book.closed"
        case .box: "archivebox"
        case .list: "rectangle.grid.3x2"
        }
    }
}
