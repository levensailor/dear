import XCTest

/// A Raindrop server in memory, answering the REST shapes documented at developer.raindrop.io.
final class FakeRaindrop: @unchecked Sendable {
    struct Drop {
        var id: Int
        var collection: Int
        var title: String
        var link: String
        var excerpt = ""
        var note = ""
        var tags: [String] = []
    }

    var collections: [(id: Int, title: String, parent: Int?)] = []
    var drops: [Drop] = []
    var nextID = 1000
    var changed = 1
    var log: [String] = []
    var permanentDeletes = 0
    var limitNext = 0

    func add(_ title: String, _ link: String, in collection: Int = -1, tags: [String] = []) -> Int {
        nextID += 1
        drops.append(Drop(id: nextID, collection: collection, title: title, link: link, tags: tags))
        changed += 1
        return nextID
    }

    private func json(_ drop: Drop) -> [String: Any] {
        ["_id": drop.id, "title": drop.title, "link": drop.link, "excerpt": drop.excerpt, "note": drop.note, "tags": drop.tags, "highlights": [], "collection": ["$id": drop.collection]]
    }

    private func reply(_ status: Int, _ body: [String: Any], headers: [String: String] = [:]) -> Raindrop.Response {
        Raindrop.Response(status: status, headers: headers, body: try! JSONSerialization.data(withJSONObject: body))
    }

    var transport: Raindrop.Transport {
        { [self] request in handle(request) }
    }

    func handle(_ request: URLRequest) -> Raindrop.Response {
        let method = request.httpMethod ?? "GET"
        let url = request.url!
        let path = String(url.path.dropFirst("/rest/v1".count))
        log.append("\(method) \(path)")
        guard request.value(forHTTPHeaderField: "Authorization") == "Bearer test-token" else { return reply(401, ["result": false]) }
        if limitNext > 0 {
            limitNext -= 1
            return reply(429, ["result": false], headers: ["X-RateLimit-Remaining": "0", "Retry-After": "2"])
        }
        let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        let parts = path.split(separator: "/").map(String.init)
        let query = Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        switch (method, parts.first ?? "") {
        case ("GET", "user") where parts.count == 1:
            return reply(200, ["result": true, "user": ["_id": 1, "fullName": "Ada"]])
        case ("GET", "user"):
            return reply(200, ["result": true, "items": [["_id": 0, "count": drops.filter { $0.collection != -99 }.count], ["_id": -99, "count": drops.filter { $0.collection == -99 }.count]],
                               "meta": ["changedBookmarksDate": "2026-12-01T10:00:\(changed)Z"]])
        case ("GET", "collections"):
            let children = parts.count > 1
            let rows = collections.filter { ($0.parent != nil) == children }.map { c -> [String: Any] in
                var row: [String: Any] = ["_id": c.id, "title": c.title, "access": ["level": 4]]
                if let parent = c.parent { row["parent"] = ["$id": parent] }
                return row
            }
            return reply(200, ["result": true, "items": rows])
        case ("GET", "raindrops"):
            let collection = Int(parts[1]) ?? 0
            let page = Int(query["page"] ?? "0") ?? 0, per = Int(query["perpage"] ?? "25") ?? 25
            let all = drops.filter { collection == 0 ? $0.collection != -99 : $0.collection == collection }
            let slice = all.dropFirst(page * per).prefix(per)
            return reply(200, ["result": true, "items": slice.map(json)])
        case ("GET", "raindrop"):
            guard let drop = drops.first(where: { $0.id == Int(parts[1]) }) else { return reply(404, ["result": false]) }
            return reply(200, ["result": true, "item": json(drop)])
        case ("POST", "raindrop"):
            nextID += 1
            var drop = Drop(id: nextID, collection: ((body["collection"] as? [String: Any])?["$id"] as? Int) ?? -1, title: body["title"] as? String ?? "", link: body["link"] as? String ?? "")
            drop.tags = body["tags"] as? [String] ?? []
            drops.append(drop)
            changed += 1
            return reply(200, ["result": true, "item": json(drop)])
        case ("PUT", "raindrop"):
            guard let i = drops.firstIndex(where: { $0.id == Int(parts[1]) }) else { return reply(404, ["result": false]) }
            if let title = body["title"] as? String { drops[i].title = title }
            if let link = body["link"] as? String { drops[i].link = link }
            if let note = body["note"] as? String { drops[i].note = note }
            if let tags = body["tags"] as? [String] { drops[i].tags = tags }
            if let c = (body["collection"] as? [String: Any])?["$id"] as? Int { drops[i].collection = c }
            changed += 1
            return reply(200, ["result": true, "item": json(drops[i])])
        case ("DELETE", "raindrop"):
            guard let i = drops.firstIndex(where: { $0.id == Int(parts[1]) }) else { return reply(404, ["result": false]) }
            if drops[i].collection == -99 { drops.remove(at: i); permanentDeletes += 1 } else { drops[i].collection = -99 }
            changed += 1
            return reply(200, ["result": true])
        case ("POST", "collection"):
            nextID += 1
            collections.append((nextID, body["title"] as? String ?? "", (body["parent"] as? [String: Any])?["$id"] as? Int))
            return reply(200, ["result": true, "item": ["_id": nextID]])
        case ("PUT", "collection"):
            return reply(200, ["result": true])
        case ("POST", "import"):
            let urls = body["urls"] as? [String] ?? []
            return reply(200, ["result": true, "ids": drops.filter { urls.contains($0.link) && $0.collection != -99 }.map(\.id)])
        default:
            return reply(404, ["result": false])
        }
    }
}

