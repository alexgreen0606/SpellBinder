import SwiftUI

struct CollectionView: View {
    @State private var isAdding = false
    @Namespace private var namespace

    var body: some View {
        NavigationStack {
            ContentUnavailableView("No Cards Yet", systemImage: "books.vertical")
                .navigationTitle("Collection")
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Add to Collection", systemImage: "plus") {
                            isAdding = true
                        }
                    }
                }
        }
        .sheet(isPresented: $isAdding) {
            AddToCollectionView()
        }
    }
}

#Preview {
    CollectionView()
}
