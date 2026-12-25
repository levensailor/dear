import CloudKit
import CryptoKit
import Foundation

enum TopTenChallengeMode: String, Codable, CaseIterable {
    case guessMine = "guess_mine"
    case rankYours = "rank_yours"
    case group
}

struct TopTenGroupMember: Equatable {
    let name: String
    let items: [String]
}

struct TopTenGroupRankingEntry: Equatable {
    let item: String
    let key: String
    let points: Int
    let count: Int
}

struct TopTenGroupControversy: Equatable {
    let item: String
    /// Population variance of the ranks given by members who included the item.
    let variance: Double
    let highRank: Int
    let highBy: String
    let lowRank: Int
    let lowBy: String
}

struct TopTenGroupMemberMatch: Equatable {
    let name: String
    let percent: Int
}

struct TopTenGroupConsensusResult: Equatable {
    let memberCount: Int
    let ranking: [TopTenGroupRankingEntry]
    let consensus: [String]
    let matches: [TopTenGroupMemberMatch]
    let controversial: TopTenGroupControversy?
    let closest: TopTenGroupMemberMatch?
    let outlier: TopTenGroupMemberMatch?
}

enum TopTenGridCell: String, Codable, Equatable {
    case exact
    case close
    case off

    var emoji: String {
        switch self {
        case .exact: return "🟩"
        case .close: return "🟨"
        case .off: return "⬜"
        }
    }
}

struct TopTenRankOffRow: Equatable {
    let item: String
    let ownerRank: Int
    let friendRank: Int
    let diff: Int
    let cell: TopTenGridCell
}

struct TopTenRankOffResult: Equatable {
    let score: Int
    let grid: [TopTenGridCell]
    let emojiGrid: String
    let rows: [TopTenRankOffRow]
}

struct TopTenTasteMatchGap: Equatable {
    let item: String
    let ownerRank: Int
    let friendRank: Int
    let diff: Int
}

struct TopTenTasteMatchHotTake: Equatable {
    let item: String
    let friendRank: Int
    let ownerRank: Int?
}

struct TopTenTasteMatchResult: Equatable {
    let percent: Int
    let sharedTop3: [String]
    let biggestGap: TopTenTasteMatchGap?
    let hotTake: TopTenTasteMatchHotTake?
    let noOverlap: Bool
}

struct TopTenChallengeSnapshot: Codable, Equatable, Identifiable {
    var id: String { token }
    let token: String
    let listID: String
    let title: String
    let items: [String]
    let mode: TopTenChallengeMode
    let ownerName: String
    let created: Date?
    let expires: Date
    var revoked: Bool
    /// nil on Rank-Offs published before owner keys; their responses can no longer be read.
    let ownerKey: String?

    var isActive: Bool { !revoked && expires > Date() }

    init(
        token: String,
        listID: String,
        title: String,
        items: [String],
        mode: TopTenChallengeMode = .rankYours,
        ownerName: String,
        created: Date? = Date(),
        expires: Date,
        revoked: Bool,
        ownerKey: String? = nil
    ) {
        self.token = token
        self.listID = listID
        self.title = title
        self.items = items
        self.mode = mode
        self.ownerName = ownerName
        self.created = created
        self.expires = expires
        self.revoked = revoked
        self.ownerKey = ownerKey
    }
}

struct TopTenResponseItem: Identifiable, Equatable {
    let id: String
    let challenge: String
    let displayName: String
    let order: [String]
    let score: Int
    let created: Date

    static func parse(
        id: String,
        challenge: String?,
        displayName: String?,
        order: [String]?,
        score: Int?,
        created: Date?
    ) -> TopTenResponseItem? {
        guard let challenge, !challenge.isEmpty, let order, !order.isEmpty else { return nil }
        let cleanName = TopTenSocial.cleanDisplayName(displayName ?? "Friend")
        return TopTenResponseItem(
            id: id,
            challenge: challenge,
            displayName: cleanName.isEmpty ? "Friend" : String(cleanName.prefix(TopTenSocial.maxNameLength)),
            order: order,
            score: max(0, min(100, score ?? 0)),
            created: created ?? Date()
        )
    }
}

