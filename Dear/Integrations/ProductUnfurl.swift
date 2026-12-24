import CoreGraphics
import Foundation
import ImageIO
import LinkPresentation
import UniformTypeIdentifiers

/// What the system link preview (the one Messages shows) found for a page: its title and image bytes.
struct LinkPreview: Equatable {
    var title = ""
    var image = Data()
}

protocol LinkPreviewSource {
    func preview(for url: URL) async -> LinkPreview?
}

/// Apple's LinkPresentation, which loads the page on this device the way Safari does. One attempt, no retry.
struct SystemLinkPreview: LinkPreviewSource {
    func preview(for url: URL) async -> LinkPreview? {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                let provider = LPMetadataProvider()
                provider.timeout = ProductUnfurl.timeout
                provider.startFetchingMetadata(for: url) { metadata, error in
                    _ = provider
                    guard let metadata, error == nil else { return continuation.resume(returning: nil) }
                    let title = metadata.title ?? ""
                    guard let item = metadata.imageProvider ?? metadata.iconProvider else {
                        return continuation.resume(returning: LinkPreview(title: title))
                    }
                    _ = item.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                        continuation.resume(returning: LinkPreview(title: title, image: data ?? Data()))
                    }
                }
            }
        }
    }
}

/// Product details for a pasted gift link, fetched straight from this device.
/// Reading order: Shopify's `/products/<handle>.js`, then the page's Schema.org `Product` JSON-LD, then OpenGraph.
/// An Amazon page, read only when a person pastes a link or asks for its photo, also gives its title, photo, and price from its own markup.
/// When a person pastes a link and the page gives no title or photo, the system link preview fills them in.
/// Pages are read as text only: nothing in them is run or loaded, and the session keeps no cookies, cache, or referrer.
/// Matches `web/api/unfurl.py` and `web/src/unfurl.ts`; all three check shared/unfurl-fixtures.json.
enum ProductUnfurl {
    struct Product: Equatable {
        var title = ""
        var image = ""
        var price = ""
        var currency = ""
        var availability = ""
        var store = ""
    }

    enum Result: Equatable {
        case ready(url: String, product: Product)
        case manual(url: String, store: String)
    }

    /// A gift's product page is read again at most this often.
    static let refreshCooldown: TimeInterval = 15 * 60
    static let bodyLimit = 2 * 1024 * 1024
    static let timeout: TimeInterval = 8
    static let maxRedirects = 3
    static let thumbEdge = 240
    static let thumbBytes = 40 * 1024

    private static let ldBlockLimit = 512 * 1024
    private static let ldBlocks = 20
    private static let ldDepth = 32
    private static let imagePixels = 40_000_000
    private static let userAgent = "Mozilla/5.0 (compatible; DearGifts/1.0; +https://dearnotes.app)"
    private static let pageTypes = ["text/html", "application/xhtml+xml", "application/json", "application/ld+json"]
    private static let jsonTypes = ["application/json", "text/javascript", "application/javascript"]
    private static let imageTypes = ["image/jpeg", "image/png", "image/webp", "image/gif"]
    private static let amazonImageIDs: Set<String> = ["landingimage", "imgblkfront", "ebooksimgblkfront"]
    private static let trackingKeys: Set<String> = ["gclid", "dclid", "fbclid", "msclkid", "mc_eid", "mc_cid", "igshid", "_ga", "_gl", "ref", "ref_", "tag", "si", "yclid", "twclid", "gbraid", "wbraid"]
    private static let blockedMarkers = ["captcha", "robot check", "are you a robot", "not a robot", "access denied", "unusual traffic"]
    private static let errorTitles = ["something went wrong", "page not found"]
    private static let amazonStore = "Amazon"
    private static let amazonCurrencies = ["com": "USD", "ca": "CAD", "co.uk": "GBP", "com.au": "AUD", "de": "EUR", "fr": "EUR", "it": "EUR", "es": "EUR", "nl": "EUR", "ie": "EUR"]
    private static let productTypes: Set<String> = ["product", "productgroup"]
    private static let inStock: Set<String> = ["instock", "instoreonly", "onlineonly", "limitedavailability", "available"]
    private static let outOfStock: Set<String> = ["outofstock", "soldout", "discontinued", "oos", "unavailable"]
    private static let preorder: Set<String> = ["preorder", "presale", "backorder"]

    // MARK: Regular expressions

