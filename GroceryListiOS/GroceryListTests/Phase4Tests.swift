import SwiftData
import XCTest
@testable import GroceryList

/// Groceries 2.0 Phase 4: quick add, search, duplicates, recent items.
@MainActor
final class Phase4Tests: XCTestCase {
    private var container: ModelContainer!
    private var context: ModelContext!

    override func setUp() async throws {
        container = try ModelContainerSetup.makeContainer(inMemory: true)
        context = container.mainContext
    }

    override func tearDown() async throws {
        context = nil
        container = nil
    }

    // MARK: Quick add feedback

    func testBatchAddGetsToastSingleAddDoesNot() {
        XCTAssertNil(QuickAddFeedback.toastMessage(forAddedCount: 1))
        XCTAssertEqual(QuickAddFeedback.toastMessage(forAddedCount: 3), "Added 3 items")
        XCTAssertEqual(QuickAddFeedback.announcement(for: ["milk"]), "Added milk")
        XCTAssertEqual(QuickAddFeedback.announcement(for: ["milk", "eggs"]), "Added 2 items: milk, eggs")
        XCTAssertNil(QuickAddFeedback.announcement(for: []))
    }

    func testMultiItemPreviewIsTwoLinesAtMost() throws {
        let items = MultiItemInputParser.parse("milk, eggs, bread, apples, rice", learningRules: [], stores: [])
        let preview = try XCTUnwrap(QuickAddPreviewFormatter.preview(for: items, modelContext: context))
        XCTAssertEqual(preview.lines.count, 1)
        XCTAssertEqual(preview.moreCount, 0)
        XCTAssertEqual(preview.detailLines?.count, items.filter(\.hasConfidentPreview).count)
    }

    // MARK: Duplicate detection

    func testMatchKeyHandlesSimplePlurals() {
        XCTAssertEqual(DuplicateItemDetector.matchKey(for: "Tomatoes"), "tomato")
        XCTAssertEqual(DuplicateItemDetector.matchKey(for: "eggs"), "egg")
        XCTAssertEqual(DuplicateItemDetector.matchKey(for: "Berries"), "berry")
        XCTAssertEqual(DuplicateItemDetector.matchKey(for: "peaches"), "peach")
        XCTAssertEqual(DuplicateItemDetector.matchKey(for: "Swiss  cheese"), "swiss cheese")
        XCTAssertEqual(DuplicateItemDetector.matchKey(for: "hummus"), "hummus")
        XCTAssertEqual(DuplicateItemDetector.matchKey(for: "bass"), "bass")
        XCTAssertNotEqual(DuplicateItemDetector.matchKey(for: "whole milk"), DuplicateItemDetector.matchKey(for: "milk"))
    }

    func testDuplicatesOnlyCountOpenItems() throws {
        let list = try XCTUnwrap(GroceryListService.createList(name: "Dupes", context: context))
        GroceryItemService.addItems(name: "milk, eggs", to: list, context: context)
        let eggs = try XCTUnwrap(list.items.first { $0.name.lowercased() == "eggs" })
        GroceryItemService.toggleComplete(eggs, context: context)

        let check = DuplicateItemDetector.duplicates(forInput: "Milk, egg, bread", in: list, context: context)
        XCTAssertEqual(check.matches.map(\.matchKey), ["milk"], "picked-up eggs are not a duplicate")
        XCTAssertEqual(check.total, 3)
    }

    func testAddOnlyNewItemsSkipsDuplicates() throws {
        let list = try XCTUnwrap(GroceryListService.createList(name: "Skip", context: context))
        GroceryItemService.addItems(name: "milk", to: list, context: context)

        let viewModel = ListDetailViewModel()
        viewModel.draftText = "milk, bread"
        viewModel.addItem(to: list, context: context)
        let pending = try XCTUnwrap(viewModel.pendingDuplicateAdd)
        XCTAssertFalse(pending.allAreDuplicates)
        XCTAssertEqual(list.items.count, 1, "nothing is added before the user answers")

        viewModel.confirmDuplicateAdd(pending, newOnly: true, to: list, context: context)
        XCTAssertEqual(list.items.map { $0.name.lowercased() }.sorted(), ["bread", "milk"])
        XCTAssertNil(viewModel.pendingDuplicateAdd)
        XCTAssertEqual(viewModel.draftText, "")
    }

    func testAddAgainKeepsBoth() throws {
        let list = try XCTUnwrap(GroceryListService.createList(name: "Again", context: context))
        GroceryItemService.addItems(name: "milk", to: list, context: context)
        let viewModel = ListDetailViewModel()
        viewModel.draftText = "Milk"
        viewModel.addItem(to: list, context: context)
        let pending = try XCTUnwrap(viewModel.pendingDuplicateAdd)
        XCTAssertTrue(pending.allAreDuplicates)
        viewModel.confirmDuplicateAdd(pending, newOnly: false, to: list, context: context)
        XCTAssertEqual(list.items.count, 2)
    }

    // MARK: Search

    func testSearchMatchesNameNotesAndCategoryIgnoringCaseAndAccents() {
        let item = GroceryItem(name: "Crème fraîche", categoryId: "dairy", notes: "for the soup")
        XCTAssertTrue(ListDetailViewModel.item(item, matches: "creme"))
        XCTAssertTrue(ListDetailViewModel.item(item, matches: "SOUP"))
        XCTAssertTrue(ListDetailViewModel.item(item, matches: CategoryService.label(for: "dairy")))
        XCTAssertFalse(ListDetailViewModel.item(item, matches: "bread"))
    }

    func testSearchQueryIsNilUnlessSearchingWithText() {
        let viewModel = ListDetailViewModel()
        viewModel.searchText = "milk"
        XCTAssertNil(viewModel.searchQuery)
        viewModel.startSearch()
        XCTAssertEqual(viewModel.searchQuery, "milk")
        viewModel.searchText = "   "
        XCTAssertNil(viewModel.searchQuery)
        viewModel.endSearch()
        XCTAssertEqual(viewModel.searchText, "")
        XCTAssertFalse(viewModel.isSearching)
    }
}
