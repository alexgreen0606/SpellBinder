import SwiftUI

/// Takes up the same space as `CardPrintingOptions` while the printing loads.
struct CardPrintingOptionsPlaceholder: View {
    var body: some View {
        ProgressView()
            // Two rows with a divider between them.
            .frame(maxWidth: .infinity, minHeight: 2 * FormRowStyle.height)
            .background(FormRowStyle.background, in: .rect(cornerRadius: FormRowStyle.cornerRadius))
    }
}

/// The finish and language of a printing. Each is only a choice if the printing comes in several.
///
/// Looks like a section of a grouped form, but can go where a real one can't, like next to a card.
/// Needs to be in a view that uses `glassPickerHost()`.
struct CardPrintingOptions: View {
    let card: ScryfallClient.CardResult
    @Binding var finish: CardFinish
    @Binding var language: CardLanguage

    /// The languages to choose from, once they've loaded.
    @State private var languages: [CardLanguage] = []
    @State private var didFailToLoadLanguages = false
    /// Changes to load the languages again.
    @State private var attempt = 0

    private struct LoadID: Hashable {
        let cardID: UUID
        let attempt: Int
    }

    var body: some View {
        VStack(spacing: 0) {
            row { finishField }
            Divider()
                .padding(.horizontal, FormRowStyle.inset)
            row { languageField }
        }
        .background(FormRowStyle.background, in: .rect(cornerRadius: FormRowStyle.cornerRadius))
        .font(.body)
        // Section headers dim the primary style.
        .foregroundStyle(Color.primary)
        .task(id: LoadID(cardID: card.id, attempt: attempt)) {
            await loadLanguages()
        }
    }

    /// Keeps the same height whether or not there's a control inside.
    private func row(@ViewBuilder content: () -> some View) -> some View {
        content()
            .padding(.horizontal, FormRowStyle.inset)
            .frame(maxWidth: .infinity, minHeight: FormRowStyle.height)
    }

    private var finishField: some View {
        field("Finish", systemImage: "paintbrush.pointed") {
            if card.finishes.count > 1 {
                GlassPicker(title: "Finish", selection: $finish, options: card.finishes) { finish in
                    String(localized: card.name(of: finish))
                }
            } else {
                staticValue(Text(card.name(of: finish)))
            }
        }
    }

    private var languageField: some View {
        field("Language", systemImage: "globe") {
            if languages.count > 1 {
                GlassPicker(title: "Language", selection: $language, options: languages, name: \.name)
            } else {
                staticValue(Text(language.name))
                if didFailToLoadLanguages {
                    Button("Reload Languages", systemImage: "arrow.clockwise") {
                        attempt += 1
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    private func field(
        _ title: LocalizedStringKey,
        systemImage: String,
        @ViewBuilder value: () -> some View
    ) -> some View {
        HStack(spacing: 8) {
            icon(systemImage)
                .accessibilityLabel(Text(title))
            Spacer(minLength: 0)
            value()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }

    /// Every icon takes up the same width, so what's next to them lines up.
    private func icon(_ systemImage: String) -> some View {
        Image(systemName: systemImage)
            .frame(minWidth: 24)
    }

    private func staticValue(_ text: Text) -> some View {
        text.foregroundStyle(.secondary)
    }

    private func loadLanguages() async {
        languages = []
        didFailToLoadLanguages = false
        do {
            // Waits in case the user is swiping through printings.
            try await Task.sleep(for: .milliseconds(500))
            let languages = try await ScryfallClient.languages(of: card)
            guard !Task.isCancelled else { return }
            self.languages = languages
        } catch {
            guard !Task.isCancelled else { return }
            didFailToLoadLanguages = true
        }
    }
}
