import SwiftUI
import UniformTypeIdentifiers

/// A file with everything in one place, ready to be saved.
struct CollectionExport {
    let archive: CollectionArchive
    /// Named after the place, because an import is named after its file.
    let fileName: String

    /// `nodes` and `cards` are the ones directly at `place`.
    init(
        of place: CardPlace,
        nodes: [CollectionNode],
        cards: [CollectionCard],
        sorting: CardSorting,
        grouping: CardGrouping
    ) {
        let root = CollectionArchive.Node(
            name: place.name,
            kindName: place.node?.kindName ?? place.library.importKind.rawValue,
            colorName: place.node?.colorName ?? NodeColor.blue.rawValue,
            cardSortingName: sorting.rawValue,
            cardGroupingName: grouping.rawValue,
            children: nodes.inManualOrder().map { CollectionArchive.Node($0) },
            cards: cards.map { CollectionArchive.Card($0) }
        )
        archive = CollectionArchive(root: root, from: place.library)
        // These can't be in the name of a file.
        let name = place.name.components(separatedBy: CharacterSet(charactersIn: "/:")).joined(separator: "-")
        // The extension keeps a period in the name from being mistaken for one.
        fileName = "\(name).json"
    }
}

extension View {
    /// Asks where to save a file. Set `export` right before presenting this.
    func collectionExporter(_ export: CollectionExport?, isPresented: Binding<Bool>) -> some View {
        modifier(CollectionExporter(export: export, isPresented: isPresented))
    }
}

private struct CollectionExporter: ViewModifier {
    let export: CollectionExport?
    @Binding var isPresented: Bool

    @State private var hasFailed = false

    func body(content: Content) -> some View {
        content
            .fileExporter(
                isPresented: $isPresented,
                item: export?.archive,
                contentTypes: [.json],
                defaultFilename: export?.fileName
            ) { result in
                if case .failure = result {
                    hasFailed = true
                }
            }
            .alert("Couldn’t Save the File", isPresented: $hasFailed) {
            } message: {
                Text("Try again, or choose another place to save it.")
            }
    }
}
