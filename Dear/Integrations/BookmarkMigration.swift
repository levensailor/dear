import Foundation

/// One-time migration from legacy Chrome Bookmarks notes (`Bookmarks/...`) into Raindrop.io.
/// Foundation-only core so `DearTests` compiles and tests it directly.
enum BookmarkMigration {
    static let noticeDismissedKey = "dear.bookmarks.retiredNoticeDismissed"
    static let migrationDoneKey = "dear.bookmarks.migrationDone"

    struct LegacyNote: Equatable {
        var id: UUID
        var path: String
        var body: String
        var folder: String
        var title: String
        var url: String
    }

    struct Result: Equatable {
        var imported: Int
        var skipped: Int
        var collectionsCreated: Int
    }

    /// Finds non-trashed notes under `legacyRoot` that have a valid http(s) URL and are not yet linked to Raindrop.
    static func legacyNotes(from notes: [Raindrop.SyncNote], legacyRoot: String = "Bookmarks") -> [LegacyNote] {
        notes.compactMap { note in
            guard !note.trashed, !BookmarkSync.isMarkerPath(note.path) else { return nil }
            let folder = folderOf(note.path)
            guard folder == legacyRoot || folder.hasPrefix(legacyRoot + "/") else { return nil }
            guard !Raindrop.hasStamp(note.body) else { return nil }
            let parsed = BookmarkSync.parse(note.body)
            let url = parsed.url.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let u = URL(string: url), let scheme = u.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
            let title = parsed.title.isEmpty ? url : parsed.title
            return LegacyNote(id: note.id, path: note.path, body: note.body, folder: folder, title: title, url: url)
        }
    }

