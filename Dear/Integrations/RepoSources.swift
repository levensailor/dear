import CryptoKit
import Foundation

/// A repository or folder that can have a note.
struct RemoteItem: Hashable, Identifiable {
    let id: String
    let name: String
    /// owner/name, shown in the chooser.
    let fullName: String
    let url: String
    let detail: String
    /// Owned by the signed-in account (not an organization, group or someone else).
    let personal: Bool
    let fork: Bool
    let archived: Bool
    let created: Date?
    let updated: Date?
    /// GitHub repository fields used by the repo card. Empty for other sources.
    var language: String?
    var stars: Int = 0
    var forks: Int = 0
    /// "public", "private", or "internal".
    var visibility: String = "public"
    var homepage: String = ""
    /// GitLab project list. Empty for other sources.
    var issues: Int = 0
    var mergeRequests: Int = 0
    /// success, failed, running, pending, canceled, skipped, or empty when the project has no pipeline.
    var pipeline: String = ""
    /// Owner, Maintainer, Developer, Reporter, or Guest.
    var role: String = ""
    /// Namespace display name, such as "Jeff Levensailor".
    var namespace: String = ""
}

struct RepoOverview: Equatable {
    var fullName: String
    var homepage: String
    var htmlURL: String
    var defaultBranch: String
    var branchCount: Int
    var tagCount: Int
    var releaseName: String
    var releaseDate: Date?
    var releaseURL: String
    var readme: String
    /// Prefix for raw images, without a trailing slash. GitHub or GitLab.
    var rawBase: String
    /// Prefix for the file's page on the host, without a trailing slash.
    var blobPrefix: String
}

/// A file fetched for the repository editor. An image has bytes; text is UTF-8; neither means it can't be shown.
struct RepoBlob: Equatable {
    var text: String?
    var image: Data?
    var imageType: String?
}

struct RepoEntry: Identifiable, Hashable {
    var path: String
    var name: String
    var isDirectory: Bool
    var htmlURL: String
    var id: String { path }
}

enum RepoSources {
    // MARK: Fetch

    static func items(for c: IntegrationConfig, token: String) async throws -> [RemoteItem] {
        switch c.kind {
        case .github: return try await githubRepos(token: token, account: c.account)
        case .gitlab: return try await gitlabProjects(host: c.host, token: token, account: c.account)
        case .dev: return try devFolders(c)
        case .readwise, .songs, .lightr, .inspiration, .prompts, .recipes, .skills, .accounts, .raindrop, .calendar, .house, .countdown, .topten, .gifts, .kanban, .mindmap, .vault, .wordpress: return []
        }
    }

    /// The items an integration shows, given its options (not yet its chosen subset).
    static func eligible(_ items: [RemoteItem], _ c: IntegrationConfig) -> [RemoteItem] {
        guard c.kind.isRepoHost else { return items }
        return items.filter { i in
            if !c.includeForks && i.fork { return false }
            if !c.includeArchived && i.archived { return false }
            switch c.ownership {
            case .all: return true
            case .personal: return i.personal
            case .team: return !i.personal
            }
        }
    }

    private static func get(_ url: URL, headers: [String: String]) async throws -> (Any, HTTPURLResponse) {
        var req = URLRequest(url: url, timeoutInterval: 30)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.setValue("Dear", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await APISession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw IntegrationError("No response from \(url.host ?? "server")") }
        switch http.statusCode {
        case 200..<300: break
        case 401: throw IntegrationError("The token was rejected. Create a new one and add the integration again.")
        case 403: throw IntegrationError("Access denied (\(url.host ?? "server") returned 403). Check the token's scopes.")
        default: throw IntegrationError("\(url.host ?? "Server") returned HTTP \(http.statusCode).")
        }
        return (try JSONSerialization.jsonObject(with: data), http)
    }

