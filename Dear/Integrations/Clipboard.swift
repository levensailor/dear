import CloudKit
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// One thing the user copied. The history syncs across Dear apps. It is never written into a note.
struct ClipboardEntry: Identifiable, Codable, Equatable {
    var id: UUID
    var text: String
    var image: Data?
    var date: Date
}

/// A filled-in prompt that was just copied, so the answer copied next can be saved under it.
struct PromptCopy: Equatable {
    var note: UUID
    var names: [String]
    var values: [String: String]
    var text: String
    var date: Date
}

/// The last 40 copies. macOS can read the clipboard without a prompt. iOS asks the first time.
@MainActor
@Observable
final class ClipboardStore {
    static let limit = 40
    /// How many recent copies a prompt field offers.
    static let fillChoices = 5
    private static let allowedKey = "DearClipboardRemember"
    private static let imageCap = 1_500_000
    private static let textCap = 50_000

    private(set) var items: [ClipboardEntry] = []
    /// The last prompt copied, until its result is saved or dismissed.
    var promptCopy: PromptCopy?

    /// Recent copied text, newest first, without repeats.
    var recentTexts: [String] {
        var seen = Set<String>()
        return items.compactMap { item in
            let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, seen.insert(text).inserted else { return nil }
            return text
        }
    }

    /// A long copy made soon after `promptCopy`, offered as that prompt's result.
    var promptResult: String? {
        guard let copy = promptCopy else { return nil }
        return PromptTemplate.resultCandidate(copied: copy.text, at: copy.date, clips: items.map { (text: $0.text, date: $0.date) })
    }
    private var removed: [ClipboardTomb] = []
    private var cleared: Double = 0
    private var lastChange = -1
    private var timer: Timer?
    private var loaded = false
    private var cloudRunning = false
    /// Counts the changes made on this device. A sync that started before the latest one is out of date.
    private var revision = 0
    /// What the last sync left matching, so the next one can stop as soon as it sees the same.
    private var settled: SyncPoint?
    /// The time of each text copy saved as its own iCloud record since launch.
    private var mirrored: [String: Double] = [:]

    private struct ClipboardTomb: Codable, Equatable {
        var id: UUID
        var at: Double
    }

    private struct SyncPoint: Equatable {
        /// The change tag of the iCloud record, or nil when there is no record yet.
        var tag: String?
        var revision: Int
    }

    /// What a sync has to do once it has compared this device with iCloud.
    private struct SyncPlan {
        var book: ClipboardCloud.Book
        /// This device's new history, or nil when it already matches.
        var local: (items: [ClipboardEntry], removed: [ClipboardTomb])?
        /// The text to save to iCloud, or nil when the record already matches.
        var payload: String?
    }

    private struct ClipboardDisk: Codable {
        var items: [ClipboardEntry]
        var removed: [ClipboardTomb]
        var cleared: Double
    }

    /// iPhone and iPad ask before Dear reads a copy made in another app. The Mac does not.
    var needsPrompt: Bool {
        #if os(iOS)
        !UserDefaults.standard.bool(forKey: Self.allowedKey)
        #else
        false
        #endif
    }

    func start() {
        load()
        #if os(macOS)
        capture()
        watch()
        #else
        if !needsPrompt { watch() }
        #endif
    }

    /// The user agreed to let Dear read the clipboard. iOS shows its own paste prompt on the first read.
    func allow() {
        #if os(iOS)
        UserDefaults.standard.set(true, forKey: Self.allowedKey)
        #endif
        lastChange = -1
        capture()
        watch()
    }

    func captureIfActive() {
        guard !needsPrompt else { return }
        capture()
    }

    func copy(_ item: ClipboardEntry) {
        #if os(macOS)
        let board = NSPasteboard.general
        board.clearContents()
        if !item.text.isEmpty { board.setString(item.text, forType: .string) }
        if let image = item.image { board.setData(image, forType: .png) }
        lastChange = board.changeCount
        #else
        let board = UIPasteboard.general
        if let image = item.image, let picture = UIImage(data: image) {
            board.image = picture
        } else {
            board.string = item.text
        }
        lastChange = board.changeCount
        #endif
        add(text: item.text, image: item.image)
    }

