import CryptoKit
import SwiftUI

/// One note per board. Lanes and cards merge by id so a sync round trip cannot duplicate a card.
enum Kanban {
    struct Card: Equatable, Codable {
        var id: String
        var title: String
        var text: String
        var order: Int
        var rev: Int
    }

    struct Lane: Equatable, Codable {
        var id: String
        var name: String
        var order: Int
        var rev: Int
        var cards: [Card]
    }

    struct Tomb: Equatable, Codable {
        var id: String
        var rev: Int
    }

    struct Board: Equatable {
        var lanes: [Lane]
        var deleted: [Tomb]
    }

    static func fresh() -> Board {
        Board(lanes: [Lane(id: UUID().uuidString, name: "To do", order: 0, rev: 1, cards: [])], deleted: [])
    }

    static func noteID(folder: String) -> UUID {
        let name = "kanban\u{0}\(folder.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
        let namespace = UUID(uuidString: "9B1C2D3E-4F50-4617-8899-AABBCCDDEEFF")!
        var data = withUnsafeBytes(of: namespace.uuid) { Data($0) }
        data.append(Data(name.utf8))
        var digest = Array(Insecure.SHA1.hash(data: data).prefix(16))
        digest[6] = (digest[6] & 0x0F) | 0x50
        digest[8] = (digest[8] & 0x3F) | 0x80
        return UUID(uuid: (digest[0], digest[1], digest[2], digest[3], digest[4], digest[5], digest[6], digest[7], digest[8], digest[9], digest[10], digest[11], digest[12], digest[13], digest[14], digest[15]))
    }

    static func isBoard(_ body: String) -> Bool { parse(body) != nil }

    @MainActor
    static func containsBoard(_ folder: String, store: NoteStore) -> Bool {
        for note in store.notes {
            if note.isTrashed { continue }
            if note.folder != folder && !note.folder.hasPrefix(folder + "/") { continue }
            if isBoard(store.currentBody(note.id)) { return true }
        }
        return false
    }

    static func body(name: String, board: Board) -> String {
        let title = clean(name).isEmpty ? "Board" : clean(name)
        return "# \(title)\n\n<!-- dear-kanban \(json(board)) -->\n"
    }

    static func mergeBodies(_ local: String, _ remote: String) -> String? {
        guard let left = parse(local), let right = parse(remote) else { return nil }
        return body(name: left.name, board: merge(left.board, right.board))
    }

    static func addCard(_ board: Board, lane laneID: String) -> Board {
        var next = board
        guard let index = next.lanes.firstIndex(where: { $0.id == laneID }) else { return board }
        let order = (next.lanes[index].cards.map(\.order).max() ?? -1) + 1
        next.lanes[index].cards.append(Card(id: UUID().uuidString, title: "task", text: "", order: order, rev: 1))
        return next
    }

    static func addLane(_ board: Board) -> Board {
        var next = board
        let order = (next.lanes.map(\.order).max() ?? -1) + 1
        next.lanes.append(Lane(id: UUID().uuidString, name: "Lane", order: order, rev: 1, cards: []))
        return next
    }

    static func renameLane(_ board: Board, lane laneID: String, name: String) -> Board {
        let next = clean(name)
        guard !next.isEmpty, let index = board.lanes.firstIndex(where: { $0.id == laneID }), board.lanes[index].name != next else { return board }
        var copy = board
        copy.lanes[index].name = next
        copy.lanes[index].rev += 1
        return copy
    }

    static func renameCard(_ board: Board, card cardID: String, title: String) -> Board {
        let next = clean(title).isEmpty ? "task" : clean(title)
        return mapCard(board, cardID) { card in
            guard card.title != next else { return card }
            var copy = card
            copy.title = next
            copy.rev += 1
            return copy
        }
    }

    static func setText(_ board: Board, card cardID: String, text: String) -> Board {
        let next = text.replacingOccurrences(of: "-->", with: "")
        return mapCard(board, cardID) { card in
            guard card.text != next else { return card }
            var copy = card
            copy.text = next
            copy.rev += 1
            return copy
        }
    }

