import CloudKit
import CryptoKit
import Foundation

/// The bill service address and read token, saved on any Dear app. The Gmail refresh token stays on the service.
@MainActor
enum Statements {
    static let recordName = "Dear-Bill-Bridge-v1"
    private static let recordID = CKRecord.ID(recordName: recordName)
    private static let urlKey = "DearBillBridgeURL"
    private static let enabledKey = "DearBillScanEnabled"
    private static let tokenAccount = "dear.bills.read"
    private static let modifiedKey = "dear.billBridgeModified.v1"
    private static var refreshing = false
    private static var syncingTiles = false
    private static var searching = false

    private struct Slot: Equatable {
        var value: String
        var modified: Double
    }

    private struct Book: Equatable {
        var url: Slot?
        var token: Slot?
        var enabled: Slot?
    }

    static var url: String { UserDefaults.standard.string(forKey: urlKey) ?? "" }
    static var token: String { Keychain.get(tokenAccount) ?? "" }
    static var enabled: Bool { UserDefaults.standard.bool(forKey: enabledKey) }
    static func bridgeBase() -> String? { normalized(url) }
    static func bridgeToken() -> String { token }

    /// Saves a bridge address, read token, and the mail switch. Returns a message when the values cannot be stored.
    static func save(url rawURL: String, token rawToken: String, enabled on: Bool) -> String? {
        let trimmedURL = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedToken = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedURL.isEmpty && normalized(trimmedURL) == nil { return "The bridge address must be https." }
        if !trimmedToken.isEmpty && !acceptableToken(trimmedToken) { return "The read token must be at least 32 characters." }
        if on && (normalized(trimmedURL) == nil || !acceptableToken(trimmedToken)) {
            return "Add the bridge address and read token before finding statements."
        }
        let now = Date().timeIntervalSince1970 * 1000
        var map = modifiedMap()
        UserDefaults.standard.set(normalized(trimmedURL) ?? "", forKey: urlKey)
        map["url"] = now
        if trimmedToken.isEmpty { Keychain.delete(tokenAccount) } else { Keychain.set(trimmedToken, for: tokenAccount) }
        map["token"] = now
        UserDefaults.standard.set(on, forKey: enabledKey)
        map["enabled"] = now
        saveModified(map)
        Task { await refresh() }
        return nil
    }

    static func connectURL() -> URL? {
        guard let base = normalized(url), acceptableToken(token) else { return nil }
        let exp = Int(Date().timeIntervalSince1970) + 600
        let key = SymmetricKey(data: Data(token.utf8))
        let code = HMAC<SHA256>.authenticationCode(for: Data(String(exp).utf8), using: key)
        let sig = code.map { String(format: "%02x", $0) }.joined()
        var parts = URLComponents(string: base + "/gmail/start")
        parts?.queryItems = [URLQueryItem(name: "exp", value: String(exp)), URLQueryItem(name: "sig", value: sig)]
        return parts?.url
    }