final class Waits: @unchecked Sendable {
    private(set) var values: [Double] = []
    func add(_ ms: Double) { values.append(ms) }
}

@MainActor
final class RaindropLibrary: RaindropHost {
    struct Row { var path: String; var body: String; var modified: Double; var trashed: Bool }
    var rows: [UUID: Row] = [:]
    var clock: Double = 1_798_000_000_000
    let root = "Raindrop"

    func raindropNotes() -> [Raindrop.SyncNote] {
        rows.compactMap { id, row in
            let inRoot = row.path.hasPrefix(root + "/")
            guard inRoot || Raindrop.hasStamp(row.body) else { return nil }
            return Raindrop.SyncNote(id: id, path: row.path, body: row.body, modified: row.modified, trashed: row.trashed, editing: false)
        }
    }

    func save(id: UUID, path: String, body: String) {
        clock += 1
        rows[id] = Row(path: path, body: body, modified: clock, trashed: path.hasPrefix("_Trash/"))
    }

    func trash(id: UUID) {
        guard var row = rows[id] else { return }
        clock += 1
        row.path = "_Trash/" + (row.path as NSString).lastPathComponent
        row.trashed = true
        row.modified = clock
        rows[id] = row
    }

    func uniquePath(folder: String, base: String) -> String {
        let taken = Set(rows.values.map { $0.path.lowercased() })
        var candidate = "\(folder)/\(base).md", n = 2
        while taken.contains(candidate.lowercased()) { candidate = "\(folder)/\(base) \(n).md"; n += 1 }
        return candidate
    }

    func now() -> Double { clock }

    func note(titled title: String) -> (id: UUID, row: Row)? {
        rows.first { Raindrop.parse($0.value.body).fields.title == title && !BookmarkSync.isMarkerPath($0.value.path) }.map { ($0.key, $0.value) }
    }
}

