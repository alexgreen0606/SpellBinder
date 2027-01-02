import SwiftUI
import SwiftUIIntrospect

/// A glass search bar for finding cards by name, made to sit above the keyboard or below the toolbar.
///
/// `text` only changes once the user pauses typing, so that whatever shows the results doesn't slow down the keyboard.
struct CardSearchField: View {
    @Binding var text: String
    @FocusState.Binding var isFocused: Bool
    let prompt: LocalizedStringKey
    /// Whether to take focus when it appears.
    let takesFocus: Bool
    /// There's no button for this if it's `nil`.
    let onCancel: (() -> Void)?

    /// What's in the text field.
    @State private var typedText: String
    @State private var selection: TextSelection?
    @State private var hasBeenFocused = false

    init(
        text: Binding<String>,
        isFocused: FocusState<Bool>.Binding,
        prompt: LocalizedStringKey = "Search card names...",
        takesFocus: Bool = true,
        onCancel: (() -> Void)?
    ) {
        _text = text
        _isFocused = isFocused
        self.prompt = prompt
        self.takesFocus = takesFocus
        self.onCancel = onCancel
        _typedText = State(initialValue: text.wrappedValue)
    }

    var body: some View {
        HStack(spacing: 10) {
            field
            if let onCancel {
                cancelButton {
                    // It's too late for anything that was just typed.
                    typedText = text
                    onCancel()
                }
                .transition(.blurReplace)
            }
        }
        .debounce($typedText, to: $text)
        .onChange(of: isFocused) {
            guard isFocused, !hasBeenFocused else { return }
            hasBeenFocused = true
            // Selects the text the search starts with so typing replaces it. This has to wait for the
            // text field to be focused, which moves the insertion point.
            selection = TextSelection(range: typedText.startIndex..<typedText.endIndex)
        }
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .accessibilityHidden(true)
            TextField(prompt, text: $typedText, selection: $selection)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($isFocused)
                // Focusing the text field directly works even while its sheet is still opening.
                .introspect(.textField, on: .iOS(.v27)) { textField in
                    guard takesFocus, !hasBeenFocused else { return }
                    DispatchQueue.main.async {
                        textField.becomeFirstResponder()
                    }
                }
            if !typedText.isEmpty {
                clearButton
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 48)
        .contentShape(.capsule)
        .onTapGesture {
            isFocused = true
        }
        .glassBackground(in: .capsule)
    }

    private var clearButton: some View {
        Button("Clear Text", systemImage: "xmark.circle.fill") {
            typedText = ""
            isFocused = true
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
    }

    private func cancelButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label("Cancel", systemImage: "xmark")
                .labelStyle(.iconOnly)
                .font(.title3)
                .frame(width: 48, height: 48)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassBackground(in: .circle)
    }
}

extension View {
    /// Puts glass behind the view. Interactive glass reacts to touches.
    func glassBackground(in shape: some Shape, tint: Color? = nil, isInteractive: Bool = true) -> some View {
        glassEffect(.regular.tint(tint).interactive(isInteractive), in: shape)
    }
}

/// What small glass chips below a toolbar look like. They don't grow with the user's text size, like the toolbar itself.
enum GlassChipStyle {
    static let height: CGFloat = 28
    static let horizontalPadding = height / 3
    static let fontSize: CGFloat = 14
    static let iconSize: CGFloat = 12
    /// Between an icon and its text.
    static let spacing: CGFloat = 5
}

extension View {
    /// Puts the view in a small glass chip.
    func glassChip(height: CGFloat = GlassChipStyle.height, isInteractive: Bool = false) -> some View {
        font(.system(size: GlassChipStyle.fontSize))
            .lineLimit(1)
            .padding(.horizontal, height / 3)
            .frame(height: height)
            .contentShape(.capsule)
            .glassBackground(in: .capsule, isInteractive: isInteractive)
    }
}
