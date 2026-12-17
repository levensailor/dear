import Foundation

/// Moving boards written by older clients, which kept cards inside the note, to card records.
extension Kanban {
    /// Turns cards embedded by an older client into card records and returns the note without them. A record with
    /// a higher revision is kept, and a tombstone removes a card whose revision it covers. Running it twice changes nothing.
    static func importLegacy(_ doc: Doc, board: String, known: [String: Card], now: Int64) -> (cards: [Card], doc: Doc)? {
        var tombs: [String: Int] = [:]
        for tomb in doc.deleted { tombs[tomb.id] = tomb.rev }
        var upserts: [String: Card] = [:]
        for legacy in doc.cards {
            if let existing = known[legacy.id] {
                if existing.rev < legacy.rev {
                    var next = existing
                    next.board = board; next.lane = legacy.lane; next.rank = legacy.rank; next.title = legacy.title
                    next.text = legacy.text; next.rev = legacy.rev; next.trashed = 0; next.modified = now
                    upserts[legacy.id] = next
                } else if !validRank(existing.rank) {
                    var next = existing
                    next.board = board
                    next.rank = existing.lane == legacy.lane ? legacy.rank : rankBetween(legacy.rank, nil)
                    next.modified = now
                    upserts[legacy.id] = next
                }
            } else {
                upserts[legacy.id] = Card(id: legacy.id, board: board, lane: legacy.lane, rank: legacy.rank, title: legacy.title,
                                          text: legacy.text, rev: legacy.rev, trashed: 0, modified: now)
            }
        }
        for card in known.values where card.board == board && card.trashed == 0 && upserts[card.id] == nil {
            if let rev = tombs[card.id], rev >= card.rev {
                var next = card
                next.trashed = now; next.rev = rev; next.modified = now
                upserts[card.id] = next
            }
        }
        if upserts.isEmpty && doc.version == 2 && doc.cards.isEmpty { return nil }
        var clean = doc
        clean.cards = []
        clean.version = 2
        return (Array(upserts.values), clean)
    }

    /// A card record without a usable rank, from an older client. A tombstone removes it; otherwise it goes last in its lane.
    static func settleUnranked(_ doc: Doc, _ card: Card, among cards: [Card], now: Int64) -> Card? {
        guard !validRank(card.rank) else { return nil }
        if let tomb = doc.deleted.first(where: { $0.id == card.id }), tomb.rev >= card.rev, card.trashed == 0 {
            var next = card
            next.trashed = now; next.rev = tomb.rev; next.modified = now
            return next
        }
        let lane = doc.lanes.contains { $0.id == card.lane } ? card.lane : (sortedLanes(doc).first?.id ?? card.lane)
        let last = sorted(cards.filter { $0.lane == lane && $0.id != card.id && validRank($0.rank) }).last?.rank
        var next = card
        next.lane = lane
        next.rank = rankBetween(last, nil)
        next.modified = now
        return next
    }

    static func expired(_ cards: some Sequence<Card>, now: Int64) -> [Card] {
        cards.filter { $0.trashed > 0 && now - $0.trashed > trashRetention }
    }
}
