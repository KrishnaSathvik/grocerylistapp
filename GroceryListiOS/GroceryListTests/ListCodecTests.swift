import XCTest
@testable import GroceryList

final class ListCodecTests: XCTestCase {
    private let webFixtureBase64 = "W3sidCI6Im1pbGsiLCJxIjoyLCJjIjoiZGFpcnkiLCJzIjoiY29zdGNvIn0seyJ0IjoiZWdncyIsImMiOiJkYWlyeSIsImsiOjF9XQ=="
    private let webFixtureURL = "https://smartgrocerylists.app/app/#import=W3sidCI6Im1pbGsiLCJxIjoyLCJjIjoiZGFpcnkiLCJzIjoiY29zdGNvIn0seyJ0IjoiZWdncyIsImMiOiJkYWlyeSIsImsiOjF9XQ=="

    func testDecodeWebFixtureFromBase64() {
        let items = ListCodec.decode(webFixtureBase64)
        XCTAssertEqual(items?.count, 2)

        let milk = items?.first
        XCTAssertEqual(milk?.name, "milk")
        XCTAssertEqual(milk?.quantityValue, 2)
        XCTAssertEqual(milk?.categoryId, "dairy")
        XCTAssertEqual(milk?.storeId, "costco")
        XCTAssertFalse(milk?.isCompleted ?? true)

        let eggs = items?.last
        XCTAssertEqual(eggs?.name, "eggs")
        XCTAssertNil(eggs?.quantityValue)
        XCTAssertEqual(eggs?.categoryId, "dairy")
        XCTAssertTrue(eggs?.isCompleted ?? false)
    }

    func testDecodeWebFixtureFromFullURL() {
        let items = ListCodec.parseImportPayload(from: webFixtureURL)
        XCTAssertEqual(items?.count, 2)
        XCTAssertEqual(items?.first?.name, "milk")
    }

    func testEncodeDecodeRoundTrip() {
        let list = GroceryList(name: "Test")
        let items = [
            GroceryItem(name: "paneer", quantityValue: 2, categoryId: "dairy", storeId: "hmart"),
            GroceryItem(name: "widget", categoryId: "misc", isCompleted: true),
        ]
        list.items = items

        guard let encoded = ListCodec.encode(items: list.items) else {
            XCTFail("Expected encoded payload")
            return
        }

        let decoded = ListCodec.decode(encoded)
        XCTAssertEqual(decoded?.count, 2)
        XCTAssertEqual(decoded?.first?.name, "paneer")
        XCTAssertEqual(decoded?.first?.quantityValue, 2)
        XCTAssertEqual(decoded?.first?.categoryId, "dairy")
        XCTAssertEqual(decoded?.first?.storeId, "hmart")
        XCTAssertEqual(decoded?.last?.name, "widget")
        XCTAssertEqual(decoded?.last?.categoryId, "misc")
        XCTAssertTrue(decoded?.last?.isCompleted ?? false)
    }

    func testEncodeReturnsNilWhenOverLimit() {
        let items = (0..<51).map { index in
            GroceryItem(name: "Item \(index)")
        }
        XCTAssertNil(ListCodec.encode(items: items))
    }

    func testShareURLUsesWebBaseAndFragment() {
        let items = [GroceryItem(name: "milk", categoryId: "dairy")]
        guard let url = ListCodec.shareURL(for: items) else {
            XCTFail("Expected share URL")
            return
        }
        XCTAssertEqual(url.host, ListCodec.shareHost)
        XCTAssertEqual(url.path, ListCodec.sharePath)
        // The list rides in the fragment, which browsers never send to the server.
        XCTAssertNil(url.query)
        XCTAssertTrue(url.absoluteString.hasPrefix("https://smartgrocerylists.app/app#import="))
        XCTAssertFalse(url.absoluteString.contains("%"), "1.0.1 readers do not percent-decode the fragment")
        XCTAssertEqual(ListCodec.parseImportPayload(from: url.absoluteString)?.first?.name, "milk")
    }

