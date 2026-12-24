import Foundation

/// Gifts: one note per gift in a Gifts folder, plus `_gifts.md` holding occasions, recipients, budgets, tax, and currency.
/// Mirrors web/src/gifts.ts; both check shared/gifts-fixtures.json.
enum Gifts {
    enum Status: String, CaseIterable, Identifiable {
        case idea
        case toBuy = "to_buy"
        case ordered
        case toWrap = "to_wrap"
        case wrapped
        case given

        var id: String { rawValue }

        var label: String {
            switch self {
            case .idea: "Idea"
            case .toBuy: "To buy"
            case .ordered: "Ordered"
            case .toWrap: "To wrap"
            case .wrapped: "Wrapped"
            case .given: "Given"
            }
        }

        /// A gift ordered or further along counts as spent. A gift still to buy counts as planned; an idea counts as neither.
        var isSpent: Bool { [.ordered, .toWrap, .wrapped, .given].contains(self) }

        var next: Status? {
            let all = Status.allCases
            guard let index = all.firstIndex(of: self), index + 1 < all.count else { return nil }
            return all[index + 1]
        }
    }

    struct Fields: Equatable {
        var title = ""
        var recipient = ""
        var occasion = ""
        var status = Status.idea
        var store = ""
        var url = ""
        /// Two decimals, or "" when not set.
        var price = ""
        var currency = Gifts.defaultCurrency
        var hiddenWhere = ""
        var notes = ""
        /// Filled in from the product page: "", `in_stock`, `out_of_stock`, or `preorder`.
        var availability = ""
        /// When the product page was last read, `YYYY-MM-DDTHH:MM:SSZ`.
        var checkedAt = ""
        /// A stored JPEG thumbnail as a data URL, never a retailer's address.
        var image = ""
    }

    static let availabilities: [(value: String, label: String)] = [("", "Unknown"), ("in_stock", "In stock"), ("out_of_stock", "Out of stock"), ("preorder", "Pre-order")]

    static func availabilityLabel(_ value: String) -> String {
        availabilities.first { $0.value == value }?.label ?? "Unknown"
    }

    struct Recipient: Equatable {
        var name: String
        var budget: String
    }

    struct Occasion: Equatable {
        var name: String
        var recipients: [Recipient]
    }

    struct Config: Equatable {
        var currency = Gifts.defaultCurrency
        var tax = ""
        var occasions: [Occasion] = []
    }

    struct RecipientTotal: Equatable {
        var name: String
        var budget: Int?
        var spent: Int
        var planned: Int
        var gifts: Int
    }

    struct Totals: Equatable {
        var recipients: [RecipientTotal]
        var budget: Int
        var spent: Int
        var planned: Int
        var otherCurrency: Int
    }

    static let currencies = ["USD", "EUR", "GBP", "CAD", "AUD", "NZD", "JPY", "CHF", "CNY", "HKD", "SGD", "INR", "KRW", "MXN", "BRL", "ZAR", "SEK", "NOK", "DKK", "PLN"]
    static let defaultCurrency = "USD"
    static let configFileBase = "_gifts"
    static let marker = "config"

    /// Longest value kept for each field, in characters. A 40 KB JPEG is about 54,700 characters of data URL.
    enum Limit {
        static let title = 200
        static let name = 60
        static let store = 100
        static let url = 2000
        static let hiddenWhere = 120
        static let notes = 2000
        static let image = 56_000
    }

    // MARK: Folders

