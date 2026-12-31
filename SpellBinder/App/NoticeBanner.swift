import SwiftUI

/// Says that cards went somewhere, with a button to view them there if it's a single place.
struct Notice: Identifiable, Equatable {
    enum Action {
        case add, move
    }

    /// Where the button goes.
    struct Target: Equatable {
        let library: CardLibrary
        /// The nodes to go through to get there.
        let path: [CollectionNode]
    }

    let id = UUID()
    let title: String
    /// Where they went.
    let subtitle: String
    let systemImage: String
    /// `nil` if there are several places.
    let target: Target?

    /// - Parameters:
    ///   - items: How many there are and what they're called, like "3 cards".
    ///   - places: Each one only once.
    init(_ action: Action, _ items: String, to places: [CardPlace]) {
        switch action {
        case .add:
            title = String(localized: "Added \(items)!")
            systemImage = "checkmark"
        case .move:
            title = String(localized: "Moved \(items)!")
            systemImage = "arrow.left.arrow.right"
        }
        // Doesn't keep the places themselves, because their names can't be read anymore if they're deleted.
        subtitle = Self.list(places.map(\.name))
        let place = places.count == 1 ? places.first : nil
        target = place.map { Target(library: $0.library, path: $0.path) }
    }

    /// Names up to three places. If there are more, names two and counts the others.
    private static func list(_ names: [String]) -> String {
        guard names.count > 3 else { return names.formatted(.list(type: .and)) }
        return String(localized: "\(names[0]), \(names[1]), and \(names.count - 2) more")
    }
}

/// Shows the navigator's notice above everything, including sheets and the camera.
///
/// It's in a window of its own, because nothing else can be above those.
final class NoticeWindow {
    private final class Window: UIWindow {
        /// Everything outside of this belongs to the windows behind it.
        var bannerFrame = CGRect.zero

        // Otherwise the keyboard would close.
        override var canBecomeKey: Bool { false }

        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            bannerFrame.contains(point) ? super.hitTest(point, with: event) : nil
        }
    }

    /// Goes above the tab bar and the controls of the camera.
    private static let bottomMargin: CGFloat = 72
    /// Leaves room for large text. Not the whole screen, because the window would decide on the status bar's color then.
    private static let height: CGFloat = 200

    weak var scene: UIWindowScene?
    private var window: Window?

    /// Call this whenever there's another notice or none anymore.
    func update(for navigator: CollectionNavigator) {
        if navigator.notice != nil {
            show(navigator)
            return
        }
        Task {
            // The banner disappears first.
            try? await Task.sleep(for: .seconds(0.5))
            if navigator.notice == nil {
                window?.isHidden = true
                window = nil
            }
        }
    }

    private func show(_ navigator: CollectionNavigator) {
        guard window == nil, let scene, let mainWindow = scene.windows.first else { return }
        let window = Window(windowScene: scene)
        let bottom = mainWindow.bounds.height - mainWindow.safeAreaInsets.bottom - Self.bottomMargin
        window.frame = CGRect(x: 0, y: bottom - Self.height, width: mainWindow.bounds.width, height: Self.height)
        window.windowLevel = .normal + 2
        window.backgroundColor = .clear
        let controller = UIHostingController(
            rootView: NoticeBanner(navigator: navigator) { [weak window] frame in
                window?.bannerFrame = frame
            }
        )
        controller.view.backgroundColor = .clear
        window.rootViewController = controller
        window.isHidden = false
        self.window = window
    }
}

private struct NoticeBanner: View {
    private static let animation = Animation.interpolatingSpring(duration: 0.35, bounce: 0)
    /// How far below its place it starts and ends.
    private static let slideDistance: CGFloat = 50

    let navigator: CollectionNavigator
    /// Called with the frame in the window.
    let onMove: (CGRect) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric private var buttonTextSize = 14.0
    /// The one on screen.
    @State private var notice: Notice?
    /// Where its button goes, if it has one. Stays the same while it disappears.
    @State private var target: Notice.Target?

    /// Where the button of the navigator's notice should go.
    private var currentTarget: Notice.Target? {
        navigator.notice?.target.flatMap { navigator.canOpen($0) ? $0 : nil }
    }

    var body: some View {
        ZStack {
            if let notice {
                banner(notice)
                    .id(notice.id)
                    .transition(reduceMotion ? .opacity : .offset(y: Self.slideDistance).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .ignoresSafeArea()
        // The camera is always dark.
        .environment(\.colorScheme, navigator.scan == nil ? colorScheme : .dark)
        .onChange(of: currentTarget) {
            if let notice, notice == navigator.notice {
                target = currentTarget
            }
        }
        .task(id: navigator.notice?.id) {
            await showNotice()
        }
    }

    /// Replaces the one on screen with the navigator's, which goes away after a while.
    private func showNotice() async {
        if notice != nil {
            withAnimation(Self.animation) {
                notice = nil
            }
            // Two at once would overlap.
            try? await Task.sleep(for: .seconds(0.3))
        }
        guard !Task.isCancelled, let newNotice = navigator.notice else { return }
        target = currentTarget
        withAnimation(Self.animation) {
            notice = newNotice
        }
        AccessibilityNotification.Announcement("\(newNotice.title) \(newNotice.subtitle)").post()
        // Getting to the button takes longer with VoiceOver.
        try? await Task.sleep(for: .seconds(UIAccessibility.isVoiceOverRunning ? 14 : 7))
        if !Task.isCancelled {
            navigator.notice = nil
        }
    }

    private func banner(_ notice: Notice) -> some View {
        HStack(spacing: 8) {
            Image(systemName: notice.systemImage)
                .accessibilityHidden(true)
            VStack(alignment: .leading) {
                Text(notice.title)
                    .font(.callout)
                    .minimumScaleFactor(0.7)
                Text(notice.subtitle)
                    .font(.caption)
                    .foregroundStyle(Color.secondary)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            if let target {
                viewButton(target)
            }
        }
        .foregroundStyle(Color(uiColor: .label))
        .padding(.horizontal)
        .frame(minHeight: 50)
        .contentShape(.capsule)
        .glassBackground(in: .capsule)
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { frame in
            onMove(frame)
        }
        .gesture(
            DragGesture().onEnded { drag in
                if drag.translation.height > 30 {
                    navigator.notice = nil
                }
            }
        )
        .padding(.horizontal)
        // Room for the shadow.
        .padding(.bottom, 8)
    }

    private func viewButton(_ target: Notice.Target) -> some View {
        Button {
            navigator.open(target)
        } label: {
            HStack(spacing: 0) {
                Text("View")
                    .font(.system(size: buttonTextSize, weight: .black, design: .rounded))
                Image(systemName: "chevron.right")
                    .font(.system(size: buttonTextSize, weight: .semibold, design: .rounded))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(.tint)
            // Easier to tap than only the text.
            .frame(minHeight: 50)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}
