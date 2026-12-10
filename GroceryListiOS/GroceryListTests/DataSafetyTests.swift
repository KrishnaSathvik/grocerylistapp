import XCTest
import SwiftData
@testable import GroceryList

/// Groceries 2.0 Phase 1: import replace/undo, backup/restore, schema + recovery helpers.
final class ReplaceImportUndoTests: XCTestCase {
    @MainActor
    func testReplaceReturnsUndoThatRestoresOriginalItems() throws {
        let container = try ModelContainerSetup.makeContainer(inMemory: true)
        let context = container.mainContext
        let list = GroceryList(name: "Weekly")
        context.insert(list)
        let milk = GroceryItem(name: "Milk", quantityText: "1 gal", categoryId: "dairy", sortOrder: 0, notes: "2%", list: list)
        let bread = GroceryItem(name: "Bread", categoryId: "bakery", isCompleted: true, sortOrder: 1, list: list)
        context.insert(milk)
        context.insert(bread)
        list.items = [milk, bread]
        let originalIds = Set([milk.id, bread.id])

        let undo = ListImportService.replaceItems(
            [ImportedListItem(name: "Eggs", quantityValue: nil, categoryId: "dairy", storeId: nil, isCompleted: false)],
            in: list,
            context: context
        )
        XCTAssertEqual(undo.listId, list.id)
        XCTAssertEqual(undo.removed.count, 2)
        XCTAssertEqual(list.items.map(\.name), ["Eggs"])

        XCTAssertTrue(ListImportService.undoReplace(undo, in: list, context: context))
        XCTAssertEqual(Set(list.items.map(\.id)), originalIds)
        let restoredMilk = try XCTUnwrap(list.items.first { $0.name == "Milk" })
        XCTAssertEqual(restoredMilk.quantityText, "1 gal")
        XCTAssertEqual(restoredMilk.notes, "2%")
        XCTAssertTrue(try XCTUnwrap(list.items.first { $0.name == "Bread" }).isCompleted)
    }

    @MainActor
    func testUndoRefusesADifferentList() throws {
        let container = try ModelContainerSetup.makeContainer(inMemory: true)
        let context = container.mainContext
        let first = GroceryList(name: "A")
        let second = GroceryList(name: "B")
        context.insert(first)
        context.insert(second)
        let undo = ListImportService.replaceItems([], in: first, context: context)
        XCTAssertFalse(ListImportService.undoReplace(undo, in: second, context: context))
    }

    @MainActor
    func testImportCoordinatorReportsUnreachableShortLinkSynchronously() {
        let coordinator = ImportCoordinator()
        XCTAssertFalse(coordinator.load(from: "https://smartgrocerylists.app/s/AbCdEf"))
        XCTAssertEqual(coordinator.statusMessage, ImportCoordinator.shortLinkUnavailableMessage)
        XCTAssertNil(coordinator.pendingItems)
    }
}

final class BackupServiceTests: XCTestCase {
    @MainActor
    private func makePopulatedContext() throws -> (ModelContainer, ModelContext) {
        let container = try ModelContainerSetup.makeContainer(inMemory: true)
        let context = container.mainContext
        let list = GroceryList(name: "Costco Run", listDescription: "Monthly", sortOrder: 0, iconName: "cart.fill", tintHex: "#4A7C59")
        context.insert(list)
        let paneer = GroceryItem(name: "paneer", quantityValue: 500, quantityText: "500 g", categoryId: "dairy", storeId: "costco", sortOrder: 0, notes: "malai", list: list)
        let rice = GroceryItem(name: "basmati rice", categoryId: "pantry", isCompleted: true, sortOrder: 1, completedAt: .now, list: list)
        context.insert(paneer)
        context.insert(rice)
        list.items = [paneer, rice]
        context.insert(GroceryStore(id: "local-market", label: "Local Market", colorHex: "#3D7EA6", isCustom: true, sortOrder: 99))
        context.insert(CategoryLearningRule(normalizedItemName: "kewpie", categoryId: "condiments"))
        try context.save()
        return (container, context)
    }

