import XCTest

final class TitlesIndexTests: XCTestCase {
    private func source(_ path: String, title: String, kind: String = "note", at seconds: TimeInterval) -> TitlesIndex.Source {
        let folder = (path as NSString).deletingLastPathComponent
        return TitlesIndex.Source(id: UUID(), path: path, title: title, folder: folder == "." ? "" : folder, kind: kind,
                                  modified: Date(timeIntervalSince1970: seconds))
    }

    func testTrashIsLeftOutAndNewestComesFirst() {
        let sources = [
            source("Inbox.md", title: "Inbox", at: 100),
            source("_Trash/Old.md", title: "Old", at: 300),
            source("_Trash/Deep/Older.md", title: "Older", at: 400),
            source("Home/Board.md", title: "Home", kind: "kanban", at: 200),
            source("Notes/_Trash ideas.md", title: "_Trash ideas", at: 50),
        ]
        let entries = TitlesIndex.entries(sources)
        XCTAssertEqual(entries.map(\.title), ["Home", "Inbox", "_Trash ideas"])
        XCTAssertEqual(entries.first?.kind, "kanban")
        XCTAssertEqual(entries.first?.folder, "Home")
    }

    func testGiftNotesStayOutOfTheLauncherIndex() {
        let sources = [
            source("Gifts/Lego.md", title: "Lego", kind: "gift", at: 300),
            source("Gifts/_gifts.md", title: "_gifts", kind: "gift", at: 200),
            source("Gifts 2/Archive/Scarf.md", title: "Scarf", kind: "gift", at: 250),
            source("Gift ideas/Kite.md", title: "Kite", at: 100),
        ]
        XCTAssertEqual(TitlesIndex.entries(sources).map(\.title), ["Kite"])
    }

    func testFileHoldsOnlyTheContractFieldsAndNoText() throws {
        let entries = TitlesIndex.entries([source("Work/Plan.md", title: "Plan", at: 1_766_000_000)])
        let data = try XCTUnwrap(TitlesIndex.encode(entries))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["version", "notes"])
        XCTAssertEqual(json["version"] as? Int, 1)
        let note = try XCTUnwrap((json["notes"] as? [[String: Any]])?.first)
        XCTAssertEqual(Set(note.keys), ["id", "title", "folder", "kind", "updatedAt"])
        XCTAssertEqual(note["updatedAt"] as? String, "2025-12-17T19:33:20Z")
        XCTAssertEqual(TitlesIndex.decode(data)?.notes, entries)
    }

    func testSameLibraryWritesTheSameBytes() {
        let a = source("A.md", title: "A", at: 10), b = source("B.md", title: "B", at: 10)
        XCTAssertEqual(TitlesIndex.encode(TitlesIndex.entries([a, b])), TitlesIndex.encode(TitlesIndex.entries([b, a])))
    }
}
