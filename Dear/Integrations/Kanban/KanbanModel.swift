import CryptoKit
import Foundation

/// A board is one note that holds the lanes, plus one KanbanCard record per card. The web mirrors this file in
/// `web/src/kanban/model.ts`; `shared/kanban-fixtures.json` holds outputs both must produce byte for byte.
enum Kanban {
    static let boardMarker = "<!-- dear-kanban2 "
    static let legacyMarker = "<!-- dear-kanban "
    static let anyMarker = "<!-- dear-kanban"
    private static let markerEnd = " -->"
    static let tombLimit = 400
    static let firstLaneName = "To do"
    static let newLaneName = "Lane"
    static let newCardTitle = "task"
    static let defaultBoardName = "Board"
    static let trashRetention: Int64 = 30 * 24 * 60 * 60 * 1000
    static let dockArm: CGFloat = 75
    static let dockDisarm: CGFloat = 65
    private static let namespace = UUID(uuidString: "9B1C2D3E-4F50-4617-8899-AABBCCDDEEFF")!

    struct Lane: Equatable, Identifiable, Sendable {
        var id: String
        var name: String
        var rank: String
        var rev: Int
    }

    struct Tomb: Equatable, Sendable {
        var id: String
        var rev: Int
    }

    /// A card still embedded in a note written by an older client, waiting to become a record.
    struct LegacyCard: Equatable, Sendable {
        var id: String
        var lane: String
        var title: String
        var text: String
        var rank: String
        var rev: Int
    }

    struct Doc: Equatable, Sendable {
        var name: String
        var lanes: [Lane]
        var deleted: [Tomb]
        var cards: [LegacyCard]
        var version: Int
    }

    /// One KanbanCard record. `trashed` is 0 or the time it was removed in ms; `modified` is the last change in ms.
    struct Card: Equatable, Identifiable, Codable, Sendable {
        var id: String
        var board: String
        var lane: String
        var rank: String
        var title: String
        var text: String
        var rev: Int
        var trashed: Int64
        var modified: Int64
    }

    enum Field: String, CaseIterable, Codable, Sendable {
        case placement, title, text, trashed
    }

    // MARK: Text

    static func now() -> Int64 { Int64((Date().timeIntervalSince1970 * 1000).rounded()) }

    static func newID() -> String { UUID().uuidString }

    private static func isTrimmed(_ s: Unicode.Scalar) -> Bool {
        s.properties.isWhitespace || s.value == 0xFEFF
    }

    private static func trim(_ value: String) -> String {
        var scalars = Array(value.unicodeScalars)
        while let first = scalars.first, isTrimmed(first) { scalars.removeFirst() }
        while let last = scalars.last, isTrimmed(last) { scalars.removeLast() }
        var out = String.UnicodeScalarView()
        out.append(contentsOf: scalars)
        return String(out)
    }

    /// Removes `-->`, turns each run of control characters into one space, and trims.
    static func clean(_ value: String) -> String {
        let stripped = value.replacingOccurrences(of: "-->", with: "")
        var out = String.UnicodeScalarView()
        var inControl = false
        for scalar in stripped.unicodeScalars {
            if scalar.value < 0x20 || scalar.value == 0x7F {
                if !inControl { out.append(" ") }
                inControl = true
            } else {
                out.append(scalar)
                inControl = false
            }
        }
        return trim(String(out))
    }

    static func cleanText(_ value: String) -> String { value.replacingOccurrences(of: "-->", with: "") }

    /// JavaScript string order (UTF-16 code units), so ties break the same way on every client.
    static func less(_ a: String, _ b: String) -> Bool { a.utf16.lexicographicallyPrecedes(b.utf16) }

    private static func compare(_ a: String, _ b: String) -> Int { a == b ? 0 : (less(a, b) ? -1 : 1) }

    static func byRank(_ a: (rank: String, id: String), _ b: (rank: String, id: String)) -> Bool {
        if a.rank != b.rank { return less(a.rank, b.rank) }
        return less(a.id, b.id)
    }

    static func validRank(_ rank: String) -> Bool { FractionalIndex.isValid(rank) }

    /// A rank after `before` and before `after`. A tie or a broken rank falls back to a key after `before`.
    static func rankBetween(_ before: String?, _ after: String?) -> String {
        let low = before.flatMap { validRank($0) ? $0 : nil }
        let high = after.flatMap { validRank($0) ? $0 : nil }
        if let low, let high, !less(low, high) { return (try? FractionalIndex.keyBetween(low, nil)) ?? "a0" }
        return (try? FractionalIndex.keyBetween(low, high)) ?? "a0"
    }

