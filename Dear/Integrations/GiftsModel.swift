import Foundation

/// Gifts: one note per item in a Gifts folder, plus `_gifts.md` holding the lists, their people, budgets, tax, and currency.
/// Mirrors web/src/gifts.ts; both check shared/gifts-fixtures.json.
enum Gifts {
    /// What the `status` key stores. Older clients show all six, so an item keeps its stored value while its state is unchanged.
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

        var state: State {
            switch self {
            case .idea, .toBuy: .wanted
            case .ordered, .toWrap, .wrapped: .purchased
            case .given: .received
            }
        }
    }

    /// The three states a person sees.
    enum State: String, CaseIterable, Identifiable {
        case wanted
        case purchased
        case received

        var id: String { rawValue }

        var label: String {
            switch self {
            case .wanted: "Wanted"
            case .purchased: "Purchased"
            case .received: "Received / Given"
            }
        }

        var rank: Int { State.allCases.firstIndex(of: self) ?? 0 }
    }

    /// The stored status for a state. A status already in that state is kept, so an older client still sees To wrap or Wrapped.
    static func status(for state: State, current: Status) -> Status {
        if current.state == state { return current }
        switch state {
        case .wanted: return .idea
        case .purchased: return .ordered
        case .received: return .given
        }
    }

    /// Wrapping only applies to something purchased and not yet given.
    static func withWrapped(_ status: Status, _ wrapped: Bool) -> Status {
        guard status.state == .purchased else { return status }
        if wrapped { return .wrapped }
        return status == .wrapped ? .ordered : status
    }

    enum Priority: String, CaseIterable, Identifiable {
        case must
        case nice

        var id: String { rawValue }
        var label: String { self == .must ? "Must have" : "Nice to have" }
    }

    struct Fields: Equatable {
        var title = ""
        var recipient = ""
        /// The list the item is on. The key stays `occasion` so older clients keep reading it.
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
        var priority = Priority.nice
        /// 1 to 99.
        var quantity = 1
        /// When the item was added, `YYYY-MM-DDTHH:MM:SSZ`. Items from before this key sort by when the note last changed.
        var added = ""
    }

    static let availabilities: [(value: String, label: String)] = [("", "Unknown"), ("in_stock", "In stock"), ("out_of_stock", "Out of stock"), ("preorder", "Pre-order")]

    static func availabilityLabel(_ value: String) -> String {
        availabilities.first { $0.value == value }?.label ?? "Unknown"
    }

    struct Recipient: Equatable {
        var name: String
        var budget: String
    }

    /// A list. `date` is `YYYY-MM-DD` or ""; `budget` is two decimals or "".
    struct GiftList: Equatable {
        var name: String
        var date = ""
        var budget = ""
        var recipients: [Recipient] = []
    }

    struct Config: Equatable {
        var currency = Gifts.defaultCurrency
        var tax = ""
        var lists: [GiftList] = []
    }

    struct RecipientTotal: Equatable {
        var name: String
        var budget: Int?
        var spent: Int
        var planned: Int
        var gifts: Int
    }

    /// `budget` is 0 when the list has none.
    struct Totals: Equatable {
        var recipients: [RecipientTotal]
        var budget: Int
        var spent: Int
        var planned: Int
        var otherCurrency: Int
    }

    static let currencies = ["USD", "EUR", "GBP", "CAD", "AUD", "NZD", "JPY", "CHF", "CNY", "HKD", "SGD", "INR", "KRW", "MXN", "BRL", "ZAR", "SEK", "NOK", "DKK", "PLN"]
    static let defaultCurrency = "USD"
    static let defaultListName = "My wish list"
    static let maxQuantity = 99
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

    private static func full(_ pattern: String, _ text: String, options: NSRegularExpression.Options = []) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: options) else { return nil }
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

    /// A person or list name. A colon would read as a budget in `_gifts.md`, and a leading # as a heading.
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

    static func cleanPriority(_ text: String) -> Priority {
        text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "must" ? .must : .nice
    }

    /// A whole number from 1 to 99; anything else is 1.
    static func cleanQuantity(_ text: String) -> Int {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.range(of: #"^\d{1,2}$"#, options: .regularExpression) != nil, let count = Int(value) else { return 1 }
        return (1...maxQuantity).contains(count) ? count : 1
    }

    static func cleanQuantity(_ count: Int) -> Int {
        (1...maxQuantity).contains(count) ? count : 1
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

    /// A calendar date, `YYYY-MM-DD`, or "".
    static func cleanDate(_ text: String) -> String {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let m = full(#"^(\d{4})-(\d{2})-(\d{2})$"#, value), let year = Int(m[1]), let month = Int(m[2]), let day = Int(m[3]) else { return "" }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return "" }
        let read = calendar.dateComponents([.year, .month, .day], from: date)
        return read.year == year && read.month == month && read.day == day ? value : ""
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
            image: cleanImage(fields.image),
            priority: fields.priority,
            quantity: cleanQuantity(fields.quantity),
            added: cleanCheckedAt(fields.added)
        )
    }

    static func empty(list: String, recipient: String = "") -> Fields {
        Fields(recipient: recipient, occasion: list)
    }

    // MARK: Item notes

    private static func quoted(_ text: String) -> String { text.isEmpty ? "\"\"" : FrontMatter.yamlString(text) }

    /// An item note: front matter only. The `title` key names the note. Optional fields are written only once they are set.
    static func body(_ input: Fields) -> String {
        let gift = clean(input)
        var lines = [
            "---",
            "title: \(quoted(gift.title.isEmpty ? "Untitled item" : gift.title))",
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
        if gift.priority == .must { lines.append("priority: must") }
        if gift.quantity != 1 { lines.append("quantity: \(gift.quantity)") }
        if !gift.added.isEmpty { lines.append("added: \(quoted(gift.added))") }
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
            availability: field("availability"), checkedAt: field("checked_at"), image: field("image"),
            priority: cleanPriority(field("priority")), quantity: cleanQuantity(field("quantity")), added: field("added")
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

    static func same(_ a: String, _ b: String) -> Bool { a.lowercased() == b.lowercased() }

    /// Lists are `## Name` sections. A section may start with `date:` and `budget:` lines, which older clients skip,
    /// then one `- Person: budget` line per person.
    static func readConfig(_ body: String) -> Config {
        let read = properties(body)
        var lists: [GiftList] = []
        var current: Int?
        for raw in FrontMatter.split(body).rest.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if let heading = full(#"^##[ \t]+(.+)$"#, line) {
                let name = cleanName(heading[1])
                current = nil
                guard !name.isEmpty else { continue }
                if let index = lists.firstIndex(where: { same($0.name, name) }) {
                    current = index
                } else {
                    lists.append(GiftList(name: name))
                    current = lists.count - 1
                }
                continue
            }
            guard let index = current else { continue }
            if let detail = full(#"^(date|budget):[ \t]*(.*)$"#, line, options: .caseInsensitive) {
                if detail[1].lowercased() == "date" {
                    if lists[index].date.isEmpty { lists[index].date = cleanDate(detail[2]) }
                } else if lists[index].budget.isEmpty {
                    lists[index].budget = cleanMoney(detail[2])
                }
                continue
            }
            guard let item = full(#"^[-*][ \t]+(.*?)(?::[ \t]*([^:]*))?$"#, line) else { continue }
            let name = cleanName(item[1])
            guard !name.isEmpty, !lists[index].recipients.contains(where: { same($0.name, name) }) else { continue }
            lists[index].recipients.append(Recipient(name: name, budget: cleanMoney(item[2])))
        }
        return Config(currency: cleanCurrency(read["currency"] ?? ""), tax: cleanTax(read["tax"] ?? ""), lists: lists)
    }

    /// `_gifts.md`. The heading keeps the file name, so the note never moves.
    static func configBody(_ config: Config) -> String {
        var lines = ["---", "gifts: \(marker)", "currency: \(cleanCurrency(config.currency))", "tax: \(quoted(cleanTax(config.tax)))", "---", "# \(configFileBase)"]
        var seen: [String] = []
        for list in config.lists {
            let name = cleanName(list.name)
            guard !name.isEmpty, !seen.contains(where: { same($0, name) }) else { continue }
            seen.append(name)
            lines += ["", "## \(name)"]
            let date = cleanDate(list.date)
            let budget = cleanMoney(list.budget)
            if !date.isEmpty { lines.append("date: \(date)") }
            if !budget.isEmpty { lines.append("budget: \(budget)") }
            var people: [String] = []
            for recipient in list.recipients {
                let person = cleanName(recipient.name)
                guard !person.isEmpty, !people.contains(where: { same($0, person) }) else { continue }
                people.append(person)
                let personBudget = cleanMoney(recipient.budget)
                lines.append(personBudget.isEmpty ? "- \(person)" : "- \(person): \(personBudget)")
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    static func freshConfig() -> Config {
        Config(currency: defaultCurrency, tax: "", lists: [GiftList(name: defaultListName)])
    }

    /// Earlier versions started every board with an empty "Holiday <year>". While that is still the only list and nothing
    /// uses it, it reads as "My wish list". A list with items, people, a date, or a budget keeps its name.
    static func migrateConfig(_ config: Config, gifts: [Fields]) -> Config {
        guard config.lists.count == 1, let only = config.lists.first else { return config }
        let untouched = only.name.range(of: #"^Holiday \d{4}$"#, options: .regularExpression) != nil
            && only.recipients.isEmpty && only.date.isEmpty && only.budget.isEmpty
        guard untouched, !gifts.contains(where: { same($0.occasion, only.name) }) else { return config }
        var out = config
        out.lists[0].name = defaultListName
        return out
    }

    /// "Birthday 2025" becomes "Birthday 2026". A name without a year gets " (copy)".
    static func nextListName(_ name: String) -> String {
        if let m = full(#"^(.*?)(\d{4})(\D*)$"#, name), let year = Int(m[2]), year >= 1900 {
            return m[1] + String(year + 1) + m[3]
        }
        return "\(name) (copy)".trimmingCharacters(in: .whitespaces)
    }

    /// Copies a list's people and budgets into another, adding the list if it is new. Items and the date never copy.
    static func duplicateList(_ config: Config, from: String, to: String) -> Config {
        let target = cleanName(to)
        guard !target.isEmpty, let source = config.lists.first(where: { same($0.name, from) }) else { return config }
        var out = config
        if let index = out.lists.firstIndex(where: { same($0.name, target) }) {
            if out.lists[index].budget.isEmpty { out.lists[index].budget = source.budget }
            for recipient in source.recipients where !out.lists[index].recipients.contains(where: { same($0.name, recipient.name) }) {
                out.lists[index].recipients.append(recipient)
            }
        } else {
            out.lists.append(GiftList(name: target, date: "", budget: source.budget, recipients: source.recipients))
        }
        return out
    }

    static func withList(_ config: Config, _ name: String) -> Config {
        let clean = cleanName(name)
        guard !clean.isEmpty, !config.lists.contains(where: { same($0.name, clean) }) else { return config }
        var out = config
        out.lists.append(GiftList(name: clean))
        return out
    }

    /// Renames a list and sets its date and budget. A list only items name is added. The caller moves its items.
    static func withListDetails(_ config: Config, original: String, name: String, date: String, budget: String) -> Config {
        let clean = cleanName(name)
        guard !clean.isEmpty else { return config }
        var out = config.lists.contains(where: { same($0.name, original) }) ? config : withList(config, original)
        for index in out.lists.indices where same(out.lists[index].name, original) {
            out.lists[index].name = clean
            out.lists[index].date = cleanDate(date)
            out.lists[index].budget = cleanMoney(budget)
        }
        return out
    }

    static func withoutList(_ config: Config, _ name: String) -> Config {
        var out = config
        out.lists.removeAll { same($0.name, name) }
        return out
    }

    /// Adds the person, or sets the budget of one already there.
    static func withRecipient(_ config: Config, list: String, name: String, budget: String) -> Config {
        let person = cleanName(name)
        var out = withList(config, list)
        guard !person.isEmpty, let index = out.lists.firstIndex(where: { same($0.name, cleanName(list)) }) else { return out }
        if let found = out.lists[index].recipients.firstIndex(where: { same($0.name, person) }) {
            out.lists[index].recipients[found].budget = cleanMoney(budget)
        } else {
            out.lists[index].recipients.append(Recipient(name: person, budget: cleanMoney(budget)))
        }
        return out
    }

    static func withoutRecipient(_ config: Config, list: String, name: String) -> Config {
        var out = config
        for index in out.lists.indices where same(out.lists[index].name, list) {
            out.lists[index].recipients.removeAll { same($0.name, name) }
        }
        return out
    }

    /// The config's lists in order, then any only items name, A to Z. With none at all, "My wish list".
    static func listNames(_ config: Config, gifts: [Fields]) -> [String] {
        var names = config.lists.map(\.name)
        let extra = gifts.map(\.occasion).filter { !$0.isEmpty }.sorted { $0.localizedCompare($1) == .orderedAscending }
        for name in extra where !names.contains(where: { same($0, name) }) { names.append(name) }
        return names.isEmpty ? [defaultListName] : names
    }

    /// The list's people in order, then anyone only its items name. Someone only items name has no budget.
    static func recipients(_ config: Config, list: String, gifts: [Fields]) -> [Recipient] {
        var out = config.lists.first(where: { same($0.name, list) })?.recipients ?? []
        for gift in gifts where same(gift.occasion, list) && !gift.recipient.isEmpty && !out.contains(where: { same($0.name, gift.recipient) }) {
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

    /// Price times quantity, in cents.
    static func lineTotal(_ gift: Fields) -> Int {
        cents(gift.price) * cleanQuantity(gift.quantity)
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

    /// Spent (purchased or received) and planned (wanted) per person and for the list, with tax. Only items in the board's
    /// currency add in. The list's budget is its own, or else the sum of its people's budgets.
    static func totals(_ config: Config, list: String, gifts: [Fields]) -> Totals {
        let people = recipients(config, list: list, gifts: gifts)
        let onList = gifts.filter { same($0.occasion, list) }
        func spends(_ gift: Fields) -> Bool { gift.status.state != .wanted }
        var otherCurrency = 0
        let rows = people.map { person -> RecipientTotal in
            var spent = 0
            var planned = 0
            var count = 0
            for gift in onList where same(gift.recipient, person.name) {
                count += 1
                if gift.currency != config.currency {
                    if !gift.price.isEmpty { otherCurrency += 1 }
                    continue
                }
                if spends(gift) { spent += lineTotal(gift) } else { planned += lineTotal(gift) }
            }
            return RecipientTotal(
                name: person.name, budget: person.budget.isEmpty ? nil : cents(person.budget),
                spent: withTax(spent, tax: config.tax), planned: withTax(planned, tax: config.tax), gifts: count
            )
        }
        otherCurrency += onList.filter { $0.recipient.isEmpty && $0.currency != config.currency && !$0.price.isEmpty }.count
        let unassigned = onList.filter { $0.recipient.isEmpty && $0.currency == config.currency }
        let looseSpent = withTax(unassigned.filter(spends).reduce(0) { $0 + lineTotal($1) }, tax: config.tax)
        let loosePlanned = withTax(unassigned.filter { !spends($0) }.reduce(0) { $0 + lineTotal($1) }, tax: config.tax)
        let own = cents(config.lists.first(where: { same($0.name, list) })?.budget ?? "")
        return Totals(
            recipients: rows,
            budget: own > 0 ? own : rows.reduce(0) { $0 + ($1.budget ?? 0) },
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

    // MARK: Sorting and filtering

    enum Sort: String, CaseIterable, Identifiable {
        case added
        case priority
        case priceLow = "price_low"
        case priceHigh = "price_high"
        case status

        var id: String { rawValue }

        var label: String {
            switch self {
            case .added: "Date added"
            case .priority: "Priority"
            case .priceLow: "Price: low to high"
            case .priceHigh: "Price: high to low"
            case .status: "Status"
            }
        }
    }

    /// Seconds since 1970 an item was added, or `fallback` (when its note last changed) for items from before `added`.
    static func addedTime(_ gift: Fields, fallback: Int) -> Int {
        guard !gift.added.isEmpty, let date = ISO8601DateFormatter().date(from: gift.added) else { return fallback }
        return Int(date.timeIntervalSince1970.rounded(.down))
    }

    /// Sorts a copy. Ties go to the newest, then by title. Items without a price sort after priced ones either way.
    /// `since` is each item's `addedTime`.
    static func sorted<T>(_ items: [T], by sort: Sort, fields: (T) -> Fields, since: (T) -> Int) -> [T] {
        func priced(_ a: Fields, _ b: Fields, ascending: Bool) -> Int {
            let pa = a.price.isEmpty ? nil : cents(a.price)
            let pb = b.price.isEmpty ? nil : cents(b.price)
            guard let pa, let pb else { return pa == nil && pb == nil ? 0 : pa == nil ? 1 : -1 }
            return ascending ? pa - pb : pb - pa
        }
        func compare(_ a: Fields, _ b: Fields) -> Int {
            switch sort {
            case .added: 0
            case .priority: (a.priority == .must ? 0 : 1) - (b.priority == .must ? 0 : 1)
            case .priceLow: priced(a, b, ascending: true)
            case .priceHigh: priced(a, b, ascending: false)
            case .status: a.status.state.rank - b.status.state.rank
            }
        }
        return items.enumerated().sorted { left, right in
            let (a, b) = (fields(left.element), fields(right.element))
            let order = compare(a, b)
            if order != 0 { return order < 0 }
            let (sa, sb) = (since(left.element), since(right.element))
            if sa != sb { return sa > sb }
            let (ta, tb) = (a.title.lowercased(), b.title.lowercased())
            if ta != tb { return ta < tb }
            return left.offset < right.offset
        }.map(\.element)
    }

    /// One state, or everything (nil); with everything, "Show purchased" off hides purchased and received items.
    static func matches(_ gift: Fields, state: State?, showPurchased: Bool, person: String?) -> Bool {
        let current = gift.status.state
        if let state { if current != state { return false } } else if !showPurchased && current != .wanted { return false }
        return person.map { same(gift.recipient, $0) } ?? true
    }

    static func counts(_ gifts: [Fields]) -> [State: Int] {
        var out: [State: Int] = [.wanted: 0, .purchased: 0, .received: 0]
        for gift in gifts { out[gift.status.state, default: 0] += 1 }
        return out
    }

    // MARK: Paste to add

    /// The first http or https address in pasted text, or "".
    static func linkFromPaste(_ text: String) -> String {
        for token in text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: .whitespacesAndNewlines) where !token.isEmpty {
            let bare = token.replacingOccurrences(of: #"^[<("']+|[>)"',.]+$"#, with: "", options: .regularExpression)
            let url = cleanURL(bare)
            if !url.isEmpty { return url }
        }
        return ""
    }

    private static let pathNoise: Set<String> = ["dp", "gp", "product", "products", "p", "ip", "item", "items", "itm", "shop", "buy", "listing", "site", "en", "us", "www", "collections", "catalog"]

    /// A readable name from a product address, for stores that don't share details: the longest path part made of words,
    /// like `Sony-WH-1000XM5-Headphones` in an Amazon link. "" when the address has none.
    static func titleFromURL(_ url: String) -> String {
        guard let m = full(#"^https?://[^/?#]+([^?#]*)"#, cleanURL(url), options: .caseInsensitive) else { return "" }
        var best = ""
        for raw in m[1].components(separatedBy: "/") {
            var part = raw.removingPercentEncoding ?? raw
            part = part.replacingOccurrences(of: #"\.(html?|aspx?|php)$"#, with: "", options: [.regularExpression, .caseInsensitive])
            let words = part.components(separatedBy: CharacterSet(charactersIn: "-_+ \t\n")).filter { !$0.isEmpty }
            guard words.count >= 2, !pathNoise.contains(part.lowercased()) else { continue }
            guard words.filter({ $0.range(of: "[A-Za-z]{2,}", options: .regularExpression) != nil }).count >= 2 else { continue }
            let name = words.joined(separator: " ")
            if name.unicodeScalars.count > best.unicodeScalars.count { best = name }
        }
        return cleanLine(best, max: Limit.title)
    }

    /// The item a pasted link adds: filled in from the product page when the store shares it, otherwise named from the address.
    static func pastedItem(url: String, list: String, currency: String, result: ProductUnfurl.Result, now: Date) -> Fields {
        var start = empty(list: list)
        start.url = ProductUnfurl.stripTracking(cleanURL(url))
        start.currency = cleanCurrency(currency)
        start.added = ProductUnfurl.checkedStamp(now)
        var filled = ProductUnfurl.apply(result, to: start, now: now)
        if filled.store.isEmpty { filled.store = ProductUnfurl.store(for: filled.url) }
        if filled.title.isEmpty {
            let named = titleFromURL(filled.url)
            filled.title = !named.isEmpty ? named : filled.store.isEmpty ? "New item" : "Item from \(filled.store)"
        }
        return filled
    }
}