/// Pure scoring, normalization, Taste Match (RBO_ext, p=0.9), and share-card formatting.
/// Matches `web/src/toptenSocial.ts` and `shared/topten-social-fixtures.json`.
enum TopTenSocial {
    static let challengeRecordType = "DearTopTenChallenge"
    static let responseRecordType = "DearTopTenResponse"
    static let appOrigin = "https://my.dearnotes.app"
    static let lifetime: TimeInterval = 7 * 24 * 60 * 60
    static let maxResponses = 20
    static let minItems = 3
    static let maxItems = 10
    static let maxNameLength = 40

    static let ownerPath = "/api/topten/owner"
    static let ownerKeyHeader = "X-Dear-Owner-Key"
    static let ownerKeyBytes = 32

    static func challengeURL(token: String) -> URL {
        URL(string: "\(appOrigin)/?topten=\(token)")!
    }

    /// A random 256-bit secret as 64 lowercase hex characters. Only its hash leaves the device.
    static func generateOwnerKey() -> String {
        var generator = SystemRandomNumberGenerator()
        return (0..<ownerKeyBytes).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max, using: &generator)) }.joined()
    }

    /// Lowercase hex SHA-256 of the key's UTF-8 bytes, matching `key_hash` in `web/api/topten.py` and `hashTopTenKey` on the web.
    static func hashKey(_ key: String) -> String {
        SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// `GET /api/topten/owner?t=<token>` with the owner key in a header, so it never lands in a URL or server log.
    static func ownerResponsesRequest(token: String, ownerKey: String) -> URLRequest {
        var components = URLComponents(string: appOrigin + ownerPath)!
        components.queryItems = [URLQueryItem(name: "t", value: token)]
        var request = URLRequest(url: components.url!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue(ownerKey, forHTTPHeaderField: ownerKeyHeader)
        return request
    }

    private struct OwnerResponsesPayload: Decodable {
        struct Row: Decodable {
            let id: String
            let displayName: String?
            let order: [String]?
            let score: Int?
            let created: Double?
        }
        let state: String
        let responses: [Row]?
    }

    /// Parses `{"state":"ready","responses":[{"id","displayName","order","score","created"}]}`; `created` is epoch milliseconds.
    static func parseOwnerResponses(_ data: Data, token: String) -> [TopTenResponseItem]? {
        guard let payload = try? JSONDecoder().decode(OwnerResponsesPayload.self, from: data), payload.state == "ready" else { return nil }
        return (payload.responses ?? []).compactMap { row in
            TopTenResponseItem.parse(
                id: row.id,
                challenge: token,
                displayName: row.displayName,
                order: row.order,
                score: row.score,
                created: row.created.map { Date(timeIntervalSince1970: $0 / 1000) }
            )
        }.sorted { $0.created > $1.created }
    }

    /// `modifyRecords(saving:deleting:)` throws only when the whole operation fails; a refused record
    /// (for example a record type missing from the Production schema) comes back in its save results.
    @discardableResult
    static func requireSaved(_ results: [CKRecord.ID: Result<CKRecord, Error>], id: CKRecord.ID) throws -> CKRecord {
        guard let result = results[id] else { throw CKError(.unknownItem) }
        return try result.get()
    }

    static func cleanDisplayName(_ raw: String) -> String {
        raw.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func cleanTopic(_ topic: String) -> String {
        let stripped = topic
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"^top 10\b\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return stripped.isEmpty ? topic.trimmingCharacters(in: .whitespacesAndNewlines) : stripped
    }

    /// Unicode NFKC, case-folded, punctuation removed, inner whitespace collapsed, leading "the "/"a "/"an " stripped.
    static func normalize(_ text: String) -> String {
        let nfkc = text.precomposedStringWithCompatibilityMapping.lowercased()
        var cleaned = String()
        cleaned.reserveCapacity(nfkc.count)
        for scalar in nfkc.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) || CharacterSet.whitespacesAndNewlines.contains(scalar) {
                cleaned.unicodeScalars.append(scalar)
            } else {
                cleaned.append(" ")
            }
        }
        let collapsed = cleaned
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return collapsed
            .replacingOccurrences(of: #"^(?:the|a|an)\s+"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func detectDuplicate(_ items: [String]) -> (String, String)? {
        var seen: [String: String] = [:]
        for item in items {
            let key = normalize(item)
            if key.isEmpty { continue }
            if let prev = seen[key] { return (prev, item) }
            seen[key] = item
        }
        return nil
    }

    static func computeRankOff(owner: [String], friend: [String]) -> TopTenRankOffResult {
        let n = owner.count
        var friendIndex: [String: Int] = [:]
        for (idx, item) in friend.enumerated() {
            let key = normalize(item)
            if friendIndex[key] == nil { friendIndex[key] = idx }
        }

        var rows: [TopTenRankOffRow] = []
        rows.reserveCapacity(n)
        var totalDiff = 0
        for (ownerIdx, item) in owner.enumerated() {
            let fIdx = friendIndex[normalize(item)] ?? ownerIdx
            let diff = abs(fIdx - ownerIdx)
            totalDiff += diff
            let cell: TopTenGridCell = diff == 0 ? .exact : (diff <= 2 ? .close : .off)
            rows.append(TopTenRankOffRow(item: item, ownerRank: ownerIdx + 1, friendRank: fIdx + 1, diff: diff, cell: cell))
        }

        let maxDiff = (n * n) / 2
        let score: Int
        if maxDiff > 0 {
            let raw = 100.0 * (1.0 - Double(totalDiff) / Double(maxDiff))
            score = max(0, min(100, Int(raw.rounded())))
        } else {
            score = 100
        }
        let grid = rows.map(\.cell)
        let emojiGrid = grid.map(\.emoji).joined()
        return TopTenRankOffResult(score: score, grid: grid, emojiGrid: emojiGrid, rows: rows)
    }

    /// Extrapolated Rank-Biased Overlap (Webber et al. 2010, Eq. 32) with default p = 0.9.
    static func computeRBOExt(_ listA: [String], _ listB: [String], p: Double = 0.9) -> Double {
        var a = listA.map(normalize).filter { !$0.isEmpty }
        var b = listB.map(normalize).filter { !$0.isEmpty }
        if a.isEmpty || b.isEmpty { return 0.0 }
        if a.count < b.count { swap(&a, &b) }

        let l = a.count
        let s = b.count
        var seenA = Set<String>()
        var seenB = Set<String>()
        var overlap = 0
        var sum1 = 0.0
        var sum2 = 0.0
        var xs = 0
        var xl = 0

        for d in 1...l {
            let itemA = a[d - 1]
            if seenA.insert(itemA).inserted && seenB.contains(itemA) {
                overlap += 1
            }
            if d <= s {
                let itemB = b[d - 1]
                if seenB.insert(itemB).inserted && seenA.contains(itemB) {
                    overlap += 1
                }
            }
            if d == s { xs = overlap }
            if d == l { xl = overlap }
            let pd = pow(p, Double(d))
            sum1 += (Double(overlap) / Double(d)) * pd
            if d > s {
                sum2 += (Double(xs * (d - s)) / Double(s * d)) * pd
            }
        }

        return ((1.0 - p) / p) * (sum1 + sum2) + (Double(xl - xs) / Double(l) + Double(xs) / Double(s)) * pow(p, Double(l))
    }

    static func computeTasteMatch(owner: [String], friend: [String], p: Double = 0.9) -> TopTenTasteMatchResult {
        let percent = max(0, min(100, Int((computeRBOExt(owner, friend, p: p) * 100.0).rounded())))

        var ownerMap: [String: (item: String, rank: Int)] = [:]
        for (i, item) in owner.enumerated() {
            let key = normalize(item)
            if !key.isEmpty, ownerMap[key] == nil { ownerMap[key] = (item, i + 1) }
        }

        var friendMap: [String: (item: String, rank: Int)] = [:]
        for (i, item) in friend.enumerated() {
            let key = normalize(item)
            if !key.isEmpty, friendMap[key] == nil { friendMap[key] = (item, i + 1) }
        }

        let friendTop3 = Set(friend.prefix(3).map(normalize).filter { !$0.isEmpty })
        let sharedTop3 = owner.prefix(3).filter { friendTop3.contains(normalize($0)) }

        var overlapCount = 0
        var biggestGap: TopTenTasteMatchGap?
        for (i, item) in owner.enumerated() {
            let key = normalize(item)
            guard let match = friendMap[key] else { continue }
            overlapCount += 1
            let diff = abs(match.rank - (i + 1))
            if diff > 0, (biggestGap == nil || diff > biggestGap!.diff) {
                biggestGap = TopTenTasteMatchGap(item: item, ownerRank: i + 1, friendRank: match.rank, diff: diff)
            }
        }

        var hotTake: TopTenTasteMatchHotTake?
        for (i, item) in friend.prefix(3).enumerated() {
            let key = normalize(item)
            if ownerMap[key] == nil {
                hotTake = TopTenTasteMatchHotTake(item: item, friendRank: i + 1, ownerRank: nil)
                break
            }
        }
        if hotTake == nil && owner.count >= 4 {
            let bottomHalfStart = (owner.count / 2) + 1
            for (i, item) in friend.prefix(3).enumerated() {
                let key = normalize(item)
                if let inOwner = ownerMap[key], inOwner.rank >= bottomHalfStart {
                    hotTake = TopTenTasteMatchHotTake(item: inOwner.item, friendRank: i + 1, ownerRank: inOwner.rank)
                    break
                }
            }
        }

        return TopTenTasteMatchResult(
            percent: percent,
            sharedTop3: Array(sharedTop3),
            biggestGap: biggestGap,
            hotTake: hotTake,
            noOverlap: overlapCount == 0
        )
    }

    static func rankOffShareText(topic: String, emojiGrid: String, score: Int, token: String) -> String {
        let name = cleanTopic(topic)
        return "Dear Top 10 · \(name.isEmpty ? "Top 10" : name)\n\(emojiGrid)  \(score)/100\nmy.dearnotes.app/?topten=\(token)"
    }

    static func tasteMatchShareText(topic: String, percent: Int) -> String {
        let name = cleanTopic(topic)
        return "Dear Taste Match · \(name.isEmpty ? "Top 10" : name)\n\(percent)%"
    }

    static func shareInviteText(topic: String, count: Int = 10, mode: TopTenChallengeMode = .rankYours) -> String {
        let name = cleanTopic(topic)
        if mode == .group { return "Let's make a group Top 10 \(name). Add yours and see what we all agree on." }
        return "I made my Top 10 \(name). Make yours and let's see how our taste matches."
    }

    static func groupShareText(topic: String, memberCount: Int, percent: Int) -> String {
        let name = cleanTopic(topic)
        return "Dear Group Top 10 · \(name.isEmpty ? "Top 10" : name)\n\(memberCount) lists · \(percent)% in sync with the group"
    }

    private static func precedesByCodePoint(_ a: String, _ b: String) -> Bool {
        a.unicodeScalars.lexicographicallyPrecedes(b.unicodeScalars)
    }

    /// Owner first (when they ranked at least the minimum), then responses oldest first, ties by response ID.
    static func groupMembers(ownerName: String, ownerItems: [String], responses: [TopTenResponseItem]) -> [TopTenGroupMember] {
        var members: [TopTenGroupMember] = []
        if ownerItems.count >= minItems {
            let name = ownerName.trimmingCharacters(in: .whitespacesAndNewlines)
            members.append(TopTenGroupMember(name: name.isEmpty ? "Owner" : name, items: ownerItems))
        }
        let sorted = responses.sorted { a, b in
            a.created != b.created ? a.created < b.created : precedesByCodePoint(a.id, b.id)
        }
        members += sorted.map { TopTenGroupMember(name: $0.displayName, items: $0.order) }
        return members
    }

    /// Borda count consensus: #1 earns 10 points, #2 earns 9, and so on. Items match by normalized text and show the first
    /// member's original wording. Ties break by how many members included the item, then by normalized text in code point order.
    static func computeGroupConsensus(_ members: [TopTenGroupMember], p: Double = 0.9) -> TopTenGroupConsensusResult {
        struct Vote { let rank: Int; let by: String }
        struct Tally { let item: String; let key: String; var points: Int; var votes: [Vote] }

        var tallies: [String: Tally] = [:]
        for member in members {
            var seen = Set<String>()
            var rank = 0
            for raw in member.items {
                let key = normalize(raw)
                if key.isEmpty || seen.contains(key) { continue }
                seen.insert(key)
                rank += 1
                if rank > maxItems { break }
                var tally = tallies[key] ?? Tally(item: raw, key: key, points: 0, votes: [])
                tally.points += maxItems + 1 - rank
                tally.votes.append(Vote(rank: rank, by: member.name))
                tallies[key] = tally
            }
        }

        let sorted = tallies.values.sorted { a, b in
            if a.points != b.points { return a.points > b.points }
            if a.votes.count != b.votes.count { return a.votes.count > b.votes.count }
            return precedesByCodePoint(a.key, b.key)
        }
        let ranking = sorted.map { TopTenGroupRankingEntry(item: $0.item, key: $0.key, points: $0.points, count: $0.votes.count) }
        let consensus = ranking.prefix(maxItems).map(\.item)

        var controversial: TopTenGroupControversy?
        var bestNum = 0
        var bestDen = 1
        for tally in sorted where tally.votes.count >= 2 {
            let k = tally.votes.count
            let sum = tally.votes.reduce(0) { $0 + $1.rank }
            let sumSq = tally.votes.reduce(0) { $0 + $1.rank * $1.rank }
            let num = k * sumSq - sum * sum
            let den = k * k
            guard num > 0, num * bestDen > bestNum * den else { continue }
            bestNum = num
            bestDen = den
            var high = tally.votes[0]
            var low = tally.votes[0]
            for vote in tally.votes {
                if vote.rank < high.rank { high = vote }
                if vote.rank > low.rank { low = vote }
            }
            controversial = TopTenGroupControversy(
                item: tally.item,
                variance: Double(num) / Double(den),
                highRank: high.rank,
                highBy: high.by,
                lowRank: low.rank,
                lowBy: low.by
            )
        }

        let matches = members.map { member in
            TopTenGroupMemberMatch(
                name: member.name,
                percent: max(0, min(100, Int((computeRBOExt(member.items, consensus, p: p) * 100.0).rounded())))
            )
        }
        var closest: TopTenGroupMemberMatch?
        var outlier: TopTenGroupMemberMatch?
        if matches.count >= 2 {
            closest = matches.reduce(matches[0]) { $1.percent > $0.percent ? $1 : $0 }
        }
        if matches.count >= 3, let top = closest {
            let low = matches.reduce(matches[0]) { $1.percent < $0.percent ? $1 : $0 }
            if low.percent < top.percent { outlier = low }
        }

        return TopTenGroupConsensusResult(
            memberCount: members.count,
            ranking: ranking,
            consensus: consensus,
            matches: matches,
            controversial: controversial,
            closest: closest,
            outlier: outlier
        )
    }

    static func scoreBand(score: Int, mode: TopTenChallengeMode, ownerName: String = "your friend") -> String {
        let owner = ownerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "your friend" : ownerName
        switch mode {
        case .guessMine:
            if score >= 100 { return "Mind reader." }
            if score >= 80 { return "You know \(owner) well." }
            if score >= 60 { return "Pretty close." }
            if score >= 40 { return "Half right." }
            if score >= 20 { return "Bold guesses." }
            return "Not even close. Respect."
        case .rankYours, .group:
            if score >= 100 { return "Same brain." }
            if score >= 80 { return "Basically twins." }
            if score >= 60 { return "Lots in common." }
            if score >= 40 { return "Some common ground." }
            if score >= 20 { return "Different tastes." }
            return "Total opposites. Respect."
        }
    }
}
