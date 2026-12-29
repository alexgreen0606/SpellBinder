import SwiftUI

/// A list of the sets whose name matches `text`. Tapping one opens it.
struct SetSearchResults: View {
    let search: SetSearch
    let text: String

    private var name: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        content
            .task {
                await search.load()
            }
    }

    @ViewBuilder
    private var content: some View {
        if name.isEmpty {
            ContentUnavailableView("Search for Sets", systemImage: "magnifyingglass")
        } else {
            switch search.phase {
            case .loading:
                Color.clear
            case .loaded:
                let sets = search.sets(named: name)
                if sets.isEmpty {
                    ContentUnavailableView("No Results for “\(name)”", systemImage: "magnifyingglass")
                } else {
                    list(of: sets)
                }
            case .failed:
                LoadFailedView(title: "Couldn’t Load Sets") {
                    await search.load()
                }
            }
        }
    }

    private func list(of sets: [ScryfallClient.CardSet]) -> some View {
        ScrollViewReader { reader in
            List {
                Section {
                    ForEach(sets) { set in
                        NavigationLink(value: set) {
                            SetRow(set: set)
                        }
                    }
                }
                .listSectionSeparator(.hidden, edges: .top)
            }
            .listStyle(.plain)
            .scrollDismissesKeyboard(.immediately)
            // Starts each new search at the top.
            .onChange(of: name) {
                if let first = sets.first {
                    reader.scrollTo(first.id, anchor: .top)
                }
            }
        }
    }
}

/// A set's icon and name. Below the name are how many cards it has, and when it came out on the other side.
private struct SetRow: View {
    let set: ScryfallClient.CardSet

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric private var iconSize = 28.0

    var body: some View {
        HStack(spacing: 14) {
            SetIcon(set: set)
                .frame(width: iconSize, height: iconSize)
            VStack(alignment: .leading, spacing: 2) {
                Text(set.name)
                details
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var details: some View {
        // There's no room for both next to each other if the text is very large.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout())
        return layout {
            CountLabel(cardCount: set.cardCount)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let date = set.releaseDate {
                Text(date, format: .dateTime.year().month().day())
                    .monospacedDigit()
                    .lineLimit(1)
                    .layoutPriority(1)
            }
        }
    }
}
