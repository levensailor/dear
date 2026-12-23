import Foundation
import Observation
import os

/// Nodes and cross connections for every mind map on this device. They live in Application Support so a map works
/// offline and without iCloud. Each change marks the field groups it touched; CloudSync sends those as one MindMapNode
/// or MindMapConnection record.
@MainActor
@Observable
final class MindMapStore {
    private(set) var nodes: [String: MindMap.Node] = [:]
    private(set) var connections: [String: MindMap.Connection] = [:]
    /// A short message while nodes cannot reach iCloud, or an empty string.
    private(set) var problem = ""

    @ObservationIgnored weak var notes: NoteStore?
    @ObservationIgnored var onSave: ((String) -> Void)?
    @ObservationIgnored var onDelete: ((String) -> Void)?
    @ObservationIgnored var onSaveLink: ((String) -> Void)?
    @ObservationIgnored private var pending: [String: Set<MindMap.Field>] = [:]
    @ObservationIgnored private var generation: [String: Int] = [:]
    @ObservationIgnored private var linkPending: [String: Set<MindMap.ConnectionField>] = [:]
    @ObservationIgnored private var linkGeneration: [String: Int] = [:]
    @ObservationIgnored private var reconcileScheduled = false
    @ObservationIgnored private var saveScheduled = false
    @ObservationIgnored private var mapCache: [UUID: (count: Int, hash: Int, map: Bool)] = [:]
    @ObservationIgnored private let fileURL: URL

    private static let log = Logger(subsystem: "com.levensailor.dear", category: "mindmap")
    private static let fileName = "mindmap-nodes.json"

    /// A file written before connections existed has no `connections` or `linkPending`, and loads with none.
    private struct Saved: Codable {
        var nodes: [MindMap.Node]
        var pending: [String: [MindMap.Field]]
        var connections: [MindMap.Connection]?
        var linkPending: [String: [MindMap.ConnectionField]]?
    }

