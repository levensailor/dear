import Foundation
import CryptoKit

struct CrutchSong {
    let id: String
    let title: String
    let lyrics: String
    let createdAt: Date?
    let updatedAt: Date?
    /// Every field as the server sent it. Updates send it back with only the title and lyrics changed,
    /// so start chord, order, visibility and tabs are untouched.
    let raw: [String: Any]

    init?(_ d: [String: Any]) {
        guard let id = d["id"] as? String, let title = d["title"] as? String else { return nil }
        self.id = id
        self.title = title
        lyrics = d["lyrics"] as? String ?? ""
        createdAt = (d["createdAt"] as? String).flatMap(CrutchAPI.parseDate)
        updatedAt = (d["updatedAt"] as? String).flatMap(CrutchAPI.parseDate)
        raw = d
    }
}

/// The Crutch lyrics manager's existing JSON API (no changes to Crutch needed).
struct CrutchAPI {
    static let defaultHost = "https://crutch-ios.vercel.app"
    let base: String

    init(host: String) {
        var h = host.trimmingCharacters(in: .whitespacesAndNewlines)
        if h.isEmpty { h = Self.defaultHost }
        if !h.contains("://") { h = "https://" + h }
        while h.hasSuffix("/") { h.removeLast() }
        base = h
    }

    func songURL(_ id: String) -> String { "\(base)/songs/\(id)" }

    private func request(_ path: String, method: String = "GET", body: [String: Any]? = nil) async throws -> (Any?, Int) {
        guard let url = URL(string: base + path) else { throw IntegrationError("That Crutch address isn't valid.") }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        return (try? JSONSerialization.jsonObject(with: data), status)
    }

    func list() async throws -> [CrutchSong] {
        let (json, status) = try await request("/api/songs")
        guard status == 200, let songs = (json as? [String: Any])?["songs"] as? [[String: Any]] else {
            throw IntegrationError("Crutch returned HTTP \(status) for the song list.")
        }
        return songs.compactMap(CrutchSong.init)
    }

    func create(title: String, lyrics: String) async throws -> CrutchSong {
        let (json, status) = try await request("/api/songs", method: "POST", body: ["title": title, "lyrics": lyrics])
        guard status == 201 || status == 200, let d = (json as? [String: Any])?["song"] as? [String: Any], let s = CrutchSong(d) else {
            throw IntegrationError("Crutch couldn't add \"\(title)\" (HTTP \(status)).")
        }
        return s
    }

    func update(_ song: CrutchSong, title: String, lyrics: String) async throws -> CrutchSong {
        var body = song.raw
        for k in ["id", "createdAt", "updatedAt"] { body[k] = nil }
        body["title"] = title
        body["lyrics"] = lyrics
        let (json, status) = try await request("/api/songs/\(song.id)", method: "PUT", body: body)
        guard status == 200, let d = (json as? [String: Any])?["song"] as? [String: Any], let s = CrutchSong(d) else {
            throw IntegrationError("Crutch couldn't update \"\(title)\" (HTTP \(status)).")
        }
        return s
    }

    /// A song that is already gone counts as deleted.
    func delete(_ id: String) async throws {
        let (_, status) = try await request("/api/songs/\(id)", method: "DELETE")
        guard status == 200 || status == 404 else { throw IntegrationError("Crutch couldn't delete a song (HTTP \(status)).") }
    }

    static func parseDate(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }
}

/// Two-way sync between Crutch songs and the notes in the integration's folder.
/// Each note is "# Title" followed by the lyrics. The last agreed content (a hash) decides which side changed.
enum CrutchSync {
    struct Content: Equatable {
        let title: String
        let lyrics: String
        var hash: String {
            let d = SHA256.hash(data: Data("\(title)\u{0}\(lyrics)".utf8))
            return d.map { String(format: "%02x", $0) }.joined()
        }
    }

    static func compose(_ c: Content) -> String { "# \(c.title)\n\n\(c.lyrics)" }

