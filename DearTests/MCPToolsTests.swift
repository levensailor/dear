import XCTest

@MainActor
private final class FakeLibrary: NoteLibrary {
    struct Entry {
        var note: LibraryNote
        var body: String
    }

    var entries: [Entry] = []
    var busy: Set<UUID> = []

    @discardableResult
    func add(_ title: String, _ body: String, folder: String = "") -> UUID {
        let id = UUID()
        entries.append(Entry(note: LibraryNote(id: id, title: title, folder: folder, modified: Date(timeIntervalSince1970: 0), snippet: body), body: body))
        return id
    }

    func search(_ query: String, folder: String?, tag: String?, includeBoards: Bool, limit: Int) -> [LibraryNote] {
        entries.filter { query.isEmpty || $0.body.localizedCaseInsensitiveContains(query) }
            .filter { folder == nil || $0.note.folder == folder }
            .prefix(limit).map(\.note)
    }

    func folders() -> [FolderCount] {
        Dictionary(grouping: entries.filter { !$0.note.folder.isEmpty }, by: \.note.folder).map { FolderCount(folder: $0.key, notes: $0.value.count) }
    }

    func note(id: UUID) -> LibraryNote? { entries.first { $0.note.id == id }?.note }
    func note(titled title: String) -> LibraryNote? { entries.first { $0.note.title.lowercased() == title.lowercased() }?.note }
    func body(_ id: UUID) -> String? { entries.first { $0.note.id == id }?.body }
    func editProblem(_ id: UUID) -> String? { busy.contains(id) ? "busy" : nil }

    func create(title: String, body: String, folder: String) -> UUID? { add(title, body, folder: folder) }

    func save(_ id: UUID, body: String) -> Bool {
        guard let i = entries.firstIndex(where: { $0.note.id == id }) else { return false }
        entries[i].body = body
        return true
    }
}

@MainActor
final class MCPToolsTests: XCTestCase {
    private var library: FakeLibrary!

    override func setUp() async throws {
        library = FakeLibrary()
    }

    private func context(writes: Bool) -> MCPTools.Context {
        MCPTools.Context(actions: NoteActions(library: library), allowWrites: writes, appVersion: "1.0")
    }

    private func rpc(_ message: [String: Any], writes: Bool = false) -> [String: Any]? {
        MCPTools.respond(to: message, context(writes: writes)) as? [String: Any]
    }

    private func call(_ name: String, _ args: [String: Any], writes: Bool = true) -> (text: String, isError: Bool) {
        let params: [String: Any] = ["name": name, "arguments": args]
        let reply = rpc(["jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": params], writes: writes)
        let result = reply?["result"] as? [String: Any]
        let content = (result?["content"] as? [[String: Any]])?.first
        return (content?["text"] as? String ?? "", result?["isError"] as? Bool ?? true)
    }

    private func object(_ text: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] ?? [:]
    }

    func testInitializeNegotiatesTheProtocol() {
        let reply = rpc(["jsonrpc": "2.0", "id": "a", "method": "initialize", "params": ["protocolVersion": "2025-03-26"]])
        let result = reply?["result"] as? [String: Any]
        XCTAssertEqual(reply?["id"] as? String, "a")
        XCTAssertEqual(result?["protocolVersion"] as? String, "2025-03-26")
        let capabilities = result?["capabilities"] as? [String: Any]
        XCTAssertNotNil(capabilities?["tools"])
        XCTAssertNotNil(capabilities?["resources"])
        let extensions = capabilities?["extensions"] as? [String: Any]
        XCTAssertEqual((extensions?[SkillCatalog.extensionID] as? [String: Any])?["directoryRead"] as? Bool, true)

        let unknown = rpc(["jsonrpc": "2.0", "id": 2, "method": "initialize", "params": ["protocolVersion": "1999-01-01"]])
        XCTAssertEqual((unknown?["result"] as? [String: Any])?["protocolVersion"] as? String, MCPTools.latestProtocol)
    }

    func testNotificationsGetNoReplyAndUnknownMethodsFail() {
        XCTAssertNil(rpc(["jsonrpc": "2.0", "method": "notifications/initialized"]))
        let reply = rpc(["jsonrpc": "2.0", "id": 3, "method": "prompts/list"])
        XCTAssertEqual((reply?["error"] as? [String: Any])?["code"] as? Int, -32601)
    }

    func testEditToolsAreHiddenUntilAllowed() {
        func names(_ writes: Bool) -> [String] {
            let reply = rpc(["jsonrpc": "2.0", "id": 4, "method": "tools/list"], writes: writes)
            return ((reply?["result"] as? [String: Any])?["tools"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
        }
        XCTAssertEqual(names(false), MCPTools.readTools)
        XCTAssertEqual(names(true), MCPTools.readTools + MCPTools.writeTools)
        library.add("Plan", "# Plan\n")
        XCTAssertTrue(call("append_to_note", ["title": "Plan", "text": "x"], writes: false).isError)
    }

    func testReadingRedactsSecrets() {
        library.add("Wifi", "# Wifi\n\npassword: Gr33n!\n")
        let found = call("search_notes", ["query": "wifi"])
        XCTAssertFalse(found.isError)
        XCTAssertFalse(found.text.contains("Gr33n!"))
        let read = call("read_note", ["title": "wifi"])
        XCTAssertFalse(read.isError)
        let note = object(read.text)
        XCTAssertEqual(note["redacted"] as? Int, 1)
        XCTAssertTrue((note["markdown"] as? String ?? "").contains("[redacted password]"))
        XCTAssertFalse(read.text.contains("Gr33n!"))
    }

    func testEditsNeedTheCurrentVersion() {
        let id = library.add("Plan", "# Plan\n\n## Steps\n- one\n")
        let version = object(call("read_note", ["id": id.uuidString]).text)["version"] as? String ?? ""

        let stale = call("str_replace", ["id": id.uuidString, "old": "- one", "new": "- 1", "version": "000000000000"])
        XCTAssertTrue(stale.isError)
        XCTAssertTrue(stale.text.contains("changed"))

        let edited = call("str_replace", ["id": id.uuidString, "old": "- one", "new": "- 1", "version": version])
        XCTAssertFalse(edited.isError)
        XCTAssertEqual(library.body(id), "# Plan\n\n## Steps\n- 1\n")
        let next = object(edited.text)["version"] as? String
        XCTAssertEqual(next, NoteEdits.version("# Plan\n\n## Steps\n- 1\n"))

        XCTAssertFalse(call("replace_section", ["id": id.uuidString, "heading": "Steps", "content": "- a\n- b", "version": next ?? ""]).isError)
        XCTAssertEqual(library.body(id), "# Plan\n\n## Steps\n\n- a\n- b\n")
    }

    func testBusyNotesAndBadFoldersAreRefused() {
        let id = library.add("Draft", "# Draft\n")
        library.busy.insert(id)
        XCTAssertTrue(call("append_to_note", ["id": id.uuidString, "text": "more"]).isError)
        XCTAssertTrue(call("create_note", ["title": "X", "folder": "Kanban/../Skills"]).isError)
        XCTAssertTrue(call("create_note", ["title": "X", "folder": "Skills"]).isError)
    }

    func testCreateGoesToInboxWithATitleHeading() {
        let created = object(call("create_note", ["title": "Ideas", "body": "- fly"]).text)
        XCTAssertEqual(created["folder"] as? String, NoteActions.inboxFolder)
        let id = UUID(uuidString: created["id"] as? String ?? "")
        XCTAssertEqual(id.flatMap { library.body($0) }, "# Ideas\n\n- fly\n")
    }
}
