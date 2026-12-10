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
}
