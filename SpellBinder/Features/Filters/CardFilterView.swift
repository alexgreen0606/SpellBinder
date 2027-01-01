import SwiftUI

extension View {
    /// Lets the user change `filters` in a glass panel that slides up over the lower part of the screen. They only change
    /// once the user confirms.
    func cardFilterSheet(isPresented: Binding<Bool>, filters: Binding<CardFilters>) -> some View {
        sheet(isPresented: isPresented) {
            CardFilterView(filters: filters)
        }
    }
}

/// A panel with everything that cards can be filtered by. Use `cardFilterSheet` to show it.
private struct CardFilterView: View {
    enum Destination: Hashable {
        case page(CardFilterPage)
        case options(CardFilters.ChoiceField)
    }

    /// The filters that are used the most, which don't need another tap to get to.
    private static let commonSections = [
        CardFilterSection("Color", [.color(.color)]),
        CardFilterSection(
            "Rarity",
            [.choice(.rarity)],
            footer: "Tap an option once to include it, and again to exclude it."
        ),
    ]

    @Binding var filters: CardFilters

    @Environment(\.dismiss) private var dismiss
    @State private var draft: CardFilters
    @State private var path: [Destination] = []

    init(filters: Binding<CardFilters>) {
        _filters = filters
        _draft = State(initialValue: filters.wrappedValue)
    }

    var body: some View {
        NavigationStack(path: $path) {
            overview
                .cardFilterPage(title: "Filters", onConfirm: confirm)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) {
                            dismiss()
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Reset") {
                            draft = CardFilters()
                        }
                        .disabled(draft == CardFilters())
                    }
                }
                .navigationDestination(for: Destination.self) { destination in
                    switch destination {
                    case .page(let page):
                        CardFilterPageView(page: page, filters: $draft)
                            .cardFilterPage(title: page.title, onConfirm: confirm)
                    case .options(let field):
                        CardFilterOptionList(field: field, filters: $draft)
                            .cardFilterPage(title: field.title, onConfirm: confirm)
                    }
                }
        }
        .softToolbars()
        // It's only made of glass as long as it doesn't fill the screen.
        .presentationDetents([.medium, .fraction(0.85)])
        .presentationDragIndicator(.hidden)
        .interactiveDismissDisabled()
        .sensoryFeedback(.selection, trigger: draft.withoutTypedValues)
    }

    private var overview: some View {
        Form {
            ForEach(Self.commonSections, id: \.self) { section in
                CardFilterSectionView(section: section, filters: $draft)
            }
            Section {
                ForEach(CardFilterPage.allCases, id: \.self) { page in
                    NavigationLink(value: Destination.page(page)) {
                        let count = draft.activeCount(on: page)
                        LabeledContent {
                            if count > 0 {
                                Text(count, format: .number)
                            }
                        } label: {
                            Label {
                                Text(page.title)
                            } icon: {
                                Image(systemName: page.systemImage)
                                    .foregroundStyle(.primary)
                            }
                        }
                    }
                }
            }
            .listRowBackground(CardFilterRowBackground())
        }
    }

    private func confirm() {
        filters = draft
        dismiss()
    }
}

private extension View {
    /// Lets the panel's glass show through the page, and lets the user confirm from there.
    func cardFilterPage(title: LocalizedStringResource, onConfirm: @escaping () -> Void) -> some View {
        scrollContentBackground(.hidden)
            .containerBackground(.clear, for: .navigation)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(Text(title))
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm, action: onConfirm)
                }
            }
    }
}

/// Lets the glass behind it show through, but not so much that colorful cards make text hard to read.
struct CardFilterRowBackground: View {
    var body: some View {
        Color(uiColor: .systemBackground).opacity(0.5)
    }
}

extension EnvironmentValues {
    /// Is `true` while any of a filter page's text fields has the keyboard.
    @Entry var cardFilterFocus: FocusState<Bool>.Binding?
}

private struct CardFilterPageView: View {
    let page: CardFilterPage
    @Binding var filters: CardFilters

    @FocusState private var isTyping: Bool

    var body: some View {
        Form {
            ForEach(page.sections, id: \.self) { section in
                CardFilterSectionView(section: section, filters: $filters)
            }
        }
        .environment(\.cardFilterFocus, $isTyping)
        .toolbar {
            // Number pads don't have a key for this, and the return key adds a line to longer text.
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Close Keyboard", systemImage: "keyboard.chevron.compact.down") {
                    isTyping = false
                }
            }
        }
    }
}

private struct CardFilterSectionView: View {
    let section: CardFilterSection
    @Binding var filters: CardFilters

    var body: some View {
        Section {
            ForEach(section.items, id: \.self) { item in
                control(for: item)
            }
        } header: {
            Text(section.title)
                .foregroundStyle(Color.primary)
        } footer: {
            if let footer = section.footer {
                Text(footer)
                    .foregroundStyle(Color.primary)
            }
        }
        .listRowBackground(CardFilterRowBackground())
    }

    @ViewBuilder
    private func control(for item: CardFilterItem) -> some View {
        switch item {
        case .color(let field): CardColorFilter(field: field, filter: $filters[field])
        case .choice(let field) where field.hasManyOptions:
            NavigationLink(value: CardFilterView.Destination.options(field)) {
                LabeledContent {
                    CardFilterSelectionSummary(field: field, filter: filters[field])
                } label: {
                    Text(field.title)
                }
            }
        case .choice(let field): CardChoiceFilter(field: field, filters: $filters)
        case .number(let field): CardNumberFilter(field: field, filter: $filters[field])
        case .text(let field): CardTextFilter(field: field, text: $filters[field])
        case .manaCost: CardManaCostFilter(filter: $filters.manaCost)
        case .devotion: CardDevotionFilter(filter: $filters.devotion)
        case .statComparison: CardStatComparisonFilter(comparison: $filters.statComparison)
        case .releaseDates:
            CardDateFilter(title: "From", date: $filters.earliestRelease)
            CardDateFilter(title: "Until", date: $filters.latestRelease)
        case .extras: Toggle("Include Extras", isOn: $filters.includesExtras)
        }
    }
}

#Preview {
    @Previewable @State var filters = CardFilters()
    @Previewable @State var isPresented = true
    Button("Filters") {
        isPresented = true
    }
    .cardFilterSheet(isPresented: $isPresented, filters: $filters)
}
