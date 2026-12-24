import CryptoKit
import Foundation

/// Syncs Readwise into notes on the Mac and iPhone, the same way `runReadwiseSync` does on the web. The token is the
/// shared one in HostTokenSync, so a token saved on any Dear app works here.
@MainActor
enum Readwise {
    static let tokenAccount = "dear.host.readwise"
    private static let stateKey = "dear.readwise.state.v1"

    /// Per device. `cursor` is where an interrupted first sync picks up; `lastSync` starts the next `updatedAfter`.
    struct State: Codable, Equatable {
        var key: String?
        var lastSync: String?
        var started: String?
        var cursor: String?
        var lastRun: Date?
    }

    struct Outcome {
        var upserted = 0
        var trashed = 0
        var finished = false
    }

    static func token() -> String { Keychain.get(tokenAccount) ?? "" }

    static func loadState() -> State {
        guard let data = UserDefaults.standard.data(forKey: stateKey),
              let state = try? JSONDecoder().decode(State.self, from: data) else { return State() }
        return state
    }

    static func saveState(_ state: State) {
        if let data = try? JSONEncoder().encode(state) { UserDefaults.standard.set(data, forKey: stateKey) }
    }

    /// A short fingerprint of the token, so a token for another Readwise account starts a fresh first sync.
    static func tokenKey(_ token: String) -> String {
        SHA256.hash(data: Data(token.trimmingCharacters(in: .whitespacesAndNewlines).utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
    }

    static func isDue(now: Date = Date()) -> Bool {
        guard let last = loadState().lastRun else { return true }
        return now.timeIntervalSince(last) >= ReadwiseModel.syncEvery
    }

    // MARK: API

    private static func request(_ url: URL, token: String) -> URLRequest {
        var request = URLRequest(url: url)
        request.setValue("Token \(token.trimmingCharacters(in: .whitespacesAndNewlines))", forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 60
        return request
    }

    /// `GET /auth/` answers 204 for a valid token.
    static func checkToken(_ token: String) async throws {
        guard !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw IntegrationError("Paste a token first.") }
        let response: URLResponse
        do { (_, response) = try await URLSession.shared.data(for: request(URL(string: "\(ReadwiseModel.api)/auth/")!, token: token)) }
        catch { throw IntegrationError("Readwise did not respond.") }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 204 { return }
        if status == 401 || status == 403 { throw IntegrationError("Readwise rejected the token.") }
        throw IntegrationError("Readwise answered \(status).")
    }

    /// Waits out a 429 for the seconds in `Retry-After`.
    static func page(_ token: String, _ query: ReadwiseModel.Query) async throws -> ReadwiseModel.Page {
        var attempt = 1
        while true {
            let data: Data
            let response: URLResponse
            do { (data, response) = try await URLSession.shared.data(for: request(ReadwiseModel.exportURL(query), token: token)) }
            catch { throw IntegrationError("Readwise did not respond.") }
            let http = response as? HTTPURLResponse
            let status = http?.statusCode ?? 0
            if status == 429 && attempt < 6 {
                let seconds = Double(http?.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 60
                try await Task.sleep(for: .seconds(min(max(seconds, 1), 600)))
                attempt += 1
                continue
            }
            if status == 401 || status == 403 { throw IntegrationError("Readwise rejected the token. Save a new one.") }
            guard (200..<300).contains(status) else { throw IntegrationError("Readwise answered \(status).") }
            do { return try JSONDecoder().decode(ReadwiseModel.Page.self, from: data) }
            catch { throw IntegrationError("Unexpected reply from Readwise.") }
        }
    }

    // MARK: Sync

    /// The first run pages through the whole export and saves the cursor after each page, so an interrupted run
    /// resumes. Later runs ask for items changed since the last run, including deleted ones, then read each changed
    /// item in full so its note lists every highlight it still has.
    static func run(token: String, state: State,
                    upsert: (ReadwiseModel.Book) async throws -> Void,
                    trash: (Int) async throws -> Void,
                    save: (State) -> Void,
                    stopped: () -> Bool) async throws -> Outcome {
        let started = state.started ?? ISO8601DateFormatter().string(from: Date())
        var outcome = Outcome()
        var seen: [Int: ReadwiseModel.Book] = [:]
        var base = State(key: state.key, lastRun: state.lastRun)
        if let lastSync = state.lastSync {
            var changed: [Int] = []
            var cursor: String?
            repeat {
                let reply = try await Self.page(token, ReadwiseModel.Query(pageCursor: cursor, updatedAfter: lastSync, includeDeleted: true))
                for book in reply.results {
                    if stopped() { return outcome }
                    if book.isDeleted == true {
                        try await trash(book.userBookID)
                        outcome.trashed += 1
                    } else if !changed.contains(book.userBookID) {
                        changed.append(book.userBookID)
                    }
                }
                cursor = reply.nextPageCursor.isEmpty ? nil : reply.nextPageCursor
            } while cursor != nil
            for start in stride(from: 0, to: changed.count, by: ReadwiseModel.idBatch) {
                let ids = Array(changed[start..<min(start + ReadwiseModel.idBatch, changed.count)])
                var next: String?
                repeat {
                    let reply = try await Self.page(token, ReadwiseModel.Query(pageCursor: next, ids: ids))
                    for book in reply.results where book.isDeleted != true {
                        if stopped() { return outcome }
                        let joined = seen[book.userBookID].map { ReadwiseModel.join($0, book) } ?? book
                        seen[book.userBookID] = joined
                        try await upsert(joined)
                        outcome.upserted += 1
                    }
                    next = reply.nextPageCursor.isEmpty ? nil : reply.nextPageCursor
                } while next != nil
            }
        } else {
            var cursor = state.cursor
            repeat {
                let reply = try await Self.page(token, ReadwiseModel.Query(pageCursor: cursor))
                for book in reply.results {
                    if stopped() { return outcome }
                    if book.isDeleted == true {
                        try await trash(book.userBookID)
                        outcome.trashed += 1
                    } else {
                        let joined = seen[book.userBookID].map { ReadwiseModel.join($0, book) } ?? book
                        seen[book.userBookID] = joined
                        try await upsert(joined)
                        outcome.upserted += 1
                    }
                }
                cursor = reply.nextPageCursor.isEmpty ? nil : reply.nextPageCursor
                if let cursor {
                    base.started = started
                    base.cursor = cursor
                    save(base)
                }
            } while cursor != nil
        }
        save(State(key: state.key, lastSync: started, lastRun: state.lastRun))
        outcome.finished = true
        return outcome
    }

    /// One pass for the Readwise integration. Revoking the token stops it; the notes stay.
    static func sync(config c: IntegrationConfig, notes: NoteStore, integrations: IntegrationStore) async throws {
        let token = Self.token()
        guard !token.isEmpty else { return }
        // Another device may have created or edited these notes. Read its copy before rewriting.
        try? await notes.catchUpCloud()
        var state = loadState()
        let key = tokenKey(token)
        if state.key != key { state = State(key: key) }
        state.lastRun = Date()
        saveState(state)
        _ = try await run(token: token, state: state,
                          upsert: { book in Self.upsert(book, config: c, notes: notes, integrations: integrations) },
                          trash: { id in Self.trash(id, notes: notes, integrations: integrations) },
                          save: saveState,
                          stopped: { Self.token() != token })
    }

    private static func upsert(_ book: ReadwiseModel.Book, config c: IntegrationConfig, notes: NoteStore, integrations: IntegrationStore) {
        let id = ReadwiseModel.noteID(book.userBookID)
        if notes.note(id) != nil {
            let current = notes.currentBody(id)
            let body = ReadwiseModel.merge(current, book)
            if body != current { notes.replaceBody(id, with: body) }
        } else {
            guard notes.createNamed(in: c.folder, body: ReadwiseModel.body(book), name: ReadwiseModel.title(book), id: id) != nil else { return }
        }
        let target = book.readwiseURL ?? ""
        integrations.linkReadwise(id, link: ExternalLink(integration: c.id, externalID: String(book.userBookID), target: target, fullName: "readwise/\(book.userBookID)"))
    }

    /// An item deleted in Readwise sends its note to the Trash, not out of the library.
    private static func trash(_ userBookID: Int, notes: NoteStore, integrations: IntegrationStore) {
        let id = ReadwiseModel.noteID(userBookID)
        guard let note = notes.note(id), !note.isTrashed else { return }
        integrations.trashQuietly(id)
    }
}
