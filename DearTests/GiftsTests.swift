import XCTest

final class GiftsTests: XCTestCase {
    /// An item as the fixtures write it. Keys a fixture leaves out take the same defaults as a new item.
    private struct GiftJSON: Decodable {
        var fields: Gifts.Fields

        private enum Keys: String, CodingKey {
            case title, recipient, occasion, status, store, url, price, currency, hiddenWhere, notes, availability, checkedAt, image, priority, quantity, added
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            func text(_ key: Keys) throws -> String? { try c.decodeIfPresent(String.self, forKey: key) }
            var out = Gifts.Fields()
            out.title = try text(.title) ?? ""
            out.recipient = try text(.recipient) ?? ""
            out.occasion = try text(.occasion) ?? ""
            out.status = Gifts.cleanStatus(try text(.status) ?? "idea")
            out.store = try text(.store) ?? ""
            out.url = try text(.url) ?? ""
            out.price = try text(.price) ?? ""
            out.currency = try text(.currency) ?? Gifts.defaultCurrency
            out.hiddenWhere = try text(.hiddenWhere) ?? ""
            out.notes = try text(.notes) ?? ""
            out.availability = try text(.availability) ?? ""
            out.checkedAt = try text(.checkedAt) ?? ""
            out.image = try text(.image) ?? ""
            out.priority = Gifts.cleanPriority(try text(.priority) ?? "nice")
            out.quantity = try c.decodeIfPresent(Int.self, forKey: .quantity) ?? 1
            out.added = try text(.added) ?? ""
            fields = out
        }
    }

    private struct RecipientJSON: Decodable { var name: String }
    private struct ListJSON: Decodable {
        var name: String
        var date: String
        var recipients: [RecipientJSON]
        var amazon: String?
        var list: Gifts.GiftList {
            Gifts.GiftList(name: name, date: date, recipients: recipients.map { Gifts.Recipient(name: $0.name) }, amazon: amazon ?? "")
        }
    }
    private struct ConfigJSON: Decodable {
        var currency: String
        var lists: [ListJSON]
        var config: Gifts.Config { Gifts.Config(currency: currency, lists: lists.map(\.list)) }
    }

    private enum Cell: Decodable {
        case text(String)
        case number(Int)
        case flag(Bool)

        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let n = try? c.decode(Int.self) { self = .number(n) } else if let b = try? c.decode(Bool.self) { self = .flag(b) } else { self = .text(try c.decode(String.self)) }
        }

