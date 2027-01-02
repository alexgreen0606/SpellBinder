import SwiftUI

/// Mana symbols that can be turned on and off, and what the selected ones mean.
struct CardColorFilter: View {
    let field: CardFilters.ColorField
    @Binding var filter: CardFilters.ColorFilter

    var body: some View {
        HStack(spacing: 0) {
            ForEach(CardFilters.ColorFilter.codes, id: \.self) { code in
                let isSelected = filter.colors.contains(code)

                Button {
                    filter.toggle(code, in: field)
                } label: {
                    ManaSymbolImage(code: code, size: 32)
                        // Nothing is dimmed if every color is fine.
                        .opacity(isSelected || filter.colors.isEmpty ? 1 : 0.3)
                        .padding(4)
                        .overlay {
                            Circle()
                                .strokeBorder(.tint, lineWidth: 2.5)
                                .opacity(isSelected ? 1 : 0)
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(ManaSymbol.name(code: code))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .animation(.easeOut(duration: 0.15), value: filter)

        Picker("Match", selection: $filter.match) {
            ForEach(CardFilters.ColorFilter.Match.allCases, id: \.self) { match in
                Text(match.name)
            }
        }
        // It would go back to the usual one, because there's nothing to match.
        .disabled(filter.colors.isEmpty)
    }
}

private struct ManaSymbolImage: View {
    let code: String
    let size: CGFloat

    var body: some View {
        if let image = ManaSymbol.image(code: code, height: size) {
            Image(uiImage: image)
        }
    }
}

/// Bubbles for a field's options. Tapping one includes it, then excludes it.
struct CardChoiceFilter: View {
    let field: CardFilters.ChoiceField
    @Binding var filters: CardFilters

    @Environment(\.cardFilterScope) private var scope

    var body: some View {
        FlowLayout(spacing: 8) {
            ForEach(scope.options(of: field)) { option in
                chip(for: option)
            }
        }
        .padding(.vertical, 4)
        .animation(.easeOut(duration: 0.15), value: filters[field])

        if field.canMatchAnyOrAll {
            CardChoiceMatchPicker(field: field, filters: $filters)
        }
    }

    private func chip(for option: CardFilterOption) -> some View {
        let state = filters[field].states[option.value]
        let background: AnyShapeStyle = switch state {
        case .included: AnyShapeStyle(.tint)
        case .excluded: AnyShapeStyle(.red.opacity(0.2))
        case nil: AnyShapeStyle(.primary.opacity(0.08))
        }
        let foreground: Color = switch state {
        case .included: .white
        case .excluded: .red
        case nil: .primary
        }
        return Button {
            filters[field].advance(option.value)
        } label: {
            // Keeps its size, so that the others stay where they are.
            Text(option.name)
                .strikethrough(state == .excluded)
                .font(.subheadline)
                .foregroundStyle(foreground)
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .frame(minHeight: 36)
                .background(background, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .cardFilterState(state)
    }
}

extension View {
    /// Tells VoiceOver whether an option is included or excluded.
    func cardFilterState(_ state: CardFilters.ChoiceFilter.State?) -> some View {
        accessibilityAddTraits(state == .included ? .isSelected : [])
            .accessibilityValue(state == .excluded ? Text("Excluded") : Text(verbatim: ""))
    }
}

struct CardChoiceMatchPicker: View {
    let field: CardFilters.ChoiceField
    @Binding var filters: CardFilters

    var body: some View {
        Picker("Match", selection: needsAll) {
            Text("All of These").tag(true)
            Text("Any of These").tag(false)
        }
    }

    private var needsAll: Binding<Bool> {
        Binding {
            filters.needsAll(field)
        } set: { needsAll in
            filters[field].needsAll = needsAll
        }
    }
}

/// What's selected for a field whose options are on a page of their own.
struct CardFilterSelectionSummary: View {
    let field: CardFilters.ChoiceField
    let filter: CardFilters.ChoiceFilter

    var body: some View {
        Text(names.isEmpty ? String(localized: "Any") : names.formatted(.list(type: .and, width: .narrow)))
            .lineLimit(1)
    }

    private var names: [String] {
        let options = field.loadedOptions ?? []
        return filter.states.map { value, state in
            let name = options.first { $0.value == value }?.name ?? value
            return state == .included ? name : String(localized: "not \(name)")
        }
        .sorted()
    }
}

/// Text fields for the lowest and highest number.
struct CardNumberFilter: View {
    let field: CardFilters.NumberField
    @Binding var filter: CardFilters.NumberFilter

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                textField("Min", text: $filter.minimum)
                Text(verbatim: "–")
                    .accessibilityHidden(true)
                textField("Max", text: $filter.maximum)
            }
        } label: {
            Text(field.title)
        }
    }

    private func textField(_ prompt: LocalizedStringKey, text: Binding<String>) -> some View {
        // The usual color of a prompt is too faint on glass.
        TextField(prompt, text: text, prompt: Text(prompt).foregroundStyle(Color.secondary))
            .modifier(CardFilterFocus())
            .keyboardType(field.allowsFractions ? .decimalPad : .numberPad)
            .multilineTextAlignment(.center)
            // The styles without “Color” are dimmed on this side of a row.
            .foregroundStyle(Color.primary)
            .frame(width: 68, height: 36)
            .background(Color.primary.opacity(0.08), in: .capsule)
            .accessibilityLabel(Text("\(Text(field.title)), \(Text(prompt))"))
    }
}

/// Lets the filter page close the keyboard of a text field.
private struct CardFilterFocus: ViewModifier {
    @Environment(\.cardFilterFocus) private var focus
    @FocusState private var isFocused: Bool

    func body(content: Content) -> some View {
        content.focused(focus ?? $isFocused)
    }
}

struct CardTextFilter: View {
    let field: CardFilters.TextField
    @Binding var text: String

    var body: some View {
        TextField(text: $text, prompt: Text(field.prompt).foregroundStyle(Color.secondary), axis: .vertical) {
            Text(field.prompt)
        }
        .modifier(CardFilterFocus())
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
    }
}

/// Shows the cost so far, above symbols to add to it.
struct CardManaCostFilter: View {
    @Binding var filter: CardFilters.ManaCostFilter

    var body: some View {
        HStack {
            if filter.isEmpty {
                Text("Any Cost")
                    .foregroundStyle(.secondary)
            } else {
                SymbolText(filter.text, style: .titleCost)
            }
            Spacer()
            Button("Delete Last Symbol", systemImage: "delete.backward") {
                filter.removeLast()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .disabled(filter.isEmpty)
        }

        ScrollView(.horizontal) {
            HStack(spacing: 4) {
                // Adds up to a larger number.
                symbolButton("1") {
                    filter.genericMana += 1
                }
                ForEach(CardFilters.ManaCostFilter.symbols, id: \.self) { code in
                    symbolButton(code) {
                        filter.symbols.append(code)
                    }
                }
            }
            .padding(.horizontal, FormRowStyle.inset)
        }
        .scrollIndicators(.hidden)
        .listRowInsets(.horizontal, 0)

        Picker("Match", selection: $filter.match) {
            ForEach(CardFilters.ManaCostFilter.Match.allCases, id: \.self) { match in
                Text(match.name)
            }
        }
    }

    private func symbolButton(_ code: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ManaSymbolImage(code: code, size: 30)
                .frame(minWidth: 40, minHeight: 44)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ManaSymbol.name(code: code))
    }
}

struct CardDevotionFilter: View {
    @Binding var filter: CardFilters.DevotionFilter

    var body: some View {
        Picker("To", selection: $filter.symbol) {
            Text("Any").tag(String?.none)
            ForEach(CardFilters.ManaCostFilter.devotionSymbols, id: \.self) { code in
                Text(ManaSymbol.name(code: code)).tag(Optional(code))
            }
        }
        if filter.symbol != nil {
            Stepper("At Least \(filter.count)", value: $filter.count, in: CardFilters.DevotionFilter.range)
        }
    }
}

struct CardStatComparisonFilter: View {
    private typealias Comparison = CardFilters.StatComparison

    @Binding var comparison: CardFilters.StatComparison?

    var body: some View {
        Toggle("Compare Two Stats", isOn: isOn)
        if let current = comparison {
            picker("First", selection: value(\.first, of: current), options: Comparison.Stat.allCases, name: \.name)
            picker("Is", selection: value(\.relation, of: current), options: Comparison.Relation.allCases, name: \.name)
            picker("Second", selection: value(\.second, of: current), options: Comparison.Stat.allCases, name: \.name)
        }
    }

    private var isOn: Binding<Bool> {
        Binding {
            comparison != nil
        } set: { isOn in
            withAnimation {
                comparison = isOn ? Comparison() : nil
            }
        }
    }

    private func value<Value>(
        _ keyPath: WritableKeyPath<CardFilters.StatComparison, Value>,
        of current: CardFilters.StatComparison
    ) -> Binding<Value> {
        Binding {
            (comparison ?? current)[keyPath: keyPath]
        } set: { value in
            comparison?[keyPath: keyPath] = value
        }
    }

    private func picker<Value: Hashable>(
        _ title: LocalizedStringKey,
        selection: Binding<Value>,
        options: [Value],
        name: @escaping (Value) -> LocalizedStringResource
    ) -> some View {
        Picker(title, selection: selection) {
            ForEach(options, id: \.self) { option in
                Text(name(option))
            }
        }
    }
}

/// A day that can be left out.
struct CardDateFilter: View {
    let title: LocalizedStringKey
    @Binding var date: Date?

    var body: some View {
        LabeledContent(title) {
            if let currentDate = date {
                HStack(spacing: 8) {
                    DatePicker(
                        title,
                        selection: Binding { date ?? currentDate } set: { date = $0 },
                        displayedComponents: .date
                    )
                    .labelsHidden()
                    Button("Remove Date", systemImage: "xmark.circle.fill") {
                        date = nil
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                }
            } else {
                Button("Any Date") {
                    date = .now
                }
                .buttonStyle(.borderless)
            }
        }
    }
}

/// Puts views next to each other, and continues on the next line when there's no more room.
private struct FlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = frames(of: subviews, in: proposal.width ?? .infinity)
        return CGSize(
            width: proposal.width ?? frames.map(\.maxX).max() ?? 0,
            height: frames.map(\.maxY).max() ?? 0
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(of: subviews, in: bounds.width)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func frames(of subviews: Subviews, in width: CGFloat) -> [CGRect] {
        var origin = CGPoint.zero
        var lineHeight: CGFloat = 0
        return subviews.map { subview in
            let size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if origin.x > 0, origin.x + size.width > width {
                origin = CGPoint(x: 0, y: origin.y + lineHeight + spacing)
                lineHeight = 0
            }
            defer {
                origin.x += size.width + spacing
                lineHeight = max(lineHeight, size.height)
            }
            return CGRect(origin: origin, size: size)
        }
    }
}
