import Foundation
import CryptoKit

/// Raindrop.io bookmarks as notes: collections are folders and raindrops are notes in a Raindrop folder.
/// The rules match `web/src/raindrop.ts`; `shared/raindrop-fixtures.json` keeps the two equal.
/// API reference: https://developer.raindrop.io
enum Raindrop {
    static let api = "https://api.raindrop.io/rest/v1"
    static let perPage = 50
    /// Unsorted holds raindrops with no collection. Dear keeps them at the top of the Raindrop folder.
    static let unsorted = -1
    static let trash = -99
    /// How often the stats date is read.
    static let pollInterval: TimeInterval = 60
    /// A full scan also runs this often, for collection edits that the stats date may not report.
    static let reconcileMs: Double = 30 * 60 * 1000
    static let collectionExtra = "rdc"

    /// A Raindrop collection.
    struct Folder: Equatable {
        var id: Int
        var title: String
        var parent: Int?
        var level: Int?
    }

    struct Highlight: Equatable {
        var text: String
        var note: String
    }

    struct Item: Equatable {
        var id: Int
        var collection: Int
        var title: String
        var link: String
        var excerpt: String
        var note: String
        var tags: [String]
        var highlights: [Highlight]
    }

    struct Fields: Equatable {
        var title: String
        var url: String
        var tags: [String]
        var excerpt: String
        var note: String
        var highlights: [Highlight]
    }

    /// Kept in the note so every device shares the remote id, the merge base, and the folder to return to.
    struct Stamp: Equatable {
        var id: String
        var base: String
        var folder: String
        var deleted = false
    }

