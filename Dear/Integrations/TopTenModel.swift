import Foundation

/// Ranked lists stored as notes in a Top 10 folder: a heading with the topic, then slots 1 to 10.
/// The starter topics and the parsing fixtures are `shared/top10.json`; `web/src/topten.ts` matches this file.
enum TopTen {
    static let slots = 10
    static let folder = "Top 10"

    private struct Shared: Decodable { var topics: [String] }

    static let topics: [String] = {
        let bundles = [Bundle.main, Bundle(for: BundleToken.self)]
        let url = bundles.lazy.compactMap { $0.url(forResource: "top10", withExtension: "json") ?? $0.url(forResource: "top10", withExtension: "json", subdirectory: "shared") }.first
        guard let url, let data = try? Data(contentsOf: url), let shared = try? JSONDecoder().decode(Shared.self, from: data) else { return [] }
        return shared.topics.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }()

    private final class BundleToken {}

    static func isRoot(_ folder: String) -> Bool {
        folder.range(of: #"^Top 10(?: \d+)?$"#, options: .regularExpression) != nil
    }

    static func isTree(_ folder: String) -> Bool {
        guard let top = folder.split(separator: "/").first else { return false }
        return isRoot(String(top))
    }

    /// The tile title: "Top 10" before the topic, unless the topic already starts with it.
    static func heading(_ topic: String) -> String {
        let clean = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        if clean.isEmpty { return "Top 10" }
        return hasPrefix(clean) ? clean : "Top 10 \(clean)"
    }

    /// Starter topics with no list yet, so adding the integration again never makes a second copy.
    static func missing(existing: [String], topics: [String] = topics) -> [String] {
        let have = Set(existing.map(key))
        return topics.filter { !have.contains(key($0)) }
    }

    /// Slots 1 to 10 from the note. A missing slot is empty, and the first line for a number wins.
    static func entries(_ body: String) -> [String] {
        var found = [String?](repeating: nil, count: slots)
        for line in stripFrontMatter(body).components(separatedBy: "\n") {
            let text = line.hasSuffix("\r") ? String(line.dropLast()) : line
            let whole = NSRange(text.startIndex..., in: text)
            guard let match = slotLine.firstMatch(in: text, range: whole),
                  let numberRange = Range(match.range(at: 1), in: text), let number = Int(text[numberRange]),
                  let entryRange = Range(match.range(at: 2), in: text) else { continue }
            let at = number - 1
            if at >= 0, at < slots, found[at] == nil { found[at] = String(text[entryRange]) }
        }
        return found.map { $0 ?? "" }
    }

    static func body(topic: String, entries: [String] = []) -> String {
        let lines = (0..<slots).map { at -> String in
            let entry = at < entries.count ? clean(entries[at]) : ""
            return entry.isEmpty ? "\(at + 1)." : "\(at + 1). \(entry)"
        }
        return "# \(clean(topic))\n\n" + lines.joined(separator: "\n") + "\n"
    }

    /// Sets one slot from the note as it is now, so editing two slots quickly keeps both. Front matter stays.
    static func setting(_ body: String, topic: String, slot: Int, to value: String) -> String {
        guard (0..<slots).contains(slot) else { return body }
        var list = entries(body)
        list[slot] = clean(value)
        return replacing(body, topic: topic, entries: list)
    }

    /// Writes slots 1 to 10 from the list as it is now. Front matter stays.
    static func replacing(_ body: String, topic: String, entries list: [String]) -> String {
        var padded = list
        if padded.count > slots { padded = Array(padded.prefix(slots)) }
        while padded.count < slots { padded.append("") }
        padded = padded.map(clean)
        var front = frontMatter(body)
        if !front.isEmpty, !front.hasSuffix("\n") { front += "\n" }
        return front + (front.isEmpty ? "" : "\n") + self.body(topic: topic, entries: padded)
    }

    private static func clean(_ value: String) -> String {
        value.replacingOccurrences(of: #"[\r\n]+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func hasPrefix(_ topic: String) -> Bool {
        topic.range(of: #"^top 10\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func key(_ topic: String) -> String {
        topic.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #"^top 10\b\s*"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    private static let slotLine = try! NSRegularExpression(pattern: #"^\s*(\d{1,2})\.[ \t]*(.*?)\s*$"#)

    private static let frontPattern = #"^---\r?\n[\s\S]*?\r?\n---(?:\r?\n|$)"#

    private static func frontMatter(_ body: String) -> String {
        guard let range = body.range(of: frontPattern, options: .regularExpression) else { return "" }
        return String(body[range])
    }

    private static func stripFrontMatter(_ body: String) -> String {
        guard let range = body.range(of: frontPattern, options: .regularExpression) else { return body }
        return String(body[range.upperBound...])
    }
}