    static func deleteCard(_ board: Board, card cardID: String) -> Board {
        var rev = 1
        var next = board
        for index in next.lanes.indices {
            if let card = next.lanes[index].cards.first(where: { $0.id == cardID }) { rev = card.rev + 1 }
            next.lanes[index].cards.removeAll { $0.id == cardID }
        }
        return bury(next, cardID, rev)
    }

    static func deleteLane(_ board: Board, lane laneID: String) -> Board {
        guard let lane = board.lanes.first(where: { $0.id == laneID }) else { return board }
        var next = bury(board, laneID, lane.rev + 1)
        for card in lane.cards { next = bury(next, card.id, card.rev + 1) }
        next.lanes.removeAll { $0.id == laneID }
        if next.lanes.isEmpty { next.lanes = fresh().lanes }
        return next
    }

    static func moveCard(_ board: Board, card cardID: String, to laneID: String, index: Int) -> Board {
        var moved: Card?
        var next = board
        for laneIndex in next.lanes.indices {
            if let card = next.lanes[laneIndex].cards.first(where: { $0.id == cardID }) { moved = card }
            next.lanes[laneIndex].cards.removeAll { $0.id == cardID }
        }
        guard var card = moved, let laneIndex = next.lanes.firstIndex(where: { $0.id == laneID }) else { return board }
        card.rev += 1
        let at = min(max(0, index), next.lanes[laneIndex].cards.count)
        next.lanes[laneIndex].cards.insert(card, at: at)
        for laneIndex in next.lanes.indices {
            for cardIndex in next.lanes[laneIndex].cards.indices { next.lanes[laneIndex].cards[cardIndex].order = cardIndex }
        }
        return next
    }

    static func merge(_ local: Board, _ remote: Board) -> Board {
        var gone: [String: Int] = [:]
        for item in local.deleted + remote.deleted { gone[item.id] = max(gone[item.id] ?? 0, item.rev) }
        var lanes: [String: Lane] = [:]
        for lane in local.lanes + remote.lanes {
            if (gone[lane.id] ?? 0) >= lane.rev { continue }
            if let current = lanes[lane.id], !better(lane.id, lane.rev, lane.order, than: current.id, current.rev, current.order) { continue }
            var copy = lane
            copy.cards = []
            lanes[lane.id] = copy
        }
        var cards: [String: (card: Card, lane: String)] = [:]
        for source in [local, remote] {
            for lane in source.lanes {
                for card in lane.cards {
                    if (gone[card.id] ?? 0) >= card.rev { continue }
                    if let current = cards[card.id], !better(card.id, card.rev, card.order, than: current.card.id, current.card.rev, current.card.order) { continue }
                    cards[card.id] = (card, lane.id)
                }
            }
        }
        for (_, placed) in cards {
            guard lanes[placed.lane] != nil else { continue }
            lanes[placed.lane]?.cards.append(placed.card)
        }
        let deleted = gone.map { Tomb(id: $0.key, rev: $0.value) }.sorted { $0.rev > $1.rev }.prefix(400)
        return Board(lanes: Array(lanes.values), deleted: Array(deleted))
    }

    private struct Parsed {
        var name: String
        var board: Board
    }

    private static func parse(_ body: String) -> Parsed? {
        guard let start = body.range(of: "<!-- dear-kanban "),
              let end = body.range(of: " -->", range: start.upperBound..<body.endIndex),
              let data = String(body[start.upperBound..<end.lowerBound]).data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = raw["lanes"] as? [[String: Any]] else { return nil }
        let lanes = rows.compactMap(lane(from:))
        guard !lanes.isEmpty else { return nil }
        let deleted = (raw["deleted"] as? [[String: Any]] ?? []).compactMap { row -> Tomb? in
            guard let id = row["id"] as? String, !id.isEmpty else { return nil }
            return Tomb(id: id, rev: int(row["rev"]))
        }
        let heading = body.split(whereSeparator: \.isNewline).first { $0.hasPrefix("# ") }.map { String($0.dropFirst(2)).trimmingCharacters(in: .whitespaces) } ?? "Board"
        return Parsed(name: heading.isEmpty ? "Board" : heading, board: Board(lanes: lanes, deleted: deleted))
    }

