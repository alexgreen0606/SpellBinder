import PhotosUI
import SwiftData
import SwiftUI

/// Adds every card in some photos and videos at once. Shows what it found before adding anything, and each card can be
/// changed in the same form as when adding just one. Goes in the sheet for importing.
struct MediaScanView: View {
    /// Photos and videos that were chosen together.
    private struct Batch: Equatable {
        let id = UUID()
        let items: [PhotosPickerItem]
    }

    let scanner: MediaScanner

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(CardPrices.self) private var prices
    @Environment(CollectionNavigator.self) private var navigator
    @State private var pickedItems: [PhotosPickerItem] = []
    /// What's being scanned. Setting this to `nil` stops it.
    @State private var batch: Batch?
    @State private var isConfirmingClose = false
    /// Whether the cards were added, and the sheet is about to close.
    @State private var isAdded = false

    private var cards: ScannedCards { scanner.cards }

    var body: some View {
        content
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    closeButton
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .confirm, action: add)
                        .disabled(cards.entries.isEmpty || scanner.isScanning || isAdded)
                }
            }
            .allowsHitTesting(!isAdded)
            .onChange(of: pickedItems) {
                guard !pickedItems.isEmpty else { return }
                batch = Batch(items: pickedItems)
                // The picker starts out empty the next time.
                pickedItems = []
            }
            // Stops if the sheet closes.
            .task(id: batch) {
                guard let batch else { return }
                // Scanning stops while the device is locked.
                UIApplication.shared.isIdleTimerDisabled = true
                defer { UIApplication.shared.isIdleTimerDisabled = false }
                await scanner.scan(batch.items)
            }
    }

    private var closeButton: some View {
        Button(role: .close) {
            if cards.isEmpty {
                dismiss()
            } else {
                isConfirmingClose = true
            }
        }
        .confirmationDialog("Discard the scanned cards?", isPresented: $isConfirmingClose, titleVisibility: .visible) {
            Button("Discard Cards", role: .destructive) {
                dismiss()
            }
        }
    }

    private func picker(_ title: LocalizedStringKey) -> some View {
        PhotosPicker(
            title,
            selection: $pickedItems,
            selectionBehavior: .ordered,
            matching: .any(of: [.images, .videos]),
            // Converting them would take longer and lose details.
            preferredItemEncoding: .current
        )
    }

    // MARK: - Content

    @ViewBuilder
    private var content: some View {
        if !scanner.hasScanned {
            instructions
        } else if cards.isEmpty, !scanner.isScanning {
            nothingFound
        } else {
            ScannedCardsView(cards: cards)
                .safeAreaBar(edge: .bottom) {
                    status
                }
        }
    }

    private var instructions: some View {
        ContentUnavailableView {
            Label("Choose Photos or Videos", systemImage: "photo.on.rectangle.angled")
        } description: {
            Text("Every card in them is scanned. This works best from straight above, with all four corners of each card in view. In videos, move slowly.")
        } actions: {
            picker("Choose from Library")
                .buttonStyle(.borderedProminent)
        }
    }

    private var nothingFound: some View {
        ContentUnavailableView {
            Label("No Cards Found", systemImage: "rectangle.on.rectangle.slash")
        } description: {
            if scanner.failedItemCount > 0 {
                failureText
            } else {
                Text("Take photos from straight above, with all four corners of each card in view.")
            }
        } actions: {
            picker("Choose Others")
                .buttonStyle(.borderedProminent)
        }
    }

    private var failureText: Text {
        Text("Couldn’t open ^[\(scanner.failedItemCount) item](inflect: true).")
    }

    /// Goes below the cards. Says how far it is while scanning, and how many cards there are after that.
    private var status: some View {
        HStack(spacing: 16) {
            if scanner.isScanning {
                ProgressView(value: scanner.progress) {
                    Group {
                        if scanner.isWaitingForConnection {
                            Text("Couldn’t connect to Scryfall. Trying again.")
                        } else if scanner.position.count > 1 {
                            Text("Scanning \(scanner.position.current) of \(scanner.position.count)…")
                        } else {
                            Text("Scanning…")
                        }
                    }
                    .font(.subheadline)
                }
                Button("Stop") {
                    batch = nil
                }
            } else {
                VStack(alignment: .leading) {
                    Text("^[\(cards.cardCount) card](inflect: true)")
                        .contentTransition(.numericText(value: Double(cards.cardCount)))
                    if scanner.failedItemCount > 0 {
                        failureText
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                picker("Scan More")
            }
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .glassEffect()
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    // MARK: - Adding

    private func add() {
        isAdded = true
        cards.save(in: modelContext, prices: prices)
        dismiss()
        navigator.notify(.add, cardCount: cards.cardCount, to: cards.sections.map(\.destination))
    }
}

#Preview {
    NavigationStack {
        MediaScanView(scanner: MediaScanner(destination: CardPlace(topLevelOf: .collection)))
    }
    .modelContainer(for: CollectionNode.self, inMemory: true)
    .environment(CardPrices())
    .environment(CollectionNavigator())
}
