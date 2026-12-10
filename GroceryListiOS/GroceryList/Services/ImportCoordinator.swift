import Foundation

@Observable
@MainActor
final class ImportCoordinator {
    var pendingItems: [ImportedListItem]?
    var pendingListName: String?
    var statusMessage: String?

    static let shortLinkUnavailableMessage =
        "This shared list couldn't be opened. Shared links expire after 90 days — or you may be offline. Ask the sender to share it again."

    func load(from raw: String) -> Bool {
        if ListCodec.extractShortShareId(from: raw) != nil {
            // Short links need a network fetch; use `loadAsync`.
            statusMessage = Self.shortLinkUnavailableMessage
            return false
        }
        return loadResolved(ListCodec.parseSharedList(from: raw))
    }

    func loadAsync(from raw: String) async -> Bool {
        if let shortId = ListCodec.extractShortShareId(from: raw) {
            guard let parsed = await ShareLinkService.fetchSharedList(id: shortId) else {
                statusMessage = Self.shortLinkUnavailableMessage
                return false
            }
            return loadResolved(parsed)
        }
        return load(from: raw)
    }

    private func loadResolved(_ parsed: ParsedSharedList?) -> Bool {
        guard let parsed, !parsed.items.isEmpty else {
            statusMessage = "This doesn't look like a Groceries — Smart Lists sharing link."
            return false
        }
        pendingItems = parsed.items
        pendingListName = parsed.listName
        return true
    }

    func clearPending() {
        pendingItems = nil
        pendingListName = nil
    }

    func clearStatus() {
        statusMessage = nil
    }
}
