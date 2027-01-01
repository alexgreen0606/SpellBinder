import SwiftData
import SwiftUI

/// A sheet for adding many cards at once to the collection or the lists, from photos and videos or from a file.
struct CollectionImportView: View {
    private enum Source: Hashable {
        case cameraRoll
        case file(CollectionImporter.Source)

        static let all = [cameraRoll] + CollectionImporter.Source.allCases.map(file)
    }

    /// Where to put the cards, or the new group or list from a file.
    let destination: CardPlace

    @State private var source = Source.cameraRoll
    /// Here so that it's still the same one after looking at another source.
    @State private var scanner: MediaScanner

    init(destination: CardPlace) {
        self.destination = destination
        _scanner = State(initialValue: MediaScanner(destination: destination))
    }

    /// Whether there are scanned cards, or could be soon. Selecting another source would leave them behind.
    private var hasScan: Bool { scanner.isScanning || !scanner.cards.isEmpty }

    var body: some View {
        NavigationStack {
            content
                .safeAreaBar(edge: .top) {
                    if !hasScan {
                        sourcePicker
                    }
                }
                .navigationTitle("Import")
                .toolbarTitleDisplayMode(.inline)
        }
        .softToolbars()
        .interactiveDismissDisabled()
        .sensoryFeedback(.selection, trigger: source)
    }

    private var sourcePicker: some View {
        Picker("Import from", selection: $source) {
            ForEach(Source.all, id: \.self) { source in
                switch source {
                case .cameraRoll: Text("Camera Roll")
                case .file(let app): Text(app.name)
                }
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    @ViewBuilder
    private var content: some View {
        switch source {
        case .cameraRoll:
            MediaScanView(scanner: scanner)
        case .file(let app):
            FileImportView(source: app, destination: destination)
                // Starts over for the other app.
                .id(app)
        }
    }
}

#Preview {
    CollectionImportView(destination: CardPlace(topLevelOf: .collection))
        .modelContainer(for: CollectionNode.self, inMemory: true)
        .environment(CardPrices())
        .environment(CollectionNavigator())
}
