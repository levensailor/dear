import Foundation
import Testing

@Suite("Chrome Bookmarks retirement and Raindrop migration")
struct BookmarkMigrationTests {
    @MainActor
    private final class MemoryHost: RaindropHost {
        var stored: [UUID: Raindrop.SyncNote]
        init(_ notes: [Raindrop.SyncNote]) {
            self.stored = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })
        }
        func raindropNotes() -> [Raindrop.SyncNote] { Array(stored.values) }
        func save(id: UUID, path: String, body: String) {
            if var existing = stored[id] {
                existing.path = path
                existing.body = body
                stored[id] = existing
            }
        }
        func trash(id: UUID) {
            if var existing = stored[id] {
                existing.trashed = true
                stored[id] = existing
            }
        }
        func uniquePath(folder: String, base: String) -> String {
            folder.isEmpty ? "\(base).md" : "\(folder)/\(base).md"
        }
        func now() -> Double { 2000 }
    }

    /// The transport is a `@Sendable` closure, so the server is not main-actor isolated. Tests call it one request at a time.
    private final class FakeServer: @unchecked Sendable {
        var nextColID = 100
        var nextItemID = 1000
        var collections: [[String: Any]] = []
        var items: [[String: Any]] = []
        var batchSizes: [Int] = []

        @MainActor
        func client() -> Raindrop.Client {
            Raindrop.Client(token: "test-token", transport: { [self] request in
                let path = request.url?.path ?? ""
                let method = request.httpMethod ?? "GET"
                let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                let payload: [String: Any]
                if method == "GET", path.hasSuffix("/collections") {
                    payload = ["result": true, "items": collections.filter { $0["parent"] == nil }]
                } else if method == "GET", path.hasSuffix("/collections/childrens") {
                    payload = ["result": true, "items": collections.filter { $0["parent"] != nil }]
                } else if method == "POST", path.hasSuffix("/collection") {
                    var col: [String: Any] = ["_id": nextColID, "title": body?["title"] as? String ?? ""]
                    nextColID += 1
                    if let parent = body?["parent"] { col["parent"] = parent }
                    collections.append(col)
                    payload = ["result": true, "item": col]
                } else if method == "GET", path.contains("/raindrops/0") {
                    let query = URLComponents(url: request.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
                    let page = Int(query.first(where: { $0.name == "page" })?.value ?? "0") ?? 0
                    let start = page * 50
                    let slice = start < items.count ? Array(items[start..<min(start + 50, items.count)]) : []
                    payload = ["result": true, "items": slice]
                } else if method == "POST", path.hasSuffix("/raindrops") {
                    let incoming = body?["items"] as? [[String: Any]] ?? []
                    batchSizes.append(incoming.count)
                    var created: [[String: Any]] = []
                    for row in incoming {
                        var item = row
                        item["_id"] = nextItemID
                        nextItemID += 1
                        items.append(item)
                        created.append(item)
                    }
                    payload = ["result": true, "items": created]
                } else {
                    payload = ["result": false, "errorMessage": "Unhandled \(method) \(path)"]
                }
                let data = try JSONSerialization.data(withJSONObject: payload)
                return Raindrop.Response(status: 200, headers: [:], body: data)
            }, sleep: { _ in }, limiter: Raindrop.Limiter())
        }
    }

    @Test @MainActor
    func importUsesBatchesOf100AndPreservesFolders() async throws {
        var notes: [Raindrop.SyncNote] = []
        var firstID = UUID()
        for i in 0..<105 {
            let id = UUID()
            if i == 0 { firstID = id }
            let folder = i % 2 == 0 ? "Bookmarks/Work/Docs" : "Bookmarks/Personal"
            notes.append(Raindrop.SyncNote(id: id, path: "\(folder)/Link \(i).md",
                                           body: "# Link \(i)\n\nhttps://example.com/\(i)\n",
                                           modified: 1000, trashed: false, editing: false))
        }
        let server = FakeServer()
        let host = MemoryHost(notes)

        let result = try await BookmarkMigration.run(client: server.client(), host: host, notes: host.raindropNotes())
        #expect(result == BookmarkMigration.Result(imported: 105, skipped: 0, collectionsCreated: 3))
        #expect(server.batchSizes == [100, 5])
        #expect(server.items.count == 105)

        let moved = try #require(host.stored[firstID])
        #expect(moved.path == "Raindrop/Work/Docs/Link 0.md")
        #expect(Raindrop.hasStamp(moved.body))
    }

    @Test @MainActor
    func rerunCreatesNoDuplicates() async throws {
        let id = UUID()
        let host = MemoryHost([
            Raindrop.SyncNote(id: id, path: "Bookmarks/Reading/Article.md",
                              body: "# Article\n\nhttps://example.com/article\n",
                              modified: 1000, trashed: false, editing: false),
        ])
        let server = FakeServer()

        let first = try await BookmarkMigration.run(client: server.client(), host: host, notes: host.raindropNotes())
        #expect(first == BookmarkMigration.Result(imported: 1, skipped: 0, collectionsCreated: 1))
        #expect(server.items.count == 1)

        let second = try await BookmarkMigration.run(client: server.client(), host: host, notes: host.raindropNotes())
        #expect(second == BookmarkMigration.Result(imported: 0, skipped: 0, collectionsCreated: 0))
        #expect(server.items.count == 1)
    }

    @Test
    func olderClientDoesNotTrashOrRewriteNotes() {
        let noteID = UUID()
        let nodes = [
            BookmarkSync.Node(id: "0", parentId: "", title: ""),
            BookmarkSync.Node(id: "1", parentId: "0", title: "Work"),
            BookmarkSync.Node(id: "2", parentId: "1", title: "Spec", url: "https://example.com/spec"),
        ]
        let baseHash = BookmarkSync.snapshot("Spec", "https://example.com/spec", "Work")

        // Untouched note (declined or not migrated)
        let untouched = BookmarkSync.plan(
            nodes: nodes,
            notes: [BookmarkSync.Local(id: noteID, title: "Spec", url: "https://example.com/spec", parentPath: "Work", trashed: false, modified: 1000, editing: false, marker: false)],
            links: [BookmarkSync.Link(noteID: noteID, chromeID: "2", baseHash: baseHash)],
            now: 2000
        )
        let destructiveUntouched = untouched.filter {
            switch $0 {
            case .trashNote, .pull, .deleteChrome: return true
            default: return false
            }
        }
        #expect(destructiveUntouched.isEmpty)

        // Migrated note moved out of Bookmarks/ to Raindrop/
        let migrated = BookmarkSync.plan(
            nodes: nodes,
            notes: [],
            links: [BookmarkSync.Link(noteID: noteID, chromeID: "2", baseHash: baseHash)],
            now: 2000
        )
        let destructiveMigrated = migrated.filter {
            switch $0 {
            case .trashNote, .pull: return true
            default: return false
            }
        }
        #expect(destructiveMigrated.isEmpty)
    }
}
