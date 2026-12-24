import XCTest

final class AmazonWishListImportTests: XCTestCase {
    private let sampleListHTML = """
    <html><body>
    <ul id="g-items">
      <li data-itemid="I1ABC" data-price="49.99" data-reposition-action-params="{&quot;itemExternalId&quot;:&quot;ASIN:B08N5WRWNW|&quot;}">
        <a id="itemName_I1ABC" href="/dp/B08N5WRWNW?coliid=I1ABC" title="Noise Cancelling Headphones">Noise Cancelling Headphones</a>
        <img src="https://m.media-amazon.com/images/I/71abc123._SS135_.jpg" />
        <span id="itemPrice_I1ABC">$49.99</span>
        <span id="itemRequested_I1ABC">2</span>
        <span id="itemPurchased_I1ABC">1</span>
        <span id="itemPriority_I1ABC">high</span>
        <span id="itemComment_I1ABC">Black or silver</span>
      </li>
      <li data-itemid="I2DEF" data-price="-Infinity">
        <a id="itemName_I2DEF" href="/gp/product/B09G3HRMVB">Pour-Over Coffee Kettle</a>
        <img src="https://images-na.ssl-images-amazon.com/images/I/61kettle.jpg" />
        <span id="itemPrice_I2DEF">£24.50</span>
        <span id="itemRequested_I2DEF">1</span>
        <span id="itemPurchased_I2DEF">0</span>
        <span id="itemPriority_I2DEF">low</span>
      </li>
      <li data-itemid="I3PURCHASED" data-price="19.00">
        <a id="itemName_I3PURCHASED" href="/dp/B000000001">Already Bought Mug</a>
        <span id="itemRequested_I3PURCHASED">1</span>
        <span id="itemPurchased_I3PURCHASED">1</span>
      </li>
      <li data-itemid="I4MINIMAL">
        <a id="itemName_I4MINIMAL" href="/dp/B07MISSING1">Minimal Item Without Price Or Photo</a>
      </li>
    </ul>
    <a href="/hz/wishlist/slv/items?paginationToken=tok_page_2&amp;type=wishlist">Show more</a>
    </body></html>
    """

    func testParseHTMLSkipsPurchasedAndExtractsAllFields() {
        let result = AmazonWishListImport.parseHTML(sampleListHTML, baseURL: "https://www.amazon.com/hz/wishlist/ls/123456")
        XCTAssertFalse(result.captchaDetected)
        XCTAssertEqual(result.nextCursor, "tok_page_2")
        XCTAssertEqual(result.items.count, 3)

        let first = result.items[0]
        XCTAssertEqual(first.itemID, "I1ABC")
        XCTAssertEqual(first.asin, "B08N5WRWNW")
        XCTAssertEqual(first.title, "Noise Cancelling Headphones")
        XCTAssertEqual(first.price, "49.99")
        XCTAssertEqual(first.imageURL, "https://m.media-amazon.com/images/I/71abc123._SS135_.jpg")
        XCTAssertEqual(first.requested, 2)
        XCTAssertEqual(first.purchased, 1)
        XCTAssertEqual(first.priority, .high)
        XCTAssertEqual(first.comment, "Black or silver")
        XCTAssertEqual(first.productURL, "https://www.amazon.com/dp/B08N5WRWNW")

        let second = result.items[1]
        XCTAssertEqual(second.itemID, "I2DEF")
        XCTAssertEqual(second.asin, "B09G3HRMVB")
        XCTAssertEqual(second.title, "Pour-Over Coffee Kettle")
        XCTAssertEqual(second.price, "24.50")
        XCTAssertEqual(second.currency, "GBP")
        XCTAssertEqual(second.imageURL, "https://images-na.ssl-images-amazon.com/images/I/61kettle.jpg")
        XCTAssertEqual(second.priority, .low)

        let third = result.items[2]
        XCTAssertEqual(third.itemID, "I4MINIMAL")
        XCTAssertEqual(third.asin, "B07MISSING1")
        XCTAssertEqual(third.title, "Minimal Item Without Price Or Photo")
        XCTAssertEqual(third.price, "")
        XCTAssertEqual(third.imageURL, "")
        XCTAssertEqual(third.comment, "")
        XCTAssertEqual(third.priority, .medium)
    }

    func testDeduplicatesByItemIDAndASINAndCapsAtMaxItems() {
        var blocks: [String] = []
        // Duplicate itemID and duplicate ASIN
        blocks.append("""
        <li data-itemid="DUP1"><a id="itemName_DUP1" href="/dp/B000000010">First</a></li>
        <li data-itemid="DUP1"><a id="itemName_DUP1" href="/dp/B000000011">Dup ID</a></li>
        <li data-itemid="DUP2"><a id="itemName_DUP2" href="/dp/B000000010">Dup ASIN</a></li>
        """)
        for i in 0..<260 {
            let asin = String(format: "B%09d", i + 100)
            blocks.append("""
            <li data-itemid="ID\(i)"><a id="itemName_ID\(i)" href="/dp/\(asin)">Item \(i)</a></li>
            """)
        }
        let html = "<ul>\(blocks.joined())</ul>"
        let result = AmazonWishListImport.parseHTML(html)
        XCTAssertEqual(result.items.count, AmazonWishListImport.maxItems)
        XCTAssertEqual(result.items.first?.title, "First")
        XCTAssertFalse(result.items.contains { $0.title == "Dup ID" || $0.title == "Dup ASIN" })
    }

