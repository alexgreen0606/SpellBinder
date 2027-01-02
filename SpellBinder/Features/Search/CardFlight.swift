import SwiftUI

/// Moves a card into its place in a sheet while the sheet slides in. If it's a large card, the backdrop that was behind it
/// fades out on the way.
///
/// They're in a window of their own on the way, because nothing else can be above both the sheet and the screen
/// that opens it.
@Observable
final class CardFlight {
    /// What the card looks like at the start.
    enum Origin {
        case largeCard
        /// The label changes to the one in the sheet on the way. If it's `nil`, the card isn't in a case yet, and that appears.
        case grid(label: GradedCardDetails?)
        /// A real card that the camera sees. Its picture turns into the card's image on the way.
        case camera(picture: Image, angle: Angle)
    }

    /// While this is `true`, the card has to be hidden where it's going.
    private(set) var isFlying = false
    /// Whether the backdrop is here now, instead of behind the `LargeCard`.
    fileprivate private(set) var showsBackdrop = false
    /// The frame of the case to move to in global coordinates, once it's known. That's where it is after the sheet has slid
    /// in, even while that's still on its way.
    fileprivate private(set) var destination: CGRect?
    /// What the card's label says there, if it isn't the one of its variant.
    @ObservationIgnored fileprivate private(set) var destinationLabel: GradedCardDetails?
    /// When the sheet started to slide in.
    @ObservationIgnored private var sheetStart: ContinuousClock.Instant?
    /// Whether the card in the sheet is visible again, behind the copy.
    fileprivate private(set) var hasLanded = false
    /// Whether the copy is fading out, because the card's place never appeared.
    fileprivate private(set) var isCanceled = false
    @ObservationIgnored private var window: UIWindow?
    @ObservationIgnored private var fadesIn = false
    /// The image of the card's front, if it had loaded. Keeps the card in the sheet from starting out blank.
    @ObservationIgnored private(set) var image: Image?
    /// The printing that `image` is of.
    @ObservationIgnored private(set) var printingID: UUID?

    /// How long the copy of the card is there before it takes over the backdrop. A new window takes a few frames to
    /// appear, and the backdrop would flash if it wasn't there yet.
    static let handoverDuration = 0.1
    /// The same for a card without a backdrop. Nobody notices if the original is still there for a moment, because the
    /// copy is right on top of it.
    static let gridHandoverDuration = 0.05
    /// How long a copy fades in while it waits for the sheet. About as long as that takes.
    fileprivate static let fadeInDuration = 0.35
    /// How long a sheet takes to slide in and stop completely.
    private static let sheetDuration = Duration.seconds(0.6)

