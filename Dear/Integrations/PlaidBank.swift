import AuthenticationServices
import CloudKit
import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Bank linking through the bill bridge. The Plaid secret and access tokens stay on the service.
enum PlaidBank {
    static let ticketNote = "plaid-bank"
    static let oauthPath = "/plaid/oauth"
    static let donePath = "/plaid/done"
    static let callbackScheme = "dear"
    static let hostedDone = "dear://plaid/done"
    @MainActor private static var hostedSession: ASWebAuthenticationSession?

    struct Item: Equatable { var itemID: String; var institution: String; var status: String }
    struct Account: Equatable {
        var itemID: String; var accountID: String; var name: String; var mask: String
        var type: String; var subtype: String; var current: String; var available: String; var limit: String
    }
    struct AccountStat: Equatable {
        var provider: String; var name: String; var mask: String; var title: String
        var value: String; var limit: String; var ratio: Double?; var credit: Bool
    }
    struct Stream: Equatable { var streamID: String; var merchant: String; var amount: String; var frequency: String; var predictedNextDate: String }
    struct Spend: Equatable { var category: String; var amount: String }
    struct MonthRow: Equatable { var noteID: String; var months: [(period: String, amount: String)]
        static func == (lhs: MonthRow, rhs: MonthRow) -> Bool {
            lhs.noteID == rhs.noteID && lhs.months.map(\.period) == rhs.months.map(\.period) && lhs.months.map(\.amount) == rhs.months.map(\.amount)
        }
    }
    struct Snapshot: Equatable {
        var items: [Item] = []
        var accounts: [Account] = []
        var upcoming: [Stream] = []
        var subscriptions: [Stream] = []
        var spending: [Spend] = []
        var months: [MonthRow] = []
        var reconnect: Bool = false
    }

