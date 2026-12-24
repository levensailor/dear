import CloudKit
import Foundation

/// A GitHub, GitLab, or Readwise token saved on any Dear app. The Keychain copy stays on this device.
/// The private `Dear-Host-Tokens-v1` record (the existing DearAppearance payload field) is what
/// the Mac, iPhone, and web app read. The token is never written into a note.
@MainActor
enum HostTokenSync {
    static let recordName = "Dear-Host-Tokens-v1"
    static let githubAccount = "dear.host.github"
    static func gitlabAccount(_ origin: String) -> String { "dear.host.gitlab.\(RepoSources.normalizedHost(origin))" }

    private static let recordID = CKRecord.ID(recordName: recordName)
    private static let modifiedKey = "dear.hostTokenModified.v1"
    private static var running = false

    struct Slot: Equatable {
        var token: String
        var modified: Double
    }

    struct Book: Equatable {
        var github: Slot?
        var gitlab: [String: Slot] = [:]
        var readwise: Slot?
    }

    struct SlotMerge {
        var slot: Slot?
        var writeLocal: Bool
        var writeRemote: Bool
    }

    /// Same rules as web `mergeSlot`. `localIsSource` is true for the Keychain.
    static func mergeSlot(_ local: Slot?, _ remote: Slot?, now: Double, localIsSource: Bool) -> SlotMerge {
        let localSet = local.map { !$0.token.isEmpty || $0.modified > 0 } ?? false
        let remoteSet = remote.map { !$0.token.isEmpty || $0.modified > 0 } ?? false
        if !localSet && !remoteSet { return SlotMerge(slot: nil, writeLocal: false, writeRemote: false) }
        if !localSet, let remote { return SlotMerge(slot: remote, writeLocal: true, writeRemote: false) }
        if let local, !remoteSet {
            let slot = local.modified > 0 ? local : Slot(token: local.token, modified: now)
            return SlotMerge(slot: slot, writeLocal: slot.modified != local.modified, writeRemote: true)
        }
        guard let local, let remote else { return SlotMerge(slot: nil, writeLocal: false, writeRemote: false) }
        if local.token == remote.token {
            let modified = max(local.modified, remote.modified)
            let slot = Slot(token: local.token, modified: modified)
            return SlotMerge(slot: slot, writeLocal: local.modified != modified, writeRemote: remote.modified != modified)
        }
        if !localIsSource && local.modified == 0 { return SlotMerge(slot: remote, writeLocal: true, writeRemote: false) }
        if localIsSource && local.modified == 0 {
            let slot = Slot(token: local.token, modified: now)
            return SlotMerge(slot: slot, writeLocal: true, writeRemote: true)
        }
        if remote.modified > local.modified { return SlotMerge(slot: remote, writeLocal: true, writeRemote: false) }
        if local.modified > remote.modified { return SlotMerge(slot: local, writeLocal: false, writeRemote: true) }
        return SlotMerge(slot: remote, writeLocal: true, writeRemote: false)
    }

    static func markSaved(kind: IntegrationKind, host: String) {
        var map = modifiedMap()
        map[slotKey(kind, host)] = Date().timeIntervalSince1970 * 1000
        saveModified(map)
    }

