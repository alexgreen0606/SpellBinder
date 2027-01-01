import SwiftUI

/// What the bubble of a `GlassPicker` looks like.
enum GlassPickerStyle {
    /// As big as the other fields of a form.
    case form
    /// Like a toolbar's button with text, for next to other large buttons.
    case toolbar

    static let toolbarHeight: CGFloat = 52
}

extension Font {
    /// For glass buttons in a toolbar that have text instead of an icon.
    static let toolbarText = Font.title3.weight(.semibold)
}

/// A glass bubble that shows the selected option. Tapping it expands it into a list of every option, or
/// switches to the other option if there are only two.
///
/// The list goes over whatever is around the bubble, so a view that contains it has to use
/// `glassPickerHost()`.
struct GlassPicker<Value: Hashable>: View {
    let title: LocalizedStringKey
    @Binding var selection: Value
    let options: [Value]
    var style = GlassPickerStyle.form
    let name: (Value) -> String

    @Environment(GlassPickerPresenter.self) private var presenter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var id = UUID()
    @State private var frame = CGRect.zero
    /// How often the user selected another option. The selection can also change in other ways, like when a form loads.
    @State private var changeCount = 0

    private var isExpanded: Bool { presenter.menu?.id == id }

    var body: some View {
        Button(action: activate) {
            GlassPickerLabel(text: name(selection), style: style)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .glassBackground(in: .capsule)
        // The list starts out as a copy of the bubble, and turns back into one.
        .opacity(isExpanded ? 0 : 1)
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { newFrame in
            frame = newFrame
            // Choosing an option can change the bubble's width.
            if isExpanded {
                presenter.menu?.sourceFrame = newFrame
            }
        }
        .sensoryFeedback(.selection, trigger: changeCount)
        .accessibilityLabel(Text(title))
        .accessibilityValue(name(selection))
    }

    private func select(_ option: Value) {
        guard option != selection else { return }
        selection = option
        changeCount += 1
    }

    private func activate() {
        if options.count == 2, let other = options.first(where: { $0 != selection }) {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
                select(other)
            }
        } else {
            expand()
        }
    }

    private func expand() {
        presenter.menu = GlassPickerPresenter.Menu(
            id: id,
            title: title,
            options: options.map(name),
            style: style,
            selectedIndex: options.firstIndex(of: selection),
            sourceFrame: frame
        ) { index in
            select(options[index])
        }
    }
}

extension View {
    /// Lets any `GlassPicker` in this view expand over all of it.
    func glassPickerHost() -> some View {
        modifier(GlassPickerHost())
    }
}

/// Hands the open picker's options to the view that shows them.
@Observable
final class GlassPickerPresenter {
    struct Menu {
        let id: UUID
        let title: LocalizedStringKey
        let options: [String]
        let style: GlassPickerStyle
        var selectedIndex: Int?
        /// Where the bubble is, in global coordinates.
        var sourceFrame: CGRect
        let onSelect: (Int) -> Void
    }

    var menu: Menu?
}

private struct GlassPickerHost: ViewModifier {
    @State private var presenter = GlassPickerPresenter()

    func body(content: Content) -> some View {
        content
            .environment(presenter)
            .accessibilityHidden(presenter.menu != nil)
            .overlay {
                if let menu = presenter.menu {
                    GlassPickerMenu(menu: menu) { index in
                        presenter.menu?.selectedIndex = index
                        menu.onSelect(index)
                    } onClose: {
                        presenter.menu = nil
                    }
                    .id(menu.id)
                    .transition(.identity)
                }
            }
    }
}

private struct GlassPickerLabel: View {
    let text: String
    let style: GlassPickerStyle

    var body: some View {
        label
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, style == .toolbar ? 20 : 14)
            .frame(minHeight: style == .toolbar ? GlassPickerStyle.toolbarHeight : 36)
    }

    /// Only has its own font in a toolbar. Even `nil` would replace the one that the form gives it.
    @ViewBuilder
    private var label: some View {
        switch style {
        case .form: Text(text)
        case .toolbar: Text(text).font(.toolbarText)
        }
    }
}

