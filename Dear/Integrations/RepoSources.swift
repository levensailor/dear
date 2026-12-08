import Foundation

/// A repository or folder that should have a note.
struct RemoteItem: Hashable {
    let id: String
    let name: String
    let url: String
    let detail: String
}

enum RepoSources {
    // MARK: Fetch

    static func items(for c: IntegrationConfig, token: String) async throws -> [RemoteItem] {
        switch c.kind {
        case .github: return try await githubRepos(token: token, forks: c.includeForks, archived: c.includeArchived)
        case .gitlab: return try await gitlabProjects(host: c.host, token: token, archived: c.includeArchived)
        case .dev: return try devFolders(c)
        default: return []
        }
    }

    private static func get(_ url: URL, headers: [String: String]) async throws -> (Any, HTTPURLResponse) {
        var req = URLRequest(url: url, timeoutInterval: 30)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.setValue("Dear", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw IntegrationError("No response from \(url.host ?? "server")") }
        switch http.statusCode {
        case 200..<300: break
        case 401: throw IntegrationError("The token was rejected. Create a new one and add the integration again.")
        case 403: throw IntegrationError("Access denied (\(url.host ?? "server") returned 403). Check the token's scopes.")
        default: throw IntegrationError("\(url.host ?? "Server") returned HTTP \(http.statusCode).")
        }
        return (try JSONSerialization.jsonObject(with: data), http)
    }

    private static func githubHeaders(_ token: String) -> [String: String] {
        ["Authorization": "Bearer \(token)", "Accept": "application/vnd.github+json", "X-GitHub-Api-Version": "2022-11-28"]
    }

    /// Validates a token and returns the account name.
    static func githubUser(token: String) async throws -> String {
        let (json, _) = try await get(URL(string: "https://api.github.com/user")!, headers: githubHeaders(token))
        guard let login = (json as? [String: Any])?["login"] as? String else { throw IntegrationError("Unexpected reply from GitHub.") }
        return login
    }

    static func githubRepos(token: String, forks: Bool, archived: Bool) async throws -> [RemoteItem] {
        var out: [RemoteItem] = []
        for page in 1...50 {
            let url = URL(string: "https://api.github.com/user/repos?per_page=100&page=\(page)&sort=full_name&affiliation=owner,collaborator,organization_member")!
            let (json, _) = try await get(url, headers: githubHeaders(token))
            let repos = json as? [[String: Any]] ?? []
            for r in repos {
                if !forks, r["fork"] as? Bool == true { continue }
                if !archived, r["archived"] as? Bool == true { continue }
                guard let id = r["id"] as? Int, let name = r["name"] as? String, let url = r["html_url"] as? String else { continue }
                out.append(RemoteItem(id: String(id), name: name, url: url, detail: r["description"] as? String ?? ""))
            }
            if repos.count < 100 { break }
        }
        return out
    }

    static func normalizedHost(_ host: String) -> String {
        var h = host.trimmingCharacters(in: .whitespacesAndNewlines)
        if h.isEmpty { h = "https://gitlab.com" }
        if !h.contains("://") { h = "https://" + h }
        while h.hasSuffix("/") { h.removeLast() }
        return h
    }

    static func gitlabUser(host: String, token: String) async throws -> String {
        guard let url = URL(string: normalizedHost(host) + "/api/v4/user") else { throw IntegrationError("That server address isn't valid.") }
        let (json, _) = try await get(url, headers: ["PRIVATE-TOKEN": token])
        guard let user = (json as? [String: Any])?["username"] as? String else { throw IntegrationError("Unexpected reply from GitLab.") }
        return user
    }

    static func gitlabProjects(host: String, token: String, archived: Bool) async throws -> [RemoteItem] {
        let base = normalizedHost(host)
        var out: [RemoteItem] = []
        for page in 1...50 {
            var s = base + "/api/v4/projects?membership=true&simple=true&order_by=name&sort=asc&per_page=100&page=\(page)"
            if !archived { s += "&archived=false" }
            guard let url = URL(string: s) else { throw IntegrationError("That server address isn't valid.") }
            let (json, _) = try await get(url, headers: ["PRIVATE-TOKEN": token])
            let projects = json as? [[String: Any]] ?? []
            for p in projects {
                guard let id = p["id"] as? Int, let name = p["name"] as? String, let url = p["web_url"] as? String else { continue }
                out.append(RemoteItem(id: String(id), name: name, url: url, detail: p["description"] as? String ?? ""))
            }
            if projects.count < 100 { break }
        }
        return out
    }

    static func resolveBookmark(_ c: IntegrationConfig) -> URL? {
        guard let data = c.bookmark else { return c.path.isEmpty ? nil : URL(fileURLWithPath: c.path, isDirectory: true) }
        var stale = false
        #if os(macOS)
        return try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale)
        #else
        return try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        #endif
    }

    /// Bookmark for a folder the user picked, so access survives relaunch in the sandbox.
    static func makeBookmark(_ url: URL) -> Data? {
        #if os(macOS)
        return (try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil))
            ?? (try? url.bookmarkData())
        #else
        return try? url.bookmarkData()
        #endif
    }

    static func devFolders(_ c: IntegrationConfig) throws -> [RemoteItem] {
        guard let root = resolveBookmark(c) else { throw IntegrationError("Dear lost access to \(c.path). Remove this integration and add it again.") }
        let scoped = root.startAccessingSecurityScopedResource()
        defer { if scoped { root.stopAccessingSecurityScopedResource() } }
        let urls = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        return urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map { RemoteItem(id: $0.lastPathComponent, name: $0.lastPathComponent, url: $0.path, detail: "") }
    }

    // MARK: Notes

    static func template(_ item: RemoteItem, kind: IntegrationKind) -> String {
        var s = "# \(item.name)\n\n"
        if kind == .dev {
            s += "`\((item.url as NSString).abbreviatingWithTildeInPath)`\n\n"
        } else {
            s += "<\(item.url)>\n\n"
        }
        if !item.detail.isEmpty { s += "> \(item.detail)\n\n" }
        s += "## Ideas\n\n\n## In progress\n\n\n## Next\n\n"
        return s
    }

    /// Gives every item a note: keeps existing links, adopts a same-titled note in the folder (for example one that
    /// synced from another device), otherwise creates one. Notes for items that disappear are left alone.
    @MainActor
    static func reconcile(_ items: [RemoteItem], config c: IntegrationConfig, notes: NoteStore, integrations: IntegrationStore) {
        var linked: [String: UUID] = [:]
        for (noteID, l) in integrations.links where l.integration == c.id {
            if let n = notes.note(noteID), !n.isTrashed { linked[l.externalID] = noteID } else { integrations.setLink(noteID, nil) }
        }
        let linkedNotes = Set(linked.values)
        var unlinkedByTitle: [String: [UUID]] = [:]
        for n in notes.notes where n.folder == c.folder && !linkedNotes.contains(n.id) {
            unlinkedByTitle[n.title, default: []].append(n.id)
        }
        for item in items {
            if let id = linked[item.id] {
                let l = integrations.links[id]
                if l?.target != item.url { integrations.setLink(id, ExternalLink(integration: c.id, externalID: item.id, target: item.url)) }
                continue
            }
            let id: UUID?
            if var same = unlinkedByTitle[item.name], !same.isEmpty {
                id = same.removeFirst()
                unlinkedByTitle[item.name] = same
            } else {
                id = notes.createNamed(in: c.folder, body: template(item, kind: c.kind))
            }
            if let id { integrations.setLink(id, ExternalLink(integration: c.id, externalID: item.id, target: item.url)) }
        }
    }
}
