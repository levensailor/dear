import XCTest

final class KanbanModelTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Dock: Decodable { var arm: Double; var disarm: Double }
        struct Between: Decodable { var a: String?; var b: String?; var key: String }
        struct Many: Decodable { var a: String?; var b: String?; var n: Int; var keys: [String] }
        struct Body: Decodable { var input: String; var canonical: String }
        struct Merge: Decodable { var local: String; var remote: String; var merged: String }
        struct Escape: Decodable { var input: String; var json: String }
        struct Selection: Decodable { var text: String; var titles: [String] }
        struct Link: Decodable { var title: String; var text: String }
        struct SelectionRanks: Decodable { var after: String?; var titles: [String]; var ranks: [String] }
        var dock: Dock
        var keyBetween: [Between]
        var nKeysBetween: [Many]
        var rankFallback: [Between]
        var bodies: [Body]
        var merges: [Merge]
        var strings: [Escape]
        var selections: [Selection]
        var sourceLinks: [Link]
        var selectionRanks: [SelectionRanks]
    }

    func testSelectionBecomesCardsLikeTheWeb() throws {
        let f = try fixtures()
        for c in f.selections {
            XCTAssertEqual(Kanban.selectionTitles(c.text), c.titles, c.text)
        }
        for c in f.sourceLinks {
            XCTAssertEqual(Kanban.sourceLink(c.title), c.text, c.title)
        }
        for c in f.selectionRanks {
            let cards = Kanban.selectionCards(board: "B", lane: "L", after: c.after, titles: c.titles, text: "From [[Note]]", now: 5)
            XCTAssertEqual(cards.map(\.rank), c.ranks)
            XCTAssertEqual(cards.map(\.title), c.titles)
            XCTAssertTrue(cards.allSatisfy { $0.text == "From [[Note]]" && $0.board == "B" && $0.lane == "L" && $0.rev == 1 })
        }
    }

    private func fixtures() throws -> Fixtures {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "kanban-fixtures", withExtension: "json"))
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }

    func testKeysMatchTheWeb() throws {
        let f = try fixtures()
        for c in f.keyBetween {
            XCTAssertEqual(try FractionalIndex.keyBetween(c.a, c.b), c.key, "between \(c.a ?? "nil") and \(c.b ?? "nil")")
        }
        for c in f.nKeysBetween {
            XCTAssertEqual(try FractionalIndex.keysBetween(c.a, c.b, count: c.n), c.keys, "\(c.n) between \(c.a ?? "nil") and \(c.b ?? "nil")")
        }
        for c in f.rankFallback {
            XCTAssertEqual(Kanban.rankBetween(c.a, c.b), c.key, "fallback between \(c.a ?? "nil") and \(c.b ?? "nil")")
        }
    }

    func testStringsEscapeLikeJSONStringify() throws {
        for c in try fixtures().strings {
            XCTAssertEqual(Kanban.jsonString(c.input), c.json)
        }
    }

    func testBoardNotesAreTheSameBytesAsTheWeb() throws {
        let f = try fixtures()
        for c in f.bodies {
            let doc = try XCTUnwrap(Kanban.parse(c.input), c.input)
            XCTAssertEqual(Kanban.body(doc), c.canonical)
            XCTAssertEqual(Kanban.body(try XCTUnwrap(Kanban.parse(c.canonical))), c.canonical, "canonical text reads back unchanged")
        }
        for c in f.merges {
            XCTAssertEqual(Kanban.mergeBodies(c.local, c.remote), c.merged)
        }
    }

    func testDockThresholdsMatchTheWeb() throws {
        let f = try fixtures()
        XCTAssertEqual(Double(Kanban.dockArm), f.dock.arm)
        XCTAssertEqual(Double(Kanban.dockDisarm), f.dock.disarm)
    }

    func testAMoveChangesOnlyTheMovedCard() throws {
        let doc = Kanban.fresh(name: "Work", laneID: "L1")
        let a = Kanban.newCard(board: "B", lane: "L1", after: nil, now: 1, id: "A")
        let b = Kanban.newCard(board: "B", lane: "L1", after: a.rank, now: 1, id: "B")
        let c = Kanban.newCard(board: "B", lane: "L1", after: b.rank, now: 1, id: "C")
        let moved = try XCTUnwrap(Kanban.move(doc, [a, b, c], card: "C", to: "L1", index: 0, now: 2))
        XCTAssertTrue(Kanban.less(moved.rank, a.rank))
        XCTAssertEqual(moved.rev, 2)
        XCTAssertEqual(Kanban.sorted([a, b, moved]).map(\.id), ["C", "A", "B"])
        XCTAssertNil(Kanban.move(doc, [a, b, c], card: "A", to: "L1", index: 0, now: 2), "dropping a card where it is writes nothing")
    }

    func testARemoteRenameAndALocalMoveBothSurvive() {
        let base = Kanban.Card(id: "A", board: "B", lane: "L1", rank: "a0", title: "task", text: "", rev: 1, trashed: 0, modified: 1)
        var local = base
        local.lane = "L2"; local.rank = "a1"; local.rev = 2
        var server = base
        server.title = "renamed"; server.rev = 2
        let merged = Kanban.merge(server: server, local: local, dirty: [.placement])
        XCTAssertEqual(merged.lane, "L2")
        XCTAssertEqual(merged.title, "renamed")
        XCTAssertEqual(Kanban.merge(server: server, local: local, dirty: []), server)
    }

    func testImportingAnOldBoardTwiceChangesNothing() throws {
        let f = try fixtures()
        let doc = try XCTUnwrap(Kanban.parse(f.bodies[0].input))
        let stale = Kanban.Card(id: "GONE", board: "B", lane: "L1", rank: "", title: "old", text: "", rev: 2, trashed: 0, modified: 1)
        let first = try XCTUnwrap(Kanban.importLegacy(doc, board: "B", known: ["GONE": stale], now: 5))
        XCTAssertEqual(Set(first.cards.map(\.id)), ["C1", "C2", "GONE"])
        XCTAssertNotEqual(first.cards.first { $0.id == "GONE" }?.trashed, 0, "a tombstone keeps a deleted card deleted")
        XCTAssertTrue(first.doc.cards.isEmpty)
        let known = Dictionary(uniqueKeysWithValues: first.cards.map { ($0.id, $0) })
        XCTAssertNil(Kanban.importLegacy(first.doc, board: "B", known: known, now: 6))
    }

    func testEveryClientPicksTheSameBoardWhenAFolderHasTwo() {
        XCTAssertEqual(Kanban.primaryBoardID(["B756", "EA53"], preferred: "ea53"), "EA53")
        XCTAssertEqual(Kanban.primaryBoardID(["EA53", "B756"], preferred: nil), "B756")
        XCTAssertNil(Kanban.primaryBoardID([], preferred: "EA53"))
    }

    func testCardsOfAnExtraBoardMoveAfterThePrimaryCards() {
        var primary = Kanban.fresh(name: "Kanban", laneID: "TODO")
        primary = Kanban.addLane(primary, id: "LANE")
        var copy = Kanban.fresh(name: "Kanban (conflict copy)", laneID: "TODO")
        copy.lanes.append(Kanban.Lane(id: "DONE", name: "Done", rank: "a1", rev: 2))
        let merged = Kanban.merge(primary, copy)
        XCTAssertEqual(Set(merged.lanes.map(\.id)), ["TODO", "LANE", "DONE"])
        XCTAssertEqual(merged.name, "Kanban")
        let keep = Kanban.Card(id: "KEEP", board: "BOARD", lane: "TODO", rank: "a0", title: "task", text: "", rev: 1, trashed: 0, modified: 1)
        let move = Kanban.Card(id: "MOVE", board: "COPY", lane: "TODO", rank: "a0", title: "task", text: "", rev: 1, trashed: 0, modified: 1)
        let moved = Kanban.rehome(merged, primary: "BOARD", moving: [move], staying: [keep], now: 9)
        XCTAssertEqual(moved.first?.board, "BOARD")
        XCTAssertEqual(moved.first?.rev, 2)
        XCTAssertTrue(Kanban.less(keep.rank, moved.first?.rank ?? ""))
        XCTAssertEqual(Kanban.changedFields(move, moved[0]), [.placement])
    }

    func testBoardNotesAreNotListedAsNotes() {
        XCTAssertTrue(Kanban.looksLikeBoard(Kanban.body(Kanban.fresh(name: "Work"))))
        XCTAssertFalse(Kanban.looksLikeBoard("# Groceries\n\n- eggs"))
    }

    func testAnUnrankedRecordGoesLastOrStaysDeleted() throws {
        var doc = Kanban.fresh(name: "Work", laneID: "L1")
        doc.deleted = [Kanban.Tomb(id: "OLD", rev: 3)]
        let kept = Kanban.newCard(board: "B", lane: "L1", after: nil, now: 1, id: "KEPT")
        let fresh = Kanban.Card(id: "NEW", board: "B", lane: "L1", rank: "", title: "from an old Mac", text: "", rev: 1, trashed: 0, modified: 1)
        let settled = try XCTUnwrap(Kanban.settleUnranked(doc, fresh, among: [kept, fresh], now: 2))
        XCTAssertTrue(Kanban.less(kept.rank, settled.rank))
        let old = Kanban.Card(id: "OLD", board: "B", lane: "L1", rank: "", title: "deleted", text: "", rev: 2, trashed: 0, modified: 1)
        XCTAssertNotEqual(Kanban.settleUnranked(doc, old, among: [old], now: 2)?.trashed, 0)
    }
}
