import CloudKit
import Foundation

/// AI provider keys saved on any Dear app. The Keychain copy stays on this device.
/// The private `Dear-AI-Credentials-v1` record is what the Mac, iPhone, and web app read.
/// A key is never written into a note.
enum AICredentialSync {
    static let recordName = "Dear-AI-Credentials-v1"
    static let providers = ["anthropic", "openai", "google", "xai", "cursor"]
    static func account(_ provider: String) -> String { "dear.ai.\(provider)" }

    private static let recordID = CKRecord.ID(recordName: recordName)
    private static let modifiedKey = "dear.aiCredentialModified.v1"
    private static var running = false
    static var revision = 0

    struct Slot: Equatable {
        var token: String
        var modified: Double
    }

    static func key(_ provider: String) -> String {
        Keychain.get(account(provider)) ?? ""
    }

    @MainActor
    static func save(_ raw: String, provider: String) {
        guard providers.contains(provider) else { return }
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if token.isEmpty { Keychain.delete(account(provider)) }
        else { Keychain.set(token, for: account(provider)) }
        var map = modifiedMap()
        map[provider] = Date().timeIntervalSince1970 * 1000
        saveModified(map)
        revision += 1
        NotificationCenter.default.post(name: Notification.Name("dearAICredentialsChanged"), object: nil)
        Task { await refresh() }
    }

    @MainActor
    static func refresh() async {
        guard CloudSync.isEntitled, !running else { return }
        running = true
        defer { running = false }
        let database = CKContainer(identifier: CloudSync.containerID).privateCloudDatabase
        do {
            let now = Date().timeIntervalSince1970 * 1000
            let local = localBook()
            let fetched: CKRecord?
            do { fetched = try await database.record(for: recordID) }
            catch let error as CKError where error.code == .unknownItem { fetched = nil }
            let record = fetched ?? CKRecord(recordType: "DearAppearance", recordID: recordID)
            let remote: [String: Slot]?
            if let fetched {
                guard let json = fetched["payload"] as? String else { return }
                remote = try parse(json)
            } else {
                remote = nil
            }
            let merged = merge(local, remote, now: now)
            if merged.writeLocal { apply(merged.book) }
            if merged.writeRemote, let json = encode(merged.book), json.utf16.count <= 24_000 {
                record["payload"] = json
                let result = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged)
                guard let saved = result.saveResults[recordID] else { return }
                _ = try saved.get()
            }
        } catch {
            // A missing schema or a conflict waits for the next refresh. The key stays in the Keychain.
        }
    }

    private static func localBook() -> [String: Slot] {
        var book: [String: Slot] = [:]
        let modified = modifiedMap()
        for provider in providers {
            let token = key(provider)
            let when = modified[provider] ?? 0
            if !token.isEmpty || when > 0 { book[provider] = Slot(token: token, modified: when) }
        }
        return book
    }

    @MainActor
    static func merge(_ local: [String: Slot], _ remote: [String: Slot]?, now: Double) -> (book: [String: Slot], writeLocal: Bool, writeRemote: Bool) {
        var book: [String: Slot] = [:]
        var writeLocal = false
        var writeRemote = false
        for provider in providers {
            let merged = HostTokenSync.mergeSlot(
                local[provider].map { HostTokenSync.Slot(token: $0.token, modified: $0.modified) },
                remote?[provider].map { HostTokenSync.Slot(token: $0.token, modified: $0.modified) },
                now: now,
                localIsSource: true
            )
            if let slot = merged.slot { book[provider] = Slot(token: slot.token, modified: slot.modified) }
            writeLocal = writeLocal || merged.writeLocal
            writeRemote = writeRemote || merged.writeRemote
        }
        return (book, writeLocal, writeRemote)
    }

    @MainActor
    private static func apply(_ book: [String: Slot]) {
        var modified = modifiedMap()
        var changed = false
        for provider in providers {
            guard let slot = book[provider] else { continue }
            let current = key(provider)
            if slot.token != current {
                if slot.token.isEmpty { Keychain.delete(account(provider)) }
                else { Keychain.set(slot.token, for: account(provider)) }
                changed = true
            }
            modified[provider] = slot.modified
        }
        saveModified(modified)
        if changed {
            revision += 1
            NotificationCenter.default.post(name: Notification.Name("dearAICredentialsChanged"), object: nil)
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

    static func parse(_ json: String) throws -> [String: Slot] {
        guard json.utf16.count <= 24_000, let data = json.data(using: .utf8),
              let raw = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw IntegrationError("Invalid AI credentials") }
        var book: [String: Slot] = [:]
        for provider in providers {
            guard raw.keys.contains(provider) else { continue }
            guard let row = raw[provider] as? [String: Any], let token = row["token"] as? String, let modified = row["modified"] as? NSNumber else {
                throw IntegrationError("Invalid AI credentials")
            }
            let when = modified.doubleValue
            guard when.isFinite, when >= 0, when <= 1e15 else { throw IntegrationError("Invalid AI credentials") }
            if !token.isEmpty {
                guard token.count <= 4096, token.unicodeScalars.allSatisfy({ $0.value >= 0x21 && $0.value <= 0x7E }) else {
                    throw IntegrationError("Invalid AI credentials")
                }
            }
            if token.isEmpty && when <= 0 { continue }
            book[provider] = Slot(token: token, modified: when.rounded())
        }
        return book
    }

    static func encode(_ book: [String: Slot]) -> String? {
        var payload: [String: Any] = [:]
        for provider in providers {
            if let slot = book[provider] { payload[provider] = ["token": slot.token, "modified": slot.modified.rounded()] }
        }
        guard JSONSerialization.isValidJSONObject(payload), let data = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
