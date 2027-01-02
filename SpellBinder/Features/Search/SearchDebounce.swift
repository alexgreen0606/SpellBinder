import SwiftUI

extension View {
    /// Like `searchable`, but `text` only changes once the user pauses typing. So the view doesn't update for every letter, which would
    /// slow down the keyboard.
    func debouncedSearchable(
        text: Binding<String>,
        placement: SearchFieldPlacement = .automatic,
        prompt: LocalizedStringKey? = nil
    ) -> some View {
        modifier(DebouncedSearchable(text: text, placement: placement, prompt: prompt))
    }

    /// Changes `text` to `typedText` once the user pauses typing. Right away if they submit or clear it, or if this view goes away.
    /// When `text` changes in another way, `typedText` does too.
    ///
    /// Only the view with the text field should read `typedText`.
    func debounce(_ typedText: Binding<String>, to text: Binding<String>) -> some View {
        modifier(SearchDebounce(typedText: typedText, text: text))
    }
}

/// On its own, so that only this updates for every letter and not the content.
private struct DebouncedSearchable: ViewModifier {
    @Binding var text: String
    let placement: SearchFieldPlacement
    let prompt: LocalizedStringKey?

    @State private var typedText: String

    init(text: Binding<String>, placement: SearchFieldPlacement, prompt: LocalizedStringKey?) {
        _text = text
        self.placement = placement
        self.prompt = prompt
        _typedText = State(initialValue: text.wrappedValue)
    }

    func body(content: Content) -> some View {
        content
            .searchable(text: $typedText, placement: placement, prompt: prompt.map { Text($0) })
            .debounce($typedText, to: $text)
    }
}

private struct SearchDebounce: ViewModifier {
    /// Never updates the view.
    private final class Storage {
        /// What this last changed `text` to. The user may have typed more by the time that arrives, which has to stay.
        var appliedText: String?
    }

    /// Long enough to not run out between letters, but too short to wait for.
    private static let pause = Duration.milliseconds(250)

    @Binding var typedText: String
    @Binding var text: String

    @State private var storage = Storage()

    func body(content: Content) -> some View {
        content
            .task(id: typedText) {
                guard typedText != text else { return }
                if !typedText.isEmpty {
                    do {
                        try await Task.sleep(for: Self.pause)
                    } catch {
                        return
                    }
                }
                apply()
            }
            .onChange(of: text) {
                guard text != storage.appliedText else { return }
                storage.appliedText = text
                typedText = text
            }
            .onSubmit(of: [.text, .search], apply)
            .onDisappear(perform: apply)
    }

    private func apply() {
        guard typedText != text else { return }
        storage.appliedText = typedText
        text = typedText
    }
}
