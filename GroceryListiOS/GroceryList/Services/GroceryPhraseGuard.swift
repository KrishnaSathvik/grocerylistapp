import Foundation

/// Knowledge of multi-word grocery names, used so the input parser never splits or
/// re-interprets a real grocery name ("half and half", "brussels sprouts", "tuna in water").
enum GroceryPhraseGuard {
    /// Grocery names and brands that contain the word "and" and must not be split into two items.
    /// Catalog keywords containing "and" are added automatically.
    static let builtInAndPhrases: [String] = [
        "half and half",
        "mac and cheese",
        "macaroni and cheese",
        "salt and vinegar chips",
        "salt and vinegar",
        "salt and pepper chips",
        "salt and pepper seasoning",
        "sweet and sour sauce",
        "sweet and sour",
        "sweet and spicy",
        "cookies and cream",
        "peaches and cream",
        "strawberries and cream",
        "pork and beans",
        "franks and beans",
        "black and white cookies",
        "surf and turf",
        "fish and chips",
        "bread and butter pickles",
        "biscuits and gravy",
        "spinach and artichoke dip",
        "spinach and artichoke",
        "cheese and crackers",
        "oil and vinegar dressing",
        "ben and jerrys",
        "ben and jerry's",
        "arm and hammer",
        "head and shoulders",
        "lea and perrins",
        "johnson and johnson",
        "stop and shop",
    ]

    /// All protected "… and …" phrases, longest first (lowercased).
    static let andPhrases: [String] = {
        var phrases = Set(builtInAndPhrases.map { $0.lowercased() })
        for keyword in GroceryPhraseGuard.allKeywords where GroceryPhraseGuard.tokens(keyword).contains("and") {
            phrases.insert(keyword.lowercased())
        }
        return phrases.sorted { $0.count > $1.count }
    }()

    /// Every multi-word grocery keyword in the catalog, as token arrays.
    static let multiWordKeywords: [[String]] = {
        let all = GroceryPhraseGuard.allKeywords.map { GroceryPhraseGuard.tokens($0) }.filter { $0.count >= 2 }
        return Array(Set(all.map { $0.joined(separator: " ") })).map { $0.split(separator: " ").map(String.init) }
    }()

    /// Words that make an unknown place name after "at"/"from" read as a store.
    static let storeWords: Set<String> = [
        "market", "markets", "mart", "store", "stores", "shop", "shoppe", "grocery", "groceries",
        "supermarket", "superstore", "bazaar", "bazar", "foods", "farm", "farms", "farmers", "coop",
        "co-op", "deli", "bakery", "butcher", "pharmacy", "wholesale", "outlet", "depot", "bodega",
        "mercado", "kirana", "emporium", "club",
    ]

    /// True when the trailing `storeWordCount` words of `text` are the end of a longer grocery
    /// name — e.g. "brussels sprouts" must not become "brussels" at the store Sprouts.
    static func trailingWordsBelongToGroceryName(_ text: String, storeText: String) -> Bool {
        let textTokens = tokens(text)
        let storeTokenCount = max(tokens(storeText).count, 1)
        guard textTokens.count > storeTokenCount else { return false }
        for keyword in multiWordKeywords where keyword.count > storeTokenCount && keyword.count <= textTokens.count {
            if Array(textTokens.suffix(keyword.count)) == keyword {
                return true
            }
        }
        return false
    }

    /// Whether an unknown name after "at"/"from" should be treated as a custom store.
    static func looksLikeStoreName(_ raw: String) -> Bool {
        let words = raw
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
        guard !words.isEmpty, words.count <= 4 else { return false }
        let bareWords = words.map { $0.trimmingCharacters(in: .punctuationCharacters) }
        if bareWords.contains(where: { storeWords.contains($0) }) {
            return true
        }
        // Possessive names such as "Joe's" or "Patel's".
        return words.contains { $0.hasSuffix("'s") || $0.hasSuffix("\u{2019}s") || $0.hasSuffix("s'") }
    }

    static func tokens(_ value: String) -> [String] {
        CategoryDetectionService.tokens(in: value)
    }

    private static var allKeywords: [String] {
        GroceryCatalog.categories.flatMap(\.keywords) + GroceryCatalog.products.flatMap(\.keywords)
    }
}
