import Foundation

/// Two-way sync between Chrome bookmarks and the notes in a Bookmarks folder.
/// The rules match `web/src/bookmarks.ts`.
enum BookmarkSync {
    struct Node: Equatable {
        var id: String
        var parentId: String
        var title: String
        var url: String?
        var unmodifiable = false
        var separator = false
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
        case conflictCopy(folderPath: String, title: String, url: String)
    }

    struct Hold {
        var actions: [Action]
        var pending: [(noteID: UUID, chromeID: String, title: String)]
        var warning: String?
    }

    static func isMarker(_ note: Note) -> Bool {
        (note.path as NSString).lastPathComponent.compare("_folder.md", options: .caseInsensitive) == .orderedSame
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

    static func snapshot(_ title: String, _ url: String, _ parent: String) -> String { "\(title)\u{0}\(url)\u{0}\(parent)" }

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
            return View(title: title, url: "", hashParent: parts.joined(separator: "/"), folderPath: note.parentPath, marker: true, unmodifiable: false)
        }
        return View(title: note.title, url: note.url, hashParent: note.parentPath, folderPath: note.parentPath, marker: false, unmodifiable: false)
    }

    private static func adoptKey(_ view: View) -> String {
        view.marker ? "folder\u{0}\(view.folderPath)" : "url\u{0}\(view.hashParent)\u{0}\(view.title)\u{0}\(view.url)"
    }

    private static func indexNodes(_ nodes: [Node]) -> (visible: [Node], remote: [String: View]) {
        let visible = nodes.filter { !$0.separator && $0.id != "0" }
        let byID = Dictionary(uniqueKeysWithValues: visible.map { ($0.id, $0) })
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
                remote[node.id] = View(title: title, url: "", hashParent: parts.joined(separator: "/"), folderPath: folderPath, marker: true, unmodifiable: node.unmodifiable)
            } else {
                var parentSeen = Set<String>()
                let parent = byID[node.parentId]
                let hashParent = parent?.url == nil && parent != nil ? folderFull(parent!.id, &parentSeen) : ""
                remote[node.id] = View(title: node.title, url: node.url ?? "", hashParent: hashParent, folderPath: hashParent, marker: false, unmodifiable: node.unmodifiable)
            }
        }
        return (visible, remote)
    }

    static func plan(nodes: [Node], notes: [Local], links: [Link], now: Double) -> [Action] {
        var actions: [Action] = []
        let live = links.filter { !$0.chromeID.isEmpty }
        let indexed = indexNodes(nodes)
        let remote = indexed.remote
        let byNote = Dictionary(uniqueKeysWithValues: notes.map { ($0.id, $0) })
        var known = Set(remote.values.filter(\.marker).map(\.folderPath))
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
            let localHash = snapshot(local.title, local.url, local.hashParent)
            let remoteHash = snapshot(view.title, view.url, view.hashParent)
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
                actions.append(.conflictCopy(folderPath: view.folderPath, title: view.title, url: view.url))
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
        let liveIDs = Set(live.map(\.noteID))
        for note in notes {
            if liveIDs.contains(note.id) || note.trashed || note.editing || note.title.hasSuffix(" (conflict copy)") { continue }
            let view = localView(note)
            waiting[adoptKey(view), default: []].append(note)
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
        for bucket in waiting.values {
            for note in bucket {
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

    static func hold(_ actions: [Action], linkedCount: Int) -> Hold {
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
            warning = "Chrome listed fewer bookmarks, \(trashes) fewer than before. Dear kept those notes; check Chrome."
        }
        return Hold(actions: next, pending: pending, warning: warning)
    }

    @MainActor
    static func run(config: IntegrationConfig, notes: NoteStore, integrations: IntegrationStore) async throws {
        let bridge = BookmarksBridge.shared
        guard bridge.connected else { throw IntegrationError("Install the Dear Bookmarks extension and open Chrome.") }
        let reply = try await bridge.roundTrip(["type": "getTree"])
        let nodes = decode(reply["nodes"] as? [[String: Any]] ?? [])
        let root = config.folder
        func local(_ note: Note) -> Local {
            let parsed = parse(notes.currentBody(note.id))
            return Local(id: note.id, title: isMarker(note) ? "_folder" : parsed.title, url: parsed.url,
                         parentPath: relative(note.folder, root: root), trashed: note.isTrashed,
                         modified: note.modified.timeIntervalSince1970 * 1000, editing: notes.isEditing(note.id), marker: isMarker(note))
        }
        let ownLinks = integrations.links.filter { $0.value.integration == config.id }
        var locals: [Local] = notes.notes.filter { !$0.isTrashed && ($0.folder == root || $0.folder.hasPrefix(root + "/")) }.map(local)
        for (id, _) in ownLinks {
            if let note = notes.note(id), note.isTrashed { locals.append(local(note)) }
        }
        let planLinks = ownLinks.map { Link(noteID: $0.key, chromeID: $0.value.externalID, baseHash: $0.value.baseHash) }
        let held = hold(plan(nodes: nodes, notes: locals, links: planLinks, now: Date().timeIntervalSince1970 * 1000), linkedCount: planLinks.filter { !$0.chromeID.isEmpty }.count)
        if !held.pending.isEmpty && integrations.pendingDeletes == nil {
            integrations.pendingDeletes = PendingDeletes(integration: config.id, items: held.pending.map { (noteID: $0.noteID, externalID: $0.chromeID, title: $0.title) })
        }
        var folders = folderIDs(nodes)
        for action in held.actions {
            try await apply(action, config: config, notes: notes, integrations: integrations, folders: &folders, nodes: nodes)
        }
        if let warning = held.warning { throw IntegrationError(warning) }
    }

    @MainActor
    static func confirmDeletes(_ items: [(noteID: UUID, externalID: String, title: String)], delete: Bool, integrations: IntegrationStore) async {
        if delete {
            for item in items {
                try? await BookmarksBridge.shared.roundTrip(["type": "remove", "id": item.externalID, "folder": false])
            }
        }
        for item in items { integrations.setLink(item.noteID, nil) }
    }

    private static func decode(_ raw: [[String: Any]]) -> [Node] {
        raw.compactMap { item in
            guard let id = item["id"] as? String else { return nil }
            return Node(id: id, parentId: (item["parentId"] as? String) ?? "0", title: (item["title"] as? String) ?? "",
                        url: item["url"] as? String, unmodifiable: (item["unmodifiable"] as? Bool) == true, separator: (item["separator"] as? Bool) == true)
        }
    }

    private static func folderIDs(_ nodes: [Node]) -> [String: String] {
        let byID = Dictionary(nodes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var full: [String: String] = [:]
        var ids: [String: String] = [:]
        func path(_ id: String, _ seen: inout Set<String>) -> String {
            if let cached = full[id] { return cached }
            guard let node = byID[id], node.url == nil, node.id != "0" else { return "" }
            if seen.contains(id) { return node.title }
            seen.insert(id)
            if node.parentId == "0" || byID[node.parentId]?.url != nil || byID[node.parentId] == nil {
                full[id] = node.title
                ids[node.title] = id
                return node.title
            }
            var parentSeen = Set<String>()
            let above = path(node.parentId, &parentSeen)
            let value = above.isEmpty ? node.title : "\(above)/\(node.title)"
            full[id] = value
            ids[value] = id
            return value
        }
        for node in nodes where node.url == nil {
            var seen = Set<String>()
            _ = path(node.id, &seen)
        }
        return ids
    }

    @MainActor
    private static func apply(_ action: Action, config: IntegrationConfig, notes: NoteStore, integrations: IntegrationStore, folders: inout [String: String], nodes: [Node]) async throws {
        let root = config.folder
        func place(_ path: String) -> String { path.isEmpty ? root : "\(root)/\(path)" }
        func hash(title: String, url: String, folderPath: String, marker: Bool) -> String {
            if marker {
                var parts = folderPath.split(separator: "/").map(String.init)
                let name = parts.popLast() ?? title
                return snapshot(name, "", parts.joined(separator: "/"))
            }
            return snapshot(title, url, folderPath)
        }
        func save(_ noteID: UUID, chromeID: String, folderPath: String, title: String, url: String, marker: Bool) {
            var link = integrations.links[noteID] ?? ExternalLink(integration: config.id, externalID: chromeID, target: url)
            link.integration = config.id
            link.externalID = chromeID
            link.target = url.isEmpty ? folderPath : url
            link.baseHash = hash(title: title, url: url, folderPath: folderPath, marker: marker)
            link.detail = folderPath
            link.hidden = nil
            integrations.setLink(noteID, link)
        }
        switch action {
        case .ensureFolder(let path):
            try await ensure(path, folders: &folders)
        case .createNote(let chromeID, let folderPath, let title, let url, let marker):
            let body = marker ? "# _folder\n" : compose(title: title, url: url)
            guard let id = notes.createNamed(in: place(folderPath), body: body, name: marker ? "_folder" : title) else { return }
            save(id, chromeID: chromeID, folderPath: folderPath, title: title, url: url, marker: marker)
        case .pull(let noteID, let chromeID, let folderPath, let title, let url, let marker):
            let folder = place(folderPath)
            if notes.note(noteID)?.folder != folder { notes.moveNote(noteID, toFolder: folder) }
            notes.replaceBody(noteID, with: marker ? "# _folder\n" : compose(title: title, url: url))
            save(noteID, chromeID: chromeID, folderPath: folderPath, title: title, url: url, marker: marker)
        case .link(let noteID, let chromeID, let baseHash):
            var link = integrations.links[noteID] ?? ExternalLink(integration: config.id, externalID: chromeID, target: "")
            link.baseHash = baseHash
            link.externalID = chromeID
            link.hidden = nil
            integrations.setLink(noteID, link)
        case .push(let noteID, let chromeID, let folderPath, let title, let url, let marker):
            let parent = try await parentID(marker ? parentPath(folderPath) : folderPath, folders: &folders)
            if marker {
                _ = try await BookmarksBridge.shared.roundTrip(["type": "update", "id": chromeID, "title": title])
            } else {
                _ = try await BookmarksBridge.shared.roundTrip(["type": "update", "id": chromeID, "title": title, "url": url])
            }
            if nodes.first(where: { $0.id == chromeID })?.parentId != parent {
                _ = try await BookmarksBridge.shared.roundTrip(["type": "move", "id": chromeID, "parentId": parent])
            }
            save(noteID, chromeID: chromeID, folderPath: folderPath, title: title, url: url, marker: marker)
        case .pushNew(let noteID, let folderPath, let title, let url, let marker):
            let parent = try await parentID(marker ? parentPath(folderPath) : folderPath, folders: &folders)
            var request: [String: Any] = ["type": "create", "parentId": parent, "title": marker ? (folderPath.split(separator: "/").last.map(String.init) ?? title) : title]
            if !marker && !url.isEmpty { request["url"] = url }
            let created = try await BookmarksBridge.shared.roundTrip(request)
            guard let chromeID = created["id"] as? String else { throw IntegrationError("Chrome did not return a bookmark id.") }
            if marker { folders[folderPath] = chromeID }
            save(noteID, chromeID: chromeID, folderPath: folderPath, title: title, url: url, marker: marker)
        case .deleteChrome(let noteID, let chromeID, _):
            let folder = nodes.first(where: { $0.id == chromeID })?.url == nil
            _ = try await BookmarksBridge.shared.roundTrip(["type": "remove", "id": chromeID, "folder": folder])
            var link = integrations.links[noteID] ?? ExternalLink(integration: config.id, externalID: "", target: "")
            link.externalID = ""
            link.hidden = true
            integrations.setLink(noteID, link)
        case .trashNote(let noteID, _):
            let existing = integrations.links[noteID]
            let folder = notes.note(noteID).map { $0.isTrashed ? (existing?.detail ?? "") : relative($0.folder, root: root) } ?? ""
            var link = existing ?? ExternalLink(integration: config.id, externalID: "", target: "")
            link.externalID = ""
            link.detail = folder
            link.hidden = true
            integrations.setLink(noteID, link)
            notes.trash(noteID)
        case .unlink(let noteID):
            integrations.setLink(noteID, nil)
        case .conflictCopy(let folderPath, let title, let url):
            let name = title + " (conflict copy)"
            notes.createNamed(in: place(folderPath), body: compose(title: name, url: url), name: name)
        }
    }

    private static func parentPath(_ folderPath: String) -> String {
        var parts = folderPath.split(separator: "/").map(String.init)
        _ = parts.popLast()
        return parts.joined(separator: "/")
    }

    @MainActor
    private static func parentID(_ folderPath: String, folders: inout [String: String]) async throws -> String {
        if folderPath.isEmpty { return "0" }
        try await ensure(folderPath, folders: &folders)
        guard let id = folders[folderPath] else { throw IntegrationError("Chrome is missing the folder \(folderPath).") }
        return id
    }

    @MainActor
    private static func ensure(_ folderPath: String, folders: inout [String: String]) async throws {
        var path = ""
        for part in folderPath.split(separator: "/").map(String.init) {
            let parent = path
            path = path.isEmpty ? part : "\(path)/\(part)"
            if folders[path] != nil { continue }
            let parentID = parent.isEmpty ? "0" : folders[parent]
            guard let parentID else { throw IntegrationError("Chrome is missing the folder \(parent).") }
            let created = try await BookmarksBridge.shared.roundTrip(["type": "create", "parentId": parentID, "title": part])
            guard let id = created["id"] as? String else { throw IntegrationError("Chrome did not create \(part).") }
            folders[path] = id
        }
    }
}