    private static func lane(from row: [String: Any]) -> Lane? {
        guard let id = row["id"] as? String, !id.isEmpty else { return nil }
        let cards = (row["cards"] as? [[String: Any]] ?? []).compactMap(card(from:))
        let name = clean(row["name"] as? String ?? "")
        return Lane(id: id, name: name.isEmpty ? "Lane" : name, order: int(row["order"]), rev: max(1, int(row["rev"])), cards: cards)
    }

    private static func card(from row: [String: Any]) -> Card? {
        guard let id = row["id"] as? String, !id.isEmpty else { return nil }
        let title = clean(row["title"] as? String ?? "")
        return Card(id: id, title: title.isEmpty ? "task" : title, text: (row["text"] as? String ?? "").replacingOccurrences(of: "-->", with: ""), order: int(row["order"]), rev: max(1, int(row["rev"])))
    }

    private struct Wire: Encodable {
        var deleted: [Tomb]
        var lanes: [Lane]
    }

    private static func json(_ board: Board) -> String {
        let lanes = board.lanes.sorted { $0.order == $1.order ? $0.id < $1.id : $0.order < $1.order }.map { lane in
            var copy = lane
            copy.cards = lane.cards.sorted { $0.order == $1.order ? $0.id < $1.id : $0.order < $1.order }
            return copy
        }
        let deleted = Array(board.deleted.sorted { $0.id < $1.id }.suffix(400))
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(Wire(deleted: deleted, lanes: lanes)), var text = String(data: data, encoding: .utf8) else {
            return "{\"deleted\":[],\"lanes\":[]}"
        }
        text = text.replacingOccurrences(of: "\\/", with: "/")
        return text
    }

    private static func mapCard(_ board: Board, _ cardID: String, _ change: (Card) -> Card) -> Board {
        var next = board
        for laneIndex in next.lanes.indices {
            for cardIndex in next.lanes[laneIndex].cards.indices where next.lanes[laneIndex].cards[cardIndex].id == cardID {
                next.lanes[laneIndex].cards[cardIndex] = change(next.lanes[laneIndex].cards[cardIndex])
            }
        }
        return next
    }

    private static func bury(_ board: Board, _ id: String, _ rev: Int) -> Board {
        var next = board
        next.deleted.removeAll { $0.id == id }
        next.deleted.append(Tomb(id: id, rev: rev))
        return next
    }

    private static func better(_ id: String, _ rev: Int, _ order: Int, than otherID: String, _ otherRev: Int, _ otherOrder: Int) -> Bool {
        if rev != otherRev { return rev > otherRev }
        if order != otherOrder { return order > otherOrder }
        return id < otherID
    }

    private static func int(_ value: Any?) -> Int { (value as? NSNumber)?.intValue ?? 0 }