    /// Title is the first non-empty line without its heading marks; lyrics are everything after it.
    static func parse(_ body: String) -> Content {
        var lines = body.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        guard let i = lines.firstIndex(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return Content(title: "", lyrics: "") }
        let title = lines[i].trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "^#+\\s*", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        lines.removeSubrange(0...i)
        while let f = lines.first, f.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeFirst() }
        return Content(title: title, lyrics: lines.joined(separator: "\n"))
    }

    /// A song as it reads once it's been through a note (what a note written from it parses back to).
    static func normalized(_ s: CrutchSong) -> Content { parse(compose(Content(title: s.title, lyrics: s.lyrics))) }

    struct Local {
        let id: UUID
        let content: Content
        let trashed: Bool
        let modified: Date
        let editing: Bool
    }

    enum Action {
        case createNote(CrutchSong)
        case pull(UUID, CrutchSong)
        case link(UUID, CrutchSong)
        case push(UUID, CrutchSong, Content)
        case pushNew(UUID, Content)
        case deleteSong(UUID, CrutchSong)
        case trashNote(UUID)
        case unlink(UUID)
        case conflictCopy(Content)
    }

    /// Pure: decides what to do. `links` are this integration's (note → song), `folderNotes` the untrashed notes in its folder.
    static func plan(songs: [CrutchSong], links: [UUID: ExternalLink], locals: [UUID: Local], folderNotes: [Local], now: Date) -> [Action] {
        var actions: [Action] = []
        let byID = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var linkedSongs = Set<String>()

        func reconcile(_ local: Local, _ song: CrutchSong, base: String?) {
            let remote = normalized(song)
            let l = local.content.hash, r = remote.hash
            if l == r { if base != r { actions.append(.link(local.id, song)) }; return }
            let localChanged = l != base, remoteChanged = r != base
            if localChanged && !remoteChanged {
                actions.append(.push(local.id, song, local.content))
            } else if remoteChanged && !localChanged {
                actions.append(.pull(local.id, song))
            } else if local.modified > (song.updatedAt ?? .distantPast) {
                // Both changed: the newer edit wins and the other is kept as a separate note, so nothing is lost.
                actions.append(.push(local.id, song, local.content))
                actions.append(.conflictCopy(remote))
            } else {
                actions.append(.pull(local.id, song))
                actions.append(.conflictCopy(local.content))
            }
        }

        for (noteID, link) in links {
            linkedSongs.insert(link.externalID)
            let local = locals[noteID]
            guard let song = byID[link.externalID] else {
                // Removed from Crutch: move the note to Trash (restoring it adds the song back).
                actions.append(local.map { $0.trashed } == false ? .trashNote(noteID) : .unlink(noteID))
                continue
            }
            guard let local, !local.trashed else { actions.append(.deleteSong(noteID, song)); continue }
            if local.editing { continue }
            reconcile(local, song, base: link.baseHash)
        }

        var unlinked: [String: [Local]] = [:]
        var order: [UUID] = []
        for n in folderNotes where links[n.id] == nil && !n.trashed {
            unlinked[n.content.title, default: []].append(n)
            order.append(n.id)
        }
        var adopted = Set<UUID>()
        for song in songs where !linkedSongs.contains(song.id) {
            if var same = unlinked[song.title], !same.isEmpty {
                let local = same.removeFirst()
                unlinked[song.title] = same
                adopted.insert(local.id)
                if !local.editing { reconcile(local, song, base: nil) }
            } else {
                actions.append(.createNote(song))
            }
        }
        // Remaining notes in the folder are new songs, once they have a title and typing has paused.
        let candidates = unlinked.values.flatMap { $0 }.filter { !adopted.contains($0.id) }
        let byNote = Dictionary(candidates.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for id in order {
            guard let n = byNote[id] else { continue }
            let t = n.content.title
            if n.editing || t.isEmpty || t == "Untitled" || now.timeIntervalSince(n.modified) < 5 { continue }
            actions.append(.pushNew(n.id, n.content))
        }
        return actions
    }

    @MainActor
    static func run(config c: IntegrationConfig, notes: NoteStore, integrations: IntegrationStore) async throws {
        let api = CrutchAPI(host: c.host)
        let songs = try await api.list()

        func local(_ n: Note) -> Local {
            Local(id: n.id, content: parse(notes.currentBody(n.id)), trashed: n.isTrashed, modified: n.modified, editing: notes.isEditing(n.id))
        }
        let links = integrations.links.filter { $0.value.integration == c.id }
        var locals: [UUID: Local] = [:]
        for id in links.keys { if let n = notes.note(id) { locals[id] = local(n) } }
        let folderNotes = notes.notes.filter { $0.folder == c.folder }.map(local)
        var actions = plan(songs: songs, links: links, locals: locals, folderNotes: folderNotes, now: Date())

        // Safety: a handful of deletes is normal; more than that waits for the user to confirm.
        let deletes = actions.compactMap { a -> (UUID, CrutchSong)? in if case .deleteSong(let id, let s) = a { (id, s) } else { nil } }
        if deletes.count > 3 {
            actions.removeAll { if case .deleteSong = $0 { true } else { false } }
            if integrations.pendingDeletes == nil {
                integrations.pendingDeletes = PendingDeletes(integration: c.id, items: deletes.map { ($0.0, $0.1.id, $0.1.title) })
            }
        }
        // Safety: if Crutch suddenly lists far fewer songs (an outage, an empty database), don't trash the notes.
        let trashes = actions.filter { if case .trashNote = $0 { true } else { false } }.count
        var warning: String?
        if trashes > 3 && trashes * 2 > links.count {
            actions.removeAll { if case .trashNote = $0 { true } else { false } }
            warning = "Crutch listed \(songs.count) songs, \(trashes) fewer than before. Dear kept those notes; check the Crutch site."
        }

        func setLink(_ id: UUID, _ song: CrutchSong, base: String) {
            integrations.setLink(id, ExternalLink(integration: c.id, externalID: song.id, target: api.songURL(song.id), baseHash: base,
                                                  created: song.createdAt, updated: song.updatedAt))
        }
        for a in actions {
            switch a {
            case .createNote(let s):
                if let id = notes.createNamed(in: c.folder, body: compose(normalized(s))) { setLink(id, s, base: normalized(s).hash) }
            case .pull(let id, let s):
                notes.replaceBody(id, with: compose(normalized(s)))
                setLink(id, s, base: normalized(s).hash)
            case .link(let id, let s):
                setLink(id, s, base: normalized(s).hash)
            case .push(let id, let s, let content):
                let updated = try await api.update(s, title: content.title, lyrics: content.lyrics)
                setLink(id, updated, base: content.hash)
            case .pushNew(let id, let content):
                let created = try await api.create(title: content.title, lyrics: content.lyrics)
                setLink(id, created, base: content.hash)
            case .deleteSong(let id, let s):
                try await api.delete(s.id)
                integrations.setLink(id, nil)
            case .trashNote(let id):
                notes.trash(id)
                integrations.setLink(id, nil)
            case .unlink(let id):
                integrations.setLink(id, nil)
            case .conflictCopy(let content):
                notes.createNamed(in: "", body: compose(Content(title: content.title + " (conflict copy)", lyrics: content.lyrics)))
            }
        }
        // Keep each note's song dates current for sorting (edits to order or tabs on the web change them too).
        let byID = Dictionary(songs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for (id, l) in integrations.links where l.integration == c.id {
            guard let s = byID[l.externalID], l.created != s.createdAt || l.updated != s.updatedAt else { continue }
            var fresh = l
            fresh.created = s.createdAt
            fresh.updated = s.updatedAt
            integrations.setLink(id, fresh)
        }
        if let warning { throw IntegrationError(warning) }
    }
}
