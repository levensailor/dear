import Foundation

/// One Raindrop sync pass: read the stats, scan when something changed, plan with the bookmark planner, and apply.
/// The steps match `web/src/raindropSync.ts`. The host is the note library, so tests can stand in for it.
@MainActor
protocol RaindropHost: AnyObject {
    /// Anything under the Raindrop folder, and any note that carries a Raindrop stamp.
    func raindropNotes() -> [Raindrop.SyncNote]
    /// Creates the note, or replaces its body and path. A trashed note saved outside the Trash is restored.
    func save(id: UUID, path: String, body: String)
    func trash(id: UUID)
    func uniquePath(folder: String, base: String) -> String
    func now() -> Double
}

extension Raindrop {
    struct SyncNote: Equatable {
        var id: UUID
        var path: String
        var body: String
        var modified: Double
        var trashed: Bool
        var editing: Bool
    }

    struct SyncState: Equatable {
        var signature = ""
        var digest = ""
        var scannedAt: Double = 0
    }

    struct PendingDelete: Equatable {
        var noteID: UUID
        var remoteID: String
        var title: String
    }

    struct SyncResult {
        var state: SyncState
        var scanned: Bool
        var pending: [PendingDelete]
        var warning: String?
        var changes: Int
    }

    /// Notes the sync looks at, sorted, so a change to any of them starts a scan.
    static func localDigest(_ notes: [SyncNote]) -> String {
        notes.map { "\($0.id.uuidString)|\(Int64($0.modified))|\($0.path)|\($0.trashed ? 1 : 0)" }.sorted().joined(separator: "\n")
    }

    /// The merge base for what a note shows, the same string the planner computes.
    static func noteHash(folderPath: String, fields: Fields?) -> String {
        guard let fields else {
            var parts = folderPath.split(separator: "/").map(String.init)
            let name = parts.popLast() ?? ""
            return BookmarkSync.snapshot(name, "", parts.joined(separator: "/"), collectionExtra)
        }
        return BookmarkSync.snapshot(fields.title, fields.url, folderPath, extra(fields))
    }