    init(directory: URL = NoteStore.supportDir) {
        fileURL = directory.appendingPathComponent(Self.fileName)
        if let data = try? Data(contentsOf: fileURL), let saved = try? JSONDecoder().decode(Saved.self, from: data) {
            nodes = Dictionary(saved.nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, b in a.rev >= b.rev ? a : b })
            pending = saved.pending.mapValues(Set.init)
            connections = Dictionary((saved.connections ?? []).map { ($0.id, $0) }, uniquingKeysWith: { a, b in a.rev >= b.rev ? a : b })
            linkPending = (saved.linkPending ?? [:]).mapValues(Set.init)
        }
    }

    // MARK: Reading

    func node(_ id: String) -> MindMap.Node? { nodes[id] }

    func nodes(board: UUID) -> [MindMap.Node] {
        let key = board.uuidString
        return nodes.values.filter { $0.board.caseInsensitiveCompare(key) == .orderedSame }
    }

    func connection(_ id: String) -> MindMap.Connection? { connections[id] }

    func connections(board: UUID) -> [MindMap.Connection] {
        let key = board.uuidString
        return connections.values.filter { $0.board.caseInsensitiveCompare(key) == .orderedSame }
    }

    var pendingIDs: [String] { Array(pending.keys) }
    var allIDs: [String] { Array(nodes.keys) }
    var allLinkIDs: [String] { Array(connections.keys) }

    func fieldsToSend(_ id: String) -> Set<MindMap.Field> {
        let marked = pending[id] ?? []
        guard marked.isEmpty else { return marked }
        return nodes[id].map { MindMap.changedFields(nil, $0) } ?? Set(MindMap.Field.allCases)
    }

    func linkFieldsToSend(_ id: String) -> Set<MindMap.ConnectionField> {
        let marked = linkPending[id] ?? []
        return marked.isEmpty ? Set(MindMap.ConnectionField.allCases) : marked
    }

    func currentGeneration(_ id: String) -> Int { generation[id] ?? 0 }

    func currentLinkGeneration(_ id: String) -> Int { linkGeneration[id] ?? 0 }

    /// Whether a note is a map, remembered per note so the sidebar does not parse every body on each render.
    func isMap(_ note: Note, body: String) -> Bool {
        guard body.contains(MindMap.boardMarker) else { return false }
        let hash = body.hashValue
        if let cached = mapCache[note.id], cached.count == body.utf8.count, cached.hash == hash { return cached.map }
        let map = MindMap.isMap(body)
        mapCache[note.id] = (body.utf8.count, hash, map)
        return map
    }

    // MARK: Local changes

    func change(_ next: MindMap.Node) {
        let groups = MindMap.changedFields(nodes[next.id], next)
        guard !groups.isEmpty else { return }
        pending[next.id, default: []].formUnion(groups)
        generation[next.id, default: 0] += 1
        nodes[next.id] = next
        persist()
        onSave?(next.id)
    }

    func changeAll(_ list: [MindMap.Node]) {
        var changed: [String] = []
        for next in list {
            let groups = MindMap.changedFields(nodes[next.id], next)
            guard !groups.isEmpty else { continue }
            pending[next.id, default: []].formUnion(groups)
            generation[next.id, default: 0] += 1
            nodes[next.id] = next
            changed.append(next.id)
        }
        guard !changed.isEmpty else { return }
        persist()
        for id in changed { onSave?(id) }
    }

    func applySnapshots(_ snapshots: [MindMap.Node]) {
        let now = Kanban.now()
        changeAll(snapshots.map { snap in
            var next = snap
            let currentRev = nodes[snap.id]?.rev ?? 0
            next.rev = max(snap.rev, currentRev) + 1
            next.modified = now
            return next
        })
    }

    func changeLinks(_ list: [MindMap.Connection]) {
        var changed: [String] = []
        for next in list {
            let groups = MindMap.changedLinkFields(connections[next.id], next)
            guard !groups.isEmpty else { continue }
            linkPending[next.id, default: []].formUnion(groups)
            linkGeneration[next.id, default: 0] += 1
            connections[next.id] = next
            changed.append(next.id)
        }
        guard !changed.isEmpty else { return }
        persist()
        for id in changed { onSaveLink?(id) }
    }

    func applyLinkSnapshots(_ snapshots: [MindMap.Connection]) {
        let now = Kanban.now()
        changeLinks(snapshots.map { snap in
            var next = snap
            next.rev = max(snap.rev, connections[snap.id]?.rev ?? 0) + 1
            next.modified = now
            return next
        })
    }

    func toggle(_ id: String) {
        guard let node = nodes[id] else { return }
        change(MindMap.toggled(node, now: Kanban.now()))
    }

    /// The starter branches of a new map. Their ids are fixed per map, so a second device seeding the same map
    /// writes the same records instead of a second tree.
    func seed(board: UUID) {
        guard nodes(board: board).isEmpty else { return }
        for node in MindMap.seed(board: board.uuidString, now: Kanban.now(), entries: MindMap.starterEntries()) { change(node) }
    }

    // MARK: From CloudSync

    func remote(_ server: MindMap.Node) {
        let next = MindMap.merge(server: server, local: nodes[server.id], dirty: pending[server.id] ?? [])
        guard nodes[server.id] != next else { return }
        nodes[server.id] = next
        persist()
    }

    func remoteDeleted(_ id: String) {
        guard nodes[id] != nil || pending[id] != nil else { return }
        nodes[id] = nil
        pending[id] = nil
        generation[id] = nil
        persist()
    }

    /// The server refused a stale save. Its copy, with this device's unsent groups on top, is sent again.
    func conflict(_ server: MindMap.Node) {
        guard let local = nodes[server.id] else { remote(server); return }
        var merged = MindMap.merge(server: server, local: local, dirty: pending[server.id] ?? [])
        if server.rev >= local.rev { merged.rev = server.rev + 1 }
        nodes[server.id] = merged
        persist()
    }

    func saved(_ id: String, generation sent: Int?) {
        if let sent, sent == generation[id] { pending[id] = nil }
        problem = ""
        persist()
    }

    func remoteLink(_ server: MindMap.Connection) {
        let next = MindMap.mergeLink(server: server, local: connections[server.id], dirty: linkPending[server.id] ?? [])
        guard connections[server.id] != next else { return }
        connections[server.id] = next
        persist()
    }

    func remoteLinkDeleted(_ id: String) {
        guard connections[id] != nil || linkPending[id] != nil else { return }
        connections[id] = nil
        linkPending[id] = nil
        linkGeneration[id] = nil
        persist()
    }

    func linkConflict(_ server: MindMap.Connection) {
        guard let local = connections[server.id] else { remoteLink(server); return }
        var merged = MindMap.mergeLink(server: server, local: local, dirty: linkPending[server.id] ?? [])
        if server.rev >= local.rev { merged.rev = server.rev + 1 }
        connections[server.id] = merged
        persist()
    }

    func linkSaved(_ id: String, generation sent: Int?) {
        if let sent, sent == linkGeneration[id] { linkPending[id] = nil }
        problem = ""
        persist()
    }

    func blocked(_ message: String) {
        problem = message
    }

    /// The map note was deleted for good. Its nodes and connections go too; the device that deleted it also deletes the records.
    func boardDeleted(_ board: UUID, remote: Bool) {
        let ids = nodes(board: board).map(\.id)
        let linkIDs = connections(board: board).map(\.id)
        guard !ids.isEmpty || !linkIDs.isEmpty else { return }
        for id in ids {
            nodes[id] = nil
            pending[id] = nil
            generation[id] = nil
            if !remote { onDelete?(id) }
        }
        for id in linkIDs {
            connections[id] = nil
            linkPending[id] = nil
            linkGeneration[id] = nil
            if !remote { onDelete?(id) }
        }
        persist()
    }

    // MARK: Upkeep

    func scheduleReconcile() {
        guard !reconcileScheduled else { return }
        reconcileScheduled = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            self?.reconcileScheduled = false
            self?.reconcile()
        }
    }

    /// Deletes nodes and connections trashed more than thirty days ago.
    func reconcile() {
        let now = Kanban.now()
        for node in MindMap.expired(nodes.values, now: now) where pending[node.id] == nil {
            nodes[node.id] = nil
            generation[node.id] = nil
            onDelete?(node.id)
        }
        for link in MindMap.expiredLinks(connections.values, now: now) where linkPending[link.id] == nil {
            connections[link.id] = nil
            linkGeneration[link.id] = nil
            onDelete?(link.id)
        }
        persist()
    }

    /// Every node and connection with unsent changes is queued again, for after a sign-in or a schema deploy.
    func resync() {
        for id in pending.keys { onSave?(id) }
        for id in linkPending.keys { onSaveLink?(id) }
    }

    private func persist() {
        guard !saveScheduled else { return }
        saveScheduled = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            self?.write()
        }
    }

    func write() {
        saveScheduled = false
        let snapshot = Saved(nodes: Array(nodes.values), pending: pending.mapValues { Array($0) },
                             connections: Array(connections.values), linkPending: linkPending.mapValues { Array($0) })
        guard let data = try? JSONEncoder().encode(snapshot) else { return }
        do {
            try data.write(to: fileURL, options: .atomic)
            NoteStore.protect(fileURL)
        } catch {
            Self.log.error("Could not save mind map nodes: \(error.localizedDescription, privacy: .public)")
        }
    }
}

