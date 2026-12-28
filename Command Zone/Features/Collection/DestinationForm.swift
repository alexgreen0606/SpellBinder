import SwiftData
import SwiftUI

/// A sheet for choosing where to put something. Tapping a node chooses it and shows what's inside it, so the
/// chosen place is always the one that's open.
struct DestinationForm: View {
    /// A node, or the top level of the collection if it's `nil`.
    struct Place: Equatable {
        let node: CollectionNode?
    }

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

    /// The color behind a grouped list.
    private static let background = Color(uiColor: .systemGroupedBackground)
    /// How far below the header the list fades out.
    private static let fadeHeight: CGFloat = 12
    /// The size of the navigation bar's buttons, and the space below them.
    private static let barButtonHeight: CGFloat = 44
    private static let barBottomPadding: CGFloat = 10

    private let title: LocalizedStringKey
    /// Where the items are coming from, if they're already somewhere.
    private let origin: DestinationChip?
    private let options: DestinationOptions
    private let onConfirm: (CollectionNode?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var category = Category.collection
    /// The open node and the ones it's inside of. Empty at the top level.
    @State private var path: [CollectionNode]
    @State private var headerHeight: CGFloat = 0
    /// The height of the navigation bar, which the header goes below.
    @State private var barHeight: CGFloat = 0

    /// For something new. Starts with `destination` as the chosen place.
    init(
        _ title: LocalizedStringKey,
        destination: CollectionNode?,
        onConfirm: @escaping (CollectionNode?) -> Void
    ) {
        self.title = title
        origin = nil
        self.onConfirm = onConfirm
        options = DestinationOptions()
        _path = State(initialValue: destination?.path ?? [])
    }

    /// For items that are already somewhere. Starts with the closest place to `source` that has other places
    /// inside.
    /// - Parameters:
    ///   - origin: Shows `source` in the route to the destination.
    ///   - source: Where the items are now, which can't be chosen.
    ///   - excludedNodes: Nodes that can't be chosen, and neither can anything inside them.
    init(
        _ title: LocalizedStringKey,
        origin: DestinationChip,
        source: Place,
        excludedNodes: [CollectionNode],
        onConfirm: @escaping (CollectionNode?) -> Void
    ) {
        self.title = title
        self.origin = origin
        self.onConfirm = onConfirm
        let options = DestinationOptions(source: source, excludedNodes: excludedNodes)
        self.options = options
        var start = source.node
        while let node = start, !options.contains(anyOf: node.children) {
            start = node.parent
        }
        _path = State(initialValue: start?.path ?? [])
    }

    /// `nil` if the open place can't be chosen.
    private var destination: Place? {
        let place = Place(node: path.last)
        return category == .collection && place != options.source ? place : nil
    }

    var body: some View {
        NavigationStack(path: $path) {
            page(for: nil)
                .navigationDestination(for: CollectionNode.self, destination: page)
        }
        // Outside of the pages, so that it stays in place while they slide.
        .overlay(alignment: .top) {
            header
                .onGeometryChange(for: CGFloat.self) { geometry in
                    geometry.size.height
                } action: { height in
                    headerHeight = height
                }
                .padding(.top, barHeight)
        }
        .overlay(alignment: .top) {
            titleLabel
        }
        .softToolbars()
    }

    private func page(for node: CollectionNode?) -> some View {
        content(for: node)
            .safeAreaInset(edge: .top, spacing: 0) {
                headerBackground
            }
            .onGeometryChange(for: CGFloat.self) { geometry in
                geometry.safeAreaInsets.top
            } action: { height in
                barHeight = height
            }
            // `titleLabel` replaces the title, which would slide with the page.
            .toolbarTitleDisplayMode(.inline)
            // The list has its own, next to the name of the open node.
            .navigationBarBackButtonHidden()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm, action: confirm)
                        .disabled(destination == nil)
                }
            }
    }

    @ViewBuilder
    private func content(for node: CollectionNode?) -> some View {
        switch category {
        case .collection:
            DestinationNodeList(parent: node, options: options)
        case .deck:
            unavailableView("Decks Coming Soon", systemImage: "square.stack")
        case .list:
            unavailableView("Lists Coming Soon", systemImage: "rectangle.grid.3x2")
        }
    }

    private func unavailableView(_ title: LocalizedStringKey, systemImage: String) -> some View {
        ContentUnavailableView(title, systemImage: systemImage)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Self.background, ignoresSafeAreaEdges: .all)
    }

    /// Makes room for the header, and hides what scrolls behind it.
    private var headerBackground: some View {
        Self.background
            .frame(height: headerHeight)
            .overlay(alignment: .bottom) {
                LinearGradient(
                    colors: [Self.background, Self.background.opacity(0)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: Self.fadeHeight)
                .offset(y: Self.fadeHeight)
            }
            .background(Self.background, ignoresSafeAreaEdges: .top)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Looks like a navigation title, between the buttons in the navigation bar.
    private var titleLabel: some View {
        Text(title)
            .font(.system(.headline, design: .rounded, weight: .heavy))
            // Navigation bars don't grow with the text size.
            .dynamicTypeSize(.large)
            .lineLimit(1)
            .accessibilityAddTraits(.isHeader)
            .padding(.horizontal, 72)
            .frame(height: Self.barButtonHeight)
            .padding(.bottom, Self.barBottomPadding)
            .frame(height: barHeight, alignment: .bottom)
            .allowsHitTesting(false)
    }

    private var header: some View {
        VStack(spacing: 16) {
            route
            categoryPicker
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    /// Where the items are going, after where they are now if they're already somewhere.
    private var route: some View {
        HStack(spacing: 8) {
            origin
            if let destination {
                if origin != nil {
                    Image(systemName: "arrow.right")
                        .imageScale(.small)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("to")
                }
                DestinationChip(place: destination.node)
            }
        }
        // As tall as a chip with a subtitle, so that the picker doesn't move when there isn't one.
        .frame(maxWidth: .infinity, minHeight: DestinationChip.tallHeight)
        .animation(.snappy, value: destination)
        .accessibilityElement(children: .combine)
    }

    private var categoryPicker: some View {
        Picker("Destination", selection: $category) {
            ForEach(Category.allCases, id: \.self) { category in
                Text(category.title)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }

    private func confirm() {
        guard let destination else { return }
        onConfirm(destination.node)
        dismiss()
    }
}

/// Decides which nodes can be opened and chosen.
private struct DestinationOptions {
    /// Where the items already are, if they're anywhere.
    var source: DestinationForm.Place?
    var excludedNodes: [CollectionNode] = []

    func contains(_ node: CollectionNode) -> Bool {
        guard !excludedNodes.contains(node) else { return false }
        // The source itself is only useful for getting to what's inside it.
        return node != source?.node || contains(anyOf: node.children)
    }

    func contains(anyOf nodes: [CollectionNode]?) -> Bool {
        (nodes ?? []).contains(where: contains)
    }
}

/// The nodes that can be chosen inside another one, below its name and a button that goes back.
private struct DestinationNodeList: View {
    let parent: CollectionNode?
    let options: DestinationOptions

    @Environment(\.dismiss) private var dismiss
    @Query private var nodes: [CollectionNode]

    init(parent: CollectionNode?, options: DestinationOptions) {
        self.parent = parent
        self.options = options
        _nodes = Query(filter: CollectionNode.isChild(of: parent))
    }

    var body: some View {
        let nodes = nodes.filter(options.contains).inManualOrder()
        List {
            Section {
                ForEach(nodes) { node in
                    NavigationLink(value: node) {
                        NodeLabel(node: node)
                    }
                }
            } header: {
                header
            }
        }
        .overlay {
            if nodes.isEmpty {
                Text("Nothing Else Inside")
                    .font(.system(.body, design: .rounded, weight: .bold))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let parent {
                Button {
                    dismiss()
                } label: {
                    HStack(spacing: 2) {
                        Image(systemName: "chevron.left")
                            .imageScale(.small)
                            .accessibilityHidden(true)
                        Text(DestinationLabel.name(of: parent.parent))
                    }
                    .font(.system(.subheadline, design: .rounded, weight: .heavy))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
                .accessibilityHint("Goes back")
            }
            Text(DestinationLabel.name(of: parent))
        }
        .lineLimit(1)
    }
}

/// A glass pill for one end of the route to a destination.
struct DestinationChip: View {
    /// The height with a subtitle.
    static let tallHeight: CGFloat = 46

    let title: String
    var subtitle: String?
    let systemImage: String
    let color: Color

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: systemImage)
                .symbolVariant(.fill)
                .font(.system(.callout, design: .rounded, weight: .semibold))
                .foregroundStyle(color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                if let subtitle {
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 4)
        .frame(minHeight: subtitle == nil ? 40 : Self.tallHeight)
        .glassBackground(in: .capsule, isInteractive: false)
    }
}

extension DestinationChip {
    /// Shows a node, or the top level of the collection if it's `nil`.
    init(place node: CollectionNode?, subtitle: String? = nil) {
        self.init(
            title: DestinationLabel.name(of: node),
            subtitle: subtitle,
            systemImage: node?.systemImage ?? "books.vertical",
            color: node?.color.color ?? .accentColor
        )
    }
}

/// A place to put something: a node, or the top level of the collection if it's `nil`.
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

private extension CollectionNode {
    /// The nodes to go through to get to this one from the top level, ending with this one.
    var path: [CollectionNode] {
        (parent?.path ?? []) + [self]
    }
}

#Preview {
    DestinationForm("Destination", destination: nil) { _ in }
        .modelContainer(for: CollectionNode.self, inMemory: true)
}
