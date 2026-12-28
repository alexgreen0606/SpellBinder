import SwiftData
import SwiftUI

/// A sheet for creating a place to keep cards, like a shelf or a box, or changing the name and color of one.
struct NodeFormView: View {
    private enum Action {
        /// The parent is `nil` for the top level of the collection.
        case add(CollectionKind, parent: CollectionNode?)
        case edit(CollectionNode)
    }

    private let action: Action

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(CollectionNavigator.self) private var navigator
    @State private var name: String
    @State private var color: NodeColor
    @FocusState private var isNameFocused: Bool

    init(adding kind: CollectionKind, to parent: CollectionNode?) {
        action = .add(kind, parent: parent)
        _name = State(initialValue: "")
        _color = State(initialValue: .blue)
    }

    init(editing node: CollectionNode) {
        action = .edit(node)
        _name = State(initialValue: node.name)
        _color = State(initialValue: node.color)
    }

    private var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether closing the sheet would lose anything.
    private var hasChanges: Bool {
        switch action {
        case .add: !trimmedName.isEmpty
        case .edit(let node): trimmedName != node.name || color != node.color
        }
    }

    private var title: Text {
        switch action {
        case .add(let kind, _): Text("Create \(kind.name)")
        case .edit(let node): node.kind.map { Text("Edit \($0.name)") } ?? Text("Edit")
        }
    }

    private var systemImage: String {
        switch action {
        case .add(let kind, _): kind.systemImage
        case .edit(let node): node.systemImage
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    nameField
                } header: {
                    icon
                }
                Section("Color") {
                    NodeColorPicker(selection: $color)
                }
            }
            .navigationTitle(title)
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm, action: save)
                        .disabled(trimmedName.isEmpty)
                }
            }
        }
        .softToolbars()
        .interactiveDismissDisabled(hasChanges)
        .onAppear {
            // An existing node already has a name, and might only need another color.
            if case .add = action {
                isNameFocused = true
            }
        }
    }

    private var icon: some View {
        Image(systemName: systemImage)
            .font(.system(size: 40))
            .foregroundStyle(color.symbolColor)
            .frame(width: 88, height: 88)
            .background(color.color.gradient, in: .circle)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 20)
            .animation(.easeOut(duration: 0.15), value: color)
            .accessibilityHidden(true)
    }

    private var nameField: some View {
        TextField("Name", text: $name)
            .textInputAutocapitalization(.words)
            .submitLabel(.done)
            .focused($isNameFocused)
            .onSubmit(save)
    }

    private func save() {
        guard !trimmedName.isEmpty else { return }
        var addedNode: CollectionNode?
        switch action {
        case .add(let kind, let parent):
            addedNode = add(kind, to: parent)
        case .edit(let node):
            node.name = trimmedName
            node.colorName = color.rawValue
        }
        // Autosaving can take a while, and the changes would be lost if the app quit before then. If this
        // fails, autosaving still tries again.
        try? modelContext.save()
        if let addedNode {
            navigator.reveal(addedNode)
        }
        dismiss()
    }

    /// Adds a node below the existing ones.
    private func add(_ kind: CollectionKind, to parent: CollectionNode?) -> CollectionNode {
        let siblings = try? modelContext.fetch(
            FetchDescriptor(predicate: CollectionNode.isChild(of: parent))
        )
        let sortedSiblings = (siblings ?? []).inManualOrder()
        let node = CollectionNode(name: trimmedName, kind: kind, color: color)
        sortedSiblings.place(node, at: sortedSiblings.count)
        modelContext.insert(node)
        node.parent = parent
        return node
    }
}

#Preview {
    NodeFormView(adding: .shelf, to: nil)
        .modelContainer(for: CollectionNode.self, inMemory: true)
        .environment(CollectionNavigator())
}
