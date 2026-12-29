import SwiftUI

/// How many there are of something, next to its icon. Goes below the title of a row.
struct CountLabel: View {
    let count: Int
    /// What VoiceOver calls them.
    let name: LocalizedStringResource
    let image: Image

    var body: some View {
        HStack(spacing: 3) {
            image
                .imageScale(.small)
            Text(count, format: .number)
                .monospacedDigit()
        }
        .lineLimit(1)
        .accessibilityElement()
        .accessibilityLabel("\(name): \(count)")
    }
}

extension CountLabel {
    init(cardCount: Int) {
        self.init(count: cardCount, name: "Cards", image: Image(.card))
    }
}