    /// Covers a card with a copy that stays put until it knows where to land.
    ///
    /// A card from a grid can be blurred behind a toolbar, and the copy would suddenly appear in front of that. If `fadesIn` is
    /// `true`, it fades in instead. The original has to stay until `waitUntilVisible` is done.
    func start(_ card: ExpandedCard, from origin: Origin = .largeCard, fadesIn: Bool = false) {
        end()
        self.fadesIn = fadesIn
        guard let scene = card.scene else { return }
        isFlying = true
        image = card.image
        printingID = card.item.summary.printingID

        let controller: UIViewController = switch origin {
        case .largeCard:
            UIHostingController(rootView: FlyingCard(flight: self, card: card))
        case .grid(let label):
            UIHostingController(rootView: FlyingGridCard(flight: self, card: card, label: label))
        case .camera(let picture, let angle):
            UIHostingController(rootView: FlyingScannedCard(flight: self, card: card, picture: picture, angle: angle))
        }
        let window = UIWindow(floating: controller, in: scene, fadesIn: fadesIn)
        self.window = window

        Task { [weak self] in
            // In case the card's place never appears, like if it's too far down.
            try? await Task.sleep(for: .seconds(1))
            guard self?.window === window, self?.destination == nil else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                self?.isCanceled = true
            }
            try? await Task.sleep(for: .seconds(0.2))
            if self?.window === window {
                self?.end()
            }
        }
    }

    /// Shows the backdrop behind the copy. The one of the `LargeCard` has to disappear in the same update.
    func takeOverBackdrop() {
        showsBackdrop = isFlying
    }

    /// Moves the card to its place. Call this as soon as the sheet appears or starts to close, so that both move together.
    /// Can be called again if the place moves while the card is on its way. Only a card from a grid can change to `label`.
    func land(at frame: CGRect, label: GradedCardDetails? = nil) {
        guard isFlying, frame.width > 0 else { return }
        destinationLabel = label ?? destinationLabel
        if sheetStart == nil {
            sheetStart = .now
            if fadesIn {
                window?.finishFadingIn()
            }
        }
        destination = frame
    }

    /// Shows the card in its place, unless that has moved away from `frame` in the meantime.
    ///
    /// The card in the sheet moves along with it, so it wouldn't line up with the copy before the sheet stops.
    fileprivate func finishLanding(at frame: CGRect) {
        guard let window, let sheetStart else { return }
        Task { [weak self] in
            try? await Task.sleep(until: sheetStart + Self.sheetDuration)
            if self?.window === window, self?.destination == frame {
                self?.replaceCopy()
            }
        }
    }

    /// Shows the card in its place, then removes the copy.
    ///
    /// The two are in different windows, which don't always update in the same frame. So the copy stays for a
    /// moment, or the card would sometimes flash. A large one has no glass by then, because that would blur the card.
    private func replaceCopy() {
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

    /// Waits until the copy covers the original completely, or starts to move.
    func waitUntilVisible() async {
        guard fadesIn else { return }
        let end = ContinuousClock.now + .seconds(Self.fadeInDuration)
        while window != nil, destination == nil, .now < end, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    /// Waits until the copy is gone.
    func waitUntilEnd() async {
        while window != nil, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Removes the copy right away, wherever it is.
    func end() {
        isFlying = false
        hasLanded = false
        isCanceled = false
        showsBackdrop = false
        destination = nil
        destinationLabel = nil
        sheetStart = nil
        window?.isHidden = true
        window = nil
    }
}

extension UIWindow {
    /// Shows something above everything else in the scene, which stays usable behind it.
    convenience init(floating controller: UIViewController, in scene: UIWindowScene, fadesIn: Bool = false) {
        self.init(windowScene: scene)
        controller.view.backgroundColor = .clear
        windowLevel = .normal + 1
        backgroundColor = .clear
        isUserInteractionEnabled = false
        rootViewController = controller
        isHidden = false
        guard fadesIn else { return }
        alpha = 0
        // Otherwise every layer would fade on its own, and the case would shine through the card. SwiftUI ignores this for its view.
        layer.allowsGroupOpacity = true
        // Not SwiftUI's animation, because that would stop while the app is busy with opening a sheet.
        UIView.animate(withDuration: CardFlight.fadeInDuration, delay: 0, options: .curveEaseInOut) {
            self.alpha = 1
        }
    }

    /// Fades in the rest quickly, because what's in it starts to move.
    func finishFadingIn() {
        UIView.animate(withDuration: 0.1, delay: 0, options: .beginFromCurrentState) {
            self.alpha = 1
        }
    }
}

/// A large card that shrinks to the size of the one in a grid on its way there.
private struct FlyingCard: View {
    let flight: CardFlight
    let card: ExpandedCard

    @State private var frame: CGRect
    @State private var isLarge = true

    init(flight: CardFlight, card: ExpandedCard) {
        self.flight = flight
        self.card = card
        _frame = State(initialValue: card.frame)
    }

    /// Loses the quantity on the way, because the sheets don't show that.
    private var details: GradedCardDetails {
        var details = card.item.details
        if !isLarge {
            details.quantity = 1
        }
        return details
    }

    var body: some View {
        LargeGradedCard(
            details: details,
            smallDetails: card.landsAsVariant ? card.item.variantDetails : nil,
            labelLineCount: card.labelLineCount,
            width: card.frame.width,
            smallWidth: flight.destination?.width,
            isZoomed: isLarge,
            hasGlass: !flight.hasLanded
        ) {
            FlippableCard(isFlipped: isLarge && card.showsUsualBack) {
                FlyingCardImage(card: card)
            } back: {
                if card.showsUsualBack {
                    FlyingCardImage(card: card, showsUsualBack: true)
                }
            }
        }
        // The same limit as in `LargeCard`.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        // Its glass would be too light without the backdrop behind it. Not fully hidden, so that it's ready to appear.
        .opacity(flight.showsBackdrop ? 1 : 0.01)
        .scaleEffect(frame.width / card.frame.width)
        .position(x: frame.midX, y: frame.midY)
        .background {
            LargeCardBackdrop()
                .opacity(isLarge && flight.showsBackdrop ? 1 : 0)
        }
        .ignoresSafeArea()
        .opacity(flight.isCanceled ? 0 : 1)
        .accessibilityHidden(true)
        .onChange(of: flight.destination) { _, destination in
            guard let destination else { return }
            withAnimation(.spring(duration: 0.45, bounce: 0.15)) {
                frame = destination
                isLarge = false
            } completion: {
                flight.finishLanding(at: destination)
            }
        }
    }
}

/// A card from a grid that changes to the size of the one in the sheet on its way there. Its case appears if it didn't have
/// one yet.
private struct FlyingGridCard: View {
    let flight: CardFlight
    let card: ExpandedCard

    @State private var frame: CGRect
    @State private var isInCase: Bool
    @State private var label: GradedCardDetails

    init(flight: CardFlight, card: ExpandedCard, label: GradedCardDetails?) {
        self.flight = flight
        self.card = card
        _frame = State(
            initialValue: label == nil ? MovingCard<FlyingCardImage>.frame(around: card.frame) : card.frame
        )
        _isInCase = State(initialValue: label != nil)
        _label = State(initialValue: label ?? card.item.variantDetails)
    }

    var body: some View {
        MovingCard(details: label, isInCase: isInCase, frame: frame) {
            FlyingCardImage(card: card)
        }
        .ignoresSafeArea()
        .opacity(flight.isCanceled ? 0 : 1)
        .accessibilityHidden(true)
        .onChange(of: flight.destination) { _, destination in
            guard let destination else { return }
            withAnimation(.spring(duration: 0.45, bounce: 0.15)) {
                frame = destination
                isInCase = true
                label = flight.destinationLabel ?? card.item.variantDetails
            } completion: {
                flight.finishLanding(at: destination)
            }
        }
    }
}

/// A card that the camera sees. It turns upright and gets its case on the way to the sheet.
private struct FlyingScannedCard: View {
    let flight: CardFlight
    let card: ExpandedCard
    let picture: Image

    @State private var frame: CGRect
    @State private var angle: Angle
    @State private var isInCase = false

    init(flight: CardFlight, card: ExpandedCard, picture: Image, angle: Angle) {
        self.flight = flight
        self.card = card
        self.picture = picture
        _frame = State(initialValue: MovingCard<FlyingCardImage>.frame(around: card.frame))
        _angle = State(initialValue: angle)
    }

    var body: some View {
        MovingCard(details: card.item.details, isInCase: isInCase, frame: frame, angle: angle) {
            FlyingCardImage(card: card)
                .overlay {
                    picture.resizable()
                        .clipShape(CardShape())
                        .opacity(isInCase ? 0 : 1)
                }
        }
        .ignoresSafeArea()
        .opacity(flight.isCanceled ? 0 : 1)
        .accessibilityHidden(true)
        .onChange(of: flight.destination) { _, destination in
            guard let destination else { return }
            withAnimation(.spring(duration: 0.55, bounce: 0.15)) {
                frame = destination
                angle = .zero
                isInCase = true
            } completion: {
                flight.finishLanding(at: destination)
            }
        }
    }
}

private struct FlyingCardImage: View {
    let card: ExpandedCard
    /// Whether this is the back that most cards have, instead of the side that the card shows in the sheet.
    var showsUsualBack = false

    var body: some View {
        if let image = showsUsualBack || card.isFlipped ? card.backImage : card.image {
            // An image that loads on the way wouldn't change its size along with the case.
            image.resizable()
                .aspectRatio(CardShape.aspectRatio, contentMode: .fit)
                .clipShape(CardShape())
        } else {
            CardImageView(name: card.item.name, url: url)
        }
    }

    private var url: URL? {
        if showsUsualBack {
            return UsualCardBack.url
        }
        return card.isFlipped ? card.item.back?.url : card.item.url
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
