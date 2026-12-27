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
        var dx: Double?
        var dy: Double?
        var floating: Bool?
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
        struct Position: Decodable {
            var mainNodeGap: Double, edgeScrollMargin: Double, edgeScrollSpeed: Double, revealPadding: Double, minZoom: Double
        }
        struct Delta: Decodable { var dx: Double; var dy: Double }
        struct EdgeScroll: Decodable { var x: Double; var y: Double; var width: Double; var height: Double; var expected: Delta }
        struct View: Decodable { var x: Double; var y: Double; var zoom: Double }
        struct Reveal: Decodable {
            var name: String
            var rect: ExpectedBounds
            var view: View
            var width: Double, height: Double
            var expected: View
        }
        var layout: MindMap.Spec
        var position: Position
        var edgeScroll: [EdgeScroll]
        var reveal: [Reveal]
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
                     color: input.color ?? "", rev: 1, trashed: input.trashed ?? 0, modified: 0,
                     dx: input.dx ?? 0, dy: input.dy ?? 0, floating: input.floating ?? false)
    }

    func testLayoutConstantsAndPaletteMatchTheWeb() throws {
        let f = try fixtures()
        XCTAssertEqual(MindMap.layout, f.layout)
        XCTAssertEqual(MindMap.palette, f.palette)
        XCTAssertEqual(MindMap.mainNodeGap, f.position.mainNodeGap)
        XCTAssertEqual(MindMap.edgeScrollMargin, f.position.edgeScrollMargin)
        XCTAssertEqual(MindMap.edgeScrollSpeed, f.position.edgeScrollSpeed)
        XCTAssertEqual(MindMap.revealPadding, f.position.revealPadding)
        XCTAssertEqual(MindMap.minZoom, f.position.minZoom)
    }

    func testADragNearTheEdgeScrollsTheViewWithTheSharedCurve() throws {
        for c in try fixtures().edgeScroll {
            let step = MindMap.edgeScroll(x: c.x, y: c.y, width: c.width, height: c.height)
            XCTAssertEqual(step.dx, c.expected.dx, accuracy: 1e-9, "dx at \(c.x),\(c.y)")
            XCTAssertEqual(step.dy, c.expected.dy, accuracy: 1e-9, "dy at \(c.x),\(c.y)")
        }
    }

    func testRevealingANodePansJustEnoughAndZoomsOutOnlyWhenItCannotFit() throws {
        for c in try fixtures().reveal {
            let rect = MindMap.Bounds(minX: c.rect.minX, minY: c.rect.minY, maxX: c.rect.maxX, maxY: c.rect.maxY)
            let got = MindMap.revealRect(rect, in: MindMap.Viewport(x: c.view.x, y: c.view.y, zoom: c.view.zoom), width: c.width, height: c.height)
            XCTAssertEqual(got.x, c.expected.x, accuracy: 1e-9, c.name)
            XCTAssertEqual(got.y, c.expected.y, accuracy: 1e-9, c.name)
            XCTAssertEqual(got.zoom, c.expected.zoom, accuracy: 1e-9, c.name)
        }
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

    func testAddingChildAndSiblingRanksInPlaceAndUnfoldsCollapsedParent() {
        let a = MindMap.Node(id: "A", board: "B", parent: "", rank: "a0", title: "Alpha", collapsed: true, color: "", rev: 1, trashed: 0, modified: 0)
        let b = MindMap.Node(id: "B", board: "B", parent: "", rank: "a1", title: "Beta", collapsed: false, color: "", rev: 1, trashed: 0, modified: 0)
        let result = MindMap.addChild(board: "B", nodes: [a, b], parentID: "A", now: 100, title: "Child", id: "C")
        XCTAssertEqual(result.node.parent, "A")
        XCTAssertEqual(result.node.title, "Child")
        XCTAssertEqual(result.unfolded?.collapsed, false)

        let sib = MindMap.addSibling(board: "B", nodes: [a, b], siblingID: "A", now: 101, title: "Middle", id: "M")
        XCTAssertEqual(sib.parent, "")
        XCTAssertTrue(Kanban.less(a.rank, sib.rank) && Kanban.less(sib.rank, b.rank))

        let fromRoot = MindMap.addSibling(board: "B", nodes: [a, b], siblingID: MindMap.rootID, now: 102, title: "Main", id: "N")
        XCTAssertEqual(fromRoot.parent, "")
        XCTAssertTrue(Kanban.less(b.rank, fromRoot.rank))
    }

    func testRenameReparentCyclePreventionAndSubtreeDelete() {
        let a = MindMap.Node(id: "A", board: "B", parent: "", rank: "a0", title: "Alpha", collapsed: false, color: "", rev: 1, trashed: 0, modified: 0)
        let b = MindMap.Node(id: "B", board: "B", parent: "A", rank: "a0", title: "Beta", collapsed: false, color: "", rev: 1, trashed: 0, modified: 0)
        let c = MindMap.Node(id: "C", board: "B", parent: "B", rank: "a0", title: "Gamma", collapsed: false, color: "", rev: 1, trashed: 0, modified: 0)
        let d = MindMap.Node(id: "D", board: "B", parent: "", rank: "a1", title: "Delta", collapsed: false, color: "", rev: 1, trashed: 0, modified: 0)
        let all = [a, b, c, d]

        XCTAssertEqual(MindMap.renamed(a, title: "  New Alpha  ", now: 10)?.title, "New Alpha")
        XCTAssertNil(MindMap.renamed(a, title: "Alpha", now: 10))
        XCTAssertNil(MindMap.renamed(a, title: "   ", now: 10))

        XCTAssertFalse(MindMap.canReparent("A", to: "A", in: all))
        XCTAssertFalse(MindMap.canReparent("A", to: "B", in: all))
        XCTAssertFalse(MindMap.canReparent("A", to: "C", in: all))
        XCTAssertFalse(MindMap.canReparent(MindMap.rootID, to: "D", in: all))
        XCTAssertFalse(MindMap.canReparent("B", to: "A", in: all))
        XCTAssertTrue(MindMap.canReparent("A", to: "D", in: all))
        XCTAssertTrue(MindMap.canReparent("B", to: MindMap.rootID, in: all))

        let moved = MindMap.reparented("A", to: "D", in: all, now: 20)
        XCTAssertEqual(moved?.parent, "D")
        XCTAssertNil(MindMap.reparented("A", to: "C", in: all, now: 20))

        let trashed = MindMap.trashedSubtree(of: "A", in: all, now: 30)
        XCTAssertEqual(trashed.map(\.id).sorted(), ["A", "B", "C"])
        XCTAssertTrue(trashed.allSatisfy { $0.trashed == 30 })
        XCTAssertTrue(MindMap.trashedSubtree(of: MindMap.rootID, in: all, now: 30).isEmpty)
    }

    func testArrowNavigationMovesThroughVisibleTree() {
        let a = MindMap.Node(id: "A", board: "B", parent: "", rank: "a0", title: "Right 1", collapsed: false, color: "", rev: 1, trashed: 0, modified: 0)
        let a1 = MindMap.Node(id: "A1", board: "B", parent: "A", rank: "a0", title: "Child 1", collapsed: false, color: "", rev: 1, trashed: 0, modified: 0)
        let b = MindMap.Node(id: "B", board: "B", parent: "", rank: "a1", title: "Right 2", collapsed: false, color: "", rev: 1, trashed: 0, modified: 0)
        let c = MindMap.Node(id: "C", board: "B", parent: "", rank: "a2", title: "Left 1", collapsed: false, color: "", rev: 1, trashed: 0, modified: 0)
        let layout = MindMap.layoutMap(title: "Root", nodes: [a, a1, b, c])

        XCTAssertEqual(MindMap.navigate(in: layout, from: MindMap.rootID, direction: .right), "A")
        XCTAssertEqual(MindMap.navigate(in: layout, from: MindMap.rootID, direction: .left), "C")
        XCTAssertEqual(MindMap.navigate(in: layout, from: "A", direction: .right), "A1")
        XCTAssertEqual(MindMap.navigate(in: layout, from: "A1", direction: .left), "A")
        XCTAssertEqual(MindMap.navigate(in: layout, from: "A", direction: .left), MindMap.rootID)
        XCTAssertEqual(MindMap.navigate(in: layout, from: "A", direction: .down), "B")
        XCTAssertEqual(MindMap.navigate(in: layout, from: "B", direction: .up), "A")
        XCTAssertEqual(MindMap.navigate(in: layout, from: "C", direction: .right), MindMap.rootID)
    }

    func testClickOutsideEveryNodeClearsTheSelection() {
        XCTAssertEqual(MindMap.clickSelection(["A", "B"], hit: nil, extend: false), [])
        XCTAssertEqual(MindMap.clickSelection(["A"], hit: nil, extend: true), [])
        XCTAssertEqual(MindMap.clickSelection([], hit: "A", extend: false), ["A"])
        XCTAssertEqual(MindMap.clickSelection(["A", "B"], hit: "C", extend: false), ["C"])
        XCTAssertEqual(MindMap.clickSelection(["A"], hit: "B", extend: true), ["A", "B"])
        XCTAssertEqual(MindMap.clickSelection(["A", "B"], hit: "A", extend: true), ["B"])
        XCTAssertEqual(MindMap.clickSelection(["A"], hit: "A", extend: true), ["A"])
    }

    func testHistoryUndoRedoStacks() {
        var history = MindMap.History()
        let base = MindMap.Node(id: "A", board: "B", parent: "", rank: "a0", title: "Plan", collapsed: false, color: "", rev: 1, trashed: 0, modified: 0)
        let renamed = MindMap.renamed(base, title: "Goals", now: 10)!
        history.push(MindMap.UndoEntry(before: [base], after: [renamed], selectBefore: "A", selectAfter: "A"))
        XCTAssertTrue(history.canUndo)
        XCTAssertFalse(history.canRedo)

        let undone = history.popUndo()
        XCTAssertEqual(undone?.before.first?.title, "Plan")
        XCTAssertFalse(history.canUndo)
        XCTAssertTrue(history.canRedo)

        let redone = history.popRedo()
        XCTAssertEqual(redone?.after.first?.title, "Goals")
        XCTAssertTrue(history.canUndo)
        XCTAssertFalse(history.canRedo)
    }

    // MARK: MindNode interactions

    private func make(_ id: String, _ parent: String, _ rank: String, collapsed: Bool = false) -> MindMap.Node {
        MindMap.Node(id: id, board: "B", parent: parent, rank: rank, title: id, collapsed: collapsed, color: "", rev: 1, trashed: 0, modified: 0)
    }

    private func order(_ nodes: [MindMap.Node], _ parent: String) -> [String] { MindMap.children(of: parent, in: nodes).map(\.id) }

    private func applying(_ changed: [MindMap.Node], to nodes: [MindMap.Node]) -> [MindMap.Node] {
        var byID = Dictionary(nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for node in changed { byID[node.id] = node }
        let known = nodes.map(\.id)
        return known.compactMap { byID[$0] } + changed.filter { !known.contains($0.id) }
    }

    func testEveryNodeStaysOnTheMapWhenAParentIsMissingOrLoops() {
        let nodes = [
            make("Z", "Y", "a0"), make("Y", "X", "a0"), make("X", "Z", "a0"), make("X1", "X", "a1"),
            make("Q", "P", "a0"), make("P", "Q", "a0"),
            make("M", "missing", "a0"), make("M1", "M", "a0"), make("S", "S", "a1"),
        ]
        let expected = ["X": "", "X1": "X", "Y": "X", "Z": "Y", "P": "", "Q": "P", "M": "", "M1": "M", "S": ""]
        XCTAssertEqual(MindMap.effectiveParents(nodes), expected)
        XCTAssertEqual(MindMap.effectiveParents(Array(nodes.reversed())), expected)
    }

    /// The Move to list comes from one pass over the map, so it has to offer exactly what `canReparent` allows.
    func testMoveToOffersEveryPlaceANodeCanGo() {
        var trashed = make("T", "", "a2")
        trashed.trashed = 5
        var floating = make("F", "", "a3")
        floating.floating = true
        let nodes = [
            make("A", "", "a0"), make("A1", "A", "a0"), make("A2", "A1", "a0"), make("B", "", "a1"),
            trashed, make("T1", "T", "a0"), make("M", "missing", "a4"),
            floating, make("F1", "F", "a0"),
            make("X", "Z", "a0"), make("Y", "X", "a0"), make("Z", "Y", "a0"),
        ]
        let places = [MindMap.rootID] + nodes.filter { $0.trashed == 0 }.map(\.id)
        for id in nodes.map(\.id) + [MindMap.rootID, "", "unknown"] {
            XCTAssertEqual(MindMap.reparentTargets(id, in: nodes), places.filter { MindMap.canReparent(id, to: $0, in: nodes) }, id)
        }
        XCTAssertEqual(MindMap.reparentTargets("A1", in: nodes), [MindMap.rootID, "B", "T1", "M", "F", "F1", "X", "Y", "Z"])
        XCTAssertEqual(MindMap.reparentTargets("F", in: nodes).first, MindMap.rootID)
    }

    func testSiblingAboveAndInsertParent() throws {
        let all = [make("A", "", "a0"), make("A1", "A", "a0"), make("A2", "A", "a1")]
        let above = MindMap.addSiblingAbove(board: "B", nodes: all, siblingID: "A2", now: 10, title: "Between", id: "M")
        XCTAssertEqual(above.parent, "A")
        XCTAssertEqual(order(all + [above], "A"), ["A1", "M", "A2"])
        let first = MindMap.addSiblingAbove(board: "B", nodes: all, siblingID: "A1", now: 10, title: "First", id: "F")
        XCTAssertEqual(order(all + [first], "A"), ["F", "A1", "A2"])

        let inserted = try XCTUnwrap(MindMap.insertParent(board: "B", nodes: all, of: "A2", now: 20, title: "Group", newID: "G"))
        XCTAssertEqual(inserted.node.parent, "A")
        XCTAssertEqual(inserted.moved.parent, "G")
        XCTAssertEqual(inserted.moved.rev, 2)
        let after = applying([inserted.node, inserted.moved], to: all)
        XCTAssertEqual(order(after, "A"), ["A1", "G"])
        XCTAssertEqual(order(after, "G"), ["A2"])
        XCTAssertNil(MindMap.insertParent(board: "B", nodes: all, of: MindMap.rootID, now: 20))
    }

    func testReorderKeepsMainBranchesOnTheirSide() throws {
        let all = [make("P", "", "a0"), make("C1", "P", "a0"), make("C2", "P", "a1"), make("C3", "P", "a2")]
        let up = try XCTUnwrap(MindMap.reordered("C3", direction: -1, in: all, now: 10))
        XCTAssertEqual(order(applying([up], to: all), "P"), ["C1", "C3", "C2"])
        let down = try XCTUnwrap(MindMap.reordered("C1", direction: 1, in: all, now: 10))
        XCTAssertEqual(order(applying([down], to: all), "P"), ["C2", "C1", "C3"])
        XCTAssertNil(MindMap.reordered("C1", direction: -1, in: all, now: 10))
        XCTAssertNil(MindMap.reordered("C3", direction: 1, in: all, now: 10))

        let mains = [make("R1", "", "a0"), make("R2", "", "a1"), make("L1", "", "a2"), make("L2", "", "a3")]
        XCTAssertNil(MindMap.reordered("R2", direction: 1, in: mains, now: 10))
        XCTAssertNil(MindMap.reordered("L1", direction: -1, in: mains, now: 10))
        let swapped = try XCTUnwrap(MindMap.reordered("L2", direction: -1, in: mains, now: 10))
        XCTAssertEqual(order(applying([swapped], to: mains), ""), ["R1", "R2", "L2", "L1"])
    }

    func testShiftCrossesTheRootPromotesAndDemotes() throws {
        let mains = [make("R1", "", "a0"), make("R2", "", "a1"), make("L1", "", "a2"), make("L2", "", "a3")]
        let crossed = try XCTUnwrap(MindMap.shifted("R1", side: 1, direction: -1, in: mains, now: 10))
        XCTAssertEqual(MindMap.layoutMap(title: "Root", nodes: applying([crossed.node], to: mains)).nodes.first { $0.id == "R1" }?.side, -1)
        let back = try XCTUnwrap(MindMap.shifted("L2", side: -1, direction: 1, in: mains, now: 10))
        XCTAssertEqual(MindMap.layoutMap(title: "Root", nodes: applying([back.node], to: mains)).nodes.first { $0.id == "L2" }?.side, 1)

        let tree = [make("R1", "", "a0", collapsed: true), mains[1], mains[2], mains[3], make("K", "R1", "a0")]
        let demoted = try XCTUnwrap(MindMap.shifted("R2", side: 1, direction: 1, in: tree, now: 20))
        XCTAssertEqual(demoted.node.parent, "R1")
        XCTAssertEqual(demoted.unfolded?.collapsed, false)
        XCTAssertEqual(order(applying([demoted.node], to: tree), "R1"), ["K", "R2"])
        XCTAssertNil(MindMap.shifted("R1", side: 1, direction: 1, in: tree, now: 20))

        let promoted = try XCTUnwrap(MindMap.shifted("K", side: 1, direction: -1, in: tree, now: 30))
        XCTAssertEqual(promoted.node.parent, "")
        XCTAssertEqual(order(applying([promoted.node], to: tree), ""), ["R1", "K", "R2", "L1", "L2"])
    }

    func testDeleteSingleReattachesChildrenInPlace() throws {
        let all = [make("A", "", "a0"), make("B", "A", "a0"), make("M", "A", "a1"), make("M1", "M", "a0"), make("M2", "M", "a1"),
                   make("M2A", "M2", "a0"), make("Z", "A", "a2")]
        let changed = MindMap.trashedSingle("M", in: all, now: 40)
        XCTAssertEqual(changed.first?.id, "M")
        XCTAssertEqual(changed.first?.trashed, 40)
        XCTAssertEqual(changed.dropFirst().map(\.id), ["M1", "M2"])
        let after = applying(changed, to: all)
        XCTAssertEqual(order(after, "A"), ["B", "M1", "M2", "Z"])
        XCTAssertEqual(order(after, "M2"), ["M2A"])
        XCTAssertTrue(MindMap.trashedSingle(MindMap.rootID, in: all, now: 40).isEmpty)

        var history = MindMap.History()
        history.push(MindMap.UndoEntry(before: changed.map { node in all.first { $0.id == node.id }! }, after: changed, selectBefore: "M", selectAfter: "A"))
        let restored = applying(try XCTUnwrap(history.popUndo()).before, to: after)
        XCTAssertEqual(order(restored, "A"), ["B", "M", "Z"])
        XCTAssertEqual(order(restored, "M"), ["M1", "M2"])
    }

    func testDeletingASelectionIsOneUndoStep() throws {
        let all = [make("A", "", "a0"), make("A1", "A", "a0"), make("B", "", "a1"), make("C", "", "a2")]
        let trashed = MindMap.trashedNodes(["A", "A1", "B"], in: all, now: 50)
        XCTAssertEqual(trashed.map(\.id).sorted(), ["A", "A1", "B"])
        XCTAssertTrue(trashed.allSatisfy { $0.trashed == 50 })
        var history = MindMap.History()
        history.push(MindMap.UndoEntry(before: trashed.map { node in all.first { $0.id == node.id }! }, after: trashed, selectBefore: "B", selectAfter: MindMap.rootID))
        let gone = applying(trashed, to: all)
        XCTAssertEqual(order(gone, ""), ["C"])
        let back = applying(try XCTUnwrap(history.popUndo()).before, to: gone)
        XCTAssertEqual(order(back, ""), ["A", "B", "C"])
        XCTAssertEqual(order(back, "A"), ["A1"])
    }

    func testFoldingASelectionAndFocusMode() {
        let all = [make("A", "", "a0", collapsed: true), make("A1", "A", "a0"), make("B", "", "a1"), make("B1", "B", "a0"),
                   make("B1X", "B1", "a0"), make("L", "", "a2")]
        let folded = MindMap.folded(["A", "B", "L"], in: all, now: 60)
        XCTAssertEqual(folded.map(\.id), ["B"])
        XCTAssertEqual(folded.first?.collapsed, true)
        let unfolded = MindMap.folded(["A", "B"], in: applying(folded, to: all), now: 61)
        XCTAssertEqual(unfolded.map(\.id).sorted(), ["A", "B"])
        XCTAssertTrue(unfolded.allSatisfy { !$0.collapsed })

        let focus = MindMap.focusNodes(all, focusID: "B", color: "#1C7ED6")
        XCTAssertEqual(focus.map { [$0.id, $0.parent] }, [["B1", ""], ["B1X", "B1"]])
        let layout = MindMap.layoutMap(title: "Beta", nodes: focus)
        XCTAssertEqual(layout.nodes.map(\.id), [MindMap.rootID, "B1", "B1X"])
        XCTAssertEqual(layout.nodes[1].color, "#1C7ED6")
    }

    // MARK: Offsets, main nodes, and detach

    func testAnOldSavedNodeDecodesInAutomaticLayoutAndAPositionRoundTrips() throws {
        let old = Data(#"{"id":"A","board":"B","parent":"","rank":"a0","title":"Plan","collapsed":false,"color":"","rev":1,"trashed":0,"modified":5}"#.utf8)
        let decoded = try JSONDecoder().decode(MindMap.Node.self, from: old)
        XCTAssertEqual(decoded, make("A", "", "a0").renamedForTest("Plan", modified: 5))
        XCTAssertFalse(MindMap.hasPosition(decoded))

        let moved = MindMap.positioned(decoded, dx: 36.5, dy: -80, floating: false)
        let back = try JSONDecoder().decode(MindMap.Node.self, from: JSONEncoder().encode(moved))
        XCTAssertEqual(back, moved)
        let main = MindMap.positioned(decoded, dx: 0, dy: 240, floating: true)
        XCTAssertEqual(try JSONDecoder().decode(MindMap.Node.self, from: JSONEncoder().encode(main)), main)
    }

    func testANewNodeWithAnAutomaticPositionSendsNoPositionFields() {
        let plain = make("A", "", "a0")
        XCTAssertEqual(MindMap.changedFields(nil, plain), [.placement, .title, .collapsed, .color, .trashed])
        XCTAssertTrue(MindMap.changedFields(nil, MindMap.positioned(plain, dx: 0, dy: 200, floating: true)).contains(.position))
        let moved = MindMap.positioned(plain, dx: 12, dy: 0, floating: false)
        XCTAssertEqual(MindMap.changedFields(plain, moved), [.position])
        var server = plain
        server.title = "Renamed"
        let merged = MindMap.merge(server: server, local: moved, dirty: [.position])
        XCTAssertEqual(merged.title, "Renamed")
        XCTAssertEqual(merged.dx, 12)
    }

    func testANodeDropsExactlyWhereItIsLetGoAndItsSubtreeFollows() throws {
        let all = [make("A", "", "a0"), make("A1", "A", "a0"), make("A1a", "A1", "a0")]
        let layout = MindMap.layoutMap(title: "Map", nodes: all)
        let home = try XCTUnwrap(MindMap.slot(of: "A1", in: all, layout: layout))
        let childBefore = try XCTUnwrap(layout.nodes.first { $0.id == "A1a" })
        let far = try XCTUnwrap(MindMap.moved("A1", toX: home.x + 120, y: home.y + 90, in: all, layout: layout, now: 5))
        XCTAssertEqual([far.dx, far.dy], [120, 90])
        XCTAssertEqual(far.rev, 2)
        let drawn = MindMap.layoutMap(title: "Map", nodes: applying([far], to: all))
        let moved = try XCTUnwrap(drawn.nodes.first { $0.id == "A1" })
        let child = try XCTUnwrap(drawn.nodes.first { $0.id == "A1a" })
        XCTAssertEqual([moved.x, moved.y], [home.x + 120, home.y + 90])
        XCTAssertEqual([child.x - childBefore.x, child.y - childBefore.y], [120, 90], "the subtree moves with it")
        let close = try XCTUnwrap(MindMap.moved("A1", toX: home.x + 10, y: home.y - 12, in: all, layout: layout, now: 6))
        XCTAssertEqual([close.dx, close.dy], [10, -12], "a drop next to the slot does not snap back")
        XCTAssertNil(MindMap.moved("A1", toX: home.x, y: home.y, in: all, layout: layout, now: 6))
        XCTAssertNil(MindMap.moved(MindMap.rootID, toX: 10, y: 10, in: all, layout: layout, now: 6))
    }

    func testDraggingTheMapNameMovesItsBranchesAndKeepsMainNodesOfTheirOwnInPlace() throws {
        let all = [MindMap.positioned(make("A", "", "a0"), dx: 5, dy: 0, floating: false), make("A1", "A", "a0"),
                   MindMap.positioned(make("M", "", "a1"), dx: 100, dy: 300, floating: true), make("M1", "M", "a0")]
        let layout = MindMap.layoutMap(title: "Map", nodes: all)
        XCTAssertEqual(MindMap.dragSet(layout, id: MindMap.rootID), [MindMap.rootID, "A", "A1"])
        XCTAssertEqual(MindMap.dragSet(layout, id: "M"), ["M", "M1"])
        func at(_ l: MindMap.Layout, _ id: String) throws -> MindMap.Placed { try XCTUnwrap(l.nodes.first { $0.id == id }) }
        let preview = MindMap.dragPreview(layout, id: MindMap.rootID, dx: 40, dy: -20)
        XCTAssertEqual(try at(preview, "A1").x - at(layout, "A1").x, 40)
        XCTAssertEqual(try at(preview, "A1").y - at(layout, "A1").y, -20)
        XCTAssertEqual(try at(preview, "M1"), try at(layout, "M1"))

        let result = MindMap.movedRoot(dx: 40.4, dy: -19.6, in: all, now: 8)
        XCTAssertEqual([result.dx, result.dy], [40, -20])
        XCTAssertEqual(result.nodes.map(\.id), ["M"])
        XCTAssertEqual([result.nodes[0].dx, result.nodes[0].dy], [60, 320])
        XCTAssertTrue(result.nodes[0].floating)
        XCTAssertEqual(result.nodes[0].rev, 2)
        let after = MindMap.layoutMap(title: "Map", nodes: applying(result.nodes, to: all))
        XCTAssertEqual(try at(after, "M1").x + result.dx, try at(layout, "M1").x, "with the view shifted, the main node stays where it was")
        XCTAssertEqual(try at(after, "M1").y + result.dy, try at(layout, "M1").y)
        XCTAssertEqual(try at(after, "A1").x + result.dx, try at(layout, "A1").x + 40, "and the branches land where they were dropped")
        XCTAssertTrue(MindMap.movedRoot(dx: 0.4, dy: -0.2, in: all, now: 8).nodes.isEmpty)
    }

    func testTheFramesToRevealCoverTheNewNodeAndItsParent() throws {
        let all = [make("A", "", "a0"), make("A1", "A", "a0")]
        let layout = MindMap.layoutMap(title: "Map", nodes: all)
        let parent = try XCTUnwrap(layout.nodes.first { $0.id == "A" })
        let child = try XCTUnwrap(layout.nodes.first { $0.id == "A1" })
        XCTAssertEqual(MindMap.nodeBounds(layout, ids: ["A1", "A"]),
                       MindMap.Bounds(minX: parent.x - parent.width / 2, minY: min(parent.y, child.y) - parent.height / 2,
                                      maxX: child.x + child.width / 2, maxY: max(parent.y, child.y) + child.height / 2))
        XCTAssertNil(MindMap.nodeBounds(layout, ids: ["missing"]))
    }

    func testResetPositionsLeavesMainNodesWhereTheyAre() {
        let all = [MindMap.positioned(make("A", "", "a0"), dx: 20, dy: 40, floating: false), make("B", "", "a1"),
                   MindMap.positioned(make("M", "", "a2"), dx: 0, dy: 200, floating: true)]
        let reset = MindMap.resetPositions(["A", "B", "M"], in: all, now: 7)
        XCTAssertEqual(reset.map(\.id), ["A"])
        XCTAssertFalse(MindMap.hasPosition(reset[0]))
        XCTAssertEqual(reset[0].rev, 2)
    }

    func testShiftReturnAddsAMainNodeBelowTheMapAndArrowsMoveBetweenMainNodes() throws {
        let all = [make("A", "", "a0")]
        let layout = MindMap.layoutMap(title: "Map", nodes: all)
        let main = MindMap.addMain(board: "B", nodes: all, layout: layout, now: 3, title: "Idea", id: "M")
        XCTAssertEqual(main.parent, "")
        XCTAssertTrue(main.floating)
        XCTAssertEqual(main.dy, (layout.bounds.maxY + MindMap.mainNodeGap + MindMap.layout.rootHeight / 2 + 0.5).rounded(.down))
        let child = MindMap.addChild(board: "B", nodes: all + [main], parentID: "M", now: 4, title: "Under", id: "M1").node
        let next = MindMap.layoutMap(title: "Map", nodes: all + [main, child])
        let drawn = try XCTUnwrap(next.nodes.first { $0.id == "M" })
        XCTAssertEqual([drawn.depth, drawn.side], [0, 0])
        XCTAssertEqual(next.nodes[0].children, 1)
        XCTAssertGreaterThanOrEqual(next.bounds.maxY, drawn.y + drawn.height / 2)
        XCTAssertEqual(order(all + [main, child], MindMap.rootID), ["A"])
        XCTAssertEqual(MindMap.navigate(in: next, from: MindMap.rootID, direction: .down), "M")
        XCTAssertEqual(MindMap.navigate(in: next, from: "M", direction: .up), MindMap.rootID)
        XCTAssertEqual(MindMap.navigate(in: next, from: "M", direction: .right), "M1")
        XCTAssertEqual(MindMap.navigate(in: next, from: "M1", direction: .left), "M")
    }

    func testDetachMakesASubtreeItsOwnMainNodeAndUndoPutsItBack() throws {
        let step = MindMap.positioned(make("A1", "A", "a0"), dx: 15, dy: 0, floating: false)
        let all = [make("A", "", "a0"), step, make("A1a", "A1", "a0")]
        let at = try XCTUnwrap(MindMap.layoutMap(title: "Map", nodes: all).nodes.first { $0.id == "A1" })
        let detached = try XCTUnwrap(MindMap.detached("A1", x: at.x, y: at.y, in: all, now: 9))
        XCTAssertEqual(detached.parent, "")
        XCTAssertTrue(detached.floating)
        let after = applying([detached], to: all)
        let drawn = MindMap.layoutMap(title: "Map", nodes: after)
        XCTAssertEqual(drawn.nodes.first { $0.id == "A1a" }?.parent, "A1")
        XCTAssertEqual(drawn.nodes.first { $0.id == "A1" }?.depth, 0)
        XCTAssertNil(MindMap.detached("A1", x: 0, y: 0, in: after, now: 10))

        var history = MindMap.History()
        history.push(MindMap.UndoEntry(before: [step], after: [detached], selectBefore: "A1", selectAfter: "A1"))
        let undone = applying(try XCTUnwrap(history.popUndo()).before, to: after)
        let restored = try XCTUnwrap(undone.first { $0.id == "A1" })
        XCTAssertEqual(restored.parent, "A")
        XCTAssertFalse(restored.floating)
        XCTAssertEqual(restored.dx, 15)
        XCTAssertEqual(applying(try XCTUnwrap(history.popRedo()).after, to: undone).first { $0.id == "A1" }?.floating, true)
    }

    func testReconnectingClearsTheOffsetAttachesAMainNodeAndCanKeepItsColor() throws {
        let all = [make("A", "", "a0"), make("B", "", "a1"), MindMap.positioned(make("A1", "A", "a0"), dx: 40, dy: 10, floating: false),
                   MindMap.positioned(make("M", "", "a2"), dx: 0, dy: 300, floating: true)]
        let moved = try XCTUnwrap(MindMap.reparented("A1", to: "B", in: all, now: 5))
        XCTAssertEqual(moved.parent, "B")
        XCTAssertFalse(MindMap.hasPosition(moved))
        XCTAssertEqual(moved.color, "")
        XCTAssertEqual(MindMap.reparented("A1", to: "B", in: all, now: 5, keepColor: "#E8590C")?.color, "#E8590C")
        XCTAssertTrue(MindMap.canReparent("M", to: MindMap.rootID, in: all))
        let attached = try XCTUnwrap(MindMap.reparented("M", to: MindMap.rootID, in: all, now: 6))
        XCTAssertEqual(attached.parent, "")
        XCTAssertFalse(MindMap.hasPosition(attached))
        XCTAssertFalse(MindMap.canReparent("A", to: MindMap.rootID, in: all))
    }

    private struct LinkInput: Decodable {
        var id: String, from: String, to: String
        var title: String?
        var curveX: Double?, curveY: Double?
        var trashed: Int64?
    }

    private struct ExpectedPath: Decodable {
        var id: String
        var startX: Double, startY: Double, controlX: Double, controlY: Double, endX: Double, endY: Double, midX: Double, midY: Double
        var title: String, color: String, width: Int, dashed: Bool, startMarker: String, endMarker: String
    }

    private struct LinkFixtures: Decodable {
        struct Spec: Decodable {
            var markers: [String]
            var minWidth: Int, maxWidth: Int, defaultWidth: Int
            var textColor: String
            var hitTolerance: Double
            var hitSteps: Int
        }
        struct Hit: Decodable { var x: Double; var y: Double; var expected: String? }
        struct Case: Decodable {
            var name: String, title: String
            var nodes: [Input]
            var links: [LinkInput]
            var expected: [ExpectedPath]
            var hits: [Hit]
        }
        struct Curve: Decodable { var x: Double?; var y: Double?; var expected: [Double] }
        var spec: Spec
        var paths: [Case]
        var curves: [Curve]
    }

    private struct LinkFile: Decodable { var connections: LinkFixtures }

    private func linkFixtures() throws -> LinkFixtures {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "mindmap-fixtures", withExtension: "json"))
        return try JSONDecoder().decode(LinkFile.self, from: Data(contentsOf: url)).connections
    }

    private func link(_ input: LinkInput) -> MindMap.Connection {
        var next = MindMap.newConnection(board: "B", from: input.from, to: input.to, now: 1, id: input.id)
        next.title = input.title ?? ""
        next.curveX = input.curveX ?? 0
        next.curveY = input.curveY ?? 0
        next.trashed = input.trashed ?? 0
        return next
    }

    func testConnectionConstantsMatchTheWeb() throws {
        let spec = try linkFixtures().spec
        XCTAssertEqual(MindMap.linkMarkers, spec.markers)
        XCTAssertEqual(MindMap.linkWidths, spec.minWidth...spec.maxWidth)
        XCTAssertEqual(MindMap.defaultLinkWidth, spec.defaultWidth)
        XCTAssertEqual(MindMap.textLinkColor, spec.textColor)
        XCTAssertEqual(MindMap.linkHitTolerance, spec.hitTolerance)
        XCTAssertEqual(MindMap.linkHitSteps, spec.hitSteps)
    }

    func testConnectionPathsAndHitsMatchTheWeb() throws {
        for c in try linkFixtures().paths {
            let layout = MindMap.layoutMap(title: c.title, nodes: c.nodes.map(node))
            let paths = MindMap.linkPaths(layout, connections: c.links.map(link))
            XCTAssertEqual(paths.map(\.id), c.expected.map(\.id), c.name)
            for (path, want) in zip(paths, c.expected) {
                let got = [path.startX, path.startY, path.controlX, path.controlY, path.endX, path.endY, path.midX, path.midY]
                let expected = [want.startX, want.startY, want.controlX, want.controlY, want.endX, want.endY, want.midX, want.midY]
                for (a, b) in zip(got, expected) { XCTAssertEqual(a, b, accuracy: 1e-9, "\(c.name) \(path.id)") }
                XCTAssertEqual(path.title, want.title)
                XCTAssertEqual(path.color, want.color)
                XCTAssertEqual(path.width, want.width)
                XCTAssertEqual(path.dashed, want.dashed)
                XCTAssertEqual(path.startMarker, want.startMarker)
                XCTAssertEqual(path.endMarker, want.endMarker)
            }
            for hit in c.hits { XCTAssertEqual(MindMap.linkHit(paths, x: hit.x, y: hit.y), hit.expected, "\(c.name) \(hit.x),\(hit.y)") }
            let bounds = MindMap.bounds(layout, with: paths)
            for path in paths {
                XCTAssertTrue(bounds.minY <= path.midY && path.midY <= bounds.maxY && bounds.minX <= path.midX && path.midX <= bounds.maxX)
            }
        }
    }

    func testBendingRoundsToWholePointsLikeTheWeb() throws {
        let base = MindMap.newConnection(board: "b", from: "A", to: "B", now: 1, id: "L")
        for c in try linkFixtures().curves {
            let bent = MindMap.curved(base, x: c.x ?? .nan, y: c.y ?? .nan, now: 2)
            XCTAssertEqual([bent?.curveX ?? 0, bent?.curveY ?? 0], c.expected)
        }
        XCTAssertNil(MindMap.curved(base, x: 0.2, y: -0.4, now: 2))
    }

    func testAConnectionNeedsTwoLiveNodesThatAreNotParentAndChild() {
        let all = [make("A", "", "a0"), make("B", "", "a1"), make("A1", "A", "a0"), MindMap.trashed(make("G", "", "a2"), now: 3)]
        XCTAssertTrue(MindMap.canConnect("A1", to: "B", nodes: all, connections: []))
        XCTAssertTrue(MindMap.canConnect("A", to: "B", nodes: all, connections: []))
        XCTAssertFalse(MindMap.canConnect("A", to: "A1", nodes: all, connections: []))
        XCTAssertFalse(MindMap.canConnect("A1", to: "A", nodes: all, connections: []))
        XCTAssertFalse(MindMap.canConnect(MindMap.rootID, to: "A", nodes: all, connections: []))
        XCTAssertTrue(MindMap.canConnect(MindMap.rootID, to: "A1", nodes: all, connections: []))
        XCTAssertFalse(MindMap.canConnect("A", to: "A", nodes: all, connections: []))
        XCTAssertFalse(MindMap.canConnect("A", to: "G", nodes: all, connections: []))
        XCTAssertFalse(MindMap.canConnect("A", to: "missing", nodes: all, connections: []))
        let existing = MindMap.newConnection(board: "b", from: "A1", to: "B", now: 1)
        XCTAssertFalse(MindMap.canConnect("B", to: "A1", nodes: all, connections: [existing]))
        XCTAssertTrue(MindMap.canConnect("B", to: "A1", nodes: all, connections: [MindMap.trashedLink(existing, now: 2)]))
    }

    func testEditingAConnectionBumpsItAndSendsOnlyTheChangedGroup() throws {
        let line = MindMap.newConnection(board: "abc", from: "A", to: "B", now: 1, id: "L")
        XCTAssertEqual(line.board, "ABC")
        XCTAssertEqual(line.endMarker, "arrow")
        XCTAssertEqual(line.startMarker, "none")
        XCTAssertTrue(line.dashed)
        XCTAssertEqual(MindMap.changedLinkFields(nil, line), Set(MindMap.ConnectionField.allCases))

        let titled = try XCTUnwrap(MindMap.retitled(line, title: "  depends on ", now: 2))
        XCTAssertEqual(titled.title, "depends on")
        XCTAssertEqual(titled.rev, 2)
        XCTAssertEqual(MindMap.changedLinkFields(line, titled), [.title])
        XCTAssertNil(MindMap.retitled(titled, title: "depends on", now: 3))

        let styled = try XCTUnwrap(MindMap.restyled(titled, startMarker: "dot", endMarker: "bogus", width: 40, dashed: false, color: "#e8590c", now: 4))
        XCTAssertEqual(styled.startMarker, "dot")
        XCTAssertEqual(styled.endMarker, "arrow")
        XCTAssertEqual(styled.width, 6)
        XCTAssertFalse(styled.dashed)
        XCTAssertEqual(styled.color, "#E8590C")
        XCTAssertEqual(MindMap.changedLinkFields(titled, styled), [.style])
        XCTAssertEqual(MindMap.restyled(styled, color: "text", now: 5)?.color, "text")
        XCTAssertNil(MindMap.restyled(styled, dashed: false, now: 5))

        let bent = try XCTUnwrap(MindMap.curved(styled, x: 30, y: -12, now: 6))
        var server = line
        server.title = "from elsewhere"
        server.rev = 9
        let merged = MindMap.mergeLink(server: server, local: bent, dirty: [.curve])
        XCTAssertEqual(merged.title, "from elsewhere")
        XCTAssertEqual([merged.curveX, merged.curveY], [30, -12])
        XCTAssertEqual(merged.rev, 9)
        XCTAssertEqual(MindMap.mergeLink(server: server, local: bent, dirty: []), server)

        let gone = MindMap.trashedLink(line, now: 10)
        XCTAssertEqual(MindMap.expiredLinks([gone, line], now: 10 + MindMap.trashRetention), [])
        XCTAssertEqual(MindMap.expiredLinks([gone, line], now: 11 + MindMap.trashRetention).map(\.id), ["L"])
    }

    func testDeletingANodeTrashesItsConnectionsAndOneUndoBringsBothBack() throws {
        let all = [make("A", "", "a0"), make("B", "", "a1"), make("A1", "A", "a0")]
        let toB = MindMap.newConnection(board: "b", from: "A1", to: "B", now: 1, id: "L1")
        let toRoot = MindMap.newConnection(board: "b", from: MindMap.rootID, to: "A1", now: 1, id: "L2")
        let other = MindMap.newConnection(board: "b", from: "A", to: "B", now: 1, id: "L3")
        let links = [toB, toRoot, other]

        let removed = MindMap.trashedSubtree(of: "A", in: all, now: 5)
        let ids = Set(removed.map(\.id))
        let cascaded = MindMap.trashedLinks(touching: ids, in: links, now: 5)
        XCTAssertEqual(Set(cascaded.map(\.id)), ["L1", "L2", "L3"])
        XCTAssertTrue(cascaded.allSatisfy { $0.trashed == 5 })
        XCTAssertEqual(MindMap.trashedLinks(touching: ["A1"], in: links, now: 5).map(\.id).sorted(), ["L1", "L2"])

        var history = MindMap.History()
        history.push(MindMap.UndoEntry(before: all.filter { ids.contains($0.id) }, after: removed, selectBefore: "A", selectAfter: "B",
                                       linksBefore: links, linksAfter: cascaded))
        let undo = try XCTUnwrap(history.popUndo())
        XCTAssertEqual(undo.linksBefore, links)
        XCTAssertTrue(undo.linksBefore.allSatisfy { $0.trashed == 0 })
        XCTAssertEqual(try XCTUnwrap(history.popRedo()).linksAfter, cascaded)
    }

    func testAConnectionRoundTripsThroughTheDeviceCache() throws {
        var line = MindMap.newConnection(board: "b", from: "A", to: MindMap.rootID, now: 7, id: "L")
        line.title = "why"
        line.curveY = 40
        let data = try JSONEncoder().encode([line])
        XCTAssertEqual(try JSONDecoder().decode([MindMap.Connection].self, from: data), [line])
    }

    func testAMapWithoutConnectionsDrawsAndExportsAsBefore() throws {
        let all = [make("A", "", "a0"), make("A1", "A", "a0")]
        let layout = MindMap.layoutMap(title: "Map", nodes: all)
        XCTAssertEqual(MindMap.linkPaths(layout, connections: []), [])
        XCTAssertEqual(MindMap.bounds(layout, with: []), layout.bounds)
        XCTAssertNil(MindMap.linkHit([], x: 0, y: 0))
    }
}

private extension MindMap.Node {
    func renamedForTest(_ title: String, modified: Int64) -> MindMap.Node {
        var copy = self
        copy.title = title
        copy.modified = modified
        return copy
    }
}
