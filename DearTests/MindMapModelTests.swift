import XCTest

final class MindMapModelTests: XCTestCase {
    private struct Input: Decodable {
        var id: String
        var parent: String
        var rank: String
        var title: String
        var collapsed: Bool?
        var color: String?
        var trashed: Int64?
    }

    private struct ExpectedNode: Decodable {
        var id: String, title: String, parent: String
        var x: Double, y: Double, width: Double, height: Double
        var depth: Int, side: Int, branch: Int
        var color: String, collapsed: Bool, hidden: Int, children: Int
    }

    private struct ExpectedEdge: Decodable { var from: String; var to: String; var color: String; var side: Int }
    private struct ExpectedBounds: Decodable { var minX: Double; var minY: Double; var maxX: Double; var maxY: Double }
    private struct Expected: Decodable { var nodes: [ExpectedNode]; var edges: [ExpectedEdge]; var bounds: ExpectedBounds }

    private struct Fixtures: Decodable {
        struct NoteID: Decodable { var folder: String; var id: String }
        struct StarterID: Decodable { var board: String; var key: String; var id: String }
        struct Starter: Decodable { var board: String; var nodes: [Input] }
        struct Color: Decodable { var input: String; var clean: String }
        struct Body: Decodable { var input: String; var canonical: String }
        struct Case: Decodable { var name: String; var title: String; var nodes: [Input]; var expected: Expected }
        var layout: MindMap.Spec
        var palette: [String]
        var noteIDs: [NoteID]
        var starterIDs: [StarterID]
        var starter: Starter
        var colors: [Color]
        var bodies: [Body]
        var notMaps: [String]
        var layouts: [Case]
    }

    private func fixtures() throws -> Fixtures {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "mindmap-fixtures", withExtension: "json"))
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }

    private func node(_ input: Input) -> MindMap.Node {
        MindMap.Node(id: input.id, board: "B", parent: input.parent, rank: input.rank, title: input.title, collapsed: input.collapsed ?? false,
                     color: input.color ?? "", rev: 1, trashed: input.trashed ?? 0, modified: 0)
    }

    func testLayoutConstantsAndPaletteMatchTheWeb() throws {
        let f = try fixtures()
        XCTAssertEqual(MindMap.layout, f.layout)
        XCTAssertEqual(MindMap.palette, f.palette)
    }

    func testEveryClientUsesTheSameIDs() throws {
        let f = try fixtures()
        for c in f.noteIDs { XCTAssertEqual(MindMap.noteID(folder: c.folder).uuidString, c.id, c.folder) }
        for c in f.starterIDs { XCTAssertEqual(MindMap.starterNodeID(board: c.board, key: c.key), c.id, c.key) }
    }

    func testANewMapStartsWithTheSharedStarterTree() throws {
        let f = try fixtures()
        let entries = MindMap.starterEntries(bundle: Bundle(for: Self.self))
        XCTAssertFalse(entries.isEmpty)
        let seeded = MindMap.seed(board: f.starter.board, now: 0, entries: entries)
        XCTAssertEqual(seeded.count, f.starter.nodes.count)
        for (made, want) in zip(seeded, f.starter.nodes) {
            XCTAssertEqual(made.id, want.id)
            XCTAssertEqual(made.parent, want.parent)
            XCTAssertEqual(made.rank, want.rank)
            XCTAssertEqual(made.title, want.title)
            XCTAssertEqual(made.collapsed, want.collapsed ?? false)
            XCTAssertEqual(made.board, f.starter.board.uppercased())
        }
    }

    func testColorsAndMapNotesHaveOneCanonicalText() throws {
        let f = try fixtures()
        for c in f.colors { XCTAssertEqual(MindMap.cleanColor(c.input), c.clean, c.input) }
        for c in f.bodies {
            let doc = try XCTUnwrap(MindMap.parse(c.input), c.input)
            XCTAssertEqual(MindMap.body(doc), c.canonical)
        }
        for body in f.notMaps { XCTAssertNil(MindMap.parse(body), body) }
    }

    func testTidyTreeLayoutMatchesTheWeb() throws {
        for c in try fixtures().layouts {
            let got = MindMap.layoutMap(title: c.title, nodes: c.nodes.map(node))
            XCTAssertEqual(got.nodes.count, c.expected.nodes.count, c.name)
            for (a, b) in zip(got.nodes, c.expected.nodes) {
                XCTAssertEqual(a.id, b.id, c.name)
                XCTAssertEqual(a.title, b.title, c.name)
                XCTAssertEqual(a.parent, b.parent, "\(c.name) \(b.id)")
                XCTAssertEqual(a.x, b.x, accuracy: 1e-9, "\(c.name) \(b.id) x")
                XCTAssertEqual(a.y, b.y, accuracy: 1e-9, "\(c.name) \(b.id) y")
                XCTAssertEqual(a.width, b.width, accuracy: 1e-9, "\(c.name) \(b.id) width")
                XCTAssertEqual(a.height, b.height, accuracy: 1e-9, "\(c.name) \(b.id) height")
                XCTAssertEqual([a.depth, a.side, a.branch, a.hidden, a.children], [b.depth, b.side, b.branch, b.hidden, b.children], "\(c.name) \(b.id)")
                XCTAssertEqual(a.color, b.color, "\(c.name) \(b.id) color")
                XCTAssertEqual(a.collapsed, b.collapsed, "\(c.name) \(b.id) collapsed")
            }
            XCTAssertEqual(got.edges.map { [$0.from, $0.to, $0.color, String($0.side)] }, c.expected.edges.map { [$0.from, $0.to, $0.color, String($0.side)] }, c.name)
            XCTAssertEqual(got.bounds.minX, c.expected.bounds.minX, accuracy: 1e-9, c.name)
            XCTAssertEqual(got.bounds.minY, c.expected.bounds.minY, accuracy: 1e-9, c.name)
            XCTAssertEqual(got.bounds.maxX, c.expected.bounds.maxX, accuracy: 1e-9, c.name)
            XCTAssertEqual(got.bounds.maxY, c.expected.bounds.maxY, accuracy: 1e-9, c.name)
        }
    }

    func testRenameRewritesOnlyTheHeading() {
        let body = MindMap.body(MindMap.Doc(name: "Plans", version: 1))
        XCTAssertEqual(MindMap.rename(body, to: "  Trips  "), "# Trips\n\n<!-- dear-mindmap {\"v\":1} -->\n")
        XCTAssertNil(MindMap.rename(body, to: "Plans"))
        XCTAssertNil(MindMap.rename("# Not a map", to: "Trips"))
        XCTAssertTrue(MindMap.looksLikeMap(body))
        XCTAssertFalse(MindMap.looksLikeMap("# Note"))
    }

    func testAFoldHereAndARenameElsewhereBothSurvive() {
        let base = MindMap.Node(id: "A", board: "B", parent: "", rank: "a0", title: "Plan", collapsed: false, color: "", rev: 1, trashed: 0, modified: 0)
        let folded = MindMap.toggled(base, now: 10)
        XCTAssertEqual(MindMap.changedFields(base, folded), [.collapsed])
        var server = base
        server.title = "Renamed"
        server.rev = 2
        let merged = MindMap.merge(server: server, local: folded, dirty: [.collapsed])
        XCTAssertEqual(merged.title, "Renamed")
        XCTAssertTrue(merged.collapsed)
        var old = base
        old.trashed = 1
        XCTAssertEqual(MindMap.expired([old, base], now: 1 + MindMap.trashRetention + 1).map(\.id), ["A"])
    }
}
