import AppKit
import Foundation
import CroquisCore
import Observation

/// What croquis put in the Trash, from the list or from a window, to put it
/// back when it was a mistake. Kept while croquis runs.
@MainActor
@Observable
final class TrashHistory {
    static let shared = TrashHistory()

    struct Item {
        let original: URL
        let trashed: URL
    }

    struct Batch {
        let id = UUID()
        let items: [Item]
    }

    /// One put in the Trash at once each, the last last.
    private(set) var batches: [Batch] = []
    /// Told when drawings came back, to show them in the list.
    @ObservationIgnored var onPutBack: ([Drawing]) -> Void = { _ in }

    var last: Batch? { batches.last }

    /// Moves the drawings to the Trash, remembers where they went, and
    /// tells it in a toast with 元に戻す over `window`.
    /// Gives the ones moved.
    @discardableResult
    func moveToTrash(_ docs: [Drawing], in store: DrawingStore, near window: NSWindow?) -> [Drawing] {
        var items: [Item] = []
        var moved: [Drawing] = []
        for doc in docs {
            guard let trashed = try? store.moveToTrash(doc) else { continue }
            items.append(Item(original: doc.url, trashed: trashed))
            moved.append(doc)
        }
        guard !items.isEmpty else { return [] }
        let batch = Batch(items: items)
        batches.append(batch)
        let message = items.count == 1 ? "ゴミ箱に入れました" : "\(items.count) 個をゴミ箱に入れました"
        UndoToast.show(message, near: window) { [weak self] in
            self?.putBack(batch.id, in: store)
        }
        return moved
    }

    /// Puts back the last ones put in the Trash (⌘Z in the list).
    func putBackLast(in store: DrawingStore) {
        guard let last else { return }
        putBack(last.id, in: store)
    }

    /// Puts back one batch, those of it still in the Trash.
    private func putBack(_ id: UUID, in store: DrawingStore) {
        guard let i = batches.firstIndex(where: { $0.id == id }) else { return }
        let batch = batches.remove(at: i)
        let back = batch.items.compactMap { try? store.putBack(from: $0.trashed, to: $0.original) }
        UndoToast.dismiss()
        onPutBack(back)
    }
}
