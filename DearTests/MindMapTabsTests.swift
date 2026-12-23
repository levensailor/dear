import XCTest

final class MindMapTabsTests: XCTestCase {
    private struct Entry: Decodable { var id: String; var rank: String }

    private struct Fixtures: Decodable {
        struct Body: Decodable { var name: String; var input: String; var canonical: String; var rank: String; var home: String }
        struct Name: Decodable { var taken: [String]; var expected: String }
        struct Order: Decodable { var name: String; var primary: String; var entries: [Entry]; var expected: [String] }
        struct NewRank: Decodable { var entries: [Entry]; var expected: String }
        struct Reorder: Decodable { var name: String; var primary: String; var entries: [Entry]; var id: String; var index: Int; var expected: [Entry] }
        struct Home: Decodable { var input: String; var home: String; var closed: String }
        var defaultName: String
        var bodies: [Body]
        var names: [Name]
        var orders: [Order]
        var newRanks: [NewRank]
        var reorders: [Reorder]
        var homes: [Home]
    }

    private func fixtures() throws -> Fixtures {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "mindmap-tabs-fixtures", withExtension: "json"))
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }

    private func entries(_ list: [Entry]) -> [MindMap.TabEntry] { list.map { MindMap.TabEntry(id: $0.id, rank: $0.rank) } }

    func testDefaultNameMatchesWeb() throws {
        XCTAssertEqual(try fixtures().defaultName, MindMap.defaultMapName)
    }

    func testMapBodiesKeepRankAndHome() throws {
        for c in try fixtures().bodies {
            let doc = try XCTUnwrap(MindMap.parse(c.input), c.name)
            XCTAssertEqual(doc.rank, c.rank, c.name)
            XCTAssertEqual(doc.home, c.home, c.name)
            XCTAssertEqual(MindMap.body(doc), c.canonical, c.name)
        }
    }

    func testNewMapNames() throws {
        for c in try fixtures().names {
            XCTAssertEqual(MindMap.newMapName(taken: c.taken), c.expected, "\(c.taken)")
        }
    }

    func testTabOrder() throws {
        for c in try fixtures().orders {
            XCTAssertEqual(MindMap.orderedTabs(entries(c.entries), primary: c.primary).map(\.id), c.expected, c.name)
        }
    }

    func testNewTabRank() throws {
        for c in try fixtures().newRanks {
            XCTAssertEqual(MindMap.newTabRank(entries(c.entries)), c.expected)
        }
    }

    func testReorderSavesOnlyWhatMoves() throws {
        for c in try fixtures().reorders {
            let saved = MindMap.reorderedTabs(entries(c.entries), primary: c.primary, moving: c.id, to: c.index)
            XCTAssertEqual(saved, entries(c.expected), c.name)
            var ranks = Dictionary(uniqueKeysWithValues: c.entries.map { ($0.id, $0.rank) })
            for entry in saved { ranks[entry.id] = entry.rank }
            let order = MindMap.orderedTabs(ranks.map { MindMap.TabEntry(id: $0.key, rank: $0.value) }, primary: c.primary).map(\.id)
            XCTAssertEqual(order.firstIndex(of: c.id), min(c.index, c.entries.count - 1), c.name)
        }
    }

    func testCloseRemembersFolderAndReopenForgetsIt() throws {
        for c in try fixtures().homes {
            let closed = try XCTUnwrap(MindMap.closed(c.input, home: c.home))
            XCTAssertEqual(closed, c.closed)
            XCTAssertEqual(MindMap.parse(closed)?.home, c.home)
            let reopened = try XCTUnwrap(MindMap.reopened(closed))
            XCTAssertEqual(MindMap.parse(reopened)?.home, "")
            XCTAssertEqual(MindMap.parse(reopened)?.rank, MindMap.parse(c.input)?.rank)
        }
        XCTAssertNil(MindMap.reopened("# M\n\n<!-- dear-mindmap {\"v\":1} -->\n"), "a map closed before tabs has no folder to go back to")
        XCTAssertNil(MindMap.closed("# Just a note", home: "Plans"))
    }

    func testRenameKeepsTabPlace() throws {
        let body = "# Plans\n\n<!-- dear-mindmap {\"v\":1,\"rank\":\"a2\",\"home\":\"Maps\"} -->\n"
        let renamed = try XCTUnwrap(MindMap.rename(body, to: "Trips"))
        let doc = try XCTUnwrap(MindMap.parse(renamed))
        XCTAssertEqual(doc.name, "Trips")
        XCTAssertEqual(doc.rank, "a2")
        XCTAssertEqual(doc.home, "Maps")
    }

    func testRerankLeavesAMatchingBodyAlone() throws {
        let body = "# Plans\n\n<!-- dear-mindmap {\"v\":1,\"rank\":\"a2\"} -->\n"
        XCTAssertNil(MindMap.reranked(body, rank: "a2"))
        XCTAssertEqual(MindMap.reranked(body, rank: "a3"), "# Plans\n\n<!-- dear-mindmap {\"v\":1,\"rank\":\"a3\"} -->\n")
    }

    /// A map saved before tabs opens as the first tab with its note unchanged, and a new tab lands after it.
    func testExistingMapBecomesFirstTab() throws {
        let legacy = "# Plans\n\n<!-- dear-mindmap {\"v\":1} -->\n"
        let doc = try XCTUnwrap(MindMap.parse(legacy))
        XCTAssertEqual(MindMap.body(doc), legacy)
        let primary = MindMap.noteID(folder: "Plans").uuidString
        let existing = MindMap.TabEntry(id: primary, rank: doc.rank)
        let added = MindMap.TabEntry(id: "NEW", rank: MindMap.newTabRank([existing]))
        XCTAssertEqual(MindMap.orderedTabs([added, existing], primary: primary).map(\.id), [primary, "NEW"])
        XCTAssertEqual(MindMap.newMapName(taken: [doc.name]), MindMap.defaultMapName)
    }
}
