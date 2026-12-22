import Foundation

/// Which GitHub and GitLab repositories get notes, shared by the Mac, iPhone, and web app.
/// The private `Dear-Repo-Selection-v1` record (the DearAppearance `payload` field) keeps one entry per
/// integration folder. Each option and each repository carries the time it was last chosen; the later
/// choice wins, and a tie keeps the copy already in iCloud. Same rules as web `repoSelection.ts`.
enum RepoSelection {
    static let maxPayload = 500_000
    static let maxFolders = 30
    static let maxRepos = 5_000
    static let ownerships: Set<String> = ["all", "personal", "team"]

    struct Stamped<Value: Equatable>: Equatable {
        var value: Value
        var modified: Double
    }

    struct Entry: Equatable {
        /// "github" or "gitlab".
        var host: String
        /// The GitLab server, such as https://gitlab.com. Empty for GitHub.
        var origin: String
        /// nil: no device has said yet. Readers use the defaults (all, include, include, add new).
        var ownership: Stamped<String>?
        var includeForks: Stamped<Bool>?
        var includeArchived: Stamped<Bool>?
        var autoInclude: Stamped<Bool>?
        /// Repository ID to whether it has a note. A repository missing here follows `autoInclude`.
        var repos: [String: Stamped<Bool>] = [:]
    }

    struct Book: Equatable {
        var folders: [String: Entry] = [:]
    }

    struct InvalidPayload: Error {}

    // MARK: Merge

    static func mergeStamped<V: Equatable>(_ local: Stamped<V>?, _ remote: Stamped<V>?) -> Stamped<V>? {
        guard let local else { return remote }
        guard let remote else { return local }
        return local.modified > remote.modified ? local : remote
    }

    /// Host and origin come from this device, which knows what the folder is connected to.
    static func mergeEntry(_ local: Entry?, _ remote: Entry?) -> Entry? {
        guard let local else { return remote }
        guard let remote else { return local }
        var entry = Entry(host: local.host, origin: local.origin)
        entry.ownership = mergeStamped(local.ownership, remote.ownership)
        entry.includeForks = mergeStamped(local.includeForks, remote.includeForks)
        entry.includeArchived = mergeStamped(local.includeArchived, remote.includeArchived)
        entry.autoInclude = mergeStamped(local.autoInclude, remote.autoInclude)
        for id in Set(local.repos.keys).union(remote.repos.keys) {
            entry.repos[id] = mergeStamped(local.repos[id], remote.repos[id])
        }
        return entry
    }

    /// Folders only iCloud knows about stay in the record for the devices that have them.
    static func merge(_ local: Book, _ remote: Book?) -> Book {
        var book = remote ?? Book()
        for (folder, entry) in local.folders {
            book.folders[folder] = mergeEntry(entry, remote?.folders[folder])
        }
        return book
    }

    // MARK: Payload

    static func parse(_ json: String) throws -> Book {
        guard json.utf16.count <= maxPayload, let data = json.data(using: .utf8),
              let raw = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let folders = raw["folders"] as? [String: Any], folders.count <= maxFolders else { throw InvalidPayload() }
        var book = Book()
        for (folder, value) in folders {
            guard validFolder(folder) else { throw InvalidPayload() }
            book.folders[folder] = try entry(from: value)
        }
        return book
    }

    static func entry(from value: Any) throws -> Entry {
        guard let row = value as? [String: Any], let host = row["host"] as? String, let origin = row["origin"] as? String else { throw InvalidPayload() }
        if host == "github" {
            guard origin.isEmpty else { throw InvalidPayload() }
        } else if host == "gitlab" {
            guard validOrigin(origin) else { throw InvalidPayload() }
        } else {
            throw InvalidPayload()
        }
        var entry = Entry(host: host, origin: origin)
        if let value = row["ownership"] {
            let option = try stamped(value) { $0 as? String }
            guard ownerships.contains(option.value) else { throw InvalidPayload() }
            entry.ownership = option
        }
        if let value = row["includeForks"] { entry.includeForks = try stamped(value, flag) }
        if let value = row["includeArchived"] { entry.includeArchived = try stamped(value, flag) }
        if let value = row["autoInclude"] { entry.autoInclude = try stamped(value, flag) }
        guard let repos = row["repos"] as? [String: Any], repos.count <= maxRepos else { throw InvalidPayload() }
        for (id, value) in repos {
            guard validRepoID(id), let choice = value as? [String: Any], let on = flag(choice["on"]) else { throw InvalidPayload() }
            entry.repos[id] = Stamped(value: on, modified: try modified(choice["modified"]))
        }
        return entry
    }

    static func encode(_ book: Book) -> String? {
        let payload: [String: Any] = ["folders": book.folders.mapValues(object)]
        guard JSONSerialization.isValidJSONObject(payload),
              let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func object(_ entry: Entry) -> [String: Any] {
        var row: [String: Any] = ["host": entry.host, "origin": entry.origin]
        if let o = entry.ownership { row["ownership"] = ["value": o.value, "modified": o.modified.rounded()] }
        if let o = entry.includeForks { row["includeForks"] = ["value": o.value, "modified": o.modified.rounded()] }
        if let o = entry.includeArchived { row["includeArchived"] = ["value": o.value, "modified": o.modified.rounded()] }
        if let o = entry.autoInclude { row["autoInclude"] = ["value": o.value, "modified": o.modified.rounded()] }
        row["repos"] = entry.repos.mapValues { ["on": $0.value, "modified": $0.modified.rounded()] as [String: Any] }
        return row
    }

    // MARK: Validation

    private static func validFolder(_ folder: String) -> Bool {
        !folder.isEmpty && folder.utf16.count <= 200 && !folder.hasPrefix("_Trash")
    }

    private static func validOrigin(_ origin: String) -> Bool {
        guard origin.hasPrefix("https://"), !origin.hasSuffix("/"), let url = URL(string: origin),
              let host = url.host, !host.isEmpty else { return false }
        return url.path.isEmpty && url.query == nil
    }

    private static func validRepoID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 20 && id.allSatisfy { $0.isASCII && $0.isNumber }
    }

    private static func isBool(_ value: Any?) -> Bool {
        guard let number = value as? NSNumber else { return false }
        return CFGetTypeID(number) == CFBooleanGetTypeID()
    }

    private static func flag(_ value: Any?) -> Bool? {
        isBool(value) ? (value as? NSNumber)?.boolValue : nil
    }

    private static func modified(_ value: Any?) throws -> Double {
        guard let number = value as? NSNumber, !isBool(value) else { throw InvalidPayload() }
        let when = number.doubleValue
        guard when.isFinite, when >= 0, when <= 1e15 else { throw InvalidPayload() }
        return when.rounded()
    }

    private static func stamped<V: Equatable>(_ value: Any, _ read: (Any?) -> V?) throws -> Stamped<V> {
        guard let row = value as? [String: Any], let v = read(row["value"]) else { throw InvalidPayload() }
        return Stamped(value: v, modified: try modified(row["modified"]))
    }
}