    func testDecodeWebFixtureFromQueryURL() {
        let url = "https://smartgrocerylists.app/app?import=\(webFixtureBase64)"
        let items = ListCodec.parseImportPayload(from: url)
        XCTAssertEqual(items?.count, 2)
        XCTAssertEqual(items?.first?.name, "milk")
    }

    func testParseSharedListFindsURLInsidePastedMessage() {
        let message = """
        Weekly Groceries
        Tuesday, July 7

        Walmart:
          ☐ milk

        https://smartgrocerylists.app/app?import=\(webFixtureBase64)
        """
        let parsed = ListCodec.parseSharedList(from: message)
        XCTAssertEqual(parsed?.items.count, 2)
        XCTAssertEqual(parsed?.items.first?.name, "milk")
    }

    func testSharePayloadTextUsesShareLink() {
        let list = GroceryList(name: "Weekly Groceries")
        list.items = [
            GroceryItem(name: "milk", quantityValue: 2, categoryId: "dairy", storeId: "walmart"),
        ]

        guard let payload = ListCodec.sharePayloadText(for: list) else {
            XCTFail("Expected share payload")
            return
        }

        XCTAssertTrue(payload.hasPrefix("https://"))
        XCTAssertTrue(payload.contains("import="))
        let parsed = ListCodec.parseImportPayload(from: payload)
        XCTAssertEqual(parsed?.first?.name, "milk")
        XCTAssertEqual(parsed?.first?.storeId, "walmart")
    }

    func testShareCodeRoundTrip() {
        let list = GroceryList(name: "Weekly Groceries")
        list.items = [
            GroceryItem(name: "milk", quantityValue: 2, categoryId: "dairy"),
            GroceryItem(name: "eggs", categoryId: "dairy", isCompleted: true),
        ]

        guard let code = ListCodec.shareCode(for: list) else {
            XCTFail("Expected share code")
            return
        }

        XCTAssertTrue(code.hasPrefix(ListCodec.sharedPayloadPrefix))

        guard let parsed = ListCodec.parseSharedList(from: code) else {
            XCTFail("Expected parsed shared list")
            return
        }

        XCTAssertEqual(parsed.listName, "Weekly Groceries")
        XCTAssertEqual(parsed.items.count, 2)
        XCTAssertEqual(parsed.items.first?.name, "milk")
    }

    func testInvalidSharedListTextReturnsNil() {
        XCTAssertNil(ListCodec.parseSharedList(from: "this is not a shared list code"))
    }

    func testParsePlainTextListWithBracketCheckboxes() {
        let text = """
        Weekly Groceries
        [ ] milk
        [ ] eggs
        [ ] butter
        [ ] chicken
        """

        let parsed = ListCodec.parseSharedList(from: text)
        XCTAssertEqual(parsed?.listName, "Weekly Groceries")
        XCTAssertEqual(parsed?.items.map(\.name), ["milk", "eggs", "butter", "chicken"])
    }

    func testParsePlainTextListFromCopyAsTextFormat() {
        let text = """
        Weekly Groceries

        ☐ milk
        ☐ 2 lb rice
        ☐ eggs
        """

        let parsed = PlainTextListParser.parse(text)
        XCTAssertEqual(parsed?.listName, "Weekly Groceries")
        XCTAssertEqual(parsed?.items.count, 3)
        XCTAssertEqual(parsed?.items.first?.name, "milk")
        XCTAssertEqual(parsed?.items[1].name, "rice")
        XCTAssertEqual(parsed?.items[1].quantityText, "2 lb")
    }

