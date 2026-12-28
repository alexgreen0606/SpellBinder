import SwiftUI

/// A node's name next to its icon.
struct NodeLabel: View {
    let node: CollectionNode

    var body: some View {
        Label {
            Text(node.name)
        } icon: {
            NodeIcon(node: node)
        }
    }
}

/// A node's icon in its color.
struct NodeIcon: View {
    let node: CollectionNode

    var body: some View {
        Image(systemName: node.systemImage)
            .symbolVariant(.fill)
            .foregroundStyle(node.color.color)
    }
}
