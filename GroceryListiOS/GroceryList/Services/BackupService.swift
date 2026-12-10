import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Portable JSON backup of everything the user created: lists, items, custom stores,
/// custom categories, category order, and learned category corrections.
///
/// Restore is strictly additive — it never deletes or overwrites anything on the device:
/// - Lists that already exist (same id) are skipped.
/// - Items whose id is already used get a new id (SwiftData `.unique` would otherwise upsert).
/// - Custom stores, custom categories and learned rules are only added when missing.
struct GroceriesBackup: Codable, Equatable {
    static let formatIdentifier = "com.krishnasathvik.groceries.backup"
    static let currentVersion = 1

    var format: String
    var version: Int
    var exportedAt: Date
    var appVersion: String?
    var lists: [BackupList]
    var customStores: [BackupStore]
    var customCategories: [CategoryService.CategoryInfo]
    var categoryOrder: [String]?
    var learningRules: [BackupRule]
    /// Added in 2.0; absent in older backups.
    var recentGroceries: [RecentGroceryEntry]? = nil

    struct BackupList: Codable, Equatable {
        var id: UUID
        var name: String
        var listDescription: String?
        var createdAt: Date
        var updatedAt: Date
        var sortOrder: Int
        var isArchived: Bool
        var iconName: String
        var tintHex: String
        var items: [BackupItem]
    }

    struct BackupItem: Codable, Equatable {
        var id: UUID
        var name: String
        var normalizedName: String
        var quantityValue: Int?
        var quantityText: String?
        var categoryId: String
        var storeId: String?
        var isCompleted: Bool
        var isArchived: Bool
        var iconName: String?
        var imageAssetName: String?
        var sortOrder: Int
        var notes: String?
        var createdAt: Date
        var completedAt: Date?
    }

    struct BackupStore: Codable, Equatable {
        var id: String
        var label: String
        var domain: String?
        var colorHex: String
        var iconSymbol: String?
        var sortOrder: Int
    }

    struct BackupRule: Codable, Equatable {
        var normalizedItemName: String
        var categoryId: String
        var useCount: Int
        var updatedAt: Date
    }
}

enum BackupService {
    enum BackupError: LocalizedError, Equatable {
        case notABackup
        case newerVersion(Int)
        case tooLarge

        var errorDescription: String? {
            switch self {
            case .notABackup:
                return "This file isn't a Groceries backup."
            case .newerVersion:
                return "This backup was made by a newer version of Groceries. Update the app, then try again."
            case .tooLarge:
                return "This file is too large to be a Groceries backup."
            }
        }
    }

    struct RestoreSummary: Equatable {
        var listsAdded = 0
        var listsSkipped = 0
        var itemsAdded = 0
        var storesAdded = 0
        var categoriesAdded = 0
        var rulesAdded = 0
        var recentGroceriesAdded = 0

        var isEmpty: Bool {
            listsAdded == 0 && storesAdded == 0 && categoriesAdded == 0 && rulesAdded == 0
                && recentGroceriesAdded == 0
        }
    }

    static let maxBackupBytes = 20 * 1024 * 1024

    // MARK: Export