    static func ranks(_ count: Int) -> [String] { (try? FractionalIndex.keysBetween(nil, nil, count: count)) ?? [] }

    // MARK: Board note

    static func noteID(folder: String) -> UUID { noteID(kind: "kanban", folder: folder) }

    /// A version 5 UUID of `kind` and the folder name, matching `namedNoteID` on the web.
    static func noteID(kind: String, folder: String) -> UUID {
        let name = "\(kind)\u{0}\(folder.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
        var data = withUnsafeBytes(of: namespace.uuid) { Data($0) }
        data.append(Data(name.utf8))
        var digest = Array(Insecure.SHA1.hash(data: data).prefix(16))
        digest[6] = (digest[6] & 0x0F) | 0x50
        digest[8] = (digest[8] & 0x3F) | 0x80
        return UUID(uuid: (digest[0], digest[1], digest[2], digest[3], digest[4], digest[5], digest[6], digest[7], digest[8], digest[9], digest[10], digest[11], digest[12], digest[13], digest[14], digest[15]))
    }

    static func fresh(name: String, laneID: String = newID()) -> Doc {
        Doc(name: clean(name).isEmpty ? defaultBoardName : clean(name),
            lanes: [Lane(id: laneID, name: firstLaneName, rank: ranks(1).first ?? "a0", rev: 1)], deleted: [], cards: [], version: 2)
    }

    static func isBoard(_ body: String) -> Bool { body.contains(anyMarker) && parse(body) != nil }

    /// A board note is a board, not a note, so the note collections leave it out. A substring check keeps lists fast.
    static func looksLikeBoard(_ body: String) -> Bool { body.contains(anyMarker) }

    static func parse(_ body: String) -> Doc? {
        let name = heading(body)
        if let raw = marked(body, boardMarker) { return readV2(raw, name: name) }
        if let raw = marked(body, legacyMarker) { return readV1(raw, name: name) }
        return nil
    }

