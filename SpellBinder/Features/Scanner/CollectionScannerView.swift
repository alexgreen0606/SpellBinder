import SwiftData
import SwiftUI

/// A full-screen camera for adding cards to the collection or the lists. The cards that it recognizes slide into a tray, and
/// are only added once the user has checked them there.
struct CollectionScannerView: View {
    /// A card on its way to the tray.
    private struct FlyingCard: Identifiable {
        let id = UUID()
        let picture: Image
        let quad: Quad
    }

    /// The place that this was opened from. The cards in the tray start with it, but can go somewhere else.
    private let destination: CardPlace

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(CollectionNavigator.self) private var navigator
    @State private var scanner = CardScanner(isContinuous: true)
    @State private var cards: ScannedCards
    @State private var flyingCards: [FlyingCard] = []
    /// How many cards were recognized since this opened.
    @State private var scanCount = 0
    /// In global coordinates.
    @State private var trayFrame = CGRect.zero
    @State private var isTrayOpen = false
    @State private var isConfirmingClose = false

    init(destination: CardPlace) {
        self.destination = destination
        _cards = State(initialValue: ScannedCards(destination: destination, finish: .regular))
    }

    /// Doesn't include the cards that are still on their way.
    private var trayCount: Int { max(0, cards.cardCount - flyingCards.count) }

    var body: some View {
        NavigationStack {
            ScannerCamera(scanner: scanner) {
                controls
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    closeButton
                }
            }
        }
        .softToolbars()
        .overlay {
            ZStack {
                ForEach(flyingCards) { card in
                    FlyingPicture(picture: card.picture, quad: card.quad, trayFrame: trayFrame) {
                        flyingCards.removeAll { $0.id == card.id }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .glassPickerHost()
        // As soon as a card starts moving to the tray.
        .sensoryFeedback(.success, trigger: scanCount)
        // Not the preferred one, because that would also apply to the sheets.
        .environment(\.colorScheme, .dark)
        .sheet(isPresented: $isTrayOpen) {
            ScannedCardsTray(cards: cards) {
                // Starts with an empty one for the next cards.
                cards = ScannedCards(destination: destination, finish: cards.finish)
            }
        }
        .onChange(of: cards.isEmpty) {
            navigator.hasScannedCards = !cards.isEmpty
        }
        .onChange(of: isTrayOpen) {
            if isTrayOpen {
                navigator.notice = nil
            }
        }
        .onDisappear {
            navigator.hasScannedCards = false
        }
        // Stops the camera while the tray is open and when this closes.
        .task(id: isTrayOpen) {
            guard !isTrayOpen else { return }
            // Nobody touches the screen while scanning a whole pile.
            UIApplication.shared.isIdleTimerDisabled = true
            defer { UIApplication.shared.isIdleTimerDisabled = false }
            await scanner.scan(onScan: collect)
        }
    }

    private func collect(_ card: CardScanner.ScannedCard) {
        cards.add(card.printing)
        scanCount += 1
        if let quad = card.quad, !reduceMotion {
            flyingCards.append(FlyingCard(picture: card.picture, quad: quad))
        }
        AccessibilityNotification.Announcement(card.printing.printedName).post()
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

    // MARK: - Controls

    private var controls: some View {
        HStack {
            GlassPicker(title: "Finish", selection: finish, options: CardFinish.allCases, style: .toolbar) { finish in
                String(localized: finish.name)
            }
            Spacer()
            trayButton
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
    }

    /// Only changes the next cards.
    private var finish: Binding<CardFinish> {
        Binding {
            cards.finish ?? .regular
        } set: { finish in
            cards.finish = finish
        }
    }

    private var trayButton: some View {
        Button {
            isTrayOpen = true
        } label: {
            Label("Scanned Cards", systemImage: trayCount > 0 ? "tray.full" : "tray")
                .labelStyle(.iconOnly)
                .font(.title3)
                .frame(width: GlassPickerStyle.toolbarHeight, height: GlassPickerStyle.toolbarHeight)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassBackground(in: .circle)
        .onGeometryChange(for: CGRect.self) { proxy in
            proxy.frame(in: .global)
        } action: { frame in
            trayFrame = frame
        }
        .overlay(alignment: .topTrailing) {
            if trayCount > 0 {
                Text(trayCount, format: .number)
                    .font(.system(.footnote, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(trayCount)))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 22, minHeight: 22)
                    .background(.tint, in: .capsule)
                    .offset(x: 6, y: -6)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .animation(.snappy, value: trayCount)
        .disabled(cards.isEmpty)
        .accessibilityValue("^[\(cards.cardCount) card](inflect: true)")
    }
}

/// A real card that shrinks into the tray.
private struct FlyingPicture: View {
    /// How wide it is in the end, to fit into the tray's icon.
    private static let finalWidth: CGFloat = 18

    let picture: Image
    let quad: Quad
    let trayFrame: CGRect
    let onLand: () -> Void

    @State private var isInTray = false

    var body: some View {
        let frame = quad.uprightCardFrame
        picture
            .resizable()
            .clipShape(CardShape())
            .frame(width: frame.width, height: frame.height)
            .rotationEffect(isInTray ? .zero : quad.angle)
            .scaleEffect(isInTray ? Self.finalWidth / max(frame.width, 1) : 1)
            .position(
                x: isInTray ? trayFrame.midX : frame.midX,
                y: isInTray ? trayFrame.midY : frame.midY
            )
            .animation(.easeIn(duration: 0.15).delay(0.4)) { content in
                content.opacity(isInTray ? 0 : 1)
            }
            .onAppear {
                withAnimation(.smooth(duration: 0.55)) {
                    isInTray = true
                } completion: {
                    onLand()
                }
            }
    }
}

/// A sheet for checking the scanned cards and adding all of them. Goes back to the camera afterward.
private struct ScannedCardsTray: View {
    /// Called once the cards are added, while the sheet closes.
    private let onAdd: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    @Environment(CardPrices.self) private var prices
    @Environment(CollectionNavigator.self) private var navigator
    /// Always the ones from when it opened, so that they're still there while the sheet closes.
    @State private var cards: ScannedCards
    /// Whether the cards were added, and the sheet is about to close.
    @State private var isAdded = false

    init(cards: ScannedCards, onAdd: @escaping () -> Void) {
        _cards = State(initialValue: cards)
        self.onAdd = onAdd
    }

    var body: some View {
        NavigationStack {
            ScannedCardsView(cards: cards)
                .navigationTitle("Scanned Cards")
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        // Goes back to scanning. The cards stay in the tray.
                        Button(role: .close) {
                            dismiss()
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(role: .confirm, action: add)
                            .disabled(isAdded)
                    }
                }
        }
        .softToolbars()
        .allowsHitTesting(!isAdded)
        .interactiveDismissDisabled()
        .onChange(of: cards.isEmpty) {
            // Every card was removed.
            if cards.isEmpty {
                dismiss()
            }
        }
    }

    private func add() {
        isAdded = true
        cards.save(in: modelContext, prices: prices)
        onAdd()
        dismiss()
        navigator.notify(.add, cardCount: cards.cardCount, to: cards.sections.map(\.destination))
    }
}

#Preview {
    CollectionScannerView(destination: CardPlace(topLevelOf: .collection))
        .modelContainer(for: CollectionNode.self, inMemory: true)
        .environment(CardPrices())
        .environment(CollectionNavigator())
}
