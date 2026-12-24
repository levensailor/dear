import Foundation

/// Two-way sync between a bookmark source (Chrome or Raindrop) and the notes in its folder.
/// The rules match `web/src/bookmarks.ts`. This file is Foundation only, so DearTests compiles it.
enum BookmarkSync {
    struct Node: Equatable {
        var id: String
        var parentId: String
        var title: String
        var url: String?
        var unmodifiable = false
        var separator = false
        /// Fields beyond the title and URL that take part in the merge. Chrome has none.
        var extra = ""
    }

    struct Local: Equatable {
        var id: UUID
        var title: String
        var url: String
        var parentPath: String
        var trashed: Bool
        var modified: Double
        var editing: Bool
        var marker: Bool
        var extra = ""
    }

    struct Link {
        var noteID: UUID
        var chromeID: String
        var baseHash: String?
    }

    struct View: Equatable {
        var title: String
        var url: String
        var hashParent: String
        var folderPath: String
        var marker: Bool
        var unmodifiable: Bool
        var extra = ""
    }

    enum Action {
        case createNote(chromeID: String, folderPath: String, title: String, url: String, marker: Bool)
        case pull(noteID: UUID, chromeID: String, folderPath: String, title: String, url: String, marker: Bool)
        case link(noteID: UUID, chromeID: String, baseHash: String)
        case push(noteID: UUID, chromeID: String, folderPath: String, title: String, url: String, marker: Bool)
        case pushNew(noteID: UUID, folderPath: String, title: String, url: String, marker: Bool)
        case ensureFolder(String)
        case deleteChrome(noteID: UUID, chromeID: String, title: String)
        case trashNote(noteID: UUID, title: String)
        case unlink(UUID)
        case conflictCopy(chromeID: String, folderPath: String, title: String, url: String)
    }

    struct Hold {
        var actions: [Action]
        var pending: [(noteID: UUID, chromeID: String, title: String)]
        var warning: String?
    }

    static func isMarker(_ note: Note) -> Bool {
        isMarkerPath(note.path)
    }

    static func isMarkerPath(_ path: String) -> Bool {
        (path as NSString).lastPathComponent.compare("_folder.md", options: .caseInsensitive) == .orderedSame
    }

