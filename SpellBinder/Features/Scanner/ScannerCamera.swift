import SwiftUI

/// What the camera sees over the whole screen, with controls at the bottom. Has to be in a `NavigationStack`, because it puts
/// the button for the flash in the toolbar.
struct ScannerCamera<Controls: View>: View {
    let scanner: CardScanner
    /// Also there if the camera can't be used.
    @ViewBuilder let controls: Controls

    @Environment(\.openURL) private var openURL
    @State private var motion = CardMotion()

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                VStack(spacing: 0) {
                    status
                    controls
                }
            }
            .background(.black)
            // Also makes the status bar white.
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                if scanner.phase == .scanning, scanner.hasFlash {
                    ToolbarItem(placement: .topBarTrailing) {
                        flashButton
                    }
                }
            }
    }

    private var flashButton: some View {
        Button("Flash", systemImage: scanner.isFlashOn ? "bolt.fill" : "bolt.slash") {
            scanner.isFlashOn.toggle()
        }
        .tint(scanner.isFlashOn ? .yellow : nil)
        .contentTransition(.symbolEffect(.replace))
        .accessibilityValue(scanner.isFlashOn ? "On" : "Off")
    }

    /// Why a card isn't recognized.
    @ViewBuilder
    private var status: some View {
        let text: LocalizedStringKey? = switch scanner.problem {
        case .unreadable: "Can’t read this card. Try moving closer or using more light."
        case .noConnection: "Couldn’t connect to Scryfall. Trying again."
        case nil: nil
        }
        if let text {
            Text(text)
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glassEffect()
                .padding()
        }
    }

    @ViewBuilder
    private var content: some View {
        switch scanner.phase {
        case .starting:
            Color.clear
        case .scanning:
            CameraPreview(scanner: scanner, cards: scanner.cards, states: scanner.states, motion: motion)
                .overlay {
                    IdentifiedCards(scanner: scanner, motion: motion)
                }
                .ignoresSafeArea()
                .accessibilityLabel("Camera")
        case .denied:
            ContentUnavailableView {
                Label("No Camera Access", systemImage: "camera")
            } description: {
                Text("To scan cards, allow SpellBinder to use the camera in Settings.")
            } actions: {
                Button("Open Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
            }
        case .unavailable:
            ContentUnavailableView("Camera Unavailable", systemImage: "camera")
        }
    }
}

/// Covers the cards in view that were recognized. Has to be exactly in front of the preview.
///
/// A view of its own, because it changes with every frame while a card moves.
private struct IdentifiedCards: View {
    let scanner: CardScanner
    let motion: CardMotion

    var body: some View {
        let ids = motion.quads.keys
            .filter { scanner.states[$0] == .identified }
            .sorted { $0.uuidString < $1.uuidString }
        ZStack {
            ForEach(ids, id: \.self) { id in
                if let quad = motion.quads[id]?.startingWithShortSide {
                    IdentifiedCardMark(size: quad.averageSize, angle: quad.angle)
                        .position(quad.center)
                        .transition(.opacity.animation(.easeOut(duration: 0.25)))
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Covers a card in view once it's recognized.
private struct IdentifiedCardMark: View {
    let size: CGSize
    let angle: Angle

    @State private var isChecked = false

    var body: some View {
        ZStack {
            Color.clear
                .glassEffect(.clear.tint(.green.opacity(0.4)), in: CardShape())
                .rotationEffect(angle)
            // Stays upright, because the camera doesn't always know which way up a card is.
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: size.width * 0.36, weight: .semibold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .green)
                .symbolEffect(.drawOn, isActive: !isChecked)
        }
        .frame(width: size.width, height: size.height)
        .task {
            // The picture that slides into the tray is still in front.
            try? await Task.sleep(for: .milliseconds(200))
            isChecked = true
        }
    }
}

extension Quad {
    /// The frame of a card with these corners if it was turned upright around its middle.
    var uprightCardFrame: CGRect {
        let topAndBottom = [vector(0, 1), vector(3, 2)].map { hypot($0.dx, $0.dy) }
        let leftAndRight = [vector(0, 3), vector(1, 2)].map { hypot($0.dx, $0.dy) * CardShape.aspectRatio }
        // Tilting it makes one of them shorter.
        let width = max(topAndBottom[0] + topAndBottom[1], leftAndRight[0] + leftAndRight[1]) / 2
        let height = width / CardShape.aspectRatio
        return CGRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
    }

    /// The average lengths of the top and bottom, and of the left and right. Unlike `uprightCardFrame`, this never goes beyond a
    /// tilted card by much.
    var averageSize: CGSize {
        let lengths = [vector(0, 1), vector(3, 2), vector(0, 3), vector(1, 2)].map { hypot($0.dx, $0.dy) }
        return CGSize(width: (lengths[0] + lengths[1]) / 2, height: (lengths[2] + lengths[3]) / 2)
    }

    /// How far the card is turned.
    var angle: Angle {
        let top = vector(0, 1)
        let bottom = vector(3, 2)
        return .radians(atan2(top.dy + bottom.dy, top.dx + bottom.dx))
    }

    private func vector(_ start: Int, _ end: Int) -> CGVector {
        CGVector(dx: corners[end].x - corners[start].x, dy: corners[end].y - corners[start].y)
    }
}
