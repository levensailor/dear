import Foundation
import CloudKit
import CryptoKit
import os
#if canImport(Security)
import Security
#endif

/// Mirrors the local markdown files into the user's private CloudKit database.
/// It uses whichever iCloud account the device is signed into; iCloud Drive does not need to be on.
/// One CKRecord per note, in a custom zone. Record name = the note's stable UUID.
@MainActor
final class CloudSync: CKSyncEngineDelegate {
    nonisolated static let containerID = "iCloud.com.levensailor.dear"
    private static let recordType = "Note"
    private static let attachmentType = "Attachment"
    private static let linkType = "ExternalLink"
    private static let cardType = "KanbanCard"
    private static let nodeType = "MindMapNode"
    private static let connectionType = "MindMapConnection"
    private static let statementType = "Statement"
    private static let promptProjectType = "PromptProject"
    private static let promptSecretType = "PromptSecret"

    struct Persisted: Codable {
        var engine: CKSyncEngine.State.Serialization?
        var systemFields: [String: Data] = [:]
        var digests: [String: String] = [:]
        /// Per note: hash of the text last agreed with the server (sent or received), to tell real conflicts apart.
        var bodyBase: [String: String] = [:]
        var restoredHistoricalNotes = false
        /// Card records read once since the store that holds them was added.
        var restoredKanbanCards = false
        /// Mind map node records read once. A version before mind maps skipped them, and the engine will not send them again.
        var restoredMindMapNodes = false
        /// Mind map connection records read once. A version before connections skipped them, and the engine will not send them again.
        var restoredMindMapConnections = false
        /// Prompt project and secret records read once.
        var restoredPromptRecords = false

        init() {}

