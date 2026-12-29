import SwiftUI

/// Where cards and nodes can be: directly inside a node, or at the top level of a library.
struct CardPlace: Hashable {
    let library: CardLibrary
    /// `nil` for the top level.
    let node: CollectionNode?

    init(topLevelOf library: CardLibrary) {
        self.library = library
        node = nil
    }

    init(inside node: CollectionNode) {
        library = node.library
        self.node = node
    }

    /// The top level of `library` if `node` is `nil`.
    init(_ node: CollectionNode?, in library: CardLibrary) {
        self.library = library
        self.node = node
    }

    var name: String { node?.name ?? String(localized: library.name) }
    var systemImage: String { node?.systemImage ?? library.systemImage }
    var color: Color { node?.color.color ?? .accentColor }

    /// The nodes to go through to get here from the top level, ending with this one.
    var path: [CollectionNode] {
        var path: [CollectionNode] = []
        var node = node
        while let current = node {
            path.insert(current, at: 0)
            node = current.parent
        }
        return path
    }
}
