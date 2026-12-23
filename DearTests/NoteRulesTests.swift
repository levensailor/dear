import XCTest

final class NoteRulesTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Reserved: Decodable { var name: String; var reserved: Bool }
        struct Folder: Decodable { var input: String; var name: String? }
        struct File: Decodable { var title: String; var base: String }
        struct Trash: Decodable { var path: String; var trashed: Bool }
        struct Copy: Decodable { var body: String; var copy: String }
        var reservedFolders: [Reserved]
        var folderNames: [Folder]
        var fileNames: [File]
        var trashPaths: [Trash]
        var conflictCopies: [Copy]
    }

    private func fixtures() throws -> Fixtures {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "note-fixtures", withExtension: "json"))
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }

    func testReservedFoldersMatchTheWeb() throws {
        for row in try fixtures().reservedFolders {
            XCTAssertEqual(NotePaths.isReservedFolder(row.name), row.reserved, row.name)
        }
    }

    func testFolderNamesMatchTheWeb() throws {
        for row in try fixtures().folderNames {
            XCTAssertEqual(NotePaths.folderName(row.input), row.name, row.input)
        }
    }

    func testFileNamesMatchTheWeb() throws {
        for row in try fixtures().fileNames {
            XCTAssertEqual(NotePaths.fileBase(row.title), row.base, row.title)
        }
    }

    func testTrashPathsMatchTheWeb() throws {
        for row in try fixtures().trashPaths {
            XCTAssertEqual(NotePaths.isTrashed(row.path), row.trashed, row.path)
        }
        XCTAssertTrue(NotePaths.isReservedFolder(NotePaths.trashFolder))
    }

    func testConflictCopiesMatchTheWeb() throws {
        for row in try fixtures().conflictCopies {
            XCTAssertEqual(Conflict.copyBody(row.body), row.copy, row.body)
        }
    }

    func testLongNamesStopAtSixtyCharacters() {
        let long = String(repeating: "x", count: 58) + "  . yz"
        XCTAssertEqual(NotePaths.folderName(long), String(repeating: "x", count: 58))
        XCTAssertEqual(NotePaths.fileBase(long), String(repeating: "x", count: 58))
        XCTAssertEqual(NotePaths.fileBase(String(repeating: "a", count: 80)), String(repeating: "a", count: 60))
    }
}
