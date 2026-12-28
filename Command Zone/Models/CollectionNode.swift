import Foundation
import SwiftData

/// A place that the user keeps cards, like a shelf or a box. Can hold any other place.
///
/// CloudKit needs every property to be optional or have a default value. Once its schema is in
/// production, properties can be added but not renamed or removed.
@Model
final class CollectionNode: TreeNode {
    typealias Kind = CollectionKind

    var uuid: UUID = UUID()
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

    /// Matches the nodes directly inside `parent`, or at the top level if it's `nil`.
    ///
    /// Can't be shared through `TreeNode`: in release builds, SwiftData crashes on predicates that use a
    /// protocol's properties.
    static func isChild(of parent: CollectionNode?) -> Predicate<CollectionNode> {
        guard let parentID = parent?.uuid else {
            return #Predicate { $0.parent == nil }
        }
        return #Predicate { $0.parent?.uuid == parentID }
    }
}

nonisolated enum CollectionKind: String, NodeKind {
    case location, shelf, binder, box

    var name: LocalizedStringResource {
        switch self {
        case .location: "Location"
        case .shelf: "Shelf"
        case .binder: "Binder"
        case .box: "Box"
        }
    }

    var systemImage: String {
        switch self {
        case .location: "mappin.and.ellipse"
        case .shelf: "books.vertical"
        case .binder: "book.closed"
        case .box: "archivebox"
        }
    }
}
