import SwiftData
import XCTest
@testable import GroceryList

/// Fixes made before release validation: check-off settling, duplicate-safe import and move.
@MainActor
final class ReleaseHardeningTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!
    private var historyURL: URL!
    private var history: RecentGroceriesStore!

    override func setUp() async throws {
        container = try ModelContainerSetup.makeContainer(inMemory: true)
        context = container.mainContext
        historyURL = FileManager.default.temporaryDirectory.appending(path: "rh-\(UUID().uuidString).json")
        history = RecentGroceriesStore(fileURL: historyURL)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: historyURL)
        context = nil
        container = nil
    }

    private func makeList(_ name: String, items: [String]) throws -> GroceryList {
        let list = try XCTUnwrap(GroceryListService.createList(name: name, context: context))
        for item in items {
            GroceryItemService.addItems(name: item, to: list, context: context)
        }
        return list
    }

    private func item(_ name: String, in list: GroceryList) throws -> GroceryItem {
        try XCTUnwrap(list.items.first { $0.name.lowercased() == name.lowercased() })
    }

    // MARK: Check-off settling

    func testCheckedItemStaysInPlaceThenSettles() async throws {
        let list = try makeList("Settle", items: ["milk"])
        let milk = try item("milk", in: list)
        let settler = CompletionSettler(delay: .milliseconds(50))

        GroceryItemService.toggleComplete(milk, context: context, historyStore: history)
        settler.itemToggled(milk)
        XCTAssertTrue(milk.isCompleted, "the check itself is saved immediately")
        XCTAssertTrue(settler.contains(milk))

        try await Task.sleep(for: .milliseconds(400))
        XCTAssertFalse(settler.contains(milk))
    }

    func testUncheckWhileSettlingStopsSettling() async throws {
        let list = try makeList("Undo", items: ["eggs"])
        let eggs = try item("eggs", in: list)
        let settler = CompletionSettler(delay: .seconds(5))

        GroceryItemService.toggleComplete(eggs, context: context, historyStore: history)
        settler.itemToggled(eggs)
        GroceryItemService.toggleComplete(eggs, context: context, historyStore: history)
        settler.itemToggled(eggs)
        XCTAssertFalse(eggs.isCompleted)
        XCTAssertFalse(settler.contains(eggs))
    }

    func testSettleAllClearsImmediately() throws {
        let list = try makeList("All", items: ["tea"])
        let tea = try item("tea", in: list)
        let settler = CompletionSettler(delay: .seconds(5))
        GroceryItemService.toggleComplete(tea, context: context, historyStore: history)
        settler.itemToggled(tea)
        settler.settleAll()
        XCTAssertFalse(settler.contains(tea))
    }

    // MARK: Import duplicates

    func testImportFindsOnlyOpenDuplicates() throws {
        let list = try makeList("Home", items: ["Milk", "bread"])
        GroceryItemService.toggleComplete(try item("bread", in: list), context: context, historyStore: history)
        let imported = [
            ImportedListItem(name: "milk", quantityValue: nil, categoryId: "dairy", storeId: nil, isCompleted: false),
            ImportedListItem(name: "Bread", quantityValue: nil, categoryId: "bakery", storeId: nil, isCompleted: false),
            ImportedListItem(name: "apples", quantityValue: nil, categoryId: "produce", storeId: nil, isCompleted: false),
        ]
        XCTAssertEqual(ListImportService.duplicates(in: imported, against: list).map(\.name), ["milk"])
    }

    func testImportAddsEverythingByDefault() throws {
        let list = try makeList("Home", items: ["milk"])
        let imported = [
            ImportedListItem(name: "Milk", quantityValue: 2, categoryId: "dairy", storeId: nil, isCompleted: false),
            ImportedListItem(name: "eggs", quantityValue: nil, categoryId: "dairy", storeId: nil, isCompleted: false),
        ]
        let result = ListImportService.addItems(imported, to: list, context: context)
        XCTAssertEqual(result.added, 2)
        XCTAssertEqual(result.skipped, 0)
        XCTAssertEqual(list.items.filter { $0.name.lowercased() == "milk" }.count, 2, "no silent merge")
    }

    func testImportSkipsDuplicatesOnlyWhenAsked() throws {
        let list = try makeList("Home", items: ["milk"])
        let original = try item("milk", in: list)
        let imported = [
            ImportedListItem(name: "Milk", quantityValue: 2, categoryId: "dairy", storeId: nil, isCompleted: false),
            ImportedListItem(name: "eggs", quantityValue: nil, categoryId: "dairy", storeId: nil, isCompleted: false),
        ]
        let result = ListImportService.addItems(imported, to: list, skippingDuplicates: true, context: context)
        XCTAssertEqual(result.added, 1)
        XCTAssertEqual(result.skipped, 1)
        XCTAssertEqual(list.items.count, 2)
        XCTAssertNil(original.quantityValue, "the existing item is not changed")
    }

    // MARK: Move duplicates

    func testMoveDetectsOpenDuplicatesOnTarget() throws {
        let source = try makeList("Source", items: ["milk", "eggs", "rice"])
        let target = try makeList("Target", items: ["Milk", "rice"])
        GroceryItemService.toggleComplete(try item("rice", in: target), context: context, historyStore: history)
        let duplicates = GroceryItemService.duplicatesWhenMoving(source.items, to: target)
        XCTAssertEqual(duplicates.map { $0.name.lowercased() }, ["milk"])
    }

    func testMoveAllKeepsBothEntries() throws {
        let source = try makeList("Source", items: ["milk", "eggs"])
        let target = try makeList("Target", items: ["milk"])
        let viewModel = ListDetailViewModel()
        viewModel.selectedItemIds = Set(source.items.map(\.id))
        viewModel.assignSelected(to: target, from: source, context: context)
        XCTAssertTrue(source.items.isEmpty)
        XCTAssertEqual(target.items.filter { $0.name.lowercased() == "milk" }.count, 2)
        XCTAssertEqual(target.items.count, 3)
    }

    func testMoveOnlyOthersLeavesDuplicatesBehind() throws {
        let source = try makeList("Source", items: ["milk", "eggs"])
        let target = try makeList("Target", items: ["milk"])
        let viewModel = ListDetailViewModel()
        viewModel.selectedItemIds = Set(source.items.map(\.id))
        viewModel.assignSelected(to: target, from: source, skippingDuplicates: true, context: context)
        XCTAssertEqual(source.items.map { $0.name.lowercased() }, ["milk"], "duplicate stays where it was, not deleted")
        XCTAssertEqual(Set(target.items.map { $0.name.lowercased() }), ["milk", "eggs"])
        XCTAssertEqual(target.items.count, 2)
    }
}
