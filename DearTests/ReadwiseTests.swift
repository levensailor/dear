import XCTest

final class ReadwiseTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Body: Decodable { var name: String; var book: ReadwiseModel.Book; var body: String }
        struct Merge: Decodable { var name: String; var existing: String; var book: Int; var body: String }
        var bodies: [Body]
        var merges: [Merge]
    }

    private func fixtures() throws -> Fixtures {
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(bundle.url(forResource: "readwise-fixtures", withExtension: "json"))
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }

    func testBodiesMatchTheWeb() throws {
        for row in try fixtures().bodies {
            XCTAssertEqual(ReadwiseModel.body(row.book), row.body, row.name)
            XCTAssertEqual(ReadwiseModel.readwiseID(row.body), row.book.userBookID, row.name)
        }
    }

    func testMergeKeepsMyNotes() throws {
        let f = try fixtures()
        for row in f.merges {
            XCTAssertEqual(ReadwiseModel.merge(row.existing, f.bodies[row.book].book), row.body, row.name)
        }
    }

    func testMergeIsStable() throws {
        let f = try fixtures()
        for row in f.merges {
            let book = f.bodies[row.book].book
            let once = ReadwiseModel.merge(row.existing, book)
            XCTAssertEqual(ReadwiseModel.merge(once, book), once, row.name)
        }
    }

    func testNoteIDsPreventDuplicates() {
        let id = ReadwiseModel.noteID(123)
        XCTAssertEqual(id, ReadwiseModel.noteID(123))
        XCTAssertEqual(id, Kanban.noteID(kind: "readwise", folder: "123"))
        XCTAssertNotEqual(id, ReadwiseModel.noteID(124))
        XCTAssertNotEqual(id, Kanban.noteID(kind: "kanban", folder: "123"))
        XCTAssertEqual(id.uuidString.split(separator: "-")[2].first, "5")
    }

    func testPageAcceptsANumericCursorAndSkipsBadItems() throws {
        let json = #"{"count":2,"nextPageCursor":98765,"results":[{"user_book_id":1,"title":"A","highlights":[{"id":5,"text":"x","location":"bad"}]},{"title":"no id"}]}"#
        let page = try JSONDecoder().decode(ReadwiseModel.Page.self, from: Data(json.utf8))
        XCTAssertEqual(page.nextPageCursor, "98765")
        XCTAssertEqual(page.results.map(\.userBookID), [1])
        XCTAssertEqual(page.results.first?.highlights?.first?.location, nil)
        let last = try JSONDecoder().decode(ReadwiseModel.Page.self, from: Data(#"{"results":[],"nextPageCursor":null}"#.utf8))
        XCTAssertEqual(last.nextPageCursor, "")
    }

    func testJoinMergesHighlightsSplitAcrossPages() {
        let first = ReadwiseModel.Book(userBookID: 9, title: "T", highlights: [ReadwiseModel.Highlight(id: 1, text: "one", location: 1)])
        let second = ReadwiseModel.Book(userBookID: 9, title: "T", highlights: [ReadwiseModel.Highlight(id: 2, text: "two", location: 2)])
        XCTAssertEqual(ReadwiseModel.join(first, second).highlights?.map(\.id), [1, 2])
    }

    func testExportURL() {
        XCTAssertEqual(ReadwiseModel.exportURL(ReadwiseModel.Query()).absoluteString, "https://readwise.io/api/v2/export/")
        let url = ReadwiseModel.exportURL(ReadwiseModel.Query(pageCursor: "c1", updatedAfter: "2026-01-01T00:00:00Z", ids: [1, 2], includeDeleted: true))
        XCTAssertEqual(url.absoluteString, "https://readwise.io/api/v2/export/?updatedAfter=2026-01-01T00:00:00Z&ids=1,2&includeDeleted=true&pageCursor=c1")
    }
}
