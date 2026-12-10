import Foundation
import SwiftData

/// In-memory map of saved store ids to their display labels.
///
/// Many views label a store from its id alone (`SeedData.storeLabel(for:)`) without a
/// model context. Before 2.0 that only knew bundled stores, so custom stores showed
/// their slug ("Local-Market"). The registry is refreshed at launch and whenever
/// stores are read or added through `StoreService`.
enum StoreLabelRegistry {
    private static let lock = NSLock()
    private static var labels: [String: String] = [:]

    static func label(for storeId: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return labels[storeId]
    }

    static func update(_ newLabels: [String: String]) {
        lock.lock()
        labels = newLabels
        lock.unlock()
    }

    static func register(id: String, label: String) {
        lock.lock()
        labels[id] = label
        lock.unlock()
    }

    static func refresh(context: ModelContext) {
        let stores = (try? context.fetch(FetchDescriptor<GroceryStore>())) ?? []
        update(Dictionary(stores.map { ($0.id, $0.label) }, uniquingKeysWith: { first, _ in first }))
    }

    /// Readable label for an id nobody knows (e.g. a store from a shared link that was
    /// never saved): "local-market" -> "Local Market".
    static func fallbackLabel(for storeId: String) -> String {
        storeId
            .split(whereSeparator: { $0 == "-" || $0 == "_" })
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
    }
}
