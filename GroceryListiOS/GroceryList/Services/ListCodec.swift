import Compression
import Foundation

struct ParsedSharedList: Equatable, Sendable {
    let listName: String?
    let items: [ImportedListItem]
}

struct ImportedListItem: Equatable, Sendable, Identifiable {
    let id: UUID
    let name: String
    let quantityValue: Int?
    let quantityText: String?
    let categoryId: String
    let storeId: String?
    let notes: String?
    let isCompleted: Bool

    init(
        id: UUID = UUID(),
        name: String,
        quantityValue: Int?,
        quantityText: String? = nil,
        categoryId: String,
        storeId: String?,
        notes: String? = nil,
        isCompleted: Bool
    ) {
        self.id = id
        self.name = name
        self.quantityValue = quantityValue
        self.quantityText = quantityText
        self.categoryId = categoryId
        self.storeId = storeId
        self.notes = notes
        self.isCompleted = isCompleted
    }
}

enum ListCodec {
    static let shareHost = "smartgrocerylists.app"
    static let sharePath = "/app"
    static let shortSharePathPrefix = "/s/"
    /// Legacy hash URLs still accepted on import.
    static let shareBaseURL = "https://\(shareHost)\(sharePath)/"
    static let maxLinkItems = 50
    static let importQueryKey = "import"
    static let importFragmentPrefix = "#import="
    static let sharedPayloadPrefix = "GLIST1:"
    /// Longest link we put in an offline QR code (QR version 40-M holds 2,331 bytes).
    static let maxOfflineQRLength = 2_000
    static let maxNameLength = 200
    static let maxQuantityTextLength = 40

    private struct SharedGroceryListPayload: Codable {
        let version: Int
        let type: String
        let listName: String
        let createdAt: Date
        let items: [SharedGroceryItem]
    }

    private struct SharedGroceryItem: Codable {
        let name: String
        let quantity: Int?
        let quantityText: String?
        let categoryId: String?
        let storeId: String?
        let notes: String?
        let isCompleted: Bool
    }

    /// Compact link format shared with the web app (src/shareCodec.js).
    /// `u` (quantity text such as "500 g") was added in 2.0; older readers ignore it.
    private struct SlimItem: Codable {
        let t: String
        let q: Int?
        let c: String?
        let s: String?
        let k: Int?
        let u: String?
    }

    static func encode(items: [GroceryItem]) -> String? {
        let active = stableSortedForSharing(items.filter { !$0.isArchived })
        guard !active.isEmpty, active.count <= maxLinkItems else { return nil }

        let slim: [SlimItem] = active.map { item in
            let unit = item.quantityText.map { String($0.prefix(maxQuantityTextLength)) }
            return SlimItem(
                t: String(item.name.prefix(maxNameLength)),
                q: {
                    // With a unit ("500 g") the number lives in `u`; sending q too made
                    // older readers show "500x paneer".
                    guard unit == nil, let qty = item.quantityValue, qty > 1 else { return nil }
                    return qty
                }(),
                c: item.categoryId == "misc" ? nil : item.categoryId,
                s: item.storeId,
                k: item.isCompleted ? 1 : nil,
                u: unit
            )
        }

        guard let data = try? JSONEncoder().encode(slim) else { return nil }
        return data.base64EncodedString()
    }

