import SwiftUI

/// The look of the rows in a grouped form, for views that imitate them.
enum FormRowStyle {
    static let height: CGFloat = 52
    static let inset: CGFloat = 20
    /// Turns a single row into a pill.
    static let cornerRadius = height / 2
    static let background = Color(uiColor: .secondarySystemGroupedBackground)
}