    func testCursorTrackerPreventsLoops() {
        var tracker = AmazonWishListImport.CursorTracker()
        XCTAssertFalse(tracker.record(""))
        XCTAssertFalse(tracker.record("   "))
        XCTAssertTrue(tracker.record("lastEvalKey_1"))
        XCTAssertFalse(tracker.record("lastEvalKey_1"))
        XCTAssertTrue(tracker.record("lastEvalKey_2"))
    }

    func testSignInRedirectAndNavigationPolicy() {
        let signIn = URL(string: "https://www.amazon.com/ap/signin?openid.return_to=https://www.amazon.com/hz/wishlist/ls/ABC")!
        XCTAssertTrue(AmazonWishListImport.isSignInURL(signIn))
        XCTAssertEqual(AmazonWishListImport.navigationDecision(for: signIn), .signInRequired)

        let wishlist = URL(string: "https://www.amazon.com/hz/wishlist/ls/ABC123")!
        XCTAssertEqual(AmazonWishListImport.navigationDecision(for: wishlist), .allow)

        let shortLink = URL(string: "https://a.co/d/abc123")!
        XCTAssertEqual(AmazonWishListImport.navigationDecision(for: shortLink), .allow)

        let productPage = URL(string: "https://www.amazon.com/dp/B08N5WRWNW")!
        XCTAssertEqual(AmazonWishListImport.navigationDecision(for: productPage), .openExternally)

        let external = URL(string: "https://example.com/list")!
        XCTAssertEqual(AmazonWishListImport.navigationDecision(for: external), .openExternally)

        let insecure = URL(string: "http://www.amazon.com/hz/wishlist/ls/ABC123")!
        XCTAssertEqual(AmazonWishListImport.navigationDecision(for: insecure), .block)
    }

    func testImageHostAllowlist() {
        XCTAssertTrue(AmazonWishListImport.isAllowedImageURL("https://m.media-amazon.com/images/I/71abc.jpg"))
        XCTAssertTrue(AmazonWishListImport.isAllowedImageURL("https://images-na.ssl-images-amazon.com/images/I/61xyz.jpg"))
        XCTAssertFalse(AmazonWishListImport.isAllowedImageURL("http://m.media-amazon.com/images/I/71abc.jpg"))
        XCTAssertFalse(AmazonWishListImport.isAllowedImageURL("https://evil.example.com/images/I/71abc.jpg"))
        XCTAssertFalse(AmazonWishListImport.isAllowedImageURL("https://m.media-amazon.com.evil.com/x.jpg"))
    }

    func testCaptchaDetectionPausesExtraction() {
        let captchaHTML = "<html><title>Robot Check</title><body><form action=\"/errors/validateCaptcha\">Enter the characters you see below</form></body></html>"
        let result = AmazonWishListImport.parseHTML(captchaHTML)
        XCTAssertTrue(result.captchaDetected)
        XCTAssertTrue(result.items.isEmpty)
    }

    func testToGiftFieldsNeverStoresRawCDNURL() {
        let item = AmazonWishListImport.Item(
            itemID: "I1",
            asin: "B08N5WRWNW",
            title: "Headphones",
            price: "49.99",
            currency: "USD",
            imageURL: "https://m.media-amazon.com/images/I/71abc.jpg",
            requested: 3,
            purchased: 1,
            priority: .high,
            comment: "Black",
            productURL: "https://www.amazon.com/dp/B08N5WRWNW"
        )
        let withRawURL = AmazonWishListImport.toGiftFields([item], list: "Holiday", currency: "USD", thumbnails: ["I1": "https://m.media-amazon.com/images/I/71abc.jpg"])
        XCTAssertEqual(withRawURL.first?.image, "")
        XCTAssertEqual(withRawURL.first?.quantity, 2)
        XCTAssertEqual(withRawURL.first?.url, "https://www.amazon.com/dp/B08N5WRWNW")

        let dataURL = "data:image/jpeg;base64,/9j/4AAQSkZJRg=="
        let withThumb = AmazonWishListImport.toGiftFields([item], list: "Holiday", currency: "USD", thumbnails: ["I1": dataURL])
        XCTAssertEqual(withThumb.first?.image, dataURL)
    }

    func testDownloadThumbnailsSkipsDisallowedHosts() async {
        let items = [
            AmazonWishListImport.Item(itemID: "OK", asin: "B000000001", title: "A", imageURL: "https://m.media-amazon.com/images/I/a.jpg"),
            AmazonWishListImport.Item(itemID: "BAD", asin: "B000000002", title: "B", imageURL: "https://evil.example.com/b.jpg"),
        ]
        let thumbs = await AmazonWishListImport.downloadThumbnails(for: items) { _ in
            "data:image/jpeg;base64,/9j/4AAQSkZJRg=="
        }
        XCTAssertEqual(thumbs.keys.sorted(), ["OK"])
    }
}