    private static func re(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        // The patterns are literals in this file, so they always compile.
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    private static let amazonHost = re(#"(^|\.)amazon\.(com|[a-z]{2}|co\.[a-z]{2}|com\.[a-z]{2})$"#)
    private static let amazonShort = re(#"(^|\.)(amzn\.to|amzn\.com|amzn\.eu|a\.co)$"#)
    private static let targetHost = re(#"(^|\.)target\.com$"#)
    private static let origin = re(#"^(https?://[^/?#]+)([^?#]*)"#, [.caseInsensitive])
    private static let shopifyPath = re(#"^(/[a-z]{2}(?:-[a-z]{2,4})?)?(?:/collections/[^/]+)?/products/([a-z0-9][a-z0-9._%-]*?)(?:\.js|\.json)?/?$"#, [.caseInsensitive])
    private static let hostPattern = re(#"^https?://([^/?#]+)"#, [.caseInsensitive])
    private static let httpURL = re(#"^https?://[^\s/?#]+"#, [.caseInsensitive])
    private static let metaTag = re(#"<meta\b[^>]*>"#, [.caseInsensitive])
    private static let imgTag = re(#"<img\b[^>]*>"#, [.caseInsensitive])
    private static let amazonTitle = re(#"<span\b[^>]*\bid\s*=\s*["']productTitle["'][^>]*>(.*?)</span\s*>"#, [.caseInsensitive, .dotMatchesLineSeparators])
    private static let amazonPriceData = re(#"<div\b[^>]*\bclass\s*=\s*["'][^"']*\btwister-plus-buying-options-price-data\b[^"']*["'][^>]*>(.*?)</div\s*>"#, [.caseInsensitive, .dotMatchesLineSeparators])
    private static let amazonTLD = re(#"(?:^|\.)amazon\.([a-z.]+)$"#)
    private static let amazonTitlePrefix = re(#"^amazon(?:\.[a-z]{2,3}){1,2}\s*:\s*"#, [.caseInsensitive])
    private static let anyTag = re(#"<[^>]*>"#)
    private static let scriptTag = re(#"<script\b([^>]*)>(.*?)</script\s*>"#, [.caseInsensitive, .dotMatchesLineSeparators])
    private static let attribute = re(#"([^\s=/>"']+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'>]+))"#)
    private static let entity = re(#"&(#[0-9]+|#[xX][0-9a-fA-F]+|[a-zA-Z]+);"#)

    private static func groups(_ regex: NSRegularExpression, _ text: String) -> [String]? {
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
    }

    private static func allGroups(_ regex: NSRegularExpression, _ text: String) -> [[String]] {
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
        }
    }

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool { groups(regex, text) != nil }

    // MARK: URLs

    /// Drops the fragment, tracking and affiliate query keys, and Amazon's `/ref=` path segment.
    static func stripTracking(_ url: String) -> String {
        let base = url.components(separatedBy: "#").first ?? ""
        let parts = base.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        let path = String(parts.first ?? "").replacingOccurrences(of: #"/ref=[^/?#]*"#, with: "", options: .regularExpression)
        let query = parts.count > 1 ? String(parts[1]) : ""
        let kept = query.split(separator: "&").map(String.init).filter { pair in
            let key = (pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? "").lowercased()
            return !key.hasPrefix("utm_") && !trackingKeys.contains(key)
        }
        return kept.isEmpty ? path : path + "?" + kept.joined(separator: "&")
    }

    static func host(of url: String) -> String {
        guard let authority = groups(hostPattern, url)?[1].components(separatedBy: "@").last else { return "" }
        if authority.hasPrefix("[") {
            return String(authority.dropFirst().split(separator: "]", maxSplits: 1, omittingEmptySubsequences: false).first ?? "").lowercased()
        }
        return String(authority.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).first ?? "").lowercased()
    }

    static func store(for url: String) -> String {
        let name = host(of: url)
        return name.hasPrefix("www.") ? String(name.dropFirst(4)) : name
    }

    /// Amazon and Target are read only when the link is pasted, never on a refresh; their terms forbid automated fetching.
    static func isManualOnly(host: String) -> Bool {
        var name = host.lowercased()
        if name.hasSuffix(".") { name.removeLast() }
        return matches(amazonHost, name) || matches(amazonShort, name) || matches(targetHost, name)
    }

    static func isAmazon(host: String) -> Bool {
        var name = host.lowercased()
        if name.hasSuffix(".") { name.removeLast() }
        return matches(amazonHost, name) || matches(amazonShort, name)
    }

    static func shopifyJSURL(_ url: String) -> String {
        guard let parts = groups(origin, url), let path = groups(shopifyPath, parts[2]) else { return "" }
        return "\(parts[1])\(path[1])/products/\(path[2]).js"
    }

    /// A redirect or image address made absolute against `base`, or "" when it is not http(s).
    static func absolute(_ location: String, base: String) -> String {
        var url = location.trimmingCharacters(in: .whitespacesAndNewlines)
        if url.hasPrefix("//") {
            url = "https:" + url
        } else if url.hasPrefix("/") {
            url = (groups(origin, base)?[1] ?? "") + url
        }
        guard matches(httpURL, url), url.count <= Gifts.Limit.url, url.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return "" }
        return url
    }

    // MARK: Values

    private static func isBool(_ number: NSNumber) -> Bool { CFGetTypeID(number) == CFBooleanGetTypeID() }

    /// Two decimals from a string or number, rounding half up past the cent, or "".
    static func parsePrice(_ raw: Any?) -> String {
        var text: String
        if let number = raw as? NSNumber, !(raw is String) {
            if isBool(number) { return "" }
            text = CFNumberIsFloatType(number) ? String(format: "%.6f", number.doubleValue) : number.stringValue
        } else if let string = raw as? String {
            text = string.trimmingCharacters(in: .whitespacesAndNewlines)
        } else {
            return ""
        }
        if text.contains("-") { return "" }
        text = text.replacingOccurrences(of: "[^0-9.,]", with: "", options: .regularExpression)
        if text.range(of: #"^[0-9]{1,3}(\.[0-9]{3})+,[0-9]{1,2}$"#, options: .regularExpression) != nil
            || text.range(of: #"^[0-9]+,[0-9]{1,2}$"#, options: .regularExpression) != nil {
            text = text.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".")
        } else {
            text = text.replacingOccurrences(of: ",", with: "")
        }
        guard let m = groups(re(#"^([0-9]{1,7})(?:\.([0-9]+))?$"#), text), let whole = Int(m[1]) else { return "" }
        let fraction = Array(m[2])
        let firstTwo = String((fraction + ["0", "0"]).prefix(2))
        var cents = whole * 100 + (Int(firstTwo) ?? 0)
        if fraction.count > 2, fraction[2] >= "5" { cents += 1 }
        guard cents > 0 else { return "" }
        return "\(cents / 100)." + String(format: "%02ld", cents % 100)
    }

    static func parseAvailability(_ raw: Any?) -> String {
        guard let text = raw as? String else { return "" }
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        let last = trimmed.components(separatedBy: "/").last ?? ""
        let word = last.lowercased().replacingOccurrences(of: "[^a-z]", with: "", options: .regularExpression)
        if inStock.contains(word) { return "in_stock" }
        if outOfStock.contains(word) { return "out_of_stock" }
        if preorder.contains(word) { return "preorder" }
        return ""
    }

    static func parseCurrency(_ raw: Any?) -> String {
        let code = (raw as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() ?? ""
        return code.range(of: "^[A-Z]{3}$", options: .regularExpression) != nil ? code : ""
    }

    /// The named and numeric character references retail pages use.
    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        let named: [String: String] = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{00A0}"]
        let ns = text as NSString
        var out = ""
        var cursor = 0
        for m in entity.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: cursor, length: m.range.location - cursor))
            let name = ns.substring(with: m.range(at: 1))
            var replacement: String?
            if name.hasPrefix("#x") || name.hasPrefix("#X") {
                replacement = UInt32(name.dropFirst(2), radix: 16).flatMap { Unicode.Scalar($0) }.map { String(Character($0)) }
            } else if name.hasPrefix("#") {
                replacement = UInt32(name.dropFirst(), radix: 10).flatMap { Unicode.Scalar($0) }.map { String(Character($0)) }
            } else {
                replacement = named[name.lowercased()]
            }
            out += replacement ?? ns.substring(with: m.range)
            cursor = m.range.location + m.range.length
        }
        return out + ns.substring(from: cursor)
    }

    // MARK: Reading a page

    private static func text(_ raw: Any?) -> String { raw as? String ?? "" }

    private static func firstImage(_ raw: Any?) -> String {
        var value = raw
        if let list = value as? [Any] { value = list.first }
        if let object = value as? [String: Any] { value = object["url"] ?? object["contentUrl"] }
        return value as? String ?? ""
    }

    private static func depth(_ value: Any) -> Int {
        var deepest = 0
        var stack: [(Any, Int)] = [(value, 1)]
        while let item = stack.popLast() {
            let (node, level) = item
            deepest = max(deepest, level)
            if deepest > ldDepth { return deepest }
            if let object = node as? [String: Any] {
                stack += object.values.filter { $0 is [String: Any] || $0 is [Any] }.map { ($0, level + 1) }
            } else if let list = node as? [Any] {
                stack += list.filter { $0 is [String: Any] || $0 is [Any] }.map { ($0, level + 1) }
            }
        }
        return deepest
    }

    private static func types(_ node: [String: Any]) -> Set<String> {
        let names: [Any] = (node["@type"] as? [Any]) ?? [node["@type"] as Any]
        return Set(names.compactMap { $0 as? String }.map { name in
            let last = name.components(separatedBy: "/").last ?? name
            return (last.components(separatedBy: ":").last ?? last).lowercased()
        })
    }

    private static func candidates(_ data: Any) -> [[String: Any]] {
        let items: [Any] = (data as? [Any]) ?? [data]
        var out: [[String: Any]] = []
        for item in items {
            guard let object = item as? [String: Any] else { continue }
            if let graph = object["@graph"] as? [Any] {
                out += graph.compactMap { $0 as? [String: Any] }
            } else {
                out.append(object)
            }
        }
        return out
    }

    private static func offers(_ raw: Any?) -> [[String: Any]] {
        ((raw as? [Any]) ?? [raw as Any]).compactMap { $0 as? [String: Any] }
    }

    private static func offerFields(_ offers: [[String: Any]]) -> (price: String, currency: String, availability: String) {
        var chosen: (String, String, String)?
        for offer in offers {
            var spec = offer["priceSpecification"]
            if let list = spec as? [Any] { spec = list.first }
            let specification = spec as? [String: Any] ?? [:]
            var price = parsePrice(offer["price"])
            if price.isEmpty { price = parsePrice(offer["lowPrice"]) }
            if price.isEmpty { price = parsePrice(specification["price"]) }
            var currency = parseCurrency(offer["priceCurrency"])
            if currency.isEmpty { currency = parseCurrency(specification["priceCurrency"]) }
            let fields = (price, currency, parseAvailability(offer["availability"]))
            if !price.isEmpty { return fields }
            if chosen == nil { chosen = fields }
        }
        return chosen ?? ("", "", "")
    }

    private static func product(fromLD node: [String: Any]) -> Product {
        var image = firstImage(node["image"])
        var (price, currency, availability) = offerFields(offers(node["offers"]))
        if price.isEmpty, let variants = node["hasVariant"] as? [Any], let variant = variants.compactMap({ $0 as? [String: Any] }).first {
            (price, currency, availability) = offerFields(offers(variant["offers"]))
            if image.isEmpty { image = firstImage(variant["image"]) }
        }
        return Product(title: decodeEntities(text(node["name"])), image: image, price: price, currency: currency, availability: availability)
    }

    static func looksBlocked(_ html: String) -> Bool {
        let lowered = html.lowercased()
        return blockedMarkers.contains { lowered.contains($0) }
    }

    /// A robot check rather than a product. An Amazon page that carries its product title or photo is a product page,
    /// even though its scripts mention a captcha.
    static func pageBlocked(html: String, url: String) -> Bool {
        guard looksBlocked(html) else { return false }
        guard isAmazon(host: host(of: url)) else { return true }
        let amazon = amazonMarkup(html: html, url: url)
        return amazon.title.isEmpty && amazon.image.isEmpty
    }

    // MARK: Amazon markup

    private static func attributes(_ tag: String) -> [String: String] {
        var values: [String: String] = [:]
        for attr in allGroups(attribute, tag) {
            let key = attr[1].lowercased()
            if values[key] == nil { values[key] = decodeEntities(attr[2] + attr[3] + attr[4]) }
        }
        return values
    }

    /// `data-a-dynamic-image` maps each size's address to its width and height. The smallest one at least a thumbnail wide
    /// is enough; without one, the largest.
    static func dynamicImage(_ json: String) -> String {
        guard let data = json.data(using: .utf8), let sizes = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return "" }
        var found: [(url: String, edge: Int)] = []
        for (url, value) in sizes {
            guard let pair = value as? [Any], pair.count >= 2, let width = (pair[0] as? NSNumber)?.intValue, let height = (pair[1] as? NSNumber)?.intValue,
                  width > 0, height > 0 else { continue }
            found.append((url: url, edge: max(width, height)))
        }
        found.sort { $0.edge != $1.edge ? $0.edge < $1.edge : $0.url < $1.url }
        return (found.first { $0.edge >= thumbEdge } ?? found.last)?.url ?? ""
    }

    /// The buy box price from the JSON Amazon keeps in its `twister-plus-buying-options-price-data` block, or "".
    static func amazonPrice(html: String) -> String {
        guard let block = groups(amazonPriceData, html)?[1],
              let data = try? JSONSerialization.jsonObject(with: Data(decodeEntities(block).utf8)) as? [String: Any] else { return "" }
        for key in data.keys.sorted() {
            guard let offers = data[key] as? [Any] else { continue }
            for case let offer as [String: Any] in offers {
                let price = parsePrice(offer["priceAmount"])
                if !price.isEmpty { return price }
            }
        }
        return ""
    }

    /// The currency an Amazon country site prices in, or "" when it isn't one Dear maps.
    static func amazonCurrency(host: String) -> String {
        var name = host.lowercased()
        if name.hasSuffix(".") { name.removeLast() }
        return groups(amazonTLD, name).flatMap { amazonCurrencies[$0[1]] } ?? ""
    }

    /// The title, photo, and price from Amazon's own markup: `#productTitle`, `#landingImage` (or a book cover's
    /// `#imgBlkFront`) through `data-a-dynamic-image`, `data-old-hires`, then `src`, and the buy box price.
    /// The store is "Amazon" once the page shows a product. Empty for any other store.
    static func amazonMarkup(html: String, url: String) -> Product {
        guard isAmazon(host: host(of: url)) else { return Product() }
        var image = ""
        for tag in allGroups(imgTag, html) {
            let values = attributes(tag[0])
            guard amazonImageIDs.contains((values["id"] ?? "").lowercased()) else { continue }
            for candidate in [dynamicImage(values["data-a-dynamic-image"] ?? ""), values["data-old-hires"] ?? "", values["src"] ?? ""] {
                image = absolute(candidate, base: url)
                if !image.isEmpty { break }
            }
            if !image.isEmpty { break }
        }
        var title = ""
        if let span = groups(amazonTitle, html) {
            let bare = span[1].replacingOccurrences(of: anyTag.pattern, with: " ", options: .regularExpression)
            title = Gifts.cleanLine(decodeEntities(bare), max: Gifts.Limit.title)
        }
        guard !title.isEmpty || !image.isEmpty else { return Product() }
        let price = amazonPrice(html: html)
        return Product(title: title, image: image, price: price, currency: price.isEmpty ? "" : amazonCurrency(host: host(of: url)), store: amazonStore)
    }

    /// JSON-LD `Product` first, then OpenGraph for anything it lacks.
    static func extractPage(html source: String, url: String) -> Product {
        let html = source.utf16.count > bodyLimit ? String(String.UnicodeScalarView(source.unicodeScalars.prefix(bodyLimit))) : source
        var meta: [String: String] = [:]
        for tag in allGroups(metaTag, html) {
            var values: [String: String] = [:]
            for attr in allGroups(attribute, tag[0]) {
                let key = attr[1].lowercased()
                if values[key] == nil { values[key] = decodeEntities(attr[2] + attr[3] + attr[4]) }
            }
            let key = (nonEmpty(values["property"]) ?? values["name"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !key.isEmpty, meta[key] == nil { meta[key] = values["content"] ?? "" }
        }
        var ld = Product()
        var seen = 0
        for script in allGroups(scriptTag, html) {
            var kind = ""
            for attr in allGroups(attribute, script[1]) where attr[1].lowercased() == "type" { kind = attr[2] + attr[3] + attr[4]; break }
            guard kind.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "application/ld+json" else { continue }
            seen += 1
            if seen > ldBlocks { break }
            guard script[2].utf16.count <= ldBlockLimit,
                  let data = try? JSONSerialization.jsonObject(with: Data(script[2].utf8), options: [.fragmentsAllowed]),
                  depth(data) <= ldDepth,
                  let node = candidates(data).first(where: { !types($0).isDisjoint(with: productTypes) }) else { continue }
            ld = product(fromLD: node)
            break
        }
        let og = Product(
            title: meta["og:title"] ?? "",
            image: meta["og:image"] ?? "",
            price: parsePrice(nonEmpty(meta["product:price:amount"]) ?? meta["og:price:amount"]),
            currency: parseCurrency(nonEmpty(meta["product:price:currency"]) ?? meta["og:price:currency"]),
            availability: parseAvailability(nonEmpty(meta["product:availability"]) ?? meta["og:availability"]),
            store: meta["og:site_name"] ?? ""
        )
        let merged = merge(merge(ld, og), amazonMarkup(html: html, url: url))
        let store = Gifts.cleanLine(merged.store, max: Gifts.Limit.store)
        return Product(
            title: Gifts.cleanLine(merged.title, max: Gifts.Limit.title),
            image: merged.image.isEmpty ? "" : absolute(merged.image, base: url),
            price: merged.price,
            currency: merged.currency,
            availability: merged.availability,
            store: store.isEmpty ? self.store(for: url) : store
        )
    }

    private static func nonEmpty(_ text: String?) -> String? { (text?.isEmpty ?? true) ? nil : text }

    /// A Shopify `/products/<handle>.js` file. Prices are in minor units; the file names no currency.
    static func extractShopify(_ json: Any) -> Product {
        guard let data = json as? [String: Any] else { return Product() }
        var image = text(data["featured_image"])
        if image.isEmpty, let images = data["images"] as? [Any] { image = text(images.first) }
        var price = ""
        if let number = data["price"] as? NSNumber, !(data["price"] is String), !isBool(number), !CFNumberIsFloatType(number) {
            let cents = number.int64Value
            if cents > 0, cents < 1_000_000_000 { price = "\(cents / 100)." + String(format: "%02lld", cents % 100) }
        }
        var availability = ""
        if let available = data["available"] as? NSNumber, isBool(available) { availability = available.boolValue ? "in_stock" : "out_of_stock" }
        return Product(title: Gifts.cleanLine(text(data["title"]), max: Gifts.Limit.title), image: image.isEmpty ? "" : absolute(image, base: ""),
                       price: price, availability: availability)
    }

    static func merge(_ primary: Product, _ fallback: Product) -> Product {
        func pick(_ a: String, _ b: String) -> String { a.isEmpty ? b : a }
        return Product(title: pick(primary.title, fallback.title), image: pick(primary.image, fallback.image), price: pick(primary.price, fallback.price),
                       currency: pick(primary.currency, fallback.currency), availability: pick(primary.availability, fallback.availability),
                       store: pick(primary.store, fallback.store))
    }

    /// A robot check's own title ("Robot Check") is never a product, even when the page also carries a price.
    static func isReady(_ product: Product, blocked: Bool) -> Bool {
        !product.title.isEmpty && !looksBlocked(product.title) && !(blocked && product.price.isEmpty)
    }

    // MARK: The system link preview

    /// A title that names the site, a robot check, or an error page rather than a product.
    static func isPlaceholderTitle(_ title: String, url: String) -> Bool {
        let lowered = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lowered.isEmpty else { return true }
        let site = store(for: url).lowercased()
        let brand = site.components(separatedBy: ".").first ?? site
        if [site, brand, "www." + site].contains(lowered) { return true }
        if isAmazon(host: host(of: url)), lowered.range(of: #"^(www\.)?amazon(\.[a-z]{2,3}){0,2}$"#, options: .regularExpression) != nil { return true }
        return looksBlocked(lowered) || errorTitles.contains { lowered.contains($0) }
    }

    /// A preview title as a product name. Amazon's page title reads "Amazon.com : <name> : <department>", so both ends go.
    static func previewTitle(_ raw: String, url: String) -> String {
        var title = Gifts.cleanLine(decodeEntities(raw), max: 1000)
        if isAmazon(host: host(of: url)), let prefix = groups(amazonTitlePrefix, title)?[0] {
            title = String(title.dropFirst(prefix.count))
            if let cut = title.range(of: " : ", options: .backwards) { title = String(title[..<cut.lowerBound]) }
        }
        title = Gifts.cleanLine(title, max: Gifts.Limit.title)
        return isPlaceholderTitle(title, url: url) ? "" : title
    }

    /// The preview as product fields: its title, its image as a stored thumbnail (never the address it came from), and the store.
    static func product(from preview: LinkPreview, url: String) -> Product {
        Product(title: previewTitle(preview.title, url: url), image: preview.image.isEmpty ? "" : userPhoto(preview.image),
                store: isAmazon(host: host(of: url)) ? amazonStore : store(for: url))
    }

    /// The page lookup with the preview filling what it lacks. Price and availability only ever come from the page.
    static func combine(_ result: Result, with preview: Product) -> Result {
        switch result {
        case .ready(let url, var product):
            if product.image.isEmpty { product.image = preview.image }
            return .ready(url: url, product: product)
        case .manual(let url, let store):
            guard !preview.title.isEmpty else { return result }
            var product = Product(title: preview.title, image: preview.image, store: preview.store)
            if product.store.isEmpty { product.store = store }
            return .ready(url: url, product: product)
        }
    }

    static func needsPreview(_ result: Result) -> Bool {
        switch result {
        case .ready(_, let product): return product.image.isEmpty
        case .manual(let url, _): return !url.isEmpty
        }
    }

    // MARK: Applying a lookup

    static func checkedStamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    /// The lookup applied to the form. A title or store already typed stays; price, availability, and the thumbnail update.
    static func apply(_ result: Result, to fields: Gifts.Fields, now: Date) -> Gifts.Fields {
        var out = fields
        switch result {
        case .manual(let url, let store):
            if !url.isEmpty { out.url = url }
            if fields.store.trimmingCharacters(in: .whitespaces).isEmpty { out.store = store }
        case .ready(let url, let product):
            if !url.isEmpty { out.url = url }
            if fields.title.trimmingCharacters(in: .whitespaces).isEmpty { out.title = product.title }
            if fields.store.trimmingCharacters(in: .whitespaces).isEmpty { out.store = product.store }
            if !product.price.isEmpty {
                out.price = product.price
                if Gifts.currencies.contains(product.currency) { out.currency = product.currency }
            }
            if !product.availability.isEmpty { out.availability = product.availability }
            if !product.image.isEmpty { out.image = product.image }
            out.checkedAt = checkedStamp(now)
        }
        return out
    }

    /// Seconds until the gift's page may be read again, or nil when it is never re-read (no link, or Amazon and Target).
    static func refreshWait(_ fields: Gifts.Fields, now: Date) -> TimeInterval? {
        let url = Gifts.cleanURL(fields.url)
        guard !url.isEmpty, !isManualOnly(host: host(of: url)) else { return nil }
        guard let checked = ISO8601DateFormatter().date(from: fields.checkedAt) else { return 0 }
        return max(0, checked.addingTimeInterval(refreshCooldown).timeIntervalSince(now))
    }

    static func asOf(_ checkedAt: String) -> String {
        guard let date = ISO8601DateFormatter().date(from: checkedAt) else { return "" }
        return "as of " + date.formatted(.dateTime.month(.abbreviated).day().year())
    }

    // MARK: Fetching

    private enum Failure: Error { case status, type, tooLarge, url }

    private struct Fetched { var data: Data; var url: String }

    /// Caps redirects and refuses any that leave https.
    private final class RedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        private var counts: [Int: Int] = [:]
        private let lock = NSLock()

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            lock.lock()
            let count = (counts[task.taskIdentifier] ?? 0) + 1
            counts[task.taskIdentifier] = count
            lock.unlock()
            guard count <= ProductUnfurl.maxRedirects, let scheme = request.url?.scheme?.lowercased(), scheme == "https" else {
                completionHandler(nil)
                return
            }
            var next = request
            next.setValue(nil, forHTTPHeaderField: "Referer")
            next.setValue(nil, forHTTPHeaderField: "Cookie")
            completionHandler(next)
        }
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        config.httpAdditionalHeaders = ["User-Agent": userAgent, "Accept-Language": "en-US,en;q=0.8"]
        return URLSession(configuration: config, delegate: RedirectGuard(), delegateQueue: nil)
    }()

    /// At most one request per second to each host.
    private actor HostGate {
        private var last: [String: Date] = [:]

        func wait(_ host: String) async {
            let now = Date()
            let ready = (last[host] ?? .distantPast).addingTimeInterval(1)
            last[host] = max(now, ready)
            if ready > now { try? await Task.sleep(nanoseconds: UInt64(ready.timeIntervalSince(now) * 1_000_000_000)) }
        }
    }

    private static let gate = HostGate()

    /// `truncate` keeps the first `bodyLimit` bytes of a longer body instead of failing. Pages use it: an Amazon product page
    /// runs past 2 MB, but its title, photo, and price come well before that. An image past the limit still fails.
    private static func fetch(_ address: String, accept: [String], truncate: Bool = false) async throws -> Fetched {
        guard var parts = URLComponents(string: address), let scheme = parts.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = parts.host, !host.isEmpty else { throw Failure.url }
        parts.scheme = "https"
        guard let url = parts.url else { throw Failure.url }
        await gate.wait(host.lowercased())
        var request = URLRequest(url: url)
        request.setValue(accept.joined(separator: ", ") + ", */*;q=0.1", forHTTPHeaderField: "Accept")
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw Failure.status }
        guard let mime = http.mimeType?.lowercased(), accept.contains(mime) else { throw Failure.type }
        if !truncate, http.expectedContentLength > Int64(bodyLimit) { throw Failure.tooLarge }
        var data = Data()
        for try await byte in bytes {
            if data.count == bodyLimit {
                if truncate { break }
                throw Failure.tooLarge
            }
            data.append(byte)
        }
        return Fetched(data: data, url: http.url?.absoluteString ?? address)
    }

    /// Looks up a pasted link. `refresh` is a re-read of a saved gift, which never touches Amazon or Target and never asks
    /// for a link preview. Get photo is started by a person, like a paste, so it passes `refresh: false`.
    static func lookup(_ input: String, refresh: Bool, previews: LinkPreviewSource = SystemLinkPreview()) async -> Result {
        let found = await readPage(input, refresh: refresh)
        guard !refresh, needsPreview(found) else { return found }
        let url: String
        switch found {
        case .ready(let address, _), .manual(let address, _): url = address
        }
        guard let address = URL(string: url), let preview = await previews.preview(for: address) else { return found }
        return combine(found, with: product(from: preview, url: url))
    }

    private static func readPage(_ input: String, refresh: Bool) async -> Result {
        let url = stripTracking(Gifts.cleanURL(input))
        let storeName = Self.store(for: url)
        let manual = Result.manual(url: url, store: storeName)
        guard !url.isEmpty, !(refresh && isManualOnly(host: host(of: url))) else { return manual }
        var shopify = Product()
        let jsURL = shopifyJSURL(url)
        if !jsURL.isEmpty, let fetched = try? await fetch(jsURL, accept: jsonTypes),
           let json = try? JSONSerialization.jsonObject(with: fetched.data) {
            shopify = extractShopify(json)
        }
        var fromPage = Product(store: storeName)
        var blocked = false
        do {
            let fetched = try await fetch(url, accept: pageTypes, truncate: true)
            let html = String(decoding: fetched.data, as: UTF8.self)
            fromPage = extractPage(html: html, url: fetched.url)
            blocked = pageBlocked(html: html, url: fetched.url)
        } catch {
            if shopify.title.isEmpty { return manual }
        }
        var product = merge(shopify, fromPage)
        if product.store.isEmpty { product.store = storeName }
        guard isReady(product, blocked: blocked) else { return manual }
        var image = ""
        if !product.image.isEmpty, let fetched = try? await fetch(product.image, accept: imageTypes) { image = thumbnail(fetched.data) }
        product.image = image
        return .ready(url: url, product: product)
    }

    /// Reads the product page again for its photo only, as a stored thumbnail, or "" when the store doesn't share one.
    static func photo(for url: String, previews: LinkPreviewSource = SystemLinkPreview()) async -> String {
        guard case .ready(_, let product) = await lookup(url, refresh: false, previews: previews) else { return "" }
        return product.image
    }

    /// Fetches a single image through the SSRF-guarded session and returns a resized JPEG data URL, or "".
    static func fetchThumbnail(from url: String) async -> String {
        guard let fetched = try? await fetch(url, accept: imageTypes) else { return "" }
        return thumbnail(fetched.data)
    }

    // MARK: Thumbnail

    private static let storeImageTypes: [UTType] = [.jpeg, .png, .webP, .gif]
    private static let photoTypes: [UTType] = [.jpeg, .png, .webP, .gif, .heic, .heif, .tiff, .bmp]
    /// A photo a person adds is refused past this size, before it is decoded.
    static let photoBytes = 25 * 1024 * 1024

    /// A photo a person pastes, drops, or chooses, scaled into the same thumbnail a product page gives. Phone photos
    /// (HEIC) and pasted screenshots (TIFF) are allowed here too.
    static func userPhoto(_ data: Data) -> String {
        data.count <= photoBytes ? thumbnail(data, types: photoTypes) : ""
    }

    /// A JPEG data URL at most 240 px on a side and 40 KB, or "" when the bytes aren't a usable image.
    static func thumbnail(_ data: Data) -> String {
        thumbnail(data, types: storeImageTypes)
    }

    private static func thumbnail(_ data: Data, types: [UTType]) -> String {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0,
              let type = CGImageSourceGetType(source).map({ $0 as String }),
              types.contains(where: { $0.identifier == type }) else { return "" }
        if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = properties[kCGImagePropertyPixelWidth] as? Int, let height = properties[kCGImagePropertyPixelHeight] as? Int,
           width * height > imagePixels { return "" }
        for edge in [thumbEdge, 180, 120] {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: edge,
            ]
            guard let scaled = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary), let flat = onWhite(scaled) else { return "" }
            for quality in [0.82, 0.7, 0.58, 0.46] {
                let out = NSMutableData()
                guard let destination = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return "" }
                CGImageDestinationAddImage(destination, flat, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
                guard CGImageDestinationFinalize(destination) else { return "" }
                if out.length <= thumbBytes { return "data:image/jpeg;base64," + (out as Data).base64EncodedString() }
            }
        }
        return ""
    }

    /// Transparent product shots go on white, since JPEG has no alpha.
    private static func onWhite(_ image: CGImage) -> CGImage? {
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(rect)
        context.draw(image, in: rect)
        return context.makeImage()
    }
}
