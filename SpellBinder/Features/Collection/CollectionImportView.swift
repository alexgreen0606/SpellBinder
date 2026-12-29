import SwiftData
import SwiftUI

/// A sheet for adding everything in a file from SpellBinder or ManaBox to the collection or the lists. Shows what it found
/// before adding anything, and opens the new group or list with it afterward.
struct CollectionImportView: View {
    /// Where to put the new group or list.
    let destination: CardPlace

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(CardPrices.self) private var prices
    @Environment(CollectionNavigator.self) private var navigator
    @State private var importer: CollectionImporter
    @State private var isChoosingFile = false
    @State private var fileURL: URL?

    init(destination: CardPlace) {
        self.destination = destination
        _importer = State(initialValue: CollectionImporter(source: .spellBinder, library: destination.library))
    }

    /// The import, once it's ready and has anything to add.
    private var readyImport: CollectionImport? {
        guard case .ready(let collectionImport) = importer.phase, !collectionImport.isEmpty else {
            return nil
        }
        return collectionImport
    }

    private var isChoosingPhase: Bool {
        if case .choosingFile = importer.phase { true } else { false }
    }

    /// Starts over when it changes. Using a new importer means that one that's still loading can't interfere.
    private var source: Binding<CollectionImporter.Source> {
        Binding {
            importer.source
        } set: { source in
            guard source != importer.source else { return }
            fileURL = nil
            importer = CollectionImporter(source: source, library: destination.library)
        }
    }

    var body: some View {
        NavigationStack {
            content
                .safeAreaBar(edge: .top) {
                    sourcePicker
                }
                .navigationTitle("Import")
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) {
                            dismiss()
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(role: .confirm, action: add)
                            .disabled(readyImport == nil)
                    }
                }
        }
        .softToolbars()
        .interactiveDismissDisabled(!isChoosingPhase)
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [importer.source.fileType]) { result in
            fileURL = try? result.get()
        }
        // Stops if the sheet closes.
        .task(id: fileURL) {
            guard let fileURL else { return }
            await importer.load(fileURL)
            // Otherwise choosing the same file again would do nothing.
            if !Task.isCancelled {
                self.fileURL = nil
            }
        }
    }

    private var sourcePicker: some View {
        Picker("Import from", selection: source) {
            ForEach(CollectionImporter.Source.allCases, id: \.self) { source in
                Text(source.name)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var content: some View {
        switch importer.phase {
        case .choosingFile:
            instructions
        case .loading:
            ProgressView(value: importer.progress) {
                Text("Looking Up Cards")
            }
            .padding(.horizontal, 40)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed:
            LoadFailedView {
                await importer.loadPrintings()
            }
        case .ready(let collectionImport):
            summary(of: collectionImport)
        }
    }

    private var instructions: some View {
        ContentUnavailableView {
            switch importer.fileProblem {
            case nil:
                Label("Choose a \(importer.source.name) Export", systemImage: "square.and.arrow.down")
            case .unreadable:
                Label("Couldn’t Open the File", systemImage: "exclamationmark.triangle")
            case .wrongFormat:
                Label("Not a \(importer.source.name) Export", systemImage: "exclamationmark.triangle")
            case .newerVersion:
                Label("Update SpellBinder", systemImage: "exclamationmark.triangle")
            }
        } description: {
            if importer.fileProblem == .newerVersion {
                Text("This file is from a newer version of SpellBinder.")
            } else {
                switch importer.source {
                case .spellBinder:
                    Text("In SpellBinder, open what you want to export, then choose Export from the menu at the top right. Then choose the JSON file here.")
                case .manaBox:
                    Text("In ManaBox, export your collection from the menu at the top right of the Collection tab. Then choose the CSV file here.")
                }
            }
        } actions: {
            Button("Choose File") {
                isChoosingFile = true
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func summary(of collectionImport: CollectionImport) -> some View {
        Form {
            if collectionImport.isEmpty {
                Section {
                    Text("There are no cards to import in this file.")
                }
            } else {
                let root = collectionImport.root
                Section {
                    LabeledContent {
                        Text(root.cardCount, format: .number)
                    } label: {
                        nodeLabel(root)
                        Text("In \(destination.name)")
                    }
                } header: {
                    Text("New \(destination.library.importKind.name)")
                } footer: {
                    Text("Importing the same cards again adds more copies of them.")
                }
                if !root.children.isEmpty {
                    contents(of: root)
                }
            }
            excludedCards
            if !collectionImport.unknownCards.isEmpty {
                Section("Not Found") {
                    ForEach(collectionImport.unknownCards.indices, id: \.self) { index in
                        unknownCardRow(collectionImport.unknownCards[index])
                    }
                }
            }
        }
    }

    private func contents(of root: CollectionImport.Node) -> some View {
        Section("Contents") {
            // Several can have the same name.
            ForEach(root.children.indices, id: \.self) { index in
                LabeledContent {
                    Text(root.children[index].cardCount, format: .number)
                } label: {
                    nodeLabel(root.children[index])
                }
            }
            if !root.cards.isEmpty {
                LabeledContent {
                    Text(root.cards.reduce(0) { $0 + $1.quantity }, format: .number)
                } label: {
                    Label("Other Cards", image: .card)
                }
            }
        }
    }

    @ViewBuilder
    private var excludedCards: some View {
        let counts = importer.excludedCounts
        if !counts.isEmpty {
            Section {
                ForEach(ManaBoxExport.Exclusion.allCases, id: \.self) { exclusion in
                    if let count = counts[exclusion] {
                        LabeledContent(exclusion.name) {
                            Text(count, format: .number)
                        }
                    }
                }
            } header: {
                Text("Skipped")
            } footer: {
                switch destination.library {
                case .collection:
                    Text("Only real cards in binders are imported. Lists and decks can repeat them.")
                case .lists:
                    Text("Only real cards in lists are imported. Import your binders from the Collection tab instead.")
                }
            }
        }
    }

    private func nodeLabel(_ node: CollectionImport.Node) -> some View {
        Label {
            Text(node.name)
        } icon: {
            Image(systemName: CollectionKind(rawValue: node.kindName)?.systemImage ?? "questionmark.folder")
                .symbolVariant(.fill)
                .foregroundStyle(node.color.color)
        }
    }

    private func unknownCardRow(_ card: CollectionArchive.Card) -> some View {
        LabeledContent {
            Text(card.quantity, format: .number)
        } label: {
            Text(card.name)
            Text(verbatim: "\(card.setCode.uppercased()) \(card.collectorNumber)")
        }
    }

    private func add() {
        guard let readyImport else { return }
        prices.update(from: importer.loadedPrintings)
        let node = readyImport.add(to: destination, in: modelContext)
        navigator.open(node)
        dismiss()
    }
}

private extension CollectionImporter.Source {
    /// The app's name, which is the same in every language.
    var name: String {
        switch self {
        case .spellBinder: "SpellBinder"
        case .manaBox: "ManaBox"
        }
    }
}

private extension ManaBoxExport.Exclusion {
    var name: LocalizedStringKey {
        switch self {
        case .binder: "Cards in Binders"
        case .list: "Cards in Lists"
        case .deck: "Cards in Decks"
        case .proxy: "Proxies"
        case .missingQuantity: "Rows Without a Quantity"
        }
    }
}

#Preview {
    CollectionImportView(destination: CardPlace(topLevelOf: .collection))
        .modelContainer(for: CollectionNode.self, inMemory: true)
        .environment(CardPrices())
        .environment(CollectionNavigator())
}
