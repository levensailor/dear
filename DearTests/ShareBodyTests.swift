import XCTest

final class ShareBodyTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Note: Decodable {
            var name: String
            var body: String
            var shared: String
        }
        var notes: [Note]
    }

    func testShareLinkLeavesFrontMatterPhotosOutLikeTheWeb() throws {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "share-fixtures", withExtension: "json"))
        let fixtures = try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
        XCTAssertFalse(fixtures.notes.isEmpty)
        for note in fixtures.notes {
            XCTAssertEqual(FrontMatter.shareBody(note.body), note.shared, note.name)
        }
    }
}
