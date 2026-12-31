import Foundation

/// Downloads a skill folder from a pasted GitHub, GitLab, or SKILL.md address.
enum SkillInstall {
    enum Source: Equatable {
        case github(owner: String, repo: String, ref: String, path: String)
        case gitlab(origin: String, project: String, ref: String, path: String)
        case raw(URL)
    }

    struct Installed {
        var name: String
        var files: [SkillFiles.File]
    }

    struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    static func parse(_ raw: String) throws -> Source {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http" else {
            throw Problem("Enter a skill URL.")
        }
        let host = url.host?.lowercased() ?? ""
        let parts = url.path.split(separator: "/").map { String($0).removingPercentEncoding ?? String($0) }

        if host == "github.com" || host == "www.github.com" {
            guard parts.count >= 2 else { throw Problem("That GitHub address does not name a repository.") }
            let owner = parts[0]
            let repo = parts[1].replacingOccurrences(of: ".git", with: "", options: [.caseInsensitive, .anchored])
            if parts.count >= 3, parts[2] == "tree" || parts[2] == "blob" {
                guard parts.count >= 4, !parts[3].isEmpty else { throw Problem("That GitHub address is missing a branch.") }
                var path = parts.dropFirst(4).joined(separator: "/")
                if parts[2] == "blob" { path = parent(of: path) }
                return .github(owner: owner, repo: repo, ref: parts[3], path: path)
            }
            return .github(owner: owner, repo: repo, ref: "", path: "")
        }

        if host == "raw.githubusercontent.com" {
            guard parts.count >= 4 else { throw Problem("That raw GitHub address is incomplete.") }
            let path = parent(of: parts.dropFirst(3).joined(separator: "/"))
            return .github(owner: parts[0], repo: parts[1], ref: parts[2], path: path)
        }

        if let dash = parts.firstIndex(of: "-"), dash >= 2, parts.count > dash + 1,
           ["tree", "blob", "raw"].contains(parts[dash + 1]) {
            let project = parts[..<dash].joined(separator: "/")
            guard parts.count > dash + 2, !parts[dash + 2].isEmpty else { throw Problem("That GitLab address is missing a branch.") }
            var path = parts.dropFirst(dash + 3).joined(separator: "/")
            if parts[dash + 1] != "tree" { path = parent(of: path) }
            return .gitlab(origin: origin(of: url), project: project, ref: parts[dash + 2], path: path)
        }
        if host == "gitlab.com", parts.count >= 2, !parts.contains("-") {
            return .gitlab(origin: origin(of: url), project: parts.joined(separator: "/"), ref: "", path: "")
        }

