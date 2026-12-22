import Foundation
#if canImport(AppKit)
import AppKit
#endif

/// One lane of one board, offered when sending selected lines to a board.
struct KanbanTarget: Identifiable, Hashable, Sendable {
    let board: UUID
    let folder: String
    let lane: String
    let laneName: String
    var id: String { "\(board.uuidString)/\(lane)" }
    var label: String { "\(folder) / \(laneName)" }
}

extension Kanban {
    /// Every lane of every board, by board name and then lane order.
    @MainActor
    static func targets(store: NoteStore) -> [KanbanTarget] {
        let folders = store.folders.filter { !$0.contains("/") && !NotePaths.isTrashed($0 + "/") }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        var targets: [KanbanTarget] = []
        for folder in folders {
            guard let note = boardNote(in: folder, store: store), let doc = parse(store.currentBody(note.id)) else { continue }
            for lane in sortedLanes(doc) {
                targets.append(KanbanTarget(board: note.id, folder: folder, lane: lane.id, laneName: lane.name))
            }
        }
        return targets
    }

    /// Adds one card per selected line to the end of the lane, each linking back to the note. Returns how many.
    @MainActor
    @discardableResult
    static func send(_ selection: String, from noteTitle: String, to target: KanbanTarget, store: NoteStore) -> Int {
        let titles = selectionTitles(selection)
        guard !titles.isEmpty, let doc = parse(store.currentBody(target.board)) else { return 0 }
        let placed = place(doc, store.kanban.cards(board: target.board))
        let after = placed[target.lane]?.last?.rank
        let cards = selectionCards(board: target.board.uuidString, lane: target.lane, after: after, titles: titles, text: sourceLink(noteTitle), now: now())
        for card in cards { store.kanban.change(card) }
        return cards.count
    }
}

#if canImport(AppKit)
/// A menu item's action as a closure. The item keeps it alive as its represented object.
@MainActor
final class MenuAction: NSObject {
    private let run: () -> Void
    init(_ run: @escaping () -> Void) { self.run = run }
    @objc func fire(_ sender: Any?) { run() }
}
#endif