        // Missing or newer fields must not reset the whole sync state (that would re-download everything).
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            engine = try? c.decodeIfPresent(CKSyncEngine.State.Serialization.self, forKey: .engine)
            systemFields = (try? c.decodeIfPresent([String: Data].self, forKey: .systemFields)) ?? [:]
            digests = (try? c.decodeIfPresent([String: String].self, forKey: .digests)) ?? [:]
            bodyBase = (try? c.decodeIfPresent([String: String].self, forKey: .bodyBase)) ?? [:]
            restoredHistoricalNotes = (try? c.decodeIfPresent(Bool.self, forKey: .restoredHistoricalNotes)) ?? false
            restoredKanbanCards = (try? c.decodeIfPresent(Bool.self, forKey: .restoredKanbanCards)) ?? false
            restoredMindMapNodes = (try? c.decodeIfPresent(Bool.self, forKey: .restoredMindMapNodes)) ?? false
            restoredMindMapConnections = (try? c.decodeIfPresent(Bool.self, forKey: .restoredMindMapConnections)) ?? false
            restoredPromptRecords = (try? c.decodeIfPresent(Bool.self, forKey: .restoredPromptRecords)) ?? false
        }
    }

    /// The engine's state on its own. It changes after every fetch, and the record file is far too big to write that often.
    private struct EngineFile: Codable {
        var engine: CKSyncEngine.State.Serialization?
    }

    /// What the engine file holds now. Only the `io` queue touches it.
    private final class EngineCopy: @unchecked Sendable {
        var data: Data?
    }

    /// The record file also holds the engine state from when it was written, so the file written last has the newest one.
    /// That covers a quit between the two writes, and an older Dear that writes only the record file. Without readable
    /// records the engine file is ignored: an engine that believes it has fetched everything would leave them missing.
    private static func load(records: URL, engine: URL) -> Persisted {
        guard let data = try? Data(contentsOf: records), var saved = try? JSONDecoder().decode(Persisted.self, from: data) else { return Persisted() }
        if written(engine) >= written(records), let data = try? Data(contentsOf: engine),
           let own = try? JSONDecoder().decode(EngineFile.self, from: data) { saved.engine = own.engine }
        return saved
    }

    private static func written(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
    }

    /// Creating a CKContainer without the iCloud entitlement raises an exception, so check first.
    nonisolated static var isEntitled: Bool {
        if NoteStore.demoLibrary != nil { return false }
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
    private let engineURL: URL
    /// What sync knows about each record. Any change to it marks the record file for writing. Its `engine` is only for the file.
    private var p: Persisted { didSet { recordsDirty = true } }
    private var recordsDirty = false
    private var engineState: CKSyncEngine.State.Serialization? { didSet { engineDirty = true } }
    private var engineDirty = false
    private let engineCopy = EngineCopy()
    private var inflight: [String: String] = [:]
    private var inflightBase: [String: String] = [:]
    private var saveScheduled = false
    private var engine: CKSyncEngine!
    /// Set when the server refuses Attachment records because the type is missing from the Production schema.
    /// Until then, attachments are not re-uploaded every minute only to be refused again.
    private var attachmentsBlockedUntil: Date?
    /// Set when the server refuses the new KanbanCard fields because Production has not been deployed yet.
    /// Cards keep their unsent changes in KanbanStore and go again once the block expires.
    private var cardsBlockedUntil: Date?
    private var inflightCards: [String: Int] = [:]
    /// Set when the server refuses MindMapNode records because Production has not been deployed yet.
    private var nodesBlockedUntil: Date?
    private var inflightNodes: [String: Int] = [:]
    /// Set when the server refuses MindMapConnection records because Production has not been deployed yet.
    private var linksBlockedUntil: Date?
    private var inflightLinks: [String: Int] = [:]
    /// Set when the server refuses PromptProject or PromptSecret records because Production has not been deployed yet.
    private var promptsBlockedUntil: Date?
    private var pendingLinks: [String: (ExternalLink, String)] = [:]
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
        engineURL = NoteStore.supportDir.appendingPathComponent("engine-" + stateName)
        p = Self.load(records: fileURL, engine: engineURL)
        engineState = p.engine
        var config = CKSyncEngine.Configuration(database: container.privateCloudDatabase,
                                                stateSerialization: engineState, delegate: self)
        config.automaticallySync = true
        engine = CKSyncEngine(config)
        store.kanban.awaitingRestore = !p.restoredKanbanCards
        if engineState == nil {
            engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
        }
        Task { await refreshAccountStatus() }
    }

    // MARK: Called by NoteStore

    func noteChanged(_ n: Note, pinned: Bool) {
        let name = n.id.uuidString
        if p.digests[name] == digest(n, pinned: pinned) { return }
        engine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID(name))])
        enqueueCompanions(n)
    }

    /// The link record uses `link-` plus the note id. The note already owns the bare UUID.
    func linkChanged(_ id: UUID, _ link: ExternalLink?, kind: String) {
        let name = "link-\(id.uuidString)"
        if let link, ["github", "gitlab", "dev", "readwise"].contains(kind) {
            pendingLinks[name] = (link, kind)
            engine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID(name))])
        } else {
            pendingLinks[name] = nil
            engine.state.add(pendingRecordZoneChanges: [.deleteRecord(recordID(name))])
        }
    }

    private func enqueueCompanions(_ n: Note) {
        let kind = CloudSchema.kind(path: n.path, body: n.body)
        if kind == "repo" || kind == "dev" {
            engine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID("link-\(n.id.uuidString)"))])
        }
        if kind == "account" {
            for point in Accounts.history(in: n.body) {
                engine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID("\(n.id.uuidString):\(point.period)"))])
            }
        }
    }

    /// A Kanban card changed on this device. Its record carries only the field groups that changed.
    func cardChanged(_ id: String) {
        if cardsBlocked { return }
        engine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID(id))])
    }

    /// A mind map node changed on this device. Its record carries only the field groups that changed.
    func nodeChanged(_ id: String) {
        if nodesBlocked { return }
        engine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID(id))])
    }

    /// A mind map connection changed on this device. Its record carries only the field groups that changed.
    func connectionChanged(_ id: String) {
        if linksBlocked { return }
        engine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID(id))])
    }

    func promptChanged(_ id: UUID) {
        if promptsBlocked { return }
        engine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID(PromptStore.projectRecordName(id)))])
    }

    func promptSecretChanged(_ id: UUID, _ path: String) {
        if promptsBlocked { return }
        engine.state.add(pendingRecordZoneChanges: [.saveRecord(recordID(PromptStore.secretRecordName(id, path)))])
    }

    func cardDeleted(_ id: String) {
        p.systemFields[id] = nil
        p.digests[id] = nil
        save()
        engine.state.add(pendingRecordZoneChanges: [.deleteRecord(recordID(id))])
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

    /// Whether iCloud has sent or accepted any record, so this library is not a first sign-in.
    var knowsRecords: Bool { !p.systemFields.isEmpty }

    /// Pulls server changes before an integration rewrites notes another device may have created or edited.
    func catchUp() async throws {
        try await engine.fetchChanges()
    }

    func fetch() {
        guard store?.isLoaded == true, fetchTask == nil else { return }
        fetchTask = Task { [weak self] in
            guard let self else { return }
            defer { fetchTask = nil }
            do {
                try await engine.fetchChanges()
                store?.considerWelcome()
                if !p.restoredKanbanCards { try await restoreKanbanCards() }
                store?.kanban.scheduleReconcile()
                if !p.restoredMindMapNodes { try await restoreMindMapNodes() }
                if !p.restoredMindMapConnections { try await restoreMindMapConnections() }
                store?.mindmap.scheduleReconcile()
                if !p.restoredPromptRecords { try await restorePromptRecords() }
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

    private static let cardKeys = ["board", "lane", "rank", "title", "text", "rev", "trashed", "modified"]

    /// Reads every KanbanCard record once. A version before card records existed folded fetched cards into the
    /// board note, so the engine will not deliver those records again, and the card store needs them before it
    /// imports old boards. The engine's cursor and queued writes are left as they are.
    private func restoreKanbanCards() async throws {
        var token: CKServerChangeToken?
        while true {
            let page = try await container.privateCloudDatabase.recordZoneChanges(
                inZoneWith: zoneID, since: token, desiredKeys: Self.cardKeys, resultsLimit: 200)
            try Task.checkCancellation()
            guard let store else { return }
            for (recordID, result) in page.modificationResultsByID {
                guard let record = try? result.get().record, record.recordType == Self.cardType, let card = Self.card(from: record) else { continue }
                p.systemFields[recordID.recordName] = archive(record)
                store.kanban.remote(card)
            }
            if !page.moreComing { break }
            token = page.changeToken
        }
        p.restoredKanbanCards = true
        save()
        store?.kanban.restored()
    }

    private static let nodeKeys = ["board", "parent", "rank", "title", "collapsed", "color", "rev", "trashed", "modified"]

    /// Reads every MindMapNode record once, for a device that ran a version before mind maps. The engine's cursor
    /// and queued writes are left as they are.
    private func restoreMindMapNodes() async throws {
        var token: CKServerChangeToken?
        while true {
            let page = try await container.privateCloudDatabase.recordZoneChanges(
                inZoneWith: zoneID, since: token, desiredKeys: Self.nodeKeys, resultsLimit: 200)
            try Task.checkCancellation()
            guard let store else { return }
            for (recordID, result) in page.modificationResultsByID {
                guard let record = try? result.get().record, record.recordType == Self.nodeType, let node = Self.node(from: record) else { continue }
                p.systemFields[recordID.recordName] = archive(record)
                store.mindmap.remote(node)
            }
            if !page.moreComing { break }
            token = page.changeToken
        }
        p.restoredMindMapNodes = true
        save()
    }

    private static let connectionKeys = ["board", "fromNode", "toNode", "title", "curveX", "curveY", "startMarker", "endMarker", "lineWidth", "dashed",
                                         "color", "rev", "trashed", "modified"]

    /// Reads every MindMapConnection record once, for a device that ran a version before connections.
    private func restoreMindMapConnections() async throws {
        var token: CKServerChangeToken?
        while true {
            let page = try await container.privateCloudDatabase.recordZoneChanges(
                inZoneWith: zoneID, since: token, desiredKeys: Self.connectionKeys, resultsLimit: 200)
            try Task.checkCancellation()
            guard let store else { return }
            for (recordID, result) in page.modificationResultsByID {
                guard let record = try? result.get().record, record.recordType == Self.connectionType, let link = Self.connection(from: record) else { continue }
                p.systemFields[recordID.recordName] = archive(record)
                store.mindmap.remoteLink(link)
            }
            if !page.moreComing { break }
            token = page.changeToken
        }
        p.restoredMindMapConnections = true
        save()
    }

    /// Reads PromptProject and PromptSecret records once so a new device gets every project's menus and secrets.
    private func restorePromptRecords() async throws {
        var token: CKServerChangeToken?
        while true {
            let page = try await container.privateCloudDatabase.recordZoneChanges(
                inZoneWith: zoneID, since: token, desiredKeys: ["note", "config", "path", "value", "modified"], resultsLimit: 200)
            try Task.checkCancellation()
            guard store != nil else { return }
            for (_, result) in page.modificationResultsByID {
                guard let record = try? result.get().record else { continue }
                if record.recordType == Self.promptProjectType { applyPromptProject(record) }
                if record.recordType == Self.promptSecretType { applyPromptSecret(record) }
            }
            if !page.moreComing { break }
            token = page.changeToken
        }
        p.restoredPromptRecords = true
        save()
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
                inZoneWith: zoneID, since: token, desiredKeys: ["path", "body", "modified", "pinned", "board", "lane", "rank", "title", "text", "rev", "trashed", "parent", "collapsed", "color",
                                                 "offsetX", "offsetY", "floating"] + Self.connectionKeys, resultsLimit: 100)
            try Task.checkCancellation()
            guard let store else { return }
            deletedDuringRestore.formUnion(page.deletions.map(\.recordID))
            let pendingDeletes = Set(engine.state.pendingRecordZoneChanges.compactMap { change -> CKRecord.ID? in
                if case .deleteRecord(let id) = change { return id }
                return nil
            })
            for (recordID, result) in page.modificationResultsByID {
                guard let id = UUID(uuidString: recordID.recordName), store.note(id) == nil, store.kanban.card(recordID.recordName) == nil, store.mindmap.node(recordID.recordName) == nil,
                      store.mindmap.connection(recordID.recordName) == nil,
                      !pendingDeletes.contains(recordID), !deletedDuringRestore.contains(recordID) else { continue }
                let record = try result.get().record
                if [Self.recordType, Self.cardType, Self.nodeType, Self.connectionType].contains(record.recordType) { applyRemote(record) }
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
            engineState = e.stateSerialization
            save()
        case .accountChange(let e):
            fetchTask?.cancel()
            switch e.changeType {
            case .signIn:
                reuploadAll()
            case .signOut, .switchAccounts:
                p = Persisted()
                engineState = nil
                store?.kanban.awaitingRestore = true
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
                applyRemoteDeletion(name, type: d.recordType)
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
            rec["noteRef"] = CKRecord.Reference(recordID: recordID(a.noteID.uuidString), action: .none)
            rec["name"] = a.name as CKRecordValue
            rec["file"] = CKAsset(fileURL: a.url)
            inflight[rid.recordName] = attachmentDigest(a)
            return rec
        }
        if rid.recordName.hasPrefix("prompt-secret-") { return promptSecretRecord(rid) }
        if rid.recordName.hasPrefix("prompt-") { return promptProjectRecord(rid) }
        if rid.recordName.hasPrefix("link-") { return linkRecord(rid) }
        if rid.recordName.contains(":") { return statementRecord(rid) }
        guard let store else { return nil }
        if let id = UUID(uuidString: rid.recordName), let n = store.note(id) {
            return noteRecord(rid, n, store)
        }
        if let card = store.kanban.card(rid.recordName) {
            guard !cardsBlocked else { return nil }
            return cardRecord(rid, card, fields: store.kanban.fieldsToSend(card.id))
        }
        if let node = store.mindmap.node(rid.recordName) {
            guard !nodesBlocked else { return nil }
            return nodeRecord(rid, node, fields: store.mindmap.fieldsToSend(node.id))
        }
        if let link = store.mindmap.connection(rid.recordName) {
            guard !linksBlocked else { return nil }
            return connectionRecord(rid, link, fields: store.mindmap.linkFieldsToSend(link.id))
        }
        return nil
    }

    private func noteRecord(_ rid: CKRecord.ID, _ n: Note, _ store: NoteStore) -> CKRecord {
        let pinned = store.isPinned(n)
        let rec = restore(p.systemFields[rid.recordName]) ?? CKRecord(recordType: Self.recordType, recordID: rid)
        rec["path"] = n.path as CKRecordValue
        rec["body"] = n.body as CKRecordValue
        rec["modified"] = n.modified as CKRecordValue
        rec["pinned"] = (pinned ? 1 : 0) as CKRecordValue
        CloudSchema.fill(rec, note: n, pinned: pinned)
        inflight[rid.recordName] = digest(n, pinned: pinned)
        inflightBase[rid.recordName] = Conflict.hash(n.body)
        return rec
    }

    private func linkRecord(_ rid: CKRecord.ID) -> CKRecord? {
        let raw = String(rid.recordName.dropFirst(5))
        guard let id = UUID(uuidString: raw), let note = store?.note(id) else { return nil }
        let pending = pendingLinks[rid.recordName]
        let full = pending?.0.fullName ?? RepoSources.repoPath(note.body)
        let name = full.isEmpty ? note.title : full
        guard !name.isEmpty else { return nil }
        let rec = restore(p.systemFields[rid.recordName]) ?? CKRecord(recordType: Self.linkType, recordID: rid)
        rec["note"] = CKRecord.Reference(recordID: recordID(id.uuidString), action: .none)
        rec["fullName"] = name as CKRecordValue
        rec["externalID"] = (pending?.0.externalID ?? name) as CKRecordValue
        rec["target"] = (pending?.0.target ?? "") as CKRecordValue
        let cloudKind = pending?.1 ?? CloudSchema.kind(path: note.path, body: note.body)
        let repoHost = note.body.contains("\"host\":\"gitlab\"") ? "gitlab" : "github"
        rec["host"] = (cloudKind == "repo" ? repoHost : cloudKind) as CKRecordValue
        rec["kind"] = (cloudKind == "repo" ? repoHost : cloudKind) as CKRecordValue
        rec["hidden"] = ((pending?.0.hidden == true || NotePaths.isTrashed(note.path)) ? 1 : 0) as CKRecordValue
        if let detail = pending?.0.detail { rec["detail"] = detail as CKRecordValue }
        if let created = pending?.0.created { rec["created"] = created as CKRecordValue }
        if let updated = pending?.0.updated { rec["updated"] = updated as CKRecordValue }
        return rec
    }

    private func statementRecord(_ rid: CKRecord.ID) -> CKRecord? {
        let parts = rid.recordName.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, let id = UUID(uuidString: parts[0]), let note = store?.note(id),
              let point = Accounts.history(in: note.body).first(where: { $0.period == parts[1] }) else { return nil }
        let rec = restore(p.systemFields[rid.recordName]) ?? CKRecord(recordType: Self.statementType, recordID: rid)
        rec["account"] = CKRecord.Reference(recordID: recordID(id.uuidString), action: .none)
        rec["period"] = parts[1] as CKRecordValue
        rec["amount"] = point.amount as CKRecordValue
        let plaid = Set(Accounts.field("plaid_months", in: note.body).split(separator: ",").map(String.init))
        rec["source"] = (plaid.contains(parts[1]) ? "plaid" : "gmail") as CKRecordValue
        return rec
    }

    /// A new record gets every field. A known record, restored from its system fields, gets only the groups that
    /// changed, so the server keeps fields another device wrote since.
    private func cardRecord(_ rid: CKRecord.ID, _ card: Kanban.Card, fields: Set<Kanban.Field>) -> CKRecord {
        let existing = restore(p.systemFields[rid.recordName])
        let rec = existing ?? CKRecord(recordType: Self.cardType, recordID: rid)
        let groups = existing == nil ? Set(Kanban.Field.allCases) : fields
        rec["board"] = CKRecord.Reference(recordID: recordID(card.board.uppercased()), action: .none)
        rec["rev"] = card.rev as CKRecordValue
        rec["modified"] = Date(timeIntervalSince1970: Double(card.modified) / 1000) as CKRecordValue
        if groups.contains(.placement) {
            rec["lane"] = card.lane as CKRecordValue
            rec["rank"] = card.rank as CKRecordValue
        }
        if groups.contains(.title) { rec["title"] = card.title as CKRecordValue }
        if groups.contains(.text) { rec["text"] = card.text as CKRecordValue }
        if groups.contains(.trashed) { rec["trashed"] = card.trashed as CKRecordValue }
        inflightCards[rid.recordName] = store?.kanban.currentGeneration(card.id)
        return rec
    }

    private static func card(from rec: CKRecord) -> Kanban.Card? {
        guard let lane = rec["lane"] as? String, !lane.isEmpty,
              let board = (rec["board"] as? CKRecord.Reference)?.recordID.recordName else { return nil }
        let title = (rec["title"] as? String).map(Kanban.clean) ?? ""
        let rank = rec["rank"] as? String ?? ""
        return Kanban.Card(id: rec.recordID.recordName, board: board.uppercased(), lane: lane,
                           rank: Kanban.validRank(rank) ? rank : "", title: title.isEmpty ? Kanban.newCardTitle : title,
                           text: rec["text"] as? String ?? "", rev: (rec["rev"] as? NSNumber)?.intValue ?? 1,
                           trashed: (rec["trashed"] as? NSNumber)?.int64Value ?? 0,
                           modified: (rec["modified"] as? Date).map { Int64(($0.timeIntervalSince1970 * 1000).rounded()) } ?? 0)
    }

    /// Like a card: a new record gets every field, a known one only the groups that changed. A new record leaves out an
    /// automatic position, so maps keep saving where the position fields are not deployed yet.
    private func nodeRecord(_ rid: CKRecord.ID, _ node: MindMap.Node, fields: Set<MindMap.Field>) -> CKRecord {
        let existing = restore(p.systemFields[rid.recordName])
        let rec = existing ?? CKRecord(recordType: Self.nodeType, recordID: rid)
        let groups = existing == nil ? MindMap.changedFields(nil, node).union(fields) : fields
        rec["board"] = CKRecord.Reference(recordID: recordID(node.board.uppercased()), action: .none)
        rec["rev"] = node.rev as CKRecordValue
        rec["modified"] = Date(timeIntervalSince1970: Double(node.modified) / 1000) as CKRecordValue
        if groups.contains(.placement) {
            rec["parent"] = node.parent as CKRecordValue
            rec["rank"] = node.rank as CKRecordValue
        }
        if groups.contains(.title) { rec["title"] = node.title as CKRecordValue }
        if groups.contains(.collapsed) { rec["collapsed"] = (node.collapsed ? 1 : 0) as CKRecordValue }
        if groups.contains(.color) { rec["color"] = node.color as CKRecordValue }
        if groups.contains(.trashed) { rec["trashed"] = node.trashed as CKRecordValue }
        if groups.contains(.position) {
            rec["offsetX"] = node.dx as CKRecordValue
            rec["offsetY"] = node.dy as CKRecordValue
            rec["floating"] = (node.floating ? 1 : 0) as CKRecordValue
        }
        inflightNodes[rid.recordName] = store?.mindmap.currentGeneration(node.id)
        return rec
    }

    /// A node record from iCloud. A record without a board reference is not drawn, and one with no offset is laid out
    /// automatically.
    static func node(from rec: CKRecord) -> MindMap.Node? {
        guard let board = (rec["board"] as? CKRecord.Reference)?.recordID.recordName, !board.isEmpty else { return nil }
        let title = (rec["title"] as? String).map(MindMap.cleanTitle) ?? ""
        let rank = rec["rank"] as? String ?? ""
        let node = MindMap.Node(id: rec.recordID.recordName, board: board.uppercased(), parent: rec["parent"] as? String ?? "",
                                rank: Kanban.validRank(rank) ? rank : "", title: title.isEmpty ? MindMap.newNodeTitle : title,
                                collapsed: ((rec["collapsed"] as? NSNumber)?.int64Value ?? 0) != 0,
                                color: MindMap.cleanColor(rec["color"] as? String ?? ""),
                                rev: (rec["rev"] as? NSNumber)?.intValue ?? 1,
                                trashed: (rec["trashed"] as? NSNumber)?.int64Value ?? 0,
                                modified: (rec["modified"] as? Date).map { Int64(($0.timeIntervalSince1970 * 1000).rounded()) } ?? 0)
        return MindMap.positioned(node, dx: (rec["offsetX"] as? NSNumber)?.doubleValue ?? 0, dy: (rec["offsetY"] as? NSNumber)?.doubleValue ?? 0,
                                  floating: ((rec["floating"] as? NSNumber)?.int64Value ?? 0) != 0)
    }

    /// Like a node: a new record gets every field, a known one only the groups that changed.
    private func connectionRecord(_ rid: CKRecord.ID, _ link: MindMap.Connection, fields: Set<MindMap.ConnectionField>) -> CKRecord {
        let existing = restore(p.systemFields[rid.recordName])
        let rec = existing ?? CKRecord(recordType: Self.connectionType, recordID: rid)
        let groups = existing == nil ? Set(MindMap.ConnectionField.allCases) : fields
        rec["board"] = CKRecord.Reference(recordID: recordID(link.board.uppercased()), action: .none)
        rec["rev"] = link.rev as CKRecordValue
        rec["modified"] = Date(timeIntervalSince1970: Double(link.modified) / 1000) as CKRecordValue
        if groups.contains(.ends) {
            rec["fromNode"] = link.from as CKRecordValue
            rec["toNode"] = link.to as CKRecordValue
        }
        if groups.contains(.title) { rec["title"] = link.title as CKRecordValue }
        if groups.contains(.curve) {
            rec["curveX"] = link.curveX as CKRecordValue
            rec["curveY"] = link.curveY as CKRecordValue
        }
        if groups.contains(.style) {
            rec["startMarker"] = link.startMarker as CKRecordValue
            rec["endMarker"] = link.endMarker as CKRecordValue
            rec["lineWidth"] = link.width as CKRecordValue
            rec["dashed"] = (link.dashed ? 1 : 0) as CKRecordValue
            rec["color"] = link.color as CKRecordValue
        }
        if groups.contains(.trashed) { rec["trashed"] = link.trashed as CKRecordValue }
        inflightLinks[rid.recordName] = store?.mindmap.currentLinkGeneration(link.id)
        return rec
    }

    /// A connection record from iCloud. One without a board or both ends is not drawn; missing style fields take the defaults.
    static func connection(from rec: CKRecord) -> MindMap.Connection? {
        guard let board = (rec["board"] as? CKRecord.Reference)?.recordID.recordName, !board.isEmpty,
              let from = rec["fromNode"] as? String, !from.isEmpty, let to = rec["toNode"] as? String, !to.isEmpty else { return nil }
        var link = MindMap.newConnection(board: board, from: from, to: to, now: 0, id: rec.recordID.recordName)
        link.title = (rec["title"] as? String).map(Kanban.clean) ?? ""
        link.curveX = (rec["curveX"] as? NSNumber)?.doubleValue ?? 0
        link.curveY = (rec["curveY"] as? NSNumber)?.doubleValue ?? 0
        link.startMarker = MindMap.cleanMarker(rec["startMarker"] as? String ?? "", fallback: link.startMarker)
        link.endMarker = MindMap.cleanMarker(rec["endMarker"] as? String ?? "", fallback: link.endMarker)
        if let width = rec["lineWidth"] as? NSNumber { link.width = MindMap.cleanLinkWidth(width.doubleValue) }
        if let dashed = rec["dashed"] as? NSNumber { link.dashed = dashed.int64Value != 0 }
        link.color = MindMap.cleanLinkColor(rec["color"] as? String ?? "")
        link.rev = (rec["rev"] as? NSNumber)?.intValue ?? 1
        link.trashed = (rec["trashed"] as? NSNumber)?.int64Value ?? 0
        link.modified = (rec["modified"] as? Date).map { Int64(($0.timeIntervalSince1970 * 1000).rounded()) } ?? 0
        return link
    }

    /// A deletion names its record type, so a companion record is never handled as the note it belongs to.
    private func applyRemoteDeletion(_ name: String, type: CKRecord.RecordType) {
        switch type {
        case Self.recordType:
            if let id = UUID(uuidString: name) { store?.applyRemoteDelete(id) }
        case Self.attachmentType:
            store?.applyRemoteAttachmentDelete(name)
        case Self.cardType:
            store?.kanban.remoteDeleted(name)
        case Self.nodeType:
            store?.mindmap.remoteDeleted(name)
        case Self.connectionType:
            store?.mindmap.remoteLinkDeleted(name)
        default:
            break   // Links and statements are rebuilt from their note.
        }
    }

    /// A companion record is rebuilt from local state on top of the server copy. A card first takes a newer server revision.
    private func resolveCompanionConflict(_ server: CKRecord) {
        if server.recordType == Self.cardType, let card = Self.card(from: server) { store?.kanban.conflict(card) }
        if server.recordType == Self.nodeType, let node = Self.node(from: server) { store?.mindmap.conflict(node) }
        if server.recordType == Self.connectionType, let link = Self.connection(from: server) { store?.mindmap.linkConflict(link) }
        engine.state.add(pendingRecordZoneChanges: [.saveRecord(server.recordID)])
    }

    private func applyLink(_ rec: CKRecord) {
        guard let ref = rec["note"] as? CKRecord.Reference,
              let id = UUID(uuidString: ref.recordID.recordName),
              let note = store?.note(id), ((rec["hidden"] as? Int) ?? 0) != 0,
              !NotePaths.isTrashed(note.path) else { return }
        store?.trash(id)
    }

    private func applyCard(_ rec: CKRecord) {
        guard let card = Self.card(from: rec) else { return }
        store?.kanban.remote(card)
    }

    private func applyStatement(_ rec: CKRecord) {
        let parts = rec.recordID.recordName.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2, rec["source"] as? String != "entered",
              let id = UUID(uuidString: parts[0]), let note = store?.note(id),
              let period = rec["period"] as? String, let amount = rec["amount"] as? Double else { return }
        let next = CloudSchema.addGmailMonth(note.body, period: period, amount: amount)
        guard next != note.body, let store else { return }
        store.applyRemote(id: id, path: note.path, body: next, modified: note.modified, pinned: store.isPinned(note), base: base(id.uuidString))
    }

    private func applyRemote(_ rec: CKRecord) {
        let name = rec.recordID.recordName
        p.systemFields[name] = archive(rec)
        if rec.recordType == Self.attachmentType {
            let noteStr = rec["note"] as? String ?? (rec["noteRef"] as? CKRecord.Reference)?.recordID.recordName
            guard let noteStr, let noteID = UUID(uuidString: noteStr), let fname = rec["name"] as? String,
                  let src = (rec["file"] as? CKAsset)?.fileURL,
                  let att = store?.applyRemoteAttachment(noteID: noteID, name: fname, from: src) else { return }
            p.digests[name] = attachmentDigest(att)
            return
        }
        if rec.recordType == Self.linkType {
            applyLink(rec)
            return
        }
        if rec.recordType == Self.cardType {
            applyCard(rec)
            return
        }
        if rec.recordType == Self.nodeType {
            if let node = Self.node(from: rec) { store?.mindmap.remote(node) }
            return
        }
        if rec.recordType == Self.connectionType {
            if let link = Self.connection(from: rec) { store?.mindmap.remoteLink(link) }
            return
        }
        if rec.recordType == Self.statementType {
            applyStatement(rec)
            return
        }
        if rec.recordType == Self.promptProjectType {
            applyPromptProject(rec)
            return
        }
        if rec.recordType == Self.promptSecretType {
            applyPromptSecret(rec)
            return
        }
        guard rec.recordType == Self.recordType, let id = UUID(uuidString: name), let path = rec["path"] as? String, let body = rec["body"] as? String else { return }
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
            if saved.recordType == Self.recordType, let id = UUID(uuidString: name), store?.note(id) == nil {
                engine.state.add(pendingRecordZoneChanges: [.deleteRecord(saved.recordID)])
                continue
            }
            if saved.recordType == Self.cardType { store?.kanban.saved(name, generation: inflightCards.removeValue(forKey: name)) }
            if saved.recordType == Self.nodeType { store?.mindmap.saved(name, generation: inflightNodes.removeValue(forKey: name)) }
            if saved.recordType == Self.connectionType { store?.mindmap.linkSaved(name, generation: inflightLinks.removeValue(forKey: name)) }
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
            if failed.record.recordType == Self.cardType, Self.isMissingSchema(failed.error) {
                cardsBlockedUntil = Date().addingTimeInterval(Self.schemaRetry)
                store?.kanban.blocked("Kanban cards stay on this device until the KanbanCard fields are deployed to the CloudKit Production schema. Retrying every 15 minutes.")
                continue
            }
            if failed.record.recordType == Self.nodeType, Self.isMissingSchema(failed.error) {
                nodesBlockedUntil = Date().addingTimeInterval(Self.schemaRetry)
                store?.mindmap.blocked("Mind map changes stay on this device until the MindMapNode record type is deployed to the CloudKit Production schema. Retrying every 15 minutes.")
                continue
            }
            if failed.record.recordType == Self.connectionType, Self.isMissingSchema(failed.error) {
                linksBlockedUntil = Date().addingTimeInterval(Self.schemaRetry)
                store?.mindmap.blocked("Mind map connections stay on this device until the MindMapConnection record type is deployed to the CloudKit Production schema. Retrying every 15 minutes.")
                continue
            }
            if [Self.promptProjectType, Self.promptSecretType].contains(failed.record.recordType), Self.isMissingSchema(failed.error) {
                promptsBlockedUntil = Date().addingTimeInterval(Self.schemaRetry)
                continue
            }
            if failed.record.recordType != Self.recordType, Self.isMissingSchema(failed.error) { continue }
            switch failed.error.code {
            case .serverRecordChanged:
                guard let server = failed.error.serverRecord else { break }
                p.systemFields[rid.recordName] = archive(server)
                if server.recordType != Self.recordType {
                    resolveCompanionConflict(server)
                    break
                }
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

    private var cardsBlocked: Bool {
        guard let until = cardsBlockedUntil else { return false }
        if Date() < until { return true }
        cardsBlockedUntil = nil
        return false
    }

    private var nodesBlocked: Bool {
        guard let until = nodesBlockedUntil else { return false }
        if Date() < until { return true }
        nodesBlockedUntil = nil
        return false
    }

    private var linksBlocked: Bool {
        guard let until = linksBlockedUntil else { return false }
        if Date() < until { return true }
        linksBlockedUntil = nil
        return false
    }

    private var promptsBlocked: Bool {
        guard let until = promptsBlockedUntil else { return false }
        if Date() < until { return true }
        promptsBlockedUntil = nil
        return false
    }

    private func promptProjectRecord(_ rid: CKRecord.ID) -> CKRecord? {
        guard !promptsBlocked, let id = PromptStore.noteID(fromProjectRecord: rid.recordName),
              let project = store?.prompts.projects[id],
              let data = try? JSONSerialization.data(withJSONObject: project.config),
              let json = String(data: data, encoding: .utf8) else { return nil }
        let rec = restore(p.systemFields[rid.recordName]) ?? CKRecord(recordType: Self.promptProjectType, recordID: rid)
        rec["note"] = CKRecord.Reference(recordID: recordID(id.uuidString), action: .none)
        rec["config"] = json as CKRecordValue
        rec["modified"] = Date(timeIntervalSince1970: Double(project.modified) / 1000) as CKRecordValue
        return rec
    }

    private func promptSecretRecord(_ rid: CKRecord.ID) -> CKRecord? {
        guard !promptsBlocked, let store else { return nil }
        guard let secret = store.prompts.secrets.values.first(where: { PromptStore.secretRecordName($0.noteID, $0.path) == rid.recordName }) else {
            return nil
        }
        let rec = restore(p.systemFields[rid.recordName]) ?? CKRecord(recordType: Self.promptSecretType, recordID: rid)
        rec["note"] = CKRecord.Reference(recordID: recordID(secret.noteID.uuidString), action: .none)
        rec["path"] = secret.path as CKRecordValue
        rec["value"] = secret.value as CKRecordValue
        rec["modified"] = Date(timeIntervalSince1970: Double(secret.modified) / 1000) as CKRecordValue
        return rec
    }

    private func applyPromptProject(_ rec: CKRecord) {
        p.systemFields[rec.recordID.recordName] = archive(rec)
        guard let id = PromptStore.noteID(fromProjectRecord: rec.recordID.recordName),
              let json = rec["config"] as? String,
              let data = json.data(using: .utf8),
              let config = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        let modified = (rec["modified"] as? Date).map { Int64(($0.timeIntervalSince1970 * 1000).rounded()) } ?? 0
        store?.prompts.remoteProject(noteID: id, config: config, modified: modified)
    }

    private func applyPromptSecret(_ rec: CKRecord) {
        p.systemFields[rec.recordID.recordName] = archive(rec)
        guard let path = rec["path"] as? String,
              let note = (rec["note"] as? CKRecord.Reference)?.recordID.recordName,
              let id = UUID(uuidString: note) else { return }
        let modified = (rec["modified"] as? Date).map { Int64(($0.timeIntervalSince1970 * 1000).rounded()) } ?? 0
        store?.prompts.remoteSecret(noteID: id, path: path, value: rec["value"] as? String ?? "", modified: modified)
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
        engine.state.add(pendingRecordZoneChanges: store.kanban.allIDs.map { .saveRecord(recordID($0)) })
        engine.state.add(pendingRecordZoneChanges: store.mindmap.allIDs.map { .saveRecord(recordID($0)) })
        engine.state.add(pendingRecordZoneChanges: store.mindmap.allLinkIDs.map { .saveRecord(recordID($0)) })
        engine.state.add(pendingRecordZoneChanges: store.prompts.projects.keys.map { .saveRecord(recordID(PromptStore.projectRecordName($0))) })
        engine.state.add(pendingRecordZoneChanges: store.prompts.secrets.values.map { .saveRecord(recordID(PromptStore.secretRecordName($0.noteID, $0.path))) })
        store.resyncAttachments()
    }

    func refreshAccountStatus() async {
        let status = try? await container.accountStatus()
        // Without an account there is nothing to read, so old boards import from the note alone.
        if status == .noAccount || status == .restricted, store?.kanban.awaitingRestore == true { store?.kanban.restored() }
        switch status {
        case .available: store?.setSyncStatus("Synced with iCloud", active: true)
        case .noAccount: store?.setSyncStatus("Sign in to iCloud in System Settings to sync", active: false)
        case .restricted: store?.setSyncStatus("iCloud is restricted on this device", active: false)
        default: store?.setSyncStatus("iCloud is unavailable right now", active: false)
        }
    }

    /// Writes what changed within a second. Coalesced: the record file holds every record's system fields, so writing it per
    /// record was O(n²) on first sync.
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

    /// Writes what changed. `wait` blocks until it is on disk (used when the app goes inactive or quits).
    func persistNow(wait: Bool = false) {
        saveScheduled = false
        let records: Persisted? = recordsDirty ? recordFile : nil
        let state: EngineFile? = engineDirty ? EngineFile(engine: engineState) : nil
        let hadRecords = recordsDirty, hadState = engineDirty
        recordsDirty = false
        engineDirty = false
        let recordURL = fileURL, stateURL = engineURL, copy = engineCopy
        let work = { () -> Bool in
            if let records {
                guard let data = try? JSONEncoder().encode(records), (try? data.write(to: recordURL, options: .atomic)) != nil else { return false }
                NoteStore.protect(recordURL)
            }
            if let state {
                let encoder = JSONEncoder()
                encoder.outputFormatting = .sortedKeys
                guard let data = try? encoder.encode(state) else { return false }
                if data == copy.data { return true }
                guard (try? data.write(to: stateURL, options: .atomic)) != nil else { return false }
                NoteStore.protect(stateURL)
                copy.data = data
            }
            return true
        }
        if wait {
            if !Self.io.sync(execute: work) { writeFailed(records: hadRecords, engine: hadState) }
        } else {
            Self.io.async { [weak self] in
                guard !work() else { return }
                Task { @MainActor in self?.writeFailed(records: hadRecords, engine: hadState) }
            }
        }
    }

    private var recordFile: Persisted {
        var file = p
        file.engine = engineState
        return file
    }

    /// Keeps the change marked, so the next write tries again.
    private func writeFailed(records: Bool, engine: Bool) {
        Self.log.error("Could not save the iCloud sync state")
        if records { recordsDirty = true }
        if engine { engineDirty = true }
    }

    private func digest(_ n: Note, pinned: Bool) -> String {
        var h = SHA256()
        h.update(data: Data("v2\u{0}\(n.path)\u{0}\(pinned)\u{0}".utf8))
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

enum CloudSchema {
    static func kind(path: String, body: String) -> String {
        if body.contains(Kanban.anyMarker) { return "kanban" }
        if body.contains(MindMap.boardMarker) { return "mindmap" }
        if body.contains("<!-- dear-repo") { return "repo" }
        if body.contains("<!-- dear-raindrop ") { return "bookmark" }
        if body.contains(ReadwiseModel.marker) { return "readwise" }
        let top = path.split(separator: "/").dropLast().first.map(String.init) ?? ""
        if TopTen.isRoot(top) { return "topten" }
        let name = top.replacingOccurrences(of: #" \d+$"#, with: "", options: .regularExpression)
        switch name {
        case "Skills": return "skill"
        case "GitHub", "GitLab": return "repo"
        case "Dev": return "dev"
        case "Accounts": return "account"
        case "Bookmarks", "Raindrop": return "bookmark"
        case "House": return "house"
        case "Gifts": return "gift"
        case "Songs": return "song"
        case "Lightr": return "lightr"
        case "Inspiration": return "inspiration"
        case "Prompts": return "prompt"
        case "Readwise": return "readwise"
        default: return "note"
        }
    }

    static func snippet(_ body: String) -> String {
        var text = body
        if text.hasPrefix("---"), let end = text.range(of: "\n---", range: text.index(text.startIndex, offsetBy: min(3, text.count))..<text.endIndex) {
            text = String(text[end.upperBound...])
        }
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("#") && !$0.hasPrefix("```") && !$0.hasPrefix("<!--") }
        return String(lines.prefix(3).joined(separator: " ").prefix(140))
    }

    static func fill(_ rec: CKRecord, note: Note, pinned: Bool) {
        rec["title"] = note.title as CKRecordValue
        rec["folder"] = note.folder as CKRecordValue
        rec["kind"] = kind(path: note.path, body: note.body) as CKRecordValue
        rec["tags"] = note.tags as CKRecordValue
        rec["trashed"] = (NotePaths.isTrashed(note.path) ? 1 : 0) as CKRecordValue
        rec["snippet"] = snippet(note.body) as CKRecordValue
        let full = RepoSources.repoPath(note.body)
        if full.contains("/") {
            rec["repoHost"] = (note.body.contains("\"host\":\"gitlab\"") ? "gitlab" : "github") as CKRecordValue
            rec["repoFullName"] = full as CKRecordValue
        }
        _ = pinned
    }

    /// Adds one Gmail month. The typed bill field is left as it is.
    static func addGmailMonth(_ body: String, period: String, amount: Double) -> String {
        guard period.range(of: #"^20\d\d-(0[1-9]|1[0-2])$"#, options: .regularExpression) != nil, amount >= 0, amount <= 100_000 else { return body }
        let known = Accounts.history(in: body)
        if known.contains(where: { $0.period == period }) { return body }
        let typed = Accounts.enteredBill(in: body)
        let line = (known + [(period: period, amount: amount)]).sorted { $0.period < $1.period }
            .map { "\($0.period):\(String(format: "%.2f", $0.amount))" }.joined(separator: ",")
        guard let range = body.range(of: #"bill_history:\s*"[^"]*""#, options: .regularExpression) else { return body }
        let next = body.replacingCharacters(in: range, with: "bill_history: \"\(line)\"")
        return Accounts.enteredBill(in: next) == typed ? next : body
    }

    /// Returns whether the request went through.
    static func mirrorAppearance(_ database: CKDatabase, _ value: EditorAppearance) async -> Bool {
        let record = CKRecord(recordType: "Appearance", recordID: CKRecord.ID(recordName: "Dear-Appearance-fields-v1"))
        record["themeID"] = value.themeID as CKRecordValue
        record["fontName"] = value.fontName as CKRecordValue
        record["fontSize"] = value.fontSize as CKRecordValue
        record["lineSpacing"] = value.lineSpacing as CKRecordValue
        if let data = try? JSONEncoder().encode(value.customThemes), let text = String(data: data, encoding: .utf8) {
            record["customThemes"] = text as CKRecordValue
        }
        if JSONSerialization.isValidJSONObject(value.folderIcons), let data = try? JSONSerialization.data(withJSONObject: value.folderIcons), let text = String(data: data, encoding: .utf8) {
            record["folderIcons"] = text as CKRecordValue
        }
        var records = [record]
        var names = value.userFolders
        for name in value.integrationFolders where !names.contains(name) { names.append(name) }
        for name in value.folderIcons.keys.sorted() where !names.contains(name) { names.append(name) }
        for (index, name) in names.enumerated() where !name.isEmpty {
            let folder = CKRecord(recordType: "Folder", recordID: CKRecord.ID(recordName: name))
            folder["name"] = name as CKRecordValue
            folder["icon"] = (value.folderIcons[name] ?? "") as CKRecordValue
            folder["order"] = Double(index) as CKRecordValue
            folder["kind"] = (value.integrationFolders.contains(name) ? "integration" : "user") as CKRecordValue
            records.append(folder)
        }
        return (try? await database.modifyRecords(saving: records, deleting: [], savePolicy: .changedKeys)) != nil
    }
}