    /// Batch-imports legacy bookmark notes into Raindrop (at most 100 per request, throttled),
    /// preserving the folder hierarchy as collections and linking each note to its new raindrop
    /// so re-running creates no duplicates. `notes` is every note in the library: the host only lists Raindrop notes,
    /// and the legacy `Bookmarks/...` notes are outside that folder.
    @MainActor
    static func run(client: Raindrop.Client, host: RaindropHost, notes allNotes: [Raindrop.SyncNote], legacyRoot: String = "Bookmarks", raindropRoot: String = "Raindrop") async throws -> Result {
        let candidates = legacyNotes(from: allNotes, legacyRoot: legacyRoot)
        guard !candidates.isEmpty else { return Result(imported: 0, skipped: 0, collectionsCreated: 0) }

        // Existing Raindrop collections by lowercased path, with the path as the planner spells it.
        let existingCollections = try await client.collections()
        var pathToID: [String: Int] = [:]
        var canonical: [String: String] = [:]
        for (path, id) in Raindrop.collectionPaths(existingCollections) {
            pathToID[path.lowercased()] = id
            canonical[path.lowercased()] = path
        }

        // Collect all unique relative folder paths needed, shallowest first.
        var neededPaths = Set<String>()
        for note in candidates {
            let rel = BookmarkSync.relative(note.folder, root: legacyRoot)
            guard !rel.isEmpty else { continue }
            var current = ""
            for part in rel.split(separator: "/").map(String.init) {
                current = current.isEmpty ? part : "\(current)/\(part)"
                neededPaths.insert(current)
            }
        }
        let sortedPaths = neededPaths.sorted { a, b in
            let da = a.split(separator: "/").count
            let db = b.split(separator: "/").count
            return da != db ? da < db : a.localizedCaseInsensitiveCompare(b) == .orderedAscending
        }

        var collectionsCreated = 0
        for relPath in sortedPaths {
            if pathToID[relPath.lowercased()] != nil { continue }
            let parts = relPath.split(separator: "/").map(String.init)
            let name = Raindrop.folderTitle(parts.last ?? relPath)
            let parentRel = parts.dropLast().joined(separator: "/")
            let parentID = parentRel.isEmpty ? nil : pathToID[parentRel.lowercased()]
            let newID = try await client.createCollection(name, parent: parentID)
            pathToID[relPath.lowercased()] = newID
            let parentPath = parentRel.isEmpty ? "" : (canonical[parentRel.lowercased()] ?? parentRel)
            canonical[relPath.lowercased()] = parentPath.isEmpty ? name : "\(parentPath)/\(name)"
            collectionsCreated += 1
        }

        // Fetch existing Raindrop items to avoid creating duplicates on re-run.
        let existingItems = try await client.all(0)
        var existingByKey: [String: Int] = [:]
        for item in existingItems {
            let key = dedupeKey(url: item.link, collection: item.collection)
            if existingByKey[key] == nil { existingByKey[key] = item.id }
        }

        // Track raindrop IDs already linked to a note in Dear.
        var linkedIDs = Set<Int>()
        for note in allNotes where !note.trashed {
            if let stamp = Raindrop.parse(note.body).stamp, let id = Int(stamp.id) {
                linkedIDs.insert(id)
            }
        }

        var toCreate: [(note: LegacyNote, relFolder: String, collectionID: Int, fields: Raindrop.Fields)] = []
        var toLinkExisting: [(note: LegacyNote, relFolder: String, raindropID: Int, fields: Raindrop.Fields)] = []
        var skipped = 0

        for note in candidates {
            let legacyRel = BookmarkSync.relative(note.folder, root: legacyRoot)
            let collectionID = legacyRel.isEmpty ? Raindrop.unsorted : (pathToID[legacyRel.lowercased()] ?? Raindrop.unsorted)
            let rel = collectionID == Raindrop.unsorted ? "" : (canonical[legacyRel.lowercased()] ?? legacyRel)
            let fields = Raindrop.Fields(title: note.title, url: note.url, tags: [], excerpt: "", note: "", highlights: [])
            let key = dedupeKey(url: fields.url, collection: collectionID)
            if let existingID = existingByKey[key] {
                if linkedIDs.contains(existingID) {
                    skipped += 1
                } else {
                    linkedIDs.insert(existingID)
                    toLinkExisting.append((note, rel, existingID, fields))
                }
            } else {
                toCreate.append((note, rel, collectionID, fields))
            }
        }

        // Batch-create new raindrops (<= 100 per request).
        let createdIDs = try await client.createBatch(toCreate.map { ($0.fields, $0.collectionID) })
        var imported = 0

        for (entry, raindropID) in zip(toCreate, createdIDs) {
            linkNote(entry.note, relFolder: entry.relFolder, raindropID: raindropID, fields: entry.fields, raindropRoot: raindropRoot, host: host)
            imported += 1
        }
        for entry in toLinkExisting {
            linkNote(entry.note, relFolder: entry.relFolder, raindropID: entry.raindropID, fields: entry.fields, raindropRoot: raindropRoot, host: host)
            skipped += 1
        }

        return Result(imported: imported, skipped: skipped, collectionsCreated: collectionsCreated)
    }

    @MainActor
    private static func linkNote(_ note: LegacyNote, relFolder: String, raindropID: Int, fields: Raindrop.Fields, raindropRoot: String, host: RaindropHost) {
        let targetFolder = relFolder.isEmpty ? raindropRoot : "\(raindropRoot)/\(relFolder)"
        let clean = Raindrop.normalize(fields)
        let base = Raindrop.noteHash(folderPath: relFolder, fields: clean)
        let body = Raindrop.compose(clean, stamp: Raindrop.Stamp(id: String(raindropID), base: base, folder: relFolder))
        let baseName = ((note.path as NSString).lastPathComponent as NSString).deletingPathExtension
        let targetPath = host.uniquePath(folder: targetFolder, base: baseName)
        host.save(id: note.id, path: targetPath, body: body)
    }

    private static func folderOf(_ path: String) -> String {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        return parts.count > 1 ? parts.dropLast().joined(separator: "/") : ""
    }

    private static func dedupeKey(url: String, collection: Int) -> String {
        "\(collection)\u{0}\(url.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
    }
}
