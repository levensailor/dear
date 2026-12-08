import SwiftUI
import Combine
import CryptoKit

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

struct StarterFolder {
    let name: String
    let icon: String
    let seed: String
}

/// Notes are plain markdown files under `rootURL` (local, in the app's Documents). `CloudSync` mirrors them into
/// the user's private CloudKit database, so sync works without iCloud Drive and uses the device's iCloud account.
@MainActor
final class NoteStore: ObservableObject {
    nonisolated static let metaFile = "_dear.json"
    static let starterFolders: [StarterFolder] = [
        .init(name: "Repositories", icon: "chevron.left.forwardslash.chevron.right",
              seed: "# Repositories\n\nOne `notes.md` per repo, synced from GitHub and GitLab. (Planned: see ROADMAP.)\n"),
        .init(name: "Work", icon: "briefcase",
              seed: "# Work\n\nProjects and notes from an internal projects site. (Planned.)\n"),
        .init(name: "Prompts", icon: "text.bubble",
              seed: "# Prompts\n\nRepeatable AI skills and prompts. One note per prompt, with the prompt in a fenced code block.\n"),
        .init(name: "Recipes", icon: "fork.knife", seed: "# Recipes\n\nTag by meal: #dinner #baking\n"),
        .init(name: "House Projects", icon: "hammer", seed: "# House Projects\n\n- [ ] First project\n"),
        .init(name: "Home Maintenance", icon: "bell",
              seed: "# Home Maintenance\n\nRecurring chores with reminders. (Planned: scheduler.)\n\n- [ ] Clean the fridge\n- [ ] Replace air filters\n- [ ] Water plants\n"),
        .init(name: "Band", icon: "guitars", seed: "# Band\n\nSetlists, lyrics, gig notes. (Planned: crutch-ios integration.)\n"),
    ]

    @Published private(set) var notes: [Note] = []
    @Published private(set) var folders: [String] = []
    @Published private(set) var pinned: Set<String> = []
    @Published private(set) var rootURL: URL?
    @Published private(set) var isICloud = false
    @Published private(set) var syncStatus = "Starting…"
    @Published private(set) var attachments: [UUID: [NoteAttachment]] = [:]
    private var attachmentIndex: [String: NoteAttachment] = [:]
    @Published private(set) var isLoaded = false
    @Published var newNoteTick = 0

    private var ids: [String: UUID] = [:]
    private var pendingWrites: [UUID: Task<Void, Never>] = [:]
    private var sync: CloudSync?
    private var timer: Timer?
    private var ticks = 0

    // MARK: Startup