    private static func clean(_ value: String) -> String {
        value.replacingOccurrences(of: "-->", with: "").replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct KanbanBoard: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    var folder: String
    @State private var openCard: String?
    @State private var editingLane: String?
    @State private var laneDraft = ""

    private var note: Note? {
        store.notes.first { item in
            !item.isTrashed && (item.folder == folder || item.folder.hasPrefix(folder + "/")) && Kanban.isBoard(store.currentBody(item.id))
        }
    }

    var body: some View {
        let board = current
        GeometryReader { geo in
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    if let board {
                        ForEach(board.lanes.sorted { $0.order == $1.order ? $0.id < $1.id : $0.order < $1.order }) { lane in
                            laneColumn(lane, in: board, height: geo.size.height - 32)
                        }
                    }
                    Button { update(Kanban.addLane(board ?? Kanban.fresh())) } label: {
                        Image(systemName: "plus")
                            .font(.title2)
                            .foregroundStyle(theme.secondaryColor)
                            .frame(width: 220, height: max(160, geo.size.height - 32))
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.textColor.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [5])))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add lane")
                }
                .padding(16)
            }
        }
        .background(theme.backgroundColor)
    }

    private var current: Kanban.Board? {
        guard let note else { return nil }
        return Kanban.board(in: store.currentBody(note.id))
    }

    private func laneColumn(_ lane: Kanban.Lane, in board: Kanban.Board, height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if editingLane == lane.id {
                    TextField("Lane", text: $laneDraft)
                        .textFieldStyle(.plain)
                        .font(.headline)
                        .onSubmit { commitLane(lane.id, in: board) }
                } else {
                    Button(lane.name) {
                        editingLane = lane.id
                        laneDraft = lane.name
                    }
                    .buttonStyle(.plain)
                    .font(.headline)
                    .foregroundStyle(theme.textColor)
                }
                Spacer()
                Button { update(Kanban.deleteLane(board, lane: lane.id)) } label: {
                    Image(systemName: "xmark").font(.caption.weight(.bold)).foregroundStyle(.red)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Delete \(lane.name)")
            }
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(lane.cards.sorted { $0.order == $1.order ? $0.id < $1.id : $0.order < $1.order }) { card in
                        cardView(card, lane: lane, in: board)
                    }
                }
                .padding(.vertical, 2)
            }
            Button { update(Kanban.addCard(board, lane: lane.id)) } label: {
                Image(systemName: "plus")
                    .foregroundStyle(theme.secondaryColor)
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.textColor.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [4])))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Add card")
        }
        .padding(10)
        .frame(width: 240, height: max(200, height), alignment: .top)
        .background(theme.textColor.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .dropDestination(for: String.self) { items, _ in
            guard let id = items.first, let board = current else { return false }
            update(Kanban.moveCard(board, card: id, to: lane.id, index: lane.cards.count))
            return true
        }
    }

    private func cardView(_ card: Kanban.Card, lane: Kanban.Lane, in board: Kanban.Board) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("task", text: titleBinding(card, in: board))
                .textFieldStyle(.plain)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.textColor)
            if openCard == card.id {
                TextField("Details", text: textBinding(card, in: board), axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.caption)
                    .lineLimit(3...6)
            }
        }
        .padding(.vertical, 8)
        .padding(.leading, 10)
        .padding(.trailing, 28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.backgroundColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(alignment: .topTrailing) {
            Button { update(Kanban.deleteCard(board, card: card.id)) } label: {
                Image(systemName: "xmark").font(.caption2.weight(.bold)).foregroundStyle(.red).padding(6)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Delete \(card.title)")
        }
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onTapGesture { openCard = openCard == card.id ? nil : card.id }
        .draggable(card.id)
        .dropDestination(for: String.self) { items, _ in
            guard let id = items.first, let board = current else { return false }
            let index = lane.cards.sorted { $0.order < $1.order }.firstIndex { $0.id == card.id } ?? lane.cards.count
            update(Kanban.moveCard(board, card: id, to: lane.id, index: index))
            return true
        }
    }

    private func titleBinding(_ card: Kanban.Card, in board: Kanban.Board) -> Binding<String> {
        Binding(get: { card.title }, set: { update(Kanban.renameCard(board, card: card.id, title: $0)) })
    }

    private func textBinding(_ card: Kanban.Card, in board: Kanban.Board) -> Binding<String> {
        Binding(get: { card.text }, set: { update(Kanban.setText(board, card: card.id, text: $0)) })
    }

    private func commitLane(_ id: String, in board: Kanban.Board) {
        update(Kanban.renameLane(board, lane: id, name: laneDraft))
        editingLane = nil
    }

    private func update(_ board: Kanban.Board) {
        guard let note else { return }
        let name = Kanban.heading(store.currentBody(note.id)) ?? folder
        store.replaceBody(note.id, with: Kanban.body(name: name, board: board))
    }
}

extension Kanban.Lane: Identifiable {}
extension Kanban.Card: Identifiable {}

extension Kanban {
    static func board(in body: String) -> Board? { parse(body)?.board }

    static func heading(_ body: String) -> String? { parse(body)?.name }
}