        if url.path.lowercased().hasSuffix("skill.md") { return .raw(url) }
        throw Problem("Paste a GitHub or GitLab skill folder, or a SKILL.md address.")
    }

    static func install(_ raw: String) async throws -> Installed {
        switch try parse(raw) {
        case .raw(let url):
            let body = SkillFiles.body(from: try await bytes(url))
            return Installed(name: try skillName(files: [SkillFiles.File(relative: "SKILL.md", body: body)], fallback: "skill"), files: [SkillFiles.File(relative: "SKILL.md", body: body)])
        case .github(let owner, let repo, let ref, let path):
            let folder = try await resolveGitHub(owner: owner, repo: repo, ref: ref, path: path)
            var files: [SkillFiles.File] = []
            var total = 0
            try await collectGitHub(owner: owner, repo: repo, ref: ref, path: folder, prefix: "", files: &files, total: &total)
            let fallback = folder.split(separator: "/").last.map(String.init) ?? repo
            return Installed(name: try skillName(files: files, fallback: fallback), files: files)
        case .gitlab(let origin, let project, let ref, let path):
            let folder = try await resolveGitLab(origin: origin, project: project, ref: ref, path: path)
            var files: [SkillFiles.File] = []
            var total = 0
            try await collectGitLab(origin: origin, project: project, ref: ref, path: folder, prefix: "", files: &files, total: &total)
            let fallback = folder.split(separator: "/").last.map(String.init) ?? project.split(separator: "/").last.map(String.init) ?? "skill"
            return Installed(name: try skillName(files: files, fallback: fallback), files: files)
        }
    }

    private static func origin(of url: URL) -> String {
        var parts = URLComponents()
        parts.scheme = url.scheme
        parts.host = url.host
        parts.port = url.port
        return parts.string ?? "https://gitlab.com"
    }

    private static func parent(of path: String) -> String {
        var parts = path.split(separator: "/").map(String.init)
        if !parts.isEmpty { parts.removeLast() }
        return parts.joined(separator: "/")
    }

    private static func skillName(files: [SkillFiles.File], fallback: String) throws -> String {
        guard let skill = files.first(where: { $0.relative == "SKILL.md" }) else {
            throw Problem("That address does not contain a SKILL.md file.")
        }
        if let named = SkillFiles.nameField(in: skill.body), named.range(of: #"^[A-Za-z0-9][A-Za-z0-9_-]*$"#, options: .regularExpression) != nil {
            return named
        }
        let cleaned = fallback.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "_" }
        let slug = String(String(cleaned).split(separator: "_").joined(separator: "_").prefix(80))
        guard !slug.isEmpty else { throw Problem("That skill does not have a usable name.") }
        return slug
    }

    private static func bytes(_ url: URL) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(from: url)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { throw Problem("That skill address was not found.") }
        guard (200..<300).contains(status) else { throw Problem("The skill could not be downloaded.") }
        return data
    }

    private static func json(_ url: URL) async throws -> Any {
        let data = try await bytes(url)
        return try JSONSerialization.jsonObject(with: data)
    }

    private struct Listed {
        var name: String
        var path: String
        var directory: Bool
        var size: Int
        var download: String
    }

    private static func githubURL(owner: String, repo: String, path: String, ref: String) -> URL {
        let encoded = path.split(separator: "/").map { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0) }.joined(separator: "/")
        var text = encoded.isEmpty
            ? "https://api.github.com/repos/\(owner)/\(repo)/contents"
            : "https://api.github.com/repos/\(owner)/\(repo)/contents/\(encoded)"
        if !ref.isEmpty { text += "?ref=\(ref.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ref)" }
        return URL(string: text)!
    }

    private static func githubListed(_ value: Any) throws -> [Listed] {
        if let row = value as? [String: Any], row["type"] as? String == "file", let path = row["path"] as? String {
            return [Listed(name: row["name"] as? String ?? "", path: path, directory: false, size: row["size"] as? Int ?? 0, download: row["download_url"] as? String ?? "")]
        }
        guard let rows = value as? [[String: Any]] else { throw Problem("GitHub did not return a folder listing.") }
        return rows.compactMap { row in
            guard let name = row["name"] as? String, let path = row["path"] as? String, let type = row["type"] as? String, SkillFiles.validSegment(name) else { return nil }
            return Listed(name: name, path: path, directory: type == "dir", size: row["size"] as? Int ?? 0, download: row["download_url"] as? String ?? "")
        }
    }

    private static func gitlabListed(_ value: Any) throws -> [Listed] {
        guard let rows = value as? [[String: Any]] else { throw Problem("GitLab did not return a folder listing.") }
        return rows.compactMap { row in
            guard let name = row["name"] as? String, let path = row["path"] as? String, let type = row["type"] as? String, SkillFiles.validSegment(name) else { return nil }
            return Listed(name: name, path: path, directory: type == "tree", size: 0, download: "")
        }
    }

    private static func resolveGitHub(owner: String, repo: String, ref: String, path: String) async throws -> String {
        let listed = try githubListed(try await json(githubURL(owner: owner, repo: repo, path: path, ref: ref)))
        if listed.contains(where: { !$0.directory && $0.name == "SKILL.md" }) { return path }
        var hits: [String] = []
        for dir in listed where dir.directory {
            let inner = try githubListed(try await json(githubURL(owner: owner, repo: repo, path: dir.path, ref: ref)))
            if inner.contains(where: { !$0.directory && $0.name == "SKILL.md" }) { hits.append(dir.path) }
        }
        if hits.count == 1 { return hits[0] }
        if hits.count > 1 { throw Problem("That address has more than one skill. Paste the folder of the skill to install.") }
        throw Problem("That address does not contain a SKILL.md file.")
    }

    private static func collectGitHub(owner: String, repo: String, ref: String, path: String, prefix: String, files: inout [SkillFiles.File], total: inout Int) async throws {
        let listed = try githubListed(try await json(githubURL(owner: owner, repo: repo, path: path, ref: ref)))
        for item in listed {
            if item.directory {
                try await collectGitHub(owner: owner, repo: repo, ref: ref, path: item.path, prefix: prefix.isEmpty ? item.name : "\(prefix)/\(item.name)", files: &files, total: &total)
                continue
            }
            let relative = prefix.isEmpty ? item.name : "\(prefix)/\(item.name)"
            guard SkillFiles.validRelative(relative) else { continue }
            if item.size > SkillFiles.byteLimit { throw Problem("A file in that skill is too large.") }
            let data: Data
            if let download = URL(string: item.download), !item.download.isEmpty {
                data = try await bytes(download)
            } else {
                let value = try await json(githubURL(owner: owner, repo: repo, path: item.path, ref: ref))
                guard let row = value as? [String: Any], row["encoding"] as? String == "base64", let content = row["content"] as? String,
                      let decoded = Data(base64Encoded: content.filter { !$0.isWhitespace }) else {
                    throw Problem("GitHub did not return that file.")
                }
                data = decoded
            }
            let body = SkillFiles.body(from: data)
            total += body.utf8.count
            files.append(SkillFiles.File(relative: relative, body: body))
            if files.count > SkillFiles.fileLimit || total > SkillFiles.byteLimit { throw Problem("That skill is too large to install.") }
        }
    }

    private static func gitlabTree(origin: String, project: String, path: String, ref: String) async throws -> [Listed] {
        var found: [Listed] = []
        let encoded = project.addingPercentEncoding(withAllowedCharacters: CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? project
        for page in 1...20 {
            var parts = URLComponents(string: "\(origin)/api/v4/projects/\(encoded)/repository/tree")!
            var items = [URLQueryItem(name: "per_page", value: "100"), URLQueryItem(name: "page", value: String(page))]
            if !path.isEmpty { items.append(URLQueryItem(name: "path", value: path)) }
            if !ref.isEmpty { items.append(URLQueryItem(name: "ref", value: ref)) }
            parts.queryItems = items
            let batch = try gitlabListed(try await json(parts.url!))
            found.append(contentsOf: batch)
            if batch.count < 100 { break }
        }
        return found
    }

    private static func resolveGitLab(origin: String, project: String, ref: String, path: String) async throws -> String {
        let listed = try await gitlabTree(origin: origin, project: project, path: path, ref: ref)
        if listed.contains(where: { !$0.directory && $0.name == "SKILL.md" }) { return path }
        var hits: [String] = []
        for dir in listed where dir.directory {
            let inner = try await gitlabTree(origin: origin, project: project, path: dir.path, ref: ref)
            if inner.contains(where: { !$0.directory && $0.name == "SKILL.md" }) { hits.append(dir.path) }
        }
        if hits.count == 1 { return hits[0] }
        if hits.count > 1 { throw Problem("That address has more than one skill. Paste the folder of the skill to install.") }
        throw Problem("That address does not contain a SKILL.md file.")
    }

    private static func collectGitLab(origin: String, project: String, ref: String, path: String, prefix: String, files: inout [SkillFiles.File], total: inout Int) async throws {
        let listed = try await gitlabTree(origin: origin, project: project, path: path, ref: ref)
        let encodedProject = project.addingPercentEncoding(withAllowedCharacters: CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? project
        for item in listed {
            if item.directory {
                try await collectGitLab(origin: origin, project: project, ref: ref, path: item.path, prefix: prefix.isEmpty ? item.name : "\(prefix)/\(item.name)", files: &files, total: &total)
                continue
            }
            let relative = prefix.isEmpty ? item.name : "\(prefix)/\(item.name)"
            guard SkillFiles.validRelative(relative) else { continue }
            let file = item.path.addingPercentEncoding(withAllowedCharacters: CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? item.path
            var text = "\(origin)/api/v4/projects/\(encodedProject)/repository/files/\(file)/raw"
            if !ref.isEmpty { text += "?ref=\(ref.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ref)" }
            let body = SkillFiles.body(from: try await bytes(URL(string: text)!))
            total += body.utf8.count
            files.append(SkillFiles.File(relative: relative, body: body))
            if files.count > SkillFiles.fileLimit || total > SkillFiles.byteLimit { throw Problem("That skill is too large to install.") }
        }
    }
}