    static func isRoot(_ name: String) -> Bool {
        name.range(of: #"^Raindrop(?: \d+)?$"#, options: .regularExpression) != nil
    }

    static func owns(folder: String) -> Bool {
        isRoot(folder.split(separator: "/").first.map(String.init) ?? "")
    }

    // MARK: Responses

    private static func int(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let double = number.doubleValue
        guard double.rounded() == double, abs(double) < 1e15 else { return nil }
        return Int(double)
    }

    static func collection(_ raw: Any?) -> Folder? {
        guard let row = raw as? [String: Any], let id = int(row["_id"]) else { return nil }
        return Folder(id: id, title: row["title"] as? String ?? "", parent: int((row["parent"] as? [String: Any])?["$id"]), level: int((row["access"] as? [String: Any])?["level"]))
    }

    static func item(_ raw: Any?) -> Item? {
        guard let row = raw as? [String: Any], let id = int(row["_id"]) else { return nil }
        let tags = (row["tags"] as? [Any] ?? []).compactMap { $0 as? String }
        let highlights = (row["highlights"] as? [Any] ?? []).compactMap { entry -> Highlight? in
            guard let entry = entry as? [String: Any], let text = entry["text"] as? String else { return nil }
            return Highlight(text: text, note: entry["note"] as? String ?? "")
        }
        return Item(id: id, collection: int((row["collection"] as? [String: Any])?["$id"]) ?? unsorted, title: row["title"] as? String ?? "",
                    link: row["link"] as? String ?? "", excerpt: row["excerpt"] as? String ?? "", note: row["note"] as? String ?? "", tags: tags, highlights: highlights)
    }

    /// `GET /user/stats`: the bookmark change date plus the counts of everything, Unsorted, and Trash.
    static func statsSignature(_ body: Any?) -> String {
        let row = body as? [String: Any]
        let changed = (row?["meta"] as? [String: Any])?["changedBookmarksDate"] as? String ?? ""
        var counts: [Int: Int] = [:]
        for entry in row?["items"] as? [Any] ?? [] {
            guard let entry = entry as? [String: Any], let id = int(entry["_id"]), let count = int(entry["count"]) else { continue }
            counts[id] = count
        }
        func show(_ id: Int) -> String { counts[id].map(String.init) ?? "" }
        return [changed, show(0), show(unsorted), show(trash)].joined(separator: "|")
    }

    // MARK: Note body

    private static func oneLine(_ value: String) -> String {
        value.replacingOccurrences(of: "\r\n", with: " ").replacingOccurrences(of: "\r", with: " ").replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func block(_ value: String) -> String {
        value.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func cleanTitle(_ value: String) -> String {
        let line = oneLine(value)
        return line.isEmpty ? "Untitled" : line
    }

    /// A collection name as a folder name. A slash would make another folder level.
    static func folderTitle(_ value: String) -> String {
        let line = oneLine(value).replacingOccurrences(of: #"[/\\]"#, with: "-", options: .regularExpression)
        return line.isEmpty ? "Untitled" : line
    }

    /// Front matter lists split on commas, and `#` starts a comment, so those characters are dropped from a tag.
    static func cleanTag(_ value: String) -> String {
        oneLine(value).replacingOccurrences(of: #"[,\[\]"'#]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func cleanHighlight(_ value: String) -> String {
        oneLine(value).replacingOccurrences(of: " — ", with: " - ")
    }

    static func normalize(_ fields: Fields) -> Fields {
        let tags = Array(Set(fields.tags.map(cleanTag).filter { !$0.isEmpty })).sorted { Array($0.utf16).lexicographicallyPrecedes(Array($1.utf16)) }
        return Fields(title: cleanTitle(fields.title), url: fields.url.trimmingCharacters(in: .whitespacesAndNewlines), tags: tags, excerpt: block(fields.excerpt), note: block(fields.note),
                      highlights: fields.highlights.map { Highlight(text: cleanHighlight($0.text), note: cleanHighlight($0.note)) }.filter { !$0.text.isEmpty })
    }

    static func fields(of item: Item) -> Fields {
        normalize(Fields(title: item.title, url: item.link, tags: item.tags, excerpt: item.excerpt, note: item.note, highlights: item.highlights))
    }

    /// Everything but the title, URL, and folder, in one string for the merge digest.
    static func extra(_ fields: Fields) -> String {
        let clean = normalize(fields)
        return ["rd1", clean.tags.joined(separator: "\u{2}"), clean.excerpt, clean.note, clean.highlights.map { "\($0.text)\u{2}\($0.note)" }.joined(separator: "\u{3}")].joined(separator: "\u{1}")
    }

    static func jsonString(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .withoutEscapingSlashes]), let text = String(data: data, encoding: .utf8) else { return "\"\"" }
        return text
    }

    static func stampLine(_ stamp: Stamp) -> String {
        let deleted = stamp.deleted ? ",\"deleted\":true" : ""
        return "<!-- dear-raindrop {\"id\":\(jsonString(stamp.id)),\"base\":\(jsonString(stamp.base)),\"folder\":\(jsonString(stamp.folder))\(deleted)} -->"
    }

    static func readStamp(_ raw: String) -> Stamp? {
        guard let data = raw.data(using: .utf8), let row = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let id = row["id"] as? String, let base = row["base"] as? String else { return nil }
        return Stamp(id: id, base: base, folder: row["folder"] as? String ?? "", deleted: (row["deleted"] as? Bool) == true)
    }

    private static func stampJSON(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = "<!-- dear-raindrop {", suffix = "} -->"
        guard trimmed.hasPrefix(prefix), trimmed.hasSuffix(suffix), trimmed.count >= prefix.count + suffix.count else { return nil }
        return "{" + String(trimmed.dropFirst(prefix.count).dropLast(suffix.count)) + "}"
    }

    static func compose(_ raw: Fields, stamp: Stamp? = nil) -> String {
        let fields = normalize(raw)
        let front = fields.tags.isEmpty ? "" : "---\ntags: [\(fields.tags.joined(separator: ", "))]\n---\n\n"
        var parts = ["# \(fields.title)"]
        if !fields.url.isEmpty { parts.append(fields.url) }
        if !fields.excerpt.isEmpty { parts.append(fields.excerpt.components(separatedBy: "\n").map { $0.isEmpty ? ">" : "> \($0)" }.joined(separator: "\n")) }
        if !fields.note.isEmpty { parts.append(fields.note) }
        if !fields.highlights.isEmpty {
            parts.append("## Highlights\n\n" + fields.highlights.map { $0.note.isEmpty ? "- \($0.text)" : "- \($0.text) — \($0.note)" }.joined(separator: "\n"))
        }
        if let stamp { parts.append(stampLine(stamp)) }
        return front + parts.joined(separator: "\n\n") + "\n"
    }

    static func markerBody(_ stamp: Stamp?) -> String {
        guard let stamp else { return "# _folder\n" }
        return "# _folder\n\n\(stampLine(stamp))\n"
    }

    private static func tagList(_ raw: String) -> [String] {
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let inner = value.hasPrefix("[") && value.hasSuffix("]") && value.count >= 2 ? String(value.dropFirst().dropLast()) : value
        return inner.components(separatedBy: ",").map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: #"^["']|["']$"#, with: "", options: .regularExpression)
        }.filter { !$0.isEmpty }
    }

    private static func isBlank(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    static func parse(_ body: String) -> (fields: Fields, stamp: Stamp?) {
        var rest = body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var tags: [String] = []
        if rest.hasPrefix("---\n") {
            var search = rest.index(rest.startIndex, offsetBy: 4)
            while let close = rest.range(of: "\n---", range: search..<rest.endIndex) {
                let after = close.upperBound
                if after == rest.endIndex || rest[after] == "\n" {
                    let inner = String(rest[rest.index(rest.startIndex, offsetBy: 4)..<close.lowerBound])
                    if let line = inner.components(separatedBy: "\n").first(where: { $0.hasPrefix("tags:") }) { tags = tagList(String(line.dropFirst(5))) }
                    rest = String(rest[(after == rest.endIndex ? after : rest.index(after: after))...])
                    break
                }
                search = rest.index(after: close.lowerBound)
            }
        }
        var stamp: Stamp?
        var lines: [String] = []
        for line in rest.components(separatedBy: "\n") {
            if let json = stampJSON(line) {
                if stamp == nil { stamp = readStamp(json) }
                continue
            }
            lines.append(line)
        }
        var index = 0
        while index < lines.count && isBlank(lines[index]) { index += 1 }
        let title = index < lines.count
            ? lines[index].trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: #"^#+\s*"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
            : ""
        var after = index + 1 < lines.count ? Array(lines[(index + 1)...]) : []
        var url = ""
        if let at = after.firstIndex(where: { $0.trimmingCharacters(in: .whitespacesAndNewlines).range(of: #"^https?://\S+$"#, options: [.regularExpression, .caseInsensitive]) != nil }) {
            url = after[at].trimmingCharacters(in: .whitespacesAndNewlines)
            after.remove(at: at)
        }
        let heading = after.firstIndex { $0.trimmingCharacters(in: .whitespacesAndNewlines).range(of: #"^##\s+highlights\s*$"#, options: [.regularExpression, .caseInsensitive]) != nil }
        let main = heading.map { Array(after[..<$0]) } ?? after
        let listed = heading.map { Array(after[($0 + 1)...]) } ?? []
        var at = 0
        while at < main.count && isBlank(main[at]) { at += 1 }
        var quote: [String] = []
        while at < main.count, main[at].range(of: #"^\s*>"#, options: .regularExpression) != nil {
            quote.append(main[at].replacingOccurrences(of: #"^\s*> ?"#, with: "", options: .regularExpression))
            at += 1
        }
        let highlights = listed.filter { $0.range(of: #"^\s*[-*] "#, options: .regularExpression) != nil }.compactMap { line -> Highlight? in
            let item = line.replacingOccurrences(of: #"^\s*[-*] "#, with: "", options: .regularExpression)
            let entry: Highlight
            if let split = item.range(of: " — ") {
                entry = Highlight(text: String(item[..<split.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines), note: String(item[split.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines))
            } else {
                entry = Highlight(text: item.trimmingCharacters(in: .whitespacesAndNewlines), note: "")
            }
            return entry.text.isEmpty ? nil : entry
        }
        let note = at < main.count ? main[at...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) : ""
        return (Fields(title: title, url: url, tags: tags, excerpt: quote.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines), note: note, highlights: highlights), stamp)
    }

    /// The body with its stamp replaced, or added at the end. The text above it is left as written.
    static func withStamp(_ body: String, _ stamp: Stamp?) -> String {
        var lines = body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n").filter { stampJSON($0) == nil }
        while let last = lines.last, isBlank(last) { lines.removeLast() }
        guard let stamp else { return lines.joined(separator: "\n") + "\n" }
        return lines.joined(separator: "\n") + "\n\n" + stampLine(stamp) + "\n"
    }

    static func hasStamp(_ body: String) -> Bool { body.contains("<!-- dear-raindrop ") }

    static func launchURL(body: String) -> URL? {
        let link = parse(body).fields.url
        guard let url = URL(string: link), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return nil }
        return url
    }

    // MARK: Planner input

    static func collectionNodeID(_ id: Int) -> String { "c\(id)" }

    /// Collections become folder nodes and raindrops leaf nodes, under the planner's root "0".
    static func nodes(_ collections: [Folder], _ items: [Item]) -> [BookmarkSync.Node] {
        let known = Set(collections.map(\.id))
        var nodes = collections.map { c in
            BookmarkSync.Node(id: collectionNodeID(c.id), parentId: c.parent.map { known.contains($0) ? collectionNodeID($0) : "0" } ?? "0",
                              title: folderTitle(c.title), url: nil, unmodifiable: c.level.map { $0 < 3 } ?? false, extra: collectionExtra)
        }
        for item in items where item.collection != trash {
            let f = fields(of: item)
            nodes.append(BookmarkSync.Node(id: String(item.id), parentId: known.contains(item.collection) ? collectionNodeID(item.collection) : "0", title: f.title, url: f.url, extra: extra(f)))
        }
        return nodes
    }

    /// The folder path under the Raindrop folder for each collection, the way the planner names them. The first of two equal paths wins.
    static func collectionPaths(_ collections: [Folder]) -> [String: Int] {
        let byID = Dictionary(collections.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        func path(_ c: Folder, _ seen: inout Set<Int>) -> String {
            let name = folderTitle(c.title)
            guard let parentID = c.parent, let parent = byID[parentID], !seen.contains(parent.id) else { return name }
            seen.insert(c.id)
            return "\(path(parent, &seen))/\(name)"
        }
        var paths: [String: Int] = [:]
        for c in collections {
            var seen = Set<Int>()
            let p = path(c, &seen)
            if paths[p] == nil { paths[p] = c.id }
        }
        return paths
    }

    /// The same note id on every client for one raindrop or collection, so two devices create one note.
    static func noteID(_ remoteID: String) -> UUID {
        let namespace = UUID(uuidString: "6F1C3C1E-9A8B-4D2E-B7A1-52A1D0C0FFEE")!
        var data = withUnsafeBytes(of: namespace.uuid) { Data($0) }
        data.append(Data("raindrop\u{0}\(remoteID)".utf8))
        var digest = Array(Insecure.SHA1.hash(data: data).prefix(16))
        digest[6] = (digest[6] & 0x0F) | 0x50
        digest[8] = (digest[8] & 0x3F) | 0x80
        return UUID(uuid: (digest[0], digest[1], digest[2], digest[3], digest[4], digest[5], digest[6], digest[7], digest[8], digest[9], digest[10], digest[11], digest[12], digest[13], digest[14], digest[15]))
    }

    // MARK: Rate limits

    /// Raindrop allows 120 requests a minute. Dear keeps its own count below that.
    static let budget = 100
    private static let maxRateRetries = 5
    private static let maxServerRetries = 3

    private static func headerNumber(_ header: (String) -> String?, _ names: String...) -> Double? {
        for name in names {
            guard let raw = header(name)?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty, let value = Double(raw), value.isFinite else { continue }
            return value
        }
        return nil
    }

    /// Epoch milliseconds when the window resets. A small value is read as seconds from now.
    static func resetAt(_ header: (String) -> String?, now: Double) -> Double? {
        guard let reset = headerNumber(header, "X-RateLimit-Reset", "RateLimit-Reset"), reset >= 0 else { return nil }
        return reset < 1e9 ? now + reset * 1000 : reset * 1000
    }

    /// Milliseconds to wait before retrying, or nil when the request should not be retried.
    static func retryDelay(status: Int, header: (String) -> String?, attempt: Int, now: Double) -> Double? {
        let backoff = min(60_000, 1000 * pow(2, Double(attempt)))
        if status == 429 {
            if attempt >= maxRateRetries { return nil }
            if let after = headerNumber(header, "Retry-After"), after >= 0 { return min(120_000, after * 1000) }
            if let reset = resetAt(header, now: now), reset > now { return min(120_000, reset - now + 250) }
            return backoff
        }
        if (500...599).contains(status) { return attempt < maxServerRetries ? backoff : nil }
        return nil
    }

    struct Limiter {
        var remaining: Double?
        var reset: Double?
        var sent: [Double] = []

        /// Milliseconds to wait before the next request: the server says it is spent, or Dear's own minute is full.
        func wait(now: Double) -> Double {
            var wait: Double = 0
            if let remaining, remaining <= 1, let reset, reset > now { wait = reset - now + 250 }
            let recent = sent.filter { now - $0 < 60_000 }
            if recent.count >= Raindrop.budget, let first = recent.first { wait = max(wait, first + 60_000 - now) }
            return wait
        }

        mutating func record(_ header: (String) -> String?, now: Double) {
            if let remaining = Raindrop.headerNumber(header, "X-RateLimit-Remaining", "RateLimit-Remaining") { self.remaining = remaining }
            if let reset = Raindrop.resetAt(header, now: now) { self.reset = reset }
        }
    }

    // MARK: Token record

    static let tokenRecordName = "Dear-Raindrop-Token-v1"
    /// Raindrop shows the Test token for an app you create on this page.
    static let tokenSettingsURL = URL(string: "https://app.raindrop.io/settings/integrations")!

    struct TokenSlot: Equatable {
        var token: String
        var modified: Double
    }

    static func validToken(_ token: String) -> Bool {
        token.range(of: #"^[\x21-\x7E]{1,512}$"#, options: .regularExpression) != nil
    }

    static func parseTokenPayload(_ payload: String) -> TokenSlot? {
        guard payload.count <= 4000, let data = payload.data(using: .utf8), let row = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let token = row["token"] as? String, let number = row["modified"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        let modified = number.doubleValue.rounded()
        guard modified.isFinite, modified >= 0, modified <= 1e15, token.isEmpty || validToken(token), !(token.isEmpty && modified <= 0) else { return nil }
        return TokenSlot(token: token, modified: modified)
    }

    static func encodeTokenPayload(_ slot: TokenSlot) -> String {
        "{\"token\":\(jsonString(slot.token)),\"modified\":\(Int64(slot.modified))}"
    }

    /// Same rules as the GitHub and GitLab token slots: the newer time wins, and an unsynced Keychain token is published once.
    static func mergeToken(local: TokenSlot?, remote: TokenSlot?, now: Double, localIsSource: Bool) -> (slot: TokenSlot?, writeLocal: Bool, writeRemote: Bool) {
        let localSet = local.map { !$0.token.isEmpty || $0.modified > 0 } ?? false
        let remoteSet = remote.map { !$0.token.isEmpty || $0.modified > 0 } ?? false
        if !localSet && !remoteSet { return (nil, false, false) }
        if !localSet, let remote { return (remote, true, false) }
        if let local, !remoteSet {
            let slot = local.modified > 0 ? local : TokenSlot(token: local.token, modified: now)
            return (slot, slot.modified != local.modified, true)
        }
        guard let local, let remote else { return (nil, false, false) }
        if local.token == remote.token {
            let modified = max(local.modified, remote.modified)
            return (TokenSlot(token: local.token, modified: modified), local.modified != modified, remote.modified != modified)
        }
        if !localIsSource && local.modified == 0 { return (remote, true, false) }
        if localIsSource && local.modified == 0 { return (TokenSlot(token: local.token, modified: now), true, true) }
        if remote.modified > local.modified { return (remote, true, false) }
        if local.modified > remote.modified { return (local, false, true) }
        return (remote, true, false)
    }
}
