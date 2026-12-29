import SwiftUI

/// Opens a menu when its content is held, even if the content is only part of a list's row.
///
/// SwiftUI's context menus don't work there: the list lifts the whole row, and shows the menu of the first
/// view in it that has one.
struct ContextMenuContainer<Content: View, Outline: Shape>: UIViewControllerRepresentable {
    /// The shape of the content, including anything that hangs over its edges. The rest is cut off while
    /// it's lifted, like the shadows around it. The menu opens right next to this.
    let outline: Outline
    /// Whether holding the content does anything.
    var isEnabled = true
    /// How tall the content is at a width. Has to be exact. Measuring every card instead slows down scrolling.
    let height: (CGFloat) -> CGFloat
    /// Made again every time it opens.
    let menu: () -> UIMenu
    @ViewBuilder let content: Content

    // Only reading these from the context doesn't update the content when they change.
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.legibilityWeight) private var legibilityWeight

    init(
        outline: Outline,
        isEnabled: Bool = true,
        height: @escaping (CGFloat) -> CGFloat,
        menu: @escaping () -> UIMenu,
        @ViewBuilder content: () -> Content
    ) {
        self.outline = outline
        self.isEnabled = isEnabled
        self.height = height
        self.menu = menu
        self.content = content()
    }

    func makeCoordinator() -> ContextMenuCoordinator {
        ContextMenuCoordinator()
    }

    func makeUIViewController(context: Context) -> UIHostingController<AnyView> {
        let controller = UIHostingController(rootView: rootView(in: context))
        controller.view.backgroundColor = .clear
        // The content scrolls behind the bars instead of avoiding them.
        controller.safeAreaRegions = []
        controller.view.addInteraction(UIContextMenuInteraction(delegate: context.coordinator))
        return controller
    }

    func updateUIViewController(_ controller: UIHostingController<AnyView>, context: Context) {
        // Otherwise changes to the content wouldn't animate along with the views around it.
        withTransaction(context.transaction) {
            controller.rootView = rootView(in: context)
        }
        context.coordinator.menu = isEnabled ? menu : nil
        context.coordinator.outline = { outline.path(in: $0).cgPath }
    }

    func sizeThatFits(
        _ proposal: ProposedViewSize,
        uiViewController controller: UIHostingController<AnyView>,
        context: Context
    ) -> CGSize? {
        // The width can be infinite while a stack finds out how much space each of its views needs.
        let maxSize = UIView.layoutFittingExpandedSize
        let width = min(proposal.replacingUnspecifiedDimensions(by: maxSize).width, maxSize.width)
        // Rounds up to whole pixels, like the controller does. Leaves out differences that only come from calculating.
        let scale = context.environment.displayScale
        return CGSize(width: width, height: (height(width) * scale - 0.001).rounded(.up) / scale)
    }

    private func rootView(in context: Context) -> AnyView {
        var environment = context.environment
        environment.colorScheme = colorScheme
        environment.legibilityWeight = legibilityWeight
        // Can't be set, but still has to update the content.
        _ = colorSchemeContrast
        return AnyView(
            content
                // Keeps the content's size while a list animates its row to a new height, which would
                // squeeze it otherwise.
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 0, alignment: .top)
                .environment(\.self, environment)
        )
    }
}

final class ContextMenuCoordinator: NSObject, UIContextMenuInteractionDelegate {
    /// `nil` while there's no menu to open.
    fileprivate var menu: (() -> UIMenu)?
    fileprivate var outline: (CGRect) -> CGPath = { CGPath(rect: $0, transform: nil) }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        menu.map { menu in
            UIContextMenuConfiguration(actionProvider: { _ in menu() })
        }
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configuration: UIContextMenuConfiguration,
        highlightPreviewForItemWithIdentifier identifier: any NSCopying
    ) -> UITargetedPreview? {
        // There's nothing to lift if it scrolled away.
        guard let view = interaction.view, view.window != nil else { return nil }
        let parameters = UIPreviewParameters()
        parameters.backgroundColor = .clear
        parameters.visiblePath = UIBezierPath(cgPath: outline(view.bounds))
        // The dimmed screen is enough to make the content stand out.
        parameters.shadowPath = UIBezierPath()
        return UITargetedPreview(view: view, parameters: parameters)
    }
}
