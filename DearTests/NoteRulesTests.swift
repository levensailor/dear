import XCTest

final class NoteRulesTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Reserved: Decodable { var name: String; var reserved: Bool }
        struct Folder: Decodable { var input: String; var name: String? }
        struct File: Decodable { var title: String; var base: String }
        struct Trash: Decodable { var path: String; var trashed: Bool }
        struct Copy: Decodable { var body: String; var copy: String }
        struct Owned: Decodable { var path: String; var body: String; var owned: [String]; var integration: Bool }
        var reservedFolders: [Reserved]
        var folderNames: [Folder]
        var fileNames: [File]
        var trashPaths: [Trash]
        var conflictCopies: [Copy]
        var integrationOwned: [Owned]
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

    func testIntegrationNotesMatchTheWeb() throws {
        for row in try fixtures().integrationOwned {
            let note = Note(path: row.path, body: row.body, modified: Date())
            XCTAssertEqual(NotePaths.isIntegrationOwned(note, owned: Set(row.owned)), row.integration, "\(row.path) \(row.owned)")
        }
    }

    /// All Notes, Pinned, Untagged, Todo, and tags count only notes no integration owns.
    func testSkillsAndIntegrationNotesStayOutOfGeneralViews() {
        let owned: Set<String> = ["Readwise"]
        let library = [
            Note(path: "Skills/review/SKILL.md", body: "# review\n\n#agents\n- [ ] check", modified: Date()),
            Note(path: "Skills 2/deploy/SKILL.md", body: "# deploy", modified: Date()),
            Note(path: "Gifts/Mom.md", body: "# Mom\n\n#shared\n- [ ] wrap", modified: Date()),
            Note(path: "Readwise/Book.md", body: "# Book\n\n#shared\n- [ ] reread", modified: Date()),
            Note(path: "Top 10/Movies.md", body: "# Movies\n\n#shared", modified: Date()),
            Note(path: "Songs/Opener.md", body: "# Opener", modified: Date()),
            Note(path: "Sprint/Sprint.md", body: "# Sprint\n\n<!-- dear-kanban2 {} -->", modified: Date()),
            Note(path: "Ideas/Ideas.md", body: "# Ideas\n\n<!-- dear-mindmap {} -->", modified: Date()),
            Note(path: "Recipes/Pasta.md", body: "# Pasta\n\n#shared\n- [ ] boil", modified: Date()),
            Note(path: "Groceries.md", body: "# Groceries", modified: Date()),
        ]
        let general = library.filter { !NotePaths.isIntegrationOwned($0, owned: owned) }
        XCTAssertEqual(general.map(\.path), ["Recipes/Pasta.md", "Groceries.md"])
        XCTAssertEqual(general.filter(\.hasOpenTodo).map(\.path), ["Recipes/Pasta.md"])
        XCTAssertEqual(general.filter { $0.tags.isEmpty }.map(\.path), ["Groceries.md"])
        XCTAssertEqual(Set(general.flatMap(\.tags)), ["shared"])
        XCTAssertTrue(library.filter { $0.folder.hasPrefix("Skills") }.allSatisfy { NotePaths.isIntegrationOwned($0, owned: []) })
    }

    /// Lists read these for every note, so `Note` keeps them ready. They have to follow each move and edit.
    func testFolderAndBoardFlagsFollowTheNote() {
        var note = Note(path: "Recipes/Italian/Pasta.md", body: "# Pasta", modified: Date())
        XCTAssertEqual(note.folder, "Recipes/Italian")
        XCTAssertFalse(note.isFolderMarker)
        XCTAssertFalse(note.holdsBoard)

        note.path = "Pasta.md"
        XCTAssertEqual(note.folder, "")
        note.path = "Bookmarks/Reading/_FOLDER.md"
        XCTAssertEqual(note.folder, "Bookmarks/Reading")
        XCTAssertTrue(note.isFolderMarker)
        note.path = "Bookmarks/Reading/Article.md"
        XCTAssertFalse(note.isFolderMarker)

        note.body = "# Sprint\n\n<!-- dear-kanban2 {} -->"
        XCTAssertTrue(note.holdsBoard)
        note.body = "# Ideas\n\n<!-- dear-mindmap {} -->"
        XCTAssertTrue(note.holdsBoard)
        note.body = "# Ideas"
        XCTAssertFalse(note.holdsBoard)
    }

    func testLongNamesStopAtSixtyCharacters() {
        let long = String(repeating: "x", count: 58) + "  . yz"
        XCTAssertEqual(NotePaths.folderName(long), String(repeating: "x", count: 58))
        XCTAssertEqual(NotePaths.fileBase(long), String(repeating: "x", count: 58))
        XCTAssertEqual(NotePaths.fileBase(String(repeating: "a", count: 80)), String(repeating: "a", count: 60))
    }
}
