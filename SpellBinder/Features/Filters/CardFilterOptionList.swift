import SwiftUI

/// A searchable list of a field's options, for ones with too many to show all at once. Tapping one includes it, then
/// excludes it.
struct CardFilterOptionList: View {
    let field: CardFilters.ChoiceField
    @Binding var filters: CardFilters

    @State private var options: [CardFilterOption]?
    @State private var hasFailed = false
    @State private var searchText = ""
    /// The values that were already selected when the list appeared. They're at the top, and stay there.
    @State private var initialValues: Set<String>

    init(field: CardFilters.ChoiceField, filters: Binding<CardFilters>) {
        self.field = field
        _filters = filters
        _options = State(initialValue: field.loadedOptions)
        _initialValues = State(initialValue: Set(filters.wrappedValue[field].states.keys))
    }

    var body: some View {
        content
            .debouncedSearchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always))
            // Keeps the title and the back button visible while searching.
            .searchPresentationToolbarBehavior(.avoidHidingContent)
            .autocorrectionDisabled()
            .task {
                await load()
            }
    }

    @ViewBuilder
    private var content: some View {
        if let options {
            list(of: options)
        } else if hasFailed {
            LoadFailedView(title: "Couldn’t Load Options", retry: load)
        } else {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func list(of options: [CardFilterOption]) -> some View {
        let matches = matches(in: options)
        return List {
            if field.canMatchAnyOrAll {
                CardChoiceMatchPicker(field: field, filters: $filters)
                    .listRowBackground(CardFilterRowBackground())
            }
            Section {
                ForEach(matches) { option in
                    row(for: option)
                }
            }
            .listRowBackground(CardFilterRowBackground())
        }
        .overlay {
            if matches.isEmpty {
                ContentUnavailableView.search(text: searchText)
            }
        }
    }

    private func row(for option: CardFilterOption) -> some View {
        let state = filters[field].states[option.value]
        return Button {
            filters[field].advance(option.value)
        } label: {
            HStack(spacing: 14) {
                if let set = option.set {
                    SetIcon(set: set)
                        .frame(width: 24, height: 24)
                }
                Text(option.name)
                    .strikethrough(state == .excluded)
                    .frame(maxWidth: .infinity, alignment: .leading)
                switch state {
                case .included:
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.tint)
                case .excluded:
                    Image(systemName: "minus.circle.fill")
                        .foregroundStyle(.red)
                case nil:
                    EmptyView()
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .cardFilterState(state)
    }

    private func matches(in options: [CardFilterOption]) -> [CardFilterOption] {
        let text = searchText.trimmingCharacters(in: .whitespaces)
        guard text.isEmpty else {
            let query = SetQuery(text)
            let ranks = options.map { option in
                option.set.map { query.rank(name: $0.name, code: $0.code) }
                    ?? (option.name.localizedStandardContains(text) ? .other : nil)
            }
            // The set with exactly that code or name goes first. The others stay in order.
            let matches = zip(options, ranks).filter { $0.1 != nil }
            return (matches.filter { $0.1 == .exact } + matches.filter { $0.1 != .exact }).map(\.0)
        }
        return options.filter { initialValues.contains($0.value) }
            + options.filter { !initialValues.contains($0.value) }
    }

    private func load() async {
        guard options == nil else { return }
        hasFailed = false
        do {
            options = try await field.loadOptions()
        } catch {
            // It only gets canceled when the list goes away.
            hasFailed = !Task.isCancelled
        }
    }
}
