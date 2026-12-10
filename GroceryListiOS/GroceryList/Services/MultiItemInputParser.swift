import Foundation

enum MultiItemInputParser {
    static func parse(
        _ raw: String,
        learningRules: [CategoryLearningRule] = [],
        stores: [SeedData.StoreDefinition]? = nil
    ) -> [ParsedItemInput] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        let storeList = stores ?? SeedData.loadStoreDefinitions()
        let segments = splitIntoSegments(trimmed, stores: storeList)

        if segments.count <= 1 {
            return [ItemInputParser.parse(trimmed, learningRules: learningRules, stores: storeList)]
        }

        let parsed = parseSegments(segments, learningRules: learningRules, stores: storeList)
        let valid = parsed.filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

        if valid.isEmpty {
            return [ItemInputParser.parse(trimmed, learningRules: learningRules, stores: storeList)]
        }

        return valid
    }

    // MARK: - Splitting

    private static func splitIntoSegments(
        _ raw: String,
        stores: [SeedData.StoreDefinition]
    ) -> [String] {
        let (masked, restore) = maskProtectedPhrases(raw, stores: stores)
        let primaryParts = splitOnPrimaryDelimiters(masked)
        let andParts = primaryParts.flatMap { splitOnAnd($0) }

        return andParts
            .map { restore($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    private static func splitOnPrimaryDelimiters(_ text: String) -> [String] {
        var segments: [String] = []
        var current = ""

        for character in text {
            switch character {
            case "\n", ",", ";", "+":
                if !current.isEmpty {
                    segments.append(current)
                    current = ""
                }
            default:
                current.append(character)
            }
        }

        if !current.isEmpty {
            segments.append(current)
        }

        return segments
    }

    private static func splitOnAnd(_ text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"(?i)\s+and\s+"#) else {
            return [text]
        }

        let range = NSRange(text.startIndex..., in: text)
        let matches = regex.matches(in: text, range: range)
        guard !matches.isEmpty else { return [text] }

        var segments: [String] = []
        var lastIndex = text.startIndex

        for match in matches {
            guard let matchRange = Range(match.range, in: text) else { continue }
            let segment = String(text[lastIndex ..< matchRange.lowerBound])
            if !segment.isEmpty {
                segments.append(segment)
            }
            lastIndex = matchRange.upperBound
        }

        let tail = String(text[lastIndex...])
        if !tail.isEmpty {
            segments.append(tail)
        }

        return segments.isEmpty ? [text] : segments
    }

    /// Replaces store names and multi-word grocery names (e.g. "half and half", "Stop & Shop")
    /// with opaque tokens so delimiters inside them don't split the input.
    /// Matches whole words only and restores the user's original text exactly.
    private static func maskProtectedPhrases(
        _ text: String,
        stores: [SeedData.StoreDefinition]
    ) -> (String, (String) -> String) {
        var masked = text
        var replacements: [(token: String, original: String)] = []

        let phrases = protectedPhrases(stores: stores)
        for phrase in phrases {
            // Cheap pre-check; this runs on every keystroke of the live preview.
            guard masked.range(of: phrase, options: [.caseInsensitive, .diacriticInsensitive]) != nil else { continue }
            let escaped = NSRegularExpression.escapedPattern(for: phrase)
            guard let regex = try? NSRegularExpression(
                pattern: #"(?i)(?<![\p{L}\p{N}])"# + escaped + #"(?![\p{L}\p{N}])"#
            ) else { continue }

            // Replace from the end so earlier ranges stay valid.
            let matches = regex.matches(in: masked, range: NSRange(masked.startIndex..., in: masked))
            for match in matches.reversed() {
                guard let range = Range(match.range, in: masked) else { continue }
                let token = "\u{E000}P\(replacements.count)\u{E001}"
                replacements.append((token: token, original: String(masked[range])))
                masked.replaceSubrange(range, with: token)
            }
        }

        let restore: (String) -> String = { value in
            // Restore in reverse so tokens nested inside an original are expanded too.
            replacements.reversed().reduce(value) { current, replacement in
                current.replacingOccurrences(of: replacement.token, with: replacement.original)
            }
        }

        return (masked, restore)
    }

    private static func protectedPhrases(stores: [SeedData.StoreDefinition]) -> [String] {
        let all = Set(StoreAliasService.protectedPhrases(for: stores).map { $0.lowercased() })
            .union(GroceryPhraseGuard.andPhrases)
            .filter { $0.contains(" ") || $0.contains("&") || $0.contains("-") }
        return all.sorted { $0.count > $1.count }
    }

    // MARK: - Segment parsing

    private static func parseSegments(
        _ segments: [String],
        learningRules: [CategoryLearningRule],
        stores: [SeedData.StoreDefinition]
    ) -> [ParsedItemInput] {
        let decomposed = segments.map { segment -> (itemText: String, phrase: StoreDetectionService.StorePhrase) in
            let phrase = StoreDetectionService.parseStorePhrase(segment, stores: stores)
            return (phrase.cleanText, phrase)
        }

        let storeIndices = decomposed.enumerated().compactMap { index, item in
            item.phrase.hasStore ? index : nil
        }

        let sharedStorePhrase: StoreDetectionService.StorePhrase? = {
            guard decomposed.count > 1,
                  storeIndices.count == 1,
                  storeIndices[0] == decomposed.count - 1 else {
                return nil
            }
            return decomposed.last?.phrase
        }()

        return decomposed.map { item in
            let phrase: StoreDetectionService.StorePhrase
            if item.phrase.hasStore {
                phrase = item.phrase
            } else if let sharedStorePhrase {
                phrase = sharedStorePhrase
            } else {
                phrase = item.phrase
            }

            return ItemInputParser.parse(
                itemText: item.itemText,
                storePhrase: phrase,
                learningRules: learningRules,
                stores: stores
            )
        }
    }
}
