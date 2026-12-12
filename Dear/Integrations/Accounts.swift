import SwiftUI

/// Monthly bills stored as notes in an Accounts folder.
enum Accounts {
    static let starterTitles = ["Power", "Water", "Mortgage/Rent", "Gym", "Internet"]

    /// "Accounts" and "Accounts 2" are this integration, even before this device has a config for them.
    static func isAccountRoot(_ folder: String) -> Bool {
        folder.range(of: #"^Accounts(?: \d+)?$"#, options: .regularExpression) != nil
    }

    static func isAccountTree(_ folder: String) -> Bool {
        guard let top = folder.split(separator: "/").first else { return false }
        return isAccountRoot(String(top))
    }

    static func field(_ key: String, in body: String) -> String {
        SkillsSync.field(key, in: body) ?? ""
    }

    static func autopay(in body: String) -> Bool {
        let value = field("autopay", in: body).lowercased()
        return value == "yes" || value == "true"
    }

    static func webURL(_ raw: String) -> URL? {
        guard let url = URL(string: raw), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host != nil else { return nil }
        return url
    }

    /// Starter names stay in the order they were introduced. Anything else is alphabetical after them.
    static func before(_ a: String, _ b: String) -> Bool {
        let order = starterTitles.map { $0.lowercased() }
        let ia = order.firstIndex(of: a.lowercased())
        let ib = order.firstIndex(of: b.lowercased())
        switch (ia, ib) {
        case let (ia?, ib?): return ia < ib
        case (_?, nil): return true
        case (nil, _?): return false
        default: return a.localizedStandardCompare(b) == .orderedAscending
        }
    }

    static func body(title: String, provider: String = "", account: String = "", signin: String = "", autopay: Bool = false, bill: String = "") -> String {
        """
        ---
        provider: \(quote(provider))
        account: \(quote(account))
        signin: \(quote(signin))
        autopay: \(autopay ? "yes" : "no")
        bill: \(quote(bill))
        ---

        # \(title)
        """
    }

    /// A quoted scalar. Quotes and slashes in the value are dropped so the reader can strip one pair of quotes.
    private static func quote(_ value: String) -> String {
        let clean = value
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "\\", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "\"\(clean)\""
    }

    /// Amount, and the billed month when the bridge has recorded one.
    static func lastMonthLabel(in body: String) -> String {
        let bill = field("bill", in: body)
        let period = field("bill_period", in: body)
        if bill.isEmpty { return period }
        if period.isEmpty { return bill }
        return "\(bill) · \(period)"
    }
}

struct AccountBoard: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    let folder: String
    @State private var adding = false
    @State private var editing: Note?
    @State private var billSettings = false
    @State private var billSyncStatus = ""
    @State private var syncingBills = false

    private var notes: [Note] {
        store.ordered
            .filter { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }
            .sorted { Accounts.before($0.title, $1.title) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button("Sync bills") { Task { await refreshBills() } }
                    .disabled(syncingBills || !AccountBillBridge.isConfigured)
                Button("Configure bill sync") { billSettings = true }
                Text(billSyncStatus).font(.caption).foregroundStyle(theme.secondaryColor)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 18)], spacing: 18) {
                ForEach(notes) { note in
                    AccountTile(note: note, onEdit: { editing = note }, onRemove: { store.trash(note.id) })
                }
                Button { adding = true } label: {
                Text("+")
                    .font(.system(size: 64, weight: .medium))
                    .foregroundStyle(theme.textColor)
                    .frame(maxWidth: .infinity, minHeight: 300)
                    .background {
                        Rectangle()
                            .fill(theme.backgroundColor)
                            .overlay(Rectangle().stroke(Color.black, lineWidth: 3))
                            .shadow(color: .black, radius: 0, x: 4, y: 4)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add account")
            }
            }
            .padding(18)
        }
        .background(theme.backgroundColor)
        .sheet(isPresented: $adding) { AccountSheet(folder: folder, note: nil) }
        .sheet(item: $editing) { note in AccountSheet(folder: folder, note: note) }
        .sheet(isPresented: $billSettings) { AccountBillBridgeSettings() }
        .task {
            guard AccountBillBridge.isConfigured else { return }
            let key = "DearBillSyncLast-\(folder)"
            let last = UserDefaults.standard.object(forKey: key) as? Date ?? .distantPast
            if Date().timeIntervalSince(last) >= 24 * 60 * 60 { await refreshBills() }
        }
    }

    private func refreshBills() async {
        guard !syncingBills else { return }
        syncingBills = true
        defer { syncingBills = false }
        do {
            let count = try await AccountBillBridge.sync(folder: folder, store: store)
            billSyncStatus = count == 1 ? "Updated 1 account" : "Updated \(count) accounts"
            UserDefaults.standard.set(Date(), forKey: "DearBillSyncLast-\(folder)")
        } catch {
            billSyncStatus = error.localizedDescription
        }
    }
}

