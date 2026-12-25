import CloudKit
import Foundation

/// Runs the Raindrop engine against the note library on the Mac and iPhone.
@MainActor
enum RaindropSync {
    /// True while a pass writes notes, so the trash and restore hooks don't start another pass.
    static var applying = false
    private static var states: [UUID: Raindrop.SyncState] = [:]
    private static var answers: [UUID: (confirmed: Set<UUID>, declined: Set<UUID>)] = [:]

    final class Library: RaindropHost {
        let notes: NoteStore
        let root: String
        init(notes: NoteStore, root: String) {
            self.notes = notes
            self.root = root
        }

        func raindropNotes() -> [Raindrop.SyncNote] {
            notes.notes.compactMap { note in
                let inRoot = note.folder == root || note.folder.hasPrefix(root + "/")
                let body = notes.currentBody(note.id)
                guard inRoot || Raindrop.hasStamp(body) else { return nil }
                return Raindrop.SyncNote(id: note.id, path: note.path, body: body, modified: note.modified.timeIntervalSince1970 * 1000,
                                         trashed: note.isTrashed, editing: notes.isEditing(note.id))
            }
        }

        func save(id: UUID, path: String, body: String) {
            let folder = path.split(separator: "/", omittingEmptySubsequences: false).dropLast().joined(separator: "/")
            if let note = notes.note(id) {
                if note.folder != folder { notes.moveNote(id, toFolder: folder) }
                notes.replaceBody(id, with: body)
            } else {
                let name = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
                notes.createNamed(in: folder, body: body, name: name, id: id)
            }
        }

        func trash(id: UUID) { notes.trash(id) }

        func uniquePath(folder: String, base: String) -> String {
            let taken = Set(notes.notes.map { $0.path.lowercased() })
            func path(_ name: String) -> String { folder.isEmpty ? "\(name).md" : "\(folder)/\(name).md" }
            var candidate = path(base), n = 2
            while taken.contains(candidate.lowercased()) { candidate = path("\(base) \(n)"); n += 1 }
            return candidate
        }

        func now() -> Double { Date().timeIntervalSince1970 * 1000 }
    }

    static func owns(_ note: Note, body: String) -> Bool {
        Raindrop.owns(folder: note.folder) || Raindrop.hasStamp(body)
    }

    static func run(config: IntegrationConfig, notes: NoteStore, integrations: IntegrationStore) async throws {
        let token = RaindropTokenSync.token
        guard !token.isEmpty else { throw IntegrationError("Add your Raindrop Test token: right-click \(config.name) and choose Raindrop Token.") }
        let answer = answers.removeValue(forKey: config.id) ?? ([], [])
        let library = Library(notes: notes, root: config.folder)
        applying = true
        defer { applying = false }
        do {
            let result = try await Raindrop.sync(client: Raindrop.Client(token: token), host: library, root: config.folder, state: states[config.id] ?? Raindrop.SyncState(),
                                                 confirmed: answer.confirmed, declined: answer.declined)
            states[config.id] = result.state
            if !result.pending.isEmpty && integrations.pendingDeletes == nil {
                integrations.pendingDeletes = PendingDeletes(integration: config.id, items: result.pending.map { (noteID: $0.noteID, externalID: $0.remoteID, title: $0.title) })
            }
            if let warning = result.warning { throw IntegrationError(warning) }
        } catch let error as Raindrop.APIError {
            throw IntegrationError(error.message)
        }
    }

    /// The answer to "Delete these bookmarks in Raindrop?" is applied on the next pass.
    static func answer(_ items: [(noteID: UUID, externalID: String, title: String)], delete: Bool, config: UUID) {
        let ids = Set(items.map(\.noteID))
        answers[config] = delete ? (ids, []) : ([], ids)
    }

    static func forget(_ config: UUID) {
        states[config] = nil
        answers[config] = nil
    }
}

/// The Raindrop Test token. The Keychain copy stays on this device, and the private `Dear-Raindrop-Token-v1`
/// record carries it to the iPhone, Mac, and web app. It is separate from `Dear-Host-Tokens-v1`, so an older app that
/// rewrites that record cannot drop it. The token is never written into a note or a log.
@MainActor
enum RaindropTokenSync {
    static let account = "dear.raindrop"
    private static let modifiedKey = "dear.raindropTokenModified.v1"
    private static let recordID = CKRecord.ID(recordName: Raindrop.tokenRecordName)
    private static var running = false
    /// Bumped when the token changes, so views and the sync can follow.
    static var revision = 0

    static var token: String { Keychain.get(account) ?? "" }

    static func save(_ raw: String, integrations: IntegrationStore) {
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if token.isEmpty { Keychain.delete(account) } else { Keychain.set(token, for: account) }
        UserDefaults.standard.set(Date().timeIntervalSince1970 * 1000, forKey: modifiedKey)
        revision += 1
        integrations.raindropTokenChanged()
        Task { await refresh(integrations) }
    }

    static func refresh(_ integrations: IntegrationStore) async {
        guard CloudSync.isEntitled, !running else { return }
        running = true
        defer { running = false }
        let database = CKContainer(identifier: CloudSync.containerID).privateCloudDatabase
        do {
            let fetched: CKRecord?
            do { fetched = try await database.record(for: recordID) }
            catch let error as CKError where error.code == .unknownItem { fetched = nil }
            let remote = (fetched?["payload"] as? String).flatMap(Raindrop.parseTokenPayload)
            let stored = token
            let when = UserDefaults.standard.double(forKey: modifiedKey)
            let local: Raindrop.TokenSlot? = stored.isEmpty && when <= 0 ? nil : Raindrop.TokenSlot(token: stored, modified: when)
            let merged = Raindrop.mergeToken(local: local, remote: remote, now: Date().timeIntervalSince1970 * 1000, localIsSource: true)
            guard let slot = merged.slot else { return }
            if merged.writeLocal {
                if slot.token != stored {
                    if slot.token.isEmpty { Keychain.delete(account) } else { Keychain.set(slot.token, for: account) }
                    revision += 1
                    integrations.raindropTokenChanged()
                }
                UserDefaults.standard.set(slot.modified, forKey: modifiedKey)
            }
            if merged.writeRemote {
                let record = fetched ?? CKRecord(recordType: "DearAppearance", recordID: recordID)
                record["payload"] = Raindrop.encodeTokenPayload(slot)
                let result = try await database.modifyRecords(saving: [record], deleting: [], savePolicy: .ifServerRecordUnchanged)
                if let saved = result.saveResults[recordID] { _ = try saved.get() }
            }
        } catch {
            // A missing schema or a conflict waits for the next refresh. The token stays in the Keychain.
        }
    }
}
