import ImageIO
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// The Wish List board: things you want first, then gifts you plan to give. Each list holds items as product cards with a status of Wanted,
/// Purchased, or Received / Given. Paste a product link on the board to add it, filled in from the store, and add a photo
/// to any item by pasting, dropping, or choosing one.
/// Every item is a note in the Gifts folder and `_gifts.md` holds the lists. Matches `GiftsView` on the web.
/// Text from an item is shown with `Text(verbatim:)`, so nothing in it is read as markdown or a link.
struct GiftsBoard: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.openURL) private var openURL
    let folder: String

    @State private var picked = ""
    @State private var filter: Gifts.State?
    @State private var showPurchased = true
    @State private var sort = Gifts.Sort.added
    @State private var person: String?
    @State private var editing: GiftEdit?
    @State private var listForm: GiftListForm?
    @State private var removing: String?
    @State private var settingsOpen = false
    @State private var amazonFor: String?
    @State private var amazonImportOpen = false
    @State private var exportOpen = false
    @State private var importOpen = false
    @State private var pending: [GiftPending] = []
    @State private var notice = ""
    @State private var photoFor: Item?
    @State private var photoBusy: Set<UUID> = []
    @State private var dropOn: UUID?
    @State private var memo = NoteMemo<Reading>()

    struct Item {
        let note: Note
        let fields: Gifts.Fields
        let since: Int
    }

    /// What one note in the folder is: an item, or the `_gifts.md` that holds the lists.
    private struct Reading {
        let item: Item
        let isConfig: Bool
    }

    /// Everything one draw shows, worked out once and passed to each part. When every part worked it out for itself, a list
    /// of twenty items read its notes thousands of times per draw.
    private struct Board {
        let configNote: Note?
        let items: [Item]
        let fields: [Gifts.Fields]
        let config: Gifts.Config
        let lists: [String]
        let current: String
        let list: Gifts.GiftList?
        let onList: [Item]
        let people: [Gifts.Recipient]
        let shown: [Item]
    }

    private var compact: Bool { sizeClass == .compact }
    private var root: String { folder.split(separator: "/").first.map(String.init) ?? folder }

    /// The board as the notes are now. Actions call this again, so they never save over a change made since the last draw.
    private func readBoard() -> Board {
        let top = root
        var items: [Item] = []
        var configs: [Note] = []
        for note in store.ordered where !note.isTrashed && (note.folder == top || note.folder.hasPrefix(top + "/")) {
            let reading = memo.value(for: note, body: note.body) {
                let fields = Gifts.read(note.body)
                let since = Gifts.addedTime(fields, fallback: Int(note.modified.timeIntervalSince1970))
                return Reading(item: Item(note: note, fields: fields, since: since), isConfig: Gifts.isConfig(path: note.path, body: note.body))
            }
            if reading.isConfig { configs.append(note) } else { items.append(reading.item) }
        }
        let id = Gifts.configID(folder: top)
        let configNote = configs.first { $0.id == id } ?? configs.min { $0.id.uuidString < $1.id.uuidString }
        let fields = items.map(\.fields)
        let config = Gifts.migrateConfig(configNote.map { Gifts.readConfig($0.body) } ?? Gifts.freshConfig(), gifts: fields)
        let lists = Gifts.listNames(config, gifts: fields)
        let current = lists.first { Gifts.same($0, picked) } ?? lists.first ?? Gifts.defaultListName
        let onList = items.filter { Gifts.same($0.fields.occasion, current) }
        let kept = onList.filter { Gifts.matches($0.fields, state: filter, showPurchased: showPurchased, person: person) }
        return Board(configNote: configNote, items: items, fields: fields, config: config, lists: lists, current: current,
                     list: config.lists.first { Gifts.same($0.name, current) }, onList: onList,
                     people: Gifts.recipients(config, list: current, gifts: fields),
                     shown: Gifts.sorted(kept, by: sort, fields: \.fields, since: \.since))
    }

    var body: some View {
        let board = readBoard()
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 14) {
                header(board)
                if !board.onList.isEmpty { toolbar(board) }
                if !notice.isEmpty {
                    Text(verbatim: notice).font(.system(size: 12)).foregroundStyle(theme.secondaryColor)
                        .accessibilityAddTraits(.updatesFrequently)
                }
                if board.onList.isEmpty && pending.isEmpty { emptyState(board) } else { content(board) }
            }
            .padding(compact ? 12 : 18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .foregroundStyle(theme.textColor)
        #if os(macOS)
        .onPasteCommand(of: [.url, .plainText]) { _ in pasteFromPasteboard() }
        .background(GiftsPasteCatcher(onPaste: pasteFromPasteboard))
        #endif
        .sheet(item: $editing) { edit in
            GiftSheet(edit: edit, people: board.people.map(\.name), lists: board.lists, currency: board.config.currency, folder: root)
        }
        .sheet(item: $listForm) { form in
            GiftListSheet(form: form, taken: board.lists) { saveList(form, $0) }
        }
        .sheet(isPresented: $settingsOpen) {
            GiftSettingsSheet(currency: board.config.currency) { currency in
                var next = readBoard().config
                next.currency = currency
                saveConfig(next)
            }
        }
        .sheet(isPresented: Binding(get: { amazonFor != nil }, set: { if !$0 { amazonFor = nil } })) {
            let name = amazonFor ?? board.current
            GiftAmazonSheet(url: board.config.lists.first { Gifts.same($0.name, name) }?.amazon ?? "") { url in
                saveConfig(Gifts.withAmazonList(readBoard().config, list: name, url: url))
            }
        }
        .fileImporter(isPresented: Binding(get: { photoFor != nil }, set: { if !$0 { photoFor = nil } }), allowedContentTypes: [.image]) { result in
            guard let item = photoFor else { return }
            photoFor = nil
            if case .success(let url) = result { addPhoto(item, data: GiftPhotos.file(url)) }
        }
        .sheet(isPresented: $exportOpen) {
            GiftExportSheet(gifts: board.fields, currentList: board.current)
        }
        .sheet(isPresented: $importOpen) {
            GiftImportSheet(lists: board.lists, initialList: board.current, currency: board.config.currency) { imported in
                let now = ProductUnfurl.checkedStamp(Date())
                for var item in imported {
                    if item.added.isEmpty { item.added = now }
                    store.createNamed(in: root, body: Gifts.body(item), name: item.title)
                }
            }
        }
        .sheet(isPresented: $amazonImportOpen) {
            AmazonWishListSheet(initialURL: board.list?.amazon ?? "", list: board.current, currency: board.config.currency) { imported in
                let now = ProductUnfurl.checkedStamp(Date())
                for var item in imported {
                    if item.added.isEmpty { item.added = now }
                    store.createNamed(in: root, body: Gifts.body(item), name: item.title)
                }
            } onAddManual: {
                editing = GiftEdit(note: nil, fields: Gifts.empty(list: board.current, recipient: person ?? ""))
            }
        }
        .confirmationDialog(removing.map { "Delete \($0)?" } ?? "", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible) {
            Button("Delete list", role: .destructive) { removeList() }
            Button("Cancel", role: .cancel) { removing = nil }
        } message: {
            let count = removing.map { name in board.items.filter { Gifts.same($0.fields.occasion, name) }.count } ?? 0
            Text(verbatim: count == 0 ? "It has no items." : "Its \(count) \(count == 1 ? "item moves" : "items move") to the Trash.")
        }
    }

    // MARK: Header

    private func header(_ board: Board) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 12) {
                title(board)
                Spacer(minLength: 8)
                actions(board)
            }
            VStack(alignment: .leading, spacing: 10) {
                title(board)
                actions(board)
            }
        }
    }

    private func title(_ board: Board) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Menu {
                Picker("List", selection: Binding(get: { board.current }, set: pickList)) {
                    ForEach(board.lists, id: \.self) { name in Text(verbatim: name).tag(name) }
                }
                .pickerStyle(.inline)
            } label: {
                HStack(spacing: 6) {
                    Text(verbatim: board.current)
                        .font(.system(size: compact ? 22 : 26, weight: .heavy))
                        .lineLimit(1)
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(theme.textColor)
            }
            .giftMenu()
            .accessibilityLabel("List")
            .accessibilityValue(Text(verbatim: board.current))
            .help("Switch lists")
            HStack(spacing: 10) {
                Text(verbatim: "\(board.onList.count) \(board.onList.count == 1 ? "item" : "items")")
                if let date = Self.dateLabel(board.list?.date ?? "") { Text(verbatim: date) }
            }
            .font(.system(size: 12))
            .foregroundStyle(theme.secondaryColor)
        }
    }

    private func actions(_ board: Board) -> some View {
        HStack(spacing: 8) {
            Button { listForm = GiftListForm(mode: .new) } label: { Label("New list", systemImage: "plus") }
                .designSecondaryButton()
                .help("Start another list, like Mom or Wedding registry")
            if let amazon = board.list?.amazon, !amazon.isEmpty, let url = URL(string: amazon) {
                Button { openURL(url) } label: { Label("Open on Amazon", systemImage: "arrow.up.right.square") }
                    .designSecondaryButton()
                    .help("Open the linked Amazon list")
                    .accessibilityLabel(Text(verbatim: "Open \(board.current) on Amazon"))
            }
            Menu {
                Button { editList() } label: { Label("Edit list…", systemImage: "pencil") }
                Button {
                    listForm = GiftListForm(mode: .duplicate, original: board.current, name: Gifts.nextListName(board.current))
                } label: { Label("Duplicate list…", systemImage: "plus.square.on.square") }
                Button { amazonFor = board.current } label: {
                    Label((board.list?.amazon ?? "").isEmpty ? "Link an Amazon list…" : "Edit Amazon list link…", systemImage: "link")
                }
                Button { settingsOpen = true } label: { Label("Currency…", systemImage: "dollarsign.circle") }
                Divider()
                if AmazonWishListImport.isEnabled {
                    Button { amazonImportOpen = true } label: { Label("Import from Amazon…", systemImage: "square.and.arrow.down") }
                }
                Button { importOpen = true } label: { Label("Import CSV…", systemImage: "square.and.arrow.down") }
                Button { exportOpen = true } label: { Label("Export CSV…", systemImage: "square.and.arrow.up") }
                    .disabled(board.items.isEmpty)
                Divider()
                Button(role: .destructive) { removing = board.current } label: { Label("Delete list…", systemImage: "trash") }
            } label: {
                Label("List options", systemImage: "ellipsis")
                    .labelStyle(.iconOnly)
            }
            .giftMenu()
            .accessibilityLabel("List options")
            .help("List options")
            Button(action: openNew) { Label("Add item", systemImage: "plus") }
                .designPrimaryButton()
                .tint(theme.accentColor)
                .help("Add an item to \(board.current)")
        }
        .controlSize(compact ? .regular : .large)
    }

    // MARK: Filters

    private func toolbar(_ board: Board) -> some View {
        let counts = Gifts.counts(board.onList.map(\.fields))
        let total = board.onList.count
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                segments(counts, total: total)
                Spacer(minLength: 8)
                controls(board.people)
            }
            VStack(alignment: .leading, spacing: 10) {
                ScrollView(.horizontal, showsIndicators: false) { segments(counts, total: total) }
                controls(board.people)
            }
        }
    }

    private func segments(_ counts: [Gifts.State: Int], total: Int) -> some View {
        HStack(spacing: 2) {
            segment(label: "All", count: total, selected: filter == nil) { filter = nil }
            ForEach(Gifts.State.allCases) { state in
                segment(label: state.label, count: counts[state] ?? 0, selected: filter == state) { filter = state }
            }
        }
        .padding(3)
        .background(Capsule().fill(theme.textColor.opacity(0.05)))
        .overlay(Capsule().strokeBorder(theme.textColor.opacity(0.1), lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Show items")
    }

    private func segment(label: String, count: Int, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(label).font(.system(size: 12.5, weight: .semibold))
                Text(verbatim: "\(count)")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(theme.textColor.opacity(0.08)))
            }
            .foregroundStyle(selected ? theme.textColor : theme.secondaryColor)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Capsule().fill(selected ? theme.backgroundColor : Color.clear).shadow(color: .black.opacity(selected ? 0.12 : 0), radius: 2, y: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: "\(label), \(count)"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func controls(_ people: [Gifts.Recipient]) -> some View {
        HStack(spacing: 12) {
            if !people.isEmpty {
                Picker("For", selection: Binding(get: { person ?? "" }, set: { person = $0.isEmpty ? nil : $0 })) {
                    Text("Everyone").tag("")
                    ForEach(people, id: \.name) { row in Text(verbatim: row.name).tag(row.name) }
                }
                .fixedSize()
            }
            Picker("Sort", selection: $sort) {
                ForEach(Gifts.Sort.allCases) { option in Text(option.label).tag(option) }
            }
            .fixedSize()
            if filter == nil {
                Toggle("Show purchased", isOn: $showPurchased)
                    #if os(macOS)
                    .toggleStyle(.checkbox)
                    #endif
                    .fixedSize()
            }
        }
        .font(.system(size: 12.5))
    }

    // MARK: Content

    private func emptyState(_ board: Board) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "gift")
                .font(.system(size: 26, weight: .regular))
                .foregroundStyle(theme.accentInk)
                .frame(width: 60, height: 60)
                .background(Circle().fill(theme.accentColor.opacity(0.13)))
                .accessibilityHidden(true)
            Text(verbatim: "Nothing on \(board.current) yet")
                .font(.system(size: 20, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            Text("Keep everything you want from any store in one place, with its picture, price, and whether it's in stock.")
                .font(.system(size: 14))
                .foregroundStyle(theme.secondaryColor)
                .multilineTextAlignment(.center)
            HStack(spacing: 10) {
                Image(systemName: "link").foregroundStyle(theme.accentInk).accessibilityHidden(true)
                Text(Self.pasteHint).font(.system(size: 13))
                Spacer(minLength: 0)
            }
            .padding(14)
            .frame(maxWidth: .infinity)
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.textColor.opacity(0.25), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
            pasteButton
        }
        .frame(maxWidth: 460)
        .padding(.vertical, 36)
        .frame(maxWidth: .infinity)
    }

    private var pasteButton: some View {
        PasteButton(payloadType: String.self) { strings in
            let text = strings.joined(separator: " ")
            Task { @MainActor in pasteText(text) }
        }
        .buttonBorderShape(.capsule)
        .tint(theme.accentColor)
        .accessibilityLabel("Paste link")
        .help("Add the product link on the clipboard")
    }

    private static var pasteHint: String {
        #if os(macOS)
        "Copy a product link, then press ⌘V anywhere here to add it, filled in."
        #else
        "Copy a product link, then tap Paste to add it, filled in."
        #endif
    }

    @ViewBuilder
    private func content(_ board: Board) -> some View {
        HStack(spacing: 10) {
            Text(compact ? "Paste a product link to add it." : "Paste a product link anywhere on this list to add it.")
                .font(.system(size: 12))
                .foregroundStyle(theme.secondaryColor)
            #if os(iOS)
            Spacer(minLength: 0)
            pasteButton.labelStyle(.titleAndIcon).controlSize(.small)
            #endif
        }
        if board.shown.isEmpty && pending.isEmpty {
            VStack(spacing: 10) {
                Text("No items match these filters.").foregroundStyle(theme.secondaryColor)
                Button("Show every item") { filter = nil; showPurchased = true; person = nil }
                    .designSecondaryButton()
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
        } else if compact {
            LazyVStack(spacing: 10) { cards(board) }
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 210, maximum: 320), spacing: 16)], alignment: .leading, spacing: 16) { cards(board) }
        }
    }

    @ViewBuilder
    private func cards(_ board: Board) -> some View {
        ForEach(pending) { row in
            GiftPendingCard(store: row.store, compact: compact)
        }
        ForEach(board.shown, id: \.note.id) { item in
            GiftCard(
                fields: item.fields, currency: board.config.currency, compact: compact,
                photoBusy: photoBusy.contains(item.note.id), dropping: dropOn == item.note.id,
                onOpen: { editing = GiftEdit(note: item.note, fields: item.fields) },
                onState: { setState(item.note, $0) },
                onChoosePhoto: { photoFor = item },
                onPastePhoto: { addPhoto(item, data: GiftPhotos.pasteboard()) },
                onGetPhoto: { getPhoto(item) }
            )
            .onDrop(of: GiftPhotos.dropTypes, isTargeted: Binding(get: { dropOn == item.note.id }, set: { dropOn = $0 ? item.note.id : (dropOn == item.note.id ? nil : dropOn) })) { providers in
                Task { @MainActor in addPhoto(item, data: await GiftPhotos.load(providers)) }
                return true
            }
        }
    }

    // MARK: Changes

    private func pickList(_ name: String) {
        picked = name
        person = nil
        filter = nil
    }

    private func openNew() {
        let board = readBoard()
        editing = GiftEdit(note: nil, fields: Gifts.Fields(recipient: person ?? "", occasion: board.current, currency: board.config.currency))
    }

    private func editList() {
        let board = readBoard()
        listForm = GiftListForm(mode: .edit, original: board.current, name: board.current, date: board.list?.date ?? "", people: board.list?.recipients ?? [])
    }

    #if os(macOS)
    private func pasteFromPasteboard() {
        guard editing == nil, listForm == nil, !settingsOpen, !exportOpen, !importOpen else { return }
        let board = NSPasteboard.general
        let text = board.string(forType: .string) ?? board.string(forType: .URL) ?? ""
        if Gifts.linkFromPaste(text).isEmpty, GiftPhotos.pasteboard() != nil {
            notice = "To add this photo, drop it on an item, or choose Paste Photo from the item's photo menu."
            return
        }
        pasteText(text)
    }
    #endif

    private func pasteText(_ text: String) {
        let url = Gifts.linkFromPaste(text)
        guard !url.isEmpty else {
            notice = "There is no link on the clipboard. Copy a product link, then paste it here."
            return
        }
        addFromLink(url)
    }

    /// Adds the item right away from the product page. A store that doesn't share details still adds it, named from the link.
    private func addFromLink(_ url: String) {
        let row = GiftPending(store: ProductUnfurl.store(for: url))
        let board = readBoard()
        let target = board.current
        let currency = board.config.currency
        pending.append(row)
        notice = "Adding an item from \(row.store)…"
        if filter != nil && filter != .wanted { filter = nil }
        Task { @MainActor in
            let result = await ProductUnfurl.lookup(url, refresh: false)
            let item = Gifts.pastedItem(url: url, list: target, currency: currency, result: result, now: Date())
            store.createNamed(in: root, body: Gifts.body(item), name: item.title)
            pending.removeAll { $0.id == row.id }
            switch result {
            case .ready: notice = "Added \(item.title) to \(target)."
            case .manual: notice = "Added \(item.title) to \(target). \(item.store.isEmpty ? "This store" : item.store) doesn't share details, so open the item to add its price."
            }
        }
    }

    /// Saves only the photo, onto the item's text as it is now. `onlyIfEmpty` keeps a photo added meanwhile.
    private func savePhoto(_ id: UUID, _ image: String, onlyIfEmpty: Bool = false) {
        let body = store.currentBody(id)
        var next = Gifts.read(body)
        guard !onlyIfEmpty || next.image.isEmpty else { return }
        next.image = image
        let text = Gifts.body(next)
        if text != body { store.replaceBody(id, with: text) }
    }

    /// A pasted, dropped, or chosen photo, scaled into the same thumbnail a product page gives.
    private func addPhoto(_ item: Item, data: Data?) {
        guard let data else {
            notice = "There is no image to add. Copy or drop a photo, or choose one."
            return
        }
        let id = item.note.id
        let title = item.fields.title
        photoBusy.insert(id)
        Task { @MainActor in
            let image = await Task.detached(priority: .userInitiated) { ProductUnfurl.userPhoto(data) }.value
            photoBusy.remove(id)
            guard !image.isEmpty else {
                notice = GiftPhotos.unusable
                return
            }
            savePhoto(id, image)
            notice = "Added a photo to \(title)."
        }
    }

    /// Reads the product page again for its photo. A person starts it, so Amazon is read like a paste.
    private func getPhoto(_ item: Item) {
        let id = item.note.id
        let fields = item.fields
        photoBusy.insert(id)
        Task { @MainActor in
            let image = await ProductUnfurl.photo(for: fields.url)
            photoBusy.remove(id)
            guard !image.isEmpty else {
                notice = "\(GiftPhotos.storeName(fields)) didn't share a photo. Use Add photo to paste, drop, or choose one."
                return
            }
            savePhoto(id, image, onlyIfEmpty: true)
            notice = "Added a photo to \(fields.title)."
        }
    }

    /// Rewrites the item from its text as it is now, so a status change never undoes an edit made on another device.
    private func setState(_ note: Note, _ state: Gifts.State) {
        var next = Gifts.read(store.currentBody(note.id))
        next.status = Gifts.status(for: state, current: next.status)
        let text = Gifts.body(next)
        if text != note.body { store.replaceBody(note.id, with: text) }
    }

    private func saveList(_ form: GiftListForm, _ result: GiftListForm) {
        let name = Gifts.cleanName(result.name)
        guard !name.isEmpty else { return }
        let board = readBoard()
        let config = board.config
        switch form.mode {
        case .new:
            saveConfig(Gifts.withListDetails(Gifts.withList(config, name), original: name, name: name, date: result.date))
        case .duplicate:
            saveConfig(Gifts.duplicateList(config, from: form.original, to: name))
        case .edit:
            var next = Gifts.withListDetails(config, original: form.original, name: name, date: result.date)
            var unique: [Gifts.Recipient] = []
            for row in result.people {
                let person = Gifts.cleanName(row.name)
                guard !person.isEmpty, !unique.contains(where: { Gifts.same($0.name, person) }) else { continue }
                unique.append(Gifts.Recipient(name: person))
            }
            for index in next.lists.indices where Gifts.same(next.lists[index].name, name) { next.lists[index].recipients = unique }
            saveConfig(next)
            if name != form.original {
                for item in board.items where Gifts.same(item.fields.occasion, form.original) {
                    var moved = Gifts.read(store.currentBody(item.note.id))
                    moved.occasion = name
                    store.replaceBody(item.note.id, with: Gifts.body(moved))
                }
            }
        }
        pickList(name)
    }

    private func removeList() {
        guard let name = removing else { return }
        let doomed = readBoard().items.filter { Gifts.same($0.fields.occasion, name) }
        for item in doomed { store.trash(item.note.id) }
        saveConfig(Gifts.withoutList(readBoard().config, name))
        notice = doomed.isEmpty ? "Deleted \(name)." : "Deleted \(name) and moved \(doomed.count) \(doomed.count == 1 ? "item" : "items") to the Trash."
        removing = nil
        pickList("")
    }

    private func saveConfig(_ next: Gifts.Config) {
        let text = Gifts.configBody(next)
        if let note = readBoard().configNote {
            if text != note.body { store.replaceBody(note.id, with: text) }
        } else {
            store.createNamed(in: root, body: text, name: Gifts.configFileBase, id: Gifts.configID(folder: root))
        }
    }

    static func dateLabel(_ date: String) -> String? {
        guard !Gifts.cleanDate(date).isEmpty, let day = GiftListSheet.dayFormatter.date(from: date) else { return nil }
        return day.formatted(.dateTime.month(.wide).day().year())
    }
}