extension MindMap {
    /// One open map: its note and what the note says.
    struct Tab: Identifiable {
        var note: Note
        var doc: Doc
        var id: UUID { note.id }
    }

    static func topFolder(_ folder: String) -> String { folder.split(separator: "/").first.map(String.init) ?? folder }

    /// The open maps in a folder, in tab order.
    @MainActor
    static func tabs(in folder: String, store: NoteStore) -> [Tab] {
        let top = topFolder(folder)
        var found: [String: Tab] = [:]
        for note in store.notes where !note.isTrashed && (note.folder == top || note.folder.hasPrefix(top + "/")) {
            let body = store.currentBody(note.id)
            guard store.mindmap.isMap(note, body: body), let doc = parse(body) else { continue }
            found[note.id.uuidString] = Tab(note: note, doc: doc)
        }
        let order = orderedTabs(found.values.map { TabEntry(id: $0.note.id.uuidString, rank: $0.doc.rank) }, primary: noteID(folder: top).uuidString)
        return order.compactMap { found[$0.id] }
    }

    /// Maps closed from this folder's tabs and still in the Trash, most recently closed first.
    @MainActor
    static func closedTabs(in folder: String, store: NoteStore) -> [Tab] {
        let top = topFolder(folder)
        return store.notes.compactMap { note -> Tab? in
            guard note.isTrashed else { return nil }
            let body = store.currentBody(note.id)
            guard store.mindmap.isMap(note, body: body), let doc = parse(body), doc.home == top else { return nil }
            return Tab(note: note, doc: doc)
        }
        .sorted { $0.note.modified > $1.note.modified }
    }

    /// The map that speaks for a folder, such as its name under Integrations: the first tab.
    @MainActor
    static func mapNote(in folder: String, store: NoteStore) -> Note? { tabs(in: folder, store: store).first?.note }

    @MainActor
    static func containsMap(_ folder: String, store: NoteStore) -> Bool { mapNote(in: folder, store: store) != nil }
}
