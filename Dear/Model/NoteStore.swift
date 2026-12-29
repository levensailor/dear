import SwiftUI
import Observation
import CryptoKit
#if os(macOS)
import CoreServices
#endif

/// A file attached to a note. Stored at `_Attachments/<noteID>/<name>` and synced as a CloudKit asset.
struct NoteAttachment: Identifiable, Hashable {
    let id: String          // CloudKit record name
    let noteID: UUID
    let name: String
    let url: URL
    let size: Int
    let modified: Date
    var isImage: Bool { ["png", "jpg", "jpeg", "gif", "heic", "webp", "tiff", "bmp"].contains(url.pathExtension.lowercased()) }
}

/// Something pasted or dropped into a note.
enum AttachmentSource {
    case file(URL)
    /// Image data (a screenshot, say), saved with this file extension.
    case data(Data, ext: String)
}

struct StarterFolder {
    let name: String
    let icon: String
    let seed: String
}

struct TagCount: Equatable, Identifiable {
    let tag: String
    let count: Int
    var id: String { tag }
}

/// Sidebar numbers, computed once per batch of changes instead of once per row per render.
struct SidebarCounts: Equatable {
    var all = 0, pinned = 0, untagged = 0, todo = 0, trash = 0
    var folders: [String: Int] = [:]     // includes notes in subfolders
    var tags: [TagCount] = []
}

/// Where the Kanban boards and mind maps are, worked out once per batch of changes. The sidebar asks about every folder
/// on each draw, and answering from the notes meant reading the whole library for each one.
struct BoardFolders: Equatable {
    /// Folders with a board note in them or below them.
    var kanban: Set<String> = []
    /// The board notes. A board keeps the id of the folder it was made for, even after it moves.
    var kanbanNotes: Set<UUID> = []
    /// The name of the first map under each top folder.
    var maps: [String: String] = [:]
}

/// Notes are plain markdown files under `rootURL` (local, in the app's Documents). `CloudSync` mirrors them into
/// the user's private CloudKit database, so sync works without iCloud Drive and uses the device's iCloud account.
///
/// Performance model: typing only writes `drafts` (not observed), so a keystroke invalidates no views. The draft is
/// committed to `notes` when typing pauses; derived state (`ordered`, `counts`) is rebuilt once per batch of changes.
@MainActor
@Observable
final class NoteStore {
    nonisolated static let metaFile = "_dear.json"
    nonisolated static let attachmentsFolder = "_Attachments"
    static let starterFolders: [StarterFolder] = [
        .init(name: "Repositories", icon: "code",
              seed: "# Repositories\n\nTo get a note for each GitHub or GitLab repository, add the integration with the + next to Integrations in the sidebar.\n"),
        .init(name: "Work", icon: "briefcase",
              seed: "# Work\n\nWork projects and notes.\n"),
        .init(name: "Recipes", icon: "utensils", seed: "# Recipes\n\nTag by meal: #dinner #baking\n"),
        .init(name: "House Projects", icon: "hammer", seed: "# House Projects\n\n- [ ] First project\n"),
        .init(name: "Home Maintenance", icon: "bell",
              seed: "# Home Maintenance\n\nRecurring chores with reminders. (Planned: scheduler.)\n\n- [ ] Clean the fridge\n- [ ] Replace air filters\n- [ ] Water plants\n"),
        .init(name: "Band", icon: "music", seed: "# Band\n\nSetlists and gig notes. To write and page lyrics, add the Songs integration with the + next to Integrations.\n"),
    ]

    // Observed state
    private(set) var notes: [Note] = []
    private(set) var folders: [String] = []
    private(set) var pinned: Set<String> = []
    private(set) var rootURL: URL?
    private(set) var isICloud = false
    private(set) var syncStatus = "Starting…"
    private(set) var attachments: [UUID: [NoteAttachment]] = [:]
    private(set) var isLoaded = false
    private(set) var importing = false
    var newNoteTick = 0
    /// The File menu asks the library to open the note importer.
    var importTick = 0
    /// The note open in the editor. A skill ignores the render-markdown command.
    var editorNoteID: UUID?
    var quickOpenTick = 0
    /// Notes that link to a title, by `WikiLink.key` (outside the Trash).
    private(set) var backlinks: [String: [UUID]] = [:]
    /// Derived: all notes, pinned first then newest. Rebuilt once per batch of changes.
    private(set) var ordered: [Note] = []
    /// Derived: sidebar numbers.
    private(set) var counts = SidebarCounts()
    /// Derived: folders that show a board or a map.
    private(set) var boards = BoardFolders()
    /// Derived: notes outside the Trash that no integration owns. All Notes, Pinned, Untagged, Todo, and tags show these.
    private(set) var generalIDs: Set<UUID> = []
    /// Bumped when a note's text changes from outside the open editor (sync, another app), so the editor reloads it.
    private(set) var externalRevision: [UUID: Int] = [:]
    /// Bumped when the note set changes in bulk (load, import, large sync batch) so the list rebuilds instead of diffing.
    private(set) var listGeneration = 0
    /// Folders integrations own, here or on another device. Their notes stay out of the general lists and counts.
    var integrationFolders: Set<String> = [] {
        didSet { if integrationFolders != oldValue { scheduleDerived() } }
    }

    // Internal state, not observed
    @ObservationIgnored private var attachmentIndex: [String: NoteAttachment] = [:]
    /// Title key to note, for wiki links. Pinned, then newest, wins when titles repeat.
    @ObservationIgnored private var titleIndex: [String: UUID] = [:]
    @ObservationIgnored private var lastAttachments: [NoteAttachment] = []
    @ObservationIgnored private var position: [UUID: Int] = [:]
    @ObservationIgnored private var ids: [String: UUID] = [:]
    @ObservationIgnored private var takenPaths: Set<String> = []          // lowercased note paths
    @ObservationIgnored private var drafts: [UUID: String] = [:]
    /// New path of a note this device just renamed, so a scan keeps that id instead of uploading a second record.
    @ObservationIgnored private var movedIdentity: [UUID: String] = [:]
    @ObservationIgnored private var pendingWrites: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var sync: CloudSync?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var derivedScheduled = false
    @ObservationIgnored private var idsSaveScheduled = false
    @ObservationIgnored private var reloadScheduled = false
    /// When each note was last opened in the editor (local to this device), for archiving unread notes.
    @ObservationIgnored private var opened: [UUID: Date] = [:]
    @ObservationIgnored private var openedSaveScheduled = false
    /// Integrations watch these to tell a user's trash or restore apart from their own.
    @ObservationIgnored var onTrash: ((UUID) -> Void)?
    /// Earlier versions of each note (local to this device).
    @ObservationIgnored let history = NoteHistory()
    /// Notes typed in since they were last snapshotted on leaving them.
    @ObservationIgnored private var edited: Set<UUID> = []
    @ObservationIgnored var onRestore: ((UUID) -> Void)?
    /// Kanban cards, which are their own records rather than text in the board note.
    let kanban = KanbanStore()
    /// Mind map nodes, which are their own records rather than text in the map note.
    let mindmap = MindMapStore()
    /// Project prompt configs and secrets, stored as their own CloudKit records.
    let prompts = PromptStore()

    func cloudLinkChanged(_ id: UUID, _ link: ExternalLink?, kind: String) {
        sync?.linkChanged(id, link, kind: kind)
    }

    /// Waits for iCloud's latest notes. Without iCloud there is nothing to wait for.
    func catchUpCloud() async throws {
        try await sync?.catchUp()
    }
    #if os(macOS)
    @ObservationIgnored private var watcher: FolderWatcher?
    /// Titles for launchers, in the real Application Support folder.
    let titlesIndex = TitlesIndexWriter()
    #endif

    // MARK: Startup

    #if DEBUG
    /// Dev hook: DEAR_DEMO_LIBRARY=<folder> opens that folder as a local-only library, for screenshots.
    /// Canonical (/private/tmp, not /tmp) because the library scan compares enumerated paths with the root as text.
    nonisolated static let demoLibrary: URL? = ProcessInfo.processInfo.environment["DEAR_DEMO_LIBRARY"].map { path in
        let url = URL(fileURLWithPath: path, isDirectory: true)
        let canonical = (try? url.resourceValues(forKeys: [.canonicalPathKey]))?.canonicalPath
        return canonical.map { URL(fileURLWithPath: $0, isDirectory: true) } ?? url
    }
    #else
    nonisolated static let demoLibrary: URL? = nil
    #endif

    nonisolated static var supportDir: URL {
        let u = demoLibrary.map { $0.deletingLastPathComponent().appendingPathComponent("\($0.lastPathComponent)-support", isDirectory: true) }
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Dear", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        Self.protect(u)
        return u
    }