    private static func heading(_ body: String) -> String {
        for line in body.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false) {
            guard line.first == "#" else { continue }
            var rest = line.dropFirst()
            if rest.last == "\r" { rest = rest.dropLast() }
            guard let first = rest.first, isTrimmed(first), rest.contains(where: { !isTrimmed($0) }) else { continue }
            let label = clean(String(String.UnicodeScalarView(rest.drop(while: isTrimmed))))
            return label.isEmpty ? defaultBoardName : label
        }
        return defaultBoardName
    }

    private static func marked(_ body: String, _ marker: String) -> [String: Any]? {
        guard let start = body.range(of: marker),
              let end = body.range(of: markerEnd, range: start.upperBound..<body.endIndex),
              let data = String(body[start.upperBound..<end.lowerBound]).data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return raw
    }

    private static func text(_ value: Any?) -> String { value as? String ?? "" }

    private static func whole(_ value: Any?, _ fallback: Int) -> Int {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return fallback }
        let double = number.doubleValue
        return double.isFinite && abs(double) < 9e15 ? Int(double) : fallback
    }

    private static func rows(_ value: Any?) -> [[String: Any]] { (value as? [Any] ?? []).compactMap { $0 as? [String: Any] } }

    private static func tombs(_ value: Any?) -> [Tomb] {
        rows(value).compactMap { row in
            let id = text(row["id"])
            return id.isEmpty ? nil : Tomb(id: id, rev: whole(row["rev"], 1))
        }
    }

    private static func readV2(_ raw: [String: Any], name: String) -> Doc {
        let lanes = rows(raw["lanes"]).compactMap { row -> Lane? in
            let id = text(row["id"])
            guard !id.isEmpty else { return nil }
            let rank = text(row["rank"])
            let label = clean(text(row["name"]))
            return Lane(id: id, name: label.isEmpty ? newLaneName : label, rank: validRank(rank) ? rank : "", rev: max(1, whole(row["rev"], 1)))
        }
        let cards = rows(raw["cards"]).compactMap { row -> LegacyCard? in
            let id = text(row["id"]), lane = text(row["lane"])
            guard !id.isEmpty, !lane.isEmpty else { return nil }
            let rank = text(row["rank"])
            let title = clean(text(row["title"]))
            return LegacyCard(id: id, lane: lane, title: title.isEmpty ? newCardTitle : title, text: cleanText(text(row["text"])),
                              rank: validRank(rank) ? rank : "", rev: max(1, whole(row["rev"], 1)))
        }
        return repairRanks(Doc(name: name, lanes: lanes, deleted: tombs(raw["deleted"]), cards: cards, version: 2))
    }

    /// A v1 note keeps `order` numbers. They become ranks in the same order on every client.
    private static func readV1(_ raw: [String: Any], name: String) -> Doc? {
        struct Old { var id: String; var name: String; var order: Int; var rev: Int; var cards: [[String: Any]] }
        struct OldCard { var id: String; var title: String; var text: String; var order: Int; var rev: Int }
        let lanes = rows(raw["lanes"]).compactMap { row -> Old? in
            let id = text(row["id"])
            guard !id.isEmpty else { return nil }
            let label = clean(text(row["name"]))
            return Old(id: id, name: label.isEmpty ? newLaneName : label, order: whole(row["order"], 0), rev: max(1, whole(row["rev"], 1)), cards: rows(row["cards"]))
        }.sorted { $0.order != $1.order ? $0.order < $1.order : less($0.id, $1.id) }
        guard !lanes.isEmpty else { return nil }
        let laneRanks = ranks(lanes.count)
        var cards: [LegacyCard] = []
        for lane in lanes {
            let laneCards = lane.cards.compactMap { row -> OldCard? in
                let id = text(row["id"])
                guard !id.isEmpty else { return nil }
                let title = clean(text(row["title"]))
                return OldCard(id: id, title: title.isEmpty ? newCardTitle : title, text: cleanText(text(row["text"])), order: whole(row["order"], 0), rev: max(1, whole(row["rev"], 1)))
            }.sorted { $0.order != $1.order ? $0.order < $1.order : less($0.id, $1.id) }
            let cardRanks = ranks(laneCards.count)
            for (index, card) in laneCards.enumerated() {
                cards.append(LegacyCard(id: card.id, lane: lane.id, title: card.title, text: card.text, rank: cardRanks[index], rev: card.rev))
            }
        }
        return Doc(name: name, lanes: lanes.enumerated().map { Lane(id: $0.element.id, name: $0.element.name, rank: laneRanks[$0.offset], rev: $0.element.rev) },
                   deleted: tombs(raw["deleted"]), cards: cards, version: 1)
    }

    /// Gives any lane or card without a usable rank a rank after the ranked ones in its group, in id order.
    private static func repairRanks(_ doc: Doc) -> Doc {
        func fix<T>(_ items: [T], rank: WritableKeyPath<T, String>, id: (T) -> String, group: (T) -> String) -> [T] {
            if items.allSatisfy({ !$0[keyPath: rank].isEmpty }) { return items }
            var last: [String: String] = [:]
            for item in items.filter({ !$0[keyPath: rank].isEmpty }).sorted(by: { byRank(($0[keyPath: rank], id($0)), ($1[keyPath: rank], id($1))) }) {
                last[group(item)] = item[keyPath: rank]
            }
            let ordered = items.sorted { a, b in
                let ar = a[keyPath: rank].isEmpty ? 1 : 0, br = b[keyPath: rank].isEmpty ? 1 : 0
                return ar != br ? ar < br : less(id(a), id(b))
            }
            return ordered.map { item in
                guard item[keyPath: rank].isEmpty else { return item }
                var copy = item
                let next = rankBetween(last[group(item)], nil)
                copy[keyPath: rank] = next
                last[group(item)] = next
                return copy
            }
        }
        var next = doc
        next.lanes = fix(doc.lanes, rank: \.rank, id: { $0.id }, group: { _ in "" })
        next.cards = fix(doc.cards, rank: \.rank, id: { $0.id }, group: { $0.lane })
        return next
    }

    /// `JSON.stringify` escaping, so a board note is the same bytes on the Mac, iPhone, and web.
    static func jsonString(_ value: String) -> String {
        var out = "\""
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 0x22: out += "\\\""
            case 0x5C: out += "\\\\"
            case 0x08: out += "\\b"
            case 0x0C: out += "\\f"
            case 0x0A: out += "\\n"
            case 0x0D: out += "\\r"
            case 0x09: out += "\\t"
            case 0..<0x20: out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }

    private static func object(_ pairs: [(String, String)]) -> String {
        "{" + pairs.sorted { less($0.0, $1.0) }.map { "\(jsonString($0.0)):\($0.1)" }.joined(separator: ",") + "}"
    }

    private static func keptTombs(_ tombs: [Tomb]) -> [Tomb] {
        var best: [String: Int] = [:]
        for tomb in tombs { best[tomb.id] = max(best[tomb.id] ?? 0, tomb.rev) }
        return best.map { Tomb(id: $0.key, rev: $0.value) }
            .sorted { $0.rev != $1.rev ? $0.rev > $1.rev : less($0.id, $1.id) }
            .prefix(tombLimit)
            .sorted { less($0.id, $1.id) }
    }

    static func sortedLanes(_ doc: Doc) -> [Lane] { doc.lanes.sorted { byRank(($0.rank, $0.id), ($1.rank, $1.id)) } }

    /// The one canonical text for a board. Keys are sorted, so equal boards are equal strings on every client.
    static func body(_ doc: Doc) -> String {
        var pairs: [(String, String)] = [
            ("deleted", "[" + keptTombs(doc.deleted).map { object([("id", jsonString($0.id)), ("rev", "\($0.rev)")]) }.joined(separator: ",") + "]"),
            ("lanes", "[" + sortedLanes(doc).map { lane in
                let label = clean(lane.name)
                return object([("id", jsonString(lane.id)), ("name", jsonString(label.isEmpty ? newLaneName : label)), ("rank", jsonString(lane.rank)), ("rev", "\(lane.rev)")])
            }.joined(separator: ",") + "]"),
            ("v", "2"),
        ]
        if !doc.cards.isEmpty {
            let cards = doc.cards.sorted { $0.lane != $1.lane ? less($0.lane, $1.lane) : byRank(($0.rank, $0.id), ($1.rank, $1.id)) }
            pairs.append(("cards", "[" + cards.map { card in
                let title = clean(card.title)
                return object([("id", jsonString(card.id)), ("lane", jsonString(card.lane)), ("rank", jsonString(card.rank)), ("rev", "\(card.rev)"),
                               ("text", jsonString(cleanText(card.text))), ("title", jsonString(title.isEmpty ? newCardTitle : title))])
            }.joined(separator: ",") + "]"))
        }
        let title = clean(doc.name)
        return "# \(title.isEmpty ? defaultBoardName : title)\n\n\(boardMarker)\(object(pairs))\(markerEnd)\n"
    }

    private static func better(_ next: Lane, than current: Lane) -> Bool {
        if next.rev != current.rev { return next.rev > current.rev }
        let order = [compare(next.rank, current.rank), compare(next.name, current.name), compare(next.id, current.id)].first { $0 != 0 } ?? 0
        return order < 0
    }

    private static func better(_ next: LegacyCard, than current: LegacyCard) -> Bool {
        if next.rev != current.rev { return next.rev > current.rev }
        let order = [compare(next.lane, current.lane), compare(next.rank, current.rank), compare(next.title, current.title), compare(next.text, current.text)].first { $0 != 0 } ?? 0
        return order < 0
    }

    /// Union of two boards. A higher revision wins; a tombstone hides a lane or card until a newer edit.
    static func merge(_ local: Doc, _ remote: Doc) -> Doc {
        let deleted = keptTombs(local.deleted + remote.deleted)
        var gone: [String: Int] = [:]
        for tomb in deleted { gone[tomb.id] = tomb.rev }
        var lanes: [String: Lane] = [:]
        for lane in local.lanes + remote.lanes {
            if (gone[lane.id] ?? 0) >= lane.rev { continue }
            if let current = lanes[lane.id], !better(lane, than: current) { continue }
            lanes[lane.id] = lane
        }
        var cards: [String: LegacyCard] = [:]
        for card in local.cards + remote.cards {
            if (gone[card.id] ?? 0) >= card.rev { continue }
            if let current = cards[card.id], !better(card, than: current) { continue }
            cards[card.id] = card
        }
        let merged = Doc(name: local.name, lanes: Array(lanes.values), deleted: deleted, cards: Array(cards.values), version: 2)
        return Doc(name: merged.name, lanes: sortedLanes(merged), deleted: deleted, cards: merged.cards, version: 2)
    }

    /// The merged text of two board notes, or nil when either one is not a board.
    static func mergeBodies(_ local: String, _ remote: String) -> String? {
        guard let left = parse(local), let right = parse(remote) else { return nil }
        return body(merge(left, right))
    }

    // MARK: Lanes

    static func addLane(_ doc: Doc, id: String = newID()) -> Doc {
        var next = doc
        next.lanes.append(Lane(id: id, name: newLaneName, rank: rankBetween(sortedLanes(doc).last?.rank, nil), rev: 1))
        return next
    }

    static func renameLane(_ doc: Doc, lane laneID: String, name: String) -> Doc {
        let label = clean(name)
        guard !label.isEmpty, let index = doc.lanes.firstIndex(where: { $0.id == laneID }), doc.lanes[index].name != label else { return doc }
        var next = doc
        next.lanes[index].name = label
        next.lanes[index].rev += 1
        return next
    }

    /// `index` is the lane's place among the other lanes. Only the moved lane changes.
    static func moveLane(_ doc: Doc, lane laneID: String, to index: Int) -> Doc {
        let ordered = sortedLanes(doc)
        guard let from = ordered.firstIndex(where: { $0.id == laneID }) else { return doc }
        let others = ordered.filter { $0.id != laneID }
        let at = min(max(0, index), others.count)
        if at == from { return doc }
        let rank = rankBetween(at > 0 ? others[at - 1].rank : nil, at < others.count ? others[at].rank : nil)
        var next = doc
        if let i = next.lanes.firstIndex(where: { $0.id == laneID }) {
            next.lanes[i].rank = rank
            next.lanes[i].rev += 1
        }
        return next
    }

    static func bury(_ doc: Doc, _ id: String, rev: Int) -> Doc {
        var next = doc
        next.deleted.removeAll { $0.id == id }
        next.deleted.append(Tomb(id: id, rev: rev))
        return next
    }

    /// Removes a lane. A board keeps at least one lane, so removing the last one starts a fresh one.
    static func deleteLane(_ doc: Doc, lane laneID: String, freshID: String = newID()) -> Doc {
        guard let lane = doc.lanes.first(where: { $0.id == laneID }) else { return doc }
        var next = bury(doc, laneID, rev: lane.rev + 1)
        next.lanes.removeAll { $0.id == laneID }
        if next.lanes.isEmpty { next.lanes = [Lane(id: freshID, name: firstLaneName, rank: ranks(1).first ?? "a0", rev: 1)] }
        return next
    }

    // MARK: Cards

    static func sorted(_ cards: [Card]) -> [Card] { cards.sorted { byRank(($0.rank, $0.id), ($1.rank, $1.id)) } }

    /// Live cards by lane id. A card whose lane is gone shows in the first lane.
    static func place(_ doc: Doc, _ cards: some Sequence<Card>) -> [String: [Card]] {
        let lanes = sortedLanes(doc)
        var placed: [String: [Card]] = Dictionary(uniqueKeysWithValues: lanes.map { ($0.id, []) })
        let first = lanes.first?.id
        for card in cards where card.trashed == 0 {
            if placed[card.lane] != nil { placed[card.lane]?.append(card) }
            else if let first { placed[first]?.append(card) }
        }
        for key in placed.keys { placed[key] = sorted(placed[key] ?? []) }
        return placed
    }

    static func newCard(board: String, lane: String, after: String?, now: Int64, id: String = newID()) -> Card {
        Card(id: id, board: board, lane: lane, rank: rankBetween(after, nil), title: newCardTitle, text: "", rev: 1, trashed: 0, modified: now)
    }

    /// At most this many cards come from one selection.
    static let selectionLimit = 50

    /// One card title per selected line, without list, task, quote, or heading marks. Blank lines and rules are skipped.
    static func selectionTitles(_ selection: String) -> [String] {
        var titles: [String] = []
        for raw in selection.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            var line = trim(String(raw))
            if line.range(of: #"^([-*_])(?:\s*\1){2,}$"#, options: .regularExpression) != nil { continue }
            for pattern in [#"^(?:>\s*)+"#, #"^(?:[-*+]|[0-9]{1,9}[.)])\s+"#, #"^\[[ xX]\]\s+"#, #"^#{1,6}\s+"#] {
                line = line.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
            }
            let title = clean(line)
            if !title.isEmpty { titles.append(title) }
            if titles.count == selectionLimit { break }
        }
        return titles
    }

    /// Card text that links back to the note a selection came from.
    static func sourceLink(_ noteTitle: String) -> String {
        let name = trim(clean(noteTitle).replacingOccurrences(of: #"[\[\]|]"#, with: "", options: .regularExpression))
        return "From [[\(name.isEmpty ? "Untitled" : name)]]"
    }

    /// Cards for each title at the end of a lane, in order, each linking to the source note.
    static func selectionCards(board: String, lane: String, after: String?, titles: [String], text: String, now: Int64) -> [Card] {
        var cards: [Card] = []
        var previous = after
        for title in titles {
            var card = newCard(board: board, lane: lane, after: previous, now: now)
            let name = clean(title)
            card.title = name.isEmpty ? newCardTitle : name
            card.text = cleanText(text)
            cards.append(card)
            previous = card.rank
        }
        return cards
    }

    /// The card after a move, or nil when it would not change. `index` is its place among the other live cards in
    /// the target lane. Only the moved card changes, so a move is one record write.
    static func move(_ doc: Doc, _ cards: [Card], card cardID: String, to laneID: String, index: Int, now: Int64) -> Card? {
        guard let card = cards.first(where: { $0.id == cardID }), doc.lanes.contains(where: { $0.id == laneID }) else { return nil }
        let placed = place(doc, cards)
        let currentLane = placed.first { $0.value.contains { $0.id == cardID } }?.key
        let target = (placed[laneID] ?? []).filter { $0.id != cardID }
        let at = min(max(0, index), target.count)
        if currentLane == laneID, card.lane == laneID, (placed[laneID] ?? []).firstIndex(where: { $0.id == cardID }) == at { return nil }
        var next = card
        next.lane = laneID
        next.rank = rankBetween(at > 0 ? target[at - 1].rank : nil, at < target.count ? target[at].rank : nil)
        next.rev += 1
        next.modified = now
        return next
    }

    static func edit(_ card: Card, title: String? = nil, text: String? = nil, now: Int64) -> Card? {
        let nextTitle = title.map { clean($0).isEmpty ? newCardTitle : clean($0) } ?? card.title
        let nextText = text.map(cleanText) ?? card.text
        guard nextTitle != card.title || nextText != card.text else { return nil }
        var next = card
        next.title = nextTitle
        next.text = nextText
        next.rev += 1
        next.modified = now
        return next
    }

    static func trash(_ card: Card, now: Int64) -> Card {
        var next = card
        next.trashed = now
        next.rev += 1
        next.modified = now
        return next
    }

    static func restore(_ card: Card, now: Int64) -> Card {
        var next = card
        next.trashed = 0
        next.rev += 1
        next.modified = now
        return next
    }

    static func changedFields(_ before: Card?, _ after: Card) -> Set<Field> {
        guard let before else { return Set(Field.allCases) }
        var fields: Set<Field> = []
        if before.board != after.board || before.lane != after.lane || before.rank != after.rank { fields.insert(.placement) }
        if before.title != after.title { fields.insert(.title) }
        if before.text != after.text { fields.insert(.text) }
        if before.trashed != after.trashed { fields.insert(.trashed) }
        return fields
    }

    /// The server copy with this device's unsent fields on top, so a move here and a rename elsewhere both survive.
    static func merge(server: Card, local: Card?, dirty: Set<Field>) -> Card {
        guard let local, !dirty.isEmpty else { return server }
        var next = server
        next.rev = max(server.rev, local.rev)
        next.modified = max(server.modified, local.modified)
        if dirty.contains(.placement) { next.board = local.board; next.lane = local.lane; next.rank = local.rank }
        if dirty.contains(.title) { next.title = local.title }
        if dirty.contains(.text) { next.text = local.text }
        if dirty.contains(.trashed) { next.trashed = local.trashed }
        return next
    }

    // MARK: One board per folder

    /// The board a folder shows when it holds more than one board note: the one with the folder's board id,
    /// otherwise the lowest id. Every client picks the same note.
    static func primaryBoardID(_ ids: [String], preferred: String?) -> String? {
        if let preferred, let match = ids.first(where: { $0.caseInsensitiveCompare(preferred) == .orderedSame }) { return match }
        return ids.min { less($0.uppercased(), $1.uppercased()) }
    }

    /// Moves the cards of an extra board note onto the primary board. A card keeps its lane when the merged board
    /// has it, otherwise it goes to the first lane, and it lands after the primary board's cards in that lane.
    static func rehome(_ merged: Doc, primary: String, moving: [Card], staying: [Card], now: Int64) -> [Card] {
        let lanes = sortedLanes(merged)
        let first = lanes.first?.id
        var last: [String: String] = [:]
        for card in sorted(staying.filter { validRank($0.rank) }) { last[card.lane] = card.rank }
        return sorted(moving).map { card in
            let lane = lanes.contains { $0.id == card.lane } ? card.lane : (first ?? card.lane)
            let rank = rankBetween(last[lane], nil)
            last[lane] = rank
            var next = card
            next.board = primary
            next.lane = lane
            next.rank = rank
            next.rev += 1
            next.modified = now
            return next
        }
    }
}
