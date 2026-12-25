import XCTest

final class TopTenTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Body: Decodable { var topic: String; var entries: [String]; var body: String }
        struct Parse: Decodable { var body: String; var entries: [String] }
        struct Heading: Decodable { var topic: String; var heading: String }
        struct Missing: Decodable { var existing: [String]; var missing: [String] }
        var topics: [String]
        var bodies: [Body]
        var parse: [Parse]
        var headings: [Heading]
        var missing: [Missing]
    }

    private func fixtures() throws -> Fixtures {
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(bundle.url(forResource: "top10", withExtension: "json") ?? bundle.url(forResource: "top10", withExtension: "json", subdirectory: "shared"))
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }

    func testStarterTopicsAreTheNineSharedLists() throws {
        XCTAssertEqual(TopTen.topics, ["Comedies", "Horror Movies", "Christmas Movies", "Actors", "TV Series", "Albums", "Fast Food Restaurants", "Books", "Live Performances"])
        XCTAssertEqual(TopTen.topics, try fixtures().topics)
    }

    func testSeedingAddsOnlyMissingListsSoItNeverDuplicates() throws {
        for row in try fixtures().missing {
            XCTAssertEqual(TopTen.missing(existing: row.existing), row.missing, "\(row.existing)")
        }
        let seeded = TopTen.missing(existing: [])
        XCTAssertEqual(TopTen.missing(existing: seeded), [])
        for topic in seeded {
            XCTAssertEqual(TopTen.entries(TopTen.body(topic: topic)), Array(repeating: "", count: TopTen.slots))
        }
    }

    func testBodiesAndHeadingsMatchTheWeb() throws {
        let shared = try fixtures()
        for row in shared.bodies {
            XCTAssertEqual(TopTen.body(topic: row.topic, entries: row.entries), row.body)
            XCTAssertEqual(TopTen.entries(row.body), row.entries)
        }
        for row in shared.parse { XCTAssertEqual(TopTen.entries(row.body), row.entries) }
        for row in shared.headings { XCTAssertEqual(TopTen.heading(row.topic), row.heading) }
    }

    func testEditingOneSlotKeepsTheOthersAndFrontMatter() {
        let first = TopTen.setting(TopTen.body(topic: "Albums"), topic: "Albums", slot: 0, to: "  Abbey Road ")
        let both = TopTen.setting(first, topic: "Albums", slot: 9, to: "Kind of\nBlue")
        XCTAssertEqual(TopTen.entries(both), ["Abbey Road", "", "", "", "", "", "", "", "", "Kind of Blue"])
        XCTAssertEqual(TopTen.setting(both, topic: "Albums", slot: 10, to: "Out of range"), both)
        let fronted = TopTen.setting("---\ntags: [music]\n---\n\n# Albums\n\n1. Rumours\n", topic: "Albums", slot: 1, to: "Blue")
        XCTAssertTrue(fronted.hasPrefix("---\ntags: [music]\n---\n\n# Albums\n\n1. Rumours\n2. Blue\n3.\n"), fronted)
    }

    func testANewListForAnyTopicLivesInTheReservedFolder() {
        XCTAssertTrue(TopTen.isRoot("Top 10"))
        XCTAssertTrue(TopTen.isRoot("Top 10 2"))
        XCTAssertFalse(TopTen.isRoot("Top 100"))
        XCTAssertTrue(TopTen.isTree("Top 10/Old"))
        XCTAssertEqual(TopTen.entries(TopTen.body(topic: "Road Trips")).count, TopTen.slots)
        XCTAssertTrue(TopTen.body(topic: "Road Trips").hasPrefix("# Road Trips\n\n1.\n"))
    }
}
