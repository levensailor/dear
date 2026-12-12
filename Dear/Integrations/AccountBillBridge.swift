import Foundation
import SwiftUI

/// Pulls approved monthly bill snapshots from the private Dear bill bridge.
/// Dear's NoteStore then sends the updated notes to the user's private CloudKit zone.
@MainActor
enum AccountBillBridge {
    static let endpointKey = "DearBillBridgeURL"
    static let tokenKey = "dear-bills-read-token"

    struct Bill: Decodable {
        let category: String
        let period: String
        let amount: String
        let provider: String
        let quality: String
        let source: String
    }

    struct Feed: Decodable {
        let schema_version: Int
        let bills: [Bill]
    }

    /// First title is the one created when the tile does not exist yet.
    static let titles: [String: [String]] = [
        "power": ["Power"],
        "water": ["Water"],
        "internet": ["Internet"],
        "cell_phone": ["Cell Phone"],
        "gas": ["Natural Gas", "Gas"],
        "mortgage": ["Mortgage/Rent"],
        "daycare": ["Daycare"],
        "insurance": ["Insurance"],
        "support": ["Child Support"],
        "trash": ["Trash"],
        "other": ["Other"]
    ]

    enum BridgeError: LocalizedError {
        case notConfigured, invalidEndpoint, invalidResponse
        var errorDescription: String? {
            switch self {
            case .notConfigured: "Configure your Dear bill bridge first."
            case .invalidEndpoint: "Bridge URL must be a valid HTTPS address."
            case .invalidResponse: "The bill bridge returned an invalid response."
            }
        }
    }

    static var isConfigured: Bool {
        !(UserDefaults.standard.string(forKey: endpointKey) ?? "").isEmpty &&
        !(Keychain.get(tokenKey) ?? "").isEmpty
    }

    static func sync(folder: String, store: NoteStore) async throws -> Int {
        let raw = UserDefaults.standard.string(forKey: endpointKey) ?? ""
        guard !raw.isEmpty, let token = Keychain.get(tokenKey), !token.isEmpty else {
            throw BridgeError.notConfigured
        }
        guard let base = URL(string: raw), base.scheme?.lowercased() == "https",
              base.host != nil, base.user == nil, base.password == nil else {
            throw BridgeError.invalidEndpoint
        }
        var request = URLRequest(url: base.appending(path: "v1/bills"))
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse,
              response.statusCode == 200,
              data.count < 256_000,
              let feed = try? JSONDecoder().decode(Feed.self, from: data),
              feed.schema_version == 1 else {
            throw BridgeError.invalidResponse
        }
        var count = 0
        for bill in feed.bills {
            guard let names = titles[bill.category],
                  bill.period.range(of: #"^20\d\d-(0[1-9]|1[0-2])$"#, options: .regularExpression) != nil,
                  ["observed", "estimate"].contains(bill.quality),
                  let value = Decimal(string: bill.amount), value >= 0, value <= 100_000 else { continue }
            let sameCategory = store.ordered.first { note in
                !note.isTrashed && (note.folder == folder || note.folder.hasPrefix(folder + "/")) &&
                names.contains { note.title.caseInsensitiveCompare($0) == .orderedSame }
            }
            if let note = sameCategory {
                if Accounts.field("bill_period", in: note.body) > bill.period { continue }
                let body = updated(note.body, bill: bill)
                if body != note.body {
                    store.replaceBody(note.id, with: body)
                    count += 1
                }
            } else {
                var body = Accounts.body(title: names[0], provider: bill.provider)
                body = updated(body, bill: bill)
                if store.createNamed(in: folder, body: body, name: names[0]) != nil { count += 1 }
            }
        }
        return count
    }

    private static func updated(_ body: String, bill: Bill) -> String {
        var result = body
        let amount = bill.amount.replacingOccurrences(of: "\"", with: "")
        result = SkillsSync.withField(result, "bill", "\"\(amount)\"")
        result = SkillsSync.withField(result, "bill_period", "\"\(bill.period)\"")
        result = SkillsSync.withField(result, "bill_quality", "\"\(bill.quality)\"")
        result = SkillsSync.withField(result, "bill_source", "\"\(bill.source)\"")
        return result
    }
}

struct AccountBillBridgeSettings: View {
    @Environment(\.dismiss) private var dismiss
    @State private var url = UserDefaults.standard.string(forKey: AccountBillBridge.endpointKey) ?? ""
    @State private var token = Keychain.get(AccountBillBridge.tokenKey) ?? ""

    var body: some View {
        NavigationStack {
            Form {
                TextField("Bridge URL", text: $url, prompt: Text("https://bills.example.com/"))
                    .textContentType(.URL)
                SecureField("Read-only access token", text: $token)
                Text("The read token stays in this device's Keychain. Dear writes the amounts into your notes, and iCloud syncs those notes. The bridge never sees your iCloud or bank login.")
                    .font(.caption)
            }
            .navigationTitle("Bill sync")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        UserDefaults.standard.set(url.trimmingCharacters(in: .whitespacesAndNewlines), forKey: AccountBillBridge.endpointKey)
                        let value = token.trimmingCharacters(in: .whitespacesAndNewlines)
                        if value.isEmpty { Keychain.delete(AccountBillBridge.tokenKey) }
                        else { Keychain.set(value, for: AccountBillBridge.tokenKey) }
                        dismiss()
                    }
                }
            }
        }
        #if os(macOS)
        .frame(width: 500, height: 300)
        #endif
    }
}
