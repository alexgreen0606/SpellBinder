import SwiftUI

extension View {
    /// Lets the user change `filters` in a glass panel over the lower part of the screen, which zooms out of the view with
    /// `sourceID`. They only change once it closes, however the user closes it. Only has the filters that `scope` allows.
    func cardFilterSheet(
        isPresented: Binding<Bool>,
        filters: Binding<CardFilters>,
        scope: CardFilterScope = .everything,
        zoomingFrom sourceID: String,
        in namespace: Namespace.ID
    ) -> some View {
        sheet(isPresented: isPresented) {
            CardFilterView(filters: filters, scope: scope)
                .environment(\.cardFilterScope, scope)
                .navigationTransition(.zoom(sourceID: sourceID, in: namespace))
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
    let scope: CardFilterScope

    @State private var draft: CardFilters
    @State private var path: [Destination] = []
    @State private var showsAdvancedPages: Bool

    init(filters: Binding<CardFilters>, scope: CardFilterScope) {
        _filters = filters
        self.scope = scope
        _draft = State(initialValue: filters.wrappedValue)
        // Otherwise the user wouldn't see what's already filtered by.
        _showsAdvancedPages = State(
            initialValue: filters.wrappedValue.activeCount(onAdvancedPagesIn: scope) > 0
        )
    }

    var body: some View {
        NavigationStack(path: $path) {
            overview
                .cardFilterPage(title: "Filters")
                .toolbar {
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
                        CardFilterPageView(page: page, filters: $draft, scope: scope)
                            .cardFilterPage(title: page.title)
                    case .options(let field):
                        CardFilterOptionList(field: field, filters: $draft)
                            .cardFilterPage(title: field.title)
                    }
                }
        }
        .softToolbars()
        .cardFilterPanelSize(minimumTypingHeight: minimumTypingHeight)
        .presentationDragIndicator(.visible)
        .sensoryFeedback(.selection, trigger: draft.withoutTypedValues)
        .onDisappear(perform: apply)
    }

    /// Leaves room for a text field and the button below it, or for a few of the options that were searched for.
    private var minimumTypingHeight: CGFloat {
        if case .options = path.last { 340 } else { 180 }
    }

    private var overview: some View {
        Form {
            ForEach(Self.commonSections, id: \.self) { section in
                CardFilterSectionView(section: section, filters: $draft)
            }
            links(to: CardFilterPage.pages(in: scope, isAdvanced: false))
            CardFilterAdvancedHeader(
                isExpanded: $showsAdvancedPages,
                activeCount: draft.activeCount(onAdvancedPagesIn: scope)
            )
            if showsAdvancedPages {
                links(to: CardFilterPage.pages(in: scope, isAdvanced: true))
            }
        }
    }

    private func links(to pages: [CardFilterPage]) -> some View {
        Section {
            ForEach(pages, id: \.self) { page in
                NavigationLink(value: Destination.page(page)) {
                    let count = draft.activeCount(on: page, in: scope)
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

    private func apply() {
        if filters != draft {
            filters = draft
        }
    }
}

private extension View {
    /// Lets the panel's glass show through the page.
    func cardFilterPage(title: LocalizedStringResource) -> some View {
        scrollContentBackground(.hidden)
            .containerBackground(.clear, for: .navigation)
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(Text(title))
            .toolbarTitleDisplayMode(.inline)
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

private extension CardFilters {
    func activeCount(on page: CardFilterPage, in scope: CardFilterScope) -> Int {
        activeCount(in: page.sections(in: scope) + page.advancedSections(in: scope))
    }

    /// Leaves out the ones that are advanced, but on one of the other pages.
    func activeCount(onAdvancedPagesIn scope: CardFilterScope) -> Int {
        activeCount(in: CardFilterPage.pages(in: scope, isAdvanced: true).flatMap { page in
            page.sections(in: scope) + page.advancedSections(in: scope)
        })
    }
}

/// Shows or hides the filters below it that aren't needed as often. Says how many of them do something, because they can be
/// hidden.
private struct CardFilterAdvancedHeader: View {
    @Binding var isExpanded: Bool
    let activeCount: Int

    var body: some View {
        Section {
            Button {
                withAnimation {
                    isExpanded.toggle()
                }
            } label: {
                CollapsibleHeaderLabel(
                    name: String(localized: "Advanced"),
                    count: activeCount > 0 ? Text(activeCount, format: .number) : nil,
                    isExpanded: isExpanded
                )
            }
            .buttonStyle(.plain)
            .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
            .accessibilityAddTraits(.isHeader)
            .sensoryFeedback(.selection, trigger: isExpanded)
            .listRowInsets(.vertical, 0)
        }
        // Isn't a filter itself.
        .listRowBackground(Color.clear)
        .listSectionSpacing(0)
    }
}

private struct CardFilterPageView: View {
    let page: CardFilterPage
    @Binding var filters: CardFilters
    let scope: CardFilterScope

    @FocusState private var isTyping: Bool
    @State private var showsAdvanced: Bool

    init(page: CardFilterPage, filters: Binding<CardFilters>, scope: CardFilterScope) {
        self.page = page
        _filters = filters
        self.scope = scope
        _showsAdvanced = State(
            initialValue: filters.wrappedValue.activeCount(in: page.advancedSections(in: scope)) > 0
        )
    }

    var body: some View {
        let advancedSections = page.advancedSections(in: scope)
        Form {
            sections(page.sections(in: scope))
            if !advancedSections.isEmpty {
                CardFilterAdvancedHeader(
                    isExpanded: $showsAdvanced,
                    activeCount: filters.activeCount(in: advancedSections)
                )
                if showsAdvanced {
                    sections(advancedSections)
                }
            }
        }
        .environment(\.cardFilterFocus, $isTyping)
        // A bar made for this, like `safeAreaBar`, would blur the filters behind it.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isTyping {
                closeKeyboardButton
            }
        }
    }

    private func sections(_ sections: [CardFilterSection]) -> some View {
        ForEach(sections, id: \.self) { section in
            CardFilterSectionView(section: section, filters: $filters)
        }
    }

    /// Number pads don't have a key for this, and the return key adds a line to longer text.
    private var closeKeyboardButton: some View {
        Button {
            isTyping = false
        } label: {
            Image(systemName: "checkmark")
                .imageScale(.large)
                .fontWeight(.semibold)
                .fontDesign(.rounded)
                .frame(width: 32, height: 32)
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .accessibilityLabel("Close Keyboard")
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(8)
        .padding(.top, 16)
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
    @Previewable @Namespace var namespace
    Button("Filters") {
        isPresented = true
    }
    .matchedTransitionSource(id: "filters", in: namespace)
    .cardFilterSheet(isPresented: $isPresented, filters: $filters, zoomingFrom: "filters", in: namespace)
}
