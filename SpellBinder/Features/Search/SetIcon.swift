import SwiftUI

/// A set's icon in the foreground style. Leaves its space empty until it loads.
struct SetIcon: View {
    /// The ones that have loaded, so that they don't flicker when a row comes back. Several sets can share one.
    private static var loadedIcons: [URL: SVGIcon] = [:]

    let set: ScryfallClient.CardSet

    @State private var icon: SVGIcon?

    init(set: ScryfallClient.CardSet) {
        self.set = set
        _icon = State(initialValue: Self.loadedIcons[set.iconSvgUri])
    }

    var body: some View {
        ZStack {
            if let icon {
                SVGIconView(icon: icon)
            }
        }
        .accessibilityHidden(true)
        .task {
            guard icon == nil, let loadedIcon = try? await ScryfallClient.icon(of: set) else { return }
            Self.loadedIcons[set.iconSvgUri] = loadedIcon
            icon = loadedIcon
        }
    }
}
