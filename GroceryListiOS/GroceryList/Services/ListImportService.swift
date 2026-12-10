import Foundation
import SwiftData

enum ListImportService {
    /// Imported items whose name matches an item still open on `list` (same rule as quick
    /// add: case, spacing and simple plurals are ignored). Checked-off items, on either
    /// side, don't count.
    static func duplicates(in imported: [ImportedListItem], against list: GroceryList) -> [ImportedListItem] {
        let openKeys = DuplicateItemDetector.openItemKeys(in: list)
        guard !openKeys.isEmpty else { return [] }
        return imported.filter { !$0.isCompleted && openKeys.contains(DuplicateItemDetector.matchKey(for: $0.name)) }
    }

    /// Adds the imported items after the list's existing items. Nothing on the list is
    /// changed or merged. With `skippingDuplicates` (the user's explicit choice), items
    /// matching an open item are left out; otherwise every imported item is added.
    @discardableResult
    static func addItems(
        _ imported: [ImportedListItem],
        to list: GroceryList,
        skippingDuplicates: Bool = false,
        context: ModelContext
    ) -> (added: Int, skipped: Int) {
        let skippedIds = skippingDuplicates
            ? Set(duplicates(in: imported, against: list).map(\.id))
            : []
        let toAdd = imported.filter { !skippedIds.contains($0.id) }
        guard !toAdd.isEmpty else { return (0, skippedIds.count) }

        var sortOrder = (list.items.filter { !$0.isArchived }.map(\.sortOrder).max() ?? -1) + 1
        for entry in toAdd {
            let item = makeItem(from: entry, sortOrder: sortOrder, list: list)
            context.insert(item)
            list.items.append(item)
            sortOrder += 1
        }
        list.updatedAt = .now
        PersistenceService.save(context: context, operation: "add imported items")
        return (toAdd.count, skippedIds.count)
    }

    /// Everything needed to put a list back the way it was before a replace-import.
    struct ReplaceUndo: Sendable {
        let listId: UUID
        let listName: String
        let removed: [DeletedItemSnapshot]
        let insertedIds: [UUID]
    }

    /// Replaces every item in `list` with `imported`.
    /// Returns an undo record; callers must offer it to the user (see `undoReplace`).
    @discardableResult
    static func replaceItems(
        _ imported: [ImportedListItem],
        in list: GroceryList,
        context: ModelContext
    ) -> ReplaceUndo {
        let existing = list.items
        let removed = existing.map(DeletedItemSnapshot.init(item:))
        for item in existing {
            context.delete(item)
        }
        list.items.removeAll()

        var insertedIds: [UUID] = []
        for (index, entry) in imported.enumerated() {
            let item = makeItem(from: entry, sortOrder: index, list: list)
            context.insert(item)
            list.items.append(item)
            insertedIds.append(item.id)
        }
        list.updatedAt = .now
        PersistenceService.save(context: context, operation: "replace imported items")
        return ReplaceUndo(listId: list.id, listName: list.name, removed: removed, insertedIds: insertedIds)
    }

    /// Reverts a replace-import: removes the imported items and restores the originals.
    @discardableResult
    static func undoReplace(_ undo: ReplaceUndo, in list: GroceryList, context: ModelContext) -> Bool {
        guard list.id == undo.listId else { return false }
        let inserted = Set(undo.insertedIds)
        for item in list.items where inserted.contains(item.id) {
            context.delete(item)
        }
        list.items.removeAll { inserted.contains($0.id) }
        for snapshot in undo.removed.sorted(by: { $0.sortOrder < $1.sortOrder }) {
            GroceryItemService.restoreItem(snapshot, to: list, context: context)
        }
        list.updatedAt = .now
        return PersistenceService.save(context: context, operation: "undo replace import")
    }

    private static func makeItem(
        from entry: ImportedListItem,
        sortOrder: Int,
        list: GroceryList
    ) -> GroceryItem {
        let normalized = CategoryLearningService.normalize(entry.name)
        return GroceryItem(
            name: entry.name,
            normalizedName: normalized,
            quantityValue: entry.quantityValue,
            quantityText: entry.quantityText,
            categoryId: entry.categoryId,
            storeId: entry.storeId,
            isCompleted: entry.isCompleted,
            iconName: ItemEmojiCatalog.emoji(for: normalized),
            imageAssetName: ProductImageCatalog.assetName(for: normalized),
            sortOrder: sortOrder,
            notes: entry.notes,
            completedAt: entry.isCompleted ? .now : nil,
            list: list
        )
    }
}
