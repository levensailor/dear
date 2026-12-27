import Foundation
import Observation
import os

/// Cards for every board on this device. They live in Application Support so a board works offline and without
/// iCloud. Each change marks the field groups it touched; CloudSync sends those as one KanbanCard record.
@MainActor
@Observable
final class KanbanStore {
    private(set) var cards: [String: Kanban.Card] = [:]
    /// A short message while cards cannot reach iCloud, or an empty string.
    private(set) var problem = ""

    @ObservationIgnored weak var notes: NoteStore?
    @ObservationIgnored var onSave: ((String) -> Void)?
    @ObservationIgnored var onDelete: ((String) -> Void)?
    /// True until CloudSync has read every card record once. Records an older version fetched were folded into
    /// the board note and never reach this store otherwise, so importing old boards waits for that read.
    @ObservationIgnored var awaitingRestore = false
    @ObservationIgnored private var pending: [String: Set<Kanban.Field>] = [:]
    @ObservationIgnored private var generation: [String: Int] = [:]
    @ObservationIgnored private var held: [Kanban.Card] = []
    @ObservationIgnored private var heldDeletes: Set<String> = []
    @ObservationIgnored private var holding = false
    @ObservationIgnored private var reconcileScheduled = false
    @ObservationIgnored private var saveScheduled = false
    @ObservationIgnored private var boardCache: [UUID: (count: Int, hash: Int, board: Bool)] = [:]
    @ObservationIgnored private let fileURL: URL

    private static let log = Logger(subsystem: "com.levensailor.dear", category: "kanban")
    private static let fileName = "kanban-cards.json"

    private struct Saved: Codable {
        var cards: [Kanban.Card]
        var pending: [String: [Kanban.Field]]
    }

