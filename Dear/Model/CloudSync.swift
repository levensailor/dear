import Foundation
import CloudKit
import CryptoKit
import os
#if canImport(Security)
import Security
#endif

/// Mirrors the local markdown files into the user's private CloudKit database (like Bear).
/// It uses whichever iCloud account the device is signed into; iCloud Drive does not need to be on.
/// One CKRecord per note, in a custom zone. Record name = the note's stable UUID.
@MainActor
final class CloudSync: CKSyncEngineDelegate {
    nonisolated static let containerID = "iCloud.com.levensailor.dear"
    private static let recordType = "Note"
    private static let attachmentType = "Attachment"

    struct Persisted: Codable {
        var engine: CKSyncEngine.State.Serialization?
        var systemFields: [String: Data] = [:]
        var digests: [String: String] = [:]
        /// Per note: hash of the text last agreed with the server (sent or received), to tell real conflicts apart.
        var bodyBase: [String: String] = [:]
        var restoredHistoricalNotes = false

        init() {}

        // Missing or newer fields must not reset the whole sync state (that would re-download everything).
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            engine = try? c.decodeIfPresent(CKSyncEngine.State.Serialization.self, forKey: .engine)
            systemFields = (try? c.decodeIfPresent([String: Data].self, forKey: .systemFields)) ?? [:]
            digests = (try? c.decodeIfPresent([String: String].self, forKey: .digests)) ?? [:]
            bodyBase = (try? c.decodeIfPresent([String: String].self, forKey: .bodyBase)) ?? [:]
            restoredHistoricalNotes = (try? c.decodeIfPresent(Bool.self, forKey: .restoredHistoricalNotes)) ?? false
        }
    }

    /// Creating a CKContainer without the iCloud entitlement raises an exception, so check first.
    nonisolated static var isEntitled: Bool {
        #if os(macOS)
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        return SecTaskCopyValueForEntitlement(task, "com.apple.developer.icloud-services" as CFString, nil) != nil
        #elseif targetEnvironment(simulator)
        return false
        #else
        return true
        #endif
    }

    private static let log = Logger(subsystem: "com.levensailor.dear", category: "sync")
    private weak var store: NoteStore?
    private let container = CKContainer(identifier: CloudSync.containerID)
    private let zoneID = CKRecordZone.ID(zoneName: "Notes")
    private let fileURL: URL
    private var p: Persisted
    private var inflight: [String: String] = [:]
    private var inflightBase: [String: String] = [:]
    private var saveScheduled = false
    private var engine: CKSyncEngine!
    /// Set when the server refuses Attachment records because the type is missing from the Production schema.
    /// Until then, attachments are not re-uploaded every minute only to be refused again.
    private var attachmentsBlockedUntil: Date?
    private static let schemaRetry: TimeInterval = 15 * 60
    /// True while the status line shows an error, so the next clean send can clear it.
    private var showingError = false
    private var fetchTask: Task<Void, Never>?
    #if os(iOS)
    private var restoringHistory = false
    private var deletedDuringRestore: Set<CKRecord.ID> = []
    #endif

    init(store: NoteStore) {
        self.store = store
        var stateName = "sync-state.json"
        #if os(iOS)
        // Don't carry change tokens or record metadata from the old Development database into Production.
        if Bundle.main.object(forInfoDictionaryKey: "DearCloudKitEnvironment") as? String == "Production" {
            stateName = "sync-state-production.json"
        }
        #endif
        fileURL = NoteStore.supportDir.appendingPathComponent(stateName)
        p = (try? JSONDecoder().decode(Persisted.self, from: Data(contentsOf: fileURL))) ?? Persisted()
        var config = CKSyncEngine.Configuration(database: container.privateCloudDatabase,
                                                stateSerialization: p.engine, delegate: self)
        config.automaticallySync = true
        engine = CKSyncEngine(config)
        if p.engine == nil {
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
        }
        Task { await refreshAccountStatus() }
    }

    // MARK: Called by NoteStore

    func noteChanged(_ n: Note, pinned: Bool) {
        let name = n.id.uuidString
        if p.digests[name] == digest(n, pinned: pinned) { return }
        engine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID(name))])
    }

    func noteDeleted(_ id: UUID) {
        let name = id.uuidString
        #if os(iOS)
        if restoringHistory { deletedDuringRestore.insert(recordID(name)) }
        #endif
        p.systemFields[name] = nil
        p.digests[name] = nil
        p.bodyBase[name] = nil
        save()
        engine.state.add(pendingRecordZoneChanges: [.deleteRecord(recordID(name))])
    }

    func attachmentChanged(_ a: NoteAttachment) {
        if attachmentsBlocked || p.digests[a.id] == attachmentDigest(a) { return }
        engine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID(a.id))])
    }

    func attachmentDeleted(_ recordName: String) {
        p.systemFields[recordName] = nil
        p.digests[recordName] = nil
        save()
        engine.state.add(pendingRecordZoneChanges: [.deleteRecord(recordID(recordName))])
    }

    func markSynced(_ n: Note, pinned: Bool) {
        p.digests[n.id.uuidString] = digest(n, pinned: pinned)
        p.bodyBase[n.id.uuidString] = Conflict.hash(n.body)
        save()
    }

    /// The agreed text's hash for a note. Notes last synced by an older version have none recorded, but if the note
    /// hasn't changed since that sync, its current text is the agreed one.
    private func base(_ name: String) -> String? {
        if let b = p.bodyBase[name] { return b }
        guard let store, let id = UUID(uuidString: name), let n = store.note(id), !store.isEditing(id),
              p.digests[name] == digest(n, pinned: store.isPinned(n)) else { return nil }
        return Conflict.hash(n.body)
    }

    func fetch() {
        guard store?.isLoaded == true, fetchTask == nil else { return }
        fetchTask = Task { [weak self] in
            guard let self else { return }
            defer { fetchTask = nil }
            do {
                try await engine.fetchChanges()
                store?.considerWelcome()
                #if os(iOS)
                try Task.checkCancellation()
                if !p.restoredHistoricalNotes { try await restoreHistoricalNotes() }
                #endif
            } catch let error as CKError {
                switch error.code {
                case .zoneNotFound:
                    store?.considerWelcome()
                case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable, .requestRateLimited, .notAuthenticated:
                    break // Startup or a transient failure; the next fetch retries.
                default: report(error)
                }
            } catch is CancellationError {
                // The iCloud account changed while a fetch was running.
            } catch {
                Self.log.error("CloudKit fetch failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    #if os(iOS)
    /// An existing sync cursor only returns newer changes. Read the zone from the beginning once,
    /// without replacing the engine's cursor, queued writes, or conflict metadata for local notes.
    private func restoreHistoricalNotes() async throws {
        restoringHistory = true
        defer { restoringHistory = false; deletedDuringRestore.removeAll() }
        var token: CKServerChangeToken?
        while true {
            let page = try await container.privateCloudDatabase.recordZoneChanges(
                inZoneWith: zoneID, since: token, desiredKeys: ["path", "body", "modified", "pinned"], resultsLimit: 100)
            try Task.checkCancellation()
            guard let store else { return }
            deletedDuringRestore.formUnion(page.deletions.map(\.recordID))
            let pendingDeletes = Set(engine.state.pendingRecordZoneChanges.compactMap { change -> CKRecord.ID? in
                if case .deleteRecord(let id) = change { return id }
                return nil
            })
            for (recordID, result) in page.modificationResultsByID {
                guard let id = UUID(uuidString: recordID.recordName), store.note(id) == nil,
                      !pendingDeletes.contains(recordID), !deletedDuringRestore.contains(recordID) else { continue }
                let record = try result.get().record
                if record.recordType == Self.recordType { applyRemote(record) }
            }
            if !page.moreComing { break }
            token = page.changeToken
        }
        p.restoredHistoricalNotes = true
        store?.flushIDs()
        persistNow(wait: true)
    }
    #endif

    // MARK: CKSyncEngineDelegate

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let e):
            p.engine = e.stateSerialization
            save()
        case .accountChange(let e):
            fetchTask?.cancel()
            switch e.changeType {
            case .signIn:
                reuploadAll()
            case .signOut, .switchAccounts:
                p = Persisted()
                save()
            @unknown default: break
            }
            await refreshAccountStatus()
        case .fetchedDatabaseChanges(let e):
            if e.deletions.contains(where: { $0.zoneID == zoneID }) {
                p.systemFields = [:]; p.digests = [:]; p.bodyBase = [:]; save()
                engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
                reuploadAll()
            }
        case .fetchedRecordZoneChanges(let e):
            for m in e.modifications { applyRemote(m.record) }
            for d in e.deletions {
                #if os(iOS)
                if restoringHistory { deletedDuringRestore.insert(d.recordID) }
                #endif
                let name = d.recordID.recordName
                p.systemFields[name] = nil
                p.digests[name] = nil
                p.bodyBase[name] = nil
                if name.hasPrefix("A-") { store?.applyRemoteAttachmentDelete(name) }
                else if let id = UUID(uuidString: name) { store?.applyRemoteDelete(id) }
            }
            save()
        case .sentRecordZoneChanges(let e):
            handleSent(e)
        case .sentDatabaseChanges(let e):
            for z in e.failedZoneSaves { report(z.error) }
        default:
            break
        }
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let changes = syncEngine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        return await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: changes) { [weak self] recordID in
            guard let self else { return nil }
            if let rec = await self.makeRecord(recordID) { return rec }
            syncEngine.state.remove(pendingRecordZoneChanges: [.saveRecord(recordID)])
            return nil
        }
    }

    // MARK: Internals

    private func recordID(_ name: String) -> CKRecord.ID { CKRecord.ID(recordName: name, zoneID: zoneID) }

    private func isPendingDelete(_ name: String) -> Bool {
        engine.state.pendingRecordZoneChanges.contains { change in
            if case .deleteRecord(let id) = change { return id.recordName == name }
            return false
        }
    }

    private func makeRecord(_ rid: CKRecord.ID) -> CKRecord? {
        if rid.recordName.hasPrefix("A-") {
            // Returning nil drops the pending save; the 60 s resync queues it again once the block expires.
            guard !attachmentsBlocked, let a = store?.attachment(rid.recordName), FileManager.default.fileExists(atPath: a.url.path) else { return nil }
            let rec = restore(p.systemFields[rid.recordName]) ?? CKRecord(recordType: Self.attachmentType, recordID: rid)
            rec["note"] = a.noteID.uuidString as CKRecordValue
            rec["name"] = a.name as CKRecordValue
            rec["file"] = CKAsset(fileURL: a.url)
            inflight[rid.recordName] = attachmentDigest(a)
            return rec
        }
        guard let store, let id = UUID(uuidString: rid.recordName), let n = store.note(id) else { return nil }
        let pinned = store.isPinned(n)
        let rec = restore(p.systemFields[rid.recordName]) ?? CKRecord(recordType: Self.recordType, recordID: rid)
        rec["path"] = n.path as CKRecordValue
        rec["body"] = n.body as CKRecordValue
        rec["modified"] = n.modified as CKRecordValue
        rec["pinned"] = (pinned ? 1 : 0) as CKRecordValue
        inflight[rid.recordName] = digest(n, pinned: pinned)
        inflightBase[rid.recordName] = Conflict.hash(n.body)
        return rec
    }

    private func applyRemote(_ rec: CKRecord) {
        let name = rec.recordID.recordName
        p.systemFields[name] = archive(rec)
        if rec.recordType == Self.attachmentType {
            guard let noteStr = rec["note"] as? String, let noteID = UUID(uuidString: noteStr), let fname = rec["name"] as? String,
                  let src = (rec["file"] as? CKAsset)?.fileURL,
                  let att = store?.applyRemoteAttachment(noteID: noteID, name: fname, from: src) else { return }
            p.digests[name] = attachmentDigest(att)
            return
        }
        guard let id = UUID(uuidString: name), let path = rec["path"] as? String, let body = rec["body"] as? String else { return }
        // A delete is already queued. Applying this record would write the note back as a new file.
        if isPendingDelete(name) { return }
        store?.applyRemote(id: id, path: path, body: body,
                           modified: (rec["modified"] as? Date) ?? Date(),
                           pinned: ((rec["pinned"] as? Int) ?? 0) != 0,
                           base: base(name))
        // Seen and resolved: the same server version arriving again (a fetch after a failed send) is not a new conflict.
        p.bodyBase[name] = Conflict.hash(body)
    }

    private func handleSent(_ e: CKSyncEngine.Event.SentRecordZoneChanges) {
        for saved in e.savedRecords {
            let name = saved.recordID.recordName
            p.systemFields[name] = archive(saved)
            // The save landed after the note was deleted here. Remove the server record instead of letting the next fetch recreate it.
            if !name.hasPrefix("A-"), let id = UUID(uuidString: name), store?.note(id) == nil {
                engine.state.add(pendingRecordZoneChanges: [.deleteRecord(saved.recordID)])
                continue
            }
            if let d = inflight[name] { p.digests[name] = d }
            if let b = inflightBase.removeValue(forKey: name) { p.bodyBase[name] = b }
        }
        var firstError: CKError?
        for failed in e.failedRecordSaves {
            let rid = failed.record.recordID
            if failed.record.recordType == Self.attachmentType, Self.isMissingSchema(failed.error) {
                attachmentsBlockedUntil = Date().addingTimeInterval(Self.schemaRetry)
                continue
            }
            switch failed.error.code {
            case .serverRecordChanged:
                guard let server = failed.error.serverRecord else { break }
                p.systemFields[rid.recordName] = archive(server)
                if server.recordType == Self.attachmentType { engine.state.add(pendingRecordZoneChanges: [.saveRecord(rid)]); break }
                inflightBase[rid.recordName] = nil
                if base(rid.recordName) != nil {
                    applyRemote(server)   // keeps, adopts or makes a conflict copy; a kept version is queued again
                    break
                }
                let remoteDate = (server["modified"] as? Date) ?? .distantPast
                if let id = UUID(uuidString: rid.recordName), let local = store?.note(id), local.modified >= remoteDate {
                    engine.state.add(pendingRecordZoneChanges: [.saveRecord(rid)])   // local is newer: resend on top of server copy
                } else {
                    applyRemote(server)
                }
            case .zoneNotFound:
                engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
                engine.state.add(pendingRecordZoneChanges: [.saveRecord(rid)])
            case .unknownItem:
                p.systemFields[rid.recordName] = nil
                engine.state.add(pendingRecordZoneChanges: [.saveRecord(rid)])
            case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable, .requestRateLimited, .notAuthenticated:
                break   // transient: the engine retries
            default:
                Self.log.error("CloudKit error \(failed.error.code.rawValue): \(failed.error.localizedDescription, privacy: .public)")
                if firstError == nil { firstError = failed.error }
            }
        }
        for rid in e.deletedRecordIDs {
            p.systemFields[rid.recordName] = nil
            p.digests[rid.recordName] = nil
            p.bodyBase[rid.recordName] = nil
        }
        save()
        if let firstError {
            report(firstError)
        } else if attachmentsBlocked {
            showingError = true
            store?.setSyncStatus("Notes sync, but attachments can't: deploy the Attachment record type to the CloudKit Production schema. Retrying every 15 minutes.", active: true)
        } else if showingError, !e.savedRecords.isEmpty || !e.deletedRecordIDs.isEmpty {
            showingError = false
            store?.setSyncStatus("Synced with iCloud", active: true)
        }
    }

    private var attachmentsBlocked: Bool {
        guard let until = attachmentsBlockedUntil else { return false }
        if Date() < until { return true }
        attachmentsBlockedUntil = nil
        return false
    }

    /// "Cannot create new type Attachment in production schema": CloudKit reports it under several codes, so match the text too.
    nonisolated static func isMissingSchema(_ error: CKError) -> Bool {
        guard [.invalidArguments, .serverRejectedRequest, .permissionFailure].contains(error.code) else { return false }
        let text = error.localizedDescription.lowercased()
        return text.contains("schema") || text.contains("record type")
    }

    /// Surface the real CloudKit error in Settings and the log instead of failing silently.
    private func report(_ error: CKError) {
        Self.log.error("CloudKit error \(error.code.rawValue): \(error.localizedDescription, privacy: .public)")
        var hint = ""
        if error.code == .invalidArguments || error.code == .serverRejectedRequest || error.code == .permissionFailure {
            hint = " (if this is a release build, deploy the CloudKit schema to Production)"
        }
        showingError = true
        store?.setSyncStatus("Sync error: \(error.localizedDescription)\(hint)", active: false)
    }

    private func reuploadAll() {
        guard let store else { return }
        p.digests = [:]
        engine.state.add(pendingRecordZoneChanges: store.notes.map { .saveRecord(recordID($0.id.uuidString)) })
        store.resyncAttachments()
    }

    func refreshAccountStatus() async {
        let status = try? await container.accountStatus()
        switch status {
        case .available: store?.setSyncStatus("Synced with iCloud", active: true)
        case .noAccount: store?.setSyncStatus("Sign in to iCloud in System Settings to sync", active: false)
        case .restricted: store?.setSyncStatus("iCloud is restricted on this device", active: false)
        default: store?.setSyncStatus("iCloud is unavailable right now", active: false)
        }
    }

    /// Coalesced: the state file holds every record's system fields, so writing it per record was O(n²) on first sync.
    private func save() {
        guard !saveScheduled else { return }
        saveScheduled = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            self?.persistNow()
        }
    }

    /// Serial queue: writes land in order, so an older snapshot never overwrites a newer one.
    private static let io = DispatchQueue(label: "com.levensailor.dear.sync-state", qos: .utility)

    /// `wait` blocks until the file is written (used when the app goes inactive or quits).
    func persistNow(wait: Bool = false) {
        saveScheduled = false
        let snapshot = p
        let url = fileURL
        let work = {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: url, options: .atomic)
                NoteStore.protect(url)
            }
        }
        if wait { Self.io.sync(execute: work) } else { Self.io.async(execute: work) }
    }

    private func digest(_ n: Note, pinned: Bool) -> String {
        var h = SHA256()
        h.update(data: Data("\(n.path)\u{0}\(pinned)\u{0}".utf8))
        h.update(data: Data(n.body.utf8))
        return h.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func attachmentDigest(_ a: NoteAttachment) -> String { "\(a.size)-\(Int(a.modified.timeIntervalSince1970))" }

    private func archive(_ rec: CKRecord) -> Data {
        let a = NSKeyedArchiver(requiringSecureCoding: true)
        rec.encodeSystemFields(with: a)
        a.finishEncoding()
        return a.encodedData
    }

    private func restore(_ data: Data?) -> CKRecord? {
        guard let data, let u = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        u.requiresSecureCoding = true
        return CKRecord(coder: u)
    }
}
