import SwiftUI

/// A full-screen camera that opens the details of the card it recognizes.
struct CardScannerView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var scanner = CardScanner()
    @State private var cardPresenter = CardPresenter()

    var body: some View {
        NavigationStack {
            ScannerCamera(scanner: scanner) {}
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(role: .close) {
                            dismiss()
                        }
                    }
                }
        }
        .softToolbars()
        // Not the preferred one, because that would also apply to the sheets.
        .environment(\.colorScheme, .dark)
        .cardDetails(cardPresenter)
        .onAppear {
            cardPresenter.onLeaveDetails = { dismiss() }
        }
        // Stops the camera while a card is open and when this closes.
        .task(id: cardPresenter.isShowingDetails) {
            guard !cardPresenter.isShowingDetails else { return }
            await scanner.scan(onScan: open)
        }
    }

    /// The card moves from where the camera sees it to its place in the sheet.
    private func open(_ card: CardScanner.ScannedCard) {
        cardPresenter.openDetails(
            of: LargeCardItem(card.printing),
            image: card.image,
            picture: card.picture,
            // The preview fills the screen.
            frame: card.quad?.uprightCardFrame ?? .zero,
            angle: card.quad?.angle ?? .zero
        )
    }
}

#Preview {
    CardScannerView()
}