    static func fileBase(_ title: String) -> String {
        let cleaned = title.replacingOccurrences(of: "[\r\n]", with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"[/\\:*?"<>|]"#, with: "-", options: .regularExpression)
            .replacingOccurrences(of: #"^[. ]+|[. ]+$"#, with: "", options: .regularExpression)
        let short = String(cleaned.prefix(60)).trimmingCharacters(in: .whitespaces)
        return short.isEmpty ? "Untitled" : short
    }

    private static func folderOf(_ path: String) -> String { path.split(separator: "/", omittingEmptySubsequences: false).dropLast().joined(separator: "/") }
    private static func under(_ folder: String, _ root: String) -> Bool { folder == root || folder.hasPrefix(root + "/") }
    private static func relative(_ folder: String, _ root: String) -> String { folder == root ? "" : String(folder.dropFirst(root.count + 1)) }
    private static func place(_ root: String, _ folderPath: String) -> String { folderPath.isEmpty ? root : "\(root)/\(folderPath)" }
    private static func parentPath(_ folderPath: String) -> String { folderPath.split(separator: "/").dropLast().joined(separator: "/") }
    private static func lastPart(_ folderPath: String) -> String { folderPath.split(separator: "/").last.map(String.init) ?? "" }

    private enum Resolution { case trash, gone, unknown }

    private final class Entry {
        var note: SyncNote
        let marker: Bool
        let fields: Fields?
        var stamp: Stamp?
        init(note: SyncNote, marker: Bool, fields: Fields?, stamp: Stamp?) {
            self.note = note
            self.marker = marker
            self.fields = fields
            self.stamp = stamp
        }
    }

    @MainActor
    static func sync(client: Client, host: RaindropHost, root: String, state: SyncState, force: Bool = false,
                     confirmed: Set<UUID> = [], declined: Set<UUID> = []) async throws -> SyncResult {
        let signature = try await client.stats()
        let before = host.raindropNotes()
        let now = host.now()
        let stale = now - state.scannedAt >= reconcileMs
        if !force && !stale && signature == state.signature && localDigest(before) == state.digest && confirmed.isEmpty && declined.isEmpty {
            return SyncResult(state: state, scanned: false, pending: [], changes: 0)
        }

        var collections = try await client.collections()
        var drops: [Int: Item] = [:]
        var dropOrder: [Int] = []
        for drop in try await client.all(0) {
            if drops[drop.id] == nil { dropOrder.append(drop.id) }
            drops[drop.id] = drop
        }
        var writes = 0
        var changes = 0

        let entries: [Entry] = before.map { note in
            let marker = BookmarkSync.isMarkerPath(note.path)
            let parsed = parse(note.body)
            return Entry(note: note, marker: marker, fields: marker ? nil : normalize(parsed.fields), stamp: parsed.stamp)
        }
        func saveBody(_ entry: Entry, _ path: String, _ body: String) {
            if path == entry.note.path && body == entry.note.body { return }
            host.save(id: entry.note.id, path: path, body: body)
            entry.note.trashed = entry.note.trashed && path == entry.note.path
            entry.note.path = path
            entry.note.body = body
            changes += 1
        }
        func restamp(_ entry: Entry, _ stamp: Stamp?) {
            entry.stamp = stamp
            saveBody(entry, entry.note.path, withStamp(entry.note.body, stamp))
        }

        for id in declined {
            if let entry = entries.first(where: { $0.note.id == id }), var stamp = entry.stamp, !stamp.deleted {
                stamp.deleted = true
                restamp(entry, stamp)
            }
        }

        // Ids the scan did not list: in Raindrop's Trash, gone, or (rarely) missed by paging.
        var missing: [Int] = []
        for entry in entries {
            guard let id = entry.stamp?.id, !id.isEmpty, !entry.marker, !(entry.note.trashed && entry.stamp?.deleted == true), let number = Int(id) else { continue }
            if drops[number] == nil && !missing.contains(number) { missing.append(number) }
        }
        var resolved: [Int: Resolution] = [:]
        var trashed: [Int: Item] = [:]
        if !missing.isEmpty {
            let wanted = Set(missing)
            let inTrash = try await client.all(trash, maxPages: 40) { found in wanted.isSubset(of: Set(found.map(\.id))) }
            for drop in inTrash where wanted.contains(drop.id) {
                resolved[drop.id] = .trash
                trashed[drop.id] = drop
            }
            var checks = 0
            for id in missing where resolved[id] == nil {
                checks += 1
                if checks > 20 { resolved[id] = .unknown; continue }
                if let drop = try await client.item(id) {
                    if drop.collection == trash { resolved[id] = .trash; trashed[id] = drop }
                    else { drops[id] = drop; dropOrder.append(id) }
                } else {
                    resolved[id] = .gone
                }
            }
        }

        var excluded = Set<UUID>()
        let knownCollections = Set(collections.map(\.id))
        for entry in entries {
            guard var stamp = entry.stamp, !stamp.id.isEmpty, !entry.note.trashed else { continue }
            if !under(folderOf(entry.note.path), root) {
                // Restored from the Trash outside the Raindrop folder: return it to its folder.
                let target = place(root, stamp.folder)
                saveBody(entry, entry.marker ? "\(target)/_folder.md" : host.uniquePath(folder: target, base: fileBase(entry.fields?.title ?? "Untitled")), entry.note.body)
            }
            if entry.marker {
                if stamp.deleted {
                    if !knownCollections.contains(Int(stamp.id.dropFirst()) ?? 0) { stamp.id = "" }
                    stamp.deleted = false
                    restamp(entry, stamp)
                }
                continue
            }
            let id = Int(stamp.id) ?? 0
            let state = resolved[id]
            if state == .unknown { excluded.insert(entry.note.id); continue }
            guard stamp.deleted else { continue }
            // Restored in Dear after Raindrop removed it: bring the raindrop back, or make a new one.
            stamp.deleted = false
            if drops[id] != nil {
                restamp(entry, stamp)
            } else if state == .trash {
                let target = collectionPaths(collections)[relative(folderOf(entry.note.path), root)] ?? unsorted
                try await client.update(id, fields: nil, collection: target)
                writes += 1
                if var drop = trashed[id] {
                    drop.collection = target
                    drops[id] = drop
                    dropOrder.append(id)
                }
                restamp(entry, stamp)
            } else {
                stamp.id = ""
                restamp(entry, stamp)
            }
        }

        let planned = entries.filter { entry in
            if excluded.contains(entry.note.id) { return false }
            if entry.note.trashed { return !(entry.stamp?.id ?? "").isEmpty && entry.stamp?.deleted != true }
            return under(folderOf(entry.note.path), root)
        }
        let locals = planned.map { entry in
            BookmarkSync.Local(id: entry.note.id, title: entry.marker ? "_folder" : entry.fields?.title ?? "", url: entry.fields?.url ?? "",
                               parentPath: entry.note.trashed ? entry.stamp?.folder ?? "" : relative(folderOf(entry.note.path), root),
                               trashed: entry.note.trashed, modified: entry.note.modified, editing: entry.note.editing, marker: entry.marker,
                               extra: entry.marker ? collectionExtra : entry.fields.map(extra) ?? "")
        }
        let links = planned.compactMap { entry -> BookmarkSync.Link? in
            guard let stamp = entry.stamp, !stamp.id.isEmpty else { return nil }
            return BookmarkSync.Link(noteID: entry.note.id, chromeID: stamp.id, baseHash: stamp.base)
        }
        let nodes = Raindrop.nodes(collections, dropOrder.compactMap { drops[$0] })
        let actions = BookmarkSync.plan(nodes: nodes, notes: locals, links: links, now: now)
        var confirmedDeletes: [BookmarkSync.Action] = []
        var rest: [BookmarkSync.Action] = []
        for action in actions {
            if case .deleteChrome(let noteID, _, _) = action {
                if confirmed.contains(noteID) { confirmedDeletes.append(action); continue }
                if declined.contains(noteID) { continue }
            }
            rest.append(action)
        }
        let held = BookmarkSync.hold(rest, linkedCount: links.count, source: "Raindrop")
        var folders = collectionPaths(collections)
        var usedRemote = Set(links.map(\.chromeID))
        let byNote = Dictionary(entries.map { ($0.note.id, $0) }, uniquingKeysWith: { a, _ in a })

        func ensure(_ folderPath: String) async throws {
            var path = ""
            for part in folderPath.split(separator: "/").map(String.init) {
                let above = path
                path = path.isEmpty ? part : "\(path)/\(part)"
                if folders[path] != nil { continue }
                let parent = above.isEmpty ? nil : folders[above]
                if !above.isEmpty && parent == nil { throw APIError(message: "Raindrop is missing the collection \(above).") }
                let id = try await client.createCollection(part, parent: parent)
                writes += 1
                folders[path] = id
                collections.append(Folder(id: id, title: part, parent: parent, level: 4))
            }
        }
        func collectionFor(_ folderPath: String) throws -> Int {
            if folderPath.isEmpty { return unsorted }
            guard let id = folders[folderPath] else { throw APIError(message: "Raindrop is missing the collection \(folderPath).") }
            return id
        }
        func nodeFolder(_ drop: Item) -> String {
            collectionPaths(collections).first { $0.value == drop.collection }?.key ?? ""
        }

        for action in held.actions + confirmedDeletes {
            switch action {
            case .ensureFolder(let path):
                try await ensure(path)
            case .createNote(let chromeID, let folderPath, let title, _, let marker):
                let id = noteID(chromeID)
                let existing = entries.first { $0.note.id == id }
                let folder = place(root, folderPath)
                let drop = marker ? nil : drops[Int(chromeID) ?? 0]
                if !marker && drop == nil { continue }
                let fields = drop.map { Raindrop.fields(of: $0) }
                let stamp = Stamp(id: chromeID, base: noteHash(folderPath: folderPath, fields: fields), folder: folderPath)
                let body = fields.map { compose($0, stamp: stamp) } ?? markerBody(stamp)
                let path: String
                if let existing, !existing.note.trashed, folderOf(existing.note.path) == folder { path = existing.note.path }
                else { path = marker ? "\(folder)/_folder.md" : host.uniquePath(folder: folder, base: fileBase(title)) }
                if let existing {
                    if existing.note.editing { continue }
                    saveBody(existing, path, body)
                    existing.stamp = stamp
                } else {
                    host.save(id: id, path: path, body: body)
                    changes += 1
                }
            case .pull(let noteID, let chromeID, let folderPath, let title, _, let marker):
                guard let entry = byNote[noteID] else { continue }
                let drop = marker ? nil : drops[Int(chromeID) ?? 0]
                if !marker && drop == nil { continue }
                let fields = drop.map { Raindrop.fields(of: $0) }
                let stamp = Stamp(id: chromeID, base: noteHash(folderPath: folderPath, fields: fields), folder: folderPath)
                let folder = place(root, folderPath)
                let path = folderOf(entry.note.path) == folder ? entry.note.path : marker ? "\(folder)/_folder.md" : host.uniquePath(folder: folder, base: fileBase(title))
                saveBody(entry, path, fields.map { compose($0, stamp: stamp) } ?? markerBody(stamp))
                entry.stamp = stamp
            case .link(let noteID, let chromeID, let baseHash):
                guard let entry = byNote[noteID], var stamp = entry.stamp else { continue }
                let folderPath = entry.note.trashed ? stamp.folder : relative(folderOf(entry.note.path), root)
                if stamp.base == baseHash && stamp.folder == folderPath && stamp.id == chromeID { continue }
                stamp.id = chromeID
                stamp.base = baseHash
                stamp.folder = folderPath
                restamp(entry, stamp)
            case .push(let noteID, let chromeID, let folderPath, _, _, let marker):
                guard let entry = byNote[noteID] else { continue }
                if marker {
                    let id = Int(chromeID.dropFirst()) ?? 0
                    let parent = parentPath(folderPath)
                    let parentID = parent.isEmpty ? nil : folders[parent]
                    let current = collections.first { $0.id == id }
                    let moved = parentID != nil && current?.parent != parentID
                    try await client.updateCollection(id, title: lastPart(folderPath), parent: moved ? parentID : nil)
                    writes += 1
                    folders[folderPath] = id
                } else {
                    let drop = drops[Int(chromeID) ?? 0]
                    let target = drop.map { nodeFolder($0) == folderPath ? $0.collection : nil } ?? nil
                    try await client.update(Int(chromeID) ?? 0, fields: entry.fields, collection: try target ?? collectionFor(folderPath))
                    writes += 1
                }
                restamp(entry, Stamp(id: chromeID, base: noteHash(folderPath: folderPath, fields: entry.fields), folder: folderPath))
            case .pushNew(let noteID, let folderPath, _, _, let marker):
                guard let entry = byNote[noteID] else { continue }
                let remoteID: String
                if marker {
                    if let known = folders[folderPath], !usedRemote.contains(collectionNodeID(known)) {
                        remoteID = collectionNodeID(known)
                    } else {
                        try await ensure(parentPath(folderPath))
                        let parent = parentPath(folderPath)
                        let id = try await client.createCollection(lastPart(folderPath), parent: parent.isEmpty ? nil : folders[parent])
                        writes += 1
                        folders[folderPath] = id
                        remoteID = collectionNodeID(id)
                    }
                } else {
                    guard let fields = entry.fields else { continue }
                    let target = try collectionFor(folderPath)
                    if let match = try await client.existing(fields.url).first(where: { !usedRemote.contains(String($0)) }) {
                        try await client.update(match, fields: fields, collection: target)
                        remoteID = String(match)
                    } else {
                        remoteID = String(try await client.create(fields, collection: target))
                    }
                    writes += 1
                }
                usedRemote.insert(remoteID)
                restamp(entry, Stamp(id: remoteID, base: noteHash(folderPath: folderPath, fields: entry.fields), folder: folderPath))
            case .deleteChrome(let noteID, let chromeID, _):
                if chromeID.hasPrefix("c") { try await client.removeCollection(Int(chromeID.dropFirst()) ?? 0) }
                else { try await client.moveToTrash(Int(chromeID) ?? 0) }
                writes += 1
                if let entry = byNote[noteID], var stamp = entry.stamp {
                    stamp.deleted = true
                    restamp(entry, stamp)
                }
            case .trashNote(let noteID, _):
                guard let entry = byNote[noteID] else { continue }
                if var stamp = entry.stamp {
                    stamp.folder = relative(folderOf(entry.note.path), root)
                    stamp.deleted = true
                    restamp(entry, stamp)
                }
                host.trash(id: entry.note.id)
                entry.note.trashed = true
                changes += 1
            case .unlink(let noteID):
                if let entry = byNote[noteID], var stamp = entry.stamp, !stamp.deleted {
                    stamp.deleted = true
                    restamp(entry, stamp)
                }
            case .conflictCopy(let chromeID, let folderPath, _, _):
                guard let drop = drops[Int(chromeID) ?? 0] else { continue }
                var fields = Raindrop.fields(of: drop)
                fields.title += " (conflict copy)"
                host.save(id: UUID(), path: host.uniquePath(folder: place(root, folderPath), base: fileBase(fields.title)), body: compose(fields))
                changes += 1
            }
        }

        let finalSignature = writes > 0 ? try await client.stats() : signature
        return SyncResult(state: SyncState(signature: finalSignature, digest: localDigest(host.raindropNotes()), scannedAt: now), scanned: true,
                          pending: held.pending.map { PendingDelete(noteID: $0.noteID, remoteID: $0.chromeID, title: $0.title) }, warning: held.warning, changes: changes)
    }
}