    static func owns(_ note: Note) -> Bool {
        let top = note.folder.split(separator: "/").first.map(String.init) ?? ""
        return top.range(of: #"^Bookmarks(?: \d+)?$"#, options: .regularExpression) != nil
    }

    static func compose(title: String, url: String) -> String {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled" : title.trimmingCharacters(in: .whitespacesAndNewlines)
        let link = url.trimmingCharacters(in: .whitespacesAndNewlines)
        if link.isEmpty { return "# \(name)\n" }
        return "# \(name)\n\n\(link)\n"
    }

    static func parse(_ body: String) -> (title: String, url: String) {
        let lines = body.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        let heading = lines.first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }?
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: "^#+\\s*", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces) ?? ""
        let url = lines.map { $0.trimmingCharacters(in: .whitespaces) }.first { $0.range(of: #"^https?://"#, options: .regularExpression) != nil } ?? ""
        return (heading, url)
    }

    static func launchURL(body: String) -> URL? {
        let url = parse(body).url
        guard let parsed = URL(string: url), let scheme = parsed.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return parsed
    }

    /// Two FNV-1a 32-bit passes over the UTF-8 bytes, the same value as `syncDigest` on the web.
    static func digest(_ text: String) -> String {
        var a: UInt32 = 0x811c9dc5
        var b: UInt32 = 0x050c5d1f
        for byte in text.utf8 {
            a = (a ^ UInt32(byte)) &* 0x01000193
            b = (b ^ UInt32(byte)) &* 0x01000193
        }
        return "r1-" + String(format: "%08x%08x", a, b)
    }

    /// The merge base. Chrome keeps the readable form; a source with extra fields stores a digest of all of them.
    static func snapshot(_ title: String, _ url: String, _ parent: String, _ extra: String = "") -> String {
        if extra.isEmpty { return "\(title)\u{0}\(url)\u{0}\(parent)" }
        return digest("\(title)\u{0}\(url)\u{0}\(parent)\u{0}\(extra)")
    }

    static func relative(_ folder: String, root: String) -> String {
        if folder == root { return "" }
        let prefix = root + "/"
        guard folder.hasPrefix(prefix) else { return "" }
        return String(folder.dropFirst(prefix.count))
    }

    private static func localView(_ note: Local) -> View {
        if note.marker {
            var parts = note.parentPath.split(separator: "/").map(String.init)
            let title = parts.popLast() ?? note.title
            return View(title: title, url: "", hashParent: parts.joined(separator: "/"), folderPath: note.parentPath, marker: true, unmodifiable: false, extra: note.extra)
        }
        return View(title: note.title, url: note.url, hashParent: note.parentPath, folderPath: note.parentPath, marker: false, unmodifiable: false, extra: note.extra)
    }

    private static func adoptKey(_ view: View) -> String {
        view.marker ? "folder\u{0}\(view.folderPath)" : "url\u{0}\(view.hashParent)\u{0}\(view.title)\u{0}\(view.url)"
    }

    private static func indexNodes(_ nodes: [Node]) -> (visible: [Node], remote: [String: View]) {
        let visible = nodes.filter { !$0.separator && $0.id != "0" }
        let byID = Dictionary(visible.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var full: [String: String] = [:]
        func folderFull(_ id: String, _ seen: inout Set<String>) -> String {
            if let cached = full[id] { return cached }
            guard let node = byID[id], node.url == nil else { return "" }
            if seen.contains(id) { return node.title }
            seen.insert(id)
            let parent = byID[node.parentId]
            if parent == nil || parent?.url != nil || node.parentId == "0" {
                full[id] = node.title
                return node.title
            }
            let above = folderFull(node.parentId, &seen)
            let path = above.isEmpty ? node.title : "\(above)/\(node.title)"
            full[id] = path
            return path
        }
        var remote: [String: View] = [:]
        for node in visible {
            var seen = Set<String>()
            if node.url == nil {
                let folderPath = folderFull(node.id, &seen)
                var parts = folderPath.split(separator: "/").map(String.init)
                let title = parts.popLast() ?? node.title
                remote[node.id] = View(title: title, url: "", hashParent: parts.joined(separator: "/"), folderPath: folderPath, marker: true, unmodifiable: node.unmodifiable, extra: node.extra)
            } else {
                var parentSeen = Set<String>()
                let parent = byID[node.parentId]
                let hashParent = parent?.url == nil && parent != nil ? folderFull(parent!.id, &parentSeen) : ""
                remote[node.id] = View(title: node.title, url: node.url ?? "", hashParent: hashParent, folderPath: hashParent, marker: false, unmodifiable: node.unmodifiable, extra: node.extra)
            }
        }
        return (visible, remote)
    }

    static func plan(nodes: [Node], notes: [Local], links: [Link], now: Double) -> [Action] {
        var actions: [Action] = []
        let live = links.filter { !$0.chromeID.isEmpty }
        let indexed = indexNodes(nodes)
        let remote = indexed.remote
        let byNote = Dictionary(notes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let known = Set(remote.values.filter(\.marker).map(\.folderPath))
        var ensured = Set<String>()
        func ensure(_ folderPath: String) {
            guard !folderPath.isEmpty else { return }
            var path = ""
            for part in folderPath.split(separator: "/").map(String.init) {
                path = path.isEmpty ? part : "\(path)/\(part)"
                if known.contains(path) || ensured.contains(path) { continue }
                ensured.insert(path)
                actions.append(.ensureFolder(path))
            }
        }
        func reconcile(_ note: Local, _ view: View, _ chromeID: String, _ base: String?) {
            let local = localView(note)
            let localHash = snapshot(local.title, local.url, local.hashParent, local.extra)
            let remoteHash = snapshot(view.title, view.url, view.hashParent, view.extra)
            if localHash == remoteHash {
                if base != remoteHash { actions.append(.link(noteID: note.id, chromeID: chromeID, baseHash: remoteHash)) }
                return
            }
            let localChanged = localHash != base
            let remoteChanged = remoteHash != base
            if view.unmodifiable && localChanged {
                if remoteChanged { actions.append(.pull(noteID: note.id, chromeID: chromeID, folderPath: view.folderPath, title: view.title, url: view.url, marker: view.marker)) }
                return
            }
            let parent = local.marker ? local.hashParent : local.folderPath
            if localChanged && !remoteChanged {
                ensure(parent)
                actions.append(.push(noteID: note.id, chromeID: chromeID, folderPath: local.folderPath, title: local.title, url: local.url, marker: local.marker))
            } else if remoteChanged && !localChanged {
                actions.append(.pull(noteID: note.id, chromeID: chromeID, folderPath: view.folderPath, title: view.title, url: view.url, marker: view.marker))
            } else {
                ensure(parent)
                actions.append(.push(noteID: note.id, chromeID: chromeID, folderPath: local.folderPath, title: local.title, url: local.url, marker: local.marker))
                actions.append(.conflictCopy(chromeID: chromeID, folderPath: view.folderPath, title: view.title, url: view.url))
            }
        }
        var used = Set<String>()
        for link in live {
            used.insert(link.chromeID)
            let view = remote[link.chromeID]
            let note = byNote[link.noteID]
            if view == nil {
                if let note, !note.trashed {
                    actions.append(.trashNote(noteID: link.noteID, title: note.marker ? localView(note).title : note.title))
                } else {
                    actions.append(.unlink(link.noteID))
                }
                continue
            }
            if note == nil || note?.trashed == true {
                if view?.unmodifiable == true { actions.append(.unlink(link.noteID)) }
                else { actions.append(.deleteChrome(noteID: link.noteID, chromeID: link.chromeID, title: note?.title ?? view?.title ?? "")) }
                continue
            }
            if note?.editing == true { continue }
            if let note, let view { reconcile(note, view, link.chromeID, link.baseHash) }
        }
        var waiting: [String: [Local]] = [:]
        var waitingOrder: [String] = []
        let liveIDs = Set(live.map(\.noteID))
        for note in notes {
            if liveIDs.contains(note.id) || note.trashed || note.editing || note.title.hasSuffix(" (conflict copy)") { continue }
            let key = adoptKey(localView(note))
            if waiting[key] == nil { waitingOrder.append(key) }
            waiting[key, default: []].append(note)
        }
        var creates: [Action] = []
        for node in indexed.visible where !used.contains(node.id) {
            guard let view = remote[node.id] else { continue }
            let key = adoptKey(view)
            if var bucket = waiting[key], !bucket.isEmpty {
                let note = bucket.removeFirst()
                waiting[key] = bucket
                used.insert(node.id)
                reconcile(note, view, node.id, nil)
            } else {
                creates.append(.createNote(chromeID: node.id, folderPath: view.folderPath, title: view.title, url: view.url, marker: view.marker))
            }
        }
        actions.append(contentsOf: creates.filter { if case .createNote(_, _, _, _, let marker) = $0 { return marker } else { return false } })
        actions.append(contentsOf: creates.filter { if case .createNote(_, _, _, _, let marker) = $0 { return !marker } else { return false } })
        for key in waitingOrder {
            for note in waiting[key] ?? [] {
                if note.editing || note.trashed || note.title.hasSuffix(" (conflict copy)") || now - note.modified < 5000 { continue }
                let view = localView(note)
                if !view.marker && view.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                if view.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                ensure(view.marker ? view.hashParent : view.folderPath)
                actions.append(.pushNew(noteID: note.id, folderPath: view.folderPath, title: view.title, url: view.url, marker: view.marker))
            }
        }
        return actions
    }

    static func hold(_ actions: [Action], linkedCount: Int, source: String = "Chrome") -> Hold {
        var next = actions
        let deletes: [(UUID, String, String)] = next.compactMap {
            if case .deleteChrome(let id, let chrome, let title) = $0 { return (id, chrome, title) }
            return nil
        }
        var pending: [(noteID: UUID, chromeID: String, title: String)] = []
        if deletes.count > 3 {
            pending = deletes.map { (noteID: $0.0, chromeID: $0.1, title: $0.2) }
            next.removeAll { if case .deleteChrome = $0 { true } else { false } }
        }
        let trashes = next.filter { if case .trashNote = $0 { true } else { false } }.count
        var warning: String?
        if trashes > 3 && trashes * 2 > linkedCount {
            next.removeAll { if case .trashNote = $0 { true } else { false } }
            warning = "\(source) listed fewer bookmarks, \(trashes) fewer than before. Dear kept those notes; check \(source)."
        }
        return Hold(actions: next, pending: pending, warning: warning)
    }
}
