import SwiftUI

/// The large, rounded title in the toolbar of a page. Sheets have the usual small one instead.
struct PageTitle: View {
    private let title: String

    init(_ title: String) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.system(size: 28, weight: .bold, design: .rounded))
            // There's only room for one line, so a long title shrinks.
            .lineLimit(1)
            .minimumScaleFactor(0.5)
            .accessibilityAddTraits(.isHeader)
    }
}