    #if os(macOS)
    /// The nspasteboard.org markers password managers set. Clipboard histories, this one included, skip these copies.
    private static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    #endif
    private static var secretChange: Int?

    /// Copies a secret, such as the link write token, without adding it to the history that syncs to iCloud.
    /// On iPhone the copy stays off Universal Clipboard and expires after a few minutes.
    static func copySecret(_ text: String) {
        #if os(macOS)
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
        board.setData(Data(), forType: concealedType)
        board.setData(Data(), forType: transientType)
        #else
        let board = UIPasteboard.general
        board.setItems([["public.utf8-plain-text": text]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(300)])
        #endif
        secretChange = board.changeCount
    }

    func remove(_ id: UUID) {
        guard items.contains(where: { $0.id == id }) else { return }
        items.removeAll { $0.id == id }
        removed.removeAll { $0.id == id }
        removed.insert(ClipboardTomb(id: id, at: Date().timeIntervalSince1970 * 1000), at: 0)
        if removed.count > 200 { removed.removeLast(removed.count - 200) }
        save()
    }

    func clear() {
        items = []
        removed = []
        cleared = Date().timeIntervalSince1970 * 1000
        save()
    }

    /// Pulls copies saved on the Mac, iPhone, or web, and publishes this device's copies.
    func refreshCloud() async {
        guard CloudSync.isEntitled, !cloudRunning else { return }
        cloudRunning = true
        defer { cloudRunning = false }
        load()
        var started: Int
        repeat {
            started = revision
            await syncCloud()
        } while revision != started   // A copy made during a sync is not in it, so it gets its own.
    }

