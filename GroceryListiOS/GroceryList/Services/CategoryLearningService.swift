import Foundation
import SwiftData

enum CategoryLearningService {
    static func normalize(_ text: String) -> String {
        text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func fetchRules(context: ModelContext) -> [CategoryLearningRule] {
        let descriptor = FetchDescriptor<CategoryLearningRule>(
            sortBy: [SortDescriptor(\CategoryLearningRule.updatedAt, order: .reverse)]
        )
        return (try? context.fetch(descriptor)) ?? []
    }

    static func record(
        normalizedName: String,
        categoryId: String,
        context: ModelContext
    ) {
        let key = normalize(normalizedName)
        guard !key.isEmpty, categoryId != "misc" else { return }

        let descriptor = FetchDescriptor<CategoryLearningRule>(
            predicate: #Predicate { $0.normalizedItemName == key }
        )

        if let existing = try? context.fetch(descriptor).first {
            existing.categoryId = categoryId
            existing.useCount += 1
            existing.updatedAt = .now
        } else {
            context.insert(
                CategoryLearningRule(
                    normalizedItemName: key,
                    categoryId: categoryId
                )
            )
        }
        PersistenceService.save(context: context, operation: "record category learning")
    }

    /// Removes the learned rule for exactly this name (used when the user moves an item back
    /// to the category keyword detection already gives, so a stale correction can't linger).
    static func forget(normalizedName: String, context: ModelContext) {
        let key = normalize(normalizedName)
        guard !key.isEmpty else { return }
        let descriptor = FetchDescriptor<CategoryLearningRule>(
            predicate: #Predicate { $0.normalizedItemName == key }
        )
        let matches = (try? context.fetch(descriptor)) ?? []
        guard !matches.isEmpty else { return }
        for rule in matches {
            context.delete(rule)
        }
        PersistenceService.save(context: context, operation: "forget category learning")
    }

    static func learnedCategory(
        for text: String,
        rules: [CategoryLearningRule]
    ) -> String? {
        let normalized = normalize(text)
        guard !normalized.isEmpty else { return nil }

        if let exact = rules.first(where: {
            $0.normalizedItemName == normalized && $0.categoryId != "misc"
        }) {
            return exact.categoryId
        }

        // A learned name applies to longer names that contain it as whole words
        // ("paneer" → "malai paneer"), never to fragments of other words
        // ("tea" must not match "steak"; "ham" must not match "shampoo") and never the
        // other way round ("eggplant" must not make "egg" produce).
        let nameTokens = CategoryDetectionService.tokens(in: normalized)
        guard !nameTokens.isEmpty else { return nil }

        var bestRule: CategoryLearningRule?
        var bestLength = 0

        for rule in rules {
            guard rule.categoryId != "misc" else { continue }
            let learnedTokens = CategoryDetectionService.tokens(in: rule.normalizedItemName)
            guard !learnedTokens.isEmpty, learnedTokens.count < nameTokens.count else { continue }
            guard learnedTokens.joined().count >= 3 else { continue }
            guard CategoryDetectionService.keywordMatches(
                nameTokens: nameTokens,
                keyword: learnedTokens.joined(separator: " ")
            ) else { continue }

            let length = learnedTokens.joined(separator: " ").count
            guard length > bestLength else { continue }
            bestRule = rule
            bestLength = length
        }

        return bestRule?.categoryId
    }

    static func resetAll(context: ModelContext) {
        let descriptor = FetchDescriptor<CategoryLearningRule>()
        let rules = (try? context.fetch(descriptor)) ?? []
        for rule in rules {
            context.delete(rule)
        }
        PersistenceService.save(context: context, operation: "reset category learning")
    }
}
