import SwiftUI
import SwiftUIIntrospect

/// Scrolls a list all the way up, which a `ScrollViewReader` can't do because it only knows about rows.
final class ListScroller {
    fileprivate(set) weak var list: UICollectionView?

    /// For when its rows are changing. It wouldn't scroll until that's done.
    func scrollToTopAfterUpdate() {
        Task {
            try? await Task.sleep(for: .milliseconds(50))
            scrollToTop()
        }
    }

    func scrollToTop() {
        guard let list else { return }
        list.setContentOffset(CGPoint(x: list.contentOffset.x, y: -list.adjustedContentInset.top), animated: false)
    }
}

extension View {
    /// Lets `scroller` scroll this list.
    func listScroller(_ scroller: ListScroller) -> some View {
        introspect(.list, on: .iOS(.v27)) { list in
            scroller.list = list
        }
    }
}
