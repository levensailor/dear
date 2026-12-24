import Foundation

/// On-device, user-driven Amazon Wish List import (Option D2, macOS and iOS only).
/// Never fetches list pages headlessly; items are parsed only from the DOM of the visible WKWebView
/// after the user loads and scrolls the list themselves.
enum AmazonWishListImport {
    /// Single kill-switch so the next build can disable the feature quickly if needed.
    static let isEnabled = true
    static let maxItems = 250
    static let maxConcurrentThumbnails = 2
    static let disclaimer = "Dear isn't affiliated with Amazon."
    static let signInMessage = "Set this list to Public or Shared on Amazon, then try again."
    static let contentWorldName = "DearAmazonWishListImport"

    static let imageHostAllowlist: Set<String> = [
        "m.media-amazon.com",
        "images-na.ssl-images-amazon.com",
    ]

    struct Item: Equatable, Identifiable {
        var id: String { itemID.isEmpty ? asin : itemID }
        var itemID: String = ""
        var asin: String = ""
        var title: String = ""
        var price: String = ""
        var currency: String = ""
        var imageURL: String = ""
        var requested: Int = 1
        var purchased: Int = 0
        var priority: Gifts.Priority = .medium
        var comment: String = ""
        var productURL: String = ""
    }

    struct ParseResult: Equatable {
        var items: [Item] = []
        var nextCursor: String = ""
        var captchaDetected: Bool = false
    }

    enum NavigationDecision: Equatable {
        case allow
        case signInRequired
        case openExternally
        case block
    }

    /// Tracks seen pagination cursors (`lastEvaluatedKey` / `paginationToken`) to prevent loops.
    struct CursorTracker: Equatable {
        private(set) var seen: Set<String> = []

        /// Records a cursor token. Returns `true` if it is non-empty and has not been seen before.
        mutating func record(_ token: String) -> Bool {
            let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !seen.contains(trimmed) else { return false }
            seen.insert(trimmed)
            return true
        }
    }

    /// Read-only script evaluated in an isolated `WKContentWorld`. Never scrolls, clicks, fills forms, or mutates the DOM.
    static let domExtractionScript = """
    (function() {
        return document.documentElement ? document.documentElement.outerHTML : "";
    })();
    """

    // MARK: - Navigation & URL Policy

    private static let shortHosts: Set<String> = [
        "a.co", "amzn.to", "amzn.com", "amzn.eu", "amzn.asia",
    ]

    private static let wishlistPathPrefixes: [String] = [
        "/hz/wishlist/",
        "/gp/registry/wishlist/",
        "/registry/wishlist/",
        "/wishlist/",
    ]

