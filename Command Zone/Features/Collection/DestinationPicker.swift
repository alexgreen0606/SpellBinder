import SwiftData
import SwiftUI

/// A page of the destination picker, which shows what's inside a node.
struct DestinationPage: Hashable {
    /// `nil` for the top level of the collection.
    let node: CollectionNode?
}

/// Chooses where to add cards. Tapping a node with others inside opens a page for it, which starts with the
/// node itself. Tapping any other node chooses it.
struct DestinationPicker: View {
    private enum Category: CaseIterable {
        case collection
        case deck
        case list

        var title: LocalizedStringKey {
            switch self {
            case .collection: "Collection"
            case .deck: "Deck"
            case .list: "List"
            }
        }
    }

    let page: DestinationPage
    let selection: CollectionNode?
    let onSelect: (CollectionNode?) -> Void

    @State private var category = Category.collection

    var body: some View {
        if let node = page.node {
            nodeList
                .navigationTitle(node.name)
                .toolbarTitleDisplayMode(.inline)
        } else {
            content
                .safeAreaBar(edge: .top) {
                    categoryPicker
                }
                .navigationTitle("Destination")
                .toolbarTitleDisplayMode(.inline)
        }
    }

    private var categoryPicker: some View {
        Picker("Add to a", selection: $category) {
            ForEach(Category.allCases, id: \.self) { category in
                Text(category.title)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var content: some View {
        switch category {
        case .collection:
            nodeList
        case .deck:
            ContentUnavailableView("Decks Coming Soon", systemImage: "square.stack")
        case .list:
            ContentUnavailableView("Lists Coming Soon", systemImage: "rectangle.grid.3x2")
        }
    }

    private var nodeList: some View {
        DestinationNodeList(parent: page.node, selection: selection, onSelect: onSelect)
    }
}

private struct DestinationNodeList: View {
    let parent: CollectionNode?
    let selection: CollectionNode?
    let onSelect: (CollectionNode?) -> Void

    @Query private var nodes: [CollectionNode]

    init(
        parent: CollectionNode?,
        selection: CollectionNode?,
        onSelect: @escaping (CollectionNode?) -> Void
    ) {
        self.parent = parent
        self.selection = selection
        self.onSelect = onSelect
        _nodes = Query(filter: CollectionNode.isChild(of: parent))
    }

    var body: some View {
        List {
            Section {
                selectionRow(for: parent)
            }
            if !nodes.isEmpty {
                Section("Inside \(DestinationLabel.name(of: parent))") {
                    ForEach(nodes.inManualOrder()) { node in
                        if node.children?.isEmpty ?? true {
                            selectionRow(for: node)
                        } else {
                            NavigationLink(value: DestinationPage(node: node)) {
                                DestinationLabel(node: node)
                            }
                        }
                    }
                }
            }
        }
    }

    private func selectionRow(for node: CollectionNode?) -> some View {
        let isSelected = node == selection
        return Button {
            onSelect(node)
        } label: {
            HStack {
                DestinationLabel(node: node)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A place to add cards to: a node, or the top level of the collection if it's `nil`.
struct DestinationLabel: View {
    let node: CollectionNode?

    static func name(of node: CollectionNode?) -> String {
        node?.name ?? String(localized: "Collection")
    }

    var body: some View {
        if let node {
            NodeLabel(node: node)
        } else {
            Label {
                Text(Self.name(of: nil))
            } icon: {
                Image(systemName: "books.vertical")
                    .symbolVariant(.fill)
                    .foregroundStyle(.tint)
            }
        }
    }
}

#Preview {
    NavigationStack {
        DestinationPicker(page: DestinationPage(node: nil), selection: nil) { _ in }
    }
    .modelContainer(for: CollectionNode.self, inMemory: true)
}
