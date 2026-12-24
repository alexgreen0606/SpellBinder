import Foundation
import SwiftData

/// Something that holds cards and other nodes of the same type.
protocol TreeNode: ManuallySorted {
    associatedtype Kind: NodeKind
    associatedtype Card: CardEntry where Card.Container == Self

    var name: String { get set }
    /// The raw value of `kind`.
    var kindName: String { get set }
    /// The raw value of `color`.
    var colorName: String { get set }
    /// `nil` at the top level. Can also be `nil` for a moment while the parent is still syncing.
    var parent: Self? { get set }
    var children: [Self]? { get set }
    var cards: [Card]? { get set }
}

extension TreeNode {
    /// `nil` if it's a kind that only a newer version of the app knows.
    var kind: Kind? { Kind(rawValue: kindName) }
    var systemImage: String { kind?.systemImage ?? "questionmark.folder" }
    var color: NodeColor { NodeColor(rawValue: colorName) ?? .label }
}

/// What a node represents, like a shelf or a box. Decides its icon.
///
/// The raw values are stored, so they can't change.
nonisolated protocol NodeKind: RawRepresentable<String>, CaseIterable, Hashable, Sendable {
    var name: LocalizedStringResource { get }
    var systemImage: String { get }
}

/// A number of copies of a card in a node.
protocol CardEntry: PersistentModel {
    associatedtype Container: TreeNode

    var container: Container? { get set }
    var quantity: Int { get set }
}
