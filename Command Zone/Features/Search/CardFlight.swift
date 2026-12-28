import SwiftUI

/// Moves a large card into its place in a sheet while the sheet opens, and fades out the backdrop that was behind
/// it.
///
/// They're in a window of their own on the way, because nothing else can be above both the sheet and the screen
/// that opens it.
@Observable
final class CardFlight {
    /// While this is `true`, the card has to be hidden where it's going.
    private(set) var isFlying = false
    /// The frame of the case to move to in global coordinates, once it's known.
    fileprivate private(set) var destination: CGRect?
    /// Whether the card in the sheet is visible again, behind the copy.
    fileprivate private(set) var hasLanded = false
    @ObservationIgnored private var window: UIWindow?

    /// Takes the place of a `CardCarousel`, with a copy of its card that stays put until it knows where to land.
    func start(_ request: CardDetailsRequest) {
        end()
        guard let scene = request.scene else { return }
        isFlying = true

        let controller = UIHostingController(rootView: FlyingCard(flight: self, request: request))
        controller.view.backgroundColor = .clear
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .normal + 1
        window.backgroundColor = .clear
        window.isUserInteractionEnabled = false
        window.rootViewController = controller
        window.isHidden = false
        self.window = window

        Task { [weak self] in
            // In case the card's place never appears, like if it's too far down.
            try? await Task.sleep(for: .seconds(0.75))
            if self?.window === window, self?.destination == nil {
                self?.end()
            }
        }
    }

    /// Moves the card to its place. Can be called again if that moves while the card is on its way.
    func land(at frame: CGRect) {
        guard isFlying, frame.width > 0 else { return }
        destination = frame
    }

    /// Shows the card in its place, then removes the copy.
    ///
    /// The two are in different windows, which don't always update in the same frame. So the copy stays for a
    /// moment, or the card would sometimes flash. It has no glass by then, because that would blur the card.
    fileprivate func finishLanding() {
        guard isFlying, let window else { return }
        hasLanded = true
        isFlying = false
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            if self?.window === window {
                self?.end()
            }
        }
    }

    /// Removes the copy right away, wherever it is.
    func end() {
        isFlying = false
        hasLanded = false
        destination = nil
        window?.isHidden = true
        window = nil
    }
}

/// A large card that shrinks to the size of the one in a grid on its way there.
private struct FlyingCard: View {
    let flight: CardFlight
    let request: CardDetailsRequest

    @State private var frame: CGRect
    @State private var isLarge = true

    init(flight: CardFlight, request: CardDetailsRequest) {
        self.flight = flight
        self.request = request
        _frame = State(initialValue: request.frame)
    }

    /// Loses the quantity on the way, because the details don't show that.
    private var details: GradedCardDetails {
        var details = request.item.details
        if !isLarge {
            details.quantity = 1
        }
        return details
    }

    var body: some View {
        LargeGradedCard(
            details: details,
            width: request.frame.width,
            smallWidth: flight.destination?.width,
            isZoomed: isLarge,
            hasGlass: !flight.hasLanded
        ) {
            if let image = request.image {
                // An image that loads on the way wouldn't shrink along with the case.
                image.resizable()
                    .aspectRatio(CardShape.aspectRatio, contentMode: .fit)
                    .clipShape(CardShape())
            } else {
                CardImageView(name: request.item.name, url: request.item.url)
            }
        }
        // The same limit as in the carousel.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .scaleEffect(frame.width / request.frame.width)
        .position(x: frame.midX, y: frame.midY)
        .background {
            CardCarouselBackdrop()
                .opacity(isLarge ? 1 : 0)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .onChange(of: flight.destination) { _, destination in
            guard let destination else { return }
            withAnimation(.spring(duration: 0.45, bounce: 0.15)) {
                frame = destination
                isLarge = false
            } completion: {
                // Its place may have moved in the meantime, and the card with it.
                if flight.destination == destination {
                    flight.finishLanding()
                }
            }
        }
    }
}

extension View {
    /// Calls `action` with the scene that the view is in once it's on screen.
    func onWindowSceneChange(perform action: @escaping (UIWindowScene?) -> Void) -> some View {
        background {
            WindowSceneReader(onChange: action)
                .accessibilityHidden(true)
        }
    }
}

private struct WindowSceneReader: UIViewRepresentable {
    let onChange: (UIWindowScene?) -> Void

    func makeUIView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: ReaderView, context: Context) {
        view.onChange = onChange
    }

    final class ReaderView: UIView {
        var onChange: (UIWindowScene?) -> Void = { _ in }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            let scene = window?.windowScene
            // Views can't change any state while they're updating.
            Task { onChange(scene) }
        }
    }
}
