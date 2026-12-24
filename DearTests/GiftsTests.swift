import XCTest

final class GiftsTests: XCTestCase {
    private struct GiftJSON: Decodable {
        var title, recipient, occasion, status, store, url, price, currency, hiddenWhere, notes: String

        var fields: Gifts.Fields {
            Gifts.Fields(title: title, recipient: recipient, occasion: occasion, status: Gifts.cleanStatus(status), store: store, url: url,
                         price: price, currency: currency, hiddenWhere: hiddenWhere, notes: notes)
        }
    }

    private struct RecipientJSON: Decodable { var name: String; var budget: String }
    private struct OccasionJSON: Decodable {
        var name: String
        var recipients: [RecipientJSON]
        var occasion: Gifts.Occasion { Gifts.Occasion(name: name, recipients: recipients.map { Gifts.Recipient(name: $0.name, budget: $0.budget) }) }
    }
    private struct ConfigJSON: Decodable {
        var currency: String
        var tax: String
        var occasions: [OccasionJSON]
        var config: Gifts.Config { Gifts.Config(currency: currency, tax: tax, occasions: occasions.map(\.occasion)) }
    }

    private enum Cell: Decodable {
        case text(String)
        case number(Int)

        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let n = try? c.decode(Int.self) { self = .number(n) } else { self = .text(try c.decode(String.self)) }
        }

