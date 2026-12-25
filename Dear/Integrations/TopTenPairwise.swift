import Foundation

/// Pairwise ranking for Top 10. `shared/topten-pairwise-fixtures.json` pins insert, merge, skip, undo, "too close to call", and stopping early. `web/src/toptenPairwise.ts` matches this file.
enum PairSide: String, Equatable {
    case left, right
}

enum PairwiseMode: String, Equatable {
    case insert, rerank
}

enum PairwiseAction: Equatable {
    case choose(PairSide)
    case skip
    case undo
    case tooClose
    case stop
}

struct PairwiseView: Equatable {
    var mode: PairwiseMode
    var ranked: [String]
    var left: String?
    var right: String?
    var comparison: Int
    var maxComparisons: Int
    var done: Bool
    var stopped: Bool
    var skippedItem: Bool
}

enum TopTenPairwise {
    static func insertMaxComparisons(_ n: Int) -> Int {
        if n <= 0 { return 0 }
        return Int(ceil(log2(Double(n + 1))))
    }

    static func rerankMaxComparisons(_ n: Int) -> Int {
        if n <= 1 { return 0 }
        let mid = n / 2
        return rerankMaxComparisons(mid) + rerankMaxComparisons(n - mid) + (n - 1)
    }

    static func pad(_ ranked: [String], slots: Int = TopTen.slots) -> [String] {
        var next = filled(ranked)
        if next.count > slots { next = Array(next.prefix(slots)) }
        while next.count < slots { next.append("") }
        return next
    }

    static func move(_ entries: [String], from: Int, to: Int) -> [String] {
        var next = entries
        guard from != to, next.indices.contains(from), next.indices.contains(to) else { return next }
        let item = next.remove(at: from)
        next.insert(item, at: to)
        return next
    }

    static func sameItem(_ a: String, _ b: String) -> Bool {
        clean(a).lowercased() == clean(b).lowercased()
    }

    static func filled(_ items: [String]) -> [String] {
        items.map(clean).filter { !$0.isEmpty }
    }