        var text: String { if case .text(let s) = self { return s }; return "" }
        var number: Int { if case .number(let n) = self { return n }; return 0 }
        var flag: Bool { if case .flag(let b) = self { return b }; return false }
    }

    private struct Fixtures: Decodable {
        struct Clean: Decodable {
            var money, currency, status, name, line, url, notes, priority, date: [[String]]
            var quantity: [[Cell]]
        }
        struct States: Decodable {
            var of: [[String]]
            var status_for: [[String]]
            var wrapped: [[Cell]]
            var labels: [[String]]
        }
        struct Body: Decodable { var name: String; var fields: GiftJSON; var body: String; var read: GiftJSON; var title: String }
        struct Wish: Decodable { var name: String; var fields: GiftJSON; var body: String; var keys: [String]; var hostile: String }
        struct Hostile: Decodable { var name: String; var body: String; var read: GiftJSON }
        struct Config: Decodable { var name: String; var body: String; var read: ConfigJSON; var written: String; var title: String }
        struct ListsConfig: Decodable { var body: String; var read: ConfigJSON; var written: String; var fresh: String }
        struct Amazon: Decodable {
            struct Hostile: Decodable { var url: String; var written: String }
            var urls: [[String]]
            var body: String
            var read: ConfigJSON
            var written: String
            var older: String
            var hostile: Hostile
        }
        struct Migration: Decodable { var name: String; var lists: [ListJSON]; var gifts: [GiftJSON]; var expected: [String] }
        struct Duplicate: Decodable { var name: String; var from: String; var to: String; var lists: [ListJSON] }
        struct People: Decodable {
            var name: String
            var body: String
            var list: String
            var gifts: [GiftJSON]
            var recipients: [String]
            var lists: [String]
        }
        struct Sorting: Decodable {
            struct Item: Decodable { var fields: GiftJSON; var modified: Int }
            struct Filter: Decodable { var state: String; var showPurchased: Bool; var person: String?; var titles: [String] }
            struct Order: Decodable {
                var sort: String
                var titles: [String]
                init(from decoder: Decoder) throws {
                    var c = try decoder.unkeyedContainer()
                    sort = try c.decode(String.self)
                    titles = try c.decode([String].self)
                }
            }
            var items: [Item]
            var orders: [Order]
            var filters: [Filter]
            var counts: [String: Int]
        }
        struct Paste: Decodable {
            struct Product: Decodable { var title, image, price, currency, availability, store: String }
            struct Result: Decodable { var state: String; var url: String; var store: String?; var product: Product? }
            struct Added: Decodable { var name, url, list, currency, now: String; var result: Result; var fields: GiftJSON }
            var links: [[String]]
            var titles: [[String]]
            var added: [Added]
        }
        var clean: Clean
        var states: States
        var bodies: [Body]
        var wish: Wish
        var hostile: [Hostile]
        var config: Config
        var lists_config: ListsConfig
        var amazon: Amazon
        var migrations: [Migration]
        var duplicates: [Duplicate]
        var next_list: [[String]]
        var people: People
        var display_names: [[String]]
        var sorting: Sorting
        var paste: Paste
    }

    private func fixtures() throws -> Fixtures {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "gifts-fixtures", withExtension: "json"))
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }

    func testEveryFieldGoesThroughTheSameCleanerAsTheWeb() throws {
        let clean = try fixtures().clean
        for pair in clean.money { XCTAssertEqual(Gifts.cleanMoney(pair[0]), pair[1], "money \(pair[0])") }
        for pair in clean.currency { XCTAssertEqual(Gifts.cleanCurrency(pair[0]), pair[1], "currency \(pair[0])") }
        for pair in clean.status { XCTAssertEqual(Gifts.cleanStatus(pair[0]).rawValue, pair[1], "status \(pair[0])") }
        for pair in clean.name { XCTAssertEqual(Gifts.cleanName(pair[0]), pair[1], "name \(pair[0])") }
        for pair in clean.line { XCTAssertEqual(Gifts.cleanLine(pair[0], max: Gifts.Limit.title), pair[1], "line \(pair[0])") }
        for pair in clean.url { XCTAssertEqual(Gifts.cleanURL(pair[0]), pair[1], "url \(pair[0])") }
        for pair in clean.notes { XCTAssertEqual(Gifts.cleanNotes(pair[0]), pair[1], "notes \(pair[0])") }
        for pair in clean.priority { XCTAssertEqual(Gifts.cleanPriority(pair[0]).rawValue, pair[1], "priority \(pair[0])") }
        for pair in clean.date { XCTAssertEqual(Gifts.cleanDate(pair[0]), pair[1], "date \(pair[0])") }
        for row in clean.quantity { XCTAssertEqual(Gifts.cleanQuantity(row[0].text), row[1].number, "quantity \(row[0].text)") }
        XCTAssertEqual(Gifts.cleanLine(String(repeating: "a", count: 250), max: Gifts.Limit.title).count, 200)
        XCTAssertEqual(Gifts.cleanLine(String(repeating: "b", count: 150), max: Gifts.Limit.store).count, 100)
    }

    /// The six stored statuses show as three states, and a change keeps a value older clients still read.
    func testStatusesMapToWantedPurchasedAndReceived() throws {
        let states = try fixtures().states
        for pair in states.of { XCTAssertEqual(Gifts.cleanStatus(pair[0]).state.rawValue, pair[1], "state of \(pair[0])") }
        for row in states.status_for {
            let state = try XCTUnwrap(Gifts.State(rawValue: row[1]))
            XCTAssertEqual(Gifts.status(for: state, current: Gifts.cleanStatus(row[0])).rawValue, row[2], "\(row[0]) to \(row[1])")
        }
        for row in states.wrapped {
            XCTAssertEqual(Gifts.withWrapped(Gifts.cleanStatus(row[0].text), row[1].flag).rawValue, row[2].text, "\(row[0].text) wrapped \(row[1].flag)")
        }
        for pair in states.labels { XCTAssertEqual(Gifts.State(rawValue: pair[0])?.label, pair[1]) }
    }

    func testInjectedLineBreaksAndFencesNeverAddAKey() throws {
        let all = try fixtures()
        for fixture in all.bodies {
            let body = Gifts.body(fixture.fields.fields)
            XCTAssertEqual(body, fixture.body, fixture.name)
            XCTAssertEqual(Gifts.read(body), fixture.read.fields, fixture.name)
            XCTAssertEqual(FrontMatter.noteTitle(body), fixture.title, fixture.name)
            let split = FrontMatter.split(body)
            XCTAssertEqual(FrontMatter.properties(split.head).map(\.key),
                           ["title", "recipient", "occasion", "status", "store", "url", "price", "currency", "hidden_where", "notes"], fixture.name)
            XCTAssertEqual(split.rest, "", fixture.name)
        }
        for fixture in all.hostile { XCTAssertEqual(Gifts.read(fixture.body), fixture.read.fields, fixture.name) }
    }

    func testPriorityQuantityAndAddedAreWrittenOnlyOnceSet() throws {
        let wish = try fixtures().wish
        let body = Gifts.body(wish.fields.fields)
        XCTAssertEqual(body, wish.body, wish.name)
        XCTAssertEqual(Gifts.read(body), wish.fields.fields)
        XCTAssertEqual(FrontMatter.properties(FrontMatter.split(body).head).map(\.key), wish.keys)
        let hostile = Gifts.read(wish.hostile)
        XCTAssertEqual(hostile.priority, .nice)
        XCTAssertEqual(hostile.quantity, 1)
        XCTAssertEqual(hostile.added, "")
    }

    private struct ProductFixtures: Decodable {
        struct Product: Decodable {
            var availability, checked_at, image: [[String]]
            var fields: GiftJSON
            var body: String
            var keys: [String]
            var hostile: String
        }
        var product: Product
    }

    func testProductDetailsRoundTripAndHostileValuesAreDropped() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "gifts-fixtures", withExtension: "json"))
        let product = try JSONDecoder().decode(ProductFixtures.self, from: Data(contentsOf: url)).product
        for pair in product.availability { XCTAssertEqual(Gifts.cleanAvailability(pair[0]), pair[1], "availability \(pair[0])") }
        for pair in product.checked_at { XCTAssertEqual(Gifts.cleanCheckedAt(pair[0]), pair[1], "checked_at \(pair[0])") }
        for pair in product.image { XCTAssertEqual(Gifts.cleanImage(pair[0]), pair[1], "image \(pair[0])") }
        XCTAssertEqual(Gifts.cleanImage("data:image/jpeg;base64," + String(repeating: "A", count: Gifts.Limit.image)), "")

        let fields = product.fields.fields
        let body = Gifts.body(fields)
        XCTAssertEqual(body, product.body)
        XCTAssertEqual(Gifts.read(body), fields)
        XCTAssertEqual(FrontMatter.properties(FrontMatter.split(body).head).map(\.key), product.keys)

        let hostile = Gifts.read(product.hostile)
        XCTAssertEqual([hostile.title, hostile.availability, hostile.checkedAt, hostile.image], ["Kite", "", "", ""])
    }

    func testConfigRoundTrips() throws {
        let all = try fixtures()
        let config = all.config
        let read = Gifts.readConfig(config.body)
        XCTAssertEqual(read, config.read.config, config.name)
        XCTAssertEqual(Gifts.configBody(read), config.written, config.name)
        XCTAssertFalse(config.written.contains("tax"))
        XCTAssertEqual(Gifts.readConfig(config.written), config.read.config)
        XCTAssertEqual(FrontMatter.noteTitle(config.written), config.title)
        XCTAssertTrue(Gifts.isConfig(path: "Gifts/_gifts.md", body: ""))
        XCTAssertTrue(Gifts.isConfig(path: "Gifts/Other.md", body: config.written))
        XCTAssertFalse(Gifts.isConfig(path: "Gifts/Scarf.md", body: Gifts.body(Gifts.Fields(title: "Scarf"))))

        let lists = all.lists_config
        XCTAssertEqual(Gifts.readConfig(lists.body), lists.read.config)
        XCTAssertEqual(Gifts.configBody(Gifts.readConfig(lists.body)), lists.written)
        XCTAssertFalse(lists.written.contains("budget"))
        XCTAssertEqual(Gifts.configBody(Gifts.freshConfig()), lists.fresh)
    }

    /// A list keeps one Amazon list link, https on an Amazon site only, on a single line older clients skip.
    func testAListKeepsOneAmazonListLink() throws {
        let all = try fixtures()
        let amazon = all.amazon
        for pair in amazon.urls { XCTAssertEqual(Gifts.cleanAmazonListURL(pair[0]), pair[1], "amazon \(pair[0])") }
        let read = Gifts.readConfig(amazon.body)
        XCTAssertEqual(read, amazon.read.config)
        XCTAssertEqual(Gifts.configBody(read), amazon.written)
        XCTAssertEqual(Gifts.readConfig(amazon.written), amazon.read.config)
        XCTAssertEqual(amazon.written.replacingOccurrences(of: #"(?m)^amazon: .*\n"#, with: "", options: .regularExpression), amazon.older)
        var withoutLinks = amazon.read.config
        for index in withoutLinks.lists.indices { withoutLinks.lists[index].amazon = "" }
        XCTAssertEqual(Gifts.readConfig(amazon.older), withoutLinks)

        let fresh = Gifts.freshConfig()
        let linked = Gifts.withAmazonList(fresh, list: "my wish list", url: amazon.urls[0][0])
        XCTAssertEqual(linked.lists.first?.amazon, amazon.urls[0][1])
        let edited = Gifts.withAmazonList(linked, list: "My wish list", url: "https://a.co/d/abc123")
        XCTAssertEqual(edited.lists.first?.amazon, "https://a.co/d/abc123")
        XCTAssertEqual(Gifts.withAmazonList(edited, list: "My wish list", url: ""), fresh)
        XCTAssertEqual(Gifts.withAmazonList(edited, list: "My wish list", url: "http://www.amazon.com/x"), fresh)
        XCTAssertEqual(Gifts.withAmazonList(fresh, list: "Later", url: "https://a.co/d/x").lists.last?.amazon, "https://a.co/d/x")
        XCTAssertEqual(Gifts.configBody(fresh), all.lists_config.fresh)

        let hostile = Gifts.configBody(Gifts.withAmazonList(fresh, list: "My wish list", url: amazon.hostile.url))
        XCTAssertEqual(hostile, amazon.hostile.written)
        XCTAssertEqual(Gifts.readConfig(hostile).lists.map(\.name), ["My wish list"])
        XCTAssertEqual(Gifts.readConfig(hostile).lists.first?.recipients, [])
        let renamed = Gifts.withListDetails(edited, original: "My wish list", name: "Birthday", date: "")
        XCTAssertEqual(renamed.lists.first?.amazon, "https://a.co/d/abc123")
        XCTAssertEqual(Gifts.duplicateList(edited, from: "My wish list", to: "Copy").lists.last?.amazon, "")
    }

    /// An older file with tax and budgets still gives every list, person, and item.
    func testBudgetsFromAnOlderVersionStillReadEveryListAndPerson() throws {
        let people = try fixtures().people
        let config = Gifts.readConfig(people.body)
        let gifts = people.gifts.map(\.fields)
        XCTAssertEqual(Gifts.recipients(config, list: people.list, gifts: gifts).map(\.name), people.recipients, people.name)
        XCTAssertEqual(Gifts.listNames(config, gifts: gifts), people.lists, people.name)
        XCTAssertEqual(gifts.map { Gifts.read(Gifts.body($0)) }, gifts.map { Gifts.clean($0) }, people.name)
        let rewritten = Gifts.configBody(config)
        XCTAssertFalse(rewritten.contains("budget") || rewritten.contains("tax") || rewritten.contains("100.00"))
        XCTAssertEqual(Gifts.readConfig(rewritten), config)
    }

    /// The stored folder stays Gifts so older clients find it; people see Wish List.
    func testGiftsFoldersShowAsWishList() throws {
        for pair in try fixtures().display_names { XCTAssertEqual(Gifts.displayName(pair[0]), pair[1], pair[0]) }
        XCTAssertEqual(Gifts.displayPath("Gifts/2026"), "Wish List/2026")
        XCTAssertEqual(Gifts.displayPath("Gifts 2"), "Wish List 2")
        XCTAssertEqual(Gifts.displayPath("Notes/Gifts"), "Notes/Gifts")
        XCTAssertEqual(Gifts.wishListName, "Wish List")
    }

    /// A new board starts with My wish list; a Holiday list from an earlier version keeps every item, price, and status.
    func testHolidayListsMigrateWithoutLosingData() throws {
        for migration in try fixtures().migrations {
            let config = Gifts.Config(currency: "USD", lists: migration.lists.map(\.list))
            let gifts = migration.gifts.map(\.fields)
            let migrated = Gifts.migrateConfig(config, gifts: gifts)
            XCTAssertEqual(Gifts.listNames(migrated, gifts: gifts), migration.expected, migration.name)
            if !gifts.isEmpty {
                let reread = gifts.map { Gifts.read(Gifts.body($0)) }
                XCTAssertEqual(reread.map(\.occasion), gifts.map(\.occasion), migration.name)
                XCTAssertEqual(reread.map(\.price), gifts.map(\.price), migration.name)
                XCTAssertEqual(reread.map(\.status), gifts.map(\.status), migration.name)
            }
        }
        XCTAssertFalse(Gifts.configBody(Gifts.freshConfig()).localizedCaseInsensitiveContains("holiday"))
    }

    func testDuplicatingAListCopiesPeopleButNeverItems() throws {
        let all = try fixtures()
        let base = Gifts.readConfig(all.config.body)
        for copy in all.duplicates {
            XCTAssertEqual(Gifts.duplicateList(base, from: copy.from, to: copy.to).lists, copy.lists.map(\.list), copy.name)
        }
        for row in all.next_list { XCTAssertEqual(Gifts.nextListName(row[0]), row[1], row[0]) }

        let renamed = Gifts.withListDetails(base, original: "Holiday 2025", name: "Mom", date: "2027-05-09")
        XCTAssertEqual(renamed.lists.first?.name, "Mom")
        XCTAssertEqual(renamed.lists.first?.date, "2027-05-09")
        XCTAssertEqual(renamed.lists.first?.recipients, base.lists.first?.recipients)
        XCTAssertFalse(Gifts.withoutList(base, "holiday 2025").lists.contains { $0.name == "Holiday 2025" })
        let added = Gifts.withRecipient(base, list: "Birthday", name: "Kim")
        XCTAssertEqual(added.lists.last?.recipients.map(\.name), ["Dad", "Kim"])
        XCTAssertEqual(Gifts.withRecipient(added, list: "Birthday", name: "kim"), added)
    }

    func testSortingAndFilteringMatchTheWeb() throws {
        let sorting = try fixtures().sorting
        let items = sorting.items.map { SortRow(fields: $0.fields.fields, since: Gifts.addedTime($0.fields.fields, fallback: $0.modified)) }
        for order in sorting.orders {
            let sort = try XCTUnwrap(Gifts.Sort(rawValue: order.sort))
            let sorted = Gifts.sorted(items, by: sort, fields: { $0.fields }, since: { $0.since }).map { $0.fields.title }
            XCTAssertEqual(sorted, order.titles, sort.rawValue)
        }
        for filter in sorting.filters {
            let state = filter.state == "all" ? nil : Gifts.State(rawValue: filter.state)
            let kept = items.filter { Gifts.matches($0.fields, state: state, showPurchased: filter.showPurchased, person: filter.person) }
            XCTAssertEqual(kept.map { $0.fields.title }, filter.titles, "\(filter.state) \(filter.showPurchased) \(filter.person ?? "")")
        }
        let counts = Gifts.counts(items.map { $0.fields })
        for (name, count) in sorting.counts {
            let state = try XCTUnwrap(Gifts.State(rawValue: name))
            XCTAssertEqual(counts[state], count, name)
        }
    }

    private struct SortRow {
        var fields: Gifts.Fields
        var since: Int
    }

    /// A pasted link adds a filled-in item, or one named from its address when the store doesn't share details.
    func testPasteToAddBuildsTheSameItemAsTheWeb() throws {
        let paste = try fixtures().paste
        for pair in paste.links { XCTAssertEqual(Gifts.linkFromPaste(pair[0]), pair[1], pair[0]) }
        for pair in paste.titles { XCTAssertEqual(Gifts.titleFromURL(pair[0]), pair[1], pair[0]) }
        let iso = ISO8601DateFormatter()
        for added in paste.added {
            let now = try XCTUnwrap(iso.date(from: added.now))
            let result: ProductUnfurl.Result
            if added.result.state == "ready", let product = added.result.product {
                result = .ready(url: added.result.url, product: ProductUnfurl.Product(
                    title: product.title, image: product.image, price: product.price, currency: product.currency,
                    availability: product.availability, store: product.store))
            } else {
                result = .manual(url: added.result.url, store: added.result.store ?? "")
            }
            let item = Gifts.pastedItem(url: added.url, list: added.list, currency: added.currency, result: result, now: now)
            XCTAssertEqual(item, added.fields.fields, added.name)
            XCTAssertEqual(Gifts.read(Gifts.body(item)), Gifts.clean(item), added.name)
        }
    }

    func testFoldersAndConfigID() {
        XCTAssertTrue(Gifts.isRoot("Gifts"))
        XCTAssertTrue(Gifts.isRoot("Gifts 2"))
        XCTAssertFalse(Gifts.isRoot("Gift ideas"))
        XCTAssertTrue(Gifts.isTree("Gifts/Archive"))
        XCTAssertFalse(Gifts.isTree("Notes/Gifts"))
        XCTAssertEqual(Gifts.configID(folder: "Gifts/Archive"), Kanban.noteID(kind: "gifts", folder: "Gifts"))
    }

    /// H2: a gift note never reaches Spotlight, Siri, or Shortcuts.
    func testGiftNotesAreNeverIndexedOrSuggested() {
        let now = Date(timeIntervalSince1970: 1_766_000_000)
        let gift = Note(path: "Gifts/Lego.md", body: Gifts.body(Gifts.Fields(title: "Lego for Sam", recipient: "Sam")), modified: now)
        let config = Note(path: "Gifts/_gifts.md", body: Gifts.configBody(Gifts.freshConfig()), modified: now)
        let nested = Note(path: "Gifts 2/Archive/Scarf.md", body: Gifts.body(Gifts.Fields(title: "Scarf")), modified: now)
        let plain = Note(path: "Inbox/Groceries.md", body: "# Groceries\n", modified: now)
        let lookalike = Note(path: "Notes/Gifts/Ideas.md", body: "# Ideas\n", modified: now)
        let trashed = Note(path: "_Trash/Old.md", body: "# Old\n", modified: now)
        let entries = SearchExposure.spotlightEntries([gift, config, nested, plain, lookalike, trashed])
        XCTAssertEqual(Set(entries.keys), [plain.id, lookalike.id])
        XCTAssertEqual(entries[plain.id], SearchExposure.Entry(title: "Groceries", folder: "Inbox"))
        XCTAssertFalse(SearchExposure.isExposed(gift))
        XCTAssertTrue(SearchExposure.isHidden(folder: "Gifts"))
        XCTAssertFalse(SearchExposure.isHidden(folder: "Notes/Gifts"))
    }

    private struct CSVFixtures: Decodable {
        struct ExportCase: Decodable {
            let name: String
            let gifts: [GiftJSON]
            let list_filter: String
            let filtered_csv: String
            let all_csv: String
        }
        struct MappingCase: Decodable {
            let name: String
            let headers: [String]
            let expected: [String: Int]
        }
        struct ImportCase: Decodable {
            let name: String
            let csv: String
            let target_list: String
            let default_currency: String
            let ready: [GiftJSON]
            let skipped_lines: [Int]
        }
        let columns: [String]
        let formula_escape: [[String]]
        let export_cases: [ExportCase]
        let mapping_cases: [MappingCase]
        let import_cases: [ImportCase]
    }

    private func loadCSVFixtures() throws -> CSVFixtures {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "gifts-csv-fixtures", withExtension: "json"))
        return try JSONDecoder().decode(CSVFixtures.self, from: Data(contentsOf: url))
    }

    func testCSVExportFormulaEscapingAndRoundTrip() throws {
        let f = try loadCSVFixtures()
        XCTAssertEqual(GiftsCSV.Column.allCases.map(\.rawValue), f.columns)
        for pair in f.formula_escape {
            XCTAssertEqual(GiftsCSV.escapeFormula(pair[0]), pair[1])
        }
        for item in f.export_cases {
            let gifts = item.gifts.map(\.fields)
            XCTAssertEqual(GiftsCSV.export(gifts, list: item.list_filter), item.filtered_csv, item.name)
            XCTAssertEqual(GiftsCSV.export(gifts), item.all_csv, item.name)

            let parsed = GiftsCSV.parse(item.all_csv)
            XCTAssertNil(parsed.fileError)
            let mapping = GiftsCSV.suggestMapping(headers: parsed.headers)
            let plan = GiftsCSV.planImport(parsed: parsed, mapping: mapping, targetList: "Fallback", defaultCurrency: "USD")
            XCTAssertNil(plan.fileError)
            XCTAssertTrue(plan.skipped.isEmpty)
            XCTAssertEqual(plan.ready.count, gifts.count)
            for (imported, original) in zip(plan.ready, gifts) {
                let roundTripped = Gifts.read(Gifts.body(imported))
                XCTAssertEqual(roundTripped, Gifts.clean(original))
            }
        }
    }

    /// A `list` column and an older export's `occasion` column both land items on that list.
    func testCSVMappingAndImportWithMalformedRows() throws {
        let f = try loadCSVFixtures()
        for item in f.mapping_cases {
            let mapped = GiftsCSV.suggestMapping(headers: item.headers)
            let actual = Dictionary(uniqueKeysWithValues: mapped.map { ($0.key.rawValue, $0.value) })
            XCTAssertEqual(actual, item.expected, item.name)
        }
        for item in f.import_cases {
            let parsed = GiftsCSV.parse(item.csv)
            let mapping = GiftsCSV.suggestMapping(headers: parsed.headers)
            let plan = GiftsCSV.planImport(parsed: parsed, mapping: mapping, targetList: item.target_list, defaultCurrency: item.default_currency)
            XCTAssertEqual(plan.ready, item.ready.map(\.fields), item.name)
            XCTAssertEqual(plan.skipped.map(\.line), item.skipped_lines, item.name)
        }

        let older = GiftsCSV.parse("recipient,occasion,title,status,price\nSam,Holiday 2025,Yo-yo,to_buy,5\n")
        let olderPlan = GiftsCSV.planImport(parsed: older, mapping: GiftsCSV.suggestMapping(headers: older.headers), targetList: "My wish list", defaultCurrency: "USD")
        XCTAssertEqual(olderPlan.ready.map(\.occasion), ["Holiday 2025"])
        XCTAssertEqual(olderPlan.ready.map(\.status), [.toBuy])

        let unclosed = GiftsCSV.parse("recipient,title\nMom,\"Unclosed quote\nline 2")
        let plan = GiftsCSV.planImport(parsed: unclosed, mapping: GiftsCSV.suggestMapping(headers: unclosed.headers), targetList: "My wish list", defaultCurrency: "USD")
        XCTAssertTrue(plan.ready.isEmpty)
        XCTAssertEqual(plan.skipped.count, 1)
    }
}
