import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// The Gifts board: an occasion, its recipients with budget against spent, and the gift pipeline from Idea to Given.
/// Every gift is a note in the Gifts folder and `_gifts.md` holds the occasions. Matches `GiftsView` on the web.
/// Text from a gift is shown with `Text(verbatim:)`, so nothing in it is read as markdown or a link.
struct GiftsBoard: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    let folder: String

    @State private var occasion = ""
    @State private var recipient: String?
    @State private var editing: GiftEdit?
    @State private var occasionForm: OccasionForm?
    @State private var recipientForm: RecipientForm?
    @State private var settingsOpen = false
    @State private var exportOpen = false
    @State private var importOpen = false

    private var root: String { folder.split(separator: "/").first.map(String.init) ?? folder }
    private var tree: [Note] {
        store.ordered.filter { !$0.isTrashed && ($0.folder == root || $0.folder.hasPrefix(root + "/")) }
    }
    private var configNote: Note? {
        let id = Gifts.configID(folder: root)
        let configs = tree.filter { Gifts.isConfig(path: $0.path, body: $0.body) }
        return configs.first { $0.id == id } ?? configs.min { $0.id.uuidString < $1.id.uuidString }
    }
    private var config: Gifts.Config {
        configNote.map { Gifts.readConfig($0.body) } ?? Gifts.freshConfig(year: Self.thisYear)
    }
    private var gifts: [(note: Note, fields: Gifts.Fields)] {
        tree.filter { !Gifts.isConfig(path: $0.path, body: $0.body) }.map { ($0, Gifts.read($0.body)) }
    }
    private var occasions: [String] { Gifts.occasionNames(config, gifts: gifts.map(\.fields)) }
    private var current: String {
        occasions.first { $0.lowercased() == occasion.lowercased() } ?? occasions.first ?? ""
    }
    private var totals: Gifts.Totals { Gifts.totals(config, occasion: current, gifts: gifts.map(\.fields)) }
    private var shown: [(note: Note, fields: Gifts.Fields)] {
        gifts.filter { item in
            item.fields.occasion.lowercased() == current.lowercased()
                && (recipient.map { item.fields.recipient.lowercased() == $0.lowercased() } ?? true)
        }
    }

    private static var thisYear: Int { Calendar.current.component(.year, from: Date()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            summary
            chips
            Divider().opacity(0.4)
            pipeline
        }
        .background(theme.backgroundColor)
        .sheet(item: $editing) { edit in
            GiftSheet(edit: edit, recipients: totals.recipients.map(\.name), occasions: occasions, currency: config.currency, folder: root)
        }
        .sheet(item: $occasionForm) { form in
            OccasionSheet(form: form, occasions: occasions) { from, to in
                if let from { saveConfig(Gifts.copyOccasion(config, from: from, to: to)) } else { saveConfig(Gifts.withOccasion(config, to)) }
                occasion = Gifts.cleanName(to)
                recipient = nil
            }
        }
        .sheet(item: $recipientForm) { form in
            RecipientSheet(form: form) { name, budget in
                var next = config
                if let old = form.original, old.lowercased() != Gifts.cleanName(name).lowercased() {
                    next = Gifts.withoutRecipient(next, occasion: current, name: old)
                }
                saveConfig(Gifts.withRecipient(next, occasion: current, name: name, budget: budget))
            }
        }
        .sheet(isPresented: $settingsOpen) {
            GiftSettingsSheet(currency: config.currency, tax: config.tax) { currency, tax in
                var next = config
                next.currency = currency
                next.tax = tax
                saveConfig(next)
            }
        }
        .sheet(isPresented: $exportOpen) {
            GiftExportSheet(gifts: gifts.map(\.fields), currentOccasion: current)
        }
        .sheet(isPresented: $importOpen) {
            GiftImportSheet(occasions: occasions, initialOccasion: current, currency: config.currency) { items in
                for item in items {
                    store.createNamed(in: root, body: Gifts.body(item), name: item.title)
                }
            }
        }
    }

    // MARK: Parts

    private var header: some View {
        HStack(spacing: 8) {
            Menu {
                ForEach(occasions, id: \.self) { name in
                    Button { occasion = name; recipient = nil } label: { Text(verbatim: name) }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(verbatim: current.isEmpty ? "No occasion" : current)
                        .font(.system(size: 16, weight: .bold))
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                }
                .foregroundStyle(theme.textColor)
            }
            .giftMenu()
            .accessibilityLabel("Occasion")
            Spacer(minLength: 8)
            Button { occasionForm = OccasionForm(copyFrom: nil, name: "") } label: { Label("New occasion", systemImage: "plus") }
            Button {
                let from = current
                occasionForm = OccasionForm(copyFrom: from, name: Gifts.nextOccasionName(from, thisYear: Self.thisYear))
            } label: { Label("Copy last year's recipients and budgets", systemImage: "doc.on.doc") }
                .disabled(current.isEmpty)
            Button { settingsOpen = true } label: { Label("Tax and currency", systemImage: "gearshape") }
            Button { exportOpen = true } label: { Label("Export CSV", systemImage: "square.and.arrow.up") }
                .disabled(gifts.isEmpty)
            Button { importOpen = true } label: { Label("Import CSV", systemImage: "square.and.arrow.down") }
                .disabled(current.isEmpty)
            Button {
                editing = GiftEdit(note: nil, fields: Gifts.Fields(recipient: recipient ?? "", occasion: current, currency: config.currency))
            } label: { Label("Add gift", systemImage: "gift") }
                .buttonStyle(.borderedProminent)
                .disabled(current.isEmpty)
        }
        .labelStyle(.iconOnly)
        .controlSize(.small)
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 8)
    }

    private var summary: some View {
        let t = totals
        let money = { (amount: Int) in Gifts.formatMoney(amount, currency: config.currency) }
        return VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: t.budget > 0 ? "\(money(t.spent)) spent of \(money(t.budget))" : "\(money(t.spent)) spent")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(t.budget > 0 && t.spent > t.budget ? Color.red : theme.textColor)
            HStack(spacing: 10) {
                if t.planned > 0 { Text(verbatim: "\(money(t.planned)) still to buy") }
                if !config.tax.isEmpty { Text(verbatim: "Includes \(config.tax)% tax") }
                if t.otherCurrency > 0 { Text(verbatim: "\(t.otherCurrency) in another currency not counted") }
            }
            .font(.system(size: 11))
            .foregroundStyle(theme.secondaryColor)
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(name: "All", spent: totals.spent, budget: totals.budget > 0 ? totals.budget : nil, selected: recipient == nil) { recipient = nil }
                ForEach(totals.recipients, id: \.name) { row in
                    chip(name: row.name, spent: row.spent, budget: row.budget, selected: recipient?.lowercased() == row.name.lowercased()) {
                        recipient = row.name
                    }
                    .contextMenu {
                        Button("Edit budget") {
                            let listed = config.occasions.first { $0.name.lowercased() == current.lowercased() }?.recipients
                                .first { $0.name.lowercased() == row.name.lowercased() }
                            recipientForm = RecipientForm(original: row.name, name: row.name, budget: listed?.budget ?? "")
                        }
                        Button("Remove from this occasion", role: .destructive) {
                            saveConfig(Gifts.withoutRecipient(config, occasion: current, name: row.name))
                            if recipient?.lowercased() == row.name.lowercased() { recipient = nil }
                        }
                    }
                }
                Button { recipientForm = RecipientForm(original: nil, name: "", budget: "") } label: {
                    Label("Recipient", systemImage: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .overlay(Capsule().strokeBorder(theme.textColor.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                }
                .buttonStyle(.plain)
                .disabled(current.isEmpty)
                .accessibilityLabel("Add recipient")
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 10)
        }
    }

    private func chip(name: String, spent: Int, budget: Int?, selected: Bool, action: @escaping () -> Void) -> some View {
        let over = budget.map { spent > $0 } ?? false
        let amount = budget.map { "\(Gifts.formatMoney(spent, currency: config.currency)) / \(Gifts.formatMoney($0, currency: config.currency))" }
            ?? Gifts.formatMoney(spent, currency: config.currency)
        return Button(action: action) {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: name).font(.system(size: 12, weight: .bold)).lineLimit(1)
                Text(verbatim: amount).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(over ? Color.red : theme.secondaryColor)
            }
            .foregroundStyle(theme.textColor)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(selected ? theme.accentColor.opacity(0.22) : theme.textColor.opacity(0.05)))
            .overlay(Capsule().stroke(selected ? theme.accentColor : theme.textColor.opacity(0.12), lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name), \(amount)")
    }

    private var pipeline: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 12) {
                ForEach(Gifts.Status.allCases) { status in
                    column(status)
                }
            }
            .padding(16)
        }
    }

    private func column(_ status: Gifts.Status) -> some View {
        let items = shown.filter { $0.fields.status == status }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(status.label).font(.system(size: 11, weight: .bold, design: .monospaced)).textCase(.uppercase)
                Spacer()
                Text("\(items.count)").font(.system(size: 11, design: .monospaced))
            }
            .foregroundStyle(theme.secondaryColor)
            ScrollView(.vertical) {
                LazyVStack(spacing: 8) {
                    ForEach(items, id: \.note.id) { item in
                        GiftCard(fields: item.fields, currency: config.currency,
                                 onOpen: { editing = GiftEdit(note: item.note, fields: item.fields) },
                                 onStatus: { setStatus(item.note, $0) },
                                 onTrash: { store.trash(item.note.id) })
                    }
                    if items.isEmpty {
                        Text("Nothing here").font(.system(size: 11)).foregroundStyle(theme.secondaryColor.opacity(0.7))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
            }
        }
        .padding(10)
        .frame(width: 230)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(RoundedRectangle(cornerRadius: 10).fill(theme.textColor.opacity(0.04)))
    }

    // MARK: Changes

    /// Rewrites the gift from its text as it is now, so a status change never undoes an edit made on another device.
    private func setStatus(_ note: Note, _ status: Gifts.Status) {
        var next = Gifts.read(store.currentBody(note.id))
        next.status = status
        let text = Gifts.body(next)
        if text != note.body { store.replaceBody(note.id, with: text) }
    }

    private func saveConfig(_ next: Gifts.Config) {
        let text = Gifts.configBody(next)
        if let note = configNote {
            if text != note.body { store.replaceBody(note.id, with: text) }
        } else {
            store.createNamed(in: root, body: text, name: Gifts.configFileBase, id: Gifts.configID(folder: root))
        }
    }
}

