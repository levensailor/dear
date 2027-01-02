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

    static func body(title: String, provider: String = "", account: String = "", signin: String = "", autopay: Bool = false, bill: String = "", history: String = "", schedule: BillSchedule? = nil) -> String {
        let months = (history.isEmpty ? "" : "\nbill_history: \(quote(history))")
            + (schedule.map { "\n" + $0.lines.joined(separator: "\n") } ?? "")
        return """
        ---
        provider: \(quote(provider))
        account: \(quote(account))
        signin: \(quote(signin))
        autopay: \(autopay ? "yes" : "no")
        bill: \(quote(bill))\(months)
        ---

        # \(title)
        """
    }

    static func last4(_ account: String) -> String {
        let digits = account.filter(\.isNumber)
        guard digits.count >= 4 else { return "" }
        return String(digits.suffix(4))
    }

    static func historyPoint(_ period: String, _ amount: String) -> Bool {
        guard period.range(of: #"^20\d\d-(0[1-9]|1[0-2])$"#, options: .regularExpression) != nil,
              amount.range(of: #"^\d{1,6}\.\d{2}$"#, options: .regularExpression) != nil,
              let value = Double(amount), value >= 0, value <= 100_000 else { return false }
        return true
    }

    /// Months in calendar order. The chart uses the twelve that end on the newest one.
    static func history(in body: String) -> [(period: String, amount: Double)] {
        field("bill_history", in: body).split(separator: ",").compactMap { part in
            let pieces = part.split(separator: ":", maxSplits: 1).map(String.init)
            guard pieces.count == 2, historyPoint(pieces[0], pieces[1]), let amount = Double(pieces[1]) else { return nil }
            return (pieces[0], amount)
        }.sorted { $0.period < $1.period }
    }

    /// The amount typed on the account. Gmail history does not replace it.
    static func enteredBill(in body: String) -> String {
        field("bill", in: body)
    }

    /// The newest payment saved from Gmail: its month and amount.
    static func lastPayment(in body: String) -> (period: String, amount: Double)? {
        history(in: body).last
    }

    private static let paymentMonths = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]

    /// "2026-12" as "Dec 2026". Statements are saved by month. Matches `paymentMonth` on the web.
    static func paymentMonth(_ period: String) -> String {
        let parts = period.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2, (1...12).contains(parts[1]) else { return period }
        return "\(paymentMonths[parts[1] - 1]) \(parts[0])"
    }

    /// Every month from the first payment to the newest, at most `limit`; a missing month is a gap, not zero.
    /// Matches `paymentSeries` on the web.
    static func paymentSeries(in body: String, limit: Int = 36) -> [(period: String, amount: Double?)] {
        let points = history(in: body)
        guard let first = points.first?.period, let last = points.last?.period else { return [] }
        let start = first.split(separator: "-").compactMap { Int($0) }
        let end = last.split(separator: "-").compactMap { Int($0) }
        guard start.count == 2, end.count == 2 else { return [] }
        let span = min(limit, (end[0] - start[0]) * 12 + (end[1] - start[1]) + 1)
        let amounts = Dictionary(points.map { ($0.period, $0.amount) }, uniquingKeysWith: { _, latest in latest })
        return (0..<span).reversed().map { offset in
            let index = end[0] * 12 + (end[1] - 1) - offset
            let period = String(format: "%04d-%02d", index / 12, index % 12 + 1)
            return (period, amounts[period])
        }
    }

    static func chartValues(in body: String) -> [Double?] {
        let points = Dictionary(history(in: body).map { ($0.period, $0.amount) }, uniquingKeysWith: { _, latest in latest })
        guard let latest = points.keys.max(),
              let year = Int(latest.prefix(4)), let month = Int(latest.suffix(2)) else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        guard let end = calendar.date(from: DateComponents(year: year, month: month, day: 1)) else { return [] }
        return (0..<12).reversed().map { offset in
            guard let date = calendar.date(byAdding: .month, value: -offset, to: end) else { return nil }
            let key = String(format: "%04d-%02d", calendar.component(.year, from: date), calendar.component(.month, from: date))
            return points[key]
        }
    }

    static func schedule(in body: String) -> BillSchedule? {
        BillSchedule.parse(paid: SkillsSync.field("paid", in: body), every: SkillsSync.field("every", in: body), unit: SkillsSync.field("unit", in: body))
    }

    @MainActor
    static func withSchedule(_ body: String, _ schedule: BillSchedule) -> String {
        let text = SkillsSync.withField(body, "paid", quote(schedule.paid))
        return SkillsSync.withField(SkillsSync.withField(text, "every", "\(schedule.every)"), "unit", schedule.unit.rawValue)
    }

    /// A statement for a newer month restarts the account's due-date countdown from today, as Reset does on a chore.
    @MainActor
    static func withHistory(_ body: String, _ line: String, newest: String) -> String {
        let period = line.split(separator: ",").last?.split(separator: ":").first.map(String.init) ?? ""
        guard historyPoint(period, newest) else { return body }
        let text = SkillsSync.withField(body, "bill_history", quote(line))
        guard let schedule = schedule(in: body),
              BillSchedule.resets(schedule, before: history(in: body).last?.period ?? "", after: period) else { return text }
        return withSchedule(text, BillSchedule(paid: BillSchedule.today(), every: schedule.every, unit: schedule.unit))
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
}

struct AccountBoard: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    let folder: String
    @State private var adding = false
    @State private var editing: Note?
    @State private var searching = false
    @State private var configuring = false
    @State private var banking = false
    @State private var syncNote = ""
    @State private var bank = PlaidBank.Snapshot()
    @State private var seedName = ""

    /// Four across where the board used to fit three.
    private var wide: Bool {
        #if os(iOS)
        sizeClass != .compact
        #else
        true
        #endif
    }

    private var columns: [GridItem] {
        if wide { return Array(repeating: GridItem(.flexible(), spacing: 18), count: 4) }
        return [GridItem(.adaptive(minimum: 240), spacing: 18)]
    }

    private var notes: [Note] {
        store.ordered
            .filter { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }
            .sorted { Accounts.before($0.title, $1.title) }
    }

    var body: some View {
        VStack(spacing: 0) {
        HStack(spacing: 12) {
            Button {
                searching = true
                Task {
                    syncNote = await Statements.searchMail(notes, store: store)
                    searching = false
                }
            } label: {
                Text(searching ? "Searching Gmail" : "Sync Gmail")
            }
            .designPrimaryButton()
            .disabled(searching)
            .accessibilityLabel("Sync Gmail")
            Button("Configure Gmail") { configuring = true }
                .designSecondaryButton()
                .accessibilityLabel("Configure Gmail")
            Button {
                banking = true
                Task {
                    syncNote = await PlaidBank.link()
                    await refreshBank(sync: true, announce: true)
                    banking = false
                }
            } label: {
                Text(banking ? "Linking bank" : "Link bank")
            }
            .designPrimaryButton()
            .disabled(banking)
            .accessibilityLabel("Link bank")
            Button("Sync bank") {
                banking = true
                Task {
                    await refreshBank(sync: true, announce: true)
                    banking = false
                }
            }
            .designSecondaryButton()
            .disabled(banking)
            .accessibilityLabel("Sync bank")
            if !syncNote.isEmpty {
                Text(syncNote)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.secondaryColor)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.top, 14)
        if let reconnect = bank.items.first(where: { $0.status != "ok" }) {
            HStack {
                Text("\(reconnect.institution) needs you to sign in again.")
                    .font(.system(size: 12, weight: .medium))
                Button("Reconnect") {
                    banking = true
                    Task {
                        syncNote = await PlaidBank.link(itemID: reconnect.itemID)
                        await refreshBank(sync: true, announce: true)
                        banking = false
                    }
                }
                .designSecondaryButton()
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
        }
        if !bank.accounts.isEmpty || !bank.spending.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                if !bank.accounts.isEmpty {
                    LinkedAccountStrip(snapshot: bank) { itemID in
                        Task {
                            _ = await PlaidBank.unlink(itemID)
                            bank = await PlaidBank.pull(notes: notes, sync: false) ?? PlaidBank.Snapshot()
                        }
                    }
                }
                if !bank.spending.isEmpty {
                    Text("Spending this month").font(.headline)
                    ForEach(bank.spending, id: \.category) { row in
                        Text("\(row.category.replacingOccurrences(of: "_", with: " ").lowercased())  \(row.amount)")
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
        }
        ScrollView {
            LazyVGrid(columns: columns, spacing: 18) {
                ForEach(notes) { note in
                    AccountTile(
                        note: note,
                        onEdit: { editing = note },
                        onRemove: { store.trash(note.id) }
                    )
                }
                Button { seedName = ""; adding = true } label: {
                Text("+")
                    .font(.system(size: 64 * (wide ? 0.75 : 1), weight: .medium))
                    .foregroundStyle(theme.textColor)
                    .frame(maxWidth: .infinity, minHeight: 300)
                    .paperPlate()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add account")
            }
            .padding(18)
        }
        }
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .sheet(isPresented: $adding) { AccountSheet(folder: folder, note: nil, seed: seedName) }
        .sheet(item: $editing) { note in AccountSheet(folder: folder, note: note) }
        .sheet(isPresented: $configuring) { GmailConfigSheet() }
        .task(id: notes.map { "\($0.id.uuidString)|\(Accounts.field("provider", in: $0.body))|\(Accounts.field("account", in: $0.body))" }.joined(separator: "\n")) {
            await Statements.syncTiles(notes, store: store)
            await refreshBank(sync: true)
        }
    }

    private func currentNotes() -> [Note] {
        store.ordered
            .filter { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }
            .sorted { Accounts.before($0.title, $1.title) }
    }

    private func refreshBank(sync: Bool, announce: Bool = false) async {
        var snapshot = await PlaidBank.pull(notes: currentNotes(), sync: sync)
        if sync, let first = snapshot, !first.items.isEmpty, first.upcoming.isEmpty {
            try? await Task.sleep(for: .seconds(2))
            snapshot = await PlaidBank.pull(notes: currentNotes(), sync: true) ?? first
        }
        guard var snapshot else {
            if announce { syncNote = "The bank could not be synced." }
            return
        }
        bank = snapshot
        if PlaidBank.seed(snapshot, notes: currentNotes(), folder: folder, store: store) {
            snapshot = await PlaidBank.pull(notes: currentNotes(), sync: false) ?? snapshot
            bank = snapshot
        }
        PlaidBank.apply(snapshot, notes: currentNotes(), store: store)
        if announce { syncNote = snapshot.items.isEmpty ? "Link a bank first." : "Bank synced." }
    }

}

private struct GmailConfigSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                StatementSettingsForm()
            }
            .formStyle(.grouped)
            .navigationTitle("Configure Gmail")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        #if os(macOS)
        .frame(width: 480, height: 420)
        #endif
    }
}

