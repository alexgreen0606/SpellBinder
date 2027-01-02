import SwiftUI

/// The search bar in the header of a page with cards. Next to it is a button to hide the header, or to cancel while the user is
/// typing.
struct PageSearchBar: View {
    /// What the search is in, like the name of a set.
    let name: String
    @Binding var text: String
    @FocusState.Binding var isFocused: Bool
    /// Whether the text can't change right now. The header can still be hidden.
    let isLocked: Bool

    var body: some View {
        HStack(spacing: 10) {
            CardSearchField(
                text: $text,
                isFocused: $isFocused,
                prompt: "Search \(name)...",
                takesFocus: false,
                onCancel: isFocused ? {
                    text = ""
                    isFocused = false
                } : nil
            )
            .disabled(isLocked)
            if !isFocused {
                CollapseHeaderButton()
                    .transition(.blurReplace)
            }
        }
        .animation(.smooth(duration: 0.25), value: isFocused)
    }
}