    /// One sync. Dear asks every few seconds, so it stops after the download when neither side has changed.
    private func syncCloud() async {
        let database = CKContainer(identifier: CloudSync.containerID).privateCloudDatabase
        let recordID = CKRecord.ID(recordName: ClipboardCloud.recordName)
        do {
            let fetched: CKRecord?
            do {
                fetched = try await database.record(for: recordID)
            } catch let error as CKError where error.code == .unknownItem {
                fetched = nil
            }
            let start = SyncPoint(tag: fetched?.recordChangeTag, revision: revision)
            guard start != settled else { return }
            let payload = fetched?["payload"] as? String
            guard fetched == nil || payload != nil else { return }
            let current = (items: items, removed: removed, cleared: cleared)
            let plan = try await Task.detached(priority: .utility) {
                try Self.plan(items: current.items, removed: current.removed, cleared: current.cleared, payload: payload)
            }.value
            // Something was copied or removed meanwhile. Using this plan would undo that, so the next sync starts over.
            guard revision == start.revision else { return }
            if let local = plan.local {
                items = local.items
                removed = local.removed
                cleared = plan.book.cleared
                saveLocal()
            }
            var tag = start.tag
            if let payload = plan.payload {
                let record = fetched ?? CKRecord(recordType: "DearAppearance", recordID: recordID)
                record["payload"] = payload
                let result = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged)
                guard let saved = result.saveResults[recordID] else { return }
                tag = try saved.get().recordChangeTag
            }
            settled = SyncPoint(tag: tag, revision: start.revision)
            await mirror(plan.book, database)
        } catch {
            // A missing schema or a conflict waits for the next refresh. The copies stay on this device.
        }
    }

    /// Compares this device's history with the iCloud record. That reads, merges, and encodes up to 700 KB of text and
    /// images, so it runs off the main thread.
    nonisolated private static func plan(items: [ClipboardEntry], removed: [ClipboardTomb], cleared: Double, payload: String?) throws -> SyncPlan {
        let local = ClipboardCloud.book(items: items, removed: removed.map { (id: $0.id, at: $0.at) }, cleared: cleared)
        let remote = try payload.map { try ClipboardCloud.parse($0) }
        let merged = ClipboardCloud.merge(local, remote, now: Date().timeIntervalSince1970 * 1000)
        var plan = SyncPlan(book: merged.book)
        if merged.writeLocal {
            let previous = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let nextItems = merged.book.items.compactMap { item -> ClipboardEntry? in
                guard let id = UUID(uuidString: item.id) else { return nil }
                if let existing = previous[id], existing.text == item.text,
                   (existing.date.timeIntervalSince1970 * 1000).rounded() == item.at.rounded() {
                    var kept = existing
                    if kept.image == nil, let data = ClipboardCloud.imageData(item.image) { kept.image = data }
                    return kept
                }
                return ClipboardCloud.entry(item)
            }
            let nextRemoved = merged.book.removed.compactMap { tomb -> ClipboardTomb? in
                guard let id = UUID(uuidString: tomb.id) else { return nil }
                return ClipboardTomb(id: id, at: tomb.at)
            }
            if nextItems != items || nextRemoved != removed || merged.book.cleared != cleared {
                plan.local = (items: nextItems, removed: nextRemoved)
            }
        }
        if merged.writeRemote, let json = ClipboardCloud.encode(ClipboardCloud.fit(merged.book)), json.utf8.count <= ClipboardCloud.payloadLimit {
            plan.payload = json
        }
        return plan
    }

    /// Text copies are also saved as records of their own, once each. One that could not be saved goes with the next change.
    private func mirror(_ book: ClipboardCloud.Book, _ database: CKDatabase) async {
        let fresh = book.items.filter { $0.image == nil && !$0.text.isEmpty && mirrored[$0.id] != $0.at }
        guard !fresh.isEmpty else { return }
        let records = fresh.map { item -> CKRecord in
            let record = CKRecord(recordType: "ClipboardItem", recordID: CKRecord.ID(recordName: item.id))
            record["text"] = item.text as CKRecordValue
            record["at"] = Date(timeIntervalSince1970: item.at / 1000) as CKRecordValue
            record["removed"] = 0 as CKRecordValue
            return record
        }
        guard (try? await database.modifyRecords(saving: records, deleting: [], savePolicy: .changedKeys)) != nil else { return }
        for item in fresh { mirrored[item.id] = item.at }
    }

    private func watch() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.capture() }
        }
    }

    private func capture() {
        #if os(macOS)
        let board = NSPasteboard.general
        guard board.changeCount != lastChange else { return }
        lastChange = board.changeCount
        guard board.changeCount != Self.secretChange else { return }
        if let types = board.types, types.contains(Self.concealedType) || types.contains(Self.transientType) { return }
        let text = board.string(forType: .string) ?? ""
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            add(text: text, image: nil)
        } else if let image = Self.png(from: board) {
            add(text: "", image: image)
        }
        #else
        guard !needsPrompt else { return }
        let board = UIPasteboard.general
        guard board.changeCount != lastChange else { return }
        lastChange = board.changeCount
        guard board.changeCount != Self.secretChange else { return }
        let text = board.string ?? ""
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            add(text: text, image: nil)
        } else if let image = board.image?.pngData(), image.count <= Self.imageCap {
            add(text: "", image: image)
        }
        #endif
    }

    #if os(macOS)
    private static func png(from board: NSPasteboard) -> Data? {
        if let data = board.data(forType: .png), data.count <= imageCap { return data }
        guard let tiff = board.data(forType: .tiff),
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]),
              png.count <= imageCap else { return nil }
        return png
    }
    #endif

    private func add(text: String, image: Data?) {
        load()
        let stored = String(text.prefix(Self.textCap))
        let visible = stored.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !visible.isEmpty || image != nil else { return }
        if let first = items.first, first.text == stored, first.image == image { return }
        items.removeAll { $0.text == stored && $0.image == image }
        items.insert(ClipboardEntry(id: UUID(), text: stored, image: image, date: Date()), at: 0)
        if items.count > Self.limit { items.removeLast(items.count - Self.limit) }
        save()
    }

    private static var fileURL: URL { NoteStore.supportDir.appendingPathComponent("clipboard.json") }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let data = try? Data(contentsOf: Self.fileURL) else { return }
        if let disk = try? JSONDecoder().decode(ClipboardDisk.self, from: data) {
            items = Array(disk.items.prefix(Self.limit))
            removed = Array(disk.removed.prefix(200))
            cleared = disk.cleared
            items.removeAll { $0.date.timeIntervalSince1970 * 1000 <= cleared }
        } else if let saved = try? JSONDecoder().decode([ClipboardEntry].self, from: data) {
            items = Array(saved.prefix(Self.limit))
        }
    }

    private func save() {
        revision += 1
        saveLocal()
        Task { await refreshCloud() }
    }

    private func saveLocal() {
        let disk = ClipboardDisk(items: items, removed: removed, cleared: cleared)
        guard let data = try? JSONEncoder().encode(disk) else { return }
        try? data.write(to: Self.fileURL, options: .atomic)
        NoteStore.protect(Self.fileURL)
    }
}