    static func decode(_ encoded: String) -> [ImportedListItem]? {
        let trimmed = encoded.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        var base64 = trimmed
        if let payload = extractPayload(from: trimmed) {
            base64 = payload
        }

        guard let data = decodeTolerantBase64(base64),
              let slim = try? JSONDecoder().decode([SlimItem].self, from: data),
              !slim.isEmpty,
              slim.count <= maxLinkItems else {
            return nil
        }

        let items: [ImportedListItem] = slim.compactMap { entry in
            let name = String(entry.t.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxNameLength))
            guard !name.isEmpty else { return nil }
            let unit = entry.u?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .prefix(maxQuantityTextLength)
            return ImportedListItem(
                name: name,
                quantityValue: {
                    guard let qty = entry.q, qty > 1, qty <= 9_999 else { return nil }
                    return qty
                }(),
                quantityText: unit.flatMap { $0.isEmpty ? nil : String($0) },
                categoryId: safeIdentifier(entry.c) ?? "misc",
                storeId: safeIdentifier(entry.s),
                isCompleted: entry.k == 1
            )
        }
        return items.isEmpty ? nil : items
    }

    /// Items in the order the sender sees them (`sortOrder`), keeping the original order
    /// for ties so the result does not depend on SwiftData's relationship order.
    static func stableSortedForSharing(_ items: [GroceryItem]) -> [GroceryItem] {
        items.enumerated()
            .sorted { lhs, rhs in
                lhs.element.sortOrder != rhs.element.sortOrder
                    ? lhs.element.sortOrder < rhs.element.sortOrder
                    : lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    /// Accepts standard base64 or base64url, with or without padding, percent-encoded or not,
    /// and with "+" turned into spaces by form decoding (as `URLSearchParams` does on the web).
    static func decodeTolerantBase64(_ raw: String) -> Data? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.contains("%"), let unescaped = value.removingPercentEncoding {
            value = unescaped
        }
        value = value
            .replacingOccurrences(of: " ", with: "+")
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let padding = (4 - value.count % 4) % 4
        if padding > 0, !value.hasSuffix("=") {
            value += String(repeating: "=", count: padding)
        }
        return Data(base64Encoded: value)
    }

    /// Category and store ids are short slugs; anything else from a link is ignored.
    /// Custom store slugs may contain non-Latin letters ("café-x"), so letters and digits
    /// from any script are accepted here. Use `asciiIdentifier` for the hosted API.
    static func safeIdentifier(_ raw: String?) -> String? {
        guard let raw, !raw.isEmpty, raw.count <= 64 else { return nil }
        guard raw.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else { return nil }
        return raw
    }

    /// The hosted share API accepts only `[A-Za-z0-9_-]{1,64}` ids.
    static func asciiIdentifier(_ raw: String?) -> String? {
        guard let id = safeIdentifier(raw), id.unicodeScalars.allSatisfy(\.isASCII) else { return nil }
        return id
    }

    /// Offline share link: `https://smartgrocerylists.app/app#import=<base64>`.
    /// The list travels in the URL fragment, which browsers never send to the server.
    /// Readers back to 1.0.1 (iOS and web) accept this form; the query form stays accepted.
    static func shareURL(for items: [GroceryItem]) -> URL? {
        guard let encoded = encode(items: items) else { return nil }
        return URL(string: "https://\(shareHost)\(sharePath)\(importFragmentPrefix)\(encoded)")
    }

    static func shareLinkURL(for list: GroceryList) -> URL? {
        shareURL(for: list.items.filter { !$0.isArchived })
    }

    /// The offline link, if it is short enough to fit in a QR code.
    static func offlineQRLink(for list: GroceryList) -> String? {
        guard let link = shareLinkString(for: list), link.count <= maxOfflineQRLength else { return nil }
        return link
    }

    static func shareLinkString(for list: GroceryList) -> String? {
        shareLinkURL(for: list)?.absoluteString
    }

    static func shortShareURL(for id: String) -> URL? {
        let trimmed = id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return URL(string: "https://\(shareHost)\(shortSharePathPrefix)\(trimmed)")
    }

    static func extractShortShareId(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let url = URL(string: trimmed), let host = url.host?.lowercased(), host.contains(shareHost) {
            let path = url.path
            if path.hasPrefix(shortSharePathPrefix) {
                let id = String(path.dropFirst(shortSharePathPrefix.count))
                if isValidShortId(id) { return id }
                // "…/s/<id>/" or "…/s/<id> thanks!": fall through to the text scan below.
            }
        }

        // Pasted messages: only look for "/s/<id>" next to our own host, so unrelated text
        // containing "/s/" is not mistaken for a share link.
        guard let hostRange = trimmed.range(of: shareHost + shortSharePathPrefix, options: .caseInsensitive) else {
            return nil
        }
        let suffix = trimmed[hostRange.upperBound...]
        let id = suffix
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .first
            .map(String.init) ?? ""
        return isValidShortId(id) ? id : nil
    }

    /// Short-link ids: 6 (1.0.x) to 12 (2.0) ASCII letters and digits.
    static func isValidShortId(_ id: String) -> Bool {
        (6...12).contains(id.count) && id.unicodeScalars.allSatisfy { $0.isASCII && CharacterSet.alphanumerics.contains($0) }
    }

    static func parseImportPayload(from raw: String) -> [ImportedListItem]? {
        parseSharedList(from: raw)?.items
    }

    static func parseSharedList(from raw: String) -> ParsedSharedList? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let embedded = embeddedSharePayload(in: trimmed) {
            return embedded
        }

        if trimmed.hasPrefix(sharedPayloadPrefix) {
            return decodeSharedPayload(trimmed)
        }

        if let payload = extractPayload(from: trimmed),
           let items = decode(payload),
           !items.isEmpty {
            return ParsedSharedList(listName: nil, items: items)
        }

        guard let items = decode(trimmed), !items.isEmpty else {
            return PlainTextListParser.parse(trimmed)
        }
        return ParsedSharedList(listName: nil, items: items)
    }

    /// Finds import payloads hidden inside a pasted message, link, or legacy code.
    private static func embeddedSharePayload(in raw: String) -> ParsedSharedList? {
        if let glistRange = raw.range(of: sharedPayloadPrefix) {
            let suffix = String(raw[glistRange.lowerBound...])
            let token = suffix
                .split(whereSeparator: \.isWhitespace)
                .first
                .map(String.init) ?? suffix
            if let parsed = decodeSharedPayload(token.trimmingCharacters(in: .whitespacesAndNewlines)) {
                return parsed
            }
        }

        if let url = firstShareURL(in: raw),
           let payload = extractPayload(from: url),
           let items = decode(payload),
           !items.isEmpty {
            return ParsedSharedList(listName: nil, items: items)
        }

        if let importRange = raw.range(of: "Import code:", options: [.caseInsensitive, .backwards]) {
            let codeOnly = raw[importRange.upperBound...]
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if codeOnly.hasPrefix(sharedPayloadPrefix),
               let parsed = decodeSharedPayload(codeOnly) {
                return parsed
            }
        }

        return nil
    }

    private static func firstShareURL(in text: String) -> String? {
        for prefix in ["https://\(shareHost)", "http://\(shareHost)"] {
            guard let range = text.range(of: prefix) else { continue }
            let suffix = text[range.lowerBound...]
            let token = suffix
                .split(whereSeparator: \.isWhitespace)
                .first
                .map(String.init) ?? String(suffix)
            let cleaned = token.trimmingCharacters(in: CharacterSet(charactersIn: ".,);]\"'"))
            if cleaned.contains(shareHost) {
                return cleaned
            }
        }
        return nil
    }

    static func shareCode(for list: GroceryList) -> String? {
        let active = list.items.filter { !$0.isArchived }
        guard !active.isEmpty, active.count <= maxLinkItems else { return nil }

        let payload = SharedGroceryListPayload(
            version: 1,
            type: "grocery-list",
            listName: list.name,
            createdAt: .now,
            items: active.map { item in
                SharedGroceryItem(
                    name: item.name,
                    quantity: {
                        guard let qty = item.quantityValue, qty > 1 else { return nil }
                        return qty
                    }(),
                    quantityText: item.quantityText,
                    categoryId: item.categoryId == "misc" ? nil : item.categoryId,
                    storeId: item.storeId,
                    notes: item.notes,
                    isCompleted: item.isCompleted
                )
            }
        )

        guard let json = try? JSONEncoder().encode(payload),
              let compressed = compress(json) else {
            return nil
        }

        return "\(sharedPayloadPrefix)\(base64URLEncode(compressed))"
    }

    /// Public share link encoded in QR codes and universal links.
    static func sharePayloadText(for list: GroceryList) -> String? {
        shareLinkString(for: list)
    }

    /// Rich paste-only payload with list name, notes, and quantity text.
    static func sharePasteCode(for list: GroceryList) -> String? {
        shareCode(for: list)
    }

    private static func decodeSharedPayload(_ raw: String) -> ParsedSharedList? {
        let encoded = String(raw.dropFirst(sharedPayloadPrefix.count))
        guard encoded.count <= 64_000,
              let compressed = base64URLDecode(encoded),
              let json = decompress(compressed),
              json.count <= 1_000_000,
              let payload = try? JSONDecoder().decode(SharedGroceryListPayload.self, from: json),
              payload.type == "grocery-list",
              payload.version == 1,
              !payload.items.isEmpty,
              payload.items.count <= maxLinkItems else {
            return nil
        }

        let items = payload.items.map { entry in
            ImportedListItem(
                name: entry.name,
                quantityValue: {
                    guard let qty = entry.quantity, qty > 1 else { return nil }
                    return qty
                }(),
                quantityText: entry.quantityText,
                categoryId: entry.categoryId ?? "misc",
                storeId: entry.storeId,
                notes: entry.notes,
                isCompleted: entry.isCompleted
            )
        }

        return ParsedSharedList(listName: payload.listName, items: items)
    }

    private static func compress(_ data: Data) -> Data? {
        try? (data as NSData).compressed(using: .zlib) as Data
    }

    private static func decompress(_ data: Data) -> Data? {
        try? (data as NSData).decompressed(using: .zlib) as Data
    }

    private static func base64URLEncode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func base64URLDecode(_ string: String) -> Data? {
        var base64 = string
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let padding = (4 - base64.count % 4) % 4
        base64 += String(repeating: "=", count: padding)
        return Data(base64Encoded: base64)
    }

    private static func extractPayload(from raw: String) -> String? {
        if raw.contains(importFragmentPrefix) {
            let parts = raw.components(separatedBy: importFragmentPrefix)
            // A pasted message may continue after the link ("…#import=W3s… see you!").
            return parts.last?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .split(whereSeparator: \.isWhitespace)
                .first
                .map(String.init)
        }

        guard let components = URLComponents(string: raw) else { return nil }

        if let queryValue = components.queryItems?
            .first(where: { $0.name == importQueryKey })?
            .value?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !queryValue.isEmpty {
            return queryValue
        }

        if let fragment = components.fragment, fragment.hasPrefix("import=") {
            return String(fragment.dropFirst("import=".count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        return nil
    }
}