        var text: String { if case .text(let s) = self { return s }; return "" }
        var number: Int { if case .number(let n) = self { return n }; return 0 }
    }

    private struct Fixtures: Decodable {
        struct Clean: Decodable {
            var money, tax, currency, status, name, line, url, notes: [[String]]
            var tax_math: [[Cell]]
        }
        struct Body: Decodable { var name: String; var fields: GiftJSON; var body: String; var read: GiftJSON; var title: String }
        struct Hostile: Decodable { var name: String; var body: String; var read: GiftJSON }
        struct Config: Decodable { var body: String; var read: ConfigJSON; var written: String; var title: String }
        struct Copy: Decodable { var name: String; var from: String; var to: String; var occasions: [OccasionJSON] }
        struct Row: Decodable { var name: String; var budget: Int?; var spent: Int; var planned: Int; var gifts: Int }
        struct Totals: Decodable {
            var config: ConfigJSON
            var occasion: String
            var gifts: [GiftJSON]
            var recipients: [Row]
            var budget: Int
            var spent: Int
            var planned: Int
            var otherCurrency: Int
            var occasions: [String]
        }
        var clean: Clean
        var bodies: [Body]
        var hostile: [Hostile]
        var config: Config
        var copies: [Copy]
        var next_occasion: [[Cell]]
        var totals: Totals
    }

    private func fixtures() throws -> Fixtures {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "gifts-fixtures", withExtension: "json"))
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }

    func testEveryFieldGoesThroughTheSameCleanerAsTheWeb() throws {
        let clean = try fixtures().clean
        for pair in clean.money { XCTAssertEqual(Gifts.cleanMoney(pair[0]), pair[1], "money \(pair[0])") }
        for pair in clean.tax { XCTAssertEqual(Gifts.cleanTax(pair[0]), pair[1], "tax \(pair[0])") }
        for pair in clean.currency { XCTAssertEqual(Gifts.cleanCurrency(pair[0]), pair[1], "currency \(pair[0])") }
        for pair in clean.status { XCTAssertEqual(Gifts.cleanStatus(pair[0]).rawValue, pair[1], "status \(pair[0])") }
        for pair in clean.name { XCTAssertEqual(Gifts.cleanName(pair[0]), pair[1], "name \(pair[0])") }
        for pair in clean.line { XCTAssertEqual(Gifts.cleanLine(pair[0], max: Gifts.Limit.title), pair[1], "line \(pair[0])") }
        for pair in clean.url { XCTAssertEqual(Gifts.cleanURL(pair[0]), pair[1], "url \(pair[0])") }
        for pair in clean.notes { XCTAssertEqual(Gifts.cleanNotes(pair[0]), pair[1], "notes \(pair[0])") }
        for row in clean.tax_math { XCTAssertEqual(Gifts.withTax(row[0].number, tax: row[1].text), row[2].number, "tax \(row[0].number) at \(row[1].text)") }
        XCTAssertEqual(Gifts.cleanLine(String(repeating: "a", count: 250), max: Gifts.Limit.title).count, 200)
        XCTAssertEqual(Gifts.cleanLine(String(repeating: "b", count: 150), max: Gifts.Limit.store).count, 100)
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

    private struct ProductFixtures: Decodable {
        struct Product: Decodable {
            var availability, checked_at, image: [[String]]
            var fields: GiftJSON
            var availabilityValue: String
            var checkedAt: String
            var imageValue: String
            var body: String
            var keys: [String]
            var hostile: String

            private enum Keys: String, CodingKey { case availability, checked_at, image, fields, body, keys, hostile }
            private enum FieldKeys: String, CodingKey { case availability, checkedAt, image }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: Keys.self)
                availability = try c.decode([[String]].self, forKey: .availability)
                checked_at = try c.decode([[String]].self, forKey: .checked_at)
                image = try c.decode([[String]].self, forKey: .image)
                fields = try c.decode(GiftJSON.self, forKey: .fields)
                let extra = try c.nestedContainer(keyedBy: FieldKeys.self, forKey: .fields)
                availabilityValue = try extra.decode(String.self, forKey: .availability)
                checkedAt = try extra.decode(String.self, forKey: .checkedAt)
                imageValue = try extra.decode(String.self, forKey: .image)
                body = try c.decode(String.self, forKey: .body)
                keys = try c.decode([String].self, forKey: .keys)
                hostile = try c.decode(String.self, forKey: .hostile)
            }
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

        var fields = product.fields.fields
        fields.availability = product.availabilityValue
        fields.checkedAt = product.checkedAt
        fields.image = product.imageValue
        let body = Gifts.body(fields)
        XCTAssertEqual(body, product.body)
        XCTAssertEqual(Gifts.read(body), fields)
        XCTAssertEqual(FrontMatter.properties(FrontMatter.split(body).head).map(\.key), product.keys)

        let hostile = Gifts.read(product.hostile)
        XCTAssertEqual([hostile.title, hostile.availability, hostile.checkedAt, hostile.image], ["Kite", "", "", ""])
    }

    func testConfigRoundTrips() throws {
        let config = try fixtures().config
        let read = Gifts.readConfig(config.body)
        XCTAssertEqual(read, config.read.config)
        XCTAssertEqual(Gifts.configBody(read), config.written)
        XCTAssertEqual(Gifts.readConfig(config.written), config.read.config)
        XCTAssertEqual(FrontMatter.noteTitle(config.written), config.title)
        XCTAssertTrue(Gifts.isConfig(path: "Gifts/_gifts.md", body: ""))
        XCTAssertTrue(Gifts.isConfig(path: "Gifts/Other.md", body: config.written))
        XCTAssertFalse(Gifts.isConfig(path: "Gifts/Scarf.md", body: Gifts.body(Gifts.Fields(title: "Scarf"))))
    }

    func testCopyingAnOccasionCopiesRecipientsAndBudgetsButNeverGifts() throws {
        let all = try fixtures()
        let base = Gifts.readConfig(all.config.body)
        for copy in all.copies {
            XCTAssertEqual(Gifts.copyOccasion(base, from: copy.from, to: copy.to).occasions, copy.occasions.map(\.occasion), copy.name)
        }
        for row in all.next_occasion {
            XCTAssertEqual(Gifts.nextOccasionName(row[0].text, thisYear: row[1].number), row[2].text, row[0].text)
        }
        let gifts = all.totals.gifts.map { json -> Gifts.Fields in
            var gift = json.fields
            gift.occasion = "Holiday 2025"
            if gift.recipient == "Kim" { gift.recipient = "Mom" }
            return gift
        }
        let copied = Gifts.copyOccasion(base, from: "Holiday 2025", to: "Holiday 2026")
        let fresh = Gifts.totals(copied, occasion: "Holiday 2026", gifts: gifts)
        XCTAssertEqual(fresh.recipients.map(\.name), ["Mom", "Sam"])
        XCTAssertEqual(fresh.recipients.map(\.budget), [15000, nil])
        XCTAssertEqual(fresh.recipients.map(\.gifts), [0, 0])
        XCTAssertEqual(fresh.spent, 0)
    }

    func testBudgetAgainstSpentWithTax() throws {
        let totals = try fixtures().totals
        let gifts = totals.gifts.map(\.fields)
        let result = Gifts.totals(totals.config.config, occasion: totals.occasion, gifts: gifts)
        XCTAssertEqual(result.recipients.map(\.name), totals.recipients.map(\.name))
        XCTAssertEqual(result.recipients.map(\.budget), totals.recipients.map(\.budget))
        XCTAssertEqual(result.recipients.map(\.spent), totals.recipients.map(\.spent))
        XCTAssertEqual(result.recipients.map(\.planned), totals.recipients.map(\.planned))
        XCTAssertEqual(result.recipients.map(\.gifts), totals.recipients.map(\.gifts))
        XCTAssertEqual(result.budget, totals.budget)
        XCTAssertEqual(result.spent, totals.spent)
        XCTAssertEqual(result.planned, totals.planned)
        XCTAssertEqual(result.otherCurrency, totals.otherCurrency)
        XCTAssertEqual(Gifts.occasionNames(totals.config.config, gifts: gifts), totals.occasions)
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
        let config = Note(path: "Gifts/_gifts.md", body: Gifts.configBody(Gifts.freshConfig(year: 2026)), modified: now)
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
            let gifts: [FieldsJSON]
            let occasion_filter: String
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
            let target_occasion: String
            let default_currency: String
            let ready: [FieldsJSON]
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
            XCTAssertEqual(GiftsCSV.export(gifts, occasion: item.occasion_filter), item.filtered_csv, item.name)
            XCTAssertEqual(GiftsCSV.export(gifts), item.all_csv, item.name)

            let parsed = GiftsCSV.parse(item.all_csv)
            XCTAssertNil(parsed.fileError)
            let mapping = GiftsCSV.suggestMapping(headers: parsed.headers)
            let plan = GiftsCSV.planImport(parsed: parsed, mapping: mapping, targetOccasion: "Fallback", defaultCurrency: "USD")
            XCTAssertNil(plan.fileError)
            XCTAssertTrue(plan.skipped.isEmpty)
            XCTAssertEqual(plan.ready.count, gifts.count)
            for (imported, original) in zip(plan.ready, gifts) {
                let roundTripped = Gifts.read(Gifts.body(imported))
                XCTAssertEqual(roundTripped, Gifts.clean(original))
            }
        }
    }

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
            let plan = GiftsCSV.planImport(parsed: parsed, mapping: mapping, targetOccasion: item.target_occasion, defaultCurrency: item.default_currency)
            XCTAssertEqual(plan.ready, item.ready.map(\.fields), item.name)
            XCTAssertEqual(plan.skipped.map(\.line), item.skipped_lines, item.name)
        }

        let unclosed = GiftsCSV.parse("recipient,title\nMom,\"Unclosed quote\nline 2")
        let plan = GiftsCSV.planImport(parsed: unclosed, mapping: GiftsCSV.suggestMapping(headers: unclosed.headers), targetOccasion: "Holiday 2026", defaultCurrency: "USD")
        XCTAssertTrue(plan.ready.isEmpty)
        XCTAssertEqual(plan.skipped.count, 1)
    }
}
