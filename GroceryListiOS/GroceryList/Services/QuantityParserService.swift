import Foundation

enum QuantityParserService {
    struct Result: Equatable, Sendable {
        let quantityValue: Int?
        let quantityText: String?
        let itemText: String
    }

    static func parse(_ raw: String) -> Result {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return Result(quantityValue: nil, quantityText: nil, itemText: "")
        }

        let units = Self.unitPattern
        let fraction = #"(?:\d+\s+)?\d+\s*/\s*\d+|\d*\.\d+|[½¼¾⅓⅔⅛]"#
        // Built ahead of the array literal so the type checker isn't handed one huge expression.
        let fractionUnitPattern: String = "^(" + fraction + #")\s*("# + units + #")\s+(.+)$"#
        let numberUnitPattern: String = #"^(\d+(?:\.\d+)?)\s*("# + units + #")\s+(.+)$"#
        let fractionOnlyPattern: String = "^(" + fraction + #")\s+(.+)$"#
        let patterns: [(String, ([String]) -> Result?)] = [
            (#"^(\d+)\s*[xX]\s+(.+)$"#, { mapIntegerQty(qty: $0[0], text: $0[1], allowed: 1...9999) }),
            (#"^[xX](\d+)\s+(.+)$"#, { mapIntegerQty(qty: $0[0], text: $0[1], allowed: 1...9999) }),
            (#"^(.+?)\s+[xX](\d+)$"#, { mapIntegerQty(qty: $0[1], text: $0[0], allowed: 1...9999) }),
            (#"(?i)^(.+?)\s+qty\s+(\d+)$"#, { mapIntegerQty(qty: $0[1], text: $0[0], allowed: 1...9999) }),
            // "1/2 lb ham", "1 1/2 lb beef", "½ gallon milk", "0.5 kg rice"
            (fractionUnitPattern, mapFractionUnitQty),
            // "500g rice", "2lb chicken"
            (#"^(\d+(?:\.\d+)?)(g|kg|oz|ml|l|lb|lbs)\s+(.+)$"#, mapAttachedUnitQty),
            // "2 lb chicken", "1 dozen eggs", "3 bunches cilantro"
            (numberUnitPattern, mapUnitQty),
            // "1/2 onion"
            (fractionOnlyPattern, mapFractionOnly),
            // "2 milk", "1 milk" (a leading 1 is a quantity, not part of the name)
            (#"^(\d+)\s+(.+)$"#, { mapIntegerQty(qty: $0[0], text: $0[1], allowed: 1...99) }),
            // "milk 2" — but not "pampers size 3" or "formula stage 2"
            (#"^(.+?)\s+(\d+)$"#, mapTrailingIntegerQty),
        ]

        for (pattern, mapper) in patterns {
            if let groups = captureGroups(pattern: pattern, in: trimmed, options: [.caseInsensitive]),
               let result = mapper(groups) {
                return result
            }
        }

        return Result(quantityValue: nil, quantityText: nil, itemText: trimmed)
    }

    /// Units accepted after a number ("2 lb", "3 bunches"). Each must be followed by whitespace,
    /// so "2 green peppers" or "2 candy bars" are never read as units.
    static let unitPattern = [
        "lbs", "lb", "pounds", "pound", "ounces", "ounce", "oz",
        "grams", "gram", "gms", "gm", "g", "kgs", "kg", "kilos", "kilo",
        "litres", "litre", "liters", "liter", "ml", "l",
        "gallons", "gallon", "gal", "quarts", "quart", "qt", "pints", "pint", "pt",
        "packs", "pack", "pkg", "packets", "packet", "dozen", "doz",
        "bags", "bag", "bottles", "bottle", "cans", "can", "boxes", "box", "jars", "jar",
        "bunches", "bunch", "heads", "head", "loaves", "loaf", "cartons", "carton",
        "ct", "count", "pcs", "pc", "pieces", "piece", "tubs", "tub", "trays", "tray",
        "rolls", "roll", "sticks", "stick", "blocks", "block", "cases", "case",
    ].joined(separator: "|")

    /// Words after which a trailing number is part of the product name, not a quantity.
    static let trailingNumberLabels: Set<String> = [
        "size", "stage", "step", "no", "number", "gen", "generation", "version", "grade",
        "level", "type", "vol", "volume", "pack", "pk", "series", "model",
    ]

    private static func mapIntegerQty(qty: String, text: String, allowed: ClosedRange<Int>) -> Result? {
        guard let value = Int(qty), allowed.contains(value) else { return nil }
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.rangeOfCharacter(from: .letters) != nil else { return nil }
        return Result(
            quantityValue: value > 1 ? value : nil,
            quantityText: nil,
            itemText: cleaned
        )
    }

    private static func mapTrailingIntegerQty(_ groups: [String]) -> Result? {
        guard groups.count >= 2 else { return nil }
        let text = groups[0].trimmingCharacters(in: .whitespacesAndNewlines)
        let lastWord = text.split(whereSeparator: \.isWhitespace).last.map { $0.lowercased() } ?? ""
        guard !trailingNumberLabels.contains(lastWord) else { return nil }
        return mapIntegerQty(qty: groups[1], text: text, allowed: 2...99)
    }

    private static func mapFractionUnitQty(_ groups: [String]) -> Result? {
        guard groups.count >= 3 else { return nil }
        let amount = normalizeFraction(groups[0])
        let unit = groups[1].lowercased()
        let rest = groups[2].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rest.isEmpty else { return nil }
        return Result(quantityValue: nil, quantityText: "\(amount) \(unit)", itemText: rest)
    }

    private static func mapFractionOnly(_ groups: [String]) -> Result? {
        guard groups.count >= 2 else { return nil }
        let rest = groups[1].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rest.isEmpty, rest.rangeOfCharacter(from: .letters) != nil else { return nil }
        return Result(quantityValue: nil, quantityText: normalizeFraction(groups[0]), itemText: rest)
    }

    private static func normalizeFraction(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: #"\s*/\s*"#, with: "/", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func mapUnitQty(_ groups: [String]) -> Result? {
        guard groups.count >= 3 else { return nil }
        let amount = groups[0]
        let unit = groups[1].lowercased()
        let rest = groups[2].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rest.isEmpty else { return nil }

        let quantityText = "\(amount) \(unit)"
        let intValue = Int(amount.split(separator: ".").first ?? "")
        return Result(
            quantityValue: intValue.flatMap { $0 > 1 ? $0 : nil },
            quantityText: quantityText,
            itemText: rest
        )
    }

    private static func mapAttachedUnitQty(_ groups: [String]) -> Result? {
        guard groups.count >= 3 else { return nil }
        let amount = groups[0]
        let unit = groups[1].lowercased()
        let rest = groups[2].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rest.isEmpty else { return nil }

        let quantityText = "\(amount)\(unit)"
        let intValue = Int(amount.split(separator: ".").first ?? "")
        return Result(
            quantityValue: intValue.flatMap { $0 > 1 ? $0 : nil },
            quantityText: quantityText,
            itemText: rest
        )
    }

    private static func captureGroups(
        pattern: String,
        in text: String,
        options: NSRegularExpression.Options = []
    ) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range), match.numberOfRanges > 1 else {
            return nil
        }

        var groups: [String] = []
        for index in 1 ..< match.numberOfRanges {
            guard let swiftRange = Range(match.range(at: index), in: text) else { return nil }
            groups.append(String(text[swiftRange]))
        }
        return groups
    }
}
