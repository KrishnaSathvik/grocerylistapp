import SwiftData
import SwiftUI
import UIKit
import XCTest
@testable import GroceryList

/// Regression tests for the Groceries 2.0 Phase 3 UX fixes (see docs/groceries-v2).
@MainActor
final class UXFixTests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!

    override func setUp() async throws {
        container = try ModelContainerSetup.makeContainer(inMemory: true)
        context = container.mainContext
        StoreLabelRegistry.update([:])
    }

    override func tearDown() async throws {
        StoreLabelRegistry.update([:])
        context = nil
        container = nil
    }

    // MARK: U-3 custom store labels

    func testCustomStoreShowsItsLabelNotSlug() {
        guard case .added(let info) = StoreService.addCustomStore(label: "local market", context: context) else {
            return XCTFail("Expected the store to be added")
        }
        XCTAssertEqual(info.id, "local-market")
        XCTAssertEqual(SeedData.storeLabel(for: "local-market"), info.label)
        XCTAssertNotEqual(SeedData.storeLabel(for: "local-market"), "Local-Market")
    }

    func testRegistryRefreshesFromStoredStores() {
        context.insert(GroceryStore(id: "ravis-corner", label: "Ravi's Corner", colorHex: "#123456", isCustom: true))
        try? context.save()
        StoreLabelRegistry.update([:])
        StoreLabelRegistry.refresh(context: context)
        XCTAssertEqual(SeedData.storeLabel(for: "ravis-corner"), "Ravi's Corner")
    }

    func testUnknownStoreIdGetsReadableFallback() {
        XCTAssertEqual(SeedData.storeLabel(for: "farm-stand"), "Farm Stand")
        XCTAssertEqual(SeedData.storeLabel(for: nil), "Unassigned")
    }

    // MARK: U-2 progress includes picked-up items

    func testCategoryGroupsKeepPickedUpItemsForProgress() {
        let items = [
            GroceryItem(name: "milk", categoryId: "dairy", isCompleted: true),
            GroceryItem(name: "eggs", categoryId: "dairy"),
            GroceryItem(name: "apples", categoryId: "produce", isCompleted: true),
        ]
        let groups = ListGroupingService.displayCategoryGroups(items: items, includeCompleted: true)
        let dairy = groups.first { $0.id == "dairy" }
        XCTAssertEqual(dairy?.items.count, 2)
        XCTAssertEqual(dairy?.items.filter(\.isCompleted).count, 1)
        // A fully picked-up group no longer disappears.
        XCTAssertEqual(groups.first { $0.id == "produce" }?.items.count, 1)
    }

    // MARK: U-1 banner contrast

    func testInverseInkDiffersFromInkInBothModes() {
        for style in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: style)
            let ink = UIColor(AppColors.ink).resolvedColor(with: traits)
            let text = UIColor(AppColors.inverseInk).resolvedColor(with: traits)
            XCTAssertNotEqual(ink, text, "banner text must contrast with its background in \(style.rawValue)")
        }
    }

    // MARK: U-6 duplicate custom category

    func testDuplicateCustomCategoryIsReported() {
        let saved = AppSettings.customCategories
        let savedOrder = AppSettings.categoryOrder
        defer {
            AppSettings.customCategories = saved
            AppSettings.categoryOrder = savedOrder
        }

        let builtIn = CategoryService.addCustomCategoryResult(label: "Dairy", emoji: "cart", color: "#123456")
        guard case .duplicate = builtIn else { return XCTFail("Built-in category name should be a duplicate") }

        let name = "Test Pantry \(UUID().uuidString.prefix(6))"
        guard case .added = CategoryService.addCustomCategoryResult(label: name, emoji: "cart", color: "#123456") else {
            return XCTFail("Expected first add to succeed")
        }
        guard case .duplicate = CategoryService.addCustomCategoryResult(label: name.uppercased(), emoji: "cart", color: "#123456") else {
            return XCTFail("Second add should be reported as duplicate")
        }
        XCTAssertEqual(CategoryService.addCustomCategoryResult(label: "!!!", emoji: "cart", color: "#123456"), .invalid)
    }

    // MARK: B-13 undo after multi-select delete

    func testUndoAfterMultiDeleteRestoresEveryItem() throws {
        let list = try XCTUnwrap(GroceryListService.createList(name: "Undo", context: context))
        for name in ["milk", "eggs", "bread"] {
            _ = GroceryItemService.addItems(name: name, to: list, context: context)
        }
        XCTAssertEqual(list.items.filter { !$0.isArchived }.count, 3)

        let viewModel = ListDetailViewModel()
        viewModel.enterSelectionMode()
        for item in list.items { viewModel.toggleSelection(for: item) }
        viewModel.deleteSelected(in: list, context: context)
        XCTAssertEqual(list.items.filter { !$0.isArchived }.count, 0)
        XCTAssertEqual(viewModel.undoSnapshots.count, 3)

        viewModel.undoDelete(in: list, context: context)
        XCTAssertEqual(Set(list.items.filter { !$0.isArchived }.map(\.name)), ["milk", "eggs", "bread"])
        XCTAssertTrue(viewModel.undoSnapshots.isEmpty)
    }

    func testReorderMovesActiveItems() throws {
        let list = try XCTUnwrap(GroceryListService.createList(name: "Order", context: context))
        for name in ["apples", "bananas", "carrots"] {
            _ = GroceryItemService.addItems(name: name, to: list, context: context)
        }
        let viewModel = ListDetailViewModel()
        viewModel.moveActiveItems(in: list, from: IndexSet(integer: 2), to: 0, context: context)
        let ordered = list.items.filter { !$0.isCompleted }.sorted { $0.sortOrder < $1.sortOrder }.map(\.name)
        XCTAssertEqual(ordered.first, "carrots")
    }

    // MARK: Review follow-up: corrected categories survive a rename

    func testCorrectedCategoryIsNotTreatedAsAutomatic() {
        let item = GroceryItem(name: "oat milk", normalizedName: "oat milk", categoryId: "beverages")
        let rule = CategoryLearningRule(normalizedItemName: "oat milk", categoryId: "beverages")
        XCTAssertFalse(GroceryItemService.categoryIsAutomatic(item, learningRules: [rule]))

        let untouched = GroceryItem(name: "misc thing", categoryId: "misc")
        XCTAssertTrue(GroceryItemService.categoryIsAutomatic(untouched, learningRules: []))
    }
}