    @MainActor
    func testRoundTripIntoEmptyStoreRestoresEverything() throws {
        let (sourceContainer, source) = try makePopulatedContext()
        defer { _ = sourceContainer }
        let backup = try BackupService.makeBackup(context: source)
        XCTAssertEqual(backup.format, GroceriesBackup.formatIdentifier)
        XCTAssertEqual(backup.customStores.map(\.id), ["local-market"])

        let data = try BackupService.encode(backup)
        let decoded = try BackupService.decode(data)
        XCTAssertEqual(decoded.lists.count, 1)

        let targetContainer = try ModelContainerSetup.makeContainer(inMemory: true)
        let target = targetContainer.mainContext
        let preview = BackupService.preview(decoded, context: target)
        XCTAssertEqual(preview.listsAdded, 1)
        XCTAssertEqual(preview.itemsAdded, 2)
        XCTAssertEqual(try target.fetch(FetchDescriptor<GroceryList>()).count, 0, "preview must not change anything")

        let summary = BackupService.restore(decoded, context: target)
        XCTAssertEqual(summary, preview)
        let lists = try target.fetch(FetchDescriptor<GroceryList>())
        XCTAssertEqual(lists.count, 1)
        let paneer = try XCTUnwrap(lists[0].items.first { $0.name == "paneer" })
        XCTAssertEqual(paneer.quantityText, "500 g")
        XCTAssertEqual(paneer.storeId, "costco")
        XCTAssertEqual(paneer.notes, "malai")
        XCTAssertEqual(try target.fetch(FetchDescriptor<GroceryStore>()).filter(\.isCustom).map(\.label), ["Local Market"])
        XCTAssertEqual(try target.fetch(FetchDescriptor<CategoryLearningRule>()).map(\.categoryId), ["condiments"])
    }

    @MainActor
    func testRestoreIntoSameStoreSkipsExistingListsAndChangesNothing() throws {
        let (container, context) = try makePopulatedContext()
        defer { _ = container }
        let backup = try BackupService.makeBackup(context: context)
        let list = try XCTUnwrap(try context.fetch(FetchDescriptor<GroceryList>()).first)
        list.name = "Renamed after backup"

        let summary = BackupService.restore(backup, context: context)
        XCTAssertEqual(summary.listsAdded, 0)
        XCTAssertEqual(summary.listsSkipped, 1)
        XCTAssertTrue(summary.isEmpty)
        let lists = try context.fetch(FetchDescriptor<GroceryList>())
        XCTAssertEqual(lists.count, 1)
        XCTAssertEqual(lists[0].name, "Renamed after backup", "restore must never overwrite")
        XCTAssertEqual(lists[0].items.count, 2)
    }

    @MainActor
    func testRestoredItemsGetNewIdsWhenIdIsAlreadyUsed() throws {
        let (container, context) = try makePopulatedContext()
        defer { _ = container }
        var backup = try BackupService.makeBackup(context: context)
        // Same items, but in a list the device doesn't have (e.g. items moved since the backup).
        backup.lists[0].id = UUID()
        let existingItemIds = Set(try context.fetch(FetchDescriptor<GroceryItem>()).map(\.id))

        BackupService.restore(backup, context: context)
        let lists = try context.fetch(FetchDescriptor<GroceryList>())
        XCTAssertEqual(lists.count, 2)
        let restored = try XCTUnwrap(lists.first { $0.id == backup.lists[0].id })
        XCTAssertEqual(restored.items.count, 2)
        XCTAssertTrue(Set(restored.items.map(\.id)).isDisjoint(with: existingItemIds))
        let original = try XCTUnwrap(lists.first { $0.id != backup.lists[0].id })
        XCTAssertEqual(original.items.count, 2, "original items must stay in their list")
    }

    func testDecodeRejectsOtherJSONAndNewerVersions() throws {
        XCTAssertThrowsError(try BackupService.decode(Data(#"{"hello":"world"}"#.utf8))) { error in
            XCTAssertEqual(error as? BackupService.BackupError, .notABackup)
        }
        let newer = #"{"format":"\#(GroceriesBackup.formatIdentifier)","version":99}"#
        XCTAssertThrowsError(try BackupService.decode(Data(newer.utf8))) { error in
            XCTAssertEqual(error as? BackupService.BackupError, .newerVersion(99))
        }
    }
}

final class PersistenceRecoveryTests: XCTestCase {
    func testStoreSideFilesUseSQLiteNaming() {
        let names = ModelContainerSetup.storeFileURLs.map(\.lastPathComponent)
        XCTAssertEqual(names.count, 4)
        XCTAssertTrue(names[1].hasSuffix(".store-wal"))
        XCTAssertTrue(names[2].hasSuffix(".store-shm"))
    }

    func testSchemaIsVersionOne() {
        XCTAssertEqual(GroceriesSchemaV1.versionIdentifier, Schema.Version(1, 0, 0))
        XCTAssertEqual(GroceriesMigrationPlan.schemas.count, 1)
    }
}