    /// Apple file protection for the local library. The bytes stay ordinary markdown while this device is unlocked.
    nonisolated static let fileProtection = FileProtectionType.completeUntilFirstUserAuthentication

    nonisolated static func protect(_ url: URL) {
        try? FileManager.default.setAttributes([.protectionKey: fileProtection], ofItemAtPath: url.path)
    }

    /// Marks a library directory and the files already in it. New files inherit the directory's class.
    nonisolated static func protectTree(_ url: URL) {
        Self.protect(url)
        guard let enumerator = FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil) else { return }
        for case let item as URL in enumerator { Self.protect(item) }
    }

    func start() {
        guard rootURL == nil else { return }
        kanban.notes = self
        kanban.onSave = { [weak self] id in self?.sync?.cardChanged(id) }
        kanban.onDelete = { [weak self] id in self?.sync?.cardDeleted(id) }
        mindmap.notes = self
        mindmap.onSave = { [weak self] id in self?.sync?.nodeChanged(id) }
        mindmap.onDelete = { [weak self] id in self?.sync?.cardDeleted(id) }
        mindmap.onSaveLink = { [weak self] id in self?.sync?.connectionChanged(id) }
        prompts.onSaveProject = { [weak self] id in self?.sync?.promptChanged(id) }
        prompts.onSaveSecret = { [weak self] id, path in self?.sync?.promptSecretChanged(id, path) }
        let fm = FileManager.default
        let root = Self.demoLibrary ?? fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Dear", isDirectory: true)
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        Self.protect(root)
        Self.protect(Self.supportDir)
        let existing = root
        let support = Self.supportDir
        Task.detached(priority: .utility) {
            NoteStore.protectTree(existing)
            NoteStore.protectTree(support)
        }
        rootURL = root
        loadIDs()
        loadOpened()
        reload(firstRun: true)
        #if os(macOS)
        // Rescan only when files change on disk (other editors), instead of polling the whole tree every 5 s.
        watcher = FolderWatcher(path: root.path) { [weak self] in self?.scheduleReload() }
        #endif
        // Slow fallback tick: catches anything the watcher missed and drives periodic sync fetches.
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.reload()
                self.sync?.fetch()
                self.resyncAttachments()
                self.kanban.resync()
                self.mindmap.resync()
            }
        }
    }

    func setSyncStatus(_ text: String, active: Bool) {
        if syncStatus != text { syncStatus = text }
        if isICloud != active { isICloud = active }
    }

    func refreshSync() { sync?.fetch() }

    private func loadIDs() {
        guard let d = try? Data(contentsOf: Self.supportDir.appendingPathComponent("ids.json")),
              let m = try? JSONDecoder().decode([String: String].self, from: d) else { return }
        ids = m.compactMapValues { UUID(uuidString: $0) }
    }

    /// Coalesced: many changes in one run-loop turn produce one write.
    private func saveIDs() {
        guard !idsSaveScheduled else { return }
        idsSaveScheduled = true
        Task { @MainActor [weak self] in
            guard let self, self.idsSaveScheduled else { return }   // flushAll may have written already
            self.idsSaveScheduled = false
            self.writeIDs()
        }
    }

    private func writeIDs() {
        let m = ids.mapValues(\.uuidString)
        let url = Self.supportDir.appendingPathComponent("ids.json")
        if let d = try? JSONEncoder().encode(m) { try? d.write(to: url, options: .atomic); Self.protect(url) }
    }

    // MARK: Attachments

    nonisolated static func attachmentRecordName(noteID: UUID, name: String) -> String {
        let h = SHA256.hash(data: Data(name.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
        return "A-\(noteID.uuidString)-\(h)"
    }

    func attachment(_ recordName: String) -> NoteAttachment? { attachmentIndex[recordName] }

    private func setAttachments(_ list: [NoteAttachment]) {
        guard list != lastAttachments else { return }
        lastAttachments = list
        var grouped: [UUID: [NoteAttachment]] = [:]
        var index: [String: NoteAttachment] = [:]
        index.reserveCapacity(list.count)
        for a in list { grouped[a.noteID, default: []].append(a); index[a.id] = a }
        for k in grouped.keys { grouped[k]?.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }
        if grouped != attachments { attachments = grouped }
        attachmentIndex = index
        for a in list { sync?.attachmentChanged(a) }
    }

    /// Called from the periodic tick so uploads that failed (for example before the schema was deployed) retry.
    func resyncAttachments() { for a in attachmentIndex.values { sync?.attachmentChanged(a) } }

    func applyRemoteAttachment(noteID: UUID, name: String, from source: URL) -> NoteAttachment? {
        guard let root = rootURL else { return nil }
        let dir = root.appendingPathComponent(Self.attachmentsFolder).appendingPathComponent(noteID.uuidString)
        let dest = dir.appendingPathComponent(name)
        let fm = FileManager.default
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        Self.protect(dir)
        try? fm.removeItem(at: dest)
        guard (try? fm.copyItem(at: source, to: dest)) != nil else { return nil }
        Self.protect(dest)
        return register(noteID: noteID, name: name, url: dest)
    }

    /// Records a file now in `_Attachments/<note>/`, so the next scan sees no change.
    private func register(noteID: UUID, name: String, url: URL) -> NoteAttachment {
        let rv = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let att = NoteAttachment(id: Self.attachmentRecordName(noteID: noteID, name: name), noteID: noteID, name: name, url: url,
                                 size: rv?.fileSize ?? 0, modified: rv?.contentModificationDate ?? Date())
        attachmentIndex[att.id] = att
        lastAttachments.removeAll { $0.id == att.id }
        lastAttachments.append(att)
        lastAttachments.sort { $0.id < $1.id }
        var list = attachments[noteID] ?? []
        list.removeAll { $0.id == att.id }
        list.append(att)
        list.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        attachments[noteID] = list
        return att
    }

    /// Largest file that can be attached (CloudKit assets have a size limit, and notes should stay quick to sync).
    nonisolated static let attachmentLimit = 100 * 1024 * 1024

    /// Copies a pasted or dropped file into the note's attachments, queues it for iCloud, and returns it.
    func addAttachment(to noteID: UUID, _ source: AttachmentSource) async -> NoteAttachment? {
        guard let root = rootURL, position[noteID] != nil else { return nil }
        let dir = root.appendingPathComponent(Self.attachmentsFolder).appendingPathComponent(noteID.uuidString)
        let taken = Set((attachments[noteID] ?? []).map { $0.name.lowercased() })
        let wanted: String
        switch source {
        case .file(let url): wanted = url.lastPathComponent
        case .data(_, let ext):
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyyMMdd-HHmmss"
            wanted = "Image-\(f.string(from: Date())).\(ext)"
        }
        let name = NotePaths.uniqueName(wanted, taken: taken)
        let dest = dir.appendingPathComponent(name)
        let ok = await Task.detached(priority: .userInitiated) { () -> Bool in
            let fm = FileManager.default
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            NoteStore.protect(dir)
            switch source {
            case .file(let url):
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
                guard size <= NoteStore.attachmentLimit else { return false }
                guard (try? fm.copyItem(at: url, to: dest)) != nil else { return false }
                NoteStore.protect(dest)
                return true
            case .data(let data, _):
                guard data.count <= NoteStore.attachmentLimit else { return false }
                guard (try? data.write(to: dest, options: .atomic)) != nil else { return false }
                NoteStore.protect(dest)
                return true
            }
        }.value
        guard ok, position[noteID] != nil else { return nil }
        let att = register(noteID: noteID, name: name, url: dest)
        sync?.attachmentChanged(att)
        return att
    }

    /// Markdown that shows an attachment: an image inline, any other file as a link.
    nonisolated static func markdown(for a: NoteAttachment) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "()")
        let path = "assets/" + (a.name.addingPercentEncoding(withAllowedCharacters: allowed) ?? a.name)
        let label = a.name.replacingOccurrences(of: "[", with: "(").replacingOccurrences(of: "]", with: ")")
        return a.isImage ? "![](\(path))" : "[\(label)](\(path))"
    }

    /// The attachment a markdown path such as `assets/Photo%202.png` refers to, matched by file name.
    func attachment(for noteID: UUID, path: String) -> NoteAttachment? {
        let decoded = path.removingPercentEncoding ?? path
        let name = (decoded as NSString).lastPathComponent
        return attachments[noteID]?.first { $0.name == name } ?? attachments[noteID]?.first { $0.name.lowercased() == name.lowercased() }
    }

    func applyRemoteAttachmentDelete(_ recordName: String) {
        guard let a = attachmentIndex[recordName] else { return }
        try? FileManager.default.removeItem(at: a.url)
        attachmentIndex[recordName] = nil
        lastAttachments.removeAll { $0.id == recordName }
        attachments[a.noteID]?.removeAll { $0.id == recordName }
    }

    // MARK: Scan

    private struct ScanResult {
        /// `note` is nil when the file is unchanged since the last scan (its body was not read).
        var files: [(path: String, note: Note?)] = []
        var folders: [String] = []
        var pinned: Set<String> = []
        var attachments: [NoteAttachment] = []
    }

    /// Debounced reload, used by the file watcher.
    func scheduleReload() {
        guard !reloadScheduled else { return }
        reloadScheduled = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard let self else { return }
            self.reloadScheduled = false
            self.reload()
        }
    }

    func reload(firstRun: Bool = false) {
        // An import writes thousands of files; it reloads once when it finishes.
        guard let root = rootURL, !importing else { return }
        var known: [String: Date] = [:]
        known.reserveCapacity(notes.count)
        for n in notes { known[n.path] = n.modified }
        let idSnapshot = ids
        Task.detached(priority: .utility) {
            let result = NoteStore.scan(root: root, known: known, ids: idSnapshot)
            await self.apply(result, firstRun: firstRun)
        }
    }

    /// Runs off the main actor. Reads and parses only files whose modification date changed.
    private nonisolated static func scan(root: URL, known: [String: Date], ids: [String: UUID]) -> ScanResult {
        let fm = FileManager.default
        var result = ScanResult()
        result.files.reserveCapacity(known.count + 8)
        let keys: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey]
        let keySet = Set(keys)
        let akeys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        let akeySet = Set(akeys)
        guard let en = fm.enumerator(at: root, includingPropertiesForKeys: keys, options: []) else { return result }
        let rootPath = root.path
        for case let url as URL in en {
            let name = url.lastPathComponent
            if name.hasPrefix(".") {
                if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { en.skipDescendants() }
                continue
            }
            let full = url.path
            guard full.count > rootPath.count + 1, full.hasPrefix(rootPath) else { continue }
            let rel = String(full.dropFirst(rootPath.count + 1))
            let rv = try? url.resourceValues(forKeys: keySet)
            if rv?.isDirectory == true {
                if rel == attachmentsFolder {
                    en.skipDescendants()
                    for dir in (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? [] {
                        guard let nid = UUID(uuidString: dir.lastPathComponent) else { continue }
                        for f in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: akeys)) ?? [] where !f.lastPathComponent.hasPrefix(".") {
                            let r = try? f.resourceValues(forKeys: akeySet)
                            result.attachments.append(NoteAttachment(id: attachmentRecordName(noteID: nid, name: f.lastPathComponent), noteID: nid,
                                                                     name: f.lastPathComponent, url: f, size: r?.fileSize ?? 0,
                                                                     modified: r?.contentModificationDate ?? Date()))
                        }
                    }
                    continue
                }
                if name.hasSuffix(".textbundle") { en.skipDescendants(); continue }
                result.folders.append(rel)
                continue
            }
            if name == metaFile {
                if let data = try? Data(contentsOf: url),
                   let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                   let p = obj["pinned"] as? [String] { result.pinned = Set(p) }
                continue
            }
            let ext = url.pathExtension.lowercased()
            guard ext == "md" || ext == "markdown" else { continue }
            let mtime = rv?.contentModificationDate ?? Date()
            if let k = known[rel], abs(k.timeIntervalSince(mtime)) < 1 {
                result.files.append((rel, nil))     // unchanged: skip reading and parsing
            } else if let body = try? String(contentsOf: url, encoding: .utf8) {
                // Parse (title, tags, search key) here, off the main thread.
                result.files.append((rel, Note(id: ids[rel] ?? UUID(), path: rel, body: body, modified: mtime)))
            }
        }
        result.attachments.sort { $0.id < $1.id }
        return result
    }

    private func apply(_ s: ScanResult, firstRun: Bool) {
        guard !importing, let root = rootURL else { return }   // a scan that started before an import is stale
        var newIDs: [String: UUID] = [:]
        newIDs.reserveCapacity(s.files.count)
        var out: [Note] = []
        out.reserveCapacity(s.files.count)
        var changed: [Note] = []
        var existing: [String: Note] = [:]
        existing.reserveCapacity(notes.count)
        for n in notes { existing[n.path] = n }
        let scannedPaths = Set(s.files.map(\.path))
        var movedOff = existing.filter { !scannedPaths.contains($0.key) }.map(\.value)
        var adopted = Set<UUID>()
        var seenIDs = Set<UUID>()
        for f in s.files {
            guard let fresh = f.note else {
                if let n = existing[f.path] {
                    if seenIDs.insert(n.id).inserted { out.append(n); newIDs[f.path] = n.id }
                }
                continue
            }
            // A file new to us must still exist: a local rename may have moved it after the scan read it.
            if existing[f.path] == nil && !FileManager.default.fileExists(atPath: root.appendingPathComponent(f.path).path) { continue }
            var id = ids[f.path] ?? fresh.id
            // A rename during the scan shows up as a new file. Keep the note's id so iCloud does not create another one.
            if ids[f.path] == nil, existing[f.path] == nil {
                let available = movedOff.filter { !adopted.contains($0.id) && !FileManager.default.fileExists(atPath: root.appendingPathComponent($0.path).path) }
                if let match = available.first(where: { movedIdentity[$0.id] == f.path }) {
                    id = match.id
                    adopted.insert(match.id)
                } else {
                    let sameBody = available.filter { $0.body == fresh.body }
                    if sameBody.count == 1, let match = sameBody.first {
                        id = match.id
                        adopted.insert(match.id)
                    } else {
                        let rest = Note.titleHeadingSplit(fresh.body).rest.trimmingCharacters(in: .whitespacesAndNewlines)
                        let sameRest = available.filter { note in
                            let old = Note.titleHeadingSplit(note.body).rest.trimmingCharacters(in: .whitespacesAndNewlines)
                            return !rest.isEmpty && old == rest && note.folder == fresh.folder && note.title != fresh.title
                        }
                        if sameRest.count == 1, let match = sameRest.first {
                            id = match.id
                            adopted.insert(match.id)
                        }
                    }
                }
            }
            if !seenIDs.insert(id).inserted { continue }
            newIDs[f.path] = id
            if let n = existing[f.path], pendingWrites[id] != nil || drafts[id] != nil { out.append(n); continue }
            if let n = existing[f.path], n.body == fresh.body { out.append(n); continue }
            let note = fresh.id == id ? fresh : Note(id: id, path: fresh.path, body: fresh.body, modified: fresh.modified)
            if let old = existing[f.path] {
                history.record(id, body: old.body, force: true)   // changed by another app
                externalRevision[id, default: 0] += 1
            }
            out.append(note)
            changed.append(note)
        }
        // Keep notes the scan missed because they were written after it started (or are still being typed).
        // Dropping one would also drop its ID, and it would come back as a new note (and a new CloudKit record).
        for (path, n) in existing where newIDs[path] == nil && !seenIDs.contains(n.id) &&
            (pendingWrites[n.id] != nil || drafts[n.id] != nil || FileManager.default.fileExists(atPath: root.appendingPathComponent(path).path)) {
            out.append(n); newIDs[path] = n.id; seenIDs.insert(n.id)
        }
        if ids != newIDs { ids = newIDs; saveIDs() }
        for id in movedIdentity.filter({ newIDs[$0.value] == $0.key }).map(\.key) { movedIdentity.removeValue(forKey: id) }
        if out != notes { notes = out; rebuildPositions(); scheduleDerived() }
        let fl = s.folders.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        if fl != folders { folders = fl }
        if s.pinned != pinned { pinned = s.pinned; scheduleDerived() }
        setAttachments(s.attachments)
        let initialLoad = !isLoaded
        if initialLoad {
            isLoaded = true
            history.pruneOrphans(keeping: Set(out.map(\.id)))
            // Match incoming records to the on-disk note IDs before CloudKit starts delivering changes.
            if CloudSync.isEntitled {
                sync = CloudSync(store: self)
            } else {
                syncStatus = "Local only: this build is not signed for iCloud"
            }
            dropBlankRepoCopies()
        }
        for n in changed { sync?.noteChanged(n, pinned: s.pinned.contains(n.path)) }
        if initialLoad {
            resyncAttachments()
            kanban.resync()
            mindmap.resync()
            sync?.fetch()
            kanban.scheduleReconcile()
            mindmap.scheduleReconcile()
        }
        refreshStockWelcome(in: out)
        if firstRun && !hasWelcome(in: out) && out.isEmpty && folders.isEmpty {
            if CloudSync.isEntitled { pendingWelcome = true } else { createWelcome() }
        }
    }

    private var pendingWelcome = false
    private static let welcomeID = UUID(uuidString: "DEAF0000-0000-4000-8000-000000000001")!

    /// After a fetch from iCloud. The guide is created only when iCloud has no notes at all, Trash included:
    /// someone signing in for the first time. Extra guide copies move to the Trash.
    func considerWelcome() {
        refreshStockWelcome(in: notes)
        collapseWelcomeGuides()
        guard pendingWelcome else { return }
        pendingWelcome = false
        guard !hasWelcome(in: notes), notes.isEmpty, folders.isEmpty, sync?.knowsRecords != true else { return }
        createWelcome()
    }

    private static let guideMarker = "<!-- device: "

    /// A copy of the device guide, as opposed to a note someone happened to title "Welcome to Dear".
    private static func isWelcomeGuide(_ note: Note) -> Bool {
        note.id == welcomeID || (note.title == "Welcome to Dear" && note.body.contains(guideMarker))
    }

    /// Keeps one guide. Every device keeps the same one, the fixed id first and otherwise the lowest id,
    /// so two devices cleaning up at once never trash each other's keeper. Matches `extraWelcomeGuides` on the web.
    func collapseWelcomeGuides() {
        let guides = notes.filter { !$0.isTrashed && !isEditing($0.id) && Self.isWelcomeGuide($0) }
        guard guides.count > 1,
              let keep = guides.first(where: { $0.id == Self.welcomeID }) ?? guides.min(by: { $0.id.uuidString < $1.id.uuidString }) else { return }
        for note in guides where note.id != keep.id { trash(note.id) }
    }

    func isWelcome(_ id: UUID) -> Bool {
        if id == Self.welcomeID { return true }
        return note(id)?.title == "Welcome to Dear"
    }

    /// Opens the guide, creating it when this library does not have one yet.
    @discardableResult
    func ensureWelcome() -> UUID? {
        if let existing = notes.first(where: { !$0.isTrashed && $0.id == Self.welcomeID })
            ?? notes.first(where: { !$0.isTrashed && $0.title == "Welcome to Dear" })
            ?? notes.first(where: { $0.id == Self.welcomeID || $0.title == "Welcome to Dear" }) {
            if Self.isStockWelcome(existing.body) { replaceBody(existing.id, with: WelcomeDoc.markdown) }
            return existing.id
        }
        createWelcome()
        return notes.contains(where: { $0.id == Self.welcomeID }) ? Self.welcomeID : nil
    }

    private func hasWelcome(in notes: [Note]) -> Bool {
        notes.contains { $0.id == Self.welcomeID || $0.title == "Welcome to Dear" }
    }

    private static let stockWelcome = """
    # Welcome to Dear

    Notes here are plain markdown files. They sync through your iCloud account and you can open them in any editor.

    - Use `#tags` anywhere, nested like `#work/ideas`
    - Folders in the sidebar are real folders
    - Pin a note from its context menu
    - Pick a theme in Settings

    - [ ] Import your Bear notes: in Bear choose File > Backup Notes, then use Import Bear Backup in Dear
    - [ ] Add the starter folders from the sidebar menu
    """

    private static func isStockWelcome(_ body: String) -> Bool {
        body.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            == stockWelcome.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Runs after every save, so the id and title rule a note out before its text is read.
    private func refreshStockWelcome(in notes: [Note]) {
        for note in notes where (note.id == Self.welcomeID || note.title == "Welcome to Dear") && Self.isStockWelcome(note.body) {
            replaceBody(note.id, with: WelcomeDoc.markdown)
        }
    }

    private func createWelcome() {
        guard !hasWelcome(in: notes), let root = rootURL else { return }
        let path = uniquePath(folder: "", base: "Welcome to Dear", excluding: nil)
        let note = Note(id: Self.welcomeID, path: path, body: WelcomeDoc.markdown, modified: Date())
        ids[path] = note.id
        saveIDs()
        append(note)
        writeNow(note, root: root)
        flush(note.id)
    }

    // MARK: Derived state

    private func rebuildPositions() {
        position.removeAll(keepingCapacity: true)
        takenPaths.removeAll(keepingCapacity: true)
        for (i, n) in notes.enumerated() {
            position[n.id] = i
            takenPaths.insert(n.path.lowercased())
        }
    }

    /// Coalesces any number of changes in one run-loop turn into a single rebuild.
    private func scheduleDerived() {
        guard !derivedScheduled else { return }
        derivedScheduled = true
        Task { @MainActor [weak self] in self?.rebuildDerived() }
    }

    private func rebuildDerived() {
        derivedScheduled = false
        // Decorate once so the sort comparator does no hashing.
        var keyed = notes.map { (note: $0, pin: pinned.contains($0.path)) }
        keyed.sort { $0.pin != $1.pin ? $0.pin : $0.note.modified > $1.note.modified }
        let newOrdered = keyed.map(\.note)
        if abs(newOrdered.count - ordered.count) > 50 { listGeneration += 1 }
        let reordered = newOrdered != ordered
        if reordered { ordered = newOrdered }

        var c = SidebarCounts()
        var tagCounts: [String: Int] = [:]
        var folderExact: [String: Int] = [:]
        var titles: [String: UUID] = [:]
        var links: [String: [UUID]] = [:]
        var general: Set<UUID> = []
        var found = BoardFolders()
        var mapFolders: Set<String> = []
        let owned = integrationFolders
        var ownedFolders: [String: Bool] = [:]   // notes share few folders, so each folder is checked once
        for k in keyed {
            let n = k.note
            if n.isTrashed { c.trash += 1; continue }
            if titles[n.titleKey] == nil { titles[n.titleKey] = n.id }
            for l in n.wikiLinks { links[l, default: []].append(n.id) }
            let f = n.folder
            if !f.isEmpty { folderExact[f, default: 0] += 1 }
            if n.holdsBoard {
                let body = currentBody(n.id)
                if kanban.isBoard(n, body: body) {
                    found.kanbanNotes.insert(n.id)
                    var p = Substring(f)
                    while true {
                        found.kanban.insert(String(p))
                        guard let r = p.lastIndex(of: "/") else { break }
                        p = p[..<r]
                    }
                }
                if mindmap.isMap(n, body: body) { mapFolders.insert(MindMap.topFolder(f)) }
                continue   // a board never shows in the general lists
            }
            if ownedFolders[f] == nil { ownedFolders[f] = NotePaths.isIntegrationFolder(f, owned: owned) }
            if ownedFolders[f] == true { continue }
            general.insert(n.id)
            c.all += 1
            if k.pin { c.pinned += 1 }
            if n.tags.isEmpty { c.untagged += 1 } else { for t in n.tags { tagCounts[t, default: 0] += 1 } }
            if n.hasOpenTodo { c.todo += 1 }
        }
        let listed = general != generalIDs
        if listed { generalIDs = general }
        if reordered || listed { SpotlightIndex.update(newOrdered.filter { general.contains($0.id) }) }
        for top in mapFolders { found.maps[top] = MindMap.firstMapName(in: top, store: self) }
        if found != boards { boards = found }
        for (f, k) in folderExact {
            var p = Substring(f)
            while true {
                c.folders[String(p), default: 0] += k
                guard let r = p.lastIndex(of: "/") else { break }
                p = p[..<r]
            }
        }
        c.tags = tagCounts.map { TagCount(tag: $0.key, count: $0.value) }
            .sorted { $0.tag.localizedStandardCompare($1.tag) == .orderedAscending }
        if c != counts { counts = c }
        titleIndex = titles
        if links != backlinks { backlinks = links }
        #if os(macOS)
        if isLoaded && Self.demoLibrary == nil { titlesIndex.schedule(titlesIndexSources()) }
        #endif
    }

    #if os(macOS)
    /// A snapshot for the titles index. Kinds are worked out off the main thread.
    func titlesIndexSources() -> @Sendable () -> [TitlesIndex.Source] {
        let snapshot = notes
        return {
            snapshot.map { TitlesIndex.Source(id: $0.id, path: $0.path, title: $0.title, folder: $0.folder,
                                              kind: CloudSchema.kind(path: $0.path, body: $0.body), modified: $0.modified) }
        }
    }
    #endif

    // MARK: Wiki links and quick open

    /// The note a `[[Title]]` link points to.
    func resolve(_ title: String) -> UUID? { titleIndex[WikiLink.key(title)] }

    /// Notes linking to this one, newest first.
    func linking(to id: UUID) -> [Note] {
        guard let n = note(id) else { return [] }
        return (backlinks[n.titleKey] ?? []).filter { $0 != id }.compactMap(note)
    }

    /// A note of the user's own, outside the Trash, that no integration owns.
    func isGeneral(_ n: Note) -> Bool { !n.isTrashed && !NotePaths.isIntegrationOwned(n, owned: integrationFolders) }

    /// Notes whose titles match `query`: prefix first, then word starts, then anywhere, then letters in order.
    /// Integration notes stay on their own pages.
    func titleMatches(_ query: String, limit: Int = 50) -> [Note] {
        let q = WikiLink.key(query)
        let general = generalIDs
        guard !q.isEmpty else { return Array(ordered.lazy.filter { general.contains($0.id) }.prefix(limit)) }
        var scored: [(score: Int, index: Int, note: Note)] = []
        for (i, n) in ordered.enumerated() where general.contains(n.id) {
            if let s = Self.matchScore(n.titleKey, q) { scored.append((s, i, n)) }
        }
        scored.sort { $0.score != $1.score ? $0.score < $1.score : $0.index < $1.index }
        return scored.prefix(limit).map(\.note)
    }

    /// Lower is better; nil when the letters of `q` don't appear in order in `key`.
    nonisolated static func matchScore(_ key: String, _ q: String) -> Int? {
        if key == q { return 0 }
        if key.hasPrefix(q) { return 1 }
        if key.contains(" " + q) || key.contains("-" + q) { return 2 }
        if key.contains(q) { return 3 }
        var it = key.makeIterator()
        for ch in q where ch != " " {
            var found = false
            while let k = it.next() { if k == ch { found = true; break } }
            if !found { return nil }
        }
        return 4
    }

    /// Recently opened notes, most recent first. Integration notes never show in a recent list.
    func recentlyOpened(limit: Int = 20) -> [Note] {
        opened.sorted { $0.value > $1.value }.lazy.compactMap { self.note($0.key) }.filter(isGeneral).prefix(limit).map { $0 }
    }

    // MARK: Lookup

    func note(_ id: UUID) -> Note? { position[id].map { notes[$0] } }

    /// Latest text for a note, including unsaved typing.
    func currentBody(_ id: UUID) -> String { drafts[id] ?? note(id)?.body ?? "" }

    func isPinned(_ n: Note) -> Bool { pinned.contains(n.path) }

    // MARK: Mutations

    @discardableResult
    func create(in folder: String, body: String = "") -> UUID? {
        guard let root = rootURL else { return nil }
        let path = uniquePath(folder: folder, base: "Untitled", excluding: nil)
        let note = Note(path: path, body: body, modified: Date())
        ids[path] = note.id
        saveIDs()
        append(note)
        writeNow(note, root: root)
        return note.id
    }

    /// Creates a note whose file is named after its first line right away (integrations create many at once).
    @discardableResult
    func createNamed(in folder: String, body: String, name: String? = nil, id explicit: UUID? = nil) -> UUID? {
        guard let root = rootURL else { return nil }
        if let explicit, note(explicit) != nil { return explicit }
        var note = Note(id: explicit ?? UUID(), path: "", body: body, modified: Date())
        let cleaned = name.map(Self.sanitize)
        let base = if let cleaned, cleaned != "Untitled" { cleaned } else { Self.sanitize(note.title) }
        note.path = uniquePath(folder: folder, base: base, excluding: nil)
        ids[note.path] = note.id
        saveIDs()
        append(note)
        writeNow(note, root: root)
        return note.id
    }

    /// Leaving a note: save it and keep its final text as a version.
    func snapshot(_ id: UUID) {
        flush(id)
        if edited.remove(id) != nil { history.record(id, body: currentBody(id), force: true) }
    }

    /// Puts an earlier version back. The text being replaced is kept as a version first.
    func restoreVersion(_ id: UUID, text: String) {
        flush(id)
        history.record(id, body: currentBody(id), force: true)
        replaceBody(id, with: text)
    }

    /// True while the user has unsaved typing in the note.
    func isEditing(_ id: UUID) -> Bool { drafts[id] != nil || pendingWrites[id] != nil }

    /// Replaces a note's text from an integration (not the editor): renames it to match its title, reloads the open
    /// editor, and syncs it. Skipped while the user is typing in it; the next integration sync reconciles.
    func replaceBody(_ id: UUID, with body: String) {
        guard let root = rootURL, let i = position[id], !isEditing(id) else { return }
        var n = notes[i]
        guard n.body != body else { return }
        history.record(id, body: n.body, force: true)
        n.body = body
        n.modified = Date()
        let desired = desiredPath(for: n)
        if desired != n.path { move(&n, to: desired, root: root) }
        notes[i] = n
        externalRevision[id, default: 0] += 1
        scheduleDerived()
        writeNow(n, root: root)
    }

    /// Per keystroke: O(1), no observed state changes. The text is committed when typing pauses.
    func update(_ id: UUID, body: String) {
        guard position[id] != nil else { return }
        // The first heading is the title. Deleting it in the note must not rename the file or mint another note.
        let body = Note.keepingTitleHeading(previous: currentBody(id), edited: body)
        drafts[id] = body
        pendingWrites[id]?.cancel()
        pendingWrites[id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.flush(id)
        }
    }

    /// Renames a note. The first line and the file name both follow the new title.
    func rename(_ id: UUID, to raw: String) {
        let name = raw.replacingOccurrences(of: "[\r\n]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, position[id] != nil else { return }
        let body = Note.replacingTitle(currentBody(id), with: name)
        guard body != currentBody(id) else { return }
        drafts[id] = body
        flush(id)
        externalRevision[id, default: 0] += 1
    }

    /// Adds text on its own line at the end of a note, keeping any unsaved typing, and reloads the open editor.
    @discardableResult
    func appendText(_ id: UUID, _ text: String) -> Bool {
        guard position[id] != nil else { return false }
        drafts[id] = DearLink.appending(text, to: currentBody(id))
        flush(id)
        externalRevision[id, default: 0] += 1
        return true
    }

    func flush(_ id: UUID) {
        pendingWrites[id]?.cancel()
        pendingWrites[id] = nil
        guard let root = rootURL, let i = position[id] else { drafts[id] = nil; return }
        var note = notes[i]
        var dirty = false
        if let d = drafts.removeValue(forKey: id), d != note.body {
            // The text before the first edit is always kept; after that, at most one version per few minutes.
            if edited.insert(id).inserted { history.record(id, body: note.body, force: true) }
            note.body = d
            note.modified = Date()
            dirty = true
            history.record(id, body: d)
        }
        let desired = desiredPath(for: note)
        if desired != note.path { move(&note, to: desired, root: root); dirty = true }
        guard dirty else { return }
        notes[i] = note
        scheduleDerived()
        writeNow(note, root: root)
    }

    func flushAll() {
        for id in Array(Set(pendingWrites.keys).union(drafts.keys)) { flush(id) }
        for id in edited { history.record(id, body: currentBody(id), force: true) }
        edited.removeAll()
        flushIDs()
        kanban.write()
        mindmap.write()
        sync?.persistNow(wait: true)
    }

    func flushIDs() {
        if idsSaveScheduled { idsSaveScheduled = false; writeIDs() }
    }

    private func append(_ note: Note) {
        position[note.id] = notes.count
        takenPaths.insert(note.path.lowercased())
        notes.append(note)
        scheduleDerived()
    }

    /// Local files only (sync is CloudKit), so no NSFileCoordinator round-trip per write.
    private func writeNow(_ note: Note, root: URL, notify: Bool = true) {
        let url = root.appendingPathComponent(note.path)
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        Self.protect(url.deletingLastPathComponent())
        try? Data(note.body.utf8).write(to: url, options: .atomic)
        try? fm.setAttributes([.modificationDate: note.modified], ofItemAtPath: url.path)
        Self.protect(url)
        if notify { sync?.noteChanged(note, pinned: pinned.contains(note.path)) }
    }

    private func move(_ note: inout Note, to newPath: String, root: URL) {
        let old = root.appendingPathComponent(note.path)
        let new = root.appendingPathComponent(newPath)
        let fm = FileManager.default
        try? fm.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
        Self.protect(new.deletingLastPathComponent())
        guard (try? fm.moveItem(at: old, to: new)) != nil else { return }
        Self.protect(new)
        if pinned.contains(note.path) { pinned.remove(note.path); pinned.insert(newPath); saveMeta() }
        ids[note.path] = nil
        ids[newPath] = note.id
        takenPaths.remove(note.path.lowercased())
        takenPaths.insert(newPath.lowercased())
        saveIDs()
        note.path = newPath
        movedIdentity[note.id] = newPath
    }

    /// Filename follows the first line. Trash and folder are preserved.
    private func desiredPath(for note: Note) -> String {
        let current = ((note.path as NSString).lastPathComponent as NSString).deletingPathExtension
        let base = Self.sanitize(note.title)
        // "Name 2" is a deduplicated "Name": leave it alone
        let stripped = current.replacingOccurrences(of: " \\d+$", with: "", options: .regularExpression)
        if stripped == base || current == base { return note.path }
        return uniquePath(folder: note.folder, base: base, excluding: note.id)
    }

    /// A folder the user typed. Slashes become dashes. Integration names are refused.
    nonisolated static func folderName(_ name: String) -> String? { NotePaths.folderName(name) }

    /// An integration's folder name. Folders synced before a name was reserved are dropped instead of failing the list.
    nonisolated static func isReservedFolder(_ name: String) -> Bool { NotePaths.isReservedFolder(name) }

    private static func sanitize(_ title: String) -> String { NotePaths.fileBase(title) }

    /// O(1) per candidate using the maintained path set (was O(n) per call).
    private func uniquePath(folder: String, base: String, excluding: UUID?) -> String {
        let own = excluding.flatMap { note($0)?.path.lowercased() }
        func path(_ name: String) -> String { folder.isEmpty ? "\(name).md" : "\(folder)/\(name).md" }
        func taken(_ p: String) -> Bool { let l = p.lowercased(); return l != own && takenPaths.contains(l) }
        var candidate = path(base)
        var n = 2
        while taken(candidate) { candidate = path("\(base) \(n)"); n += 1 }
        return candidate
    }

    func moveNote(_ id: UUID, toFolder folder: String) {
        guard let root = rootURL, position[id] != nil else { return }
        flush(id)
        guard let i = position[id] else { return }
        var note = notes[i]
        guard note.folder != folder else { return }
        let name = ((note.path as NSString).lastPathComponent as NSString).deletingPathExtension
        let target = uniquePath(folder: folder, base: name, excluding: id)
        move(&note, to: target, root: root)
        notes[i] = note
        scheduleDerived()
        sync?.noteChanged(note, pinned: pinned.contains(note.path))
    }

    func trash(_ id: UUID) {
        if note(id)?.isTrashed == true { return }
        moveNote(id, toFolder: Note.trashFolder)
        onTrash?(id)
    }

    /// Moves the notes to the Trash. Notes that are already there are deleted permanently.
    func deleteNotes(_ ids: some Sequence<UUID>) {
        let targets = ids.compactMap { note($0) }
        guard !targets.isEmpty else { return }
        if targets.allSatisfy(\.isTrashed) {
            for note in targets { deleteForever(note.id) }
        } else {
            for note in targets where !note.isTrashed { trash(note.id) }
        }
    }

    /// A map closed from its tabs goes back to the folder it came from, so its tab returns.
    func restore(_ id: UUID) {
        let body = currentBody(id)
        if let note = note(id), mindmap.isMap(note, body: body), let home = MindMap.parse(body)?.home, !home.isEmpty {
            moveNote(id, toFolder: home)
            if let reopened = MindMap.reopened(body) { replaceBody(id, with: reopened) }
        } else {
            moveNote(id, toFolder: "")
        }
        onRestore?(id)
    }

    func deleteForever(_ id: UUID, remote: Bool = true) {
        guard let root = rootURL, let i = position[id] else { return }
        if remote { sync?.noteDeleted(id) }
        if kanban.isBoard(notes[i], body: currentBody(id)) { kanban.boardDeleted(id, remote: !remote) }
        if mindmap.isMap(notes[i], body: currentBody(id)) { mindmap.boardDeleted(id, remote: !remote) }
        if let atts = attachments[id] {
            for a in atts { if remote { sync?.attachmentDeleted(a.id) }; attachmentIndex[a.id] = nil }
            lastAttachments.removeAll { $0.noteID == id }
            attachments[id] = nil
            try? FileManager.default.removeItem(at: root.appendingPathComponent(Self.attachmentsFolder).appendingPathComponent(id.uuidString))
        }
        pendingWrites[id]?.cancel(); pendingWrites[id] = nil
        drafts[id] = nil
        let path = notes[i].path
        try? FileManager.default.removeItem(at: root.appendingPathComponent(path))
        ids[path] = nil
        pinned.remove(path)
        notes.remove(at: i)
        rebuildPositions()
        scheduleDerived()
        saveIDs()
        saveMeta()
    }

    func emptyTrash() {
        let trashed = notes.filter(\.isTrashed).map(\.id)
        for id in trashed { deleteForever(id) }
    }

    func togglePin(_ id: UUID) {
        guard let n = note(id) else { return }
        if pinned.contains(n.path) { pinned.remove(n.path) } else { pinned.insert(n.path) }
        saveMeta()
        scheduleDerived()
        sync?.noteChanged(n, pinned: pinned.contains(n.path))
    }

    private func saveMeta() {
        guard let root = rootURL else { return }
        let obj: [String: Any] = ["pinned": pinned.sorted()]
        if let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]) {
            let url = root.appendingPathComponent(Self.metaFile)
            try? data.write(to: url, options: .atomic)
            Self.protect(url)
        }
    }

    // MARK: Remote changes (from CloudKit)

    /// A note from iCloud. `base` is the hash of the text both sides last agreed on; with it, a change on both
    /// sides keeps both versions (one as a conflict copy) instead of dropping one.
    func applyRemote(id: UUID, path: String, body: String, modified: Date, pinned want: Bool, base: String? = nil) {
        guard let root = rootURL else { return }
        let dirRaw = (path as NSString).deletingLastPathComponent
        let dir = dirRaw == "." ? "" : dirRaw
        let baseName = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        guard let i = position[id] else {
            // An empty note already occupies this file. Another record with the same text is the duplicate
            // that showed up again after Trash, so drop that record instead of writing "Untitled 2".
            if Self.isEmpty(body), let occupied = notes.first(where: { $0.path == path }), Self.isEmpty(occupied.body) {
                sync?.noteDeleted(id)
                return
            }
            // Another client created the same GitHub or GitLab repository before this record arrived.
            if let existing = sameRepository(id: id, body: body) {
                let local = currentBody(existing.id)
                let incomingBlank = RepoSources.repoCardIsBlank(body)
                let localBlank = RepoSources.repoCardIsBlank(local)
                let incomingOlder = modified < existing.modified || (modified == existing.modified && id.uuidString < existing.id.uuidString)
                let keepIncoming = (!incomingBlank && localBlank) || (incomingBlank && localBlank && incomingOlder)
                if keepIncoming {
                    if drafts[existing.id] == nil && pendingWrites[existing.id] == nil {
                        deleteForever(existing.id, remote: true)
                    } else {
                        return
                    }
                } else if incomingBlank || localBlank {
                    sync?.noteDeleted(id)
                    return
                }
            }
            // The note is already here under another id (this device renamed it while another client still had the old record).
            if let twin = twinNote(id: id, path: path, body: body) {
                if modified > twin.modified {
                    adoptRemote(twin.id, path: path, folder: dir, base: baseName, body: body, modified: modified, pinned: want)
                }
                return
            }
            let target = uniquePath(folder: dir, base: baseName, excluding: nil)
            let n = Note(id: id, path: target, body: body, modified: modified)
            ids[target] = id
            saveIDs()
            append(n)
            writeNow(n, root: root, notify: false)
            setPinned(target, want)
            sync?.markSynced(n, pinned: want)
            return
        }
        let local = currentBody(id)
        if let merged = Kanban.mergeBodies(local, body) {
            if drafts[id] != nil {
                drafts[id] = merged
            } else if notes[i].body != merged {
                var n = notes[i]
                if n.body != merged {
                    history.record(id, body: n.body, force: true)
                    n.body = merged
                    externalRevision[id, default: 0] += 1
                }
                n.modified = max(n.modified, modified)
                notes[i] = n
                writeNow(n, root: root, notify: false)
                scheduleDerived()
            }
            if drafts[id] == nil {
                if merged != body { sync?.noteChanged(notes[i], pinned: want) }
                else { sync?.markSynced(notes[i], pinned: want) }
            }
            setPinned(notes[i].path, want)
            kanban.scheduleReconcile()
            return
        }
        let editing = isEditing(id)
        let decision = Conflict.decide(local: local, localModified: notes[i].modified, editing: editing,
                                       remote: body, remoteModified: modified, base: base)
        switch decision {
        case .legacy:
            if editing { return }   // user is typing; their upload reconciles
            adoptRemote(id, path: path, folder: dir, base: baseName, body: body, modified: modified, pinned: want)
        case .adoptRemote:
            adoptRemote(id, path: path, folder: dir, base: baseName, body: body, modified: modified, pinned: want)
        case .keepLocal:
            keepLocal(id)
        case .keepLocalCopyRemote:
            createNamed(in: notes[i].folder, body: Conflict.copyBody(body))
            keepLocal(id)
        case .adoptRemoteCopyLocal:
            createNamed(in: notes[i].folder, body: Conflict.copyBody(local))
            adoptRemote(id, path: path, folder: dir, base: baseName, body: body, modified: modified, pinned: want)
        }
    }

    /// An untouched copy of a repository this device already has. A card with writing is kept.
    private func sameRepository(id: UUID, body: String) -> Note? {
        let key = RepoSources.repoIdentity(body)
        guard !key.isEmpty else { return nil }
        return notes.first { note in
            guard note.id != id else { return false }
            let local = currentBody(note.id)
            guard RepoSources.repoIdentity(local) == key else { return false }
            return RepoSources.repoCardIsBlank(body) || RepoSources.repoCardIsBlank(local)
        }
    }

    /// Removes extra untouched copies of a repository and deletes those iCloud records so another client does not bring them back.
    func collapseDuplicateRepositories() { dropBlankRepoCopies() }

    private func dropBlankRepoCopies() {
        var groups: [String: [Note]] = [:]
        for note in notes where !note.isTrashed {
            let body = currentBody(note.id)
            let key = RepoSources.repoIdentity(body)
            if !key.isEmpty { groups[key, default: []].append(note) }
        }
        var drop: [UUID] = []
        for group in groups.values where group.count > 1 {
            let blanks = group.filter { RepoSources.repoCardIsBlank(currentBody($0.id)) && drafts[$0.id] == nil && pendingWrites[$0.id] == nil }
            guard !blanks.isEmpty else { continue }
            let written = group.contains { !RepoSources.repoCardIsBlank(currentBody($0.id)) }
            let keeper = written ? nil : blanks.min { a, b in
                if a.modified != b.modified { return a.modified < b.modified }
                return a.id.uuidString < b.id.uuidString
            }?.id
            for note in blanks where note.id != keeper { drop.append(note.id) }
        }
        for id in drop { deleteForever(id, remote: true) }
    }

    /// A cloud record for a note already stored here under a different id.
    private func twinNote(id: UUID, path: String, body: String) -> Note? {
        let dirRaw = (path as NSString).deletingLastPathComponent
        let folder = dirRaw == "." ? "" : dirRaw
        let rest = Note.titleHeadingSplit(body).rest.trimmingCharacters(in: .whitespacesAndNewlines)
        let incoming = Note(id: id, path: path, body: body, modified: Date())
        return notes.first { note in
            guard note.id != id else { return false }
            if note.path.compare(path, options: [.caseInsensitive]) == .orderedSame { return true }
            let old = Note.titleHeadingSplit(note.body).rest.trimmingCharacters(in: .whitespacesAndNewlines)
            return !rest.isEmpty && old == rest && note.folder == folder && note.title != incoming.title
        }
    }

    private func adoptRemote(_ id: UUID, path: String, folder: String, base: String, body: String, modified: Date, pinned want: Bool) {
        guard let root = rootURL, let i = position[id] else { return }
        // Only reached while typing when the typed text already matches (or never changed from) the agreed text.
        pendingWrites[id]?.cancel(); pendingWrites[id] = nil
        drafts[id] = nil
        var n = notes[i]
        if n.path != path { move(&n, to: uniquePath(folder: folder, base: base, excluding: id), root: root) }
        if n.body != body {
            history.record(id, body: n.body, force: true)
            n.body = body
            externalRevision[id, default: 0] += 1
        }
        n.modified = modified
        notes[i] = n
        scheduleDerived()
        writeNow(n, root: root, notify: false)
        setPinned(n.path, want)
        sync?.markSynced(n, pinned: want)
    }

    /// The server's text is the agreed one (or a conflict was just resolved): keep this device's version as it is,
    /// folder included, and send it. Without a record of the agreed path, following a remote move could undo a move
    /// made here, so the safe choice is to keep everything local.
    private func keepLocal(_ id: UUID) {
        guard let n = note(id), !isEditing(id) else { return }   // typing: the next save sends it
        sync?.noteChanged(n, pinned: pinned.contains(n.path))
    }

    func applyRemoteDelete(_ id: UUID) { deleteForever(id, remote: false) }

    private func setPinned(_ path: String, _ want: Bool) {
        if want == pinned.contains(path) { return }
        if want { pinned.insert(path) } else { pinned.remove(path) }
        saveMeta()
        scheduleDerived()
    }

    func createFolder(_ name: String, seed: String? = nil) {
        guard let root = rootURL, let clean = Self.folderName(name) else { return }
        let folder = root.appendingPathComponent(clean)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        Self.protect(folder)
        if let seed, !notes.contains(where: { $0.folder == clean }) { create(in: clean, body: seed) }
        reload()
    }

    /// Creates directories for folders named on another device. Existing directories stay.
    func materializeFolders(_ names: [String]) {
        guard let root = rootURL else { return }
        let fm = FileManager.default
        var created = false
        for name in names {
            guard let clean = Self.folderName(name) else { continue }
            let url = root.appendingPathComponent(clean, isDirectory: true)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue { continue }
            if (try? fm.createDirectory(at: url, withIntermediateDirectories: true)) != nil { Self.protect(url); created = true }
        }
        if created { reload() }
    }

    func addStarterFolders() {
        for f in Self.starterFolders where !folders.contains(f.name) { createFolder(f.name, seed: f.seed) }
    }

    // MARK: Organization

    private static var openedURL: URL { supportDir.appendingPathComponent("opened.json") }

    private func loadOpened() {
        guard let d = try? Data(contentsOf: Self.openedURL), let m = try? JSONDecoder().decode([String: Date].self, from: d) else { return }
        opened = Dictionary(uniqueKeysWithValues: m.compactMap { k, v in UUID(uuidString: k).map { ($0, v) } })
    }

    func markOpened(_ id: UUID) {
        opened[id] = Date()
        guard !openedSaveScheduled else { return }
        openedSaveScheduled = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self else { return }
            self.openedSaveScheduled = false
            let m = Dictionary(uniqueKeysWithValues: self.opened.map { ($0.key.uuidString, $0.value) })
            if let d = try? JSONEncoder().encode(m) {
                try? d.write(to: Self.openedURL, options: .atomic)
                Self.protect(Self.openedURL)
            }
        }
    }

    /// Last time the note was opened here, or edited anywhere, whichever is later.
    func lastRead(_ n: Note) -> Date { max(n.modified, opened[n.id] ?? .distantPast) }

    static let archiveFolder = "Archive"

    struct OrganizeResult: Equatable {
        var emptied = 0
        var archived = 0
        var summary: String {
            if emptied == 0 && archived == 0 { return "Nothing to organize." }
            var parts: [String] = []
            if emptied > 0 { parts.append("moved \(emptied) empty \(emptied == 1 ? "note" : "notes") to the Trash") }
            if archived > 0 { parts.append("archived \(archived) \(archived == 1 ? "note" : "notes")") }
            let s = parts.joined(separator: " and ")
            return s.prefix(1).uppercased() + s.dropFirst() + "."
        }
    }

    /// A note with nothing in it but whitespace and heading marks.
    static func isEmpty(_ body: String) -> Bool {
        body.unicodeScalars.allSatisfy { CharacterSet.whitespacesAndNewlines.contains($0) || $0 == "#" }
    }

    /// Moves empty notes to the Trash and, if `archiveAfterMonths` is set, notes not read in that long into
    /// Archive (keeping their folder under it). Pinned notes, notes edited in the last 10 minutes, notes being
    /// typed in, and notes in `skipFolders` (integration folders) are left alone.
    @discardableResult
    func organize(cleanEmpty: Bool, archiveAfterMonths: Int?, skipFolders: Set<String>) -> OrganizeResult {
        var r = OrganizeResult()
        let now = Date()
        let cutoff = archiveAfterMonths.flatMap { Calendar.current.date(byAdding: .month, value: -$0, to: now) }
        let archive = Self.archiveFolder
        func skipped(_ n: Note) -> Bool {
            if n.isTrashed || pinned.contains(n.path) || isEditing(n.id) || now.timeIntervalSince(n.modified) < 600 { return true }
            let f = n.folder
            return skipFolders.contains { f == $0 || f.hasPrefix($0 + "/") }
        }
        for n in notes where !skipped(n) {
            if cleanEmpty && Self.isEmpty(currentBody(n.id)) {
                trash(n.id)
                r.emptied += 1
            } else if let cutoff, lastRead(n) < cutoff, n.folder != archive, !n.folder.hasPrefix(archive + "/") {
                moveNote(n.id, toFolder: n.folder.isEmpty ? archive : "\(archive)/\(n.folder)")
                r.archived += 1
            }
        }
        return r
    }

    // MARK: Import (Bear backups, Markdown folders and ZIPs from Obsidian, Notion, and others, Evernote .enex)

    /// Imports a folder, a ZIP or .bear2bk archive, a Markdown file, or an Evernote export, in one batch.
    /// Paprika exports are counted in `recipes`; `importRecipes` reads them.
    func importFrom(_ source: URL) async throws -> ImportResult {
        importing = true
        defer { importing = false; reload() }
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let isDir = (try? source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        // Read and parse off the main thread (Note parsing included).
        let parsed: (items: [ImportItem], notes: [Note], result: ImportResult) = try await Task.detached(priority: .userInitiated) {
            let r = isDir ? BearImport.readFolder(source) : try BearImport.readFile(source)
            let parsedNotes = r.items.map { Note(path: "", body: $0.body, modified: $0.modified) }
            return (r.items, parsedNotes, r.result)
        }.value
        var result = parsed.result
        let r = await commitImport(parsed.items, parsed.notes)
        result.imported = r.imported
        result.duplicates = r.duplicates
        result.updated = r.updated
        result.attachmentsAdded = r.attachmentsAdded
        RecipeFormat.log.info("Import: \(r.imported) added, \(r.duplicates) already present, \(result.recipes) Paprika exports left for the Recipes board")
        return result
    }

    /// The Recipes board's Import from Paprika, into `folder`. `_recipes.md` matches each recipe to its note, so importing the
    /// same export again rewrites changed recipes and skips the rest instead of adding copies.
    func importRecipes(from source: URL, folder: String) async throws -> ImportResult {
        importing = true
        defer { importing = false; reload() }
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let parsed: (items: [ImportItem], notes: [Note]) = try await Task.detached(priority: .userInitiated) {
            let items = try BearImport.readRecipes(source, folder: folder)
            return (items, items.map { Note(path: "", body: $0.body, modified: $0.modified) })
        }.value
        let entries = RecipeLibrary.migrate(self, folder: folder)
        var known: [String: (id: UUID, hash: String)] = [:]
        for entry in entries where note(entry.note).map({ !$0.isTrashed }) == true { known[entry.uid] = (entry.note, entry.hash) }
        let r = await commitImport(parsed.items, parsed.notes, recipes: known)
        var byUid = Dictionary(entries.map { ($0.uid, $0) }, uniquingKeysWith: { _, last in last })
        for (uid, found) in r.recipes {
            let old = byUid[uid]
            let same = old?.note == found.id && old?.hash == found.hash
            byUid[uid] = RecipeFormat.StoreEntry(uid: uid, hash: found.hash, note: found.id, checked: same ? old?.checked ?? false : false)
        }
        RecipeLibrary.saveStore(Array(byUid.values), in: self, folder: folder)
        var result = ImportResult()
        result.imported = r.imported
        result.duplicates = r.duplicates
        result.updated = r.updated
        result.attachmentsAdded = r.attachmentsAdded
        RecipeFormat.log.info("Paprika import: \(r.imported) added, \(r.updated) updated, \(r.duplicates) already present")
        return result
    }

    /// `recipes` maps each Paprika uid already imported to its note and hash: a changed hash rewrites the note, the same hash
    /// leaves it alone. The map comes back with the notes this import added or rewrote.
    private func commitImport(_ items: [ImportItem], _ parsed: [Note], recipes known: [String: (id: UUID, hash: String)] = [:]) async
        -> (imported: Int, duplicates: Int, updated: Int, attachmentsAdded: Int, recipes: [String: (id: UUID, hash: String)]) {
        guard let root = rootURL else { return (0, 0, 0, 0, known) }
        var taken = takenPaths
        // existing notes by exact text: a re-import matches them one-to-one instead of duplicating
        var existingByBody: [String: [(id: UUID, modified: Date)]] = [:]
        for n in notes { existingByBody[n.body, default: []].append((n.id, n.modified)) }
        var byRecipe = known
        var newNotes: [Note] = []
        newNotes.reserveCapacity(items.count)
        var dupes = 0
        var updated = 0
        var attachWork: [(UUID, [ImportAttachment])] = []
        for (it, parsedNote) in zip(items, parsed) {
            if let recipe = it.recipe, let known = byRecipe[recipe.uid] {
                if known.hash == recipe.hash {
                    dupes += 1
                } else {
                    replaceBody(known.id, with: it.body)
                    byRecipe[recipe.uid] = (known.id, recipe.hash)
                    updated += 1
                }
                if !it.attachments.isEmpty { attachWork.append((known.id, it.attachments)) }
                continue
            }
            if var matches = existingByBody[it.body], !matches.isEmpty {
                // Identical bodies (e.g. "# Title" + one image) are told apart by their imported modified date,
                // so each note's attachments go back to the same note on every re-import.
                let k = matches.indices.min { abs(matches[$0].modified.timeIntervalSince(it.modified)) < abs(matches[$1].modified.timeIntervalSince(it.modified)) }!
                let m = matches.remove(at: k).id
                existingByBody[it.body] = matches
                if let recipe = it.recipe { byRecipe[recipe.uid] = (m, recipe.hash) }
                dupes += 1
                if !it.attachments.isEmpty { attachWork.append((m, it.attachments)) }
                continue
            }
            var note = parsedNote
            let folder = it.trashed ? Note.trashFolder : (it.archived ? "Archive" : it.folder)
            let base = Self.sanitize(note.title)
            func path(_ name: String) -> String { folder.isEmpty ? "\(name).md" : "\(folder)/\(name).md" }
            var candidate = path(base)
            var n = 2
            while taken.contains(candidate.lowercased()) { candidate = path("\(base) \(n)"); n += 1 }
            taken.insert(candidate.lowercased())
            note.path = candidate
            ids[candidate] = note.id
            if it.pinned && !it.trashed { pinned.insert(candidate) }
            newNotes.append(note)
            if let recipe = it.recipe { byRecipe[recipe.uid] = (note.id, recipe.hash) }
            if !it.attachments.isEmpty { attachWork.append((note.id, it.attachments)) }
        }
        if !newNotes.isEmpty {
            notes.append(contentsOf: newNotes)
            rebuildPositions()
            scheduleDerived()
            saveIDs()
            saveMeta()
        }
        let toWrite = newNotes
        let work = attachWork
        let added: Int = await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            for n in toWrite {
                let url = root.appendingPathComponent(n.path)
                try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                NoteStore.protect(url.deletingLastPathComponent())
                try? Data(n.body.utf8).write(to: url, options: .atomic)
                try? fm.setAttributes([.modificationDate: n.modified], ofItemAtPath: url.path)
                NoteStore.protect(url)
            }
            var count = 0
            for (noteID, atts) in work {
                let dir = root.appendingPathComponent(NoteStore.attachmentsFolder).appendingPathComponent(noteID.uuidString)
                for a in atts {
                    let dest = dir.appendingPathComponent(a.name)
                    if fm.fileExists(atPath: dest.path) { continue }
                    guard let data = a.read() else { continue }
                    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                    NoteStore.protect(dir)
                    if (try? data.write(to: dest, options: .atomic)) != nil { NoteStore.protect(dest); count += 1 }
                }
            }
            return count
        }.value
        for n in newNotes { sync?.noteChanged(n, pinned: pinned.contains(n.path)) }
        return (newNotes.count, dupes, updated, added, byRecipe)
    }

    #if DEBUG
    func benchRescan() async {
        guard let root = rootURL else { return }
        var known: [String: Date] = [:]
        for n in notes { known[n.path] = n.modified }
        let idSnapshot = ids
        let t = CFAbsoluteTimeGetCurrent()
        let result = await Task.detached { NoteStore.scan(root: root, known: known, ids: idSnapshot) }.value
        let mid = CFAbsoluteTimeGetCurrent()
        apply(result, firstRun: false)
        let end = CFAbsoluteTimeGetCurrent()
        print(String(format: "BENCH rescan: scan(bg) %.1f ms, apply(main) %.1f ms", (mid - t) * 1000, (end - mid) * 1000))
    }

    func benchRebuildDerived() { rebuildDerived() }
    #endif
}

#if os(macOS)
/// Recursive file-system watcher (FSEvents). Fires on the main queue, coalesced by FSEvents' latency.
final class FolderWatcher {
    private var stream: FSEventStreamRef?
    private let onChange: () -> Void

    init?(path: String, onChange: @escaping () -> Void) {
        self.onChange = onChange
        var ctx = FSEventStreamContext(version: 0, info: nil, retain: nil, release: nil, copyDescription: nil)
        ctx.info = Unmanaged.passUnretained(self).toOpaque()
        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            Unmanaged<FolderWatcher>.fromOpaque(info).takeUnretainedValue().onChange()
        }
        guard let s = FSEventStreamCreate(nil, callback, &ctx, [path] as CFArray,
                                          FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.5,
                                          FSEventStreamCreateFlags(kFSEventStreamCreateFlagNoDefer)) else { return nil }
        stream = s
        FSEventStreamSetDispatchQueue(s, DispatchQueue.main)
        FSEventStreamStart(s)
    }

    deinit {
        if let s = stream { FSEventStreamStop(s); FSEventStreamInvalidate(s); FSEventStreamRelease(s) }
    }
}
#endif