    static func refresh() async {
        guard CloudSync.isEntitled, !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        let container = CKContainer(identifier: CloudSync.containerID)
        let database = container.privateCloudDatabase
        do {
            let now = Date().timeIntervalSince1970 * 1000
            let local = localBook()
            let fetched: CKRecord?
            do { fetched = try await database.record(for: recordID) }
            catch let error as CKError where error.code == .unknownItem { fetched = nil }
            let record = fetched ?? CKRecord(recordType: "DearAppearance", recordID: recordID)
            let remote: Book?
            if let fetched {
                guard let json = fetched["payload"] as? String else { return }
                remote = try parse(json)
            } else {
                remote = nil
            }
            let merged = merge(local, remote, now: now)
            if merged.writeLocal { apply(merged.book) }
            if merged.writeRemote, let json = encode(merged.book), json.utf16.count <= 16_000 {
                record["payload"] = json
                let result = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged)
                if let saved = result.saveResults[recordID] { _ = try saved.get() }
                await mirror(merged.book, database)
            }
            await pushEnabled()
        } catch {
            await pushEnabled()
        }
    }

    private static func mirror(_ book: Book, _ database: CKDatabase) async {
        let record = CKRecord(recordType: "BillBridge", recordID: CKRecord.ID(recordName: "Dear-Bill-Bridge-fields-v1"))
        record["url"] = (book.url?.value ?? "") as CKRecordValue
        record["token"] = (book.token?.value ?? "") as CKRecordValue
        record["enabled"] = (book.enabled?.value == "yes" ? 1 : 0) as CKRecordValue
        record["urlModified"] = Date(timeIntervalSince1970: (book.url?.modified ?? 0) / 1000) as CKRecordValue
        record["tokenModified"] = Date(timeIntervalSince1970: (book.token?.modified ?? 0) / 1000) as CKRecordValue
        record["enabledModified"] = Date(timeIntervalSince1970: (book.enabled?.modified ?? 0) / 1000) as CKRecordValue
        _ = try? await database.modifyRecords(saving: [record], deleting: [], savePolicy: .changedKeys)
    }

    static func syncTiles(_ notes: [Note], store: NoteStore) async {
        guard !syncingTiles, let base = normalized(url), acceptableToken(token) else { return }
        syncingTiles = true
        defer { syncingTiles = false }
        let rows: [[String: String]] = notes.filter { !$0.isTrashed }.map { note in
            ["id": note.id.uuidString, "title": note.title, "provider": Accounts.field("provider", in: note.body),
             "account_last4": Accounts.last4(Accounts.field("account", in: note.body))]
        }
        guard let endpoint = URL(string: base + "/v1/accounts"),
              let body = try? JSONSerialization.data(withJSONObject: ["accounts": rows]) else { return }
        var register = URLRequest(url: endpoint)
        register.httpMethod = "POST"
        register.httpBody = body
        authorize(&register)
        guard (try? await APISession.shared.data(for: register)) != nil else { return }
        await applyHistory(store: store, base: base)
        if let snapshot = await PlaidBank.pull(notes: notes, sync: false) {
            PlaidBank.apply(snapshot, notes: notes, store: store)
        }
    }

    private static func applyHistory(store: NoteStore, base: String) async {
        guard let historyURL = URL(string: base + "/v1/bills/history") else { return }
        var history = URLRequest(url: historyURL)
        authorize(&history)
        guard let (data, response) = try? await APISession.shared.data(for: history),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let payload = try? JSONDecoder().decode(History.self, from: data) else { return }
        for row in payload.accounts {
            guard let id = UUID(uuidString: row.note_id), let note = store.note(id) else { continue }
            let months = row.months.filter { Accounts.historyPoint($0.period, $0.amount) }
            guard let newest = months.max(by: { $0.period < $1.period }) else { continue }
            let line = months.sorted { $0.period < $1.period }.map { "\($0.period):\($0.amount)" }.joined(separator: ",")
            let next = Accounts.withHistory(note.body, line, newest: newest.amount)
            if next != note.body { store.replaceBody(id, with: next) }
        }
    }

    /// Registers the open tiles, searches Gmail now, then writes any new months onto the notes.
    static func searchMail(_ notes: [Note], store: NoteStore) async -> String {
        guard !searching, let base = normalized(url), acceptableToken(token) else {
            return acceptableToken(token) && normalized(url) != nil ? "" : "Add the bridge address and read token first."
        }
        let open = notes.filter { !$0.isTrashed }
        guard !open.isEmpty else { return "Add an account first." }
        searching = true
        defer { searching = false }
        let rows: [[String: String]] = open.map { note in
            ["id": note.id.uuidString, "title": note.title, "provider": Accounts.field("provider", in: note.body),
             "account_last4": Accounts.last4(Accounts.field("account", in: note.body))]
        }
        guard let endpoint = URL(string: base + "/v1/accounts"),
              let scanURL = URL(string: base + "/v1/gmail/scan?now=1"),
              let body = try? JSONSerialization.data(withJSONObject: ["accounts": rows]) else {
            return "Gmail could not be searched."
        }
        var register = URLRequest(url: endpoint)
        register.httpMethod = "POST"
        register.httpBody = body
        authorize(&register)
        guard (try? await APISession.shared.data(for: register)) != nil else { return "Gmail could not be searched." }
        var scan = URLRequest(url: scanURL)
        authorize(&scan)
        scan.timeoutInterval = 60
        guard let (data, response) = try? await APISession.shared.data(for: scan),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let payload = try? JSONDecoder().decode(ScanResult.self, from: data) else {
            return "Gmail could not be searched."
        }
        if payload.searched { await applyHistory(store: store, base: base) }
        if let snapshot = await PlaidBank.pull(notes: open, sync: false) {
            PlaidBank.apply(snapshot, notes: open, store: store)
        }
        if !payload.searched { return "Connect Gmail in Settings." }
        if payload.matched == 0 { return "No new statement." }
        return payload.matched == 1 ? "Saved 1 statement." : "Saved \(payload.matched) statements."
    }

    private static func authorize(_ request: inout URLRequest) {
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20
    }

    private static func pushEnabled() async {
        guard let base = normalized(url), acceptableToken(token), let endpoint = URL(string: base + "/v1/scan"),
              let body = try? JSONSerialization.data(withJSONObject: ["enabled": enabled]) else { return }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.httpBody = body
        authorize(&request)
        _ = try? await APISession.shared.data(for: request)
    }

    private static func normalized(_ raw: String) -> String? {
        guard let url = URL(string: raw), url.scheme?.lowercased() == "https", url.host != nil,
              url.user == nil, url.password == nil else { return nil }
        var text = url.absoluteString
        while text.hasSuffix("/") { text.removeLast() }
        return text
    }

    private static func acceptableToken(_ value: String) -> Bool {
        value.count >= 32 && value.count <= 512 && value.unicodeScalars.allSatisfy { $0.value >= 0x21 && $0.value <= 0x7E }
    }

    private static func localBook() -> Book {
        var book = Book()
        let modified = modifiedMap()
        let storedURL = url
        let storedToken = token
        if !storedURL.isEmpty || (modified["url"] ?? 0) > 0 { book.url = Slot(value: storedURL, modified: modified["url"] ?? 0) }
        if !storedToken.isEmpty || (modified["token"] ?? 0) > 0 { book.token = Slot(value: storedToken, modified: modified["token"] ?? 0) }
        if enabled || (modified["enabled"] ?? 0) > 0 {
            book.enabled = Slot(value: enabled ? "yes" : "no", modified: modified["enabled"] ?? 0)
        }
        return book
    }

    private static func merge(_ local: Book, _ remote: Book?, now: Double) -> (book: Book, writeLocal: Bool, writeRemote: Bool) {
        var book = Book()
        var writeLocal = false
        var writeRemote = false
        let url = mergeSlot(local.url, remote?.url, now: now)
        book.url = url.slot
        writeLocal = writeLocal || url.writeLocal
        writeRemote = writeRemote || url.writeRemote
        let token = mergeSlot(local.token, remote?.token, now: now)
        book.token = token.slot
        writeLocal = writeLocal || token.writeLocal
        writeRemote = writeRemote || token.writeRemote
        let enabled = mergeSlot(local.enabled, remote?.enabled, now: now)
        book.enabled = enabled.slot
        writeLocal = writeLocal || enabled.writeLocal
        writeRemote = writeRemote || enabled.writeRemote
        return (book, writeLocal, writeRemote)
    }

    private static func mergeSlot(_ local: Slot?, _ remote: Slot?, now: Double) -> (slot: Slot?, writeLocal: Bool, writeRemote: Bool) {
        let localSet = local.map { !$0.value.isEmpty || $0.modified > 0 } ?? false
        let remoteSet = remote.map { !$0.value.isEmpty || $0.modified > 0 } ?? false
        if !localSet && !remoteSet { return (nil, false, false) }
        if !localSet, let remote { return (remote, true, false) }
        if let local, !remoteSet {
            let slot = local.modified > 0 ? local : Slot(value: local.value, modified: now)
            return (slot, slot.modified != local.modified, true)
        }
        guard let local, let remote else { return (nil, false, false) }
        if local.value == remote.value {
            let modified = max(local.modified, remote.modified)
            return (Slot(value: local.value, modified: modified), local.modified != modified, remote.modified != modified)
        }
        if local.modified == 0 { return (Slot(value: local.value, modified: now), true, true) }
        if remote.modified > local.modified { return (remote, true, false) }
        if local.modified > remote.modified { return (local, false, true) }
        return (remote, true, false)
    }

    private static func apply(_ book: Book) {
        var modified = modifiedMap()
        if let url = book.url {
            UserDefaults.standard.set(url.value, forKey: urlKey)
            modified["url"] = url.modified
        }
        if let token = book.token {
            if token.value.isEmpty { Keychain.delete(tokenAccount) } else { Keychain.set(token.value, for: tokenAccount) }
            modified["token"] = token.modified
        }
        if let enabled = book.enabled {
            UserDefaults.standard.set(enabled.value == "yes", forKey: enabledKey)
            modified["enabled"] = enabled.modified
        }
        saveModified(modified)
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
              let raw = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw IntegrationError("Invalid bill bridge") }
        return Book(url: try slot(raw["url"], kind: .url), token: try slot(raw["token"], kind: .token), enabled: try slot(raw["enabled"], kind: .enabled))
    }

    private enum SlotKind { case url, token, enabled }

    private static func slot(_ value: Any?, kind: SlotKind) throws -> Slot? {
        guard let value else { return nil }
        guard let row = value as? [String: Any], let text = row["value"] as? String, let modified = row["modified"] as? NSNumber else {
            throw IntegrationError("Invalid bill bridge")
        }
        let when = modified.doubleValue
        guard when.isFinite, when >= 0, when <= 1e15 else { throw IntegrationError("Invalid bill bridge") }
        switch kind {
        case .url:
            if !text.isEmpty && normalized(text) != text { throw IntegrationError("Invalid bill bridge") }
        case .token:
            if !text.isEmpty && !acceptableToken(text) { throw IntegrationError("Invalid bill bridge") }
        case .enabled:
            if text != "yes" && text != "no" { throw IntegrationError("Invalid bill bridge") }
        }
        if text.isEmpty && when <= 0 { return nil }
        return Slot(value: text, modified: when.rounded())
    }

    private static func encode(_ book: Book) -> String? {
        var payload: [String: Any] = [:]
        if let url = book.url { payload["url"] = ["value": url.value, "modified": url.modified.rounded()] }
        if let token = book.token { payload["token"] = ["value": token.value, "modified": token.modified.rounded()] }
        if let enabled = book.enabled { payload["enabled"] = ["value": enabled.value, "modified": enabled.modified.rounded()] }
        guard JSONSerialization.isValidJSONObject(payload), let data = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private struct ScanResult: Decodable {
        let searched: Bool
        let matched: Int
    }

    private struct History: Decodable {
        let accounts: [Row]
        struct Row: Decodable { let note_id: String; let months: [Month] }
        struct Month: Decodable { let period: String; let amount: String }
    }
}