    static func isRoot(_ folder: String) -> Bool {
        folder.range(of: #"^Gifts(?: \d+)?$"#, options: .regularExpression) != nil
    }

    /// A Gifts folder or anything under one. Gift notes stay out of All Notes, Spotlight, Siri, and Shortcuts.
    static func isTree(_ folder: String) -> Bool {
        guard let top = folder.split(separator: "/").first else { return false }
        return isRoot(String(top))
    }

    /// The same CloudKit note id for one folder's `_gifts.md` on every client, matching `giftsConfigID` on the web.
    static func configID(folder: String) -> UUID {
        Kanban.noteID(kind: "gifts", folder: folder.split(separator: "/").first.map(String.init) ?? folder)
    }

    // MARK: Cleaning

    private static func isControl(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value < 0x20 || scalar.value == 0x7F || scalar.value == 0x2028 || scalar.value == 0x2029
    }

    private static func cap(_ text: String, _ max: Int) -> String {
        guard text.unicodeScalars.count > max else { return text }
        return String(String.UnicodeScalarView(text.unicodeScalars.prefix(max))).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func full(_ pattern: String, _ text: String) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
    }

    /// One line: control characters and line breaks become spaces, runs of spaces become one, and the length is capped.
    static func cleanLine(_ text: String, max: Int) -> String {
        var spaced = String.UnicodeScalarView()
        for scalar in text.unicodeScalars { spaced.append(isControl(scalar) ? " " : scalar) }
        let collapsed = String(spaced).replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return cap(collapsed.trimmingCharacters(in: .whitespacesAndNewlines), max)
    }

    /// A recipient or occasion name. A colon would read as a budget in `_gifts.md`, and a leading # as a heading.
    static func cleanName(_ text: String) -> String {
        let noColon = text.replacingOccurrences(of: ":", with: " ")
            .replacingOccurrences(of: #"^[\s#*-]+"#, with: "", options: .regularExpression)
        return cleanLine(noColon, max: Limit.name)
    }

    /// Notes keep their line breaks; every other control character goes.
    static func cleanNotes(_ text: String) -> String {
        let unified = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var kept = String.UnicodeScalarView()
        for scalar in unified.unicodeScalars { kept.append(scalar != "\n" && isControl(scalar) ? " " : scalar) }
        let trimmedLines = String(kept).components(separatedBy: "\n")
            .map { $0.replacingOccurrences(of: #"[ \t]+$"#, with: "", options: .regularExpression) }
            .joined(separator: "\n")
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        return cap(trimmedLines.trimmingCharacters(in: .whitespacesAndNewlines), Limit.notes)
    }

    /// An http or https address, or "".
    static func cleanURL(_ text: String) -> String {
        let url = cleanLine(text, max: Limit.url).replacingOccurrences(of: #"\s"#, with: "", options: .regularExpression)
        return url.range(of: #"^https?://[^\s/?#]+"#, options: [.regularExpression, .caseInsensitive]) != nil ? url : ""
    }

    /// "$1,234.5" becomes "1234.50". Anything that is not an amount becomes "".
    static func cleanMoney(_ text: String) -> String {
        let stripped = text.replacingOccurrences(of: #"[\s,$€£¥]"#, with: "", options: .regularExpression)
        guard let m = full(#"^(\d{1,7})(?:\.(\d{1,2}))?$"#, stripped) else { return "" }
        let whole = m[1].replacingOccurrences(of: #"^0+(?=\d)"#, with: "", options: .regularExpression)
        return whole + "." + m[2].padding(toLength: 2, withPad: "0", startingAt: 0)
    }

    /// A tax rate in percent, up to 99.999. "07.250" becomes "7.25".
    static func cleanTax(_ text: String) -> String {
        let stripped = text.replacingOccurrences(of: #"[\s%]"#, with: "", options: .regularExpression)
        guard let m = full(#"^(\d{1,2})(?:\.(\d{1,3}))?$"#, stripped) else { return "" }
        let whole = m[1].replacingOccurrences(of: #"^0+(?=\d)"#, with: "", options: .regularExpression)
        let fraction = m[2].replacingOccurrences(of: #"0+$"#, with: "", options: .regularExpression)
        let rate = fraction.isEmpty ? whole : whole + "." + fraction
        return rate == "0" ? "" : rate
    }

    static func cleanCurrency(_ text: String) -> String {
        let code = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return currencies.contains(code) ? code : defaultCurrency
    }

    static func cleanStatus(_ text: String) -> Status {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .replacingOccurrences(of: #"[\s-]+"#, with: "_", options: .regularExpression)
        return Status(rawValue: value) ?? .idea
    }

    static func cleanAvailability(_ text: String) -> String {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return availabilities.contains { $0.value == value } ? value : ""
    }

    static func cleanCheckedAt(_ text: String) -> String {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.range(of: #"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$"#, options: .regularExpression) != nil,
              ISO8601DateFormatter().date(from: value) != nil else { return "" }
        return value
    }

    /// Only a JPEG data URL small enough to sit in the note.
    static func cleanImage(_ text: String) -> String {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.count <= Limit.image, value.range(of: #"^data:image/jpeg;base64,[A-Za-z0-9+/]+={0,2}$"#, options: .regularExpression) != nil else { return "" }
        return value
    }

    /// Every field through the same cleaner, whether typed here, read from another device, or pasted.
    static func clean(_ fields: Fields) -> Fields {
        Fields(
            title: cleanLine(fields.title, max: Limit.title),
            recipient: cleanName(fields.recipient),
            occasion: cleanName(fields.occasion),
            status: fields.status,
            store: cleanLine(fields.store, max: Limit.store),
            url: cleanURL(fields.url),
            price: cleanMoney(fields.price),
            currency: cleanCurrency(fields.currency),
            hiddenWhere: cleanLine(fields.hiddenWhere, max: Limit.hiddenWhere),
            notes: cleanNotes(fields.notes),
            availability: cleanAvailability(fields.availability),
            checkedAt: cleanCheckedAt(fields.checkedAt),
            image: cleanImage(fields.image)
        )
    }

    // MARK: Gift notes

    private static func quoted(_ text: String) -> String { text.isEmpty ? "\"\"" : FrontMatter.yamlString(text) }

    /// A gift note: front matter only. The `title` key names the note. Product fields are written only once they are set.
    static func body(_ input: Fields) -> String {
        let gift = clean(input)
        var lines = [
            "---",
            "title: \(quoted(gift.title.isEmpty ? "Untitled gift" : gift.title))",
            "recipient: \(quoted(gift.recipient))",
            "occasion: \(quoted(gift.occasion))",
            "status: \(gift.status.rawValue)",
            "store: \(quoted(gift.store))",
            "url: \(quoted(gift.url))",
            "price: \(quoted(gift.price))",
            "currency: \(gift.currency)",
        ]
        if !gift.availability.isEmpty { lines.append("availability: \(gift.availability)") }
        if !gift.checkedAt.isEmpty { lines.append("checked_at: \(quoted(gift.checkedAt))") }
        lines += ["hidden_where: \(quoted(gift.hiddenWhere))", "notes: \(quoted(gift.notes))"]
        if !gift.image.isEmpty { lines.append("image: \(quoted(gift.image))") }
        lines += ["---", ""]
        return lines.joined(separator: "\n")
    }

    private static func properties(_ body: String) -> [String: String] {
        var out: [String: String] = [:]
        for property in FrontMatter.properties(FrontMatter.split(body).head) where out[property.key] == nil {
            out[property.key] = property.value.text
        }
        return out
    }

    static func read(_ body: String) -> Fields {
        let read = properties(body)
        func field(_ key: String) -> String { read[key] ?? "" }
        var fields = clean(Fields(
            title: field("title"), recipient: field("recipient"), occasion: field("occasion"), status: .idea,
            store: field("store"), url: field("url"), price: field("price"), currency: field("currency"),
            hiddenWhere: field("hidden_where"), notes: field("notes"),
            availability: field("availability"), checkedAt: field("checked_at"), image: field("image")
        ))
        fields.status = cleanStatus(field("status"))
        return fields
    }

    static func isConfigBody(_ body: String) -> Bool {
        properties(body)["gifts"] == marker
    }

    static func isConfig(path: String, body: String) -> Bool {
        let file = ((path as NSString).lastPathComponent as NSString).deletingPathExtension.lowercased()
        return file == configFileBase || file.hasPrefix(configFileBase + " ") || isConfigBody(body)
    }

    // MARK: Config

    private static func same(_ a: String, _ b: String) -> Bool { a.lowercased() == b.lowercased() }

    static func readConfig(_ body: String) -> Config {
        let read = properties(body)
        var occasions: [Occasion] = []
        var current: Int?
        for raw in FrontMatter.split(body).rest.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if let heading = full(#"^##[ \t]+(.+)$"#, line) {
                let name = cleanName(heading[1])
                current = nil
                guard !name.isEmpty else { continue }
                if let index = occasions.firstIndex(where: { same($0.name, name) }) {
                    current = index
                } else {
                    occasions.append(Occasion(name: name, recipients: []))
                    current = occasions.count - 1
                }
                continue
            }
            guard let index = current, let item = full(#"^[-*][ \t]+(.*?)(?::[ \t]*([^:]*))?$"#, line) else { continue }
            let name = cleanName(item[1])
            guard !name.isEmpty, !occasions[index].recipients.contains(where: { same($0.name, name) }) else { continue }
            occasions[index].recipients.append(Recipient(name: name, budget: cleanMoney(item[2])))
        }
        return Config(currency: cleanCurrency(read["currency"] ?? ""), tax: cleanTax(read["tax"] ?? ""), occasions: occasions)
    }

    /// `_gifts.md`. The heading keeps the file name, so the note never moves.
    static func configBody(_ config: Config) -> String {
        var lines = ["---", "gifts: \(marker)", "currency: \(cleanCurrency(config.currency))", "tax: \(quoted(cleanTax(config.tax)))", "---", "# \(configFileBase)"]
        var seen: [String] = []
        for occasion in config.occasions {
            let name = cleanName(occasion.name)
            guard !name.isEmpty, !seen.contains(where: { same($0, name) }) else { continue }
            seen.append(name)
            lines += ["", "## \(name)"]
            var people: [String] = []
            for recipient in occasion.recipients {
                let person = cleanName(recipient.name)
                guard !person.isEmpty, !people.contains(where: { same($0, person) }) else { continue }
                people.append(person)
                let budget = cleanMoney(recipient.budget)
                lines.append(budget.isEmpty ? "- \(person)" : "- \(person): \(budget)")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func freshConfig(year: Int) -> Config {
        Config(currency: defaultCurrency, tax: "", occasions: [Occasion(name: "Holiday \(year)", recipients: [])])
    }

    /// "Holiday 2025" becomes "Holiday 2026". A name without a year gets next year after it.
    static func nextOccasionName(_ name: String, thisYear: Int) -> String {
        if let m = full(#"^(.*?)(\d{4})(\D*)$"#, name), let year = Int(m[2]), year >= 1900 {
            return m[1] + String(year + 1) + m[3]
        }
        return "\(name) \(thisYear + 1)".trimmingCharacters(in: .whitespaces)
    }

    /// Copies an occasion's recipients and budgets into another, adding the occasion if it is new. Gifts never copy.
    static func copyOccasion(_ config: Config, from: String, to: String) -> Config {
        let target = cleanName(to)
        guard !target.isEmpty, let source = config.occasions.first(where: { same($0.name, from) }) else { return config }
        var out = config
        if let index = out.occasions.firstIndex(where: { same($0.name, target) }) {
            for recipient in source.recipients where !out.occasions[index].recipients.contains(where: { same($0.name, recipient.name) }) {
                out.occasions[index].recipients.append(recipient)
            }
        } else {
            out.occasions.append(Occasion(name: target, recipients: source.recipients))
        }
        return out
    }

    static func withOccasion(_ config: Config, _ name: String) -> Config {
        let clean = cleanName(name)
        guard !clean.isEmpty, !config.occasions.contains(where: { same($0.name, clean) }) else { return config }
        var out = config
        out.occasions.append(Occasion(name: clean, recipients: []))
        return out
    }

    /// Adds the recipient, or sets the budget of one already there.
    static func withRecipient(_ config: Config, occasion: String, name: String, budget: String) -> Config {
        let person = cleanName(name)
        var out = withOccasion(config, occasion)
        guard !person.isEmpty, let index = out.occasions.firstIndex(where: { same($0.name, cleanName(occasion)) }) else { return out }
        if let found = out.occasions[index].recipients.firstIndex(where: { same($0.name, person) }) {
            out.occasions[index].recipients[found].budget = cleanMoney(budget)
        } else {
            out.occasions[index].recipients.append(Recipient(name: person, budget: cleanMoney(budget)))
        }
        return out
    }

    static func withoutRecipient(_ config: Config, occasion: String, name: String) -> Config {
        var out = config
        for index in out.occasions.indices where same(out.occasions[index].name, occasion) {
            out.occasions[index].recipients.removeAll { same($0.name, name) }
        }
        return out
    }

    /// The config's occasions in order, then any only gifts name, A to Z.
    static func occasionNames(_ config: Config, gifts: [Fields]) -> [String] {
        var names = config.occasions.map(\.name)
        let extra = Set(gifts.map(\.occasion).filter { !$0.isEmpty }).sorted { $0.localizedCompare($1) == .orderedAscending }
        for name in extra where !names.contains(where: { same($0, name) }) { names.append(name) }
        return names
    }

    /// The occasion's recipients in order, then anyone only its gifts name. A recipient only gifts name has no budget.
    static func recipients(_ config: Config, occasion: String, gifts: [Fields]) -> [Recipient] {
        var out = config.occasions.first(where: { same($0.name, occasion) })?.recipients ?? []
        for gift in gifts where same(gift.occasion, occasion) && !gift.recipient.isEmpty && !out.contains(where: { same($0.name, gift.recipient) }) {
            out.append(Recipient(name: gift.recipient, budget: ""))
        }
        return out
    }

    // MARK: Money

    static func cents(_ money: String) -> Int {
        let clean = cleanMoney(money)
        let parts = clean.split(separator: ".")
        guard parts.count == 2, let whole = Int(parts[0]), let fraction = Int(parts[1]) else { return 0 }
        return whole * 100 + fraction
    }

    /// Spent plus tax, rounded half up to the cent, in whole-number arithmetic so every client gets the same total.
    static func withTax(_ amount: Int, tax: String) -> Int {
        let rate = cleanTax(tax)
        guard !rate.isEmpty else { return amount }
        let parts = rate.split(separator: ".", omittingEmptySubsequences: false)
        let whole = Int(parts[0]) ?? 0
        let fraction = parts.count > 1 ? Int(String(parts[1]).padding(toLength: 3, withPad: "0", startingAt: 0)) ?? 0 : 0
        let thousandths = whole * 1000 + fraction
        return amount + (amount * thousandths + 50_000) / 100_000
    }

    /// Budget against spent per recipient and for the occasion. Spent includes tax; only gifts in the board's currency add in.
    static func totals(_ config: Config, occasion: String, gifts: [Fields]) -> Totals {
        let people = recipients(config, occasion: occasion, gifts: gifts)
        let inOccasion = gifts.filter { same($0.occasion, occasion) }
        var otherCurrency = 0
        let rows = people.map { person -> RecipientTotal in
            var spent = 0
            var planned = 0
            var count = 0
            for gift in inOccasion where same(gift.recipient, person.name) {
                count += 1
                if gift.currency != config.currency {
                    if !gift.price.isEmpty { otherCurrency += 1 }
                    continue
                }
                if gift.status.isSpent { spent += cents(gift.price) } else if gift.status == .toBuy { planned += cents(gift.price) }
            }
            return RecipientTotal(
                name: person.name, budget: person.budget.isEmpty ? nil : cents(person.budget),
                spent: withTax(spent, tax: config.tax), planned: withTax(planned, tax: config.tax), gifts: count
            )
        }
        otherCurrency += inOccasion.filter { $0.recipient.isEmpty && $0.currency != config.currency && !$0.price.isEmpty }.count
        let unassigned = inOccasion.filter { $0.recipient.isEmpty && $0.currency == config.currency }
        let looseSpent = withTax(unassigned.filter { $0.status.isSpent }.reduce(0) { $0 + cents($1.price) }, tax: config.tax)
        let loosePlanned = withTax(unassigned.filter { $0.status == .toBuy }.reduce(0) { $0 + cents($1.price) }, tax: config.tax)
        return Totals(
            recipients: rows,
            budget: rows.reduce(0) { $0 + ($1.budget ?? 0) },
            spent: rows.reduce(looseSpent) { $0 + $1.spent },
            planned: rows.reduce(loosePlanned) { $0 + $1.planned },
            otherCurrency: otherCurrency
        )
    }

    static func formatMoney(_ amount: Int, currency: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency
        return formatter.string(from: NSNumber(value: Double(amount) / 100)) ?? String(format: "%.2f %@", Double(amount) / 100, currency)
    }
}