    nonisolated static var supportDir: URL {
        let u = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Dear", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    func start() {
        guard rootURL == nil else { return }
        let fm = FileManager.default
        let root = fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Dear", isDirectory: true)
        try? fm.createDirectory(at: root, withIntermediateDirectories: true)
        rootURL = root
        loadIDs()
        if CloudSync.isEntitled {
            sync = CloudSync(store: self)
        } else {
            syncStatus = "Local only: this build is not signed for iCloud"
        }
        reload(firstRun: true)
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.reload()
                self.ticks += 1
                if self.ticks % 12 == 0 { self.sync?.fetch(); self.resyncAttachments() }
            }
        }
    }

    nonisolated static let attachmentsFolder = "_Attachments"

    nonisolated static func attachmentRecordName(noteID: UUID, name: String) -> String {
        let h = SHA256.hash(data: Data(name.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
        return "A-\(noteID.uuidString)-\(h)"
    }

    func attachment(_ recordName: String) -> NoteAttachment? { attachmentIndex[recordName] }

    private func setAttachments(_ list: [NoteAttachment]) {
        var grouped: [UUID: [NoteAttachment]] = [:]
        var index: [String: NoteAttachment] = [:]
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
        try? fm.removeItem(at: dest)
        guard (try? fm.copyItem(at: source, to: dest)) != nil else { return nil }
        let rv = try? dest.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let att = NoteAttachment(id: Self.attachmentRecordName(noteID: noteID, name: name), noteID: noteID, name: name, url: dest,
                                 size: rv?.fileSize ?? 0, modified: rv?.contentModificationDate ?? Date())
        attachmentIndex[att.id] = att
        attachments[noteID, default: []].removeAll { $0.id == att.id }
        attachments[noteID, default: []].append(att)
        return att
    }

    func applyRemoteAttachmentDelete(_ recordName: String) {
        guard let a = attachmentIndex[recordName] else { return }
        try? FileManager.default.removeItem(at: a.url)
        attachmentIndex[recordName] = nil
        attachments[a.noteID]?.removeAll { $0.id == recordName }
    }

    func setSyncStatus(_ text: String, active: Bool) {
        syncStatus = text
        isICloud = active
    }

    func refreshSync() { sync?.fetch() }

    private func loadIDs() {
        guard let d = try? Data(contentsOf: Self.supportDir.appendingPathComponent("ids.json")),
              let m = try? JSONDecoder().decode([String: String].self, from: d) else { return }
        ids = m.compactMapValues { UUID(uuidString: $0) }
    }

    private func saveIDs() {
        let m = ids.mapValues(\.uuidString)
        if let d = try? JSONEncoder().encode(m) { try? d.write(to: Self.supportDir.appendingPathComponent("ids.json"), options: .atomic) }
    }

    // MARK: Scan

    private struct ScanResult {
        var files: [(path: String, body: String?, modified: Date)] = []
        var folders: [String] = []
        var pinned: Set<String> = []
        var attachments: [NoteAttachment] = []
    }

    func reload(firstRun: Bool = false) {
        guard let root = rootURL else { return }
        var known: [String: Date] = [:]
        for n in notes { known[n.path] = n.modified }
        Task.detached(priority: .utility) {
            let result = NoteStore.scan(root: root, known: known)
            await self.apply(result, firstRun: firstRun)
        }
    }

    private nonisolated static func scan(root: URL, known: [String: Date]) -> ScanResult {
        let fm = FileManager.default
        var result = ScanResult()
        let keys: [URLResourceKey] = [.isDirectoryKey, .contentModificationDateKey]
        guard let en = fm.enumerator(at: root, includingPropertiesForKeys: keys, options: []) else { return result }
        let rootPath = root.standardizedFileURL.path
        for case let url as URL in en {
            let name = url.lastPathComponent
            // iCloud placeholder for a file not yet downloaded: ".Name.md.icloud"
            if name.hasPrefix("."), name.hasSuffix(".icloud") {
                let real = String(name.dropFirst().dropLast(".icloud".count))
                try? fm.startDownloadingUbiquitousItem(at: url.deletingLastPathComponent().appendingPathComponent(real))
                continue
            }
            if name.hasPrefix(".") { if (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { en.skipDescendants() }; continue }
            let rv = try? url.resourceValues(forKeys: Set(keys))
            let rel = String(url.standardizedFileURL.path.dropFirst(rootPath.count + 1))
            if rv?.isDirectory == true, name == attachmentsFolder, rel == attachmentsFolder {
                en.skipDescendants()
                let akeys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
                for dir in (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil)) ?? [] {
                    guard let nid = UUID(uuidString: dir.lastPathComponent) else { continue }
                    for f in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: akeys)) ?? [] where !f.lastPathComponent.hasPrefix(".") {
                        let r = try? f.resourceValues(forKeys: Set(akeys))
                        result.attachments.append(NoteAttachment(id: attachmentRecordName(noteID: nid, name: f.lastPathComponent), noteID: nid,
                                                                 name: f.lastPathComponent, url: f, size: r?.fileSize ?? 0,
                                                                 modified: r?.contentModificationDate ?? Date()))
                    }
                }
                continue
            }
            if rv?.isDirectory == true {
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
            guard ["md", "markdown"].contains(url.pathExtension.lowercased()) else { continue }
            let mtime = rv?.contentModificationDate ?? Date()
            if let k = known[rel], abs(k.timeIntervalSince(mtime)) < 1 {
                result.files.append((rel, nil, mtime))     // unchanged: skip reading the file
            } else if let body = try? String(contentsOf: url, encoding: .utf8) {
                result.files.append((rel, body, mtime))
            }
        }
        return result
    }

    private func apply(_ s: ScanResult, firstRun: Bool) {
        var existing: [String: Note] = [:]
        for n in notes { existing[n.path] = n }
        var newIDs: [String: UUID] = [:]
        var out: [Note] = []
        var changed: [Note] = []
        out.reserveCapacity(s.files.count)
        for f in s.files {
            let id = ids[f.path] ?? UUID()
            newIDs[f.path] = id
            if pendingWrites[id] != nil, let n = existing[f.path] { out.append(n); continue }
            guard let body = f.body else {
                if let n = existing[f.path] { out.append(n) }
                continue
            }
            if let n = existing[f.path], n.body == body { out.append(n); continue }
            let fresh = Note(id: id, path: f.path, body: body, modified: f.modified)
            out.append(fresh); changed.append(fresh)
        }
        // keep notes whose first write has not reached disk yet
        for (path, n) in existing where newIDs[path] == nil && pendingWrites[n.id] != nil {
            out.append(n); newIDs[path] = n.id
        }
        let idsChanged = ids != newIDs
        ids = newIDs
        if idsChanged { saveIDs() }
        if out != notes { notes = out }
        let fl = s.folders.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        if fl != folders { folders = fl }
        if s.pinned != pinned { pinned = s.pinned }
        setAttachments(s.attachments)
        isLoaded = true
        for n in changed { sync?.noteChanged(n, pinned: s.pinned.contains(n.path)) }
        if firstRun && out.isEmpty && folders.isEmpty { createWelcome() }
    }

    private func createWelcome() {
        let body = """
        # Welcome to Dear

        Notes here are plain markdown files. They sync through iCloud Drive and you can open them in any editor.

        - Use `#tags` anywhere, nested like `#work/ideas`
        - Folders in the sidebar are real folders
        - Pin a note from its context menu
        - Pick a theme in Settings

        - [ ] Import your Bear notes: in Bear choose File > Export Notes > Markdown, then use File > Import in Dear
        - [ ] Add the starter folders from the sidebar menu
        """
        if let id = create(in: "", body: body) { flush(id) }
    }

    // MARK: Lookup

    func note(_ id: UUID) -> Note? { notes.first { $0.id == id } }
    private func index(_ id: UUID) -> Int? { notes.firstIndex { $0.id == id } }

    func binding(for id: UUID) -> Binding<String> {
        Binding(get: { self.note(id)?.body ?? "" }, set: { self.update(id, body: $0) })
    }

    var tagCounts: [(tag: String, count: Int)] {
        var counts: [String: Int] = [:]
        for n in notes where !n.isTrashed { for t in n.tags { counts[t, default: 0] += 1 } }
        return counts.map { ($0.key, $0.value) }.sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
    }

    // MARK: Mutations

    @discardableResult
    func create(in folder: String, body: String = "") -> UUID? {
        guard let root = rootURL else { return nil }
        let path = uniquePath(folder: folder, base: "Untitled", excluding: nil)
        let note = Note(path: path, body: body, modified: Date())
        ids[path] = note.id
        saveIDs()
        notes.append(note)
        writeNow(note, root: root)
        return note.id
    }

    func update(_ id: UUID, body: String) {
        guard let i = index(id), notes[i].body != body else { return }
        notes[i].body = body
        notes[i].modified = Date()
        pendingWrites[id]?.cancel()
        pendingWrites[id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.flush(id)
        }
    }

    func flush(_ id: UUID) {
        pendingWrites[id] = nil
        guard let root = rootURL, let i = index(id) else { return }
        var note = notes[i]
        let desired = desiredPath(for: note)
        if desired != note.path {
            move(&note, to: desired, root: root)
            notes[i] = note
        }
        writeNow(note, root: root)
    }

    func flushAll() { for id in Array(pendingWrites.keys) { pendingWrites[id]?.cancel(); flush(id) } }

    private func writeNow(_ note: Note, root: URL, notify: Bool = true) {
        let url = root.appendingPathComponent(note.path)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var coordErr: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordErr) { u in
            try? note.body.write(to: u, atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.modificationDate: note.modified], ofItemAtPath: u.path)
        }
        if notify { sync?.noteChanged(note, pinned: pinned.contains(note.path)) }
    }

    private func move(_ note: inout Note, to newPath: String, root: URL) {
        let old = root.appendingPathComponent(note.path)
        let new = root.appendingPathComponent(newPath)
        try? FileManager.default.createDirectory(at: new.deletingLastPathComponent(), withIntermediateDirectories: true)
        var coordErr: NSError?
        var moved = false
        NSFileCoordinator().coordinate(writingItemAt: old, options: .forMoving, writingItemAt: new, options: .forReplacing, error: &coordErr) { o, n in
            moved = (try? FileManager.default.moveItem(at: o, to: n)) != nil
        }
        guard moved else { return }
        if pinned.contains(note.path) { pinned.remove(note.path); pinned.insert(newPath); saveMeta() }
        ids[note.path] = nil
        ids[newPath] = note.id
        saveIDs()
        note.path = newPath
    }

    /// Filename follows the first line, like Bear's title. Trash and folder are preserved.
    private func desiredPath(for note: Note) -> String {
        let current = ((note.path as NSString).lastPathComponent as NSString).deletingPathExtension
        let base = Self.sanitize(note.title)
        // "Name 2" is a deduplicated "Name": leave it alone
        let stripped = current.replacingOccurrences(of: " \\d+$", with: "", options: .regularExpression)
        if stripped == base || current == base { return note.path }
        return uniquePath(folder: note.folder, base: base, excluding: note.id)
    }

    private static func sanitize(_ title: String) -> String {
        var s = title.replacingOccurrences(of: "[/:\\\\?*\"<>|]", with: "-", options: .regularExpression)
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespacesAndNewlines))
        if s.count > 60 { s = String(s.prefix(60)).trimmingCharacters(in: .whitespaces) }
        return s.isEmpty ? "Untitled" : s
    }

    private func uniquePath(folder: String, base: String, excluding: UUID?) -> String {
        let taken = Set(notes.filter { $0.id != excluding }.map { $0.path.lowercased() })
        func path(_ name: String) -> String { folder.isEmpty ? "\(name).md" : "\(folder)/\(name).md" }
        var candidate = path(base)
        var n = 2
        while taken.contains(candidate.lowercased()) { candidate = path("\(base) \(n)"); n += 1 }
        return candidate
    }

    func moveNote(_ id: UUID, toFolder folder: String) {
        guard let root = rootURL, let i = index(id) else { return }
        flush(id)
        var note = notes[i]
        guard note.folder != folder else { return }
        let name = ((note.path as NSString).lastPathComponent as NSString).deletingPathExtension
        let target = uniquePath(folder: folder, base: name, excluding: id)
        move(&note, to: target, root: root)
        notes[i] = note
        sync?.noteChanged(note, pinned: pinned.contains(note.path))
    }

    func trash(_ id: UUID) {
        if note(id)?.isTrashed == true { return }
        moveNote(id, toFolder: Note.trashFolder)
    }

    func restore(_ id: UUID) { moveNote(id, toFolder: "") }

    func deleteForever(_ id: UUID, remote: Bool = true) {
        guard let root = rootURL, let i = index(id) else { return }
        if remote { sync?.noteDeleted(id) }
        if let atts = attachments[id] {
            for a in atts { if remote { sync?.attachmentDeleted(a.id) }; attachmentIndex[a.id] = nil }
            attachments[id] = nil
            try? FileManager.default.removeItem(at: root.appendingPathComponent(Self.attachmentsFolder).appendingPathComponent(id.uuidString))
        }
        let url = root.appendingPathComponent(notes[i].path)
        pendingWrites[id]?.cancel(); pendingWrites[id] = nil
        var err: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forDeleting, error: &err) { try? FileManager.default.removeItem(at: $0) }
        ids[notes[i].path] = nil
        pinned.remove(notes[i].path)
        notes.remove(at: i)
        saveIDs()
        saveMeta()
    }

    func emptyTrash() { for n in notes where n.isTrashed { deleteForever(n.id) } }

    func togglePin(_ id: UUID) {
        guard let n = note(id) else { return }
        if pinned.contains(n.path) { pinned.remove(n.path) } else { pinned.insert(n.path) }
        saveMeta()
        sync?.noteChanged(n, pinned: pinned.contains(n.path))
    }

    func isPinned(_ n: Note) -> Bool { pinned.contains(n.path) }

    private func saveMeta() {
        guard let root = rootURL else { return }
        let obj: [String: Any] = ["pinned": pinned.sorted()]
        if let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: root.appendingPathComponent(Self.metaFile), options: .atomic)
        }
    }

    // MARK: Remote changes (from CloudKit)

    func applyRemote(id: UUID, path: String, body: String, modified: Date, pinned want: Bool) {
        guard let root = rootURL else { return }
        if pendingWrites[id] != nil { return }   // user is typing; their upload reconciles
        let dirRaw = (path as NSString).deletingLastPathComponent
        let dir = dirRaw == "." ? "" : dirRaw
        let base = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
        if let i = index(id) {
            var n = notes[i]
            if n.path != path {
                move(&n, to: uniquePath(folder: dir, base: base, excluding: id), root: root)
            }
            if n.body != body { n.body = body }
            n.modified = modified
            notes[i] = n
            writeNow(n, root: root, notify: false)
            setPinned(n.path, want)
            sync?.markSynced(n, pinned: want)
        } else {
            let target = uniquePath(folder: dir, base: base, excluding: nil)
            let n = Note(id: id, path: target, body: body, modified: modified)
            ids[target] = id
            saveIDs()
            notes.append(n)
            writeNow(n, root: root, notify: false)
            setPinned(target, want)
            sync?.markSynced(n, pinned: want)
        }
    }

    func applyRemoteDelete(_ id: UUID) { deleteForever(id, remote: false) }

    private func setPinned(_ path: String, _ want: Bool) {
        if want == pinned.contains(path) { return }
        if want { pinned.insert(path) } else { pinned.remove(path) }
        saveMeta()
    }

    func createFolder(_ name: String, seed: String? = nil) {
        guard let root = rootURL else { return }
        let clean = Self.sanitize(name)
        try? FileManager.default.createDirectory(at: root.appendingPathComponent(clean), withIntermediateDirectories: true)
        if let seed, !notes.contains(where: { $0.folder == clean }) { create(in: clean, body: seed) }
        reload()
    }

    func addStarterFolders() {
        for f in Self.starterFolders where !folders.contains(f.name) { createFolder(f.name, seed: f.seed) }
    }

    // MARK: Import (Bear .bear2bk backup, Markdown/TextBundle folders)

    @Published private(set) var importing = false

    /// Imports a .bear2bk backup file or a folder of Markdown/TextBundle notes, in one batch.
    func importFrom(_ source: URL) async throws -> ImportResult {
        importing = true
        defer { importing = false }
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        let isDir = (try? source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        let parsed: (items: [ImportItem], result: ImportResult) = try await Task.detached(priority: .userInitiated) {
            isDir ? BearImport.readFolder(source) : try BearImport.readBackup(source)
        }.value
        var result = parsed.result
        let r = await commitImport(parsed.items)
        result.imported = r.imported
        result.duplicates = r.duplicates
        result.attachmentsAdded = r.attachmentsAdded
        return result
    }

    private func commitImport(_ items: [ImportItem]) async -> (imported: Int, duplicates: Int, attachmentsAdded: Int) {
        guard let root = rootURL else { return (0, 0, 0) }
        var taken = Set(notes.map { $0.path.lowercased() })
        // existing notes by exact text: a re-import matches them one-to-one instead of duplicating
        var existingByBody: [String: [Note]] = [:]
        for n in notes { existingByBody[n.body, default: []].append(n) }
        var newNotes: [Note] = []
        var dupes = 0
        var attachWork: [(UUID, [ImportAttachment])] = []
        for it in items {
            if var matches = existingByBody[it.body], !matches.isEmpty {
                let m = matches.removeFirst()
                existingByBody[it.body] = matches
                dupes += 1
                if !it.attachments.isEmpty { attachWork.append((m.id, it.attachments)) }
                continue
            }
            let probe = Note(path: "x.md", body: it.body, modified: it.modified)
            let folder = it.trashed ? Note.trashFolder : (it.archived ? "Archive" : it.folder)
            let base = Self.sanitize(probe.title)
            func path(_ name: String) -> String { folder.isEmpty ? "\(name).md" : "\(folder)/\(name).md" }
            var candidate = path(base)
            var n = 2
            while taken.contains(candidate.lowercased()) { candidate = path("\(base) \(n)"); n += 1 }
            taken.insert(candidate.lowercased())
            let note = Note(path: candidate, body: it.body, modified: it.modified)
            ids[candidate] = note.id
            if it.pinned && !it.trashed { pinned.insert(candidate) }
            newNotes.append(note)
            if !it.attachments.isEmpty { attachWork.append((note.id, it.attachments)) }
        }
        if !newNotes.isEmpty {
            notes.append(contentsOf: newNotes)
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
                try? n.body.write(to: url, atomically: true, encoding: .utf8)
                try? fm.setAttributes([.modificationDate: n.modified], ofItemAtPath: url.path)
            }
            var count = 0
            for (noteID, atts) in work {
                let dir = root.appendingPathComponent(NoteStore.attachmentsFolder).appendingPathComponent(noteID.uuidString)
                for a in atts {
                    let dest = dir.appendingPathComponent(a.name)
                    if fm.fileExists(atPath: dest.path) { continue }
                    guard let data = a.read() else { continue }
                    try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
                    if (try? data.write(to: dest, options: .atomic)) != nil { count += 1 }
                }
            }
            return count
        }.value
        for n in newNotes { sync?.noteChanged(n, pinned: pinned.contains(n.path)) }
        reload()
        return (newNotes.count, dupes, added)
    }

}