private extension View {
    @ViewBuilder
    func giftMenu() -> some View {
        #if os(macOS)
        menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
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

struct GiftPending: Identifiable {
    let id = UUID()
    var store: String
}

struct GiftListForm: Identifiable {
    enum Mode { case new, edit, duplicate }
    let id = UUID()
    var mode: Mode
    var original = ""
    var name = ""
    var date = ""
    var people: [Gifts.Recipient] = []
}

/// Where a photo a person adds comes from: the clipboard, a drop, or a file.
enum GiftPhotos {
    static let unusable = "That image couldn't be used. Try a JPEG or PNG."
    static let dropTypes: [UTType] = [.image, .fileURL]

    static func storeName(_ fields: Gifts.Fields) -> String {
        if !fields.store.isEmpty { return fields.store }
        let host = ProductUnfurl.store(for: fields.url)
        return host.isEmpty ? "This store" : host
    }

    /// Get photo is offered for an item with a link and no photo.
    static func canGet(_ fields: Gifts.Fields) -> Bool {
        fields.image.isEmpty && !Gifts.cleanURL(fields.url).isEmpty
    }

    /// An image file's bytes, or nil when it is not an image or too large to read.
    static func file(_ url: URL) -> Data? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) == true,
              let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0, size <= ProductUnfurl.photoBytes else { return nil }
        return try? Data(contentsOf: url)
    }

