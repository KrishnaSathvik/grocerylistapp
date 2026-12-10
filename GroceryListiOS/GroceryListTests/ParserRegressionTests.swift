import XCTest
@testable import GroceryList

/// Groceries 2.0 Phase 2 parser regressions. Inputs come from the baseline audit (B-1…B-5, B-11).
/// Uses the real bundled store list and catalog, like the app.
final class ParserRegressionTests: XCTestCase {
    private var stores: [SeedData.StoreDefinition] { SeedData.loadStoreDefinitions() }

    private func names(_ input: String) -> [String] {
        MultiItemInputParser.parse(input, stores: stores).map(\.name)
    }

    // MARK: "and" splitting (B-2)

    func testGroceryNamesContainingAndAreNotSplit() {
        XCTAssertEqual(names("half and half"), ["half and half"])
        XCTAssertEqual(names("mac and cheese"), ["mac and cheese"])
        XCTAssertEqual(names("Macaroni and Cheese"), ["Macaroni and Cheese"])
        XCTAssertEqual(names("cookies and cream ice cream"), ["cookies and cream ice cream"])
        XCTAssertEqual(names("salt and vinegar chips"), ["salt and vinegar chips"])
    }

    func testProtectedPhraseStillSplitsFromNeighbours() {
        XCTAssertEqual(names("milk and half and half"), ["milk", "half and half"])
        XCTAssertEqual(names("bread, mac and cheese, eggs"), ["bread", "mac and cheese", "eggs"])
    }

    func testPlainAndStillSplitsSeparateItems() {
        XCTAssertEqual(names("eggs and milk"), ["eggs", "milk"])
        XCTAssertEqual(names("salt and pepper"), ["salt", "pepper"])
    }

