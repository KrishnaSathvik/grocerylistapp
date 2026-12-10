import Foundation
import SwiftData

enum ShareLinkService {
    private static let apiURL = URL(string: "https://smartgrocerylists.app/api/share")!

    private struct SharePayload: Encodable {
        let name: String
        let items: [ShareItem]
    }

    private struct ShareItem: Encodable {
        let name: String
        let quantity: Int?
        let quantityText: String?
        let categoryId: String?
        let storeId: String?
        let notes: String?
        let completed: Bool
    }

    private struct CreateResponse: Decodable {
        let id: String
        let url: String
    }

    private struct RemoteSharePayload: Decodable {
        let name: String
        let items: [RemoteShareItem]
    }

    private struct RemoteShareItem: Decodable {
        let name: String
        let quantity: Int?
        let quantityText: String?
        let categoryId: String?
        let storeId: String?
        let notes: String?
        let completed: Bool?
    }

    /// Uploads the list and returns a hosted `/s/<id>` link (kept 90 days), or the offline
    /// `#import=` link if the upload fails. Call only after the user explicitly asks to send a link.
    @MainActor
    static func createShortLink(for list: GroceryList) async -> URL? {
        guard let payload = buildPayload(for: list) else { return nil }

        guard let body = try? JSONEncoder().encode(payload) else {
            return ListCodec.shareLinkURL(for: list)
        }

        var request = URLRequest(url: apiURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        request.timeoutInterval = 12

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                return ListCodec.shareLinkURL(for: list)
            }

            if (200...299).contains(http.statusCode),
               let decoded = try? JSONDecoder().decode(CreateResponse.self, from: data),
               let shareURL = URL(string: decoded.url) {
                return shareURL
            }

            return ListCodec.shareLinkURL(for: list)
        } catch {
            return ListCodec.shareLinkURL(for: list)
        }
    }

    static func fetchSharedList(id: String) async -> ParsedSharedList? {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ListCodec.isValidShortId(trimmed),
              let url = URL(string: "https://smartgrocerylists.app/api/share/\(trimmed)") else {
            return nil
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = 12

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                return nil
            }

            let payload = try JSONDecoder().decode(RemoteSharePayload.self, from: data)
            let items: [ImportedListItem] = payload.items.prefix(ListCodec.maxLinkItems).compactMap { entry in
                let name = String(entry.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(ListCodec.maxNameLength))
                guard !name.isEmpty else { return nil }
                return ImportedListItem(
                    name: name,
                    quantityValue: {
                        guard let qty = entry.quantity, qty > 1, qty <= 9_999 else { return nil }
                        return qty
                    }(),
                    quantityText: entry.quantityText.map { String($0.prefix(ListCodec.maxQuantityTextLength)) },
                    categoryId: ListCodec.safeIdentifier(entry.categoryId) ?? "misc",
                    storeId: ListCodec.safeIdentifier(entry.storeId),
                    notes: entry.notes.map { String($0.prefix(500)) },
                    isCompleted: entry.completed ?? false
                )
            }
            guard !items.isEmpty else { return nil }
            return ParsedSharedList(listName: String(payload.name.prefix(100)), items: items)
        } catch {
            return nil
        }
    }

    static func shareMessage(for listName: String) -> String {
        let trimmed = listName.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = trimmed.isEmpty ? "Grocery list" : trimmed
        return "Here's my grocery list — \(name)"
    }

    static func shareActivityItems(for listName: String, url: URL) -> [Any] {
        [shareMessage(for: listName), url]
    }

    private static func buildPayload(for list: GroceryList) -> SharePayload? {
        let active = ListCodec.stableSortedForSharing(list.items.filter { !$0.isArchived })
        guard !active.isEmpty, active.count <= ListCodec.maxLinkItems else { return nil }

        // Values are clipped to the server's limits (api/_lib/share.js) so one long
        // field cannot get the whole upload rejected.
        let trimmedName = list.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return SharePayload(
            name: String((trimmedName.isEmpty ? "Grocery list" : trimmedName).prefix(100)),
            items: active.compactMap { item in
                let name = String(item.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(ListCodec.maxNameLength))
                guard !name.isEmpty else { return nil }
                return ShareItem(
                    name: name,
                    quantity: {
                        guard let qty = item.quantityValue, qty > 1 else { return nil }
                        return min(qty, 9_999)
                    }(),
                    quantityText: item.quantityText.map { String($0.prefix(ListCodec.maxQuantityTextLength)) },
                    categoryId: item.categoryId == "misc" ? nil : ListCodec.asciiIdentifier(item.categoryId),
                    storeId: ListCodec.asciiIdentifier(item.storeId),
                    notes: item.notes.map { String($0.prefix(500)) },
                    completed: item.isCompleted
                )
            }
        )
    }
}
