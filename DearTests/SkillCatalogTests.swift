import CryptoKit
import XCTest

@MainActor
private final class EmptyLibrary: NoteLibrary {
    func search(_ query: String, folder: String?, tag: String?, includeBoards: Bool, limit: Int) -> [LibraryNote] { [] }
    func folders() -> [FolderCount] { [] }
    func note(id: UUID) -> LibraryNote? { nil }
    func note(titled title: String) -> LibraryNote? { nil }
    func body(_ id: UUID) -> String? { nil }
    func editProblem(_ id: UUID) -> String? { nil }
    func create(title: String, body: String, folder: String) -> UUID? { nil }
    func save(_ id: UUID, body: String) -> Bool { false }
}

@MainActor
final class SkillCatalogTests: XCTestCase {
    private var base: URL!
    private var root: URL!

    private let alpha = """
        ---
        name: alpha
        description: >
          Plans a release
          from the changelog.
        icon: rocket
        metadata:
          author: ""
          version: "1.0.0"
          tags: [ship, "release notes"]
        allowed-tools:
          - Read
          - Grep
        draft: false
        ---

        # Alpha

        Read `references/guide.md` first.
        """

    override func setUp() async throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        root = base.appendingPathComponent("skills", isDirectory: true)
        try write("alpha/SKILL.md", alpha)
        try write("alpha/references/guide.md", "# Guide\n")
        try write("alpha/.DS_Store", "junk")
        try write("beta/SKILL.md", "# Beta helper\n\nNo front matter here.\n")
        try write("gone/SKILL.md", "---\nname: gone\ndescription: Trashed in Dear\n---\n")
        try write("notes-only/README.md", "Not a skill.\n")
        try "outside the skills folder".write(to: base.appendingPathComponent("secret.txt"), atomically: true, encoding: .utf8)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: base)
    }

    private func write(_ path: String, _ text: String) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private var catalog: SkillCatalog { SkillCatalog(root: root, hidden: ["gone"]) }

    private func rpc(_ method: String, _ params: [String: Any] = [:]) -> [String: Any] {
        let context = MCPTools.Context(actions: NoteActions(library: EmptyLibrary()), allowWrites: false, appVersion: "1.0", skills: catalog)
        return MCPTools.respond(to: ["jsonrpc": "2.0", "id": 1, "method": method, "params": params], context) as? [String: Any] ?? [:]
    }

    private func result(_ reply: [String: Any]) -> [String: Any] { reply["result"] as? [String: Any] ?? [:] }
    private func errorCode(_ reply: [String: Any]) -> Int? { (reply["error"] as? [String: Any])?["code"] as? Int }

    func testListServesSkillsWithFrontmatterAndDigests() throws {
        let listed = result(rpc("skills/list"))
        XCTAssertEqual(listed["resultType"] as? String, "complete")
        XCTAssertEqual(listed["cacheScope"] as? String, "private")
        let skills = listed["skills"] as? [[String: Any]] ?? []
        XCTAssertEqual(skills.compactMap { $0["uri"] as? String }, ["skill://alpha/SKILL.md", "skill://beta/SKILL.md"])

        let entry = skills[0]
        let front = entry["frontmatter"] as? [String: Any] ?? [:]
        XCTAssertEqual(front["name"] as? String, "alpha")
        XCTAssertEqual(front["description"] as? String, "Plans a release from the changelog.\n")
        XCTAssertEqual(front["draft"] as? Bool, false)
        XCTAssertEqual(front["allowed-tools"] as? [String], ["Read", "Grep"])
        let metadata = front["metadata"] as? [String: Any] ?? [:]
        XCTAssertEqual(metadata["version"] as? String, "1.0.0")
        XCTAssertEqual(metadata["author"] as? String, "")
        XCTAssertEqual(metadata["tags"] as? [String], ["ship", "release notes"])
        XCTAssertTrue(JSONSerialization.isValidJSONObject(listed))

        let resources = entry["resources"] as? [[String: Any]] ?? []
        XCTAssertEqual(resources.compactMap { $0["uri"] as? String }, ["skill://alpha/SKILL.md", "skill://alpha/references/guide.md"])
        let bytes = Data(alpha.utf8)
        let hex = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        XCTAssertEqual(resources[0]["digest"] as? String, "sha256:\(hex)")
        XCTAssertEqual(resources[0]["size"] as? Int, bytes.count)

        let beta = skills[1]["frontmatter"] as? [String: Any] ?? [:]
        XCTAssertEqual(beta["name"] as? String, "beta")
        XCTAssertEqual(beta["description"] as? String, "Beta helper")
    }

    func testGetReturnsOneEntryAndRejectsUnknownSkills() {
        let got = result(rpc("skills/get", ["uri": "skill://alpha/SKILL.md"]))
        XCTAssertEqual((got["skill"] as? [String: Any])?["uri"] as? String, "skill://alpha/SKILL.md")
        XCTAssertEqual(errorCode(rpc("skills/get", ["uri": "skill://missing/SKILL.md"])), -32602)
        XCTAssertEqual(errorCode(rpc("skills/get", ["uri": "skill://alpha/references/guide.md"])), -32602)
        XCTAssertEqual(errorCode(rpc("skills/get", ["uri": "skill://notes-only/SKILL.md"])), -32602)
    }

    func testTrashedSkillsAreHidden() {
        XCTAssertEqual(errorCode(rpc("skills/get", ["uri": "skill://gone/SKILL.md"])), -32602)
        XCTAssertEqual(errorCode(rpc("resources/read", ["uri": "skill://gone/SKILL.md"])), -32602)
        XCTAssertFalse(catalog.names().contains("gone"))
    }

    func testLiveChangesShowWithoutRestart() throws {
        XCTAssertFalse(catalog.names().contains("gamma"))
        try write("gamma/SKILL.md", "---\nname: gamma\ndescription: New\n---\n")
        XCTAssertTrue(catalog.names().contains("gamma"))
        try FileManager.default.removeItem(at: root.appendingPathComponent("beta"))
        XCTAssertFalse(catalog.names().contains("beta"))
    }

    func testReadsSkillAndCompanionFiles() {
        let skill = result(rpc("resources/read", ["uri": "skill://alpha/SKILL.md"]))
        let content = (skill["contents"] as? [[String: Any]])?.first
        XCTAssertEqual(content?["text"] as? String, alpha)
        XCTAssertEqual(content?["mimeType"] as? String, "text/markdown")

        let guide = (result(rpc("resources/read", ["uri": "skill://alpha/references/guide.md"]))["contents"] as? [[String: Any]])?.first
        XCTAssertEqual(guide?["text"] as? String, "# Guide\n")
    }

    func testPathTraversalIsRejected() throws {
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("alpha/escape.txt"),
                                                   withDestinationURL: base.appendingPathComponent("secret.txt"))
        let attempts = [
            "skill://alpha/../beta/SKILL.md",
            "skill://alpha/references/../../secret.txt",
            "skill://alpha/%2e%2e/%2e%2e/secret.txt",
            "skill://alpha/..%2F..%2Fsecret.txt",
            "skill://../secret.txt",
            "skill://alpha//etc/passwd",
            "skill://alpha/.DS_Store",
            "skill://alpha/escape.txt",
            "file:///etc/passwd",
        ]
        for uri in attempts {
            let reply = rpc("resources/read", ["uri": uri])
            XCTAssertEqual(errorCode(reply), -32602, uri)
            XCTAssertFalse(MCPTools.json(reply).contains("outside the skills folder"), uri)
        }
        let listed = (try catalog.entry(named: "alpha"))["resources"] as? [[String: Any]] ?? []
        XCTAssertFalse(listed.contains { ($0["uri"] as? String)?.contains("escape") == true })
    }

    func testDirectoryReadListsChildren() {
        let top = result(rpc("resources/directory/read", ["uri": "skill://alpha"]))["resources"] as? [[String: Any]] ?? []
        XCTAssertEqual(top.compactMap { $0["uri"] as? String }, ["skill://alpha/SKILL.md", "skill://alpha/references"])
        XCTAssertEqual(top.last?["mimeType"] as? String, SkillCatalog.directoryMime)
        XCTAssertEqual(errorCode(rpc("resources/directory/read", ["uri": "skill://alpha/SKILL.md"])), -32602)
        XCTAssertEqual(errorCode(rpc("resources/directory/read", ["uri": "skill://alpha/../beta"])), -32602)
    }

    func testWithoutASkillsFolderListsNothing() {
        let context = MCPTools.Context(actions: NoteActions(library: EmptyLibrary()), allowWrites: false, appVersion: "1.0")
        let listed = MCPTools.respond(to: ["jsonrpc": "2.0", "id": 1, "method": "skills/list"], context) as? [String: Any]
        XCTAssertEqual(((listed?["result"] as? [String: Any])?["skills"] as? [Any])?.count, 0)
    }

    // MARK: Notes

    private func note(_ path: String, _ body: String) -> Note {
        Note(path: path, body: body, modified: Date(timeIntervalSince1970: 0))
    }

    func testListingSkipsTrashAndBoardsUnlessAsked() {
        let notes = [
            note("Work/Plan.md", "# Plan\n\nShip it #launch\n"),
            note("_Trash/Old plan.md", "# Old plan\n\nShip it #launch\n"),
            note("_Trash/Work/Deep.md", "# Deep\n\nShip it\n"),
            note("Songs/Anthem.md", "# Anthem\n\nShip it\n"),
            note("Kanban/Board.md", "# Board\n\nShip it\n"),
        ]
        func titles(_ query: String = "", folder: String? = nil, tag: String? = nil, boards: Bool = false) -> [String] {
            NoteActions.listing(notes, query: query, folder: folder, tag: tag, boardFolders: ["Songs", "Kanban"],
                                includeBoards: boards, limit: 50).map(\.title)
        }
        XCTAssertEqual(titles("ship"), ["Plan"])
        XCTAssertEqual(titles(), ["Plan"])
        XCTAssertEqual(titles("ship", boards: true), ["Plan", "Anthem", "Board"])
        XCTAssertEqual(titles(folder: "Songs"), ["Anthem"])
        XCTAssertEqual(titles(folder: "_Trash"), [])
        XCTAssertEqual(titles(tag: "#launch"), ["Plan"])
        XCTAssertEqual(titles(tag: "missing"), [])
    }
}