    static func parse(_ raw: Any) -> Snapshot {
        guard let row = raw as? [String: Any] else { return Snapshot() }
        var snapshot = Snapshot()
        snapshot.items = (row["items"] as? [[String: Any]] ?? []).compactMap { item in
            guard let id = item["item_id"] as? String, !id.isEmpty else { return nil }
            return Item(itemID: id, institution: (item["institution"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Bank", status: (item["status"] as? String) ?? "ok")
        }
        snapshot.accounts = (row["accounts"] as? [[String: Any]] ?? []).compactMap { item in
            guard let id = item["account_id"] as? String, !id.isEmpty else { return nil }
            return Account(
                itemID: item["item_id"] as? String ?? "", accountID: id,
                name: item["name"] as? String ?? "", mask: item["mask"] as? String ?? "",
                type: item["type"] as? String ?? "", subtype: item["subtype"] as? String ?? "",
                current: money(item["current"]), available: money(item["available"]), limit: money(item["limit"])
            )
        }
        snapshot.upcoming = streams(row["upcoming"])
        snapshot.subscriptions = streams(row["subscriptions"])
        snapshot.spending = (row["spending"] as? [[String: Any]] ?? []).compactMap { item in
            let amount = money(item["amount"])
            guard !amount.isEmpty else { return nil }
            return Spend(category: (item["category"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "OTHER", amount: amount)
        }
        snapshot.months = (row["months"] as? [[String: Any]] ?? []).compactMap { item in
            guard let noteID = item["note_id"] as? String, !noteID.isEmpty else { return nil }
            let months = (item["months"] as? [[String: Any]] ?? []).compactMap { point -> (String, String)? in
                guard let period = point["period"] as? String, Accounts.historyPoint(period, money(point["amount"])) else { return nil }
                return (period, money(point["amount"]))
            }
            return MonthRow(noteID: noteID, months: months)
        }
        snapshot.reconnect = row["reconnect"] as? Bool ?? false
        return snapshot
    }

    static func statistic(_ account: Account, provider: String) -> AccountStat {
        let credit = account.type == "credit" || account.subtype.localizedCaseInsensitiveContains("credit")
        let current = cents(account.current)
        let available = cents(account.available)
        let stored = cents(account.limit)
        let limitCents = stored ?? (credit ? current.flatMap { current in available.map { current + $0 } } : nil)
        let limit = limitCents.map { String(format: "%.2f", Double($0) / 100) } ?? ""
        let ratio: Double? = {
            guard credit, let current, let limitCents, limitCents > 0 else { return nil }
            return min(1, max(0, Double(current) / Double(limitCents)))
        }()
        return AccountStat(
            provider: provider.isEmpty ? "Bank" : provider,
            name: account.name.isEmpty ? "Account" : account.name,
            mask: account.mask,
            title: credit ? "Balance" : "Statement balance",
            value: account.current,
            limit: limit,
            ratio: ratio,
            credit: credit
        )
    }

    private static func cents(_ value: String) -> Int? {
        guard money(value) == value, let amount = Double(value) else { return nil }
        return Int((amount * 100).rounded())
    }

    static func foldName(_ value: String) -> String {
        value.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    static func tileMatches(_ note: Note, merchant: String) -> Bool {
        let needle = foldName(merchant)
        guard !needle.isEmpty else { return false }
        return [note.title, Accounts.field("provider", in: note.body)].contains { name in
            let hay = foldName(name)
            return !hay.isEmpty && (hay.contains(needle) || needle.contains(hay))
        }
    }

    static func missingStreams(_ snapshot: Snapshot, notes: [Note]) -> [Stream] {
        var seen = Set<String>()
        var missing: [Stream] = []
        for stream in snapshot.upcoming {
            let key = foldName(stream.merchant)
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            if notes.contains(where: { tileMatches($0, merchant: stream.merchant) }) { continue }
            missing.append(stream)
        }
        return missing
    }

    /// Plaid months replace a Gmail month for the same period. The typed bill stays as it is.
    @MainActor
    static func overlay(_ body: String, months: [(period: String, amount: String)]) -> String {
        guard !months.isEmpty else { return body }
        var byPeriod = Dictionary(uniqueKeysWithValues: Accounts.history(in: body).map { ($0.period, String(format: "%.2f", $0.amount)) })
        for month in months where Accounts.historyPoint(month.period, month.amount) {
            byPeriod[month.period] = month.amount
        }
        let line = byPeriod.keys.sorted().map { "\($0):\(byPeriod[$0]!)" }.joined(separator: ",")
        let newest = byPeriod.keys.sorted().last.flatMap { byPeriod[$0] } ?? ""
        let next = Accounts.withHistory(body, line, newest: newest)
        return withPlaidMonths(next, periods: months.map(\.period))
    }

    @MainActor
    static func withPlaidMonths(_ body: String, periods: [String]) -> String {
        var known = Set(Accounts.field("plaid_months", in: body).split(separator: ",").map(String.init).filter { !$0.isEmpty })
        for period in periods where period.range(of: #"^20\d\d-(0[1-9]|1[0-2])$"#, options: .regularExpression) != nil {
            known.insert(period)
        }
        guard !known.isEmpty else { return body }
        return SkillsSync.withField(body, "plaid_months", "\"\(known.sorted().joined(separator: ","))\"")
    }

    @MainActor
    static func pull(notes: [Note], sync: Bool) async -> Snapshot? {
        guard let payload = await post("/v1/plaid/snapshot", extra: ["accounts": tiles(notes), "sync": sync]) else { return nil }
        return parse(payload)
    }

    @MainActor
    static func link(itemID: String = "") async -> String {
        guard let payload = await post("/v1/plaid/link-token", extra: ["platform": "native", "item_id": itemID]),
              let hosted = payload["hosted_link_url"] as? String, let url = URL(string: hosted),
              let linkToken = payload["link_token"] as? String, !linkToken.isEmpty else {
            return "Add the bridge address and read token first."
        }
        switch await openHosted(url) {
        case .finished:
            break
        case .canceled:
            return ""
        case .failed:
            return "The bank sign-in window could not open."
        }
        guard await post("/v1/plaid/complete", extra: ["link_token": linkToken]) != nil else {
            return "The bank could not be linked."
        }
        return "Bank linked."
    }

    @MainActor
    static func unlink(_ itemID: String) async -> Bool {
        await post("/v1/plaid/unlink", extra: ["item_id": itemID]) != nil
    }

    @MainActor
    static func hideAccount(_ accountID: String) async -> Bool {
        await post("/v1/plaid/hide-account", extra: ["account_id": accountID]) != nil
    }

    @MainActor
    static func seed(_ snapshot: Snapshot, notes: [Note], folder: String, store: NoteStore) -> Bool {
        var created = false
        for stream in missingStreams(snapshot, notes: notes) {
            let body = Accounts.body(title: stream.merchant, provider: stream.merchant, autopay: true, bill: stream.amount)
            if store.createNamed(in: folder, body: body, name: stream.merchant) != nil { created = true }
        }
        return created
    }

    @MainActor
    static func apply(_ snapshot: Snapshot, notes: [Note], store: NoteStore) {
        for row in snapshot.months {
            guard let id = UUID(uuidString: row.noteID), let note = notes.first(where: { $0.id == id }) ?? store.note(id) else { continue }
            let next = overlay(note.body, months: row.months)
            if next != note.body { store.replaceBody(id, with: next) }
        }
    }

    private static func streams(_ raw: Any?) -> [Stream] {
        (raw as? [[String: Any]] ?? []).compactMap { item in
            let merchant = item["merchant"] as? String ?? ""
            let amount = money(item["amount"])
            guard !merchant.isEmpty, !amount.isEmpty else { return nil }
            return Stream(streamID: item["stream_id"] as? String ?? "", merchant: merchant, amount: amount, frequency: item["frequency"] as? String ?? "", predictedNextDate: item["predicted_next_date"] as? String ?? "")
        }
    }

    private static func money(_ raw: Any?) -> String {
        let text = raw as? String ?? ""
        return text.range(of: #"^\d{1,6}\.\d{2}$"#, options: .regularExpression) != nil ? text : ""
    }

    private static func tiles(_ notes: [Note]) -> [[String: String]] {
        notes.filter { !$0.isTrashed }.map { note in
            ["id": note.id.uuidString, "title": note.title, "provider": Accounts.field("provider", in: note.body),
             "account_last4": Accounts.last4(Accounts.field("account", in: note.body))]
        }
    }

    @MainActor
    private static func post(_ path: String, extra: [String: Any]) async -> [String: Any]? {
        guard let base = Statements.bridgeBase(), Statements.bridgeToken().count >= 32,
              let ticket = await makeTicket(),
              let endpoint = URL(string: base + path) else { return nil }
        var body = extra
        body["ticket"] = ticket
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.httpBody = data
        request.setValue("Bearer \(Statements.bridgeToken())", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 30
        guard let (reply, response) = try? await APISession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 200,
              let payload = try? JSONSerialization.jsonObject(with: reply) as? [String: Any] else { return nil }
        return payload
    }

    private static func makeTicket() async -> String? {
        let name = UUID().uuidString
        let record = CKRecord(recordType: NoteShare.recordType, recordID: CKRecord.ID(recordName: name))
        record["note"] = ticketNote as CKRecordValue
        record["expires"] = Date().addingTimeInterval(120) as CKRecordValue
        do {
            _ = try await CKContainer(identifier: CloudSync.containerID).publicCloudDatabase.modifyRecords(saving: [record], deleting: [])
            return name
        } catch {
            return nil
        }
    }

    private enum HostedResult { case finished, canceled, failed }

    @MainActor
    private static func openHosted(_ url: URL) async -> HostedResult {
        await withCheckedContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { callback, error in
                hostedSession = nil
                if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    continuation.resume(returning: .canceled)
                    return
                }
                let finished = error == nil && callback?.absoluteString.hasPrefix(hostedDone) == true
                continuation.resume(returning: finished ? .finished : .failed)
            }
            hostedSession = session
            session.presentationContextProvider = HostedAnchor.shared
            session.prefersEphemeralWebBrowserSession = false
            if !session.start() {
                hostedSession = nil
                continuation.resume(returning: .failed)
            }
        }
    }
}

private final class HostedAnchor: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = HostedAnchor()
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        #if os(macOS)
        NSApp.keyWindow ?? NSApp.windows.first ?? ASPresentationAnchor()
        #else
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).first { $0.isKeyWindow } ?? ASPresentationAnchor()
        #endif
    }
}
