import CloudKit
import Foundation

/// Publishes each GitHub and GitLab integration's options and chosen repositories to the private
/// `Dear-Repo-Selection-v1` record, and applies choices made on the iPhone or the web app.
/// The integration file stays the working copy; this record is what the other clients read.
@MainActor
enum RepoSelectionSync {
    static let recordName = "Dear-Repo-Selection-v1"

    private static let recordID = CKRecord.ID(recordName: recordName)
    private static let stampsKey = "dear.repoSelectionStamps.v1"
    private static var running = false

    /// When each option and repository was last chosen on any device, in milliseconds. Missing means never.
    struct Stamps: Codable, Equatable {
        var options: [String: Double] = [:]
        var repos: [String: Double] = [:]
    }

    static func refresh(_ integrations: IntegrationStore) async {
        guard CloudSync.isEntitled, !running else { return }
        running = true
        defer { running = false }
        let database = CKContainer(identifier: CloudSync.containerID).privateCloudDatabase
        do {
            let fetched: CKRecord?
            do {
                fetched = try await database.record(for: recordID)
            } catch let error as CKError where error.code == .unknownItem {
                fetched = nil
            }
            let remote: RepoSelection.Book?
            if let fetched {
                guard let json = fetched["payload"] as? String else { return }
                remote = try RepoSelection.parse(json)
            } else {
                remote = nil
            }
            let configs = integrations.configs.filter { $0.kind.isRepoHost && !$0.folder.isEmpty }
            var stamps = load()
            var local = RepoSelection.Book()
            for c in configs { local.folders[c.folder] = entry(c, stamps[c.folder] ?? Stamps()) }
            let merged = RepoSelection.merge(local, remote)
            for c in configs {
                guard let shared = merged.folders[c.folder], shared != local.folders[c.folder] else { continue }
                stamps[c.folder] = Self.stamps(of: shared)
                save(stamps)
                integrations.applySharedSelection(applied(shared, to: c))
            }
            let changed = remote.map { $0 != merged } ?? !merged.folders.isEmpty
            guard changed, let json = RepoSelection.encode(merged), json.utf16.count <= RepoSelection.maxPayload else { return }
            let record = fetched ?? CKRecord(recordType: "DearAppearance", recordID: recordID)
            record["payload"] = json as CKRecordValue
            let result = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged)
            guard let saved = result.saveResults[recordID] else { return }
            _ = try saved.get()
        } catch {
            // A conflict or a missing record type waits for the next refresh. The integration file keeps the choice.
        }
    }

    /// The shared entry for one integration, from its settings and the times they were chosen.
    static func entry(_ c: IntegrationConfig, _ stamps: Stamps) -> RepoSelection.Entry {
        var e = RepoSelection.Entry(host: c.kind == .gitlab ? "gitlab" : "github",
                                    origin: c.kind == .gitlab ? RepoSources.normalizedHost(c.host) : "")
        e.ownership = .init(value: c.ownership.rawValue, modified: stamps.options["ownership"] ?? 0)
        e.includeForks = .init(value: c.includeForks, modified: stamps.options["includeForks"] ?? 0)
        e.includeArchived = .init(value: c.includeArchived, modified: stamps.options["includeArchived"] ?? 0)
        e.autoInclude = .init(value: c.autoInclude, modified: stamps.options["autoInclude"] ?? 0)
        for id in c.known.union(c.selected) {
            e.repos[id] = .init(value: c.selected.contains(id), modified: stamps.repos[id] ?? 0)
        }
        return e
    }

    /// The integration with the shared options and choices. A repository chosen elsewhere becomes known here.
    static func applied(_ e: RepoSelection.Entry, to c: IntegrationConfig) -> IntegrationConfig {
        var c = c
        if let o = e.ownership, let ownership = RepoOwnership(rawValue: o.value) { c.ownership = ownership }
        if let o = e.includeForks { c.includeForks = o.value }
        if let o = e.includeArchived { c.includeArchived = o.value }
        if let o = e.autoInclude { c.autoInclude = o.value }
        for (id, choice) in e.repos {
            c.known.insert(id)
            if choice.value { c.selected.insert(id) } else { c.selected.remove(id) }
        }
        return c
    }

    static func stamps(of e: RepoSelection.Entry) -> Stamps {
        var s = Stamps()
        if let o = e.ownership { s.options["ownership"] = o.modified }
        if let o = e.includeForks { s.options["includeForks"] = o.modified }
        if let o = e.includeArchived { s.options["includeArchived"] = o.modified }
        if let o = e.autoInclude { s.options["autoInclude"] = o.modified }
        for (id, choice) in e.repos where choice.modified > 0 { s.repos[id] = choice.modified }
        for key in s.options.keys where s.options[key] == 0 { s.options[key] = nil }
        return s
    }

    /// A change made on this device. Options and repositories chosen differently get the current time.
    /// A repository seen for the first time keeps no time while it takes the "add new automatically" default,
    /// so a choice already made on another device wins over it.
    static func recordChange(from old: IntegrationConfig, to new: IntegrationConfig, now: Double = Date().timeIntervalSince1970 * 1000) {
        guard new.kind.isRepoHost, !new.folder.isEmpty else { return }
        var all = load()
        var s = all[new.folder] ?? Stamps()
        let before = s
        if old.ownership != new.ownership { s.options["ownership"] = now }
        if old.includeForks != new.includeForks { s.options["includeForks"] = now }
        if old.includeArchived != new.includeArchived { s.options["includeArchived"] = now }
        if old.autoInclude != new.autoInclude { s.options["autoInclude"] = now }
        if old.known != new.known || old.selected != new.selected {
            for id in new.known.union(new.selected).union(old.selected) {
                let chosen = new.selected.contains(id)
                if old.known.contains(id) || old.selected.contains(id) {
                    if old.selected.contains(id) != chosen { s.repos[id] = now }
                } else if chosen != new.autoInclude {
                    s.repos[id] = now
                }
            }
        }
        guard s != before else { return }
        all[new.folder] = s
        save(all)
    }

    /// A folder whose integration was removed, or added again, starts without times.
    static func forget(_ folder: String) {
        var all = load()
        guard all.removeValue(forKey: folder) != nil else { return }
        save(all)
    }

    private static func load() -> [String: Stamps] {
        guard let data = UserDefaults.standard.data(forKey: stampsKey),
              let raw = try? JSONDecoder().decode([String: Stamps].self, from: data) else { return [:] }
        return raw
    }

    private static func save(_ all: [String: Stamps]) {
        if let data = try? JSONEncoder().encode(all) { UserDefaults.standard.set(data, forKey: stampsKey) }
    }
}
