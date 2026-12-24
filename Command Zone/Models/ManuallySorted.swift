import Foundation
import SwiftData

/// A model that the user can put in any order among its siblings.
///
/// Moving one only changes its own `sortIndex`, so there's little to sync.
protocol ManuallySorted: PersistentModel {
    /// The same on every device, unlike the model's `id`.
    var uuid: UUID { get }
    var sortIndex: Double { get set }
}

extension Array where Element: ManuallySorted {
    /// Breaks ties by ID, because two devices can give different items the same index.
    func inManualOrder() -> [Element] {
        sorted { ($0.sortIndex, $0.uuid.uuidString) < ($1.sortIndex, $1.uuid.uuidString) }
    }

    /// Moves the items at `source` to before the one at `destination`, like `onMove` asks for. The array
    /// has to be in manual order.
    func move(from source: IndexSet, to destination: Int) {
        var items = indices.filter { !source.contains($0) }.map { self[$0] }
        // The items that are moving away no longer count.
        var index = destination - source.count(in: 0..<destination)
        for item in source.map({ self[$0] }) {
            items.place(item, at: index)
            items.insert(item, at: index)
            index += 1
        }
    }

    /// Moves `item` between the items at `index - 1` and `index`. The array has to be in manual order,
    /// without `item`.
    func place(_ item: Element, at index: Int) {
        let spacing = 1024.0
        let lower = index > 0 ? self[index - 1].sortIndex : nil
        let upper = index < count ? self[index].sortIndex : nil

        switch (lower, upper) {
        case (nil, nil):
            item.sortIndex = 0
        case (let lower?, nil):
            item.sortIndex = lower + spacing
        case (nil, let upper?):
            item.sortIndex = upper - spacing
        case (let lower?, let upper?):
            let middle = lower + (upper - lower) / 2
            if lower < middle, middle < upper {
                item.sortIndex = middle
            } else {
                // There's no number left in between, so space everything out again.
                var items = self
                items.insert(item, at: index)
                for (index, item) in items.enumerated() {
                    item.sortIndex = Double(index) * spacing
                }
            }
        }
    }
}
