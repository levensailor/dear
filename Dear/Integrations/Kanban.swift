import CryptoKit
import SwiftUI
import UniformTypeIdentifiers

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

    /// `index` is the lane's place after it has been lifted out.
    static func moveLane(_ board: Board, lane laneID: String, to index: Int) -> Board {
        var lanes = board.lanes.sorted { $0.order == $1.order ? $0.id < $1.id : $0.order < $1.order }
        guard let from = lanes.firstIndex(where: { $0.id == laneID }) else { return board }
        let lane = lanes.remove(at: from)
        lanes.insert(lane, at: min(max(0, index), lanes.count))
        if lanes.map(\.id) == board.lanes.sorted(by: { $0.order == $1.order ? $0.id < $1.id : $0.order < $1.order }).map(\.id) { return board }
        for laneIndex in lanes.indices where lanes[laneIndex].order != laneIndex {
            lanes[laneIndex].order = laneIndex
            lanes[laneIndex].rev += 1
        }
        var next = board
        next.lanes = lanes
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

    struct CloudCard {
        var id: String
        var boardID: UUID
        var lane: String
        var title: String
        var text: String
        var order: Int
        var rev: Int
    }

    static func cloudCards(in body: String) -> [CloudCard] {
        guard let parsed = parse(body) else { return [] }
        return parsed.board.lanes.flatMap { lane in
            lane.cards.map { CloudCard(id: $0.id, boardID: UUID(), lane: lane.id, title: $0.title, text: $0.text, order: $0.order, rev: $0.rev) }
        }
    }

    static func cloudCard(_ id: String, in notes: [Note]) -> CloudCard? {
        for note in notes {
            guard let card = cloudCards(in: note.body).first(where: { $0.id == id }) else { continue }
            return CloudCard(id: card.id, boardID: note.id, lane: card.lane, title: card.title, text: card.text, order: card.order, rev: card.rev)
        }
        return nil
    }

    /// A cloud card replaces the board card when its revision is newer. Lane names stay on the note.
    static func mergeCloud(_ body: String, cards: [CloudCard]) -> String {
        guard var parsed = parse(body), !cards.isEmpty else { return body }
        var changed = false
        for remote in cards {
            guard let laneIndex = parsed.board.lanes.firstIndex(where: { $0.id == remote.lane }) else { continue }
            if let cardIndex = parsed.board.lanes[laneIndex].cards.firstIndex(where: { $0.id == remote.id }) {
                let local = parsed.board.lanes[laneIndex].cards[cardIndex]
                if remote.rev < local.rev { continue }
                if remote.rev == local.rev && remote.title == local.title && remote.text == local.text && remote.order == local.order { continue }
                parsed.board.lanes[laneIndex].cards[cardIndex] = Card(id: remote.id, title: remote.title, text: remote.text, order: remote.order, rev: remote.rev)
                changed = true
            } else {
                parsed.board.lanes[laneIndex].cards.append(Card(id: remote.id, title: remote.title, text: remote.text, order: remote.order, rev: remote.rev))
                changed = true
            }
        }
        return changed ? Self.body(name: parsed.name, board: parsed.board) : body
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

extension UTType {
    static let dearKanbanCard = UTType(exportedAs: "app.dearnotes.kanban-card")
}

extension Kanban {
    /// Drag payload is an id only, so the live card or lane is never mutated mid-drag.
    struct DragToken: Codable, Equatable, Sendable, Transferable {
        var id: String
        var role: String = "card"
        static var transferRepresentation: some TransferRepresentation {
            CodableRepresentation(contentType: .dearKanbanCard)
        }

        private enum CodingKeys: String, CodingKey { case id, role }

        init(id: String, role: String = "card") {
            self.id = id
            self.role = role
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            role = try container.decodeIfPresent(String.self, forKey: .role) ?? "card"
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(id, forKey: .id)
            try container.encode(role, forKey: .role)
        }
    }
}

private struct LaneCardFrame: Equatable {
    var id: String
    var minY: CGFloat
    var maxY: CGFloat
}

private struct LaneRectKey: PreferenceKey {
    static var defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

/// Arms removal 75pt outside a lane and keeps it armed until the pointer comes back inside 65pt.
private final class DockRemove: @unchecked Sendable {
    var armed = false

    func advance(distance: CGFloat) -> Bool {
        if distance > 75 { armed = true }
        else if distance < 65 { armed = false }
        return armed
    }

    func reset() { armed = false }

    static func distance(from point: CGPoint, to lanes: Dictionary<String, CGRect>.Values) -> CGFloat {
        var best = CGFloat.infinity
        for rect in lanes {
            let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
            let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
            best = min(best, hypot(dx, dy))
        }
        return best
    }
}

private struct RemoveBadge: View {
    var body: some View {
        Text("Remove")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background {
                Capsule().fill(.ultraThinMaterial)
                Capsule().fill(.black.opacity(0.55))
            }
            .overlay(Capsule().strokeBorder(.white.opacity(0.55), lineWidth: 1))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private struct DockPoof: View {
    @State private var burst = false

    var body: some View {
        ZStack {
            ForEach(0..<8, id: \.self) { index in
                Circle()
                    .fill(.white.opacity(0.8))
                    .frame(width: 12, height: 12)
                    .offset(
                        x: cos(Double(index) / 8 * .pi * 2) * (burst ? 28 : 4),
                        y: sin(Double(index) / 8 * .pi * 2) * (burst ? 22 : 4)
                    )
                    .opacity(burst ? 0 : 0.9)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onAppear { withAnimation(.easeOut(duration: 0.3)) { burst = true } }
    }
}

private struct BoardDropDelegate: DropDelegate {
    var lanes: [String: CGRect]
    var dock: DockRemove
    var onTrack: (Bool, CGPoint) -> Void
    var onPoof: (CGPoint) -> Void
    var drop: (Kanban.DragToken) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [.dearKanbanCard]) && consider(info)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        _ = consider(info)
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) {
        Task { @MainActor in onTrack(false, .zero) }
    }

    func performDrop(info: DropInfo) -> Bool {
        let distance = DockRemove.distance(from: info.location, to: lanes.values)
        let commit = dock.advance(distance: distance)
        dock.reset()
        guard commit else { return false }
        guard let provider = info.itemProviders(for: [.dearKanbanCard]).first else { return false }
        let point = info.location
        provider.loadTransferable(type: Kanban.DragToken.self) { result in
            guard case .success(let token) = result else { return }
            Task { @MainActor in
                onPoof(point)
                drop(token)
            }
        }
        return true
    }

    private func consider(_ info: DropInfo) -> Bool {
        let distance = DockRemove.distance(from: info.location, to: lanes.values)
        let was = dock.armed
        let now = dock.advance(distance: distance)
        if now != was || now {
            let point = CGPoint(x: info.location.x, y: info.location.y - 36)
            Task { @MainActor in onTrack(now, point) }
        }
        return now
    }
}

private struct LaneOriginKey: PreferenceKey {
    static var defaultValue: [String: CGFloat] = [:]
    static func reduce(value: inout [String: CGFloat], nextValue: () -> [String: CGFloat]) {
        value.merge(nextValue(), uniquingKeysWith: { _, new in new })
    }
}

private struct LaneCardFramesKey: PreferenceKey {
    static var defaultValue: [LaneCardFrame] = []
    static func reduce(value: inout [LaneCardFrame], nextValue: () -> [LaneCardFrame]) {
        value.append(contentsOf: nextValue())
    }
}

struct KanbanBoard: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    var folder: String
    @State private var editCard: String?
    @State private var editLane: String?
    @State private var editTitle = ""
    @State private var editText = ""
    @State private var hoveredCard: String?
    @State private var laneRects: [String: CGRect] = [:]
    @State private var targetedLane: String?
    @State private var insertionIndex: Int?
    @State private var laneFrames: [String: [LaneCardFrame]] = [:]
    @State private var edgeScroll = 0
    @State private var scrollIndex = 0
    @State private var laneOrigins: [String: CGFloat] = [:]
    @State private var boardFrame: CGRect = .zero
    @State private var removeArmed = false
    @State private var removePoint: CGPoint = .zero
    @State private var poofPoint: CGPoint?
    @State private var dockGesture = DockRemove()

    private var note: Note? {
        store.notes.first { item in
            !item.isTrashed && (item.folder == folder || item.folder.hasPrefix(folder + "/")) && Kanban.isBoard(store.currentBody(item.id))
        }
    }

    var body: some View {
        let board = current
        let laneIDs = (board?.lanes ?? []).sorted { $0.order == $1.order ? $0.id < $1.id : $0.order < $1.order }.map(\.id) + ["kanban-add-lane"]
        GeometryReader { geo in
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 16) {
                        if let board {
                            ForEach(board.lanes.sorted { $0.order == $1.order ? $0.id < $1.id : $0.order < $1.order }) { lane in
                                laneColumn(lane, in: board, height: geo.size.height - 32)
                                    .id(lane.id)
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
                        .id("kanban-add-lane")
                    }
                    .padding(16)
                }
                .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                .task(id: edgeScroll) {
                    guard edgeScroll != 0, laneIDs.count > 1 else { return }
                    if let targetedLane, let found = laneIDs.firstIndex(of: targetedLane) { scrollIndex = found }
                    while !Task.isCancelled {
                        let next = min(max(0, scrollIndex + edgeScroll), laneIDs.count - 1)
                        if next == scrollIndex { break }
                        scrollIndex = next
                        let anchor: UnitPoint = edgeScroll < 0 ? .leading : .trailing
                        withAnimation(.snappy) { proxy.scrollTo(laneIDs[next], anchor: anchor) }
                        try? await Task.sleep(for: .milliseconds(450))
                    }
                }
            }
            .onAppear { boardFrame = geo.frame(in: .global) }
            .onChange(of: geo.size) { _, _ in boardFrame = geo.frame(in: .global) }
            .overlay {
                if removeArmed {
                    RemoveBadge().position(removePoint)
                }
                if let poofPoint {
                    DockPoof().position(poofPoint)
                }
            }
            .onDrop(of: [.dearKanbanCard], delegate: BoardDropDelegate(lanes: laneRects, dock: dockGesture, onTrack: { armed, point in
                removeArmed = armed
                removePoint = point
            }, onPoof: { point in
                poofPoint = point
                Task {
                    try? await Task.sleep(for: .milliseconds(320))
                    poofPoint = nil
                }
            }) { token in
                guard let board else { return }
                if token.role == "lane" { update(Kanban.deleteLane(board, lane: token.id), spring: true) }
                else { update(Kanban.deleteCard(board, card: token.id), spring: true) }
            })
        }
        .coordinateSpace(name: "kanban-board")
        .background(theme.backgroundColor)
    }

    private var current: Kanban.Board? {
        guard let note else { return nil }
        return Kanban.board(in: store.currentBody(note.id))
    }

    private func laneColumn(_ lane: Kanban.Lane, in board: Kanban.Board, height: CGFloat) -> some View {
        let ordered = lane.cards.sorted { $0.order == $1.order ? $0.id < $1.id : $0.order < $1.order }
        let space = "kanban-lane-\(lane.id)"
        let armed = targetedLane == lane.id
        return VStack(alignment: .leading, spacing: 8) {
            Text(lane.name)
            .font(.headline)
            .foregroundStyle(theme.textColor)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .onTapGesture {
                editTitle = lane.name
                editLane = lane.id
            }
            .popover(isPresented: Binding(get: { editLane == lane.id }, set: { shown in
                if shown { return }
                if editLane == lane.id {
                    update(Kanban.renameLane(board, lane: lane.id, name: editTitle))
                    editLane = nil
                }
            })) {
                TextField("Lane", text: $editTitle)
                    .textFieldStyle(.roundedBorder)
                    .padding(12)
                    .frame(width: 220)
            }
            .draggable(Kanban.DragToken(id: lane.id, role: "lane")) {
                Text(lane.name)
                    .font(.headline)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(theme.backgroundColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .shadow(color: .black.opacity(0.22), radius: 12, y: 8)
            }
            .contextMenu {
                Button("Remove", role: .destructive) { update(Kanban.deleteLane(board, lane: lane.id), spring: true) }
            }
            .accessibilityAction(named: Text("Remove")) { update(Kanban.deleteLane(board, lane: lane.id), spring: true) }
            ScrollView {
                VStack(spacing: 16) {
                    ForEach(Array(ordered.enumerated()), id: \.element.id) { offset, card in
                        if armed && insertionIndex == offset { insertionMark }
                        cardView(card, lane: lane, in: board)
                    }
                    if armed && insertionIndex == ordered.count { insertionMark }
                }
                .padding(.vertical, 2)
            }
            .scrollBounceBehavior(.basedOnSize, axes: .vertical)
            Button { update(Kanban.addCard(board, lane: lane.id), animated: true) } label: {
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
        .background(theme.textColor.opacity(armed ? 0.1 : 0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.textColor.opacity(armed ? 0.35 : 0), lineWidth: 1))
        .coordinateSpace(name: space)
        .background {
            GeometryReader { laneGeo in
                Color.clear
                    .preference(key: LaneOriginKey.self, value: [lane.id: laneGeo.frame(in: .global).minX])
                    .preference(key: LaneRectKey.self, value: [lane.id: laneGeo.frame(in: .named("kanban-board"))])
            }
        }
        .onPreferenceChange(LaneRectKey.self) { rects in
            if let rect = rects[lane.id], laneRects[lane.id] != rect { laneRects[lane.id] = rect }
        }
        .onPreferenceChange(LaneOriginKey.self) { origins in
            guard let x = origins[lane.id], laneOrigins[lane.id] != x else { return }
            laneOrigins[lane.id] = x
        }
        .onPreferenceChange(LaneCardFramesKey.self) { frames in
            let relevant = frames.filter { frame in ordered.contains { $0.id == frame.id } }
            if laneFrames[lane.id] != relevant { laneFrames[lane.id] = relevant }
        }
        .onDrop(of: [.dearKanbanCard], delegate: LaneDropDelegate(laneID: lane.id, frames: laneFrames[lane.id] ?? [], cardCount: ordered.count, originX: laneOrigins[lane.id] ?? 0, boardFrame: boardFrame) { laneID, index, active in
            if active {
                targetedLane = laneID
                insertionIndex = index
            } else if targetedLane == laneID {
                targetedLane = nil
                insertionIndex = nil
                edgeScroll = 0
            }
        } edge: { edgeScroll = $0         } drop: { token, index in
            if token.role == "lane" {
                let ordered = board.lanes.sorted { $0.order == $1.order ? $0.id < $1.id : $0.order < $1.order }
                guard let at = ordered.firstIndex(where: { $0.id == lane.id }) else { return }
                update(Kanban.moveLane(board, lane: token.id, to: at), animated: true)
            } else {
                acceptDrop(id: token.id, laneID: lane.id, index: index)
            }
        })
        .animation(.snappy, value: armed)
    }

    private var insertionMark: some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(theme.textColor.opacity(0.45))
            .frame(height: 3)
            .padding(.horizontal, 4)
            .accessibilityHidden(true)
    }

    private func cardView(_ card: Kanban.Card, lane: Kanban.Lane, in board: Kanban.Board) -> some View {
        let ordered = lane.cards.sorted { $0.order == $1.order ? $0.id < $1.id : $0.order < $1.order }
        let index = ordered.firstIndex { $0.id == card.id } ?? 0
        let others = board.lanes.filter { $0.id != lane.id }.sorted { $0.order == $1.order ? $0.id < $1.id : $0.order < $1.order }
        return VStack(alignment: .leading, spacing: 6) {
            Text(card.title.isEmpty ? "task" : card.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.textColor)
                .lineLimit(2)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.backgroundColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(theme.textColor.opacity(hoveredCard == card.id ? 0.06 : 0))
                .allowsHitTesting(false)
        }
        .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .onTapGesture {
            editTitle = card.title
            editText = card.text
            editCard = card.id
        }
        .popover(isPresented: Binding(get: { editCard == card.id }, set: { shown in
            if shown { return }
            if editCard == card.id {
                var next = Kanban.renameCard(board, card: card.id, title: editTitle)
                next = Kanban.setText(next, card: card.id, text: editText)
                update(next)
                editCard = nil
            }
        })) {
            VStack(alignment: .leading, spacing: 8) {
                TextField("Name", text: $editTitle)
                TextField("Details", text: $editText, axis: .vertical)
                    .lineLimit(3...6)
            }
            .textFieldStyle(.roundedBorder)
            .padding(12)
            .frame(width: 240)
        }
        .background {
            GeometryReader { geo in
                Color.clear.preference(key: LaneCardFramesKey.self, value: [LaneCardFrame(id: card.id, minY: geo.frame(in: .named("kanban-lane-\(lane.id)")).minY, maxY: geo.frame(in: .named("kanban-lane-\(lane.id)")).maxY)])
            }
        }
        #if os(macOS)
        .onHover { hovering in
            hoveredCard = hovering ? card.id : (hoveredCard == card.id ? nil : hoveredCard)
        }
        #endif
        .draggable(Kanban.DragToken(id: card.id)) {
            Text(card.title.isEmpty ? "task" : card.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(theme.textColor)
                .lineLimit(1)
                .padding(.vertical, 8)
                .padding(.horizontal, 10)
                .frame(width: 220, alignment: .leading)
                .background(theme.backgroundColor, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .shadow(color: .black.opacity(0.22), radius: 12, y: 8)
        }
        .contextMenu {
            if index > 0 {
                Button("Move up") { acceptDrop(id: card.id, laneID: lane.id, index: index - 1) }
            }
            if index < ordered.count - 1 {
                Button("Move down") { acceptDrop(id: card.id, laneID: lane.id, index: index + 2) }
            }
            ForEach(others) { other in
                Button("Move to \(other.name)") { acceptDrop(id: card.id, laneID: other.id, index: other.cards.count) }
            }
            Button("Remove", role: .destructive) { update(Kanban.deleteCard(board, card: card.id), spring: true) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(card.title.isEmpty ? "task" : card.title)
        .accessibilityHint("Opens the card text. Actions move it without dragging.")
        .accessibilityAction(named: Text("Remove")) { update(Kanban.deleteCard(board, card: card.id), spring: true) }
        .accessibilityAction(named: Text("Move up")) { acceptDrop(id: card.id, laneID: lane.id, index: max(0, index - 1)) }
        .accessibilityAction(named: Text("Move down")) { acceptDrop(id: card.id, laneID: lane.id, index: index + 2) }
        .accessibilityActions {
            ForEach(others) { other in
                Button("Move to \(other.name)") { acceptDrop(id: card.id, laneID: other.id, index: other.cards.count) }
            }
        }
    }

    private func acceptDrop(id: String, laneID: String, index: Int) {
        guard let board = current, let lane = board.lanes.first(where: { $0.id == laneID }) else { return }
        let ordered = lane.cards.sorted { $0.order == $1.order ? $0.id < $1.id : $0.order < $1.order }
        var at = index
        if let from = ordered.firstIndex(where: { $0.id == id }) {
            if at > from { at -= 1 }
            at = min(max(0, at), max(0, ordered.count - 1))
            if at == from { return }
        } else {
            at = min(max(0, at), ordered.count)
        }
        targetedLane = nil
        insertionIndex = nil
        edgeScroll = 0
        update(Kanban.moveCard(board, card: id, to: laneID, index: at), animated: true)
    }

    private func update(_ board: Kanban.Board, animated: Bool = false, spring: Bool = false) {
        guard let note else { return }
        let name = Kanban.heading(store.currentBody(note.id)) ?? folder
        let body = Kanban.body(name: name, board: board)
        let write = { store.replaceBody(note.id, with: body) }
        if spring { withAnimation(.spring(response: 0.32, dampingFraction: 0.75), write) }
        else if animated { withAnimation(.snappy, write) }
        else { write() }
    }
}

private struct LaneDropDelegate: DropDelegate {
    var laneID: String
    var frames: [LaneCardFrame]
    var cardCount: Int
    var originX: CGFloat
    var boardFrame: CGRect
    var target: (String, Int, Bool) -> Void
    var edge: (Int) -> Void
    var drop: (Kanban.DragToken, Int) -> Void

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [.dearKanbanCard])
    }

    func dropEntered(info: DropInfo) { aim(info, active: true) }

    func dropExited(info: DropInfo) {
        MainActor.assumeIsolated {
            target(laneID, 0, false)
            edge(0)
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        aim(info, active: true)
        return DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        let at = index(for: info)
        guard let provider = info.itemProviders(for: [.dearKanbanCard]).first else { return false }
        provider.loadTransferable(type: Kanban.DragToken.self) { result in
            guard case .success(let token) = result else { return }
            Task { @MainActor in drop(token, at) }
        }
        return true
    }

    private func aim(_ info: DropInfo, active: Bool) {
        let at = index(for: info)
        let globalX = originX + info.location.x
        let frame = boardFrame
        MainActor.assumeIsolated {
            target(laneID, at, active)
            guard frame.width > 0 else { return }
            if globalX < frame.minX + 56 { edge(-1) }
            else if globalX > frame.maxX - 56 { edge(1) }
            else { edge(0) }
        }
    }

    private func index(for info: DropInfo) -> Int {
        let y = info.location.y
        let ordered = frames.sorted { $0.minY < $1.minY }
        for (offset, frame) in ordered.enumerated() {
            let mid = (frame.minY + frame.maxY) / 2
            if y < mid { return offset }
        }
        return cardCount
    }
}

extension Kanban.Lane: Identifiable {}
extension Kanban.Card: Identifiable {}

extension Kanban {
    static func board(in body: String) -> Board? { parse(body)?.board }

    static func heading(_ body: String) -> String? { parse(body)?.name }
}
