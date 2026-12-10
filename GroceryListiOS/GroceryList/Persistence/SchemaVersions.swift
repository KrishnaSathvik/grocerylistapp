import Foundation
import SwiftData

/// Version 1 of the persisted schema — exactly the shape shipped in Groceries 1.0.1 (build 4).
///
/// Rules for future changes (see docs/groceries-v2/TECHNICAL_CHANGES.md):
/// - Never rename or retype a stored property in place.
/// - Before changing a model, copy today's model classes into this enum as nested
///   types (so V1 stays frozen), add `GroceriesSchemaV2` with the new shape, and
///   append a `MigrationStage` to `GroceriesMigrationPlan`.
/// - Additive optional / defaulted properties and brand-new models can use a
///   `.lightweight` stage.
/// - Every new stage needs an upgrade test from a real 1.0.1 store.
enum GroceriesSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)

    static var models: [any PersistentModel.Type] {
        [
            GroceryList.self,
            GroceryItem.self,
            GroceryStore.self,
            CategoryLearningRule.self,
        ]
    }
}

enum GroceriesMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] {
        [GroceriesSchemaV1.self]
    }

    static var stages: [MigrationStage] {
        []
    }
}
