import Foundation

/// A grocery the user has checked off before, keyed by `DuplicateItemDetector.matchKey`.
///
/// Checking an item off doesn't prove it was bought (the user may already have it), so
/// this is "recently completed", not purchase history.
struct RecentGroceryEntry: Codable, Equatable, Identifiable, Sendable {
    var id: String { matchKey }

    let matchKey: String
    var name: String
    var categoryId: String
    var storeId: String?
    var quantityValue: Int?
    var quantityText: String?
    /// Separate check-offs; re-checking within `RecentGroceriesStore.repeatCheckWindow`
    /// counts once, and un-checking within it is taken back.
    var completionCount: Int
    var lastCompletedAt: Date
    /// `lastCompletedAt` before the latest check-off, so an accidental check can be
    /// undone exactly. Nil for the first check-off.
    var previousCompletedAt: Date? = nil
}

/// Bounded on-device list of recently checked-off groceries, used for suggestions under
/// quick add and the "Add Recent Groceries" picker.
///
/// Storage: `Application Support/recent_groceries.json`, at most 300 entries, written
/// atomically with file protection until first unlock (the same class as the app's
/// SwiftData store). It is included in the device's own iCloud/computer backups like
/// other app data, and in Groceries backup files the user exports. It is never uploaded
/// by the app. Kept outside SwiftData so the shipping 1.0.1 store needs no migration.
final class RecentGroceriesStore: @unchecked Sendable {
    static let maxEntries = 300
    /// Checking an item off again within this window (un-check, re-check) is one completion.
    static let repeatCheckWindow: TimeInterval = 10 * 60
    static let shared = RecentGroceriesStore(fileURL: RecentGroceriesStore.defaultFileURL)

    static var defaultFileURL: URL {
        URL.applicationSupportDirectory.appending(path: "recent_groceries.json")
    }

    let fileURL: URL
    private let lock = NSLock()
    private var cache: [RecentGroceryEntry]?

    init(fileURL: URL) {
        self.fileURL = fileURL
    }

    var entries: [RecentGroceryEntry] {
        lock.lock()
        defer { lock.unlock() }
        return loadedEntries()
    }

    /// Most recent first; skips anything in `excludingKeys` (e.g. already on the list).
    func recent(limit: Int = 20, excludingKeys: Set<String> = []) -> [RecentGroceryEntry] {
        Array(
            entries
                .filter { !excludingKeys.contains($0.matchKey) }
                .sorted { $0.lastCompletedAt > $1.lastCompletedAt }
                .prefix(limit)
        )
    }

    func recordCompletion(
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
                var entry = entries[index]
                entry.name = name
                entry.categoryId = categoryId
                entry.storeId = storeId
                entry.quantityValue = quantityValue
                entry.quantityText = quantityText
                if date.timeIntervalSince(entry.lastCompletedAt) > Self.repeatCheckWindow {
                    entry.completionCount += 1
                    entry.previousCompletedAt = entry.lastCompletedAt
                }
                entry.lastCompletedAt = max(entry.lastCompletedAt, date)
                entries[index] = entry
            } else {
                entries.append(
                    RecentGroceryEntry(
                        matchKey: key,
                        name: name,
                        categoryId: categoryId,
                        storeId: storeId,
                        quantityValue: quantityValue,
                        quantityText: quantityText,
                        completionCount: 1,
                        lastCompletedAt: date
                    )
                )
            }
        }
    }

    /// Takes back a check-off the user reverses soon after (an accidental tap): the
    /// count goes back down, or the entry disappears if that was its only check-off.
    /// Un-checking later leaves history alone. `checkedAt` is when the item being
    /// un-checked was checked; it must be recent and must be the entry's latest
    /// check-off, so un-checking an older same-named item elsewhere changes nothing.
    func revertRecentCompletion(name rawName: String, checkedAt: Date, at date: Date = .now) {
        let key = DuplicateItemDetector.matchKey(for: rawName.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !key.isEmpty, date.timeIntervalSince(checkedAt) <= Self.repeatCheckWindow else { return }
        mutate { entries in
            guard let index = entries.firstIndex(where: { $0.matchKey == key }) else { return }
            let entry = entries[index]
            // Stored dates are whole seconds (ISO 8601), hence the small tolerance.
            guard abs(entry.lastCompletedAt.timeIntervalSince(checkedAt)) <= 2 else { return }
            if entry.completionCount <= 1 || entry.previousCompletedAt == nil {
                entries.remove(at: index)
            } else {
                entries[index].completionCount -= 1
                entries[index].lastCompletedAt = entry.previousCompletedAt ?? entry.lastCompletedAt
                entries[index].previousCompletedAt = nil
            }
        }
    }

    /// Adds entries from a backup. An existing entry is replaced only by a newer one;
    /// nothing is removed. Returns how many new groceries were added.
    @discardableResult
    func merge(_ incoming: [RecentGroceryEntry]) -> Int {
        var added = 0
        mutate { entries in
            for entry in incoming where !entry.matchKey.isEmpty {
                if let index = entries.firstIndex(where: { $0.matchKey == entry.matchKey }) {
                    if entry.lastCompletedAt > entries[index].lastCompletedAt {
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

    /// Forgets everything and deletes the file from disk.
    func clear() {
        lock.lock()
        defer { lock.unlock() }
        cache = []
        try? FileManager.default.removeItem(at: fileURL)
    }

    // MARK: Private

    private func mutate(_ change: (inout [RecentGroceryEntry]) -> Void) {
        lock.lock()
        defer { lock.unlock() }
        var entries = loadedEntries()
        change(&entries)
        if entries.count > Self.maxEntries {
            entries = Array(entries.sorted { $0.lastCompletedAt > $1.lastCompletedAt }.prefix(Self.maxEntries))
        }
        cache = entries
        persist(entries)
    }

    /// Call with the lock held. An unreadable file is moved aside (not overwritten) so
    /// it can be inspected, and history starts empty.
    private func loadedEntries() -> [RecentGroceryEntry] {
        if let cache { return cache }
        guard let data = try? Data(contentsOf: fileURL) else {
            cache = []
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([RecentGroceryEntry].self, from: data) {
            let valid = decoded.filter { !$0.matchKey.isEmpty }
            cache = valid
            return valid
        }
        let quarantine = fileURL.deletingPathExtension().appendingPathExtension("corrupt.json")
        try? FileManager.default.removeItem(at: quarantine)
        try? FileManager.default.moveItem(at: fileURL, to: quarantine)
        cache = []
        return []
    }

    private func persist(_ entries: [RecentGroceryEntry]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(entries) else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
