import CoreMotion
import SwiftUI

extension View {
    /// Tints a card's case like foil, unless the finish is the regular one. Has to be inside of the case's glass if it has any,
    /// or it would get blurred.
    ///
    /// The light on it stays still unless there's a `motion`, which is how much it moves, from 0 to 1. Don't use that in
    /// grids, because moving the light on every card makes them scroll slowly.
    func foilTint(_ finish: CardFinish, motion: Double? = nil) -> some View {
        background {
            ZStack {
                if finish != .regular {
                    FoilTint(isEtched: finish == .etched, motion: motion)
                        .transition(.opacity)
                }
            }
            .animation(.smooth, value: finish)
        }
    }
}

/// A see-through rainbow. If it moves, it does that when the user tilts the device, and sways a little on its own. Stays
/// still if the user prefers less motion.
private struct FoilTint: View {
    let isEtched: Bool
    let motion: Double?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let motion, !reduceMotion {
                MovingFoil(isEtched: isEtched, motion: motion)
            } else {
                FoilSurface(isEtched: isEtched, phase: 0)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Starts out looking like foil that's still, and moves more the larger `motion` gets.
private struct MovingFoil: View, Animatable {
    let isEtched: Bool
    var motion: Double

    nonisolated var animatableData: Double {
        get { motion }
        set { motion = newValue }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { timeline in
            FoilSurface(isEtched: isEtched, phase: motion * Self.phase(at: timeline.date))
        }
        .onAppear { DeviceTilt.shared.start() }
        .onDisappear { DeviceTilt.shared.stop() }
    }

    /// How far the light has moved.
    private static func phase(at date: Date) -> Double {
        0.1 * sin(date.timeIntervalSinceReferenceDate * 0.5) + DeviceTilt.shared.amount
    }
}

private struct FoilSurface: View {
    /// Where the light is while it's still.
    nonisolated private static let restingPhase = 0.3

    let isEtched: Bool
    /// How far the light has moved from there.
    let phase: Double

    var body: some View {
        GradedCardShape()
            // The shader replaces the color, but the default one is special inside of glass.
            .fill(.white)
            .visualEffect { [isEtched, phase] content, proxy in
                content.colorEffect(
                    ShaderLibrary.foilGlass(
                        .float2(proxy.size),
                        .float(Self.restingPhase + phase),
                        .float(isEtched ? 1 : 0)
                    )
                )
            }
    }
}

/// How the user holds the device. Only measures that while there's something to use it for.
private final class DeviceTilt {
    static let shared = DeviceTilt()

    private let manager = CMMotionManager()
    /// How many views use it.
    private var useCount = 0

    /// How far the device is turned to the side and tipped back, as a single distance for the light to move by. 0 if the
    /// device can't measure it, like a simulator.
    var amount: Double {
        guard let gravity = manager.deviceMotion?.gravity else { return 0 }
        // `z` barely changes while the device lies flat, and `y` barely does while it's upright.
        return 0.8 * gravity.x + 0.5 * (gravity.z - gravity.y)
    }

    func start() {
        useCount += 1
        guard useCount == 1, manager.isDeviceMotionAvailable else { return }
        manager.deviceMotionUpdateInterval = 1 / 30
        manager.startDeviceMotionUpdates()
    }

    func stop() {
        useCount -= 1
        if useCount == 0 {
            manager.stopDeviceMotionUpdates()
        }
    }
}