    func testParsePlainTextListPreservesStoreSections() {
        let text = """
        Weekly Groceries

        Costco:
          ☐ eggs
          ☐ buttermilk
        Walmart:
          ☐ chicken
        """

        let parsed = PlainTextListParser.parse(text)
        XCTAssertEqual(parsed?.listName, "Weekly Groceries")
        XCTAssertEqual(parsed?.items.count, 3)
        XCTAssertEqual(parsed?.items[0].name, "eggs")
        XCTAssertEqual(parsed?.items[0].storeId, "costco")
        XCTAssertEqual(parsed?.items[1].storeId, "costco")
        XCTAssertEqual(parsed?.items[2].name, "chicken")
        XCTAssertEqual(parsed?.items[2].storeId, "walmart")
    }

    @MainActor
    func testShareCodeImportPreservesTextQuantityAndNotes() throws {
        let list = GroceryList(name: "Pantry Run")
        let rice = GroceryItem(
            name: "rice",
            quantityText: "2 lb",
            categoryId: "pantry",
            storeId: "costco",
            notes: "basmati preferred"
        )
        list.items = [rice]

        guard let code = ListCodec.shareCode(for: list),
              let parsed = ListCodec.parseSharedList(from: code) else {
            XCTFail("Expected parsed share code")
            return
        }

        let container = try ModelContainerSetup.makeContainer(inMemory: true)
        let context = container.mainContext
        let importedList = GroceryList(name: "Imported")
        context.insert(importedList)

        ListImportService.replaceItems(parsed.items, in: importedList, context: context)

        let imported = try XCTUnwrap(importedList.items.first)
        XCTAssertEqual(imported.name, "rice")
        XCTAssertNil(imported.quantityValue)
        XCTAssertEqual(imported.quantityText, "2 lb")
        XCTAssertEqual(imported.notes, "basmati preferred")
        XCTAssertEqual(imported.categoryId, "pantry")
        XCTAssertEqual(imported.storeId, "costco")
        XCTAssertFalse(imported.isCompleted)
    }

    func testShareMessageUsesNaturalSenderVoice() {
        XCTAssertEqual(
            ShareLinkService.shareMessage(for: "Weekly Groceries"),
            "Here's my grocery list — Weekly Groceries"
        )
        XCTAssertFalse(
            ShareLinkService.shareMessage(for: "Weekly Groceries").contains("was shared with you")
        )
    }

    func testShareActivityItemsIncludeURLSeparately() {
        let url = URL(string: "https://smartgrocerylists.app/s/AbC123")!
        let items = ShareLinkService.shareActivityItems(for: "Weekly Groceries", url: url)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(items[0] as? String, "Here's my grocery list — Weekly Groceries")
        XCTAssertEqual(items[1] as? URL, url)
    }

    // MARK: - 2.0 link format

    private func base64(_ json: String) -> String {
        Data(json.utf8).base64EncodedString()
    }

    func testQuantityTextRoundTripsAndOmitsBareNumber() throws {
        let items = [GroceryItem(name: "paneer", quantityValue: 500, quantityText: "500 g", categoryId: "dairy")]
        let encoded = try XCTUnwrap(ListCodec.encode(items: items))
        let json = String(data: try XCTUnwrap(Data(base64Encoded: encoded)), encoding: .utf8) ?? ""
        XCTAssertTrue(json.contains("\"u\":\"500 g\""))
        XCTAssertFalse(json.contains("\"q\""), "q would make older readers show 500x")

        let decoded = try XCTUnwrap(ListCodec.decode(encoded))
        XCTAssertEqual(decoded.first?.quantityText, "500 g")
        XCTAssertNil(decoded.first?.quantityValue)
    }

    func testEncodeFollowsSortOrder() throws {
        let items = [
            GroceryItem(name: "second", sortOrder: 2),
            GroceryItem(name: "first", sortOrder: 1),
        ]
        let decoded = try XCTUnwrap(ListCodec.decode(try XCTUnwrap(ListCodec.encode(items: items))))
        XCTAssertEqual(decoded.map(\.name), ["first", "second"])
    }

