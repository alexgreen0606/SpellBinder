import UIKit

/// The look of every navigation title in the app: heavy and rounded.
enum NavigationTitleStyle {
    /// Only affects navigation bars that are created after this.
    static func apply() {
        let navigationBar = UINavigationBar.appearance()
        navigationBar.largeTitleTextAttributes = [.font: font(for: .largeTitle)]
        navigationBar.titleTextAttributes = [.font: font(for: .headline)]
    }

    private static func font(for textStyle: UIFont.TextStyle) -> UIFont {
        let descriptor = UIFontDescriptor.preferredFontDescriptor(withTextStyle: textStyle)
        let roundedDescriptor = (descriptor.withDesign(.rounded) ?? descriptor).addingAttributes([
            .traits: [UIFontDescriptor.TraitKey.weight: UIFont.Weight.heavy]
        ])
        return UIFont(descriptor: roundedDescriptor, size: descriptor.pointSize)
    }
}