    @MainActor
    static func makeBackup(
        context: ModelContext,
        now: Date = .now,
        historyStore: RecentGroceriesStore = .shared
    ) throws -> GroceriesBackup {
        let lists = try context.fetch(FetchDescriptor<GroceryList>(sortBy: [SortDescriptor(\.sortOrder)]))
        let stores = try context.fetch(FetchDescriptor<GroceryStore>(sortBy: [SortDescriptor(\.sortOrder)]))
        let rules = try context.fetch(FetchDescriptor<CategoryLearningRule>())

        return GroceriesBackup(
            format: GroceriesBackup.formatIdentifier,
            version: GroceriesBackup.currentVersion,
            exportedAt: now,
            appVersion: AppSupport.appVersion,
            lists: lists.map { list in
                GroceriesBackup.BackupList(
                    id: list.id,
                    name: list.name,
                    listDescription: list.listDescription,
                    createdAt: list.createdAt,
                    updatedAt: list.updatedAt,
                    sortOrder: list.sortOrder,
                    isArchived: list.isArchived,
                    iconName: list.iconName,
                    tintHex: list.tintHex,
                    items: list.items.sorted { $0.sortOrder < $1.sortOrder }.map { item in
                        GroceriesBackup.BackupItem(
                            id: item.id,
                            name: item.name,
                            normalizedName: item.normalizedName,
                            quantityValue: item.quantityValue,
                            quantityText: item.quantityText,
                            categoryId: item.categoryId,
                            storeId: item.storeId,
                            isCompleted: item.isCompleted,
                            isArchived: item.isArchived,
                            iconName: item.iconName,
                            imageAssetName: item.imageAssetName,
                            sortOrder: item.sortOrder,
                            notes: item.notes,
                            createdAt: item.createdAt,
                            completedAt: item.completedAt
                        )
                    }
                )
            },
            customStores: stores.filter(\.isCustom).map { store in
                GroceriesBackup.BackupStore(
                    id: store.id,
                    label: store.label,
                    domain: store.domain,
                    colorHex: store.colorHex,
                    iconSymbol: store.iconSymbol,
                    sortOrder: store.sortOrder
                )
            },
            customCategories: AppSettings.customCategories,
            categoryOrder: UserDefaults.standard.stringArray(forKey: AppSettings.Keys.categoryOrder),
            learningRules: rules.map { rule in
                GroceriesBackup.BackupRule(
                    normalizedItemName: rule.normalizedItemName,
                    categoryId: rule.categoryId,
                    useCount: rule.useCount,
                    updatedAt: rule.updatedAt
                )
            },
            recentGroceries: historyStore.entries
        )
    }

