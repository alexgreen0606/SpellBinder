import SwiftUI
import SwiftUIIntrospect

extension View {
    /// Lets the user switch the filter panel between two heights, and keeps it made of glass while they type.
    ///
    /// A sheet grows by the height of the keyboard, and once it fills the screen it's no longer glass. So it gives up that
    /// much of its own height, and stays where it is. It only moves up if less than `minimumTypingHeight` would be left
    /// above the keyboard.
    func cardFilterPanelSize(minimumTypingHeight: CGFloat) -> some View {
        modifier(CardFilterPanelSize(minimumTypingHeight: minimumTypingHeight))
    }
}

private struct CardFilterPanelSize: ViewModifier {
    let minimumTypingHeight: CGFloat

    @State private var sheet = WeakSheet()
    @State private var detent = PresentationDetent.custom(MediumDetent.self)

    func body(content: Content) -> some View {
        content
            .presentationDetents([.custom(MediumDetent.self), .custom(TallDetent.self)], selection: $detent)
            .introspect(.sheet, on: .iOS(.v27)) { controller in
                sheet.controller = controller
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { notification in
                keyboardWillShow(notification)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { notification in
                keyboardWillHide(notification)
            }
            .onDisappear {
                CardFilterPanelKeyboard.height = 0
            }
    }

    private func keyboardWillShow(_ notification: Notification) {
        // Sheets on iPad are in the middle of the screen, and don't grow.
        guard UIDevice.current.userInterfaceIdiom == .phone,
              let controller = sheet.controller,
              // It could be for a text field behind the panel.
              !controller.presentedViewController.isBeingDismissed,
              let info = notification.userInfo,
              let frame = info[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
              let duration = info[UIResponder.keyboardAnimationDurationUserInfoKey] as? TimeInterval,
              let curve = info[UIResponder.keyboardAnimationCurveUserInfoKey] as? UInt
        else { return }
        // It can change its height while it's open, for another kind of text.
        if CardFilterPanelKeyboard.height == 0 {
            CardFilterPanelKeyboard.isPanelTall = detent == .custom(TallDetent.self)
        }
        CardFilterPanelKeyboard.height = frame.height
        CardFilterPanelKeyboard.minimumTypingHeight = minimumTypingHeight
        // Has to move exactly like the keyboard. Otherwise the panel would bounce.
        UIView.animate(
            withDuration: duration,
            delay: 0,
            options: [UIView.AnimationOptions(rawValue: curve << 16), .beginFromCurrentState]
        ) {
            updateHeight()
        }
    }

    private func keyboardWillHide(_ notification: Notification) {
        guard CardFilterPanelKeyboard.height > 0 else { return }
        CardFilterPanelKeyboard.height = 0
        // The keyboard makes the sheet switch to its tallest detent.
        detent = CardFilterPanelKeyboard.isPanelTall ? .custom(TallDetent.self) : .custom(MediumDetent.self)
        let duration = notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? TimeInterval ?? 0.4
        // The sheet moves down faster than the keyboard's animation says. This is what keeps up with it.
        UIView.animate(springDuration: duration * 0.7, bounce: 0, options: .beginFromCurrentState) {
            updateHeight()
        }
    }

    private func updateHeight() {
        sheet.controller?.invalidateDetents()
        // Without this, it would only change after the animation block.
        sheet.controller?.containerView?.setNeedsLayout()
        sheet.controller?.containerView?.layoutIfNeeded()
    }
}

private final class WeakSheet {
    weak var controller: UISheetPresentationController?
}

/// Detents can't have values of their own, so this is where they get them from.
@MainActor
private enum CardFilterPanelKeyboard {
    /// Is 0 while the keyboard is closed.
    static var height: CGFloat = 0
    static var minimumTypingHeight: CGFloat = 0
    /// Which of the two heights the user picked before they started typing.
    static var isPanelTall = false

    static func panelHeight(isTall: Bool, in context: PresentationDetent.Context) -> CGFloat {
        guard height > 0 else { return panelHeight(isTall: isTall, maximum: context.maxDetentValue) }
        // Both are the same while typing, so that it doesn't matter which one the sheet switches to.
        return max(panelHeight(isTall: isPanelTall, maximum: context.maxDetentValue) - height, minimumTypingHeight)
    }

    /// The smaller one is as tall as the system's medium detent.
    private static func panelHeight(isTall: Bool, maximum: CGFloat) -> CGFloat {
        maximum * (isTall ? 0.85 : 0.56)
    }
}

private struct MediumDetent: CustomPresentationDetent {
    static func height(in context: Context) -> CGFloat? {
        CardFilterPanelKeyboard.panelHeight(isTall: false, in: context)
    }
}

private struct TallDetent: CustomPresentationDetent {
    static func height(in context: Context) -> CGFloat? {
        CardFilterPanelKeyboard.panelHeight(isTall: true, in: context)
    }
}