    static func pasteboard() -> Data? {
        #if os(macOS)
        let board = NSPasteboard.general
        if let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], let first = files.first {
            return file(first)
        }
        let types: [NSPasteboard.PasteboardType] = [.png, NSPasteboard.PasteboardType(UTType.jpeg.identifier), NSPasteboard.PasteboardType(UTType.heic.identifier),
                                                    NSPasteboard.PasteboardType(UTType.webP.identifier), .tiff]
        for type in types {
            if let data = board.data(forType: type), data.count > 8 { return data }
        }
        return nil
        #else
        let board = UIPasteboard.general
        guard board.hasImages else { return nil }
        for type in [UTType.png, .jpeg, .heic, .webP, .gif] {
            if let data = board.data(forPasteboardType: type.identifier), data.count > 8 { return data }
        }
        return board.image?.jpegData(compressionQuality: 0.9)
        #endif
    }

    static func load(_ providers: [NSItemProvider]) async -> Data? {
        for provider in providers {
            if let type = provider.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .image) == true }) {
                let data: Data? = await withCheckedContinuation { done in
                    _ = provider.loadDataRepresentation(forTypeIdentifier: type) { data, _ in done.resume(returning: data) }
                }
                if let data, data.count > 8 { return data }
            }
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                let url: URL? = await withCheckedContinuation { done in
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in done.resume(returning: url) }
                }
                if let url, let data = file(url) { return data }
            }
        }
        return nil
    }
}