/// The list of options, which grows out of the bubble when it appears and shrinks back into it on close.
private struct GlassPickerMenu: View {
    private static let margin: CGFloat = 16

    let menu: GlassPickerPresenter.Menu
    let onSelect: (Int) -> Void
    let onClose: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The width that fits every option on one line, once it's known.
    @State private var idealWidth: CGFloat?
    @State private var listHeight: CGFloat = 0
    @State private var isExpanded = false
    @State private var isClosing = false

    var body: some View {
        GeometryReader { geometry in
            let bounds = geometry.frame(in: .global)
            let source = menu.sourceFrame.offsetBy(dx: -bounds.minX, dy: -bounds.minY)
            let expanded = expandedFrame(from: source, in: bounds.size)
            let frame = isExpanded ? expanded : source
            let shape = RoundedRectangle(cornerRadius: isExpanded ? 26 : source.height / 2)

            Color.clear
                .contentShape(.rect)
                .onTapGesture(perform: close)
                .accessibilityHidden(true)

            Color.clear
                .overlay(alignment: .topTrailing) {
                    list(maxWidth: bounds.width - Self.margin * 2)
                        .frame(width: expanded.width, height: expanded.height)
                        .animation(fade(isAppearing: isExpanded)) { content in
                            content.opacity(isExpanded ? 1 : 0)
                        }
                }
                .overlay(alignment: .topTrailing) {
                    label
                        .frame(width: source.width, height: source.height)
                        .animation(fade(isAppearing: !isExpanded)) { content in
                            content.opacity(isExpanded ? 0 : 1)
                        }
                        .accessibilityHidden(true)
                }
                .frame(width: frame.width, height: frame.height)
                .clipShape(shape)
                .glassBackground(in: shape, isInteractive: false)
                .offset(x: frame.minX, y: frame.minY)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(menu.title))
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
    }

    @ViewBuilder
    private var label: some View {
        if let index = menu.selectedIndex {
            GlassPickerLabel(text: menu.options[index], style: menu.style)
        }
    }

    private func list(maxWidth: CGFloat) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(menu.options.indices, id: \.self) { index in
                    row(at: index)
                }
            }
            .padding(.vertical, 8)
            .fixedSize(horizontal: idealWidth == nil, vertical: true)
            .frame(width: idealWidth.map { min($0, maxWidth) })
            .onGeometryChange(for: CGSize.self) { proxy in
                proxy.size
            } action: { size in
                listHeight = size.height
                if idealWidth == nil {
                    idealWidth = size.width.rounded(.up)
                    expand()
                }
            }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    private func row(at index: Int) -> some View {
        let isSelected = index == menu.selectedIndex
        return Button {
            select(index)
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .opacity(isSelected ? 1 : 0)
                    .accessibilityHidden(true)
                Text(menu.options[index])
                    .multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// Lines up with the bubble's top trailing corner, unless there's not enough room.
    private func expandedFrame(from source: CGRect, in size: CGSize) -> CGRect {
        let width = min(max(idealWidth ?? 0, source.width), size.width - Self.margin * 2)
        let height = min(max(listHeight, source.height), size.height - Self.margin)
        return CGRect(
            x: max(source.maxX - width, Self.margin),
            y: max(min(source.minY, size.height - Self.margin - height), 0),
            width: width,
            height: height
        )
    }

    /// Lets the label and the list disappear before the other one shows up, so they never overlap.
    private func fade(isAppearing: Bool) -> Animation? {
        guard !reduceMotion else { return nil }
        return isAppearing ? .easeOut(duration: 0.15).delay(0.1) : .easeOut(duration: 0.1)
    }

    private func expand() {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.35, bounce: 0.2)) {
            isExpanded = true
        }
    }

    private func select(_ index: Int) {
        guard !isClosing else { return }
        onSelect(index)
        close()
    }

    private func close() {
        guard !isClosing else { return }
        isClosing = true
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) {
            isExpanded = false
        } completion: {
            onClose()
        }
    }
}