private extension View {
    @ViewBuilder
    func giftMenu() -> some View {
        #if os(macOS)
        menuStyle(.borderlessButton).fixedSize()
        #else
        fixedSize()
        #endif
    }
}

struct GiftEdit: Identifiable {
    let id = UUID()
    var note: Note?
    var fields: Gifts.Fields
}

struct OccasionForm: Identifiable {
    let id = UUID()
    var copyFrom: String?
    var name: String
}

struct RecipientForm: Identifiable {
    let id = UUID()
    var original: String?
    var name: String
    var budget: String
}

private struct GiftCard: View {
    @Environment(\.dearTheme) private var theme
    let fields: Gifts.Fields
    let currency: String
    var onOpen: () -> Void
    var onStatus: (Gifts.Status) -> Void
    var onTrash: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if !fields.image.isEmpty { GiftThumbnail(dataURL: fields.image, size: 48) }
            Text(verbatim: fields.title).font(.system(size: 13, weight: .semibold)).lineLimit(3)
            HStack(spacing: 6) {
                if !fields.recipient.isEmpty { Text(verbatim: fields.recipient).font(.system(size: 11, weight: .bold)) }
                if !fields.price.isEmpty {
                    Text(verbatim: Gifts.formatMoney(Gifts.cents(fields.price), currency: fields.currency))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(fields.currency == currency ? theme.textColor : theme.secondaryColor)
                }
                if !fields.availability.isEmpty {
                    Text(verbatim: Gifts.availabilityLabel(fields.availability))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(fields.availability == "out_of_stock" ? Color.red : theme.secondaryColor)
                }
            }
            if !fields.checkedAt.isEmpty {
                Text(verbatim: "Price \(ProductUnfurl.asOf(fields.checkedAt))").font(.system(size: 10.5)).foregroundStyle(theme.secondaryColor)
            }
            if !fields.store.isEmpty { Text(verbatim: fields.store).font(.system(size: 11)).foregroundStyle(theme.secondaryColor).lineLimit(1) }
            if !fields.hiddenWhere.isEmpty {
                Label { Text(verbatim: fields.hiddenWhere) } icon: { Image(systemName: "eye.slash") }
                    .font(.system(size: 10.5)).foregroundStyle(theme.secondaryColor).lineLimit(1)
            }
            HStack(spacing: 6) {
                Menu {
                    ForEach(Gifts.Status.allCases) { status in
                        Button(status.label) { onStatus(status) }.disabled(status == fields.status)
                    }
                } label: { Text(fields.status.label).font(.system(size: 11, weight: .semibold)) }
                    .giftMenu()
                    .accessibilityLabel("Status for \(fields.title)")
                Spacer(minLength: 0)
                if let next = fields.status.next {
                    Button { onStatus(next) } label: { Image(systemName: "arrow.right") }
                        .buttonStyle(.plain)
                        .help("Move to \(next.label)")
                        .accessibilityLabel("Move \(fields.title) to \(next.label)")
                }
                Button(action: onTrash) { Image(systemName: "trash") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Trash \(fields.title)")
            }
            .foregroundStyle(theme.textColor)
            .padding(.top, 2)
        }
        .foregroundStyle(theme.textColor)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperPlate()
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Edit") { onOpen() }
    }
}