/// The private `Dear-Clipboard-v1` record. Same merge rules as `web/src/clipboard.ts`.
enum ClipboardCloud {
    static let recordName = "Dear-Clipboard-v1"
    static let payloadLimit = 700_000
    private static let textCap = 50_000
    private static let imageCap = 500_000
    private static let limit = 40
    private static let tombstoneWindow = 30.0 * 86_400_000
    private static let mimes = ["image/png", "image/jpeg", "image/gif", "image/webp"]

    struct Item: Equatable {
        var id: String
        var text: String
        var at: Double
        var image: String?
    }

    struct Tomb: Equatable {
        var id: String
        var at: Double
    }

    struct Book: Equatable {
        var items: [Item]
        var removed: [Tomb]
        var cleared: Double
    }

    struct Merge {
        var book: Book
        var writeLocal: Bool
        var writeRemote: Bool
    }

    private struct CloudError: Error {}

    static func book(items: [ClipboardEntry], removed: [(id: UUID, at: Double)], cleared: Double) -> Book {
        Book(
            items: items.map { item in
                var image: String?
                if let data = item.image {
                    let url = "data:image/png;base64," + data.base64EncodedString()
                    if url.count <= imageCap { image = url }
                }
                return Item(id: item.id.uuidString.lowercased(), text: String(item.text.prefix(textCap)), at: (item.date.timeIntervalSince1970 * 1000).rounded(), image: image)
            },
            removed: removed.map { Tomb(id: $0.id.uuidString.lowercased(), at: $0.at.rounded()) },
            cleared: cleared.rounded()
        )
    }

    static func entry(_ item: Item) -> ClipboardEntry? {
        guard let id = UUID(uuidString: item.id) else { return nil }
        return ClipboardEntry(id: id, text: item.text, image: imageData(item.image), date: Date(timeIntervalSince1970: item.at / 1000))
    }

    static func imageData(_ value: String?) -> Data? {
        guard let value = cleanImage(value), let range = value.range(of: ";base64,") else { return nil }
        return Data(base64Encoded: String(value[range.upperBound...]))
    }