    static func refresh(_ integrations: IntegrationStore) async {
        guard CloudSync.isEntitled, !running else { return }
        running = true
        defer { running = false }
        let container = CKContainer(identifier: CloudSync.containerID)
        let database = container.privateCloudDatabase
        do {
            let now = Date().timeIntervalSince1970 * 1000
            let local = localBook(integrations)
            let fetched: CKRecord?
            do {
                fetched = try await database.record(for: recordID)
            } catch let error as CKError where error.code == .unknownItem {
                fetched = nil
            }
            let record = fetched ?? CKRecord(recordType: "DearAppearance", recordID: recordID)
            let remote: Book?
            if let fetched {
                guard let json = fetched["payload"] as? String else { return }
                remote = try parse(json)
            } else {
                remote = nil
            }
            let merged = merge(local, remote, now: now)
            if merged.writeLocal { apply(merged.book, to: integrations) }
            if merged.writeRemote, let json = encode(merged.book), json.utf16.count <= 16_000 {
                record["payload"] = json
                let result = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged)
                guard let saved = result.saveResults[recordID] else { return }
                _ = try saved.get()
            }
            await mirror(merged.book, database)
        } catch {
            // A missing schema or a conflict waits for the next refresh. The token stays in the Keychain.
        }
    }

    private static func mirror(_ book: Book, _ database: CKDatabase) async {
        var records: [CKRecord] = []
        if let github = book.github, !github.token.isEmpty {
            let record = CKRecord(recordType: "HostToken", recordID: CKRecord.ID(recordName: "github"))
            record["host"] = "github" as CKRecordValue
            record["origin"] = "" as CKRecordValue
            record["token"] = github.token as CKRecordValue
            record["modified"] = Date(timeIntervalSince1970: github.modified / 1000) as CKRecordValue
            records.append(record)
        }
        for (origin, slot) in book.gitlab where !slot.token.isEmpty {
            let record = CKRecord(recordType: "HostToken", recordID: CKRecord.ID(recordName: "gitlab:\(origin)"))
            record["host"] = "gitlab" as CKRecordValue
            record["origin"] = origin as CKRecordValue
            record["token"] = slot.token as CKRecordValue
            record["modified"] = Date(timeIntervalSince1970: slot.modified / 1000) as CKRecordValue
            records.append(record)
        }
        if let readwise = book.readwise, !readwise.token.isEmpty {
            let record = CKRecord(recordType: "HostToken", recordID: CKRecord.ID(recordName: "readwise"))
            record["host"] = "readwise.io" as CKRecordValue
            record["origin"] = "" as CKRecordValue
            record["token"] = readwise.token as CKRecordValue
            record["modified"] = Date(timeIntervalSince1970: readwise.modified / 1000) as CKRecordValue
            records.append(record)
        }
        guard !records.isEmpty else { return }
        _ = try? await database.modifyRecords(saving: records, deleting: [], savePolicy: .changedKeys)
    }

    private static func localBook(_ integrations: IntegrationStore) -> Book {
        var book = Book()
        let modified = modifiedMap()
        var github = Keychain.get(githubAccount) ?? ""
        var gitlab: [String: String] = [:]
        for row in integrations.repoHostTokens() {
            if row.kind == .github, !row.token.isEmpty { github = row.token }
            if row.kind == .gitlab, !row.token.isEmpty { gitlab[row.host] = row.token }
        }
        if !github.isEmpty || (modified["github"] ?? 0) > 0 {
            book.github = Slot(token: github, modified: modified["github"] ?? 0)
        }
        var origins = Set(gitlab.keys)
        for key in modified.keys where key.hasPrefix("gitlab:") {
            origins.insert(String(key.dropFirst("gitlab:".count)))
        }
        for origin in origins {
            let host = RepoSources.normalizedHost(origin)
            let token = gitlab[host] ?? Keychain.get(gitlabAccount(host)) ?? ""
            let when = modified["gitlab:\(host)"] ?? 0
            if !token.isEmpty || when > 0 { book.gitlab[host] = Slot(token: token, modified: when) }
        }
        let readwise = Keychain.get(Readwise.tokenAccount) ?? ""
        if !readwise.isEmpty || (modified["readwise"] ?? 0) > 0 {
            book.readwise = Slot(token: readwise, modified: modified["readwise"] ?? 0)
        }
        return book
    }

    private static func merge(_ local: Book, _ remote: Book?, now: Double) -> (book: Book, writeLocal: Bool, writeRemote: Bool) {
        var book = Book()
        var writeLocal = false
        var writeRemote = false
        let github = mergeSlot(local.github, remote?.github, now: now, localIsSource: true)
        book.github = github.slot
        writeLocal = writeLocal || github.writeLocal
        writeRemote = writeRemote || github.writeRemote
        var origins = Set(local.gitlab.keys)
        if let remote { origins.formUnion(remote.gitlab.keys) }
        for origin in origins {
            let slot = mergeSlot(local.gitlab[origin], remote?.gitlab[origin], now: now, localIsSource: true)
            if let kept = slot.slot { book.gitlab[origin] = kept }
            writeLocal = writeLocal || slot.writeLocal
            writeRemote = writeRemote || slot.writeRemote
        }
        let readwise = mergeSlot(local.readwise, remote?.readwise, now: now, localIsSource: true)
        book.readwise = readwise.slot
        writeLocal = writeLocal || readwise.writeLocal
        writeRemote = writeRemote || readwise.writeRemote
        return (book, writeLocal, writeRemote)
    }

    private static func apply(_ book: Book, to integrations: IntegrationStore) {
        var modified = modifiedMap()
        if let github = book.github {
            integrations.useSharedToken(github.token, kind: .github, host: "https://github.com")
            modified["github"] = github.modified
        }
        for (host, slot) in book.gitlab {
            integrations.useSharedToken(slot.token, kind: .gitlab, host: host)
            modified["gitlab:\(host)"] = slot.modified
        }
        if let readwise = book.readwise {
            integrations.useSharedToken(readwise.token, kind: .readwise, host: "")
            modified["readwise"] = readwise.modified
        }
        saveModified(modified)
    }

    private static func slotKey(_ kind: IntegrationKind, _ host: String) -> String {
        switch kind {
        case .gitlab: "gitlab:\(RepoSources.normalizedHost(host))"
        case .readwise: "readwise"
        default: "github"
        }
    }

    private static func modifiedMap() -> [String: Double] {
        guard let data = UserDefaults.standard.data(forKey: modifiedKey),
              let raw = try? JSONDecoder().decode([String: Double].self, from: data) else { return [:] }
        return raw
    }

    private static func saveModified(_ map: [String: Double]) {
        if let data = try? JSONEncoder().encode(map) { UserDefaults.standard.set(data, forKey: modifiedKey) }
    }

    private static func parse(_ json: String) throws -> Book {
        guard json.utf16.count <= 16_000, let data = json.data(using: .utf8),
              let raw = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw IntegrationError("Invalid host token") }
        var book = Book()
        if raw.keys.contains("github") { book.github = try slot(raw["github"]) }
        if let gitlab = raw["gitlab"] {
            guard let rows = gitlab as? [String: Any], rows.count <= 30 else { throw IntegrationError("Invalid host token") }
            for (origin, value) in rows {
                let host = RepoSources.normalizedHost(origin)
                guard host == origin, origin.hasPrefix("https://") else { throw IntegrationError("Invalid host token") }
                if let entry = try slot(value) { book.gitlab[host] = entry }
            }
        }
        if raw.keys.contains("readwise") { book.readwise = try slot(raw["readwise"]) }
        return book
    }

    private static func slot(_ value: Any?) throws -> Slot? {
        guard let row = value as? [String: Any], let token = row["token"] as? String, let modified = row["modified"] as? NSNumber else {
            throw IntegrationError("Invalid host token")
        }
        let when = modified.doubleValue
        guard when.isFinite, when >= 0, when <= 1e15 else { throw IntegrationError("Invalid host token") }
        if !token.isEmpty {
            guard token.count <= 512, token.unicodeScalars.allSatisfy({ $0.value >= 0x21 && $0.value <= 0x7E }) else { throw IntegrationError("Invalid host token") }
        }
        if token.isEmpty && when <= 0 { return nil }
        return Slot(token: token, modified: when.rounded())
    }

    private static func encode(_ book: Book) -> String? {
        var payload: [String: Any] = [:]
        if let github = book.github { payload["github"] = ["token": github.token, "modified": github.modified.rounded()] }
        if !book.gitlab.isEmpty {
            var rows: [String: Any] = [:]
            for (host, slot) in book.gitlab { rows[host] = ["token": slot.token, "modified": slot.modified.rounded()] }
            payload["gitlab"] = rows
        }
        if let readwise = book.readwise { payload["readwise"] = ["token": readwise.token, "modified": readwise.modified.rounded()] }
        guard JSONSerialization.isValidJSONObject(payload), let data = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
