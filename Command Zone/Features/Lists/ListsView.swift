import SwiftUI

struct ListsView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView("No Lists Yet", systemImage: "rectangle.grid.3x2")
                .navigationTitle("Lists")
        }
    }
}

#Preview {
    ListsView()
}
