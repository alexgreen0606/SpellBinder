import CoreTransferable
import Observation
import PhotosUI
import SwiftUI

/// Goes through the user's photos and videos, and collects the cards that it finds.
@Observable
final class MediaScanner {
    let cards: ScannedCards
    /// Whether anything was scanned yet.
    private(set) var hasScanned = false
    private(set) var isScanning = false
    /// Which one of the photos and videos it's at, starting with 1, and how many there are.
    private(set) var position = (current: 0, count: 0)
    /// How much of all of them is done, from 0 to 1.
    private(set) var progress = 0.0
    private(set) var isWaitingForConnection = false
    /// How many photos and videos couldn't be opened.
    private(set) var failedItemCount = 0

    init(destination: CardPlace) {
        cards = ScannedCards(destination: destination)
    }

    /// Adds every card in these to what's already here. Keeps what it found so far if it's canceled.
    func scan(_ items: [PhotosPickerItem]) async {
        hasScanned = true
        isScanning = true
        failedItemCount = 0
        progress = 0
        defer {
            isScanning = false
            isWaitingForConnection = false
        }
        for (index, item) in items.enumerated() {
            position = (index + 1, items.count)
            let reader = MediaCardReader { [weak self] event in
                await self?.handle(event, itemIndex: index, itemCount: items.count)
            }
            do {
                try await Self.read(item, with: reader)
            } catch {
                guard !Task.isCancelled else { return }
                failedItemCount += 1
            }
            guard !Task.isCancelled else { return }
            progress = Double(index + 1) / Double(items.count)
        }
    }

    private static func read(_ item: PhotosPickerItem, with reader: MediaCardReader) async throws {
        let types = item.supportedContentTypes
        // Live Photos are both. Their photo is sharper.
        let isVideo = !types.contains { $0.conforms(to: .image) } && types.contains { $0.conforms(to: .audiovisualContent) }
        if isVideo {
            guard let video = try await item.loadTransferable(type: PickedVideo.self) else {
                throw MediaCardReader.ReadingError.unreadable
            }
            defer { try? FileManager.default.removeItem(at: video.url) }
            try await reader.readVideo(at: video.url)
        } else {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                throw MediaCardReader.ReadingError.unreadable
            }
            try await reader.readPhoto(data)
        }
    }

    private func handle(_ event: MediaCardReader.Event, itemIndex: Int, itemCount: Int) {
        // It was stopped, or the sheet is gone.
        guard isScanning, !Task.isCancelled else { return }
        switch event {
        case .progress(let itemProgress):
            progress = (Double(itemIndex) + itemProgress) / Double(itemCount)
        case .card(let card, let count, _):
            withAnimation {
                cards.add(card, count: count)
            }
        case .unknownCard(let picture):
            withAnimation {
                cards.addUnknownCard(Image(decorative: picture, scale: 1))
            }
        case .waiting(let isWaiting):
            isWaitingForConnection = isWaiting
        }
    }
}

/// A copy of a video from the user's library. Whoever loads it has to delete it.
nonisolated private struct PickedVideo: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .audiovisualContent) { file in
            // The original is only there until this returns.
            let url = URL.temporaryDirectory
                .appending(path: UUID().uuidString)
                .appendingPathExtension(file.file.pathExtension)
            try FileManager.default.copyItem(at: file.file, to: url)
            return PickedVideo(url: url)
        }
    }
}
