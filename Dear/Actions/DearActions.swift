import Foundation
import os

/// What Dear can do from outside the window: `dear://v1` links now, App Intents and other automation later.
/// Every write goes through `NoteStore`, so CloudKit sync, Kanban card records, and the Trash rules apply.
@MainActor
struct DearActions {
    let store: NoteStore

    /// Where the window goes after an action.
    enum Outcome: Equatable {
        case openNote(UUID)
        case search(String)
        case openBoard(folder: String)
    }

    func perform(_ route: DearLink.Route) -> Result<Outcome, DearLink.Failure> {
        switch route {
        case .open(let id):
            return store.note(id) == nil ? .failure(.noteNotFound) : .success(.openNote(id))
        case .search(let query):
            return .success(.search(query))
        case .create(let title, let text, let folder):
            return createNote(title: title, text: text, folder: folder).map(Outcome.openNote)
        case .append(let id, let text):
            return append(text, to: id).map(Outcome.openNote)
        case .card(let board, let lane, let title):
            return addCard(board: board, lane: lane, title: title).map { Outcome.openBoard(folder: $0.folder) }
        }
    }

    func createNote(title: String, text: String, folder: String) -> Result<UUID, DearLink.Failure> {
        guard let folder = DearLink.folderPath(folder) else { return .failure(.invalid("folder")) }
        if let top = folder.split(separator: "/").first, NoteStore.isReservedFolder(String(top)) { return .failure(.folderNotAllowed) }
        let body = DearLink.body(title: title, text: text)
        guard let id = store.createNamed(in: folder, body: body, name: title.isEmpty ? nil : title) else { return .failure(.notReady) }
        return .success(id)
    }

    func append(_ text: String, to id: UUID) -> Result<UUID, DearLink.Failure> {
        guard let note = store.note(id) else { return .failure(.noteNotFound) }
        guard !note.isTrashed else { return .failure(.noteTrashed) }
        guard !Kanban.looksLikeBoard(store.currentBody(id)), !MindMap.looksLikeMap(store.currentBody(id)) else { return .failure(.notAppendable) }
        return store.appendText(id, text) ? .success(id) : .failure(.noteNotFound)
    }

    /// Adds a card at the bottom of a lane. `lane` empty means the board's first lane.
    func addCard(board query: String, lane laneName: String, title: String) -> Result<(card: Kanban.Card, folder: String), DearLink.Failure> {
        let cleaned = Kanban.clean(title)
        guard !cleaned.isEmpty else { return .failure(.missing("title")) }
        // A folder keeps one board; conflict copies fold into its primary board note.
        var folders: [String] = []
        for note in store.notes where !note.isTrashed {
            let body = store.currentBody(note.id)
            guard store.kanban.isBoard(note, body: body), let doc = Kanban.parse(body) else { continue }
            let top = note.folder.split(separator: "/").first.map(String.init) ?? note.folder
            if DearLink.boardMatches(query, id: note.id, name: doc.name, folder: top), !folders.contains(top) { folders.append(top) }
        }
        guard !folders.isEmpty else { return .failure(.boardNotFound) }
        guard folders.count == 1, let folder = folders.first else { return .failure(.boardAmbiguous) }
        guard let note = Kanban.boardNote(in: folder, store: store), let doc = Kanban.parse(store.currentBody(note.id)) else { return .failure(.boardNotFound) }
        guard let lane = DearLink.lane(in: doc, named: laneName) else { return .failure(.laneNotFound) }
        let placed = Kanban.place(doc, store.kanban.cards(board: note.id))
        var card = Kanban.newCard(board: note.id.uuidString, lane: lane.id, after: placed[lane.id]?.last?.rank, now: Kanban.now())
        card.title = cleaned
        store.kanban.change(card)
        return .success((card: card, folder: folder))
    }
}

/// The write token saved in this device's Keychain. It is never synced to iCloud and never logged.
enum DearWriteTokenStore {
    private static let account = "dear-url-write-token"

    /// The saved token, or nil before Settings first shows one.
    static func stored() -> String? {
        Keychain.get(account).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The saved token, creating one the first time.
    static func current() -> String {
        if let token = stored() { return token }
        return regenerate()
    }

    /// A new token. Links built with the old one stop working.
    @discardableResult
    static func regenerate() -> String {
        let token = DearLink.WriteToken.generate()
        Keychain.set(token, for: account)
        return token
    }
}

/// How often each `dear://v1` route ran on this device. Off until the person turns it on in Settings; the numbers
/// stay in this device's preferences and are never sent anywhere.
enum DearLinkStats {
    static let enabledKey = "DearLinkCountsEnabled"
    private static let countsKey = "DearLinkCounts"
    static let rejected = "rejected"
    static let names = ["open", "search", "create", "append", "card", rejected]

    static var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }

    static func record(_ name: String, defaults: UserDefaults = .standard) {
        guard defaults.bool(forKey: enabledKey) else { return }
        var counts = self.counts(defaults: defaults)
        counts[name, default: 0] += 1
        defaults.set(counts, forKey: countsKey)
    }

    static func counts(defaults: UserDefaults = .standard) -> [String: Int] {
        defaults.dictionary(forKey: countsKey) as? [String: Int] ?? [:]
    }

    static func reset(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: countsKey)
    }
}

/// Reads a `dear://` link, checks the write token, and runs it once the notes are loaded.
@MainActor
enum DearLinkHandler {
    private static let log = Logger(subsystem: "com.levensailor.dear", category: "links")
    private static let loadTimeout: Duration = .seconds(15)

    static func handle(_ url: URL, store: NoteStore) async -> Result<DearActions.Outcome, DearLink.Failure> {
        let request: DearLink.Request
        switch DearLink.parse(url) {
        case .success(let parsed): request = parsed
        case .failure(let failure): return reject(failure, route: "unparsed")
        }
        let route = request.route.name
        if let denied = DearLink.authorize(request, expected: DearWriteTokenStore.stored()) { return reject(denied, route: route) }
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: loadTimeout)
        while !store.isLoaded {
            guard clock.now < deadline else { return reject(.notReady, route: route) }
            try? await Task.sleep(for: .milliseconds(100))
        }
        let result = DearActions(store: store).perform(request.route)
        switch result {
        case .success:
            DearLinkStats.record(route)
            log.info("dear link \(route, privacy: .public) ok")
        case .failure(let failure):
            _ = reject(failure, route: route)
        }
        return result
    }

    private static func reject(_ failure: DearLink.Failure, route: String) -> Result<DearActions.Outcome, DearLink.Failure> {
        DearLinkStats.record(DearLinkStats.rejected)
        log.notice("dear link \(route, privacy: .public) refused: \(failure.kind, privacy: .public)")
        return .failure(failure)
    }
}
