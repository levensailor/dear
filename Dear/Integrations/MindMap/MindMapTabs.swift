import Foundation

/// One Mind Map integration holds several maps, each a map note in its folder, shown as tabs above the canvas. The web
/// mirrors this file in `web/src/mindmap/tabs.ts`; `shared/mindmap-tabs-fixtures.json` holds outputs both must produce.
extension MindMap {
    /// The top-level folder segment for a folder path.
    static func topFolder(_ folder: String) -> String { folder.split(separator: "/").first.map(String.init) ?? folder }

    /// A map as the tab bar orders it: its note id and its rank, empty for a map saved before tabs.
    struct TabEntry: Equatable, Sendable {
        var id: String
        var rank: String
    }

    /// Tab order. Maps from before tabs have no rank and come first, the folder's original map leading; ranked maps
    /// follow by rank, then by id, so every client shows the same order.
    static func tabPrecedes(_ a: TabEntry, _ b: TabEntry, primary: String) -> Bool {
        let aRanked = Kanban.validRank(a.rank), bRanked = Kanban.validRank(b.rank)
        if aRanked != bRanked { return !aRanked }
        let aID = a.id.uppercased(), bID = b.id.uppercased()
        if !aRanked {
            let key = primary.uppercased()
            if (aID == key) != (bID == key) { return aID == key }
            return Kanban.less(aID, bID)
        }
        return Kanban.byRank((a.rank, aID), (b.rank, bID))
    }

    static func orderedTabs(_ entries: [TabEntry], primary: String) -> [TabEntry] {
        entries.sorted { tabPrecedes($0, $1, primary: primary) }
    }

    /// The rank of a new tab, after every ranked map.
    static func newTabRank(_ entries: [TabEntry]) -> String {
        let last = entries.filter { Kanban.validRank($0.rank) }.max { Kanban.byRank(($0.rank, $0.id.uppercased()), ($1.rank, $1.id.uppercased())) }
        return Kanban.rankBetween(last?.rank, nil)
    }

    /// The default name for a new map, numbered past the names already in use: Mind Map, Mind Map 2, and so on.
    static func newMapName(taken: [String]) -> String {
        let used = Set(taken.map { Kanban.clean($0).lowercased() })
        guard used.contains(defaultMapName.lowercased()) else { return defaultMapName }
        var number = 2
        while used.contains("\(defaultMapName) \(number)".lowercased()) { number += 1 }
        return "\(defaultMapName) \(number)"
    }

    /// The ranks to save so the tab `id` lands at `index` in the new order. Usually only the moved map changes; when a
    /// neighbor has no rank, or two ranks tie, every map whose rank differs from a fresh sequence is saved.
    static func reorderedTabs(_ entries: [TabEntry], primary: String, moving id: String, to index: Int) -> [TabEntry] {
        let order = orderedTabs(entries, primary: primary)
        guard let from = order.firstIndex(where: { $0.id == id }) else { return [] }
        var rest = order
        let moved = rest.remove(at: from)
        let at = min(max(index, 0), rest.count)
        var next = rest
        next.insert(moved, at: at)
        guard next.map(\.id) != order.map(\.id) else { return [] }
        let before = at > 0 ? rest[at - 1] : nil
        let after = at < rest.count ? rest[at] : nil
        let tie = before.flatMap { b in after.map { a in !Kanban.less(b.rank, a.rank) } } ?? false
        if rest.allSatisfy({ Kanban.validRank($0.rank) }), !tie {
            return [TabEntry(id: moved.id, rank: Kanban.rankBetween(before?.rank, after?.rank))]
        }
        return zip(next, Kanban.ranks(next.count)).compactMap { entry, rank in
            entry.rank == rank ? nil : TabEntry(id: entry.id, rank: rank)
        }
    }

    /// The map note with this rank, or nil when the body is not a map or already has it.
    static func reranked(_ body: String, rank: String) -> String? {
        guard var doc = parse(body), doc.rank != rank else { return nil }
        doc.rank = rank
        return Self.body(doc)
    }

    /// The map note as it goes to the Trash, remembering the folder its tab was in.
    static func closed(_ body: String, home: String) -> String? {
        guard var doc = parse(body) else { return nil }
        doc.home = Kanban.clean(home)
        return Self.body(doc)
    }

    /// The map note as it comes back from the Trash into its folder, no longer carrying that folder.
    static func reopened(_ body: String) -> String? {
        guard var doc = parse(body), !doc.home.isEmpty else { return nil }
        doc.home = ""
        return Self.body(doc)
    }

