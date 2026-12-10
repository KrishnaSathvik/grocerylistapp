import Foundation

/// One grocery the user has picked up before, keyed by `DuplicateItemDetector.matchKey`.
struct PurchaseHistoryEntry: Codable, Equatable, Identifiable, Sendable {
    var id: String { matchKey }

    let matchKey: String
    var name: String
    var categoryId: String
    var storeId: String?
    var quantityValue: Int?
    var quantityText: String?
    var purchaseCount: Int
    var lastPurchasedAt: Date
}

/// Bounded on-device history of picked-up groceries, used for recent-item suggestions
/// and "Add Recent Items".
///
/// Stored as a small JSON file in Application Support instead of a SwiftData model:
/// list items are hard-deleted (Clear Completed, delete), so history has to live on its
/// own, and a file avoids the first schema migration of the shipping store. Nothing
/// here leaves the device except inside a backup the user exports.
final class PurchaseHistoryStore: @unchecked Sendable {
    static let maxEntries = 300
    /// Checking an item off again within this window (un-check, re-check) is one purchase.
    static let repeatCheckWindow: TimeInterval = 10 * 60
    static let shared = PurchaseHistoryStore(fileURL: PurchaseHistoryStore.defaultFileURL)

    static var defaultFileURL: URL {
        URL.applicationSupportDirectory.appending(path: "purchase_history.json")
    }

    private let fileURL: URL
    private let lock = NSLock()
    private var cache: [PurchaseHistoryEntry]?

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    var entries: [PurchaseHistoryEntry] {
        lock.lock()
        defer { lock.unlock() }
        return loadedEntries()
    }

    /// Most recent first; skips anything in `excludingKeys` (e.g. already on the list).
    func recent(limit: Int = 20, excludingKeys: Set<String> = []) -> [PurchaseHistoryEntry] {
        Array(
            entries
                .filter { !excludingKeys.contains($0.matchKey) }
                .sorted { $0.lastPurchasedAt > $1.lastPurchasedAt }
                .prefix(limit)
        )
    }

    func recordPurchase(
        name rawName: String,
        categoryId: String,
        storeId: String?,
        quantityValue: Int?,
        quantityText: String?,
        at date: Date = .now
    ) {
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = DuplicateItemDetector.matchKey(for: name)
        guard !key.isEmpty else { return }

        mutate { entries in
            if let index = entries.firstIndex(where: { $0.matchKey == key }) {
                entries[index].name = name
                entries[index].categoryId = categoryId
                entries[index].storeId = storeId
                entries[index].quantityValue = quantityValue
                entries[index].quantityText = quantityText
                if date.timeIntervalSince(entries[index].lastPurchasedAt) > Self.repeatCheckWindow {
                    entries[index].purchaseCount += 1
                }
                entries[index].lastPurchasedAt = max(entries[index].lastPurchasedAt, date)
            } else {
                entries.append(
                    PurchaseHistoryEntry(
                        matchKey: key,
                        name: name,
                        categoryId: categoryId,
                        storeId: storeId,
                        quantityValue: quantityValue,
                        quantityText: quantityText,
                        purchaseCount: 1,
                        lastPurchasedAt: date
                    )
                )
            }
        }
    }

    /// Adds entries from a backup. Existing entries win unless the backup's is newer.
    @discardableResult
    func merge(_ incoming: [PurchaseHistoryEntry]) -> Int {
        var added = 0
        mutate { entries in
            for entry in incoming {
                if let index = entries.firstIndex(where: { $0.matchKey == entry.matchKey }) {
                    if entry.lastPurchasedAt > entries[index].lastPurchasedAt {
                        entries[index] = entry
                    }
                } else {
                    entries.append(entry)
                    added += 1
                }
            }
        }
        return added
    }

    func remove(matchKey: String) {
        mutate { $0.removeAll { $0.matchKey == matchKey } }
    }

    func clear() {
        mutate { $0.removeAll() }
    }

    // MARK: Private

    private func mutate(_ change: (inout [PurchaseHistoryEntry]) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        var entries = loadedEntries()
        change(&entries)
        if entries.count > Self.maxEntries {
            entries = Array(entries.sorted { $0.lastPurchasedAt > $1.lastPurchasedAt }.prefix(Self.maxEntries))
        }
        cache = entries
        persist(entries)
    }

    /// Call with the lock held.
    private func loadedEntries() -> [PurchaseHistoryEntry] {
        if let cache { return cache }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let loaded = (try? Data(contentsOf: fileURL)).flatMap { try? decoder.decode([PurchaseHistoryEntry].self, from: $0) } ?? []
        cache = loaded
        return loaded
    }

    private func persist(_ entries: [PurchaseHistoryEntry]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(entries) else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(to: fileURL, options: .atomic)
    }
}