@MainActor
final class RaindropTests: XCTestCase {
    private func fixtures() throws -> [String: Any] {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "raindrop-fixtures", withExtension: "json"))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    }

    private func fields(_ raw: Any?) throws -> Raindrop.Fields {
        let row = try XCTUnwrap(raw as? [String: Any])
        let highlights = (row["highlights"] as? [[String: Any]] ?? []).map { Raindrop.Highlight(text: $0["text"] as? String ?? "", note: $0["note"] as? String ?? "") }
        return Raindrop.Fields(title: row["title"] as? String ?? "", url: row["url"] as? String ?? "", tags: row["tags"] as? [String] ?? [],
                               excerpt: row["excerpt"] as? String ?? "", note: row["note"] as? String ?? "", highlights: highlights)
    }

    private func client(_ server: FakeRaindrop) -> Raindrop.Client {
        Raindrop.Client(token: "test-token", transport: server.transport, sleep: { _ in }, now: { 1_798_000_000_000 }, limiter: Raindrop.Limiter())
    }

    private func sync(_ server: FakeRaindrop, _ library: RaindropLibrary, _ state: inout Raindrop.SyncState, confirmed: Set<UUID> = [], declined: Set<UUID> = []) async throws -> Raindrop.SyncResult {
        // One poll interval passes between syncs, as in `web/test/raindrop.test.ts`, so a new note is past the planner's 5 second settle time.
        library.clock += 61_000
        let result = try await Raindrop.sync(client: client(server), host: library, root: library.root, state: state, confirmed: confirmed, declined: declined)
        state = result.state
        return result
    }

    // MARK: Fixtures shared with the web

    func testDigestsMatchTheWeb() throws {
        for row in try XCTUnwrap(fixtures()["digests"] as? [[String: Any]]) {
            XCTAssertEqual(BookmarkSync.digest(row["text"] as? String ?? ""), row["digest"] as? String)
        }
        XCTAssertEqual(BookmarkSync.snapshot("A", "https://a", "F"), "A\u{0}https://a\u{0}F", "Chrome keeps the readable merge base")
    }

    func testBodiesMatchTheWeb() throws {
        for row in try XCTUnwrap(fixtures()["bodies"] as? [[String: Any]]) {
            let expected = try fields(row["fields"])
            let stamp = (row["stamp"] as? [String: Any]).map {
                Raindrop.Stamp(id: $0["id"] as? String ?? "", base: $0["base"] as? String ?? "", folder: $0["folder"] as? String ?? "", deleted: ($0["deleted"] as? Bool) == true)
            }
            let body = try XCTUnwrap(row["body"] as? String)
            XCTAssertEqual(Raindrop.compose(expected, stamp: stamp), body)
            let parsed = Raindrop.parse(body)
            XCTAssertEqual(Raindrop.normalize(parsed.fields), Raindrop.normalize(expected))
            XCTAssertEqual(parsed.stamp, stamp)
        }
    }

    func testStatsSignaturesMatchTheWeb() throws {
        for row in try XCTUnwrap(fixtures()["stats"] as? [[String: Any]]) {
            XCTAssertEqual(Raindrop.statsSignature(row["body"]), row["signature"] as? String)
        }
    }

    func testRetryDelaysMatchTheWeb() throws {
        for row in try XCTUnwrap(fixtures()["retries"] as? [[String: Any]]) {
            let headers = row["headers"] as? [String: String] ?? [:]
            let delay = Raindrop.retryDelay(status: row["status"] as? Int ?? 0, header: { name in headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value },
                                            attempt: row["attempt"] as? Int ?? 0, now: (row["now"] as? NSNumber)?.doubleValue ?? 0)
            XCTAssertEqual(delay, (row["delay"] as? NSNumber)?.doubleValue, "\(row)")
        }
    }

    func testNoteIDsMatchTheWeb() throws {
        for row in try XCTUnwrap(fixtures()["noteIDs"] as? [[String: Any]]) {
            XCTAssertEqual(Raindrop.noteID(row["remote"] as? String ?? "").uuidString, row["id"] as? String)
        }
    }

    // MARK: Mapping

    func testCollectionsBecomeFolders() {
        let collections = [Raindrop.Folder(id: 1, title: "Work", parent: nil, level: 4), Raindrop.Folder(id: 2, title: "Read/Later", parent: 1, level: 4),
                           Raindrop.Folder(id: 3, title: "Shared", parent: nil, level: 2)]
        XCTAssertEqual(Raindrop.collectionPaths(collections), ["Work": 1, "Work/Read-Later": 2, "Shared": 3])
        let items = [Raindrop.Item(id: 9, collection: 2, title: "A", link: "https://a", excerpt: "", note: "", tags: [], highlights: []),
                     Raindrop.Item(id: 10, collection: -1, title: "B", link: "https://b", excerpt: "", note: "", tags: [], highlights: []),
                     Raindrop.Item(id: 11, collection: -99, title: "C", link: "https://c", excerpt: "", note: "", tags: [], highlights: [])]
        let nodes = Raindrop.nodes(collections, items)
        XCTAssertEqual(nodes.first { $0.id == "c2" }?.parentId, "c1")
        XCTAssertEqual(nodes.first { $0.id == "c3" }?.unmodifiable, true, "a read-only shared collection is not changed from Dear")
        XCTAssertEqual(nodes.first { $0.id == "9" }?.parentId, "c2")
        XCTAssertEqual(nodes.first { $0.id == "10" }?.parentId, "0", "Unsorted sits at the top of the Raindrop folder")
        XCTAssertNil(nodes.first { $0.id == "11" }, "Trash is not listed")
    }

    // MARK: Requests

    func testRateLimitBacksOffAndRetries() async throws {
        let server = FakeRaindrop()
        server.limitNext = 2
        let waits = Waits()
        let client = Raindrop.Client(token: "test-token", transport: server.transport, sleep: { ms in waits.add(ms) }, now: { 0 }, limiter: Raindrop.Limiter())
        let name = try await client.user()
        XCTAssertEqual(name, "Ada")
        XCTAssertEqual(server.log.filter { $0 == "GET /user" }.count, 3)
        XCTAssertEqual(waits.values, [2000, 2000], "Retry-After is honored on each 429")
    }

    func testRateLimitGivesUpAfterFiveRetries() async {
        let server = FakeRaindrop()
        server.limitNext = 100
        let client = Raindrop.Client(token: "test-token", transport: server.transport, sleep: { _ in }, now: { 0 }, limiter: Raindrop.Limiter())
        do {
            _ = try await client.user()
            XCTFail("expected a rate-limit error")
        } catch let error as Raindrop.APIError {
            XCTAssertEqual(error.status, 429)
        } catch { XCTFail("\(error)") }
        XCTAssertEqual(server.log.count, 6)
    }

    func testRejectedTokenIsNotRetried() async {
        let server = FakeRaindrop()
        let client = Raindrop.Client(token: "wrong", transport: server.transport, sleep: { _ in }, now: { 0 }, limiter: Raindrop.Limiter())
        do {
            _ = try await client.user()
            XCTFail("expected an auth error")
        } catch let error as Raindrop.APIError {
            XCTAssertEqual(error.message, "Raindrop rejected the token.")
        } catch { XCTFail("\(error)") }
        XCTAssertEqual(server.log.count, 1)
    }

    func testLimiterWaitsWhenTheWindowIsSpent() {
        var limiter = Raindrop.Limiter()
        limiter.record({ ["X-RateLimit-Remaining": "1", "X-RateLimit-Reset": "1798000030"][$0] }, now: 1_798_000_000_000)
        XCTAssertEqual(limiter.wait(now: 1_798_000_000_000), 30_250)
        var busy = Raindrop.Limiter()
        busy.sent = Array(repeating: 0, count: Raindrop.budget)
        XCTAssertEqual(busy.wait(now: 10_000), 50_000)
    }

    // MARK: Sync

    func testFirstSyncBuildsTheTreeAndAQuietPollMakesOneRequest() async throws {
        let server = FakeRaindrop()
        server.collections = [(1, "Work", nil), (2, "Reading", 1)]
        _ = server.add("Dear", "https://dearnotes.app", in: 2, tags: ["notes"])
        _ = server.add("Loose", "https://loose.example")
        let library = RaindropLibrary()
        var state = Raindrop.SyncState()
        _ = try await sync(server, library, &state)
        XCTAssertEqual(library.note(titled: "Dear")?.row.path, "Raindrop/Work/Reading/Dear.md")
        XCTAssertEqual(library.note(titled: "Loose")?.row.path, "Raindrop/Loose.md")
        XCTAssertTrue(library.note(titled: "Dear")?.row.body.contains("tags: [notes]") == true)

        server.log = []
        let quiet = try await sync(server, library, &state)
        XCTAssertFalse(quiet.scanned)
        XCTAssertEqual(server.log, ["GET /user/stats"])
    }

    func testPagingReadsEveryPage() async throws {
        let server = FakeRaindrop()
        for i in 0..<120 { _ = server.add("Item \(i)", "https://example.com/\(i)") }
        let library = RaindropLibrary()
        var state = Raindrop.SyncState()
        _ = try await sync(server, library, &state)
        XCTAssertEqual(library.rows.count, 120)
        XCTAssertEqual(server.log.filter { $0.hasPrefix("GET /raindrops/0") }.count, 3)
    }

    func testEditsSyncBothWays() async throws {
        let server = FakeRaindrop()
        let id = server.add("Before", "https://edit.example")
        let library = RaindropLibrary()
        var state = Raindrop.SyncState()
        _ = try await sync(server, library, &state)

        server.drops[0].title = "Remote title"
        server.changed += 1
        _ = try await sync(server, library, &state)
        let pulled = try XCTUnwrap(library.note(titled: "Remote title"))

        library.save(id: pulled.id, path: pulled.row.path, body: pulled.row.body.replacingOccurrences(of: "# Remote title", with: "# Dear title"))
        _ = try await sync(server, library, &state)
        XCTAssertEqual(server.drops.first { $0.id == id }?.title, "Dear title")
    }

    func testANewNoteBecomesARaindrop() async throws {
        let server = FakeRaindrop()
        server.collections = [(1, "Work", nil)]
        let library = RaindropLibrary()
        var state = Raindrop.SyncState()
        _ = try await sync(server, library, &state)
        library.save(id: UUID(), path: "Raindrop/Work/New.md", body: "# New\n\nhttps://new.example\n")
        _ = try await sync(server, library, &state)
        XCTAssertEqual(server.drops.first { $0.link == "https://new.example" }?.collection, 1)
        XCTAssertTrue(library.note(titled: "New")?.row.body.contains("<!-- dear-raindrop ") == true)
    }

    func testTrashingANoteMovesTheRaindropToTrashAndNeverDeletesForGood() async throws {
        let server = FakeRaindrop()
        let id = server.add("Old", "https://old.example")
        let library = RaindropLibrary()
        var state = Raindrop.SyncState()
        _ = try await sync(server, library, &state)
        let note = try XCTUnwrap(library.note(titled: "Old"))
        library.trash(id: note.id)
        _ = try await sync(server, library, &state)
        XCTAssertEqual(server.drops.first { $0.id == id }?.collection, -99)
        _ = try await sync(server, library, &state)
        _ = try await sync(server, library, &state)
        XCTAssertEqual(server.permanentDeletes, 0)
        XCTAssertEqual(server.drops.first { $0.id == id }?.collection, -99)
    }

    func testARemoteDeleteIsFoundInTrash() async throws {
        let server = FakeRaindrop()
        let id = server.add("Gone", "https://gone.example")
        let library = RaindropLibrary()
        var state = Raindrop.SyncState()
        _ = try await sync(server, library, &state)
        server.drops[server.drops.firstIndex { $0.id == id }!].collection = -99
        server.changed += 1
        _ = try await sync(server, library, &state)
        XCTAssertTrue(server.log.contains { $0.hasPrefix("GET /raindrops/-99") })
        XCTAssertEqual(library.note(titled: "Gone")?.row.trashed, true)
        XCTAssertEqual(server.permanentDeletes, 0)
    }

    func testManyDeletesWaitForConfirmation() async throws {
        let server = FakeRaindrop()
        for i in 0..<10 { _ = server.add("Keep \(i)", "https://keep.example/\(i)") }
        let library = RaindropLibrary()
        var state = Raindrop.SyncState()
        _ = try await sync(server, library, &state)
        let doomed = library.rows.keys.sorted { $0.uuidString < $1.uuidString }.prefix(4)
        for id in doomed { library.trash(id: id) }
        let held = try await sync(server, library, &state)
        XCTAssertEqual(held.pending.count, 4)
        XCTAssertEqual(server.drops.filter { $0.collection == -99 }.count, 0)
        _ = try await sync(server, library, &state, confirmed: Set(held.pending.map(\.noteID)))
        XCTAssertEqual(server.drops.filter { $0.collection == -99 }.count, 4)
    }

    func testASyncThatWouldTrashMostNotesIsBlocked() async throws {
        let server = FakeRaindrop()
        for i in 0..<6 { _ = server.add("Item \(i)", "https://item.example/\(i)") }
        let library = RaindropLibrary()
        var state = Raindrop.SyncState()
        _ = try await sync(server, library, &state)
        for i in server.drops.indices.prefix(5) { server.drops[i].collection = -99 }
        server.changed += 1
        let result = try await sync(server, library, &state)
        XCTAssertNotNil(result.warning)
        XCTAssertEqual(library.rows.values.filter(\.trashed).count, 0)
    }

    // MARK: Token record

    func testTokenPayloadRoundTripsAndRevokeWins() throws {
        let slot = Raindrop.TokenSlot(token: "abc-123", modified: 1_798_000_000_000)
        XCTAssertEqual(Raindrop.parseTokenPayload(Raindrop.encodeTokenPayload(slot)), slot)
        XCTAssertNil(Raindrop.parseTokenPayload("{\"token\":\"bad token\",\"modified\":1}"))
        XCTAssertNil(Raindrop.parseTokenPayload("{\"githubToken\":\"x\"}"), "the host-token record is a different shape and is not read here")

        let revoked = Raindrop.TokenSlot(token: "", modified: 1_798_000_000_500)
        let merged = Raindrop.mergeToken(local: slot, remote: revoked, now: 1_798_000_001_000, localIsSource: true)
        XCTAssertEqual(merged.slot, revoked)
        XCTAssertTrue(merged.writeLocal)
        XCTAssertFalse(merged.writeRemote)

        let fresh = Raindrop.mergeToken(local: nil, remote: slot, now: 0, localIsSource: true)
        XCTAssertEqual(fresh.slot, slot)
        XCTAssertTrue(fresh.writeLocal)
        XCTAssertEqual(Raindrop.tokenRecordName, "Dear-Raindrop-Token-v1")
    }
}