/// The next step a card offers, worded for a wish list (Received) or a gift for someone (Given).
private func nextStep(_ fields: Gifts.Fields) -> (state: Gifts.State, label: String) {
    switch fields.status.state {
    case .wanted: return (state: Gifts.State.purchased, label: "Mark purchased")
    case .purchased: return (state: Gifts.State.received, label: fields.recipient.isEmpty ? "Mark received" : "Mark given")
    case .received: return (state: Gifts.State.wanted, label: "Move back to Wanted")
    }
}

private struct GiftCard: View {
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    @Environment(\.openURL) private var openURL
    let fields: Gifts.Fields
    let currency: String
    let compact: Bool
    let photoBusy: Bool
    let dropping: Bool
    var onOpen: () -> Void
    var onState: (Gifts.State) -> Void
    var onChoosePhoto: () -> Void
    var onPastePhoto: () -> Void
    var onGetPhoto: () -> Void

    private var state: Gifts.State { fields.status.state }

    var body: some View {
        let step = nextStep(fields)
        let shape = RoundedRectangle(cornerRadius: chrome.flat ? chrome.geometry.tile : 14, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            Button(action: onOpen) {
                if compact {
                    HStack(alignment: .top, spacing: 12) {
                        media.frame(width: 84, height: 84).clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        details
                    }
                    .padding(10)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        media.aspectRatio(4 / 3, contentMode: .fit)
                        details.padding(.horizontal, 12).padding(.top, 10).padding(.bottom, 8)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: summary))
            .accessibilityHint("Opens the item")
            HStack(spacing: 6) {
                Text(state.label)
                    .font(.system(size: 11, weight: .bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(stateFill))
                    .accessibilityHidden(true)
                Spacer(minLength: 4)
                if fields.image.isEmpty && !photoBusy { photoMenu }
                Button(step.label) { onState(step.state) }
                    .designSecondaryButton()
                    .controlSize(.small)
                    .help(step.label)
                    .accessibilityLabel(Text(verbatim: "\(step.label): \(fields.title)"))
                if let url = URL(string: fields.url), !fields.url.isEmpty {
                    Button { openURL(url) } label: { Label("View", systemImage: "arrow.up.right.square") }
                        .buttonStyle(.borderless)
                        .controlSize(.small)
                        .help("Open \(fields.store.isEmpty ? "the store" : fields.store)")
                        .accessibilityLabel(Text(verbatim: "View \(fields.title) at \(fields.store.isEmpty ? "the store" : fields.store)"))
                }
            }
            .padding(.horizontal, compact ? 10 : 12)
            .padding(.bottom, 10)
        }
        .background {
            if chrome.flat { Color.clear.designTile() }
            else { shape.fill(theme.backgroundColor) }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(dropping ? theme.accentInk : theme.textColor.opacity(chrome.flat ? 0 : 0.12), lineWidth: dropping ? 2 : 1))
        .contextMenu {
            Button("Open") { onOpen() }
            ForEach(Gifts.State.allCases.filter { $0 != state }) { other in
                Button("Mark \(other.label)") { onState(other) }
            }
            if fields.image.isEmpty && !photoBusy {
                Divider()
                photoActions
            }
        }
    }

    @ViewBuilder
    private var photoActions: some View {
        if GiftPhotos.canGet(fields) {
            Button { onGetPhoto() } label: { Label("Get Photo", systemImage: "arrow.down.circle") }
        }
        Button { onPastePhoto() } label: { Label("Paste Photo", systemImage: "doc.on.clipboard") }
        Button { onChoosePhoto() } label: { Label("Choose Photo…", systemImage: "photo") }
    }

    private var photoMenu: some View {
        Menu { photoActions } label: {
            Label("Add photo", systemImage: "photo.badge.plus").labelStyle(.iconOnly)
        }
        .giftMenu()
        .controlSize(.small)
        .help("Add a photo: get it from the store, paste it, drop it on the card, or choose a file")
        .accessibilityLabel(Text(verbatim: "Add photo for \(fields.title)"))
    }

    private var stateFill: Color {
        switch state {
        case .wanted: theme.textColor.opacity(0.07)
        case .purchased: theme.accentColor.opacity(0.16)
        case .received: Color.green.opacity(0.18)
        }
    }

    private var media: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(theme.textColor.opacity(0.04))
            if photoBusy {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("Adding photo")
            } else if fields.image.isEmpty {
                Image(systemName: "gift")
                    .font(.system(size: compact ? 24 : 32, weight: .light))
                    .foregroundStyle(theme.secondaryColor.opacity(0.7))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GiftThumbnail(dataURL: fields.image, size: nil)
                    .opacity(state == .received ? 0.6 : 1)
            }
            if fields.priority == .must && !compact {
                mustHave.padding(8)
            }
        }
        .clipped()
    }

    private var mustHave: some View {
        HStack(spacing: 5) {
            Circle().fill(theme.accentColor).frame(width: 6, height: 6)
            Text("Must have").font(.system(size: 10.5, weight: .bold))
        }
        .foregroundStyle(theme.textColor)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Capsule().fill(theme.backgroundColor))
        .overlay(Capsule().strokeBorder(theme.accentColor.opacity(0.45), lineWidth: 1))
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 4) {
            if compact && fields.priority == .must { mustHave }
            Text(verbatim: fields.title)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            let line = [fields.store, fields.recipient.isEmpty ? "" : "For \(fields.recipient)"].filter { !$0.isEmpty }.joined(separator: " · ")
            if !line.isEmpty {
                Text(verbatim: line).font(.system(size: 12)).foregroundStyle(theme.secondaryColor).lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                if fields.price.isEmpty {
                    Text("No price yet").font(.system(size: 13)).foregroundStyle(theme.secondaryColor)
                } else {
                    Text(verbatim: Gifts.formatMoney(Gifts.cents(fields.price), currency: fields.currency))
                        .font(.system(size: 15, weight: .bold).monospacedDigit())
                        .foregroundStyle(fields.currency == currency ? theme.textColor : theme.secondaryColor)
                }
                if fields.quantity > 1 {
                    Text(verbatim: "Qty \(fields.quantity)").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(theme.secondaryColor)
                }
            }
            if !fields.availability.isEmpty || !fields.checkedAt.isEmpty {
                HStack(spacing: 8) {
                    if !fields.availability.isEmpty {
                        Text(verbatim: Gifts.availabilityLabel(fields.availability))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(stockColor)
                    }
                    if !fields.checkedAt.isEmpty {
                        Text(verbatim: ProductUnfurl.asOf(fields.checkedAt)).font(.system(size: 11.5)).foregroundStyle(theme.secondaryColor)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(theme.textColor)
    }

    private var stockColor: Color {
        switch fields.availability {
        case "in_stock": Color.green
        case "out_of_stock": Color.red
        default: theme.secondaryColor
        }
    }

    private var summary: String {
        var parts = [fields.title]
        if fields.priority == .must { parts.append("Must have") }
        if !fields.store.isEmpty { parts.append(fields.store) }
        if !fields.recipient.isEmpty { parts.append("for \(fields.recipient)") }
        parts.append(fields.price.isEmpty ? "No price yet" : Gifts.formatMoney(Gifts.cents(fields.price), currency: fields.currency))
        if fields.quantity > 1 { parts.append("quantity \(fields.quantity)") }
        if !fields.availability.isEmpty { parts.append(Gifts.availabilityLabel(fields.availability)) }
        parts.append(state.label)
        return parts.joined(separator: ", ")
    }
}

private struct GiftPendingCard: View {
    @Environment(\.dearTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let store: String
    let compact: Bool
    @State private var dim = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(alignment: .leading, spacing: 10) {
            Rectangle().fill(theme.textColor.opacity(0.05))
                .frame(height: compact ? 60 : 140)
                .overlay(ProgressView())
                .opacity(dim ? 0.55 : 1)
            Text(verbatim: "Adding from \(store)…")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(theme.secondaryColor)
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(theme.textColor.opacity(0.12), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) { dim = true }
        }
    }
}

private struct GiftSheet: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let edit: GiftEdit
    let people: [String]
    let lists: [String]
    let currency: String
    let folder: String
    @State private var fields: Gifts.Fields
    @State private var lookup = Lookup.idle
    @State private var photo = PhotoState.idle
    @State private var choosingPhoto = false
    @State private var droppingPhoto = false

    enum Lookup: Equatable {
        case idle, loading
        case ready(String)
        case manual(String)
    }

    enum PhotoState: Equatable {
        case idle, loading
        case failed(String)
    }

    init(edit: GiftEdit, people: [String], lists: [String], currency: String, folder: String) {
        self.edit = edit
        self.people = people
        self.lists = lists
        self.currency = currency
        self.folder = folder
        var start = edit.fields
        if edit.note == nil, start.currency.isEmpty { start.currency = currency }
        _fields = State(initialValue: start)
    }

    private var state: Binding<Gifts.State> {
        Binding(get: { fields.status.state }, set: { fields.status = Gifts.status(for: $0, current: fields.status) })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .bottom) {
                        EntryField(label: "Link", prompt: "Paste a product link to fill in the rest", text: $fields.url)
                        Button("Fill in") { lookUp(refresh: false) }
                            .disabled(Gifts.cleanURL(fields.url).isEmpty || lookup == .loading)
                    }
                    if let message = lookupMessage {
                        HStack(spacing: 6) {
                            if lookup == .loading { ProgressView().controlSize(.small) }
                            Text(verbatim: message).font(.footnote).foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    photoRow
                    EntryField(label: "Item", prompt: "Wool scarf", text: $fields.title)
                    HStack {
                        EntryField(label: "Price", prompt: "24.99", text: $fields.price)
                        Picker("Currency", selection: $fields.currency) {
                            ForEach(Gifts.currencies, id: \.self) { code in Text(code).tag(code) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    EntryField(label: "Store", prompt: "Wool & Co", text: $fields.store)
                    Stepper(value: $fields.quantity, in: 1...Gifts.maxQuantity) {
                        Text(verbatim: "Quantity: \(fields.quantity)")
                    }
                }
                Section {
                    Picker("Priority", selection: $fields.priority) {
                        ForEach(Gifts.Priority.allCases) { option in Text(option.label).tag(option) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Status", selection: state) {
                        ForEach(Gifts.State.allCases) { option in Text(option.label).tag(option) }
                    }
                    .pickerStyle(.segmented)
                    Picker("List", selection: $fields.occasion) {
                        ForEach(lists.contains(where: { Gifts.same($0, fields.occasion) }) ? lists : lists + [fields.occasion], id: \.self) { name in
                            Text(verbatim: name).tag(name)
                        }
                    }
                    HStack(alignment: .bottom) {
                        EntryField(label: "For (optional)", prompt: "Me", text: $fields.recipient)
                        if !people.isEmpty {
                            Menu {
                                ForEach(people, id: \.self) { name in Button { fields.recipient = name } label: { Text(verbatim: name) } }
                            } label: { Image(systemName: "person.crop.circle") }
                                .giftMenu()
                                .accessibilityLabel("Choose who it's for")
                        }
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
                }
                Section("Notes") {
                    TextEditor(text: $fields.notes).frame(minHeight: 70)
                        .accessibilityLabel("Notes")
                }
                Section {
                    DisclosureGroup("Gift details") {
                        Text("For a gift you're giving: whether it's wrapped and where it's hidden.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if fields.status.state == .purchased {
                            Toggle("Wrapped", isOn: Binding(get: { fields.status == .wrapped }, set: { fields.status = Gifts.withWrapped(fields.status, $0) }))
                        }
                        EntryField(label: "Hidden where", prompt: "Hall closet, top shelf", text: $fields.hiddenWhere)
                    }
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
            .fileImporter(isPresented: $choosingPhoto, allowedContentTypes: [.image]) { result in
                if case .success(let url) = result { usePhoto(GiftPhotos.file(url)) }
            }
            .navigationTitle(edit.note == nil ? "Add item" : "Edit item")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save item") { save() }.disabled(Gifts.cleanLine(fields.title, max: Gifts.Limit.title).isEmpty || photo == .loading)
                }
            }
        }
        #if os(macOS)
        .frame(width: 540, height: 780)
        #endif
    }

    private static var photoHint: String {
        #if os(macOS)
        "No photo yet. Paste one with ⌘V, drop it here, or choose a file."
        #else
        "No photo yet. Paste one, drop it here, or choose a file."
        #endif
    }

    private var photoRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                Group {
                    if photo == .loading {
                        ProgressView().frame(width: 120, height: 120).accessibilityLabel("Adding photo")
                    } else if !fields.image.isEmpty {
                        GiftThumbnail(dataURL: fields.image, size: 120)
                    } else {
                        Text(Self.photoHint)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(8)
                            .frame(width: 120, height: 120)
                            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(droppingPhoto ? Color.accentColor : Color.secondary.opacity(0.35),
                                                                                    style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                    }
                }
                #if os(macOS)
                .focusable()
                .onPasteCommand(of: GiftPhotos.dropTypes) { providers in
                    Task { @MainActor in usePhoto(await GiftPhotos.load(providers)) }
                }
                #endif
                VStack(alignment: .leading, spacing: 6) {
                    Button(fields.image.isEmpty ? "Choose photo…" : "Replace photo…") { choosingPhoto = true }
                    PasteButton(supportedContentTypes: [.image]) { providers in
                        Task { @MainActor in usePhoto(await GiftPhotos.load(providers)) }
                    }
                    .labelStyle(.titleAndIcon)
                    if GiftPhotos.canGet(fields) {
                        Button("Get photo") { getPhoto() }
                            .help("Read the product page again for its photo")
                    }
                    if !fields.image.isEmpty {
                        Button("Remove photo", role: .destructive) { fields.image = "" }
                    }
                }
                .designSecondaryButton()
                .controlSize(.small)
                .disabled(photo == .loading)
            }
            .onDrop(of: GiftPhotos.dropTypes, isTargeted: $droppingPhoto) { providers in
                Task { @MainActor in usePhoto(await GiftPhotos.load(providers)) }
                return true
            }
            if case .failed(let message) = photo {
                Text(verbatim: message).font(.footnote).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Photo")
    }

    /// A pasted, dropped, or chosen photo, scaled into the stored thumbnail. It is saved with the item.
    private func usePhoto(_ data: Data?) {
        guard let data else {
            photo = .failed(GiftPhotos.unusable)
            return
        }
        photo = .loading
        Task { @MainActor in
            let image = await Task.detached(priority: .userInitiated) { ProductUnfurl.userPhoto(data) }.value
            if image.isEmpty {
                photo = .failed(GiftPhotos.unusable)
            } else {
                fields.image = image
                photo = .idle
            }
        }
    }

    private func getPhoto() {
        let url = fields.url
        let name = GiftPhotos.storeName(fields)
        photo = .loading
        Task { @MainActor in
            let image = await ProductUnfurl.photo(for: url)
            if image.isEmpty {
                photo = .failed("\(name) didn't share a photo. Paste, drop, or choose one instead.")
            } else {
                fields.image = image
                photo = .idle
            }
        }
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
        var next = fields
        if edit.note == nil, next.added.isEmpty { next.added = ProductUnfurl.checkedStamp(Date()) }
        let text = Gifts.body(next)
        let title = Gifts.cleanLine(next.title, max: Gifts.Limit.title)
        if let note = edit.note {
            store.replaceBody(note.id, with: text)
        } else {
            store.createNamed(in: folder, body: text, name: title)
        }
        dismiss()
    }
}

/// An item's stored thumbnail. Only the JPEG data URL in the note is drawn; nothing is loaded from the store's site.
/// With no size it fills the space it is given.
struct GiftThumbnail: View {
    let dataURL: String
    let size: CGFloat?

    private final class Box {
        let image: CGImage
        init(_ image: CGImage) { self.image = image }
    }

    private static let cache = NSCache<NSString, Box>()

    var body: some View {
        if let image = Self.decode(dataURL) {
            if let size {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.25), lineWidth: 1))
            } else {
                Color.clear.overlay {
                    Image(decorative: image, scale: 1).resizable().scaledToFill()
                }
                .clipped()
            }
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

private struct GiftListSheet: View {
    @Environment(\.dismiss) private var dismiss
    let form: GiftListForm
    let taken: [String]
    var onSave: (GiftListForm) -> Void
    @State private var draft: GiftListForm
    @State private var rows: [PersonRow]
    @State private var hasDate: Bool
    @State private var day: Date

    struct PersonRow: Identifiable {
        let id = UUID()
        var name: String
    }

    static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    init(form: GiftListForm, taken: [String], onSave: @escaping (GiftListForm) -> Void) {
        self.form = form
        self.taken = taken
        self.onSave = onSave
        _draft = State(initialValue: form)
        _rows = State(initialValue: form.people.map { PersonRow(name: $0.name) })
        let parsed = Gifts.cleanDate(form.date).isEmpty ? nil : Self.dayFormatter.date(from: form.date)
        _hasDate = State(initialValue: parsed != nil)
        _day = State(initialValue: parsed ?? Date())
    }

    private var name: String { Gifts.cleanName(draft.name) }
    private var duplicateName: Bool {
        form.mode != .duplicate && taken.contains { Gifts.same($0, name) && !(form.mode == .edit && Gifts.same($0, form.original)) }
    }

    var body: some View {
        NavigationStack {
            Form {
                if form.mode == .duplicate {
                    Text(verbatim: "Copies the people from \(form.original). Its items stay where they are.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                EntryField(label: "Name", prompt: "Mom, Wedding registry, or Birthday – Sam", text: $draft.name)
                if duplicateName {
                    Text(verbatim: "There's already a list called \(name).").font(.footnote).foregroundStyle(.red)
                }
                if form.mode != .duplicate {
                    Toggle("Date", isOn: $hasDate)
                    if hasDate {
                        DatePicker("List date", selection: $day, displayedComponents: .date)
                    }
                }
                if form.mode == .edit {
                    Section("People") {
                        if rows.isEmpty {
                            Text("No one yet. Add the people you're shopping for.").font(.footnote).foregroundStyle(.secondary)
                        }
                        ForEach($rows) { $row in
                            HStack {
                                TextField("Name", text: $row.name)
                                    .accessibilityLabel("Person name")
                                Button { rows.removeAll { $0.id == row.id } } label: { Label("Remove", systemImage: "minus.circle") }
                                    .labelStyle(.iconOnly)
                                    .buttonStyle(.borderless)
                                    .help("Remove")
                                    .accessibilityLabel(Text(verbatim: "Remove \(row.name.isEmpty ? "this person" : row.name)"))
                            }
                        }
                        Button { rows.append(PersonRow(name: "")) } label: { Label("Add person", systemImage: "plus") }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(form.mode == .new ? "New list" : form.mode == .edit ? "Edit list" : "Duplicate list")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(form.mode == .new ? "Create list" : form.mode == .edit ? "Save list" : "Duplicate") {
                        var out = draft
                        out.date = hasDate ? Self.dayFormatter.string(from: day) : ""
                        out.people = rows.map { Gifts.Recipient(name: $0.name) }
                        onSave(out)
                        dismiss()
                    }
                    .disabled(name.isEmpty || duplicateName)
                }
            }
        }
        #if os(macOS)
        .frame(width: 460, height: form.mode == .edit ? 560 : 360)
        #endif
    }
}

private struct GiftSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    var onSave: (String) -> Void
    @State private var currency: String

    init(currency: String, onSave: @escaping (String) -> Void) {
        self.onSave = onSave
        _currency = State(initialValue: currency)
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Currency", selection: $currency) {
                    ForEach(Gifts.currencies, id: \.self) { code in Text(code).tag(code) }
                }
                Text("New items start in this currency. Each item keeps its own.").font(.footnote).foregroundStyle(.secondary)
            }
            .formStyle(.grouped)
            .navigationTitle("Currency")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { onSave(currency); dismiss() } }
            }
        }
        #if os(macOS)
        .frame(width: 400, height: 240)
        #endif
    }
}

/// Links an Amazon list to the current list. Saving "" removes the link. Dear only opens the link, never reads it.
private struct GiftAmazonSheet: View {
    @Environment(\.dismiss) private var dismiss
    let saved: String
    var onSave: (String) -> Void
    @State private var url: String
    @State private var error = ""

    init(url: String, onSave: @escaping (String) -> Void) {
        saved = url
        self.onSave = onSave
        _url = State(initialValue: url)
    }

    var body: some View {
        NavigationStack {
            Form {
                EntryField(label: "Amazon list link", prompt: "https://www.amazon.com/hz/wishlist/ls/…", text: $url, paste: true)
                    .onChange(of: url) { error = "" }
                Text("Paste the share link of a list on Amazon. Dear saves the link so you can open the list on Amazon; it never reads the list.")
                    .font(.footnote).foregroundStyle(.secondary)
                if !error.isEmpty { Text(verbatim: error).font(.footnote).foregroundStyle(.red) }
                if !saved.isEmpty {
                    Button("Remove link", role: .destructive) { onSave(""); dismiss() }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(saved.isEmpty ? "Link an Amazon list" : "Amazon list link")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save link") {
                        let clean = Gifts.cleanAmazonListURL(url)
                        guard !clean.isEmpty else { error = "Paste a link to an Amazon list that starts with https://."; return }
                        onSave(clean)
                        dismiss()
                    }
                    .disabled(url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(width: 460, height: 280)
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
    let currentList: String
    @State private var scopeAll: Bool
    @State private var exporterOpen = false
    @State private var document = GiftsCSVDocument(text: "")
    @State private var filename = "wish-list.csv"
    @State private var error = ""

    init(gifts: [Gifts.Fields], currentList: String) {
        self.gifts = gifts
        self.currentList = currentList
        _scopeAll = State(initialValue: !gifts.contains { Gifts.same($0.occasion, currentList) })
    }

    private var listCount: Int {
        gifts.filter { Gifts.same($0.occasion, currentList) }.count
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Export", selection: $scopeAll) {
                    Text(verbatim: "\(currentList) (\(listCount))").tag(false)
                    Text(verbatim: "Every list (\(gifts.count))").tag(true)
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
                    Button("Download CSV") {
                        let listFilter = scopeAll ? nil : currentList
                        document = GiftsCSVDocument(text: GiftsCSV.export(gifts, list: listFilter))
                        let slug = (listFilter ?? "all")
                            .lowercased()
                            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
                            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
                        filename = "wish-list-\(slug.isEmpty ? "items" : slug).csv"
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
    let lists: [String]
    let currency: String
    var onImport: ([Gifts.Fields]) -> Void

    @State private var targetList: String
    @State private var pickerOpen = false
    @State private var fileName = ""
    @State private var parsed: GiftsCSV.Parsed?
    @State private var mapping: [GiftsCSV.Column: Int] = [:]
    @State private var readError = ""

    init(lists: [String], initialList: String, currency: String, onImport: @escaping ([Gifts.Fields]) -> Void) {
        self.lists = lists
        self.currency = currency
        self.onImport = onImport
        _targetList = State(initialValue: initialList.isEmpty ? (lists.first ?? Gifts.defaultListName) : initialList)
    }

    private var plan: GiftsCSV.ImportPlan? {
        guard let parsed else { return nil }
        return GiftsCSV.planImport(parsed: parsed, mapping: mapping, targetList: targetList, defaultCurrency: currency)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Import into list", selection: $targetList) {
                        ForEach(lists, id: \.self) { name in Text(verbatim: name).tag(name) }
                    }
                    Text("Rows with their own list or occasion column keep it.").font(.footnote).foregroundStyle(.secondary)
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
                            Text(verbatim: "\(plan.ready.count) \(plan.ready.count == 1 ? "item" : "items") ready to import")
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
        .frame(width: 520, height: 600)
        #endif
    }
}

#if os(macOS)
/// Takes ⌘V on the board when no text field has focus, so a pasted product link adds an item.
private struct GiftsPasteCatcher: NSViewRepresentable {
    var onPaste: () -> Void

    func makeNSView(context: Context) -> GiftsPasteView {
        let view = GiftsPasteView()
        view.onPaste = onPaste
        return view
    }

    func updateNSView(_ view: GiftsPasteView, context: Context) {
        view.onPaste = onPaste
        DispatchQueue.main.async {
            guard let window = view.window, !(window.firstResponder is NSTextView) else { return }
            window.makeFirstResponder(view)
        }
    }
}

private final class GiftsPasteView: NSView {
    var onPaste: (() -> Void)?
    override var acceptsFirstResponder: Bool { true }
    @objc func paste(_ sender: Any?) { onPaste?() }
}
#endif