private struct GiftSheet: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let edit: GiftEdit
    let recipients: [String]
    let occasions: [String]
    let currency: String
    let folder: String
    @State private var fields: Gifts.Fields
    @State private var lookup = Lookup.idle

    enum Lookup: Equatable {
        case idle, loading
        case ready(String)
        case manual(String)
    }

    init(edit: GiftEdit, recipients: [String], occasions: [String], currency: String, folder: String) {
        self.edit = edit
        self.recipients = recipients
        self.occasions = occasions
        self.currency = currency
        self.folder = folder
        var start = edit.fields
        if edit.note == nil, start.currency.isEmpty { start.currency = currency }
        _fields = State(initialValue: start)
    }

    var body: some View {
        NavigationStack {
            Form {
                HStack(alignment: .bottom) {
                    EntryField(label: "Link", prompt: "Paste a product link", text: $fields.url)
                    Button("Fill in") { lookUp(refresh: false) }
                        .disabled(Gifts.cleanURL(fields.url).isEmpty || lookup == .loading)
                }
                if let message = lookupMessage {
                    HStack(spacing: 6) {
                        if lookup == .loading { ProgressView().controlSize(.small) }
                        Text(verbatim: message).font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if !fields.image.isEmpty { GiftThumbnail(dataURL: fields.image, size: 96) }
                EntryField(label: "Gift", prompt: "Lego set", text: $fields.title)
                HStack {
                    EntryField(label: "For", prompt: "Mom", text: $fields.recipient)
                    if !recipients.isEmpty {
                        Menu {
                            ForEach(recipients, id: \.self) { name in Button { fields.recipient = name } label: { Text(verbatim: name) } }
                        } label: { Image(systemName: "person.crop.circle") }
                            .giftMenu()
                            .accessibilityLabel("Choose recipient")
                    }
                }
                Picker("Occasion", selection: $fields.occasion) {
                    ForEach(occasions.contains(fields.occasion) ? occasions : occasions + [fields.occasion], id: \.self) { name in
                        Text(verbatim: name).tag(name)
                    }
                }
                Picker("Status", selection: $fields.status) {
                    ForEach(Gifts.Status.allCases) { status in Text(status.label).tag(status) }
                }
                EntryField(label: "Store", prompt: "Toy Barn", text: $fields.store)
                HStack {
                    EntryField(label: "Price", prompt: "24.99", text: $fields.price)
                    Picker("Currency", selection: $fields.currency) {
                        ForEach(Gifts.currencies, id: \.self) { code in Text(code).tag(code) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                Picker("Availability", selection: $fields.availability) {
                    ForEach(Gifts.availabilities.map { $0.value }, id: \.self) { value in Text(Gifts.availabilityLabel(value)).tag(value) }
                }
                if !fields.checkedAt.isEmpty {
                    HStack {
                        Text(verbatim: "Price and availability \(ProductUnfurl.asOf(fields.checkedAt))").font(.footnote).foregroundStyle(.secondary)
                        Spacer()
                        if let wait = ProductUnfurl.refreshWait(fields, now: Date()) {
                            Button("Refresh") { lookUp(refresh: true) }
                                .disabled(wait > 0 || lookup == .loading)
                                .help(wait > 0 ? "Checked in the last 15 minutes" : "Read the product page again")
                        }
                    }
                }
                EntryField(label: "Hidden where", prompt: "Hall closet, top shelf", text: $fields.hiddenWhere)
                Section("Notes") {
                    TextEditor(text: $fields.notes).frame(minHeight: 80)
                }
                if !fields.price.isEmpty, Gifts.cleanMoney(fields.price).isEmpty {
                    Text("Enter the price as a number, like 24.99.").font(.footnote).foregroundStyle(.red)
                }
                if !fields.url.isEmpty, Gifts.cleanURL(fields.url).isEmpty {
                    Text("Links must start with http:// or https://.").font(.footnote).foregroundStyle(.red)
                }
                if let note = edit.note {
                    Button("Move to Trash", role: .destructive) {
                        store.trash(note.id)
                        dismiss()
                    }
                }
            }
            .formStyle(.grouped)
            .onChange(of: fields.url) { old, new in
                if old.trimmingCharacters(in: .whitespaces).isEmpty, !Gifts.cleanURL(new).isEmpty, lookup != .loading { lookUp(refresh: false) }
            }
            .navigationTitle(edit.note == nil ? "Add gift" : "Edit gift")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(Gifts.cleanLine(fields.title, max: Gifts.Limit.title).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(width: 520, height: 760)
        #endif
    }

    private var lookupMessage: String? {
        switch lookup {
        case .idle: nil
        case .loading: "Looking up the product…"
        case .ready(let store): "Filled in from \(store.isEmpty ? "the store" : store). Check the details before saving."
        case .manual(let store): "\(store.isEmpty ? "This store" : store) doesn't share product details, so enter them below."
        }
    }

    /// Fills the form from the product page. The answer lands on the form as it is by then, so typing meanwhile is kept.
    private func lookUp(refresh: Bool) {
        let url = fields.url
        lookup = .loading
        Task {
            let result = await ProductUnfurl.lookup(url, refresh: refresh)
            fields = ProductUnfurl.apply(result, to: fields, now: Date())
            switch result {
            case .ready(_, let product): lookup = .ready(product.store)
            case .manual(_, let store): lookup = .manual(store)
            }
        }
    }

    private func save() {
        let text = Gifts.body(fields)
        let title = Gifts.cleanLine(fields.title, max: Gifts.Limit.title)
        if let note = edit.note {
            store.replaceBody(note.id, with: text)
        } else {
            store.createNamed(in: folder, body: text, name: title)
        }
        dismiss()
    }
}

/// A gift's stored thumbnail. Only the JPEG data URL in the note is drawn; nothing is loaded from the store's site.
struct GiftThumbnail: View {
    let dataURL: String
    let size: CGFloat

    private final class Box {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    private static let cache = NSCache<NSString, Box>()

    var body: some View {
        if let image = Self.decode(dataURL) {
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25), lineWidth: 1))
        }
    }

    private static func decode(_ dataURL: String) -> CGImage? {
        let key = dataURL as NSString
        if let box = cache.object(forKey: key) { return box.image }
        let clean = Gifts.cleanImage(dataURL)
        guard let comma = clean.firstIndex(of: ","), let data = Data(base64Encoded: String(clean[clean.index(after: comma)...])),
              let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        cache.setObject(Box(image), forKey: key)
        return image
    }
}

private struct OccasionSheet: View {
    @Environment(\.dismiss) private var dismiss
    let form: OccasionForm
    let occasions: [String]
    var onSave: (String?, String) -> Void
    @State private var from: String
    @State private var name: String

    init(form: OccasionForm, occasions: [String], onSave: @escaping (String?, String) -> Void) {
        self.form = form
        self.occasions = occasions
        self.onSave = onSave
        _from = State(initialValue: form.copyFrom ?? "")
        _name = State(initialValue: form.name)
    }

    var body: some View {
        NavigationStack {
            Form {
                if form.copyFrom != nil {
                    Picker("Copy from", selection: $from) {
                        ForEach(occasions, id: \.self) { name in Text(verbatim: name).tag(name) }
                    }
                    Text("Recipients and budgets are copied. Gifts stay with the occasion they belong to.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                EntryField(label: "Occasion", prompt: "Holiday 2026", text: $name)
            }
            .formStyle(.grouped)
            .navigationTitle(form.copyFrom == nil ? "New occasion" : "Copy last year's recipients and budgets")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(form.copyFrom == nil ? "Add" : "Copy") {
                        onSave(form.copyFrom == nil ? nil : from, name)
                        dismiss()
                    }
                    .disabled(Gifts.cleanName(name).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(width: 440, height: 280)
        #endif
    }
}

private struct RecipientSheet: View {
    @Environment(\.dismiss) private var dismiss
    let form: RecipientForm
    var onSave: (String, String) -> Void
    @State private var name: String
    @State private var budget: String

    init(form: RecipientForm, onSave: @escaping (String, String) -> Void) {
        self.form = form
        self.onSave = onSave
        _name = State(initialValue: form.name)
        _budget = State(initialValue: form.budget)
    }

    var body: some View {
        NavigationStack {
            Form {
                EntryField(label: "Name", prompt: "Mom", text: $name)
                EntryField(label: "Budget", prompt: "150.00", text: $budget)
                if !budget.isEmpty, Gifts.cleanMoney(budget).isEmpty {
                    Text("Enter the budget as a number, like 150.").font(.footnote).foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(form.original == nil ? "Add recipient" : "Edit recipient")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { onSave(name, budget); dismiss() }.disabled(Gifts.cleanName(name).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(width: 400, height: 260)
        #endif
    }
}

private struct GiftSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    var onSave: (String, String) -> Void
    @State private var currency: String
    @State private var tax: String

    init(currency: String, tax: String, onSave: @escaping (String, String) -> Void) {
        self.onSave = onSave
        _currency = State(initialValue: currency)
        _tax = State(initialValue: tax)
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Currency", selection: $currency) {
                    ForEach(Gifts.currencies, id: \.self) { code in Text(code).tag(code) }
                }
                EntryField(label: "Sales tax %", prompt: "Optional, like 7.25", text: $tax)
                if !tax.isEmpty, Gifts.cleanTax(tax).isEmpty {
                    Text("Enter a rate below 100, like 7.25.").font(.footnote).foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Tax and currency")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { onSave(currency, tax); dismiss() } }
            }
        }
        #if os(macOS)
        .frame(width: 400, height: 240)
        #endif
    }
}

private struct GiftsCSVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    var text: String

    init(text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        if let data = configuration.file.regularFileContents, let str = String(data: data, encoding: .utf8) {
            text = str
        } else {
            text = ""
        }
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

private struct GiftExportSheet: View {
    @Environment(\.dismiss) private var dismiss
    let gifts: [Gifts.Fields]
    let currentOccasion: String
    @State private var scopeAll: Bool
    @State private var exporterOpen = false
    @State private var document = GiftsCSVDocument(text: "")
    @State private var filename = "gifts.csv"
    @State private var error = ""

    init(gifts: [Gifts.Fields], currentOccasion: String) {
        self.gifts = gifts
        self.currentOccasion = currentOccasion
        _scopeAll = State(initialValue: currentOccasion.isEmpty)
    }

    private var occasionCount: Int {
        gifts.filter { $0.occasion.lowercased() == currentOccasion.lowercased() }.count
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Export scope", selection: $scopeAll) {
                    if !currentOccasion.isEmpty {
                        Text(verbatim: "\(currentOccasion) (\(occasionCount))").tag(false)
                    }
                    Text(verbatim: "All gifts (\(gifts.count))").tag(true)
                }
                if !error.isEmpty {
                    Text(verbatim: error).font(.footnote).foregroundStyle(.red)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Export CSV")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Export") {
                        let occasionFilter = scopeAll ? nil : currentOccasion
                        document = GiftsCSVDocument(text: GiftsCSV.export(gifts, occasion: occasionFilter))
                        let slug = (occasionFilter ?? "all")
                            .lowercased()
                            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
                            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
                        filename = "gifts-\(slug.isEmpty ? "all" : slug).csv"
                        exporterOpen = true
                    }
                }
            }
            .fileExporter(isPresented: $exporterOpen, document: document, contentType: .commaSeparatedText, defaultFilename: filename) { result in
                switch result {
                case .success: dismiss()
                case .failure(let err): error = err.localizedDescription
                }
            }
        }
        #if os(macOS)
        .frame(width: 400, height: 220)
        #endif
    }
}

private struct GiftImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    let occasions: [String]
    let currency: String
    var onImport: ([Gifts.Fields]) -> Void

    @State private var targetOccasion: String
    @State private var pickerOpen = false
    @State private var fileName = ""
    @State private var parsed: GiftsCSV.Parsed?
    @State private var mapping: [GiftsCSV.Column: Int] = [:]
    @State private var readError = ""

    init(occasions: [String], initialOccasion: String, currency: String, onImport: @escaping ([Gifts.Fields]) -> Void) {
        self.occasions = occasions
        self.currency = currency
        self.onImport = onImport
        _targetOccasion = State(initialValue: initialOccasion.isEmpty ? (occasions.first ?? "") : initialOccasion)
    }

    private var plan: GiftsCSV.ImportPlan? {
        guard let parsed else { return nil }
        return GiftsCSV.planImport(parsed: parsed, mapping: mapping, targetOccasion: targetOccasion, defaultCurrency: currency)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Import into occasion", selection: $targetOccasion) {
                        ForEach(occasions, id: \.self) { name in Text(verbatim: name).tag(name) }
                    }
                    HStack {
                        Button(fileName.isEmpty ? "Choose CSV file…" : "Choose another file…") { pickerOpen = true }
                        if !fileName.isEmpty {
                            Spacer()
                            Text(verbatim: fileName).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                }

                if !readError.isEmpty {
                    Section { Text(verbatim: readError).font(.footnote).foregroundStyle(.red) }
                }

                if let fileError = plan?.fileError {
                    Section { Text(verbatim: fileError).font(.footnote).foregroundStyle(.red) }
                }

                if let parsed, parsed.fileError == nil {
                    Section("Column mapping") {
                        ForEach(GiftsCSV.Column.allCases) { column in
                            Picker(column.label, selection: Binding(
                                get: { mapping[column] ?? -1 },
                                set: { value in
                                    if value < 0 { mapping.removeValue(forKey: column) } else { mapping[column] = value }
                                }
                            )) {
                                Text("(Skip)").tag(-1)
                                ForEach(Array(parsed.headers.enumerated()), id: \.offset) { idx, header in
                                    Text(verbatim: header.isEmpty ? "Column \(idx + 1)" : header).tag(idx)
                                }
                            }
                        }
                    }

                    if !parsed.rows.isEmpty {
                        Section("Preview (first \(min(3, parsed.rows.count)) rows)") {
                            ForEach(Array(parsed.rows.prefix(3)), id: \.line) { row in
                                Text(verbatim: row.cells.joined(separator: " · "))
                                    .font(.caption)
                                    .lineLimit(2)
                            }
                        }
                    }

                    if let plan {
                        Section("Summary") {
                            Text(verbatim: "\(plan.ready.count) \(plan.ready.count == 1 ? "gift" : "gifts") ready to import")
                                .font(.callout.weight(.semibold))
                            if !plan.skipped.isEmpty {
                                ForEach(Array(plan.skipped.prefix(10))) { item in
                                    Text(verbatim: "Row \(item.line): \(item.reason)")
                                        .font(.caption)
                                        .foregroundStyle(.red)
                                }
                                if plan.skipped.count > 10 {
                                    Text(verbatim: "…and \(plan.skipped.count - 10) more skipped")
                                        .font(.caption)
                                        .foregroundStyle(.red)
                                }
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Import CSV")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Import \(plan?.ready.count ?? 0)") {
                        guard let plan, !plan.ready.isEmpty else { return }
                        onImport(plan.ready)
                        dismiss()
                    }
                    .disabled((plan?.ready.isEmpty ?? true))
                }
            }
            .fileImporter(isPresented: $pickerOpen, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
                switch result {
                case .success(let url):
                    let accessed = url.startAccessingSecurityScopedResource()
                    defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                    do {
                        let text = try String(contentsOf: url, encoding: .utf8)
                        fileName = url.lastPathComponent
                        readError = ""
                        let p = GiftsCSV.parse(text)
                        parsed = p
                        mapping = p.headers.isEmpty ? [:] : GiftsCSV.suggestMapping(headers: p.headers)
                    } catch {
                        readError = "Could not read that file."
                        parsed = nil
                        mapping = [:]
                    }
                case .failure(let err):
                    readError = err.localizedDescription
                }
            }
        }
        #if os(macOS)
        .frame(width: 520, height: 560)
        #endif
    }
}