    static func encode(_ book: Book) -> String? {
        var rows: [[String: Any]] = []
        for item in book.items {
            var row: [String: Any] = ["id": item.id, "text": item.text, "at": item.at]
            if let image = item.image { row["image"] = image }
            rows.append(row)
        }
        var payload: [String: Any] = ["items": rows]
        if !book.removed.isEmpty { payload["removed"] = book.removed.map { ["id": $0.id, "at": $0.at] } }
        if book.cleared > 0 { payload["cleared"] = book.cleared }
        guard JSONSerialization.isValidJSONObject(payload),
              let data = try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8) else { return nil }
        return json
    }

    static func fit(_ book: Book) -> Book {
        var items = book.items.map { Item(id: $0.id, text: $0.text, at: $0.at, image: nil) }
        func size(_ rows: [Item]) -> Int { encode(Book(items: rows, removed: book.removed, cleared: book.cleared))?.utf8.count ?? .max }
        while !items.isEmpty, size(items) > payloadLimit { items.removeLast() }
        for source in book.items {
            guard let image = source.image else { continue }
            let next = items.map { $0.id == source.id ? Item(id: $0.id, text: $0.text, at: $0.at, image: image) : $0 }
            if size(next) <= payloadLimit { items = next }
        }
        return Book(items: items, removed: book.removed, cleared: book.cleared)
    }

    static func parse(_ payload: String) throws -> Book {
        guard payload.utf8.count <= payloadLimit, let data = payload.data(using: .utf8),
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = object["items"] as? [[String: Any]], rows.count <= limit else { throw CloudError() }
        let cleared = number(object["cleared"]).map { max(0, $0.rounded()) } ?? 0
        let tombs = object["removed"] as? [[String: Any]] ?? []
        if tombs.count > 200 { throw CloudError() }
        let items = rows.compactMap { cleanItem($0) }.filter { $0.at > cleared }
        let removed = tombs.compactMap { cleanTomb($0, cleared: cleared) }
        return Book(items: items, removed: removed, cleared: cleared)
    }

    static func merge(_ local: Book, _ remote: Book?, now: Double) -> Merge {
        let book = collect(local, remote, now: now)
        let published = remote.map { collect($0, nil, now: now) } ?? Book(items: [], removed: [], cleared: 0)
        return Merge(book: book, writeLocal: book != local, writeRemote: fit(book) != fit(published))
    }

    private static func newerFirst(_ lhs: (at: Double, id: String), _ rhs: (at: Double, id: String)) -> Bool {
        if lhs.at == rhs.at { return lhs.id < rhs.id }
        return lhs.at > rhs.at
    }

    private static func collect(_ local: Book, _ remote: Book?, now: Double) -> Book {
        let cleared = max(local.cleared, remote?.cleared ?? 0)
        var tombs: [String: Double] = [:]
        for row in local.removed + (remote?.removed ?? []) {
            guard UUID(uuidString: row.id) != nil, row.at > cleared, now - row.at <= tombstoneWindow else { continue }
            tombs[row.id.lowercased()] = max(tombs[row.id.lowercased()] ?? 0, row.at)
        }
        var byID: [String: Item] = [:]
        for item in (remote?.items ?? []) + local.items {
            guard let clean = cleanStored(item), clean.at > cleared else { continue }
            if let tomb = tombs[clean.id], tomb >= clean.at { continue }
            if let previous = byID[clean.id] {
                let newer = clean.at >= previous.at ? clean : previous
                let older = clean.at >= previous.at ? previous : clean
                byID[clean.id] = Item(id: newer.id, text: newer.text, at: max(newer.at, older.at), image: newer.image ?? older.image)
            } else {
                byID[clean.id] = clean
            }
        }
        let ordered = byID.values.sorted { $0.at == $1.at ? $0.id < $1.id : $0.at > $1.at }
        var byText: [String: Item] = [:]
        var pictures: [Item] = []
        var seenPictures = Set<String>()
        for item in ordered {
            if !item.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if var previous = byText[item.text] {
                    if previous.image == nil, let image = item.image { previous.image = image; byText[item.text] = previous }
                } else {
                    byText[item.text] = item
                }
                continue
            }
            if let image = item.image, seenPictures.insert(image).inserted { pictures.append(item) }
        }
        let rankedItems = (Array(byText.values) + pictures).sorted { newerFirst(($0.at, $0.id), ($1.at, $1.id)) }
        let mappedRemoved = tombs.map { Tomb(id: $0.key, at: $0.value) }
        let rankedRemoved = mappedRemoved.sorted { newerFirst(($0.at, $0.id), ($1.at, $1.id)) }
        return Book(items: Array(rankedItems.prefix(limit)), removed: Array(rankedRemoved.prefix(200)), cleared: cleared)
    }

    private static func cleanStored(_ item: Item) -> Item? {
        guard UUID(uuidString: item.id) != nil, item.at > 0, item.at <= 1e15 else { return nil }
        let text = String(item.text.prefix(textCap))
        let image = cleanImage(item.image)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || image != nil else { return nil }
        return Item(id: item.id.lowercased(), text: text, at: item.at.rounded(), image: image)
    }

    private static func cleanItem(_ row: [String: Any]) -> Item? {
        guard let id = row["id"] as? String, let text = row["text"] as? String, let at = number(row["at"]) else { return nil }
        return cleanStored(Item(id: id, text: text, at: at, image: row["image"] as? String))
    }

    private static func cleanTomb(_ row: [String: Any], cleared: Double) -> Tomb? {
        guard let id = row["id"] as? String, UUID(uuidString: id) != nil, let at = number(row["at"]) else { return nil }
        let when = at.rounded()
        guard when > cleared, when <= 1e15 else { return nil }
        return Tomb(id: id.lowercased(), at: when)
    }

    private static func cleanImage(_ value: String?) -> String? {
        guard let value, value.count <= imageCap, let range = value.range(of: ";base64,") else { return nil }
        let mime = String(value[..<range.lowerBound].dropFirst("data:".count))
        guard mimes.contains(mime) else { return nil }
        let body = String(value[range.upperBound...])
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=")
        guard !body.isEmpty, body.unicodeScalars.allSatisfy({ allowed.contains($0) }), Data(base64Encoded: body) != nil else { return nil }
        return value
    }

    private static func number(_ value: Any?) -> Double? {
        (value as? NSNumber)?.doubleValue
    }
}

