import SwiftData
import SwiftUI

/// A sheet for choosing where to put something. Tapping a node chooses it and shows what's inside it, so the
/// chosen place is always the one that's open.
struct DestinationForm: View {
    private enum Category: CaseIterable {
        case collection
        case list
        case deck

        var title: LocalizedStringKey {
            switch self {
            case .collection: "Collection"
            case .list: "List"
            case .deck: "Deck"
            }
        }

        /// `nil` for the decks, which can't have cards yet.
        var library: CardLibrary? {
            switch self {
            case .collection: .collection
            case .list: .lists
            case .deck: nil
            }
        }

        init(_ library: CardLibrary) {
            self = switch library {
            case .collection: .collection
            case .lists: .list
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
    /// What to show before the destination, if anything.
    private let origin: DestinationChip?
    private let options: DestinationOptions
    private let onConfirm: (CardPlace) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(CollectionNavigator.self) private var navigator
    @State private var category: Category
    /// The open node of each library and the ones it's inside of. Empty at the top level.
    @State private var paths: [CardLibrary: [CollectionNode]]
    @State private var headerHeight: CGFloat = 0
    /// The height of the navigation bar, which the header goes below.
    @State private var barHeight: CGFloat = 0

    /// For something new. Starts with `destination` as the chosen place.
    /// - Parameter origin: What the items are from, to show in the route to the destination. Leave it out if confirming only
    ///   chooses the destination. The arrow would look like it also puts something there.
    init(
        _ title: LocalizedStringKey,
        origin: DestinationChip? = nil,
        destination: CardPlace,
        onConfirm: @escaping (CardPlace) -> Void
    ) {
        self.title = title
        self.origin = origin
        self.onConfirm = onConfirm
        options = DestinationOptions()
        _category = State(initialValue: Category(destination.library))
        _paths = State(initialValue: [destination.library: destination.path])
    }

    /// For items that are already somewhere. Starts with the closest place to `source` that has other places
    /// inside.
    /// - Parameters:
    ///   - origin: Shows `source` in the route to the destination.
    ///   - source: Where the items are now.
    ///   - canChooseSource: Whether `source` can be chosen too, because some of the items are further inside.
    ///   - excludedNodes: The nodes among the items, which can't go inside themselves or in another library.
    init(
        _ title: LocalizedStringKey,
        origin: DestinationChip,
        source: CardPlace,
        canChooseSource: Bool = false,
        excludedNodes: [CollectionNode],
        onConfirm: @escaping (CardPlace) -> Void
    ) {
        self.title = title
        self.origin = origin
        self.onConfirm = onConfirm
        let options = DestinationOptions(
            source: source,
            canChooseSource: canChooseSource,
            excludedNodes: excludedNodes
        )
        self.options = options
        var start = source.node
        while let node = start, !options.contains(anyOf: node.children) {
            start = node.parent
        }
        _category = State(initialValue: Category(source.library))
        _paths = State(initialValue: [source.library: CardPlace(start, in: source.library).path])
    }

    /// `nil` if the open place can't be chosen.
    private var destination: CardPlace? {
        guard let library = category.library, options.canUse(library) else { return nil }
        let place = CardPlace(paths[library]?.last, in: library)
        return options.canChooseSource || place != options.source ? place : nil
    }

    private var path: Binding<[CollectionNode]> {
        // Captures the library, so that a stack can't change the path of the one that replaces it.
        Binding { [library = category.library] in
            library.flatMap { paths[$0] } ?? []
        } set: { [library = category.library] path in
            if let library {
                paths[library] = path
            }
        }
    }

    var body: some View {
        NavigationStack(path: path) {
            page(for: nil)
                .navigationDestination(for: CollectionNode.self, destination: page)
        }
        // Each category has its own pages. Otherwise the open ones would slide away.
        .id(category)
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
        .interactiveDismissDisabled()
        .sensoryFeedback(.selection, trigger: destination)
        .onAppear {
            // Its button would go somewhere else behind this.
            navigator.notice = nil
        }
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
        if let library = category.library {
            if options.canUse(library) {
                DestinationNodeList(place: CardPlace(node, in: library), options: options)
            } else {
                unavailableView("Only Cards Can Go Here", systemImage: library.systemImage)
            }
        } else {
            unavailableView("Decks Coming Soon", systemImage: "square.stack")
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

    /// Where the items are going, after where they're coming from if confirming puts them there.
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
                DestinationChip(place: destination)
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
        onConfirm(destination)
        dismiss()
    }
}

/// Decides which nodes can be opened and chosen.
private struct DestinationOptions {
    /// Where the items already are, if they're anywhere.
    var source: CardPlace?
    /// Whether the source can be chosen, because some of the items are further inside.
    var canChooseSource = false
    /// The nodes among the items.
    var excludedNodes: [CollectionNode] = []

    /// Each library has its own kinds of nodes, so only cards can go from one to another.
    func canUse(_ library: CardLibrary) -> Bool {
        excludedNodes.isEmpty || library == source?.library
    }

    func contains(_ node: CollectionNode) -> Bool {
        guard !excludedNodes.contains(node) else { return false }
        // The source itself is only useful for getting to what's inside it.
        return canChooseSource || node != source?.node || contains(anyOf: node.children)
    }

    func contains(anyOf nodes: [CollectionNode]?) -> Bool {
        (nodes ?? []).contains(where: contains)
    }
}

/// The nodes that can be chosen inside another one, below its name and a button that goes back.
private struct DestinationNodeList: View {
    let place: CardPlace
    let options: DestinationOptions

    @Environment(\.dismiss) private var dismiss
    @Query private var nodes: [CollectionNode]

    init(place: CardPlace, options: DestinationOptions) {
        self.place = place
        self.options = options
        _nodes = Query(filter: CollectionNode.isDirectly(at: place))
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
            if let node = place.node {
                Button {
                    dismiss()
                } label: {
                    HStack(spacing: 2) {
                        Image(systemName: "chevron.left")
                            .imageScale(.small)
                            .accessibilityHidden(true)
                        Text(node.place.name)
                    }
                    .font(.system(.subheadline, design: .rounded, weight: .heavy))
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
                .accessibilityHint("Goes back")
            }
            Text(place.name)
        }
        .lineLimit(1)
    }
}

/// A glass pill for one end of the route to a destination.
struct DestinationChip: View {
    enum Icon {
        case symbol(String, color: Color)
        case set(ScryfallClient.CardSet)
    }

    /// The height with a subtitle.
    static let tallHeight: CGFloat = 46

    let title: String
    var subtitle: String?
    let icon: Icon
    /// Whether it reacts to touches, for when it's a button.
    var isInteractive = false

    @ScaledMetric(relativeTo: .callout) private var setIconSize = 20.0

    var body: some View {
        HStack(spacing: 8) {
            iconView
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
        .glassBackground(in: .capsule, isInteractive: isInteractive)
    }

    @ViewBuilder
    private var iconView: some View {
        switch icon {
        case .symbol(let systemImage, let color):
            Image(systemName: systemImage)
                .symbolVariant(.fill)
                .font(.system(.callout, design: .rounded, weight: .semibold))
                .foregroundStyle(color)
        case .set(let set):
            SetIcon(set: set)
                .frame(width: setIconSize, height: setIconSize)
                // The glass would dim it otherwise.
                .foregroundStyle(Color(uiColor: .label))
        }
    }
}

extension DestinationChip {
    init(place: CardPlace, subtitle: String? = nil, isInteractive: Bool = false) {
        self.init(
            title: place.name,
            subtitle: subtitle,
            icon: .symbol(place.systemImage, color: place.color),
            isInteractive: isInteractive
        )
    }

    init(set: ScryfallClient.CardSet, subtitle: String? = nil) {
        self.init(title: set.name, subtitle: subtitle, icon: .set(set))
    }
}

/// A chip that opens the form for choosing another destination. The form zooms out of it if it uses the same `sourceID` and
/// `namespace`.
struct DestinationButton<SourceID: Hashable>: View {
    let place: CardPlace
    let sourceID: SourceID
    let namespace: Namespace.ID
    let onOpen: () -> Void

    var body: some View {
        Button(action: onOpen) {
            DestinationChip(place: place, isInteractive: true)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .matchedTransitionSource(id: sourceID, in: namespace)
        .accessibilityLabel("Destination")
        .accessibilityValue(place.name)
    }
}

/// The name of a place next to its icon.
struct DestinationLabel: View {
    let place: CardPlace

    var body: some View {
        if let node = place.node {
            NodeLabel(node: node)
        } else {
            Label {
                Text(place.name)
            } icon: {
                Image(systemName: place.systemImage)
                    .symbolVariant(.fill)
                    .foregroundStyle(.tint)
            }
        }
    }
}

#Preview {
    DestinationForm("Destination", destination: CardPlace(topLevelOf: .collection)) { _ in }
        .modelContainer(for: CollectionNode.self, inMemory: true)
        .environment(CollectionNavigator())
}