    /// One map note considered when folding separate Mind Map integrations into a single integration's tabs.
    struct MergeMap: Equatable, Sendable {
        var id: String
        var folder: String
        var rank: String
        var home: String
        var trashed: Bool
        var modified: Double
    }

    struct MergeMove: Equatable, Sendable {
        var id: String
        var toFolder: String
        var rank: String
    }

    struct MergeRehome: Equatable, Sendable {
        var id: String
        var home: String
    }

    struct MergePlan: Equatable, Sendable {
        var primary: String
        var moves: [MergeMove]
        var rehomes: [MergeRehome]
        var removeFolders: [String]
    }

    /// Plans folding multiple Mind Map integrations into one primary integration's tabs.
    ///
    /// Primary selection rule (deterministic across all devices with no coordination):
    /// 1. Folders that currently hold at least one active (non-trashed) map beat empty folders (including folders
    ///    emptied remotely by another device). If no folder has active maps, folders referenced by trashed maps'
    ///    `home` beat completely empty folders.
    /// 2. Among candidates, the folder with the earliest `modified` timestamp among its maps wins.
    /// 3. Ties break by folder name case-insensitively (`lowercased()`), then exact lexicographical order.
    ///
    /// Moved maps keep their note ids (so nodes and connections need no rewrite) and receive ranks after the primary's
    /// existing tabs in the old sidebar order. Trashed maps stay in Trash and have their `home` updated to `primary`.
    static func mergePlan(folders: [String], maps: [MergeMap], folderPrimaryIDs: [String: String] = [:]) -> MergePlan? {
        var seen = Set<String>()
        var ordered: [String] = []
        let addFolder = { (raw: String) in
            let top = topFolder(raw)
            guard !top.isEmpty, top != Note.trashFolder, seen.insert(top).inserted else { return }
            ordered.append(top)
        }
        for f in folders { addFolder(f) }
        var extra = Set<String>()
        for m in maps {
            let f = m.trashed ? topFolder(m.home) : topFolder(m.folder)
            if !f.isEmpty, f != Note.trashFolder, !seen.contains(f) { extra.insert(f) }
        }
        for f in extra.sorted() { addFolder(f) }
        guard ordered.count > 1 else { return nil }

        let activeByFolder = Dictionary(grouping: maps.filter { !$0.trashed }) { topFolder($0.folder) }
        let trashedByHome = Dictionary(grouping: maps.filter { $0.trashed && !topFolder($0.home).isEmpty }) { topFolder($0.home) }

        let withActive = ordered.filter { !(activeByFolder[$0] ?? []).isEmpty }
        let withTrashed = ordered.filter { !(trashedByHome[$0] ?? []).isEmpty }
        let candidates = !withActive.isEmpty ? withActive : (!withTrashed.isEmpty ? withTrashed : ordered)
        let useActive = !withActive.isEmpty

        let primary = candidates.min { a, b in
            let aList = useActive ? (activeByFolder[a] ?? []) : (trashedByHome[a] ?? [])
            let bList = useActive ? (activeByFolder[b] ?? []) : (trashedByHome[b] ?? [])
            let aOldest = aList.map(\.modified).min() ?? .infinity
            let bOldest = bList.map(\.modified).min() ?? .infinity
            if aOldest != bOldest { return aOldest < bOldest }
            let aLow = a.lowercased(), bLow = b.lowercased()
            if aLow != bLow { return aLow < bLow }
            return a < b
        }!

        let removeFolders = ordered.filter { $0 != primary }
        let removedSet = Set(removeFolders)

        var lastRank = (activeByFolder[primary] ?? [])
            .filter { Kanban.validRank($0.rank) }
            .max { Kanban.byRank(($0.rank, $0.id.uppercased()), ($1.rank, $1.id.uppercased())) }?
            .rank

        var moves: [MergeMove] = []
        for folder in removeFolders {
            let folderMaps = activeByFolder[folder] ?? []
            let tabOrder = orderedTabs(folderMaps.map { TabEntry(id: $0.id, rank: $0.rank) }, primary: folderPrimaryIDs[folder] ?? "")
            for entry in tabOrder {
                let nextRank = Kanban.rankBetween(lastRank, nil)
                moves.append(MergeMove(id: entry.id, toFolder: primary, rank: nextRank))
                lastRank = nextRank
            }
        }

        let rehomes = maps
            .filter { $0.trashed && removedSet.contains(topFolder($0.home)) }
            .sorted { Kanban.less($0.id.uppercased(), $1.id.uppercased()) }
            .map { MergeRehome(id: $0.id, home: primary) }

        return MergePlan(primary: primary, moves: moves, rehomes: rehomes, removeFolders: removeFolders)
    }
}
