import Foundation

/// Project prompt config and secrets, kept on this device and mirrored to CloudKit.
@MainActor
@Observable
final class PromptStore {
    struct Project: Equatable {
        var noteID: UUID
        var config: [String: Any]
        var modified: Int64
        static func == (lhs: Project, rhs: Project) -> Bool {
            lhs.noteID == rhs.noteID && lhs.modified == rhs.modified && NSDictionary(dictionary: lhs.config).isEqual(to: rhs.config)
        }
    }

    struct Secret: Equatable {
        var noteID: UUID
        var path: String
        var value: String
        var modified: Int64
    }

    private(set) var projects: [UUID: Project] = [:]
    private(set) var secrets: [String: Secret] = [:]
    private var dirtyProjects: Set<UUID> = []
    private var dirtySecrets: Set<String> = []
    var onSaveProject: ((UUID) -> Void)?
    var onSaveSecret: ((UUID, String) -> Void)?

    init() { load() }

    func config(for id: UUID) -> [String: Any] {
        projects[id]?.config ?? PromptCatalog.clone()
    }

    func secret(noteID: UUID, path: String) -> String {
        secrets[secretKey(noteID, path)]?.value ?? ""
    }

    func hasSecret(noteID: UUID, path: String) -> Bool {
        !(secrets[secretKey(noteID, path)]?.value ?? "").isEmpty
    }

    func hasSecrets(for id: UUID) -> [String: Bool] {
        var found: [String: Bool] = [:]
        for path in PromptCatalog.secretPaths { found[path] = hasSecret(noteID: id, path: path) }
        for item in PromptCatalog.get(config(for: id), "env.vars") as? [[String: Any]] ?? [] {
            if let name = item["name"] as? String, item["secret"] as? Bool == true {
                found["env.\(name)"] = hasSecret(noteID: id, path: "env.\(name)")
            }
        }
        return found
    }

    func saveConfig(_ id: UUID, _ config: [String: Any]) {
        let now = Int64((Date().timeIntervalSince1970 * 1000).rounded())
        projects[id] = Project(noteID: id, config: PromptCatalog.stripSecrets(PromptCatalog.merge(config)), modified: now)
        dirtyProjects.insert(id)
        persist()
        onSaveProject?(id)
    }

    func saveSecret(noteID: UUID, path: String, value: String) {
        let now = Int64((Date().timeIntervalSince1970 * 1000).rounded())
        let key = secretKey(noteID, path)
        if value.isEmpty { secrets[key] = nil }
        else { secrets[key] = Secret(noteID: noteID, path: path, value: value, modified: now) }
        dirtySecrets.insert(key)
        persist()
        onSaveSecret?(id, path)
    }

    func remoteProject(noteID: UUID, config: [String: Any], modified: Int64) {
        if let current = projects[noteID], current.modified > modified { return }
        projects[noteID] = Project(noteID: noteID, config: PromptCatalog.merge(config), modified: modified)
        persist()
    }

    func remoteSecret(noteID: UUID, path: String, value: String, modified: Int64) {
        let key = secretKey(noteID, path)
        if let current = secrets[key], current.modified > modified { return }
        if value.isEmpty { secrets[key] = nil }
        else { secrets[key] = Secret(noteID: noteID, path: path, value: value, modified: modified) }
        persist()
    }

    func takeDirtyProjects() -> [Project] {
        let rows = dirtyProjects.compactMap { projects[$0] }
        dirtyProjects.removeAll()
        return rows
    }

    func takeDirtySecrets() -> [Secret] {
        let rows = dirtySecrets.compactMap { secrets[$0] ?? Secret(noteID: UUID(), path: $0, value: "", modified: 0) }
        dirtySecrets.removeAll()
        return rows.filter { $0.noteID != UUID() || !$0.path.isEmpty }
    }

    static func projectRecordName(_ id: UUID) -> String { "prompt-\(id.uuidString)" }
    static func secretRecordName(_ id: UUID, _ path: String) -> String {
        "prompt-secret-\(id.uuidString)-\(path.replacingOccurrences(of: ".", with: "_"))"
    }

    static func noteID(fromProjectRecord name: String) -> UUID? {
        guard name.hasPrefix("prompt-"), !name.hasPrefix("prompt-secret-") else { return nil }
        return UUID(uuidString: String(name.dropFirst("prompt-".count)))
    }

    private func secretKey(_ id: UUID, _ path: String) -> String { "\(id.uuidString)|\(path)" }

    private var fileURL: URL {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let folder = root.appendingPathComponent("Dear", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appendingPathComponent("prompts.json")
    }

    private func persist() {
        let payload: [String: Any] = [
            "projects": projects.values.map { ["noteID": $0.noteID.uuidString, "config": $0.config, "modified": $0.modified] },
            "secrets": secrets.values.map { ["noteID": $0.noteID.uuidString, "path": $0.path, "value": $0.value, "modified": $0.modified] },
        ]
        if let data = try? JSONSerialization.data(withJSONObject: payload) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        for row in root["projects"] as? [[String: Any]] ?? [] {
            guard let raw = row["noteID"] as? String, let id = UUID(uuidString: raw) else { continue }
            projects[id] = Project(noteID: id, config: PromptCatalog.merge(row["config"]), modified: (row["modified"] as? NSNumber)?.int64Value ?? 0)
        }
        for row in root["secrets"] as? [[String: Any]] ?? [] {
            guard let raw = row["noteID"] as? String, let id = UUID(uuidString: raw), let path = row["path"] as? String else { continue }
            secrets[secretKey(id, path)] = Secret(noteID: id, path: path, value: row["value"] as? String ?? "", modified: (row["modified"] as? NSNumber)?.int64Value ?? 0)
        }
    }
}
