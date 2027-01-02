import SwiftUI

/// Stands in for something that's still loading, with a light that keeps passing over it. Clip it to the shape of that.
///
/// The light is in the same place on screen for all of these, so it looks like it passes over them together. Stays still if
/// the user prefers less motion.
struct Shimmer: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    /// Not right away, because a light for every card that quickly scrolls by, or is about to load, makes scrolling less smooth.
    @State private var hasLight = false

    var body: some View {
        Rectangle()
            .fill(.primary.opacity(0.09))
            .overlay {
                if hasLight, !reduceMotion {
                    ShimmerLight(opacity: colorScheme == .dark ? 0.14 : 0.7)
                }
            }
            .accessibilityHidden(true)
            .task {
                try? await Task.sleep(for: .milliseconds(150))
                if !Task.isCancelled {
                    hasLight = true
                }
            }
    }
}

/// Moves without the app having to do anything for it. There can be a whole grid of these, and updating all of them for every
/// frame would make scrolling less smooth.
private struct ShimmerLight: UIViewRepresentable {
    let opacity: CGFloat

    func makeUIView(context: Context) -> ShimmerLightView {
        ShimmerLightView()
    }

    func updateUIView(_ view: ShimmerLightView, context: Context) {
        view.lightOpacity = opacity
    }
}

private final class ShimmerLightView: UIView {
    /// How long the light takes for the whole screen, and how wide it is.
    private static let duration = 1.4
    private static let lightWidth: CGFloat = 160
    /// Wider than any phone. The light just takes a moment longer to come back.
    private static let distance: CGFloat = 520

    var lightOpacity: CGFloat = 0 {
        didSet {
            guard lightOpacity != oldValue else { return }
            let color = UIColor.white
            gradientLayer?.colors = [0, lightOpacity, 0].map { color.withAlphaComponent($0).cgColor }
        }
    }

    /// Where the view was when the animation started, which depends on that.
    private var animatedFrame: CGRect?

    override class var layerClass: AnyClass { CAGradientLayer.self }

    private var gradientLayer: CAGradientLayer? { layer as? CAGradientLayer }

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .clear
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // The animation is gone if the view was off screen.
        animatedFrame = nil
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        animateLight()
    }

    private func animateLight() {
        guard window != nil, bounds.width > 0 else { return }
        let frame = convert(bounds, to: nil)
        // Only the sides matter, and not where it has scrolled to.
        guard animatedFrame?.minX != frame.minX || animatedFrame?.width != frame.width else { return }
        animatedFrame = frame

        let animation = CAAnimationGroup()
        animation.animations = [
            pointAnimation("startPoint", offset: 0, y: 0.4, in: frame),
            pointAnimation("endPoint", offset: Self.lightWidth, y: 0.6, in: frame),
        ]
        animation.duration = Self.duration
        animation.repeatCount = .infinity
        // Every light started at the same time, no matter when its view appeared.
        let now = layer.convertTime(CACurrentMediaTime(), from: nil)
        animation.beginTime = now - CACurrentMediaTime().truncatingRemainder(dividingBy: Self.duration)
        // Keeps it while the app is in the background.
        animation.isRemovedOnCompletion = false
        layer.add(animation, forKey: "light")
    }

    private func pointAnimation(_ keyPath: String, offset: CGFloat, y: CGFloat, in frame: CGRect) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: keyPath)
        let positions = [-Self.lightWidth, Self.distance].map { start in
            CGPoint(x: (start + offset - frame.minX) / frame.width, y: y)
        }
        animation.fromValue = positions[0]
        animation.toValue = positions[1]
        animation.duration = Self.duration
        return animation
    }
}