    func testStopAndShopIsAStoreNotTwoItems() {
        let items = MultiItemInputParser.parse("milk from stop and shop", stores: stores)
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.first?.name, "milk")
        XCTAssertEqual(items.first?.storeId, "stopandshop")
    }

    func testMaskingPreservesOriginalCasing() {
        // "heb" is a store alias; it must not be lowercased inside other words.
        XCTAssertEqual(names("eggs, Hebrew National hot dogs"), ["eggs", "Hebrew National hot dogs"])
    }

    // MARK: "in / at / from" (B-1)

    func testInOnlyMeansAStoreForKnownStores() {
        let tuna = ItemInputParser.parse("tuna in water", stores: stores)
        XCTAssertEqual(tuna.name, "tuna in water")
        XCTAssertNil(tuna.storeId)
        XCTAssertNil(tuna.customStoreLabel, "must not create a store named Water")
        XCTAssertEqual(tuna.categoryId, "seafood")

        let curry = ItemInputParser.parse("chicken in curry sauce", stores: stores)
        XCTAssertEqual(curry.name, "chicken in curry sauce")
        XCTAssertNil(curry.customStoreLabel)
        XCTAssertEqual(curry.categoryId, "meat")

        let known = ItemInputParser.parse("milk in costco", stores: stores)
        XCTAssertEqual(known.name, "milk")
        XCTAssertEqual(known.storeId, "costco")
    }

    func testLastPrepositionWins() {
        let parsed = ItemInputParser.parse("chicken in curry sauce from costco", stores: stores)
        XCTAssertEqual(parsed.name, "chicken in curry sauce")
        XCTAssertEqual(parsed.storeId, "costco")
    }

    func testAtAndFromCreateCustomStoresOnlyForStoreLikeNames() {
        XCTAssertEqual(ItemInputParser.parse("milk from local market", stores: stores).customStoreLabel, "Local Market")
        XCTAssertEqual(ItemInputParser.parse("samosas from Ravi's", stores: stores).customStoreLabel, "Ravi's")
        XCTAssertEqual(ItemInputParser.parse("cheese at room temperature", stores: stores).name, "cheese at room temperature")
        XCTAssertNil(ItemInputParser.parse("cheese at room temperature", stores: stores).customStoreLabel)
        XCTAssertNil(ItemInputParser.parse("leftovers from home", stores: stores).storeId, "'home' must not fuzzy-match H Mart")
    }

    func testAtTagRemainsExplicitForCustomStores() {
        let parsed = ItemInputParser.parse("milk @cornershop", stores: stores)
        XCTAssertEqual(parsed.name, "milk")
        XCTAssertEqual(parsed.customStoreLabel, "Cornershop")
    }

    // MARK: Trailing store names (B-3)

    func testFoodNamesEndingInAStoreAliasStayGroceries() {
        for input in ["brussels sprouts", "bean sprouts", "alfalfa sprouts"] {
            let parsed = ItemInputParser.parse(input, stores: stores)
            XCTAssertEqual(parsed.name, input, input)
            XCTAssertNil(parsed.storeId, input)
            XCTAssertEqual(parsed.categoryId, "produce", input)
        }
    }

    func testTrailingStoreStillDetectedForOtherItems() {
        let parsed = ItemInputParser.parse("milk sprouts", stores: stores)
        XCTAssertEqual(parsed.name, "milk")
        XCTAssertEqual(parsed.storeId, "sprouts")
    }

    // MARK: Category determinism (B-5) — matches src/detectCategory.js

    func testKeywordsInTwoCategoriesResolveDeterministically() {
        XCTAssertEqual(CategoryDetectionService.detectFromKeywords(for: "pepper"), "produce")
        XCTAssertEqual(CategoryDetectionService.detectFromKeywords(for: "rosemary"), "produce")
        XCTAssertEqual(CategoryDetectionService.detectFromKeywords(for: "thyme"), "produce")
        XCTAssertEqual(CategoryDetectionService.detectFromKeywords(for: "beef jerky"), "meat")
        XCTAssertEqual(CategoryDetectionService.detectFromKeywords(for: "canned tuna"), "seafood")
    }

    // MARK: Learned rules (B-4)

    func testLearnedRulesMatchWholeWordsOnly() {
        let rules = [
            CategoryLearningRule(normalizedItemName: "tea", categoryId: "drinks"),
            CategoryLearningRule(normalizedItemName: "ham", categoryId: "meat"),
            CategoryLearningRule(normalizedItemName: "eggplant", categoryId: "produce"),
            CategoryLearningRule(normalizedItemName: "paneer", categoryId: "deli"),
        ]
        XCTAssertNil(CategoryLearningService.learnedCategory(for: "steak", rules: rules))
        XCTAssertNil(CategoryLearningService.learnedCategory(for: "shampoo", rules: rules))
        XCTAssertNil(CategoryLearningService.learnedCategory(for: "graham crackers", rules: rules))
        XCTAssertNil(CategoryLearningService.learnedCategory(for: "egg", rules: rules))
        XCTAssertEqual(CategoryLearningService.learnedCategory(for: "green tea", rules: rules), "drinks")
        XCTAssertEqual(CategoryLearningService.learnedCategory(for: "malai paneer", rules: rules), "deli")
        XCTAssertEqual(CategoryLearningService.learnedCategory(for: "paneer", rules: rules), "deli")
    }

    // MARK: Quantities (B-11)

    func testQuantityEdgeCases() {
        let one = QuantityParserService.parse("1 milk")
        XCTAssertEqual(one.itemText, "milk")
        XCTAssertNil(one.quantityValue)

        let fraction = QuantityParserService.parse("1/2 lb ham")
        XCTAssertEqual(fraction.itemText, "ham")
        XCTAssertEqual(fraction.quantityText, "1/2 lb")
        XCTAssertNil(fraction.quantityValue)

        let mixed = QuantityParserService.parse("1 1/2 lb ground beef")
        XCTAssertEqual(mixed.itemText, "ground beef")
        XCTAssertEqual(mixed.quantityText, "1 1/2 lb")

        let half = QuantityParserService.parse("½ gallon milk")
        XCTAssertEqual(half.itemText, "milk")
        XCTAssertEqual(half.quantityText, "½ gallon")

        let size = QuantityParserService.parse("pampers size 3")
        XCTAssertEqual(size.itemText, "pampers size 3")
        XCTAssertNil(size.quantityValue)

        let stage = QuantityParserService.parse("similac stage 2")
        XCTAssertEqual(stage.itemText, "similac stage 2")

        let bunch = QuantityParserService.parse("2 bunches cilantro")
        XCTAssertEqual(bunch.itemText, "cilantro")
        XCTAssertEqual(bunch.quantityText, "2 bunches")

        XCTAssertEqual(QuantityParserService.parse("2 green peppers").itemText, "green peppers")
        XCTAssertEqual(QuantityParserService.parse("2 green peppers").quantityValue, 2)
        XCTAssertEqual(QuantityParserService.parse("2 candy bars").itemText, "candy bars")
        XCTAssertEqual(QuantityParserService.parse("2lb chicken").quantityText, "2lb")
    }

    func testExistingQuantityBehaviourIsPreserved() {
        XCTAssertEqual(QuantityParserService.parse("2 lb chicken").quantityText, "2 lb")
        XCTAssertEqual(QuantityParserService.parse("2 lb chicken").quantityValue, 2)
        XCTAssertEqual(QuantityParserService.parse("500 g paneer").quantityText, "500 g")
        XCTAssertEqual(QuantityParserService.parse("1 dozen eggs").quantityText, "1 dozen")
        XCTAssertEqual(QuantityParserService.parse("2x milk").quantityValue, 2)
        XCTAssertEqual(QuantityParserService.parse("milk x2").quantityValue, 2)
        XCTAssertEqual(QuantityParserService.parse("bananas 6").quantityValue, 6)
    }

    // MARK: Indian & Asian groceries keep working

    func testIndianAndAsianItems() {
        let expected: [String: String] = [
            "paneer": "dairy",
            "toor dal": "pantry",
            "basmati rice": "pantry",
            "bok choy": "produce",
        ]
        for (input, category) in expected {
            XCTAssertEqual(ItemInputParser.parse(input, stores: stores).categoryId, category, input)
        }
        let patel = ItemInputParser.parse("2 lb toor dal from patel brothers", stores: stores)
        XCTAssertEqual(patel.name, "toor dal")
        XCTAssertEqual(patel.storeId, "patelbros")
        XCTAssertEqual(patel.quantityText, "2 lb")
    }
}