    private static let iso: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static func date(_ v: Any?) -> Date? {
        guard let s = v as? String else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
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

    static func githubRepos(token: String, account: String) async throws -> [RemoteItem] {
        var me = account
        if me.isEmpty { me = try await githubUser(token: token) }
        var out: [RemoteItem] = []
        for page in 1...50 {
            let url = URL(string: "https://api.github.com/user/repos?per_page=100&page=\(page)&sort=full_name&affiliation=owner,collaborator,organization_member")!
            let (json, _) = try await get(url, headers: githubHeaders(token))
            let repos = json as? [[String: Any]] ?? []
            for r in repos {
                guard let id = r["id"] as? Int, let name = r["name"] as? String, let url = r["html_url"] as? String else { continue }
                let owner = (r["owner"] as? [String: Any])?["login"] as? String ?? ""
                let visibility = (r["visibility"] as? String) ?? ((r["private"] as? Bool == true) ? "private" : "public")
                out.append(RemoteItem(id: String(id), name: name, fullName: r["full_name"] as? String ?? name, url: url,
                                      detail: r["description"] as? String ?? "",
                                      personal: owner.caseInsensitiveCompare(me) == .orderedSame,
                                      fork: r["fork"] as? Bool ?? false, archived: r["archived"] as? Bool ?? false,
                                      created: date(r["created_at"]), updated: date(r["pushed_at"]) ?? date(r["updated_at"]),
                                      language: r["language"] as? String, stars: jsonInt(r["stargazers_count"]), forks: jsonInt(r["forks_count"]),
                                      visibility: visibility, homepage: (r["homepage"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""))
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

    /// Full project details (not `simple`), which include whether a project is archived or a fork.
    static func gitlabProjects(host: String, token: String, account: String) async throws -> [RemoteItem] {
        let base = normalizedHost(host)
        var me = account
        if me.isEmpty { me = try await gitlabUser(host: host, token: token) }
        var out: [RemoteItem] = []
        for page in 1...50 {
            let s = base + "/api/v4/projects?membership=true&order_by=name&sort=asc&per_page=100&page=\(page)"
            guard let url = URL(string: s) else { throw IntegrationError("That server address isn't valid.") }
            let (json, _) = try await get(url, headers: ["PRIVATE-TOKEN": token])
            let projects = json as? [[String: Any]] ?? []
            for p in projects {
                guard let id = p["id"] as? Int, let name = p["name"] as? String, let url = p["web_url"] as? String else { continue }
                let ns = p["namespace"] as? [String: Any]
                let personal = (ns?["kind"] as? String) == "user" && ((ns?["path"] as? String) ?? "").caseInsensitiveCompare(me) == .orderedSame
                let namespace = (ns?["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                out.append(RemoteItem(id: String(id), name: p["path"] as? String ?? name, fullName: p["path_with_namespace"] as? String ?? name, url: url,
                                      detail: p["description"] as? String ?? "", personal: personal,
                                      fork: p["forked_from_project"] is [String: Any], archived: p["archived"] as? Bool ?? false,
                                      created: date(p["created_at"]), updated: date(p["last_activity_at"]),
                                      stars: jsonInt(p["star_count"]), forks: jsonInt(p["forks_count"]),
                                      visibility: p["visibility"] as? String ?? "private",
                                      issues: jsonInt(p["open_issues_count"]),
                                      role: gitlabRole(p), namespace: namespace.isEmpty ? (ns?["path"] as? String ?? "") : namespace))
            }
            if projects.count < 100 { break }
        }
        return await gitlabSignals(out, host: base, token: token)
    }

    /// Latest pipeline and the number of open merge requests. Failures stay blank so the project list still appears.
    private static func gitlabSignals(_ projects: [RemoteItem], host: String, token: String) async -> [RemoteItem] {
        var result = projects
        let headers = ["PRIVATE-TOKEN": token]
        var index = 0
        while index < result.count {
            let end = min(index + 6, result.count)
            await withTaskGroup(of: (Int, String, Int).self) { group in
                for offset in index..<end {
                    let id = result[offset].id
                    group.addTask {
                        async let pipeline = gitlabPipeline(host: host, id: id, headers: headers)
                        async let requests = gitlabMergeRequests(host: host, id: id, headers: headers)
                        return (offset, await pipeline, await requests)
                    }
                }
                for await item in group {
                    result[item.0].pipeline = item.1
                    result[item.0].mergeRequests = item.2
                }
            }
            index = end
        }
        return result
    }

    private static func gitlabPipeline(host: String, id: String, headers: [String: String]) async -> String {
        guard let url = URL(string: "\(host)/api/v4/projects/\(id)/pipelines?per_page=1&order_by=id&sort=desc"),
              let (data, _) = await fetch(url, headers: headers),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              let status = rows.first?["status"] as? String else { return "" }
        return status
    }

    private static func gitlabMergeRequests(host: String, id: String, headers: [String: String]) async -> Int {
        guard let url = URL(string: "\(host)/api/v4/projects/\(id)/merge_requests?state=opened&per_page=1"),
              let (data, response) = await fetch(url, headers: headers) else { return 0 }
        if let total = response.value(forHTTPHeaderField: "X-Total"), let count = Int(total) { return count }
        return (try? JSONSerialization.jsonObject(with: data) as? [[String: Any]])?.count ?? 0
    }

    private static func gitlabRole(_ project: [String: Any]) -> String {
        let permissions = project["permissions"] as? [String: Any]
        let projectLevel = ((permissions?["project_access"] as? [String: Any])?["access_level"] as? NSNumber)?.intValue ?? 0
        let groupLevel = ((permissions?["group_access"] as? [String: Any])?["access_level"] as? NSNumber)?.intValue ?? 0
        switch max(projectLevel, groupLevel) {
        case 50: return "Owner"
        case 40: return "Maintainer"
        case 30: return "Developer"
        case 20: return "Reporter"
        case 10: return "Guest"
        default: return ""
        }
    }

    private static func fetch(_ url: URL, headers: [String: String]) async -> (Data, HTTPURLResponse)? {
        var req = URLRequest(url: url, timeoutInterval: 20)
        for (key, value) in headers { req.setValue(value, forHTTPHeaderField: key) }
        req.setValue("Dear", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await APISession.shared.data(for: req),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { return nil }
        return (data, http)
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
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .creationDateKey, .contentModificationDateKey]
        let urls = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
        func mtime(_ u: URL) -> Date? { try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
        return urls.compactMap { u in
            guard let rv = try? u.resourceValues(forKeys: keys), rv.isDirectory == true else { return nil }
            // Last updated: the latest of the folder itself and its git activity (commits, checkouts, staging).
            let updated = [rv.contentModificationDate, mtime(u.appendingPathComponent(".git/logs/HEAD")), mtime(u.appendingPathComponent(".git/index"))]
                .compactMap { $0 }.max()
            return RemoteItem(id: u.lastPathComponent, name: u.lastPathComponent, fullName: u.lastPathComponent, url: u.path, detail: "",
                              personal: true, fork: false, archived: false, created: rv.creationDate, updated: updated)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// The project directory for a Dev note, which must stay inside the bookmarked dev folder.
    static func devProject(_ root: URL, target: String) throws -> URL {
        let base = root.standardizedFileURL.resolvingSymlinksInPath()
        let project = URL(fileURLWithPath: target, isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
        let prefix = base.path.hasSuffix("/") ? base.path : base.path + "/"
        guard project.path == base.path || project.path.hasPrefix(prefix) else {
            throw IntegrationError("That project is outside the dev folder.")
        }
        var directory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: project.path, isDirectory: &directory), directory.boolValue else {
            throw IntegrationError("The project folder is not on this Mac anymore.")
        }
        return project
    }

    static func devEntries(_ project: URL, path: String) throws -> [RepoEntry] {
        let folder = try devChild(project, path, directory: true)
        let urls = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])
        return urls.compactMap { url in
            let name = url.lastPathComponent
            if name == "node_modules" { return nil }
            let directory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            let relative = path.isEmpty ? name : "\(path)/\(name)"
            return RepoEntry(path: relative, name: name, isDirectory: directory, htmlURL: "")
        }
        .sorted {
            if $0.isDirectory != $1.isDirectory { return $0.isDirectory && !$1.isDirectory }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }

    static func devFile(_ project: URL, path: String) throws -> RepoBlob {
        let file = try devChild(project, path, directory: false)
        let data = try Data(contentsOf: file)
        let ext = file.pathExtension.lowercased()
        if ["png", "jpg", "jpeg", "gif", "webp", "bmp", "ico", "heic"].contains(ext) {
            return RepoBlob(text: nil, image: data, imageType: ext)
        }
        if data.count <= 1_000_000, !data.contains(0), let text = String(data: data, encoding: .utf8) {
            return RepoBlob(text: text, image: nil, imageType: nil)
        }
        return RepoBlob(text: nil, image: nil, imageType: nil)
    }

    static func devWrite(_ project: URL, path: String, text: String) throws {
        let file = try devChild(project, path, directory: false)
        guard FileManager.default.fileExists(atPath: file.path) else { throw IntegrationError("That file is not in the project anymore.") }
        guard let data = text.data(using: .utf8) else { throw IntegrationError("This file can't be saved as text.") }
        try data.write(to: file, options: .atomic)
    }

    private static func devChild(_ project: URL, _ relative: String, directory: Bool) throws -> URL {
        let root = project.standardizedFileURL.resolvingSymlinksInPath()
        var url = root
        for part in relative.split(separator: "/") where !part.isEmpty {
            if part == "." || part == ".." { throw IntegrationError("That file is outside the project.") }
            url = url.appendingPathComponent(String(part))
        }
        if relative.isEmpty { return root }
        let resolved = url.standardizedFileURL.resolvingSymlinksInPath()
        let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
        guard resolved.path == root.path || resolved.path.hasPrefix(prefix) else {
            throw IntegrationError("That file is outside the project.")
        }
        if directory {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: resolved.path, isDirectory: &isDirectory), isDirectory.boolValue else {
                throw IntegrationError("That folder is not in the project anymore.")
            }
        }
        return resolved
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
        if kind == .github || kind == .gitlab { s = stamped(s, item, gitlab: kind == .gitlab) }
        return s
    }

    /// A one-line comment the web reads so a repository card does not depend on a browser token.
    static func repoPath(_ body: String) -> String {
        guard let start = body.range(of: "\"fullName\":\"") else { return "" }
        let rest = body[start.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return "" }
        return String(rest[..<end])
    }

    /// Host and `owner/name` from the stamp. Empty when the note is not a repository card.
    static func repoIdentity(_ body: String) -> String {
        let name = repoPath(body).lowercased()
        guard name.contains("/") else { return "" }
        let host = body.contains("\"host\":\"gitlab\"") ? "gitlab" : "github"
        return "\(host)\u{0}\(name)"
    }

    /// The card still has only the title, link, quote, headings, and stamp.
    /// Writing under Ideas, In progress, or Next keeps the note. A description above those headings does not.
    static func repoCardIsBlank(_ body: String) -> Bool {
        let parts = body.components(separatedBy: "\n## ")
        guard parts.count > 1 else {
            var text = body
            if let range = text.range(of: #"<!-- dear-repo \{.*?\} -->"#, options: .regularExpression) {
                text.removeSubrange(range)
            }
            return text.split(whereSeparator: \.isNewline).allSatisfy { line in
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                return trimmed.isEmpty || trimmed.hasPrefix("#") || trimmed.hasPrefix(">")
                    || trimmed.hasPrefix("<http://") || trimmed.hasPrefix("<https://")
            }
        }
        return parts.dropFirst().allSatisfy { section in
            var text = section
            if let range = text.range(of: #"<!-- dear-repo \{.*?\} -->"#, options: .regularExpression) {
                text.removeSubrange(range)
            }
            return text.split(whereSeparator: \.isNewline).dropFirst().allSatisfy {
                $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
        }
    }

    /// One CloudKit record for a repository, so every client writes the same note.
    static func repoNoteID(gitlabHost: String?, fullName: String) -> UUID {
        let name = gitlabHost == nil
            ? "github\u{0}\(fullName.lowercased())"
            : "gitlab\u{0}\(normalizedHost(gitlabHost!).lowercased())\u{0}\(fullName.lowercased())"
        let namespace = UUID(uuidString: "9B1C2D3E-4F50-4617-8899-AABBCCDDEEFF")!
        var data = withUnsafeBytes(of: namespace.uuid) { Data($0) }
        data.append(Data(name.utf8))
        var digest = Array(Insecure.SHA1.hash(data: data).prefix(16))
        digest[6] = (digest[6] & 0x0F) | 0x50
        digest[8] = (digest[8] & 0x3F) | 0x80
        return UUID(uuid: (digest[0], digest[1], digest[2], digest[3], digest[4], digest[5], digest[6], digest[7], digest[8], digest[9], digest[10], digest[11], digest[12], digest[13], digest[14], digest[15]))
    }

    static func stamped(_ body: String, _ item: RemoteItem, gitlab: Bool = false) -> String {
        var fields = "\"fullName\":\(jsonString(item.fullName)),\"language\":\(jsonString(item.language ?? "")),\"stars\":\(item.stars),\"forks\":\(item.forks),\"visibility\":\(jsonString(item.visibility)),\"homepage\":\(jsonString(item.homepage))"
        if gitlab {
            let created = item.created.map { iso.string(from: $0) } ?? ""
            fields += ",\"host\":\"gitlab\",\"namespace\":\(jsonString(item.namespace)),\"role\":\(jsonString(item.role)),\"issues\":\(item.issues),\"mergeRequests\":\(item.mergeRequests),\"pipeline\":\(jsonString(item.pipeline)),\"created\":\(jsonString(created))"
        }
        let line = "<!-- dear-repo {\(fields)} -->"
        if let range = body.range(of: #"<!-- dear-repo \{.*?\} -->"#, options: .regularExpression) {
            var next = body
            next.replaceSubrange(range, with: line)
            return next
        }
        return body.hasSuffix("\n") ? body + line + "\n" : body + "\n" + line + "\n"
    }

    @MainActor
    private static func stampNote(_ id: UUID, _ item: RemoteItem, config: IntegrationConfig, notes: NoteStore) {
        guard config.kind == .github || config.kind == .gitlab else { return }
        let current = notes.currentBody(id)
        let next = stamped(current, item, gitlab: config.kind == .gitlab)
        if next != current { notes.replaceBody(id, with: next) }
    }

    private static func jsonString(_ value: String) -> String {
        var out = "\""
        for scalar in value.unicodeScalars {
            switch scalar {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n", "\r": out += " "
            case "<": out += "\\u003c"
            case ">": out += "\\u003e"
            default: out.unicodeScalars.append(scalar)
            }
        }
        out += "\""
        return out
    }

    private static func link(_ c: IntegrationConfig, _ item: RemoteItem) -> ExternalLink {
        var link = ExternalLink(integration: c.id, externalID: item.id, target: item.url, created: item.created, updated: item.updated)
        link.fullName = item.fullName
        link.detail = item.detail
        link.language = item.language
        link.stars = item.stars
        link.forks = item.forks
        link.visibility = item.visibility
        link.homepage = item.homepage
        link.namespace = item.namespace.isEmpty ? nil : item.namespace
        link.role = item.role.isEmpty ? nil : item.role
        link.issues = item.issues
        link.mergeRequests = item.mergeRequests
        link.pipeline = item.pipeline.isEmpty ? nil : item.pipeline
        return link
    }

    static func githubFullName(from url: String) -> String? {
        guard let parts = URL(string: url)?.path.split(separator: "/").prefix(2), parts.count == 2 else { return nil }
        return parts.map(String.init).joined(separator: "/")
    }

    /// README, counts, and the latest release for the repository page.
    /// Reads the repository, branch list, tag list, latest release, and raw README from the GitHub REST API.
    static func githubOverview(token: String, fullName: String) async throws -> RepoOverview {
        let headers = githubHeaders(token)
        let repoURL = try githubURL(fullName, path: "")
        let branchURL = try githubURL(fullName, path: "/branches", query: "per_page=100")
        let tagURL = try githubURL(fullName, path: "/tags", query: "per_page=100")
        let releaseURL = try githubURL(fullName, path: "/releases/latest")
        let readmeURL = try githubURL(fullName, path: "/readme")
        var raw = headers
        raw["Accept"] = "application/vnd.github.raw"
        async let repo = request(repoURL, headers: headers)
        async let branches = request(branchURL, headers: headers)
        async let tags = request(tagURL, headers: headers)
        async let release = request(releaseURL, headers: headers)
        async let readme = request(readmeURL, headers: raw)
        let repoResult = try await repo
        let branchResult = try await branches
        let tagResult = try await tags
        let releaseResult = try await release
        let readmeResult = try await readme
        let repoJSON = try jsonObject(repoResult)
        let branchRows = try jsonArray(branchResult)
        let tagRows = try jsonArray(tagResult)
        var releaseName = ""
        var releaseDate: Date?
        var releasePage = ""
        if releaseResult.status == 200, let object = try? JSONSerialization.jsonObject(with: releaseResult.data) as? [String: Any] {
            let named = (object["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            releaseName = named.isEmpty ? (object["tag_name"] as? String ?? "") : named
            releaseDate = date(object["published_at"])
            releasePage = object["html_url"] as? String ?? ""
        }
        let readmeText = readmeResult.status == 200 ? (String(data: readmeResult.data, encoding: .utf8) ?? "") : ""
        let branch = (repoJSON?["default_branch"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return RepoOverview(fullName: fullName,
                            homepage: (repoJSON?["homepage"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
                            htmlURL: repoJSON?["html_url"] as? String ?? "",
                            defaultBranch: branch.isEmpty ? "HEAD" : branch,
                            branchCount: branchRows?.count ?? 0,
                            tagCount: tagRows?.count ?? 0,
                            releaseName: releaseName, releaseDate: releaseDate, releaseURL: releasePage, readme: readmeText,
                            rawBase: rawFileURL(fullName: fullName, branch: branch.isEmpty ? "HEAD" : branch, path: ""),
                            blobPrefix: "https://github.com/\(fullName)/blob/\(branch.isEmpty ? "HEAD" : branch)")
    }

    /// The file's bytes. Images come back as data; other UTF-8 files as text.
    static func githubFile(token: String, fullName: String, path: String) async throws -> RepoBlob {
        let suffix = path.split(separator: "/").map { pathEscape(String($0)) }.joined(separator: "/")
        var headers = githubHeaders(token)
        headers["Accept"] = "application/vnd.github.raw"
        let result = try await request(try githubURL(fullName, path: "/contents/\(suffix)"), headers: headers)
        guard result.status == 200 else { throw IntegrationError("That file isn't available.") }
        let ext = (path as NSString).pathExtension.lowercased()
        let images = ["png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "gif": "image/gif", "webp": "image/webp", "bmp": "image/bmp", "ico": "image/x-icon"]
        if let mime = images[ext] {
            guard result.data.count <= 2_000_000 else { throw IntegrationError("That image is too large to preview.") }
            return RepoBlob(text: nil, image: result.data, imageType: mime)
        }
        guard result.data.count <= 1_000_000, !result.data.contains(0), let text = String(data: result.data, encoding: .utf8) else {
            return RepoBlob(text: nil, image: nil, imageType: nil)
        }
        return RepoBlob(text: text, image: nil, imageType: nil)
    }

    /// README, counts, and the latest release for a GitLab project page.
    static func gitlabOverview(token: String, host: String, projectID: String, fullName: String) async throws -> RepoOverview {
        let headers = ["PRIVATE-TOKEN": token]
        async let project = request(try gitlabURL(host, projectID, path: ""), headers: headers)
        async let branches = request(try gitlabURL(host, projectID, path: "/repository/branches", query: "per_page=100"), headers: headers)
        async let tags = request(try gitlabURL(host, projectID, path: "/repository/tags", query: "per_page=100"), headers: headers)
        async let releases = request(try gitlabURL(host, projectID, path: "/releases", query: "per_page=1"), headers: headers)
        let projectResult = try await project
        let branchResult = try await branches
        let tagResult = try await tags
        let releaseResult = try await releases
        let projectJSON = try jsonObject(projectResult)
        let namedBranch = (projectJSON?["default_branch"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let branch = namedBranch.isEmpty ? "HEAD" : namedBranch
        var readmeText = ""
        for name in ["README.md", "README.markdown", "README"] {
            let result = try await request(try gitlabURL(host, projectID, path: "/repository/files/\(gitlabEncode(name))/raw", query: "ref=\(pathEscape(branch))"), headers: headers)
            if result.status == 200, let text = String(data: result.data, encoding: .utf8), !text.isEmpty {
                readmeText = text
                break
            }
        }
        var releaseName = ""
        var releaseDate: Date?
        var releasePage = ""
        if releaseResult.status == 200, let rows = try? JSONSerialization.jsonObject(with: releaseResult.data) as? [[String: Any]], let object = rows.first {
            let named = (object["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let tag = object["tag_name"] as? String ?? ""
            releaseName = named.isEmpty ? tag : named
            releaseDate = date(object["released_at"]) ?? date(object["created_at"])
            if !tag.isEmpty { releasePage = "\(normalizedHost(host))/\(fullName)/-/releases/\(tag)" }
        }
        let base = normalizedHost(host)
        return RepoOverview(fullName: fullName,
                            homepage: "",
                            htmlURL: projectJSON?["web_url"] as? String ?? "\(base)/\(fullName)",
                            defaultBranch: branch,
                            branchCount: (try jsonArray(branchResult))?.count ?? 0,
                            tagCount: (try jsonArray(tagResult))?.count ?? 0,
                            releaseName: releaseName, releaseDate: releaseDate, releaseURL: releasePage, readme: readmeText,
                            rawBase: "\(base)/\(fullName)/-/raw/\(branch)",
                            blobPrefix: "\(base)/\(fullName)/-/blob/\(branch)")
    }

    static func gitlabContents(token: String, host: String, projectID: String, fullName: String, path: String) async throws -> [RepoEntry] {
        var query = "per_page=100"
        if !path.isEmpty, let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) { query += "&path=\(encoded)" }
        let headers = ["PRIVATE-TOKEN": token]
        let result = try await request(try gitlabURL(host, projectID, path: "/repository/tree", query: query), headers: headers)
        guard result.status == 200, let rows = try? JSONSerialization.jsonObject(with: result.data) as? [[String: Any]] else { return [] }
        let base = normalizedHost(host)
        let entries = rows.compactMap { row -> RepoEntry? in
            guard let name = row["name"] as? String, let itemPath = row["path"] as? String else { return nil }
            let directory = (row["type"] as? String) == "tree"
            return RepoEntry(path: itemPath, name: name, isDirectory: directory, htmlURL: "\(base)/\(fullName)/-/\(directory ? "tree" : "blob")/HEAD/\(itemPath)")
        }
        return entries.sorted { a, b in
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    static func gitlabFile(token: String, host: String, projectID: String, path: String) async throws -> RepoBlob {
        let headers = ["PRIVATE-TOKEN": token]
        let result = try await request(try gitlabURL(host, projectID, path: "/repository/files/\(gitlabEncode(path))/raw"), headers: headers)
        guard result.status == 200 else { throw IntegrationError("That file isn't available.") }
        return fileBlob(result.data, path: path)
    }

    private static func gitlabURL(_ host: String, _ projectID: String, path: String, query: String = "") throws -> URL {
        let id = projectID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? projectID
        var address = "\(normalizedHost(host))/api/v4/projects/\(id)\(path)"
        if !query.isEmpty { address += "?\(query)" }
        guard !projectID.isEmpty, let url = URL(string: address) else { throw IntegrationError("That project isn't valid.") }
        return url
    }

    private static func gitlabEncode(_ path: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._")
        return path.split(separator: "/").map { String($0).addingPercentEncoding(withAllowedCharacters: allowed) ?? String($0) }.joined(separator: "%2F")
    }

    private static func fileBlob(_ data: Data, path: String) -> RepoBlob {
        let ext = (path as NSString).pathExtension.lowercased()
        let images = ["png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "gif": "image/gif", "webp": "image/webp", "bmp": "image/bmp", "ico": "image/x-icon"]
        if let mime = images[ext] {
            return data.count <= 2_000_000 ? RepoBlob(text: nil, image: data, imageType: mime) : RepoBlob(text: nil, image: nil, imageType: nil)
        }
        guard data.count <= 1_000_000, !data.contains(0), let text = String(data: data, encoding: .utf8) else {
            return RepoBlob(text: nil, image: nil, imageType: nil)
        }
        return RepoBlob(text: text, image: nil, imageType: nil)
    }

    /// Resolves a markdown link or image against the file's folder. Web and mail addresses are left alone.
    static func joinRepoPath(directory: String, destination: String) -> String? {
        var raw = destination.trimmingCharacters(in: .whitespaces)
        if raw.hasPrefix("<"), let end = raw.dropFirst().firstIndex(of: ">") {
            raw = String(raw[raw.index(after: raw.startIndex)..<end])
        }
        if let space = raw.firstIndex(of: " ") {
            let title = raw[raw.index(after: space)...]
            if title.hasPrefix("\"") || title.hasPrefix("'") { raw = String(raw[..<space]) }
        }
        raw = raw.trimmingCharacters(in: .whitespaces)
        if raw.isEmpty || raw.hasPrefix("#") { return nil }
        let lower = raw.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("mailto:") { return nil }
        let cut = raw.split(separator: "#", maxSplits: 1).first.map(String.init) ?? raw
        let path = cut.split(separator: "?", maxSplits: 1).first.map(String.init) ?? cut
        var parts = path.hasPrefix("/") ? [String]() : directory.split(separator: "/").map(String.init)
        for part in path.split(separator: "/") {
            if part.isEmpty || part == "." { continue }
            if part == ".." {
                if parts.isEmpty { return nil }
                parts.removeLast()
                continue
            }
            parts.append(String(part))
        }
        return parts.joined(separator: "/")
    }

    static func rawFileURL(fullName: String, branch: String, path: String) -> String {
        let bits = fullName.split(separator: "/", maxSplits: 1).map(String.init)
        guard bits.count == 2 else { return "" }
        let segments = [bits[0], bits[1], branch.isEmpty ? "HEAD" : branch] + path.split(separator: "/").map(String.init)
        return "https://raw.githubusercontent.com/" + segments.map(pathEscape).joined(separator: "/")
    }

    /// Points relative images at `rawBase` and relative links at `repo-file.dear`, which the editor opens.
    static func rewriteRepoMarkdown(_ markdown: String, directory: String, rawBase: String) -> String {
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var fence: String?
        return lines.map { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                let marker = trimmed.hasPrefix("```") ? "```" : "~~~"
                if fence == nil { fence = marker }
                else if trimmed.hasPrefix(fence!) { fence = nil }
                return line
            }
            guard fence == nil else { return line }
            let images = rewriteDestinations(line, pattern: #"!\[(?:\\[^\n]|[^\]\\\n])*\]\(([^)\n]+)\)"#, directory: directory, rawBase: rawBase, images: true)
            return rewriteDestinations(images, pattern: #"\[(?:\\[^\n]|[^\]\\\n])*\]\(([^)\n]+)\)"#, directory: directory, rawBase: rawBase, images: false)
        }.joined(separator: "\n")
    }

    private static func rewriteDestinations(_ line: String, pattern: String, directory: String, rawBase: String, images: Bool) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return line }
        let ns = line as NSString
        let matches = regex.matches(in: line, range: NSRange(location: 0, length: ns.length))
        let result = NSMutableString(string: line)
        for match in matches.reversed() {
            guard match.numberOfRanges > 1, match.range(at: 1).location != NSNotFound else { continue }
            if !images, match.range.location > 0, ns.character(at: match.range.location - 1) == 0x21 { continue }
            let before = ns.substring(to: match.range.location)
            if before.filter({ $0 == "`" }).count % 2 == 1 { continue }
            let dest = ns.substring(with: match.range(at: 1))
            guard let joined = joinRepoPath(directory: directory, destination: dest), !joined.isEmpty else { continue }
            let replacement = images ? rawJoin(rawBase, joined) : repoFileURL(joined)
            guard !replacement.isEmpty else { continue }
            result.replaceCharacters(in: match.range(at: 1), with: replacement)
        }
        return result as String
    }

    private static func rawJoin(_ base: String, _ path: String) -> String {
        guard !base.isEmpty else { return "" }
        let encoded = path.split(separator: "/").map { pathEscape(String($0)) }.joined(separator: "/")
        return base + "/" + encoded
    }

    private static func repoFileURL(_ path: String) -> String {
        let encoded = path.split(separator: "/").map { pathEscape(String($0)) }.joined(separator: "/")
        return "https://repo-file.dear/\(encoded)"
    }

    static func githubContents(token: String, fullName: String, path: String) async throws -> [RepoEntry] {
        let suffix = path.split(separator: "/").map { pathEscape(String($0)) }.joined(separator: "/")
        let result = try await request(try githubURL(fullName, path: "/contents" + (suffix.isEmpty ? "" : "/\(suffix)")), headers: githubHeaders(token))
        guard result.status == 200, let rows = try? JSONSerialization.jsonObject(with: result.data) as? [[String: Any]] else { return [] }
        let entries = rows.compactMap { row -> RepoEntry? in
            guard let name = row["name"] as? String, let path = row["path"] as? String else { return nil }
            return RepoEntry(path: path, name: name, isDirectory: (row["type"] as? String) == "dir", htmlURL: row["html_url"] as? String ?? "")
        }
        return entries.sorted { a, b in
            if a.isDirectory != b.isDirectory { return a.isDirectory }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    private static func githubURL(_ fullName: String, path: String, query: String = "") throws -> URL {
        let parts = fullName.split(separator: "/", maxSplits: 1).map(String.init)
        var address = "https://api.github.com/repos/\(pathEscape(parts.count == 2 ? parts[0] : ""))/\(pathEscape(parts.count == 2 ? parts[1] : ""))\(path)"
        if !query.isEmpty { address += "?\(query)" }
        guard parts.count == 2, let url = URL(string: address) else { throw IntegrationError("That repository name isn't valid.") }
        return url
    }

    private static func pathEscape(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? value
    }

    private static func jsonInt(_ value: Any?) -> Int { (value as? NSNumber)?.intValue ?? 0 }

    private static func jsonObject(_ result: (data: Data, status: Int)) throws -> [String: Any]? {
        guard result.status == 200 else { return nil }
        return try JSONSerialization.jsonObject(with: result.data) as? [String: Any]
    }

    private static func jsonArray(_ result: (data: Data, status: Int)) throws -> [[String: Any]]? {
        guard result.status == 200 else { return nil }
        return try JSONSerialization.jsonObject(with: result.data) as? [[String: Any]]
    }

    /// Like `get`, and keeps HTTP 404 so a missing README or release can be shown as empty.
    private static func request(_ url: URL, headers: [String: String]) async throws -> (data: Data, status: Int) {
        var req = URLRequest(url: url, timeoutInterval: 30)
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.setValue("Dear", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await APISession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw IntegrationError("No response from \(url.host ?? "server")") }
        switch http.statusCode {
        case 200..<300, 404: return (data, http.statusCode)
        case 401: throw IntegrationError("The token was rejected. Create a new one and add the integration again.")
        case 403: throw IntegrationError("Access denied (\(url.host ?? "server") returned 403). Check the token's scopes.")
        default: throw IntegrationError("\(url.host ?? "Server") returned HTTP \(http.statusCode).")
        }
    }

    /// Makes the folder match the chosen items: new items are chosen if "include new" is on; chosen items get a note
    /// (adopted from a same-titled note, or created); items no longer chosen, or missing from a completed
    /// repository list, move their note to the Trash, still linked and marked hidden, so choosing them again
    /// brings the note back. A note the user trashed stays in the Trash, and its repository is unchosen.
    /// An empty repository list removes nothing, so a failed read cannot clear the folder.
    @MainActor
    static func reconcile(_ all: [RemoteItem], config: IntegrationConfig, notes: NoteStore, integrations: IntegrationStore) {
        if config.kind == .github || config.kind == .gitlab { notes.collapseDuplicateRepositories() }
        var c = config
        if c.kind.isRepoHost {
            for item in all where !c.known.contains(item.id) {
                c.known.insert(item.id)
                if c.autoInclude { c.selected.insert(item.id) }
            }
            let known = c.known, selected = c.selected
            integrations.update(c.id) { $0.known = known; $0.selected = selected }
        }
        let shown = eligible(all, c).filter { !c.kind.isRepoHost || c.selected.contains($0.id) }
        let shownIDs = Set(shown.map(\.id))
        let allIDs = Set(all.map(\.id))

        var linked: [String: UUID] = [:]
        var missingIDs: Set<String> = []
        for (noteID, l) in integrations.links where l.integration == c.id {
            guard let n = notes.note(noteID) else { integrations.setLink(noteID, nil); continue }   // deleted for good
            linked[l.externalID] = noteID
            let missing = c.kind.isRepoHost && !all.isEmpty && !allIDs.contains(l.externalID)
            if missing { missingIDs.insert(l.externalID) }
            if (missing || (allIDs.contains(l.externalID) && !shownIDs.contains(l.externalID))) && !n.isTrashed {
                notes.trash(noteID)
                var hidden = l
                hidden.hidden = true
                integrations.setLink(noteID, hidden)
            }
        }
        if !missingIDs.isEmpty {
            integrations.update(c.id) { $0.selected.subtract(missingIDs) }
        }
        // Trashed by the user: respect it.
        var userTrashed: Set<String> = []
        for (ext, noteID) in linked where shownIDs.contains(ext) {
            if notes.note(noteID)?.isTrashed == true && integrations.links[noteID]?.hidden != true { userTrashed.insert(ext) }
        }
        if c.kind.isRepoHost && !userTrashed.isEmpty {
            integrations.update(c.id) { $0.selected.subtract(userTrashed) }
        }
        let linkedNotes = Set(linked.values)
        if c.kind.isRepoHost && !all.isEmpty {
            let live = Set(all.map { $0.fullName.lowercased() })
            for note in notes.notes where note.folder == c.folder && !note.isTrashed && !linkedNotes.contains(note.id) {
                let path = repoPath(notes.currentBody(note.id))
                if path.contains("/"), !live.contains(path.lowercased()) { notes.trash(note.id) }
            }
        }
        var unlinkedByTitle: [String: [UUID]] = [:]
        var unlinkedByRepo: [String: [UUID]] = [:]
        for n in notes.notes where n.folder == c.folder && !linkedNotes.contains(n.id) {
            unlinkedByTitle[n.title, default: []].append(n.id)
            let identity = repoIdentity(notes.currentBody(n.id))
            if !identity.isEmpty { unlinkedByRepo[identity, default: []].append(n.id) }
        }
        for item in shown {
            if let id = linked[item.id] {
                if userTrashed.contains(item.id) { continue }
                if notes.note(id)?.isTrashed == true { notes.moveNote(id, toFolder: c.folder) }
                var l = link(c, item)
                l.baseHash = integrations.links[id]?.baseHash
                integrations.setLink(id, l)
                stampNote(id, item, config: c, notes: notes)
                continue
            }
            let id: UUID?
            let repoKey = "\(c.kind == .gitlab ? "gitlab" : "github")\u{0}\(item.fullName.lowercased())"
            if c.kind == .github || c.kind == .gitlab, var same = unlinkedByRepo[repoKey], !same.isEmpty {
                id = same.removeFirst()
                unlinkedByRepo[repoKey] = same
            } else if var same = unlinkedByTitle[item.name], !same.isEmpty {
                id = same.removeFirst()
                unlinkedByTitle[item.name] = same
            } else {
                let stable: UUID? = (c.kind == .github || c.kind == .gitlab)
                    ? repoNoteID(gitlabHost: c.kind == .gitlab ? c.host : nil, fullName: item.fullName)
                    : nil
                id = notes.createNamed(in: c.folder, body: template(item, kind: c.kind), id: stable)
            }
            if let id {
                if var titled = unlinkedByTitle[item.name] {
                    titled.removeAll { $0 == id }
                    unlinkedByTitle[item.name] = titled
                }
                for key in Array(unlinkedByRepo.keys) {
                    guard var same = unlinkedByRepo[key] else { continue }
                    same.removeAll { $0 == id }
                    unlinkedByRepo[key] = same
                }
                integrations.setLink(id, link(c, item))
                stampNote(id, item, config: c, notes: notes)
            }
        }
        if c.kind == .github || c.kind == .gitlab { notes.collapseDuplicateRepositories() }
    }
}
