import SwiftUI
import SwiftUIIntrospect

/// A glass search bar for finding cards by name, made to sit above the keyboard. Takes focus when it
/// appears.
struct CardSearchField: View {
    @Binding var text: String
    @FocusState.Binding var isFocused: Bool
    let onCancel: () -> Void

    @State private var selection: TextSelection?
    @State private var hasBeenFocused = false

    var body: some View {
        HStack(spacing: 10) {
            field
            cancelButton
        }
        #if os(macOS)
        .onAppear {
            isFocused = true
        }
        #endif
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
            TextField("Search card name", text: $text, selection: $selection)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($isFocused)
                #if !os(macOS)
                // Focusing the text field directly works even while its sheet is still opening.
                .introspect(.textField, on: .iOS(.v27), .visionOS(.v27)) { textField in
                    guard !hasBeenFocused else { return }
                    DispatchQueue.main.async {
                        textField.becomeFirstResponder()
                    }
                }
                #endif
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
    /// Puts interactive glass behind the view, or the closest thing to it on visionOS.
    func glassBackground(in shape: some Shape) -> some View {
        #if os(visionOS)
        background(.regularMaterial, in: shape)
        #else
        glassEffect(.regular.interactive(), in: shape)
        #endif
    }
}
