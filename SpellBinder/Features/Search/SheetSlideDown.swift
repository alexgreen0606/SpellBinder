import SwiftUI

/// Makes a sheet that zoomed open slide down when it closes.
///
/// What it zoomed out of stays hidden until the sheet is gone, so put a copy of that behind it.
final class SheetSlideDown {
    fileprivate weak var sheet: UIViewController?

    /// Call this right before closing the sheet, because SwiftUI can bring the zoom back at any time. It's only automatic for
    /// dragging the sheet down.
    func prepare() {
        sheet?.preferredTransition = nil
    }
}

extension View {
    /// Makes the sheet that this is in the one that `slideDown` is for.
    func slidesDown(with slideDown: SheetSlideDown) -> some View {
        background {
            SheetReader(slideDown: slideDown)
                .accessibilityHidden(true)
        }
    }
}

private struct SheetReader: UIViewControllerRepresentable {
    let slideDown: SheetSlideDown

    func makeUIViewController(context: Context) -> ReaderController { ReaderController() }

    func updateUIViewController(_ controller: ReaderController, context: Context) {
        controller.slideDown = slideDown
    }

    final class ReaderController: UIViewController {
        var slideDown: SheetSlideDown?

        override func viewDidLoad() {
            super.viewDidLoad()
            view.isUserInteractionEnabled = false
        }

        override func viewIsAppearing(_ animated: Bool) {
            super.viewIsAppearing(animated)
            var sheet: UIViewController = self
            while let parent = sheet.parent {
                sheet = parent
            }
            slideDown?.sheet = sheet
        }

        /// It's completely open now.
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            slideDown?.prepare()
        }
    }
}