    init(directory: URL = NoteStore.supportDir) {
        fileURL = directory.appendingPathComponent(Self.fileName)
        if let data = try? Data(contentsOf: fileURL), let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            cards = Dictionary(saved.cards.map { ($0.id, $0) }, uniquingKeysWith: { a, b in a.rev >= b.rev ? a : b })
            pending = saved.pending.mapValues(Set.init)
        }
    }

    // MARK: Reading

    func card(_ id: String) -> Kanban.Card? { cards[id] }

    func cards(board: UUID) -> [Kanban.Card] {
        let key = board.uuidString
        return cards.values.filter { $0.board.caseInsensitiveCompare(key) == .orderedSame }
    }

    var pendingIDs: [String] { Array(pending.keys) }
    var allIDs: [String] { Array(cards.keys) }

    /// The field groups waiting to send, or every group when nothing is marked (a full upload).
    func fieldsToSend(_ id: String) -> Set<Kanban.Field> {
        let marked = pending[id] ?? []
        return marked.isEmpty ? Set(Kanban.Field.allCases) : marked
    }

    func currentGeneration(_ id: String) -> Int { generation[id] ?? 0 }

    /// Whether a note is a board, remembered per note so the sidebar does not parse every body on each render.
    func isBoard(_ note: Note, body: String) -> Bool {
        guard body.contains(Kanban.anyMarker) else { return false }
        let hash = body.hashValue
        if let cached = boardCache[note.id], cached.count == body.utf8.count, cached.hash == hash { return cached.board }
        let board = Kanban.isBoard(body)
        boardCache[note.id] = (body.utf8.count, hash, board)
        return board
    }

    // MARK: Local changes

    /// Records a local change. Only the field groups that changed are sent.
    func change(_ next: Kanban.Card) {
        let groups = Kanban.changedFields(cards[next.id], next)
        guard !groups.isEmpty else { return }
        pending[next.id, default: []].formUnion(groups)
        generation[next.id, default: 0] += 1
        cards[next.id] = next
        persist()
        onSave?(next.id)
    }

    /// Moves a card to the trash and returns it as it was, for Undo.
    @discardableResult
    func trash(_ id: String) -> Kanban.Card? {
        guard let card = cards[id], card.trashed == 0 else { return nil }
        change(Kanban.trash(card, now: Kanban.now()))
        return card
    }

    func restore(_ id: String) {
        guard let card = cards[id], card.trashed != 0 else { return }
        change(Kanban.restore(card, now: Kanban.now()))
    }

    /// Trashes every live card in a lane that is being removed and returns their ids, for Undo.
    @discardableResult
    func trashLane(board: UUID, lane: String) -> [String] {
        let now = Kanban.now()
        let ids = cards(board: board).filter { $0.lane == lane && $0.trashed == 0 }.map(\.id)
        for id in ids { if let card = cards[id] { change(Kanban.trash(card, now: now)) } }
        return ids
    }

    /// Holds remote changes during a drag so the lanes under the pointer do not move.
    func hold(_ on: Bool) {
        holding = on
        guard !on else { return }
        let queued = held, gone = heldDeletes
        held = []
        heldDeletes = []
        for card in queued { remote(card) }
        for id in gone { remoteDeleted(id) }
    }

    // MARK: From CloudSync

    /// A card record from iCloud. A field still waiting to send keeps this device's value.
    func remote(_ server: Kanban.Card) {
        if holding { held.append(server); return }
        let dirty = pending[server.id] ?? []
        let next = Kanban.merge(server: server, local: cards[server.id], dirty: dirty)
        if cards[server.id] != next {
            cards[server.id] = next
            persist()
        }
        if !Kanban.validRank(next.rank) { scheduleReconcile() }
    }

    func remoteDeleted(_ id: String) {
        if holding { heldDeletes.insert(id); return }
        guard cards[id] != nil || pending[id] != nil else { return }
        cards[id] = nil
        pending[id] = nil
        generation[id] = nil
        persist()
    }

    /// The server refused a stale save. Its copy, with this device's unsent groups on top, is sent again.
    func conflict(_ server: Kanban.Card) {
        guard let local = cards[server.id] else { remote(server); return }
        var merged = Kanban.merge(server: server, local: local, dirty: pending[server.id] ?? [])
        if server.rev >= local.rev { merged.rev = server.rev + 1 }
        cards[server.id] = merged
        persist()
    }

    /// The record reached iCloud. Groups changed again since it was built stay marked.
    func saved(_ id: String, generation sent: Int?) {
        if let sent, sent == generation[id] { pending[id] = nil }
        problem = ""
        persist()
    }

    func blocked(_ message: String) {
        problem = message
    }

    /// Every card record has been read once; old boards can now be imported against what iCloud holds.
    func restored() {
        awaitingRestore = false
        scheduleReconcile()
    }

    /// The board note was deleted for good. Its cards go too; the device that deleted it also deletes the records.
    func boardDeleted(_ board: UUID, remote: Bool) {
        let ids = cards(board: board).map(\.id)
        guard !ids.isEmpty else { return }
        for id in ids {
            cards[id] = nil
            pending[id] = nil
            generation[id] = nil
            if !remote { onDelete?(id) }
        }
        persist()
    }

    // MARK: Upkeep

    /// Coalesced: imports run once after a burst of notes arrives.
    func scheduleReconcile() {
        guard !reconcileScheduled else { return }
        reconcileScheduled = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            self?.reconcileScheduled = false
            self?.reconcile()
        }
    }

    /// Turns cards embedded by older clients into records, folds extra board notes in a folder into one board,
    /// settles records without a rank, and deletes cards trashed more than thirty days ago.
    func reconcile() {
        guard let notes, !awaitingRestore else { return }
        let now = Kanban.now()
        for note in notes.notes where note.holdsBoard && !note.isTrashed {
            let body = notes.currentBody(note.id)
            guard isBoard(note, body: body), let doc = Kanban.parse(body) else { continue }
            let board = note.id.uuidString
            let known = Dictionary(cards(board: note.id).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            if doc.version == 1 || !doc.cards.isEmpty, let result = Kanban.importLegacy(doc, board: board, known: known, now: now) {
                for card in result.cards { change(card) }
                notes.replaceBody(note.id, with: Kanban.body(result.doc))
                Self.log.info("Moved \(result.cards.count) cards of a board into card records")
            }
        }
        foldBoards(notes, now: now)
        for note in notes.notes where note.holdsBoard && !note.isTrashed {
            let body = notes.currentBody(note.id)
            guard isBoard(note, body: body), let doc = Kanban.parse(body) else { continue }
            let current = cards(board: note.id)
            for card in current where !Kanban.validRank(card.rank) {
                if let settled = Kanban.settleUnranked(doc, card, among: current, now: now) { change(settled) }
            }
        }
        for card in Kanban.expired(cards.values, now: now) where pending[card.id] == nil {
            cards[card.id] = nil
            generation[card.id] = nil
            onDelete?(card.id)
        }
        persist()
    }

    /// A folder keeps one board. An extra board note (a conflict copy an older client made) gives its lanes to the
    /// primary board, its cards move there, and the extra note goes to the Trash.
    private func foldBoards(_ notes: NoteStore, now: Int64) {
        var groups: [String: [Note]] = [:]
        for note in notes.notes where note.holdsBoard && !note.isTrashed && isBoard(note, body: notes.currentBody(note.id)) {
            let top = note.folder.split(separator: "/").first.map(String.init) ?? note.folder
            groups[top, default: []].append(note)
        }
        for (top, group) in groups where group.count > 1 {
            guard let primaryID = Kanban.primaryBoardID(group.map(\.id.uuidString), preferred: Kanban.noteID(folder: top).uuidString),
                  let primary = group.first(where: { $0.id.uuidString == primaryID }),
                  var merged = Kanban.parse(notes.currentBody(primary.id)) else { continue }
            let extras = group.filter { $0.id != primary.id }
            for extra in extras {
                guard var doc = Kanban.parse(notes.currentBody(extra.id)) else { continue }
                doc.cards = []
                merged = Kanban.merge(merged, doc)
            }
            let body = Kanban.body(merged)
            if body != notes.currentBody(primary.id) { notes.replaceBody(primary.id, with: body) }
            let moving = extras.flatMap { cards(board: $0.id) }
            let staying = cards(board: primary.id).filter { $0.trashed == 0 }
            for card in Kanban.rehome(merged, primary: primary.id.uuidString, moving: moving, staying: staying, now: now) { change(card) }
            for extra in extras { notes.trash(extra.id) }
            Self.log.info("Folded \(extras.count) extra board notes into the \(top, privacy: .public) board")
        }
    }

    /// Every card with unsent changes is queued again, for after a sign-in or a schema deploy.
    func resync() {
        for id in pending.keys { onSave?(id) }
    }

    private func persist() {
        guard !saveScheduled else { return }
        saveScheduled = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            self?.write()
        }
    }

    /// Writes the cards file now. Called when the app goes inactive so nothing waits on the timer.
    func write() {
        saveScheduled = false
        let snapshot = Saved(cards: Array(cards.values), pending: pending.mapValues { Array($0) })
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        do {
            try data.write(to: fileURL, options: .atomic)
            NoteStore.protect(fileURL)
        } catch {
            Self.log.error("Could not save Kanban cards: \(error.localizedDescription, privacy: .public)")
        }
    }
}

extension Kanban {
    /// The board note in a folder: the one with the folder's board id, or any board note inside it.
    @MainActor
    static func boardNote(in folder: String, store: NoteStore) -> Note? {
        if let note = store.note(noteID(folder: folder)), !note.isTrashed, store.kanban.isBoard(note, body: store.currentBody(note.id)) { return note }
        let boards = store.notes.filter { note in
            note.holdsBoard && !note.isTrashed && (note.folder == folder || note.folder.hasPrefix(folder + "/"))
                && store.kanban.isBoard(note, body: store.currentBody(note.id))
        }
        let id = primaryBoardID(boards.map(\.id.uuidString), preferred: nil)
        return boards.first { $0.id.uuidString == id }
    }

    /// The same answer as `boardNote(in:)`, from what the store worked out after the last change.
    @MainActor
    static func containsBoard(_ folder: String, store: NoteStore) -> Bool {
        let boards = store.boards
        return !boards.kanbanNotes.isEmpty && (boards.kanban.contains(folder) || boards.kanbanNotes.contains(noteID(folder: folder)))
    }
}