struct ClipboardBoard: View {
    @Environment(ClipboardStore.self) private var clipboard
    @Environment(\.dearTheme) private var theme
    @State private var copied: UUID?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(clipboard.items.isEmpty ? "Clipboard" : "\(clipboard.items.count) of \(ClipboardStore.limit)")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(theme.secondaryColor)
                    Spacer()
                    if !clipboard.items.isEmpty {
                        Button("Clear") { clipboard.clear() }
                            .buttonStyle(.borderless)
                    }
                }
                if clipboard.needsPrompt {
                    prompt
                }
                if clipboard.items.isEmpty && !clipboard.needsPrompt {
                    Text("Copies show up here. The last \(ClipboardStore.limit) sync with your other devices.")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(theme.secondaryColor)
                        .frame(maxWidth: .infinity, minHeight: 160, alignment: .leading)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 18)], spacing: 18) {
                    ForEach(clipboard.items) { item in
                        ClipboardTile(item: item, copied: copied == item.id, onCopy: {
                            clipboard.copy(item)
                            copied = item.id
                        }, onRemove: { clipboard.remove(item.id) })
                    }
                }
            }
            .padding(18)
        }
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
    }

    private var prompt: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Remember copies")
                .font(.system(size: 22, weight: .black))
                .foregroundStyle(theme.textColor)
            Text("iOS asks before Dear reads something copied in another app. The last \(ClipboardStore.limit) sync with your other devices.")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(theme.secondaryColor)
            Button("Remember copies") { clipboard.allow() }
                .buttonStyle(.borderedProminent)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .paperPlate()
    }
}

private struct ClipboardTile: View {
    @Environment(\.dearTheme) private var theme
    let item: ClipboardEntry
    let copied: Bool
    let onCopy: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(item.date, format: .relative(presentation: .named))
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .textCase(.uppercase)
                .foregroundStyle(theme.secondaryColor)
                .padding(.trailing, 28)
            preview
            Text(copied ? "Copied" : "Tap to copy")
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.accentColor)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 220, alignment: .topLeading)
        .paperPlate()
        .overlay(alignment: .topTrailing) {
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(theme.textColor)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove copy")
            .padding(8)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onCopy)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Copy") { onCopy() }
    }

    @ViewBuilder private var preview: some View {
        let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            Text(text)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(theme.textColor)
                .lineLimit(8)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        if let image = item.image {
            #if os(macOS)
            if let picture = NSImage(data: image) {
                Image(nsImage: picture).resizable().scaledToFit().frame(maxHeight: 120)
            }
            #else
            if let picture = UIImage(data: image) {
                Image(uiImage: picture).resizable().scaledToFit().frame(maxHeight: 120)
            }
            #endif
        }
    }
}
