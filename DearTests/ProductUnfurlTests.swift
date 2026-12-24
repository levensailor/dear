import ImageIO
import UniformTypeIdentifiers
import XCTest

private final class FakePreviews: LinkPreviewSource {
    private(set) var asked: [URL] = []
    private let answer: LinkPreview?

    init(_ answer: LinkPreview?) { self.answer = answer }

    func preview(for url: URL) async -> LinkPreview? {
        asked.append(url)
        return answer
    }
}

final class ProductUnfurlTests: XCTestCase {
    private func fixtures() throws -> [String: Any] {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "unfurl-fixtures", withExtension: "json"))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    private func pairs(_ value: Any?) throws -> [[Any]] { try XCTUnwrap(value as? [[Any]]) }

    private func product(_ value: Any?) throws -> ProductUnfurl.Product {
        let json = try XCTUnwrap(value as? [String: String])
        return ProductUnfurl.Product(title: json["title"] ?? "", image: json["image"] ?? "", price: json["price"] ?? "",
                                     currency: json["currency"] ?? "", availability: json["availability"] ?? "", store: json["store"] ?? "")
    }

    func testURLsAreCleanedLikeTheWebAndTheProxy() throws {
        let all = try fixtures()
        for pair in try pairs(all["strip"]) { XCTAssertEqual(ProductUnfurl.stripTracking(pair[0] as! String), pair[1] as! String, pair[0] as! String) }
        for pair in try pairs(all["manual_hosts"]) { XCTAssertEqual(ProductUnfurl.isManualOnly(host: pair[0] as! String), pair[1] as! Bool, pair[0] as! String) }
        for pair in try pairs(all["store"]) { XCTAssertEqual(ProductUnfurl.store(for: pair[0] as! String), pair[1] as! String, pair[0] as! String) }
        for pair in try pairs(all["shopify_path"]) { XCTAssertEqual(ProductUnfurl.shopifyJSURL(pair[0] as! String), pair[1] as! String, pair[0] as! String) }
    }

    func testPricesAndAvailabilityNormalize() throws {
        let all = try fixtures()
        for pair in try pairs(all["availability"]) { XCTAssertEqual(ProductUnfurl.parseAvailability(pair[0]), pair[1] as! String, "\(pair[0])") }
        for pair in try pairs(all["price"]) { XCTAssertEqual(ProductUnfurl.parsePrice(pair[0]), pair[1] as! String, "\(pair[0])") }
    }

    /// M2: pages are read as data. Only `application/ld+json` scripts and meta tags count.
    func testPagesReadJSONLDThenOpenGraph() throws {
        let pages = try XCTUnwrap(try fixtures()["pages"] as? [[String: Any]])
        for page in pages {
            let name = page["name"] as! String
            let html = page["html"] as! String
            let found = ProductUnfurl.extractPage(html: html, url: page["url"] as! String)
            XCTAssertEqual(found, try product(page["product"]), name)
            XCTAssertEqual(ProductUnfurl.isReady(found, blocked: ProductUnfurl.pageBlocked(html: html, url: page["url"] as! String)), page["ready"] as! Bool, name)
        }
    }

    /// Amazon shares no OpenGraph image, so its photo and title come from its own markup, read only after a person pastes.
    func testAmazonPagesGiveTheirPhotoFromTheirOwnMarkup() throws {
        let pages = try XCTUnwrap(try fixtures()["amazon_pages"] as? [[String: Any]])
        XCTAssertFalse(pages.isEmpty)
        for page in pages {
            let name = page["name"] as! String
            let html = page["html"] as! String
            let url = page["url"] as! String
            let found = ProductUnfurl.extractPage(html: html, url: url)
            XCTAssertEqual(found, try product(page["product"]), name)
            XCTAssertEqual(ProductUnfurl.isReady(found, blocked: ProductUnfurl.pageBlocked(html: html, url: url)), page["ready"] as! Bool, name)
        }
        XCTAssertEqual(ProductUnfurl.dynamicImage("{\"https://a.test/1.jpg\":[100,80],\"https://a.test/2.jpg\":[200,150]}"), "https://a.test/2.jpg")
        XCTAssertEqual(ProductUnfurl.dynamicImage("[]"), "")
        XCTAssertTrue(ProductUnfurl.isAmazon(host: "a.co"))
        XCTAssertFalse(ProductUnfurl.isAmazon(host: "target.com"))
    }

    func testShopifyProductFilesAndMerge() throws {
        let all = try fixtures()
        for item in try XCTUnwrap(all["shopify"] as? [[String: Any]]) {
            XCTAssertEqual(ProductUnfurl.extractShopify(item["json"] as Any), try product(item["product"]), item["name"] as! String)
        }
        let merge = try XCTUnwrap(all["merge"] as? [String: Any])
        XCTAssertEqual(ProductUnfurl.merge(try product(merge["primary"]), try product(merge["fallback"])), try product(merge["out"]))
    }

    func testDeepJSONLDIsIgnored() {
        var deep = "{\"@type\":\"Product\",\"name\":\"Deep\"}"
        for _ in 0..<40 { deep = "{\"x\":\(deep)}" }
        let html = "<script type=\"application/ld+json\">[{\"@type\":\"Product\",\"name\":\"Deep\",\"nest\":\(deep)}]</script>"
        XCTAssertEqual(ProductUnfurl.extractPage(html: html, url: "https://deep.test/x").title, "")
    }

    func testALookupFillsTheFormButKeepsWhatWasTyped() {
        let now = Date(timeIntervalSince1970: 1_798_049_045)
        let found = ProductUnfurl.Product(title: "Blue Mug", image: "data:image/jpeg;base64,/9j/4AAQSkZJRg==", price: "24.00", currency: "CAD", availability: "in_stock", store: "Mug Shop")
        let ready = ProductUnfurl.Result.ready(url: "https://shop.test/p", product: found)
        let filled = ProductUnfurl.apply(ready, to: Gifts.Fields(recipient: "Mom", occasion: "Holiday 2026", url: "https://shop.test/p?utm_source=x"), now: now)
        XCTAssertEqual(filled, Gifts.Fields(title: "Blue Mug", recipient: "Mom", occasion: "Holiday 2026", store: "Mug Shop", url: "https://shop.test/p", price: "24.00",
                                            currency: "CAD", availability: "in_stock", checkedAt: "2026-12-23T18:04:05Z", image: found.image))
        let typed = ProductUnfurl.apply(ready, to: Gifts.Fields(title: "Mug for Mom", store: "Corner shop"), now: now)
        XCTAssertEqual([typed.title, typed.store, typed.price], ["Mug for Mom", "Corner shop", "24.00"])
        let manual = ProductUnfurl.apply(.manual(url: "https://www.amazon.com/dp/B1", store: "amazon.com"), to: Gifts.Fields(), now: now)
        XCTAssertEqual([manual.url, manual.store, manual.title, manual.checkedAt], ["https://www.amazon.com/dp/B1", "amazon.com", "", ""])
    }

    func testRefreshWaitsOutTheCooldownAndNeverRereadsAmazon() {
        let checked = Date(timeIntervalSince1970: 1_798_048_800)
        let gift = Gifts.Fields(url: "https://shop.test/p", checkedAt: ProductUnfurl.checkedStamp(checked))
        XCTAssertEqual(ProductUnfurl.refreshWait(gift, now: checked.addingTimeInterval(60)), ProductUnfurl.refreshCooldown - 60)
        XCTAssertEqual(ProductUnfurl.refreshWait(gift, now: checked.addingTimeInterval(ProductUnfurl.refreshCooldown)), 0)
        var amazon = gift
        amazon.url = "https://www.amazon.com/dp/B1"
        XCTAssertNil(ProductUnfurl.refreshWait(amazon, now: checked.addingTimeInterval(ProductUnfurl.refreshCooldown)))
        XCTAssertNil(ProductUnfurl.refreshWait(Gifts.Fields(), now: checked))
    }

    func testAmazonRefreshIsManualWithoutAFetch() async {
        let previews = FakePreviews(LinkPreview(title: "Should not be asked"))
        let result = await ProductUnfurl.lookup("https://www.amazon.com/dp/B000123/ref=sr_1_1?tag=x-20&th=1", refresh: true, previews: previews)
        XCTAssertEqual(result, .manual(url: "https://www.amazon.com/dp/B000123?th=1", store: "amazon.com"))
        let junk = await ProductUnfurl.lookup("javascript:alert(1)", refresh: false, previews: previews)
        XCTAssertEqual(junk, .manual(url: "", store: ""))
        XCTAssertTrue(previews.asked.isEmpty)
    }

    /// The buy box price Amazon keeps as JSON, priced in the country site's currency.
    func testAmazonBuyBoxPriceAndCurrency() {
        let block = #"<div class="a-section aok-hidden twister-plus-buying-options-price-data">{"desktop_buybox_group_1":[{"displayPrice":"$16.98","priceAmount":16.98}]}</div>"#
        XCTAssertEqual(ProductUnfurl.amazonPrice(html: block), "16.98")
        XCTAssertEqual(ProductUnfurl.amazonPrice(html: #"<div class="twister-plus-buying-options-price-data">not json</div>"#), "")
        XCTAssertEqual(ProductUnfurl.amazonPrice(html: "<p>no price</p>"), "")
        XCTAssertEqual(ProductUnfurl.amazonCurrency(host: "www.amazon.com"), "USD")
        XCTAssertEqual(ProductUnfurl.amazonCurrency(host: "www.amazon.co.uk"), "GBP")
        XCTAssertEqual(ProductUnfurl.amazonCurrency(host: "www.amazon.co.jp"), "")
        XCTAssertEqual(ProductUnfurl.amazonCurrency(host: "shop.test"), "")
    }

    /// The preview's title loses Amazon's "Amazon.com : … : Department" wrapping, and a site name, robot check, or error page is no name.
    func testPreviewTitlesNameTheProductOrNothing() {
        let amazon = "https://www.amazon.com/dp/B0C3L93F2Q?th=1"
        XCTAssertEqual(ProductUnfurl.previewTitle("Amazon.com : Nelko P21 Label Maker Machine with Tape, Bluetooth Label Printer, White : Office Products", url: amazon),
                       "Nelko P21 Label Maker Machine with Tape, Bluetooth Label Printer, White")
        XCTAssertEqual(ProductUnfurl.previewTitle("Amazon.co.uk: Kettle 2L &amp; Lid: Kitchen", url: "https://www.amazon.co.uk/dp/B0001"), "Kettle 2L & Lid: Kitchen")
        XCTAssertEqual(ProductUnfurl.previewTitle("Nelko P21 Label Maker", url: amazon), "Nelko P21 Label Maker")
        for placeholder in ["Amazon.com", "amazon", "Robot Check", "Sorry! Something went wrong!", "  ", "Are you a robot?"] {
            XCTAssertEqual(ProductUnfurl.previewTitle(placeholder, url: amazon), "", placeholder)
        }
        XCTAssertEqual(ProductUnfurl.previewTitle("etsy.com", url: "https://www.etsy.com/listing/1"), "")
        XCTAssertEqual(ProductUnfurl.previewTitle("Blue Mug : Kitchen", url: "https://shop.test/p"), "Blue Mug : Kitchen")
    }

    /// The preview image is stored as a small JPEG thumbnail, never as the address it came from.
    func testPreviewsMapToProductFieldsWithAThumbnail() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 600, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.9, green: 0.4, blue: 0.1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 600, height: 600))
        let png = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))

        let amazon = "https://www.amazon.com/dp/B0C3L93F2Q?th=1"
        let found = ProductUnfurl.product(from: LinkPreview(title: "Amazon.com : Nelko P21 Label Maker : Office Products", image: png as Data), url: amazon)
        XCTAssertEqual(found.title, "Nelko P21 Label Maker")
        XCTAssertEqual(found.store, "Amazon")
        XCTAssertTrue(found.image.hasPrefix("data:image/jpeg;base64,"))
        XCTAssertEqual(Gifts.cleanImage(found.image), found.image)
        let data = try XCTUnwrap(Data(base64Encoded: String(found.image.dropFirst("data:image/jpeg;base64,".count))))
        XCTAssertLessThanOrEqual(data.count, ProductUnfurl.thumbBytes)
        XCTAssertEqual([found.price, found.currency, found.availability], ["", "", ""])

        let shop = ProductUnfurl.product(from: LinkPreview(title: "Blue Mug", image: Data("https://cdn.test/mug.jpg".utf8)), url: "https://www.shop.test/p")
        XCTAssertEqual(shop, ProductUnfurl.Product(title: "Blue Mug", store: "shop.test"))
    }

    /// A page that gave nothing takes the preview; a page with a title keeps its own title and price and borrows only the photo.
    func testThePreviewFillsOnlyWhatThePageLacks() {
        let url = "https://www.amazon.com/dp/B0C3L93F2Q?th=1"
        let preview = ProductUnfurl.Product(title: "Nelko P21 Label Maker", image: "data:image/jpeg;base64,/9j/4AAQ", store: "Amazon")
        let manual = ProductUnfurl.Result.manual(url: url, store: "amazon.com")
        XCTAssertTrue(ProductUnfurl.needsPreview(manual))
        XCTAssertEqual(ProductUnfurl.combine(manual, with: preview), .ready(url: url, product: preview))
        XCTAssertEqual(ProductUnfurl.combine(manual, with: ProductUnfurl.Product(store: "Amazon")), manual)

        let page = ProductUnfurl.Product(title: "Nelko P21", price: "16.98", currency: "USD", store: "Amazon")
        let ready = ProductUnfurl.Result.ready(url: url, product: page)
        XCTAssertTrue(ProductUnfurl.needsPreview(ready))
        var withPhoto = page
        withPhoto.image = preview.image
        XCTAssertEqual(ProductUnfurl.combine(ready, with: preview), .ready(url: url, product: withPhoto))
        XCTAssertFalse(ProductUnfurl.needsPreview(.ready(url: url, product: withPhoto)))
        XCTAssertFalse(ProductUnfurl.needsPreview(.manual(url: "", store: "")))
    }

    /// Amazon's CAPTCHA page gives no title, and the item falls back to the placeholder only when the preview also fails.
    func testTheAmazonPlaceholderAppearsOnlyWhenEverySourceFails() {
        let url = "https://www.amazon.com/dp/B0C3L93F2Q?th=1"
        let now = Date(timeIntervalSince1970: 1_798_049_045)
        let captcha = ProductUnfurl.combine(.manual(url: url, store: "amazon.com"), with: ProductUnfurl.product(from: LinkPreview(title: "Amazon.com"), url: url))
        XCTAssertEqual(Gifts.pastedItem(url: url, list: "My wish list", currency: "USD", result: captcha, now: now).title, "Item from amazon.com")
        let named = ProductUnfurl.combine(.manual(url: url, store: "amazon.com"), with: ProductUnfurl.product(from: LinkPreview(title: "Amazon.com : Nelko P21 : Office Products"), url: url))
        let item = Gifts.pastedItem(url: url, list: "My wish list", currency: "USD", result: named, now: now)
        XCTAssertEqual([item.title, item.store], ["Nelko P21", "Amazon"])
    }

    func testThumbnailsAreSmallJPEGs() throws {
        let width = 1000, height = 800
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        for y in stride(from: 0, to: height, by: 8) {
            for x in stride(from: 0, to: width, by: 8) {
                context.setFillColor(CGColor(red: CGFloat((x * 7 + y) % 255) / 255, green: CGFloat((y * 3) % 255) / 255, blue: CGFloat((x ^ y) % 255) / 255, alpha: 1))
                context.fill(CGRect(x: x, y: y, width: 8, height: 8))
            }
        }
        let out = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))

        let url = ProductUnfurl.thumbnail(out as Data)
        XCTAssertTrue(url.hasPrefix("data:image/jpeg;base64,"))
        let data = try XCTUnwrap(Data(base64Encoded: String(url.dropFirst("data:image/jpeg;base64,".count))))
        XCTAssertLessThanOrEqual(data.count, ProductUnfurl.thumbBytes)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertLessThanOrEqual(max(image.width, image.height), ProductUnfurl.thumbEdge)
        XCTAssertEqual(Gifts.cleanImage(url), url)
        XCTAssertEqual(ProductUnfurl.thumbnail(Data("<svg onload=alert(1)>".utf8)), "")
    }

    /// A photo a person adds becomes the same small JPEG, and a pasted screenshot (TIFF) is allowed where a store's is not.
    func testAddedPhotosBecomeTheSameThumbnail() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 900, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 900, height: 300))
        let tiff = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(tiff, UTType.tiff.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))

        XCTAssertEqual(ProductUnfurl.thumbnail(tiff as Data), "")
        let url = ProductUnfurl.userPhoto(tiff as Data)
        XCTAssertTrue(url.hasPrefix("data:image/jpeg;base64,"))
        XCTAssertEqual(Gifts.cleanImage(url), url)
        let data = try XCTUnwrap(Data(base64Encoded: String(url.dropFirst("data:image/jpeg;base64,".count))))
        XCTAssertLessThanOrEqual(data.count, ProductUnfurl.thumbBytes)
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil)), 0, nil))
        XCTAssertEqual(image.width, ProductUnfurl.thumbEdge)
        XCTAssertEqual(image.height, 80)
        XCTAssertEqual(ProductUnfurl.userPhoto(Data("<svg onload=alert(1)>".utf8)), "")
        XCTAssertEqual(ProductUnfurl.userPhoto(Data()), "")
    }
}
