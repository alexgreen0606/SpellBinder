import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// A sheet for adding every card in a ManaBox export to the collection. Shows what it found before adding
/// anything.
struct ManaBoxImportView: View {
    /// An app that the file can be from.
    private enum Source: CaseIterable {
        case manaBox

        var name: LocalizedStringKey {
            switch self {
            case .manaBox: "ManaBox"
            }
        }
    }

    /// Where to put the binders, or `nil` for the top level of the collection.
    let destination: CollectionNode?

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(CardPrices.self) private var prices
    @State private var source = Source.manaBox
    @State private var importer = ManaBoxImporter()
    @State private var isChoosingFile = false
    @State private var fileURL: URL?

    /// The import, once it's ready and has anything to add.
    private var readyImport: ManaBoxImport? {
        guard case .ready(let manaBoxImport) = importer.phase, !manaBoxImport.places.isEmpty else {
            return nil
        }
        return manaBoxImport
    }

    private var isChoosingPhase: Bool {
        if case .choosingFile = importer.phase { true } else { false }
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
        .fileImporter(isPresented: $isChoosingFile, allowedContentTypes: [.commaSeparatedText]) { result in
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
        Picker("Import from", selection: $source) {
            ForEach(Source.allCases, id: \.self) { source in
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
        case .ready(let manaBoxImport):
            summary(of: manaBoxImport)
        }
    }

    private var instructions: some View {
        ContentUnavailableView {
            switch importer.fileProblem {
            case nil: Label("Choose a ManaBox Export", systemImage: "square.and.arrow.down")
            case .unreadable: Label("Couldn’t Open the File", systemImage: "exclamationmark.triangle")
            case .wrongFormat: Label("Not a ManaBox Export", systemImage: "exclamationmark.triangle")
            }
        } description: {
            Text("In ManaBox, export your collection from the menu at the top right of the Collection tab. Then choose the CSV file here.")
        } actions: {
            Button("Choose File") {
                isChoosingFile = true
            }
            .buttonStyle(.borderedProminent)
        }
    }

    private func summary(of manaBoxImport: ManaBoxImport) -> some View {
        Form {
            if manaBoxImport.places.isEmpty {
                Section {
                    Text("There are no cards to import in this file.")
                }
            } else {
                Section {
                    ForEach(manaBoxImport.places) { place in
                        placeRow(place)
                    }
                } header: {
                    Text("Cards to Import: \(manaBoxImport.cardCount)")
                } footer: {
                    Text("Importing the same cards again adds more copies of them.")
                }
            }
            if let counts = importer.export?.excludedCounts, !counts.isEmpty {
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
                    Text("Only real cards in binders are imported. Lists and decks can repeat them.")
                }
            }
            if !manaBoxImport.unknownEntries.isEmpty {
                Section("Not Found") {
                    ForEach(manaBoxImport.unknownEntries.indices, id: \.self) { index in
                        unknownEntryRow(manaBoxImport.unknownEntries[index])
                    }
                }
            }
        }
    }

    private func placeRow(_ place: ManaBoxImport.Place) -> some View {
        LabeledContent {
            Text(place.cardCount, format: .number)
        } label: {
            if let name = place.binderName {
                let binder = ManaBoxImport.binder(named: name, in: destination, context: modelContext)
                if let binder {
                    NodeLabel(node: binder)
                    Text("Adds to your existing binder")
                } else {
                    Label {
                        Text(name)
                    } icon: {
                        Image(systemName: CollectionKind.binder.systemImage)
                            .symbolVariant(.fill)
                            .foregroundStyle(NodeColor.blue.color)
                    }
                }
            } else {
                DestinationLabel(node: destination)
            }
        }
    }

    private func unknownEntryRow(_ entry: ManaBoxExport.Entry) -> some View {
        LabeledContent {
            Text(entry.quantity, format: .number)
        } label: {
            Text(entry.name)
            Text(verbatim: "\(entry.setCode.uppercased()) \(entry.collectorNumber)")
        }
    }

    private func add() {
        guard let readyImport else { return }
        prices.update(from: importer.loadedPrintings)
        readyImport.add(to: destination, in: modelContext)
        dismiss()
    }
}

private extension ManaBoxExport.Exclusion {
    var name: LocalizedStringKey {
        switch self {
        case .list: "Cards in Lists"
        case .deck: "Cards in Decks"
        case .proxy: "Proxies"
        case .missingQuantity: "Rows Without a Quantity"
        }
    }
}

#Preview {
    ManaBoxImportView(destination: nil)
        .modelContainer(for: CollectionNode.self, inMemory: true)
        .environment(CardPrices())
}
