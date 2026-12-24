import Foundation

/// Chrome side of the bookmark sync: the Dear Bookmarks extension reads and writes the tree.
extension BookmarkSync {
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
        case .conflictCopy(_, let folderPath, let title, let url):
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
