import SwiftUI

/// Stands in for something that's still loading, with a light that keeps passing over it. Clip it to the shape of that.
///
/// The light is in the same place on screen for all of these, so it looks like it passes over them together. Stays still if
/// the user prefers less motion.
struct Shimmer: View {
    /// How long the light takes for the whole screen, and how wide it is.
    private static let duration = 1.4
    private static let lightWidth: CGFloat = 160
    /// Wider than any phone. The light just takes a moment longer to come back.
    private static let distance: CGFloat = 520

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Rectangle()
            .fill(.primary.opacity(0.09))
            .overlay {
                if !reduceMotion {
                    GeometryReader { geometry in
                        let frame = geometry.frame(in: .global)
                        TimelineView(.animation) { timeline in
                            light(at: timeline.date, in: frame)
                        }
                    }
                }
            }
            .accessibilityHidden(true)
    }

    private func light(at date: Date, in frame: CGRect) -> some View {
        let progress = date.timeIntervalSinceReferenceDate
            .truncatingRemainder(dividingBy: Self.duration) / Self.duration
        let start = progress * (Self.distance + Self.lightWidth) - Self.lightWidth
        let width = max(frame.width, 1)
        let color = Color.white.opacity(colorScheme == .dark ? 0.14 : 0.7)
        return LinearGradient(
            colors: [color.opacity(0), color, color.opacity(0)],
            startPoint: UnitPoint(x: (start - frame.minX) / width, y: 0.4),
            endPoint: UnitPoint(x: (start + Self.lightWidth - frame.minX) / width, y: 0.6)
        )
    }
}