    func testDecodeAcceptsPlusTurnedIntoSpace() throws {
        // "[{\"t\":\"tofu>?\"}]" encodes with a "+" in standard base64.
        let raw = base64("[{\"t\":\"tofu>?\"}]")
        XCTAssertTrue(raw.contains("+") || raw.contains("/"))
        let mangled = raw.replacingOccurrences(of: "+", with: " ")
        XCTAssertEqual(ListCodec.decode(mangled)?.first?.name, "tofu>?")
    }

    func testDecodeAcceptsBase64URLWithoutPadding() throws {
        let raw = base64("[{\"t\":\"tofu>?\"}]")
        let url = raw
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        XCTAssertEqual(ListCodec.decode(url)?.first?.name, "tofu>?")
    }

    func testDecodeAcceptsPercentEncodedPayload() throws {
        let raw = base64("[{\"t\":\"tofu>?\"}]")
        let escaped = try XCTUnwrap(raw.addingPercentEncoding(withAllowedCharacters: .alphanumerics))
        XCTAssertEqual(ListCodec.parseImportPayload(from: "https://smartgrocerylists.app/app#import=\(escaped)")?.first?.name, "tofu>?")
    }

    func testFragmentLinkInsidePastedMessage() {
        let text = "Here you go https://smartgrocerylists.app/app#import=\(webFixtureBase64) see you soon"
        XCTAssertEqual(ListCodec.parseImportPayload(from: text)?.count, 2)
    }

    func testDecodeRejectsTooManyItems() {
        let json = "[" + (0..<51).map { "{\"t\":\"item \($0)\"}" }.joined(separator: ",") + "]"
        XCTAssertNil(ListCodec.decode(base64(json)))
    }

    func testDecodeSanitizesFields() throws {
        let longName = String(repeating: "a", count: 300)
        let json = "[{\"t\":\"  \"},{\"t\":\"\(longName)\",\"c\":\"<script>\",\"s\":\"costco\",\"q\":-4}]"
        let decoded = try XCTUnwrap(ListCodec.decode(base64(json)))
        XCTAssertEqual(decoded.count, 1, "empty names are skipped")
        XCTAssertEqual(decoded.first?.name.count, ListCodec.maxNameLength)
        XCTAssertEqual(decoded.first?.categoryId, "misc")
        XCTAssertEqual(decoded.first?.storeId, "costco")
        XCTAssertNil(decoded.first?.quantityValue)
    }

    func testOldReaderShapeStillDecodes() {
        // Payload with only the 1.0 keys and no "u".
        XCTAssertEqual(ListCodec.decode(webFixtureBase64)?.first?.quantityValue, 2)
    }

    func testShortShareIdValidation() {
        XCTAssertEqual(ListCodec.extractShortShareId(from: "https://smartgrocerylists.app/s/AbC123"), "AbC123")
        XCTAssertEqual(ListCodec.extractShortShareId(from: "https://smartgrocerylists.app/s/AbCdEfGh2345"), "AbCdEfGh2345")
        XCTAssertEqual(
            ListCodec.extractShortShareId(from: "My list: https://smartgrocerylists.app/s/AbCdEfGh2345 thanks!"),
            "AbCdEfGh2345"
        )
        XCTAssertEqual(ListCodec.extractShortShareId(from: "https://smartgrocerylists.app/s/AbC123/"), "AbC123")
        XCTAssertNil(ListCodec.extractShortShareId(from: "https://smartgrocerylists.app/s/abc"))
        XCTAssertNil(ListCodec.extractShortShareId(from: "https://smartgrocerylists.app/s/AbCdEfGh23456789"))
        XCTAssertNil(ListCodec.extractShortShareId(from: "see docs/s/readme1 for details"))
    }

    func testOfflineQRLinkFitsTypicalList() throws {
        let list = GroceryList(name: "Weekly")
        list.items = (0..<20).map { GroceryItem(name: "item number \($0)", categoryId: "produce", storeId: "costco", sortOrder: $0) }
        let link = try XCTUnwrap(ListCodec.offlineQRLink(for: list))
        XCTAssertLessThanOrEqual(link.count, ListCodec.maxOfflineQRLength)
    }
}