private struct LinkedAccountStrip: View {
    @Environment(\.dearTheme) private var theme
    let snapshot: PlaidBank.Snapshot
    let onUnlink: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Linked accounts").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 12)], spacing: 12) {
                ForEach(snapshot.accounts, id: \.accountID) { account in
                    let provider = snapshot.items.first(where: { $0.itemID == account.itemID })?.institution ?? "Bank"
                    let stat = PlaidBank.statistic(account, provider: provider)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(stat.provider)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(theme.secondaryColor)
                        Text(stat.mask.isEmpty ? stat.name : "\(stat.name) ···\(stat.mask)")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(theme.textColor)
                            .lineLimit(2)
                        Text(stat.title)
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .textCase(.uppercase)
                            .foregroundStyle(theme.secondaryColor)
                        Text(stat.value.isEmpty ? "—" : stat.value)
                            .font(.system(size: 24, weight: .semibold))
                            .foregroundStyle(theme.textColor)
                        if stat.credit, !stat.limit.isEmpty {
                            Text("of \(stat.limit) limit")
                                .font(.system(size: 12))
                                .foregroundStyle(theme.secondaryColor)
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(theme.textColor.opacity(0.12))
                                    Capsule().fill(theme.accentInk)
                                        .frame(width: geo.size.width * CGFloat(stat.ratio ?? 0))
                                }
                            }
                            .frame(height: 6)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
                    .paperPlate()
                }
            }
            HStack(spacing: 8) {
                ForEach(snapshot.items, id: \.itemID) { item in
                    Button("Unlink \(item.institution)") { onUnlink(item.itemID) }
                        .designSecondaryButton()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct AccountTile: View {
    @Environment(\.dearTheme) private var theme
    let note: Note
    let onEdit: () -> Void
    let onRemove: () -> Void
    @State private var showingHistory = false

    var body: some View {
        let body = note.body
        let provider = Accounts.field("provider", in: body)
        let account = Accounts.field("account", in: body)
        let signin = Accounts.field("signin", in: body)
        let autopay = Accounts.autopay(in: body)
        let paid = Accounts.lastPayment(in: body)
        let chart = Accounts.chartValues(in: body)
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(autopay ? "Autopay" : "No autopay")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .foregroundStyle(autopay ? theme.accentInk : theme.secondaryColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(theme.backgroundColor.opacity(0.8)))
                        .overlay(Capsule().stroke((autopay ? theme.accentInk : theme.textColor).opacity(0.2), lineWidth: 1))
                    Spacer(minLength: 0)
                    Button("Edit", action: onEdit)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .textCase(.uppercase)
                        .buttonStyle(.plain)
                        .accessibilityLabel("Edit \(note.title)")
                    Button(action: onRemove) {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(theme.textColor)
                            .frame(width: 28, height: 28)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove \(note.title)")
                }
                Text(note.title)
                    .font(.system(size: 28, weight: .black))
                    .textCase(nil)
                    .tracking(-0.4)
                    .foregroundStyle(theme.textColor)
                    .lineLimit(1)
                    .minimumScaleFactor(12.0 / 28.0)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            row("Provider", provider)
            row("Account", account)
            VStack(alignment: .leading, spacing: 2) {
                label("Sign in")
                if let url = Accounts.webURL(signin) {
                    Link(destination: url) { Text("Sign in") }
                        .font(.system(size: 17, weight: .semibold))
                        .buttonStyle(.borderless)
                } else {
                    Text("—").font(.system(size: 17)).foregroundStyle(theme.textColor)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    label("Last payment")
                    if let paid {
                        Text(Accounts.paymentMonth(paid.period))
                            .font(.system(size: 11, weight: .bold, design: .monospaced))
                            .foregroundStyle(theme.textColor)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(theme.backgroundColor.opacity(0.8)))
                            .overlay(Capsule().stroke(theme.textColor.opacity(0.15), lineWidth: 1))
                    }
                }
                Text(paid.map { String(format: "%.2f", $0.amount) } ?? "—")
                    .font(.system(size: 17, weight: paid == nil ? .regular : .bold))
                    .foregroundStyle(paid == nil ? theme.textColor : theme.accentInk)
            }
            Spacer(minLength: 0)
            HStack {
                Spacer(minLength: 0)
                if chart.contains(where: { $0 != nil }) {
                    Button { showingHistory = true } label: {
                        BillSparkline(values: chart)
                            .frame(width: 132)
                            .padding(4)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Payment history for \(note.title)")
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 300, alignment: .topLeading)
        .paperPlate()
        .sheet(isPresented: $showingHistory) { PaymentHistory(note: note) }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Edit \(note.title)") { onEdit() }
    }

    private func label(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .bold, design: .monospaced))
            .textCase(.uppercase)
            .tracking(0.6)
            .foregroundStyle(theme.secondaryColor)
    }

    private func row(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            label(name)
            Text(value.isEmpty ? "—" : value)
                .font(.system(size: 17))
                .foregroundStyle(theme.textColor)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Every saved month, the newest first, with a larger chart of the same months. Matches the web history.
private struct PaymentHistory: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dearTheme) private var theme
    let note: Note

    private struct Row: Identifiable {
        let period: String
        let amount: Double
        var id: String { period }
    }

    var body: some View {
        let series = Accounts.paymentSeries(in: note.body)
        let rows = Accounts.history(in: note.body).reversed().map { Row(period: $0.period, amount: $0.amount) }
        let present = series.compactMap { $0.amount }
        NavigationStack {
            List {
                if let first = series.first, let last = series.last, let low = present.min(), let high = present.max() {
                    Section {
                        BillSparkline(values: series.map { $0.amount }, height: 180, lineWidth: 2.5,
                                      label: "\(note.title) payments from \(Accounts.paymentMonth(first.period)) to \(Accounts.paymentMonth(last.period))")
                            .padding(.vertical, 8)
                        HStack {
                            Text(Accounts.paymentMonth(first.period))
                            Spacer()
                            Text("Low \(String(format: "%.2f", low)) · High \(String(format: "%.2f", high))")
                            Spacer()
                            Text(Accounts.paymentMonth(last.period))
                        }
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(theme.secondaryColor)
                    }
                }
                Section("Payments found in Gmail, by month") {
                    ForEach(rows) { row in
                        HStack {
                            Text(Accounts.paymentMonth(row.period)).fontWeight(.semibold)
                            Spacer()
                            Text(String(format: "%.2f", row.amount)).monospacedDigit()
                        }
                    }
                }
            }
            .navigationTitle(note.title)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        #if os(macOS)
        .frame(width: 520, height: 560)
        #endif
    }
}

private struct BillSparkline: View {
    @Environment(\.dearTheme) private var theme
    let values: [Double?]
    var height: CGFloat = 28
    var lineWidth: CGFloat = 1.75
    var label = "Twelve month bill chart from Gmail"

    var body: some View {
        Canvas { context, size in
            let present = values.compactMap { $0 }
            guard let low = present.min(), let high = present.max() else { return }
            let span = high == low ? 1 : high - low
            let pad: CGFloat = 3
            func x(_ index: Int) -> CGFloat {
                guard values.count > 1 else { return size.width / 2 }
                return pad + CGFloat(index) * (size.width - pad * 2) / CGFloat(values.count - 1)
            }
            func y(_ value: Double) -> CGFloat {
                pad + (1 - CGFloat((value - low) / span)) * (size.height - pad * 2)
            }
            var run: [CGPoint] = []
            func stroke() {
                guard !run.isEmpty else { return }
                var path = Path()
                if run.count == 1 {
                    path.move(to: CGPoint(x: run[0].x - 4, y: run[0].y))
                    path.addLine(to: CGPoint(x: run[0].x + 4, y: run[0].y))
                } else {
                    path.move(to: run[0])
                    for point in run.dropFirst() { path.addLine(to: point) }
                }
                context.stroke(path, with: .color(theme.accentInk), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                run = []
            }
            for (index, value) in values.enumerated() {
                guard let value else { stroke(); continue }
                run.append(CGPoint(x: x(index), y: y(value)))
            }
            stroke()
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .accessibilityLabel(label)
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

    init(folder: String, note: Note?, seed: String = "") {
        self.folder = folder
        self.note = note
        let body = note?.body ?? ""
        let title = note?.title ?? seed
        _name = State(initialValue: title == "Untitled" ? "" : title)
        _provider = State(initialValue: note == nil ? seed : Accounts.field("provider", in: body))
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
                EntryField(label: "Entered", prompt: "0.00", text: $bill)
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
        let history = Accounts.field("bill_history", in: note?.body ?? "")
        let schedule = note.flatMap { Accounts.schedule(in: $0.body) }
        let text = Accounts.body(title: title, provider: provider, account: account, signin: signin, autopay: autopay, bill: bill, history: history, schedule: schedule)
        if let note {
            store.replaceBody(note.id, with: text)
        } else {
            store.createNamed(in: folder, body: text, name: title)
        }
        dismiss()
    }
}
