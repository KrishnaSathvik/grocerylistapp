import Foundation
import SwiftData

/// Finds items the user is about to add that are still waiting to be picked up on the
/// list. Picked-up items don't count: buying something again is normal.
enum DuplicateItemDetector {
    struct Match: Equatable {
        /// The name as typed in this add ("Tomatoes").
        let name: String
        let matchKey: String
    }

    /// Lower-cased, whitespace-collapsed name with a simple singular form of the last
    /// word, so "Tomatoes" matches "tomato" and "eggs" matches "Egg". Different
    /// products ("whole milk" vs "milk") stay different.
    static func matchKey(for name: String) -> String {
        let words = name
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard let last = words.last else { return "" }
        return (words.dropLast() + [singular(last)]).joined(separator: " ")
    }

    /// Plurals whose singular ends in "-ie" rather than "-y".
    private static let ieWords: Set<String> = [
        "pies", "cookies", "brownies", "veggies", "smoothies", "goodies", "hoagies",
        "birdies", "rookies", "sweeties", "zombies", "movies", "calories",
    ]

    static func singular(_ word: String) -> String {
        guard word.count > 3 else { return word }
        if ieWords.contains(word) { return String(word.dropLast()) }
        if word.hasSuffix("ies") { return String(word.dropLast(3)) + "y" }
        if word.hasSuffix("oes") { return String(word.dropLast(2)) }
        for ending in ["ches", "shes", "sses", "xes", "zes"] where word.hasSuffix(ending) {
            return String(word.dropLast(2))
        }
        if word.hasSuffix("s"), !word.hasSuffix("ss"), !word.hasSuffix("us"), !word.hasSuffix("is") {
            return String(word.dropLast())
        }
        return word
    }

    static func openItemKeys(in list: GroceryList) -> Set<String> {
        Set(list.items.filter { !$0.isArchived && !$0.isCompleted }.map { matchKey(for: $0.name) })
    }

    /// Parsed items from `input` that are already open on `list`, plus how many items the
    /// input contains in total. Repeats within one input are left alone.
    static func duplicates(
        forInput input: String,
        in list: GroceryList,
        context: ModelContext
    ) -> (matches: [Match], total: Int) {
        let parsed = MultiItemInputParser.parse(
            input,
            learningRules: CategoryLearningService.fetchRules(context: context),
            stores: StoreService.storeDefinitions(context: context)
        )
        let open = openItemKeys(in: list)
        let matches: [Match] = parsed.compactMap { item in
            let key = matchKey(for: item.name)
            guard !key.isEmpty, open.contains(key) else { return nil }
            return Match(name: item.name, matchKey: key)
        }
        return (matches, parsed.count)
    }
}

/// A quick add waiting for the user's answer about duplicates.
struct PendingDuplicateAdd: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let matches: [DuplicateItemDetector.Match]
    let totalCount: Int

    var allAreDuplicates: Bool { matches.count >= totalCount }

    var title: String {
        if matches.count == 1 {
            return "“\(matches[0].name)” is already on this list"
        }
        return "\(matches.count) items are already on this list"
    }

    var message: String {
        let names = matches.map(\.name).joined(separator: ", ")
        if allAreDuplicates {
            return matches.count == 1 ? "Add it again?" : "\(names). Add them again?"
        }
        return "\(names). Add everything, or only the new items?"
    }

    var skipKeys: Set<String> { Set(matches.map(\.matchKey)) }
}
