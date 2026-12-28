import SwiftUI

struct DecksView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView("No Decks Yet", systemImage: "square.stack")
                .navigationTitle("Decks")
        }
    }
}

#Preview {
    DecksView()
}