private struct AccountTile: View {
    @Environment(\.dearTheme) private var theme
    let note: Note
    let onEdit: () -> Void
    let onRemove: () -> Void

    var body: some View {
        let body = note.body
        let provider = Accounts.field("provider", in: body)
        let account = Accounts.field("account", in: body)
        let signin = Accounts.field("signin", in: body)
        VStack(alignment: .leading, spacing: 10) {
            Text(note.title)
                .font(.system(size: 28, weight: .black))
                .textCase(.uppercase)
                .tracking(-0.4)
                .foregroundStyle(theme.textColor)
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.trailing, 28)
                .contentShape(Rectangle())
                .onTapGesture(perform: onEdit)
            row("Provider", provider)
            row("Account", account)
            VStack(alignment: .leading, spacing: 2) {
                Text("Sign in")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .textCase(.uppercase)
                    .tracking(0.6)
                    .foregroundStyle(theme.secondaryColor)
                if let url = Accounts.webURL(signin) {
                    Link(destination: url) { Text("Sign in") }
                        .font(.system(size: 15, weight: .semibold))
                        .buttonStyle(.borderless)
                } else {
                    Text("—").font(.system(size: 15)).foregroundStyle(theme.textColor)
                }
            }
            row("Autopay", Accounts.autopay(in: body) ? "Yes" : "No")
            row("Last month", Accounts.lastMonthLabel(in: body))
            Spacer(minLength: 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .onTapGesture(perform: onEdit)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 300, alignment: .topLeading)
        .background {
            Rectangle()
                .fill(theme.backgroundColor)
                .overlay(Rectangle().stroke(Color.black, lineWidth: 3))
                .shadow(color: .black, radius: 0, x: 4, y: 4)
        }
        .overlay(alignment: .topTrailing) {
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(theme.textColor)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove \(note.title)")
            .padding(8)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Edit \(note.title)") { onEdit() }
    }

    private func row(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .textCase(.uppercase)
                .tracking(0.6)
                .foregroundStyle(theme.secondaryColor)
            Text(value.isEmpty ? "—" : value)
                .font(.system(size: 15))
                .foregroundStyle(theme.textColor)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onTapGesture(perform: onEdit)
    }
}

private struct AccountSheet: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let folder: String
    let note: Note?

    @State private var name: String
    @State private var provider: String
    @State private var account: String
    @State private var signin: String
    @State private var autopay: Bool
    @State private var bill: String

    init(folder: String, note: Note?) {
        self.folder = folder
        self.note = note
        let body = note?.body ?? ""
        let title = note?.title ?? ""
        _name = State(initialValue: title == "Untitled" ? "" : title)
        _provider = State(initialValue: Accounts.field("provider", in: body))
        _account = State(initialValue: Accounts.field("account", in: body))
        _signin = State(initialValue: Accounts.field("signin", in: body))
        _autopay = State(initialValue: Accounts.autopay(in: body))
        _bill = State(initialValue: Accounts.field("bill", in: body))
    }

    var body: some View {
        NavigationStack {
            Form {
                EntryField(label: "Name", prompt: "Power", text: $name)
                EntryField(label: "Provider", prompt: "Progress Energy", text: $provider)
                EntryField(label: "Account number", prompt: "Account number", text: $account)
                EntryField(label: "Sign-in link", prompt: "https://", text: $signin)
                Toggle("Autopay", isOn: $autopay)
                EntryField(label: "Last month's bill", prompt: "0.00", text: $bill)
            }
            .formStyle(.grouped)
            .navigationTitle(note == nil ? "Add account" : "Edit account")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
            }
        }
        #if os(macOS)
        .frame(width: 480, height: 520)
        #endif
    }

    private func save() {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        let text = Accounts.body(title: title, provider: provider, account: account, signin: signin, autopay: autopay, bill: bill)
        if let note {
            store.replaceBody(note.id, with: text)
        } else {
            store.createNamed(in: folder, body: text, name: title)
        }
        dismiss()
    }
}