    static func isSignInURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased(), ProductUnfurl.isAmazon(host: host) else { return false }
        let path = url.path.lowercased()
        return path.hasPrefix("/ap/signin") || path.hasPrefix("/ap/register") || path.hasPrefix("/ap/cvf")
    }

    static func isCaptchaURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased(), ProductUnfurl.isAmazon(host: host) else { return false }
        return url.path.lowercased().hasPrefix("/errors/validatecaptcha")
    }

    static func isWishlistPath(_ path: String) -> Bool {
        let lower = path.lowercased()
        return wishlistPathPrefixes.contains { lower.hasPrefix($0) }
    }

    /// Allows navigation only within Amazon hosts on wishlist paths (plus short links and Amazon's CAPTCHA page).
    /// Blocks `/ap/signin` with `.signInRequired` and opens other HTTPS links outside the web view.
    static func navigationDecision(for url: URL) -> NavigationDecision {
        guard let scheme = url.scheme?.lowercased() else { return .block }
        if scheme == "about" { return .allow }
        guard scheme == "https", let host = url.host?.lowercased(), !host.isEmpty else { return .block }
        guard ProductUnfurl.isAmazon(host: host) else { return .openExternally }
        if isSignInURL(url) { return .signInRequired }
        if shortHosts.contains(host) { return .allow }
        if isWishlistPath(url.path) || isCaptchaURL(url) { return .allow }
        return .openExternally
    }

    /// Only allows `https://` URLs from Amazon's image CDN host allowlist.
    static func isAllowedImageURL(_ urlString: String) -> Bool {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= Gifts.Limit.url,
              trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              components.user == nil, components.password == nil,
              let host = components.host?.lowercased(),
              imageHostAllowlist.contains(host) else {
            return false
        }
        return true
    }

    static func isCaptcha(html: String, url: URL? = nil) -> Bool {
        if let url, isCaptchaURL(url) { return true }
        return ProductUnfurl.looksBlocked(html)
    }

    // MARK: - HTML Parsing

    private static func re(_ pattern: String, _ options: NSRegularExpression.Options = [.caseInsensitive, .dotMatchesLineSeparators]) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    private static let itemBlockRE = re(#"<li\b[^>]*?(?:data-itemid="([^"]+)"|id="item_([A-Z0-9]+)")[^>]*>(.*?)</li>"#)
    private static let asinParamRE = re(#"asin:([A-Z0-9]{10})"#)
    private static let asinHrefRE = re(#"/(?:dp|gp/product)/([A-Z0-9]{10})\b"#)
    private static let dataPriceRE = re(#"data-price="([^"]+)""#)
    private static let itemNameTagRE = re(#"<a\b[^>]*id="itemName_[^"]*"[^>]*>(.*?)</a>"#)
    private static let titleAttrRE = re(#"\btitle="([^"]+)""#)
    private static let itemPriceTagRE = re(#"id="itemPrice_[^"]*"[^>]*>(.*?)</(?:span|div)>"#)
    private static let priceNumberRE = re(#"([\$£€¥])?\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)"#)
    private static let imgTagRE = re(#"<img\b[^>]*>"#)
    private static let srcAttrRE = re(#"\bsrc="([^"]+)""#)
    private static let dynamicImgAttrRE = re(#"\bdata-a-dynamic-image="([^"]+)""#)
    private static let requestedRE = re(#"id="itemRequested_[^"]*"[^>]*>([^<]+)<"#)
    private static let purchasedRE = re(#"id="itemPurchased_[^"]*"[^>]*>([^<]+)<"#)
    private static let priorityRE = re(#"id="itemPriority_[^"]*"[^>]*>([^<]+)<"#)
    private static let commentRE = re(#"id="itemComment_[^"]*"[^>]*>(.*?)</(?:span|div|p)>"#)
    private static let htmlTagRE = re(#"<[^>]+>"#)
    private static let cursorParamRE = re(#"(?:lastEvaluatedKey|paginationToken)=([^&"'\s<>]+)"#)
    private static let cursorInputRE = re(#"name="(?:lastEvaluatedKey|paginationToken)"[^>]*value="([^"]+)""#)

    private static func firstGroup(_ regex: NSRegularExpression, in text: String, group: Int = 1) -> String {
        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              group < match.numberOfRanges,
              let swiftRange = Range(match.range(at: group), in: text) else { return "" }
        return String(text[swiftRange])
    }

    private static func stripTags(_ html: String) -> String {
        let range = NSRange(html.startIndex..., in: html)
        let plain = htmlTagRE.stringByReplacingMatches(in: html, range: range, withTemplate: " ")
        return ProductUnfurl.decodeEntities(plain)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parsePriority(_ raw: String) -> Gifts.Priority {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.contains("high") { return .high }
        if lower.contains("low") { return .low }
        return .medium
    }

    private static func currencyFromSymbol(_ symbol: String) -> String {
        switch symbol {
        case "$": return "USD"
        case "£": return "GBP"
        case "€": return "EUR"
        case "¥": return "JPY"
        default: return ""
        }
    }

    private static func extractImageURL(from block: String) -> String {
        let range = NSRange(block.startIndex..., in: block)
        for match in imgTagRE.matches(in: block, range: range) {
            guard let swiftRange = Range(match.range, in: block) else { continue }
            let tag = String(block[swiftRange])
            let dyn = ProductUnfurl.decodeEntities(firstGroup(dynamicImgAttrRE, in: tag))
            if !dyn.isEmpty {
                let candidate = ProductUnfurl.dynamicImage(dyn)
                if isAllowedImageURL(candidate) { return candidate }
            }
            let src = ProductUnfurl.decodeEntities(firstGroup(srcAttrRE, in: tag))
            if isAllowedImageURL(src) { return src }
        }
        return ""
    }

    private static func productOrigin(for baseURL: String) -> String {
        if let url = URL(string: baseURL),
           let host = url.host?.lowercased(),
           ProductUnfurl.isAmazon(host: host),
           !shortHosts.contains(host) {
            return "https://\(host)"
        }
        return "https://www.amazon.com"
    }

    static func extractNextCursor(from html: String) -> String {
        let fromParam = ProductUnfurl.decodeEntities(firstGroup(cursorParamRE, in: html))
        if !fromParam.isEmpty { return fromParam.removingPercentEncoding ?? fromParam }
        let fromInput = ProductUnfurl.decodeEntities(firstGroup(cursorInputRE, in: html))
        return fromInput.removingPercentEncoding ?? fromInput
    }

    /// Parses rendered Amazon Wish List HTML into deduplicated, unpurchased items (capped at `maxItems`).
    static func parseHTML(_ html: String, baseURL: String = "https://www.amazon.com") -> ParseResult {
        if isCaptcha(html: html, url: URL(string: baseURL)) {
            return ParseResult(items: [], nextCursor: "", captchaDetected: true)
        }

        let origin = productOrigin(for: baseURL)
        let fullRange = NSRange(html.startIndex..., in: html)
        let matches = itemBlockRE.matches(in: html, range: fullRange)

        var items: [Item] = []
        var seenIDs: Set<String> = []
        var seenASINs: Set<String> = []

        for match in matches {
            if items.count >= maxItems { break }
            guard let blockRange = Range(match.range, in: html) else { continue }
            let block = String(html[blockRange])

            let dataItemID = match.range(at: 1).location != NSNotFound
                ? Range(match.range(at: 1), in: html).map { String(html[$0]) } ?? ""
                : ""
            let idAttr = match.range(at: 2).location != NSNotFound
                ? Range(match.range(at: 2), in: html).map { String(html[$0]) } ?? ""
                : ""
            let itemID = dataItemID.isEmpty ? idAttr : dataItemID

            var asin = firstGroup(asinParamRE, in: block)
            if asin.isEmpty { asin = firstGroup(asinHrefRE, in: block) }
            asin = asin.uppercased()

            if !itemID.isEmpty, seenIDs.contains(itemID) { continue }
            if !asin.isEmpty, seenASINs.contains(asin) { continue }

            // Title from itemName_ link's title attribute or inner text
            var title = ""
            if let nameMatch = itemNameTagRE.firstMatch(in: block, range: NSRange(block.startIndex..., in: block)),
               let tagRange = Range(nameMatch.range, in: block) {
                let tag = String(block[tagRange])
                let attrTitle = ProductUnfurl.decodeEntities(firstGroup(titleAttrRE, in: tag))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !attrTitle.isEmpty {
                    title = attrTitle
                } else if let innerRange = Range(nameMatch.range(at: 1), in: block) {
                    title = stripTags(String(block[innerRange]))
                }
            }
            guard !title.isEmpty else { continue }

            // Requested & purchased quantities — skip already-purchased items
            let requested = Int(firstGroup(requestedRE, in: block).trimmingCharacters(in: .whitespacesAndNewlines)) ?? 1
            let purchased = Int(firstGroup(purchasedRE, in: block).trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
            if requested > 0 && purchased >= requested { continue }

            // Price & currency
            var price = ""
            var currency = ""
            let dataPrice = firstGroup(dataPriceRE, in: block).trimmingCharacters(in: .whitespacesAndNewlines)
            if !dataPrice.isEmpty && dataPrice != "-Infinity" {
                price = ProductUnfurl.parsePrice(dataPrice)
            }
            if price.isEmpty {
                let priceHTML = firstGroup(itemPriceTagRE, in: block)
                let priceText = stripTags(priceHTML)
                if let m = priceNumberRE.firstMatch(in: priceText, range: NSRange(priceText.startIndex..., in: priceText)) {
                    if m.range(at: 1).location != NSNotFound, let r = Range(m.range(at: 1), in: priceText) {
                        currency = currencyFromSymbol(String(priceText[r]))
                    }
                    if let r = Range(m.range(at: 2), in: priceText) {
                        price = ProductUnfurl.parsePrice(String(priceText[r]))
                    }
                }
            }

            let imageURL = extractImageURL(from: block)
            let priority = parsePriority(firstGroup(priorityRE, in: block))
            let comment = stripTags(firstGroup(commentRE, in: block))
            let productURL = asin.isEmpty ? "" : "\(origin)/dp/\(asin)"

            if !itemID.isEmpty { seenIDs.insert(itemID) }
            if !asin.isEmpty { seenASINs.insert(asin) }

            items.append(Item(
                itemID: itemID,
                asin: asin,
                title: title,
                price: price,
                currency: currency,
                imageURL: imageURL,
                requested: max(1, requested),
                purchased: max(0, purchased),
                priority: priority,
                comment: comment,
                productURL: productURL
            ))
        }

        return ParseResult(
            items: items,
            nextCursor: extractNextCursor(from: html),
            captchaDetected: false
        )
    }

    // MARK: - Thumbnail Download (Bounded Concurrency, Allowlist, SSRF-Guarded)

    /// Downloads thumbnails for parsed items, at most `maxConcurrentThumbnails` (2) at a time,
    /// from the Amazon image CDN allowlist through `ProductUnfurl`'s SSRF guard.
    /// Never retries in a loop; failed images are simply omitted.
    static func downloadThumbnails(
        for items: [Item],
        fetcher: @escaping @Sendable (String) async -> String = { await ProductUnfurl.fetchThumbnail(from: $0) }
    ) async -> [String: String] {
        let targets: [(id: String, url: String)] = items.compactMap { item in
            guard isAllowedImageURL(item.imageURL) else { return nil }
            return (item.id, item.imageURL)
        }
        guard !targets.isEmpty else { return [:] }

        var results: [String: String] = [:]
        var index = 0

        await withTaskGroup(of: (String, String).self) { group in
            let initial = min(maxConcurrentThumbnails, targets.count)
            for _ in 0..<initial {
                let target = targets[index]
                index += 1
                group.addTask { (target.id, await fetcher(target.url)) }
            }
            for await (id, dataURL) in group {
                if !dataURL.isEmpty { results[id] = dataURL }
                if index < targets.count {
                    let next = targets[index]
                    index += 1
                    group.addTask { (next.id, await fetcher(next.url)) }
                }
            }
        }
        return results
    }

    // MARK: - Conversion to Dear Wish List Items

    /// Converts parsed items into `Gifts.Fields`. Never stores raw retailer CDN URLs — only resized JPEG data URLs.
    static func toGiftFields(
        _ items: [Item],
        list: String,
        currency: String,
        thumbnails: [String: String] = [:]
    ) -> [Gifts.Fields] {
        let defaultCurrency = Gifts.cleanCurrency(currency)
        return items.prefix(maxItems).map { item in
            let remaining = max(1, item.requested - item.purchased)
            let thumb = thumbnails[item.id] ?? ""
            let safeThumb = thumb.hasPrefix("data:image/jpeg;base64,") ? thumb : ""
            return Gifts.clean(Gifts.Fields(
                title: item.title,
                list: list,
                recipient: "",
                price: item.price,
                currency: item.currency.isEmpty ? defaultCurrency : item.currency,
                status: .idea,
                priority: item.priority,
                quantity: remaining,
                url: item.productURL,
                store: item.productURL.isEmpty ? "amazon.com" : ProductUnfurl.store(for: item.productURL),
                availability: "",
                checkedAt: "",
                image: safeThumb,
                notes: item.comment
            ))
        }
    }
}
