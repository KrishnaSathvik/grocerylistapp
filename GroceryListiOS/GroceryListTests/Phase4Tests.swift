import SwiftData
import XCTest
@testable import GroceryList

/// Groceries 2.0 Phase 4: quick add, search, duplicates, recent groceries.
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
        XCTAssertEqual(DuplicateItemDetector.matchKey(for: "cookies"), DuplicateItemDetector.matchKey(for: "cookie"))
        XCTAssertEqual(DuplicateItemDetector.matchKey(for: "pies"), "pie")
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
        GroceryItemService.toggleComplete(eggs, context: context, historyStore: makeHistoryStore().0)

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

    // MARK: Recent groceries

    private func makeHistoryStore() -> (RecentGroceriesStore, URL) {
        let url = FileManager.default.temporaryDirectory
            .appending(path: "history-\(UUID().uuidString).json")
        return (RecentGroceriesStore(fileURL: url), url)
    }

    func testHistoryRecordsCountsAndPersists() {
        let (store, url) = makeHistoryStore()
        defer { try? FileManager.default.removeItem(at: url) }
        let early = Date(timeIntervalSince1970: 1_000)
        let late = Date(timeIntervalSince1970: 2_000)
        store.recordCompletion(name: "Eggs", categoryId: "dairy", storeId: "costco", quantityValue: 2, quantityText: nil, at: early)
        store.recordCompletion(name: "egg", categoryId: "dairy", storeId: nil, quantityValue: nil, quantityText: nil, at: late)
        store.recordCompletion(name: "Bread", categoryId: "bakery", storeId: nil, quantityValue: nil, quantityText: nil, at: early)

        let reloaded = RecentGroceriesStore(fileURL: url)
        XCTAssertEqual(reloaded.entries.count, 2)
        let eggs = reloaded.entries.first { $0.matchKey == "egg" }
        XCTAssertEqual(eggs?.completionCount, 2)
        XCTAssertEqual(eggs?.lastCompletedAt, late)
        XCTAssertEqual(reloaded.recent().first?.matchKey, "egg", "most recent first")
        XCTAssertEqual(reloaded.recent(excludingKeys: ["egg"]).map(\.matchKey), ["bread"])
    }

    func testHistoryIsBounded() {
        let (store, url) = makeHistoryStore()
        defer { try? FileManager.default.removeItem(at: url) }
        for index in 0..<(RecentGroceriesStore.maxEntries + 10) {
            store.recordCompletion(
                name: "item \(index)", categoryId: "misc", storeId: nil, quantityValue: nil, quantityText: nil,
                at: Date(timeIntervalSince1970: TimeInterval(index))
            )
        }
        XCTAssertEqual(store.entries.count, RecentGroceriesStore.maxEntries)
        XCTAssertNil(store.entries.first { $0.name == "item 0" }, "oldest entries are dropped")
    }

    func testHistoryMergeKeepsNewer() {
        let (store, url) = makeHistoryStore()
        defer { try? FileManager.default.removeItem(at: url) }
        store.recordCompletion(name: "milk", categoryId: "dairy", storeId: nil, quantityValue: nil, quantityText: nil,
                             at: Date(timeIntervalSince1970: 5_000))
        let older = RecentGroceryEntry(matchKey: "milk", name: "Milk", categoryId: "beverages", storeId: nil,
                                         quantityValue: nil, quantityText: nil, completionCount: 9,
                                         lastCompletedAt: Date(timeIntervalSince1970: 1_000))
        let fresh = RecentGroceryEntry(matchKey: "rice", name: "Rice", categoryId: "pantry", storeId: nil,
                                         quantityValue: nil, quantityText: "2 kg", completionCount: 1,
                                         lastCompletedAt: Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(store.merge([older, fresh]), 1)
        XCTAssertEqual(store.entries.first { $0.matchKey == "milk" }?.categoryId, "dairy")
        store.clear()
        XCTAssertTrue(RecentGroceriesStore(fileURL: url).entries.isEmpty)
    }

    func testAddFromHistoryKeepsCategoryStoreAndQuantity() throws {
        let list = try XCTUnwrap(GroceryListService.createList(name: "Repeat", context: context))
        let entry = RecentGroceryEntry(matchKey: "paneer", name: "Paneer", categoryId: "dairy", storeId: "ravis-corner",
                                         quantityValue: nil, quantityText: "400 g", completionCount: 3, lastCompletedAt: .now)
        let created = GroceryItemService.addFromHistory([entry], to: list, context: context)
        let item = try XCTUnwrap(created.first)
        XCTAssertEqual(item.categoryId, "dairy")
        XCTAssertEqual(item.storeId, "ravis-corner")
        XCTAssertEqual(item.quantityText, "400 g")
        XCTAssertFalse(item.isCompleted)
    }

    func testRecheckingSoonIsOneCompletion() {
        let (store, url) = makeHistoryStore()
        defer { try? FileManager.default.removeItem(at: url) }
        let start = Date(timeIntervalSince1970: 10_000)
        store.recordCompletion(name: "milk", categoryId: "dairy", storeId: nil, quantityValue: nil, quantityText: nil, at: start)
        store.recordCompletion(name: "milk", categoryId: "dairy", storeId: nil, quantityValue: nil, quantityText: nil,
                             at: start.addingTimeInterval(60))
        XCTAssertEqual(store.entries.first?.completionCount, 1)
    }

    func testCheckOffRecordsIntoGivenStore() throws {
        let (store, url) = makeHistoryStore()
        defer { try? FileManager.default.removeItem(at: url) }
        let list = try XCTUnwrap(GroceryListService.createList(name: "History", context: context))
        let item = try XCTUnwrap(GroceryItemService.addItems(name: "bananas", to: list, context: context).first)
        GroceryItemService.toggleComplete(item, context: context, historyStore: store)
        XCTAssertEqual(store.entries.map(\.matchKey), ["banana"])
    }

    func testRestorePreviewCountsNewHistory() throws {
        let (source, sourceURL) = makeHistoryStore()
        let (target, targetURL) = makeHistoryStore()
        defer {
            try? FileManager.default.removeItem(at: sourceURL)
            try? FileManager.default.removeItem(at: targetURL)
        }
        source.recordCompletion(name: "rice", categoryId: "pantry", storeId: nil, quantityValue: nil, quantityText: nil)
        let backup = try BackupService.makeBackup(context: context, historyStore: source)
        // Same device: lists already exist, but the history is new to `target`.
        let summary = BackupService.restore(backup, context: context, historyStore: target)
        XCTAssertEqual(summary.recentGroceriesAdded, 1)
        XCTAssertFalse(summary.isEmpty)
        XCTAssertEqual(target.entries.map(\.matchKey), ["rice"])
    }

    // MARK: Recent groceries: storage guarantees

    func testCorruptFileIsMovedAsideAndHistoryStartsEmpty() throws {
        let (store, url) = makeHistoryStore()
        let quarantine = url.deletingPathExtension().appendingPathExtension("corrupt.json")
        defer {
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: quarantine)
        }
        try Data("{not json".utf8).write(to: url)
        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: quarantine.path), "corrupt file kept for inspection")

        store.recordCompletion(name: "milk", categoryId: "dairy", storeId: nil, quantityValue: nil, quantityText: nil)
        XCTAssertEqual(RecentGroceriesStore(fileURL: url).entries.map(\.matchKey), ["milk"])
    }

    func testClearDeletesTheFile() {
        let (store, url) = makeHistoryStore()
        store.recordCompletion(name: "milk", categoryId: "dairy", storeId: nil, quantityValue: nil, quantityText: nil)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        store.clear()
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertTrue(RecentGroceriesStore(fileURL: url).entries.isEmpty)
    }

    func testAccidentalCheckIsTakenBack() throws {
        let (store, url) = makeHistoryStore()
        defer { try? FileManager.default.removeItem(at: url) }
        let list = try XCTUnwrap(GroceryListService.createList(name: "Oops", context: context))
        let item = try XCTUnwrap(GroceryItemService.addItems(name: "yogurt", to: list, context: context).first)
        GroceryItemService.toggleComplete(item, context: context, historyStore: store)
        XCTAssertEqual(store.entries.count, 1)
        GroceryItemService.toggleComplete(item, context: context, historyStore: store)
        XCTAssertTrue(store.entries.isEmpty, "check + immediate un-check leaves no trace")
    }

    func testRevertRestoresPreviousCompletion() {
        let (store, url) = makeHistoryStore()
        defer { try? FileManager.default.removeItem(at: url) }
        let day1 = Date(timeIntervalSince1970: 100_000)
        let day5 = day1.addingTimeInterval(4 * 86_400)
        store.recordCompletion(name: "eggs", categoryId: "dairy", storeId: nil, quantityValue: nil, quantityText: nil, at: day1)
        store.recordCompletion(name: "eggs", categoryId: "dairy", storeId: nil, quantityValue: nil, quantityText: nil, at: day5)
        XCTAssertEqual(store.entries.first?.completionCount, 2)
        store.revertRecentCompletion(name: "eggs", checkedAt: day5, at: day5.addingTimeInterval(30))
        XCTAssertEqual(store.entries.first?.completionCount, 1)
        XCTAssertEqual(store.entries.first?.lastCompletedAt, day1)
        // Un-checking an item whose check-off is no longer the latest one changes nothing.
        store.revertRecentCompletion(name: "eggs", checkedAt: day5, at: day5.addingTimeInterval(60))
        XCTAssertEqual(store.entries.first?.completionCount, 1)
    }

    func testUncheckingOldSameNamedItemElsewhereKeepsRecentCheck() throws {
        let (store, url) = makeHistoryStore()
        defer { try? FileManager.default.removeItem(at: url) }
        let listA = try XCTUnwrap(GroceryListService.createList(name: "A", context: context))
        let listB = try XCTUnwrap(GroceryListService.createList(name: "B", context: context))
        let oldMilk = try XCTUnwrap(GroceryItemService.addItems(name: "milk", to: listB, context: context).first)
        oldMilk.isCompleted = true
        oldMilk.completedAt = Date(timeIntervalSinceNow: -86_400)
        let newMilk = try XCTUnwrap(GroceryItemService.addItems(name: "milk", to: listA, context: context).first)
        GroceryItemService.toggleComplete(newMilk, context: context, historyStore: store)
        GroceryItemService.toggleComplete(oldMilk, context: context, historyStore: store)
        XCTAssertEqual(store.entries.map(\.matchKey), ["milk"], "list A's check-off is kept")
    }

    func testDeletingListsAndClearingCompletedKeepHistory() throws {
        let (store, url) = makeHistoryStore()
        defer { try? FileManager.default.removeItem(at: url) }
        let list = try XCTUnwrap(GroceryListService.createList(name: "Gone", context: context))
        let item = try XCTUnwrap(GroceryItemService.addItems(name: "lentils", to: list, context: context).first)
        GroceryItemService.toggleComplete(item, context: context, historyStore: store)
        GroceryItemService.clearCompleted(in: list, context: context)
        GroceryListService.deleteList(list, context: context)
        XCTAssertEqual(store.entries.map(\.matchKey), ["lentil"])
    }

    func testRestoreNeverRemovesOrDowngradesHistory() throws {
        let (store, url) = makeHistoryStore()
        defer { try? FileManager.default.removeItem(at: url) }
        let newer = Date(timeIntervalSince1970: 50_000)
        store.recordCompletion(name: "milk", categoryId: "dairy", storeId: "costco", quantityValue: nil, quantityText: nil, at: newer)
        store.recordCompletion(name: "tea", categoryId: "beverages", storeId: nil, quantityValue: nil, quantityText: nil, at: newer)
        var backup = try BackupService.makeBackup(context: context, historyStore: makeHistoryStore().0)
        backup.recentGroceries = [
            RecentGroceryEntry(matchKey: "milk", name: "Milk", categoryId: "beverages", storeId: nil,
                               quantityValue: nil, quantityText: nil, completionCount: 1,
                               lastCompletedAt: Date(timeIntervalSince1970: 1_000)),
        ]
        let summary = BackupService.restore(backup, context: context, historyStore: store)
        XCTAssertEqual(summary.recentGroceriesAdded, 0)
        XCTAssertEqual(Set(store.entries.map(\.matchKey)), ["milk", "tea"])
        XCTAssertEqual(store.entries.first { $0.matchKey == "milk" }?.storeId, "costco", "newer local entry kept")
    }

    func testOlderBackupWithoutRecentGroceriesStillDecodes() throws {
        let backup = try BackupService.makeBackup(context: context, historyStore: makeHistoryStore().0)
        var json = try XCTUnwrap(String(data: BackupService.encode(backup), encoding: .utf8))
        json = json.replacingOccurrences(of: "\"recentGroceries\"", with: "\"ignoredField\"")
        let decoded = try BackupService.decode(Data(json.utf8))
        XCTAssertNil(decoded.recentGroceries)
    }
}