    static func encode(_ backup: GroceriesBackup) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(backup)
    }

    static func decode(_ data: Data) throws -> GroceriesBackup {
        guard data.count <= maxBackupBytes else { throw BackupError.tooLarge }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        struct Header: Decodable {
            let format: String?
            let version: Int?
        }
        guard let header = try? decoder.decode(Header.self, from: data),
              header.format == GroceriesBackup.formatIdentifier,
              let version = header.version else {
            throw BackupError.notABackup
        }
        guard version <= GroceriesBackup.currentVersion else {
            throw BackupError.newerVersion(version)
        }
        do {
            return try decoder.decode(GroceriesBackup.self, from: data)
        } catch {
            throw BackupError.notABackup
        }
    }

    static func suggestedFilename(now: Date = .now) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return "Groceries Backup \(formatter.string(from: now))"
    }

    // MARK: Restore

    /// What `restore` would do, without changing anything.
    @MainActor
    static func preview(_ backup: GroceriesBackup, context: ModelContext) -> RestoreSummary {
        plan(backup, context: context).summary
    }

    @MainActor
    @discardableResult
    static func restore(
        _ backup: GroceriesBackup,
        context: ModelContext,
        historyStore: RecentGroceriesStore = .shared
    ) -> RestoreSummary {
        let restorePlan = plan(backup, context: context, historyStore: historyStore)
        let existingItemIds = Set(((try? context.fetch(FetchDescriptor<GroceryItem>())) ?? []).map(\.id))
        let existingLists = (try? context.fetch(FetchDescriptor<GroceryList>())) ?? []
        var nextListOrder = (existingLists.map(\.sortOrder).max() ?? -1) + 1
        var usedItemIds = existingItemIds

        for entry in restorePlan.listsToAdd {
            let list = GroceryList(
                id: entry.id,
                name: entry.name,
                listDescription: entry.listDescription,
                createdAt: entry.createdAt,
                updatedAt: entry.updatedAt,
                sortOrder: nextListOrder,
                isArchived: entry.isArchived,
                iconName: entry.iconName,
                tintHex: entry.tintHex
            )
            nextListOrder += 1
            context.insert(list)

            for itemEntry in entry.items {
                let itemId = usedItemIds.contains(itemEntry.id) ? UUID() : itemEntry.id
                usedItemIds.insert(itemId)
                let item = GroceryItem(
                    id: itemId,
                    name: itemEntry.name,
                    normalizedName: itemEntry.normalizedName,
                    quantityValue: itemEntry.quantityValue,
                    quantityText: itemEntry.quantityText,
                    categoryId: itemEntry.categoryId,
                    storeId: itemEntry.storeId,
                    isCompleted: itemEntry.isCompleted,
                    isArchived: itemEntry.isArchived,
                    iconName: itemEntry.iconName,
                    imageAssetName: itemEntry.imageAssetName,
                    sortOrder: itemEntry.sortOrder,
                    notes: itemEntry.notes,
                    createdAt: itemEntry.createdAt,
                    completedAt: itemEntry.completedAt,
                    list: list
                )
                context.insert(item)
                list.items.append(item)
            }
        }

        for store in restorePlan.storesToAdd {
            context.insert(
                GroceryStore(
                    id: store.id,
                    label: store.label,
                    domain: store.domain,
                    colorHex: store.colorHex,
                    iconSymbol: store.iconSymbol,
                    isCustom: true,
                    sortOrder: store.sortOrder
                )
            )
        }

        for store in restorePlan.storesToAdd {
            StoreLabelRegistry.register(id: store.id, label: store.label)
        }

        for rule in restorePlan.rulesToAdd {
            context.insert(
                CategoryLearningRule(
                    normalizedItemName: rule.normalizedItemName,
                    categoryId: rule.categoryId,
                    useCount: rule.useCount,
                    updatedAt: rule.updatedAt
                )
            )
        }

        if !restorePlan.categoriesToAdd.isEmpty {
            AppSettings.customCategories = AppSettings.customCategories + restorePlan.categoriesToAdd
            var order = AppSettings.categoryOrder
            for category in restorePlan.categoriesToAdd where !order.contains(category.id) {
                order.append(category.id)
            }
            AppSettings.categoryOrder = order
        }

        PersistenceService.save(context: context, operation: "restore backup")
        var summary = restorePlan.summary
        if let history = backup.recentGroceries, !history.isEmpty {
            summary.recentGroceriesAdded = historyStore.merge(history)
        }

        return summary
    }

    private struct Plan {
        var listsToAdd: [GroceriesBackup.BackupList] = []
        var storesToAdd: [GroceriesBackup.BackupStore] = []
        var categoriesToAdd: [CategoryService.CategoryInfo] = []
        var rulesToAdd: [GroceriesBackup.BackupRule] = []
        var summary = RestoreSummary()
    }

    @MainActor
    private static func plan(
        _ backup: GroceriesBackup,
        context: ModelContext,
        historyStore: RecentGroceriesStore = .shared
    ) -> Plan {
        let existingListIds = Set(((try? context.fetch(FetchDescriptor<GroceryList>())) ?? []).map(\.id))
        let existingStoreIds = Set(((try? context.fetch(FetchDescriptor<GroceryStore>())) ?? []).map(\.id))
        let existingRuleNames = Set(((try? context.fetch(FetchDescriptor<CategoryLearningRule>())) ?? []).map(\.normalizedItemName))
        let existingCategoryIds = Set(CategoryService.allCategories().map(\.id))

        var plan = Plan()
        var seenListIds = existingListIds
        for list in backup.lists {
            if seenListIds.contains(list.id) {
                plan.summary.listsSkipped += 1
                continue
            }
            seenListIds.insert(list.id)
            plan.listsToAdd.append(list)
            plan.summary.listsAdded += 1
            plan.summary.itemsAdded += list.items.count
        }

        var seenStoreIds = existingStoreIds
        for store in backup.customStores where !seenStoreIds.contains(store.id) {
            seenStoreIds.insert(store.id)
            plan.storesToAdd.append(store)
        }
        plan.summary.storesAdded = plan.storesToAdd.count

        var seenCategoryIds = existingCategoryIds
        for category in backup.customCategories where !seenCategoryIds.contains(category.id) {
            seenCategoryIds.insert(category.id)
            plan.categoriesToAdd.append(category)
        }
        plan.summary.categoriesAdded = plan.categoriesToAdd.count

        var seenRuleNames = existingRuleNames
        for rule in backup.learningRules where !seenRuleNames.contains(rule.normalizedItemName) {
            seenRuleNames.insert(rule.normalizedItemName)
            plan.rulesToAdd.append(rule)
        }
        plan.summary.rulesAdded = plan.rulesToAdd.count

        let knownHistoryKeys = Set(historyStore.entries.map(\.matchKey))
        plan.summary.recentGroceriesAdded = Set(
            (backup.recentGroceries ?? []).map(\.matchKey)
        ).subtracting(knownHistoryKeys).count

        return plan
    }
}

/// File wrapper used by `.fileExporter` / `.fileImporter`.
struct GroceriesBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw BackupService.BackupError.notABackup
        }
        self.data = data
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
