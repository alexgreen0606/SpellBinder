import SwiftUI
import SwiftUIIntrospect

/// A glass search bar for finding cards by name, made to sit above the keyboard.
struct CardSearchField: View {
    @Binding var text: String
    @FocusState.Binding var isFocused: Bool
    /// Whether to take focus when it appears.
    var takesFocus = true
    let onCancel: () -> Void

    @State private var selection: TextSelection?
    @State private var hasBeenFocused = false

    var body: some View {
        HStack(spacing: 10) {
            field
            cancelButton
        }
        .onChange(of: isFocused) {
            guard isFocused, !hasBeenFocused else { return }
            hasBeenFocused = true
            // Selects the text the search starts with so typing replaces it. This has to wait for the
            // text field to be focused, which moves the insertion point.
            selection = TextSelection(range: text.startIndex..<text.endIndex)
        }
    }

    private var field: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .accessibilityHidden(true)
            TextField("Search card names...", text: $text, selection: $selection)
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
            if !text.isEmpty {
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
            text = ""
            isFocused = true
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
    }

    private var cancelButton: some View {
        Button(action: onCancel) {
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
