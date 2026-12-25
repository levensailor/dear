import XCTest

final class TopTenPairwiseTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Cap: Decodable { var n: Int; var max: Int }
        struct Action: Decodable { var type: String; var side: String? }
        struct Step: Decodable {
            var action: Action
            var left: String?
            var right: String?
            var comparison: Int
            var maxComparisons: Int
        }
        struct Case: Decodable {
            var name: String
            var ranked: [String]?
            var item: String?
            var items: [String]?
            var mode: String?
            var steps: [Step]
            var result: [String]
            var done: Bool
            var stopped: Bool
            var skippedItem: Bool
            var comparison: Int
        }
        var insertMax: [Cap]
        var rerankMax: [Cap]
        var insert: [Case]
        var rerank: [Case]
        var skip: [Case]
        var undo: [Case]
        var tooClose: [Case]
        var stopEarly: [Case]
    }

    private func fixtures() throws -> Fixtures {
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(
            bundle.url(forResource: "topten-pairwise-fixtures", withExtension: "json")
            ?? bundle.url(forResource: "topten-pairwise-fixtures", withExtension: "json", subdirectory: "shared")
        )
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }

    private func session(for row: Fixtures.Case, fallback: String) -> PairwiseSession {
        let mode = row.mode ?? fallback
        if mode == "insert" { return PairwiseSession.insert(ranked: row.ranked ?? [], item: row.item ?? "") }
        return PairwiseSession.rerank(row.items ?? [])
    }

    private func action(_ row: Fixtures.Action) -> PairwiseAction {
        switch row.type {
        case "choose": return .choose(row.side == "right" ? .right : .left)
        case "skip": return .skip
        case "undo": return .undo
        case "tooClose": return .tooClose
        default: return .stop
        }
    }

    private func replay(_ row: Fixtures.Case, fallback: String) {
        let session = session(for: row, fallback: fallback)
        for step in row.steps {
            let before = session.view()
            XCTAssertEqual(before.left, step.left, row.name)
            XCTAssertEqual(before.right, step.right, row.name)
            XCTAssertEqual(before.comparison, step.comparison, row.name)
            XCTAssertEqual(before.maxComparisons, step.maxComparisons, row.name)
            _ = applyPairwiseActions(session, [action(step.action)])
        }
        let end = session.view()
        XCTAssertEqual(end.ranked, row.result, row.name)
        XCTAssertEqual(end.done, row.done, row.name)
        XCTAssertEqual(end.stopped, row.stopped, row.name)
        XCTAssertEqual(end.skippedItem, row.skippedItem, row.name)
        XCTAssertEqual(end.comparison, row.comparison, row.name)
    }

    func testComparisonCapsMatchTheSharedFixtures() throws {
        let shared = try fixtures()
        for row in shared.insertMax { XCTAssertEqual(TopTenPairwise.insertMaxComparisons(row.n), row.max) }
        for row in shared.rerankMax { XCTAssertEqual(TopTenPairwise.rerankMaxComparisons(row.n), row.max) }
        XCTAssertEqual(TopTenPairwise.insertMaxComparisons(9), 4)
        XCTAssertEqual(TopTenPairwise.rerankMaxComparisons(10), 25)
    }

    func testBinaryInsertionMatchesTheSharedFixtures() throws {
        for row in try fixtures().insert { replay(row, fallback: "insert") }
    }

    func testMergeSortRerankMatchesTheSharedFixtures() throws {
        for row in try fixtures().rerank { replay(row, fallback: "rerank") }
    }

    func testSkipUndoTooCloseAndStoppingEarlyMatchTheSharedFixtures() throws {
        let shared = try fixtures()
        for row in shared.skip { replay(row, fallback: row.mode ?? "insert") }
        for row in shared.undo { replay(row, fallback: row.mode ?? "insert") }
        for row in shared.tooClose { replay(row, fallback: row.mode ?? "insert") }
        for row in shared.stopEarly { replay(row, fallback: row.mode ?? "rerank") }
    }

    func testPaddingAndMovesKeepTenSlots() {
        XCTAssertEqual(TopTenPairwise.pad(["Alien", "Aliens"]), ["Alien", "Aliens", "", "", "", "", "", "", "", ""])
        XCTAssertEqual(TopTenPairwise.move(["A", "B", "C"], from: 2, to: 0), ["C", "A", "B"])
        XCTAssertEqual(TopTen.replacing(TopTen.body(topic: "Albums"), topic: "Albums", entries: ["Kind of Blue", "Abbey Road"]), TopTen.body(topic: "Albums", entries: ["Kind of Blue", "Abbey Road"]))
    }
}