    static func clean(_ value: String) -> String {
        value.replacingOccurrences(of: #"[\r\n]+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

final class PairwiseSession {
    private var state: EngineState
    private var history: [EngineState] = []

    private init(_ state: EngineState) {
        self.state = state
    }

    static func insert(ranked: [String], item: String) -> PairwiseSession {
        PairwiseSession(startInsert(ranked: ranked, item: item))
    }

    static func rerank(_ items: [String]) -> PairwiseSession {
        PairwiseSession(startRerank(items))
    }

    func view() -> PairwiseView {
        viewOf(state)
    }

    func choose(_ side: PairSide) {
        guard !state.done else { return }
        history.append(state)
        applyChoose(&state, side)
    }

    /// Insert: leave the list unchanged. Rerank: keep the current pair in its present order (left wins).
    func skip() {
        guard !state.done else { return }
        history.append(state)
        if case .insert(var insert) = state {
            insert.ranked = insert.original
            insert.done = true
            insert.skippedItem = true
            state = .insert(insert)
            return
        }
        applyChoose(&state, .left)
    }

    /// Keep the current position: insert at the midpoint, or keep the current pair order on a re-rank.
    func tooClose() {
        guard !state.done else { return }
        history.append(state)
        if case .insert(var insert) = state {
            finishInsert(&insert, at: insertMid(insert))
            insert.comparison += 1
            state = .insert(insert)
            return
        }
        applyChoose(&state, .left)
    }

    func undo() {
        if let previous = history.popLast() { state = previous }
    }

    /// Keep the order so far. Insert uses the original list unless the item was already placed.
    func stop() {
        if state.done {
            state.stopped = true
            return
        }
        history.append(state)
        state.stopped = true
        state.done = true
        if case .insert(var insert) = state {
            insert.ranked = insert.original
            state = .insert(insert)
            return
        }
        if case .rerank(var rerank) = state {
            rerank.ranked = flattenStopped(rerank)
            rerank.merge = nil
            rerank.ops = []
            rerank.results = []
            state = .rerank(rerank)
        }
    }
}

private struct InsertState: Equatable {
    var original: [String]
    var item: String
    var ranked: [String]
    var lo: Int
    var hi: Int
    var comparison: Int
    var maxComparisons: Int
    var done: Bool
    var stopped: Bool
    var skippedItem: Bool
}

private struct MergeState: Equatable {
    var left: [String]
    var right: [String]
    var li: Int
    var ri: Int
    var out: [String]
}

private enum SortOp: Equatable {
    case sort([String])
    case merge
}

private struct RerankState: Equatable {
    var original: [String]
    var ranked: [String]
    var ops: [SortOp]
    var results: [[String]]
    var merge: MergeState?
    var comparison: Int
    var maxComparisons: Int
    var done: Bool
    var stopped: Bool
    var skippedItem: Bool
}

private enum EngineState: Equatable {
    case insert(InsertState)
    case rerank(RerankState)

    var done: Bool {
        get {
            switch self {
            case .insert(let state): return state.done
            case .rerank(let state): return state.done
            }
        }
        set {
            switch self {
            case .insert(var state):
                state.done = newValue
                self = .insert(state)
            case .rerank(var state):
                state.done = newValue
                self = .rerank(state)
            }
        }
    }

    var stopped: Bool {
        get {
            switch self {
            case .insert(let state): return state.stopped
            case .rerank(let state): return state.stopped
            }
        }
        set {
            switch self {
            case .insert(var state):
                state.stopped = newValue
                self = .insert(state)
            case .rerank(var state):
                state.stopped = newValue
                self = .rerank(state)
            }
        }
    }
}

private func insertMid(_ state: InsertState) -> Int {
    (state.lo + state.hi) / 2
}

private func insertPair(_ state: InsertState) -> (String, String)? {
    if state.done || state.lo >= state.hi { return nil }
    return (state.item, state.ranked[insertMid(state)])
}

private func finishInsert(_ state: inout InsertState, at: Int) {
    var next = state.ranked
    let index = max(0, min(at, next.count))
    next.insert(state.item, at: index)
    state.ranked = next
    state.done = true
}

private func pumpInsert(_ state: inout InsertState) {
    if state.done { return }
    if state.lo >= state.hi { finishInsert(&state, at: state.lo) }
}

private func rerankPair(_ state: RerankState) -> (String, String)? {
    guard let merge = state.merge, !state.done else { return nil }
    if merge.li >= merge.left.count || merge.ri >= merge.right.count { return nil }
    return (merge.left[merge.li], merge.right[merge.ri])
}

private func finishMerge(_ state: inout RerankState) {
    guard var merge = state.merge else { return }
    while merge.li < merge.left.count {
        merge.out.append(merge.left[merge.li])
        merge.li += 1
    }
    while merge.ri < merge.right.count {
        merge.out.append(merge.right[merge.ri])
        merge.ri += 1
    }
    state.results.append(merge.out)
    state.merge = nil
}

private func flattenStopped(_ state: RerankState) -> [String] {
    var parts: [String] = []
    for row in state.results { parts.append(contentsOf: row) }
    if let merge = state.merge {
        parts.append(contentsOf: merge.out)
        parts.append(contentsOf: merge.left.dropFirst(merge.li))
        parts.append(contentsOf: merge.right.dropFirst(merge.ri))
    }
    for op in state.ops.reversed() {
        if case .sort(let items) = op { parts.append(contentsOf: items) }
    }
    return parts
}

private func pumpRerank(_ state: inout RerankState) {
    while !state.done {
        if state.merge != nil {
            let merge = state.merge!
            if merge.li < merge.left.count && merge.ri < merge.right.count { return }
            finishMerge(&state)
            continue
        }
        if state.ops.isEmpty {
            state.ranked = state.results.first ?? state.original
            state.done = true
            return
        }
        let op = state.ops.removeLast()
        if case .sort(let items) = op {
            if items.count <= 1 {
                state.results.append(items)
            } else {
                let mid = items.count / 2
                state.ops.append(.merge)
                state.ops.append(.sort(Array(items[mid...])))
                state.ops.append(.sort(Array(items[..<mid])))
            }
            continue
        }
        let right = state.results.popLast() ?? []
        let left = state.results.popLast() ?? []
        state.merge = MergeState(left: left, right: right, li: 0, ri: 0, out: [])
    }
}

private func startInsert(ranked: [String], item: String) -> EngineState {
    let original = TopTenPairwise.filled(ranked)
    let next = TopTenPairwise.clean(item)
    var state = InsertState(
        original: original,
        item: next,
        ranked: original,
        lo: 0,
        hi: original.count,
        comparison: 0,
        maxComparisons: TopTenPairwise.insertMaxComparisons(original.count),
        done: next.isEmpty,
        stopped: false,
        skippedItem: false
    )
    if next.isEmpty { return .insert(state) }
    if original.isEmpty {
        state.ranked = [next]
        state.done = true
        return .insert(state)
    }
    return .insert(state)
}

private func startRerank(_ items: [String]) -> EngineState {
    let original = TopTenPairwise.filled(items)
    var state = RerankState(
        original: original,
        ranked: original,
        ops: original.count > 1 ? [.sort(original)] : [],
        results: [],
        merge: nil,
        comparison: 0,
        maxComparisons: TopTenPairwise.rerankMaxComparisons(original.count),
        done: original.count <= 1,
        stopped: false,
        skippedItem: false
    )
    pumpRerank(&state)
    return .rerank(state)
}

private func viewOf(_ state: EngineState) -> PairwiseView {
    switch state {
    case .insert(let insert):
        let pair = insertPair(insert)
        let showing = pair != nil && !insert.done
        return PairwiseView(
            mode: .insert,
            ranked: insert.ranked,
            left: showing ? pair?.0 : nil,
            right: showing ? pair?.1 : nil,
            comparison: showing ? insert.comparison + 1 : insert.comparison,
            maxComparisons: insert.maxComparisons,
            done: insert.done,
            stopped: insert.stopped,
            skippedItem: insert.skippedItem
        )
    case .rerank(let rerank):
        let pair = rerankPair(rerank)
        let showing = pair != nil && !rerank.done
        return PairwiseView(
            mode: .rerank,
            ranked: rerank.ranked,
            left: showing ? pair?.0 : nil,
            right: showing ? pair?.1 : nil,
            comparison: showing ? rerank.comparison + 1 : rerank.comparison,
            maxComparisons: rerank.maxComparisons,
            done: rerank.done,
            stopped: rerank.stopped,
            skippedItem: rerank.skippedItem
        )
    }
}

private func applyChoose(_ state: inout EngineState, _ side: PairSide) {
    if state.done { return }
    switch state {
    case .insert(var insert):
        if insert.lo >= insert.hi {
            pumpInsert(&insert)
            state = .insert(insert)
            return
        }
        let mid = insertMid(insert)
        if side == .left { insert.hi = mid } else { insert.lo = mid + 1 }
        insert.comparison += 1
        pumpInsert(&insert)
        state = .insert(insert)
    case .rerank(var rerank):
        guard var merge = rerank.merge else { return }
        if side == .left {
            merge.out.append(merge.left[merge.li])
            merge.li += 1
        } else {
            merge.out.append(merge.right[merge.ri])
            merge.ri += 1
        }
        rerank.merge = merge
        rerank.comparison += 1
        pumpRerank(&rerank)
        state = .rerank(rerank)
    }
}

func applyPairwiseActions(_ session: PairwiseSession, _ actions: [PairwiseAction]) -> PairwiseView {
    for action in actions {
        switch action {
        case .choose(let side): session.choose(side)
        case .skip: session.skip()
        case .undo: session.undo()
        case .tooClose: session.tooClose()
        case .stop: session.stop()
        }
    }
    return session.view()
}
