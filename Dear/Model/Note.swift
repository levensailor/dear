import Foundation

struct Note: Identifiable, Equatable, Hashable {
    static let trashFolder = "_Trash"

    let id: UUID
    /// Path relative to the notes root, e.g. "Recipes/Pasta.md".
    var path: String
    var modified: Date
    var body: String { didSet { derive() } }

    private(set) var title = "Untitled"
    private(set) var snippet = ""
    private(set) var tags: [String] = []
    private(set) var hasOpenTodo = false
    /// The title as wiki links look it up (`WikiLink.key`).
    private(set) var titleKey = ""
    /// Keys of the notes this one links to with `[[Title]]` (outside code).
    private(set) var wikiLinks: [String] = []
    /// Case-folded body, precomputed so search is a byte scan instead of a locale-aware compare per note.
    private(set) var searchKey = ""

    init(id: UUID = UUID(), path: String, body: String, modified: Date) {
        self.id = id
        self.path = path
        self.body = body
        self.modified = modified
        derive()
    }

    var folder: String {
        let ns = path as NSString
        let dir = ns.deletingLastPathComponent
        return dir == "." ? "" : dir
    }
    var isTrashed: Bool { path.hasPrefix(Note.trashFolder + "/") }

    private static let fenceRE = try! NSRegularExpression(pattern: "```[\\s\\S]*?(```|$)|`[^`\\n]*`")
    private static let headingRE = try! NSRegularExpression(pattern: "^#{1,6}[ \\t]+.*$", options: [.anchorsMatchLines])
    private static let tagRE = try! NSRegularExpression(pattern: "(?:^|\\s)#([\\p{L}][\\p{L}\\p{N}_\\-/]*)", options: [.anchorsMatchLines])
    private static let todoRE = try! NSRegularExpression(pattern: "^\\s*[-*+]\\s\\[ \\]", options: [.anchorsMatchLines])
    private static let mdChars = CharacterSet(charactersIn: "#*_`>[]~")
    private static let frontMatterRE = try! NSRegularExpression(pattern: "\\A---\\r?\\n[\\s\\S]*?\\r?\\n---\\r?\\n?")
    private static let imageRE = try! NSRegularExpression(pattern: "!\\[[^\\]\\n]*\\]\\([^)\\n]*\\)")
    private static let linkRE = try! NSRegularExpression(pattern: "\\[([^\\]\\n]*)\\]\\([^)\\n]*\\)")

    /// A line for the snippet: pictures dropped, links reduced to their text.
    private static func plain(_ line: String) -> String {
        guard line.contains("](") else { return line }
        let ns = NSMutableString(string: line)
        imageRE.replaceMatches(in: ns, range: NSRange(location: 0, length: ns.length), withTemplate: "")
        linkRE.replaceMatches(in: ns, range: NSRange(location: 0, length: ns.length), withTemplate: "$1")
        return (ns as String).replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespaces)
    }

    private mutating func derive() {
        var first: String?
        var rest: [String] = []
        Note.withoutFrontMatter(body).enumerateLines { line, stop in
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { return }
            if first == nil { first = t; return }
            let p = Note.plain(t)
            if p.isEmpty { return }
            rest.append(p)
            if rest.count >= 3 { stop = true }
        }
        let rawTitle = (first ?? "").replacingOccurrences(of: "^#+\\s*", with: "", options: .regularExpression)
        title = rawTitle.isEmpty ? "Untitled" : rawTitle
        titleKey = WikiLink.key(title)
        let snip = rest.joined(separator: " ").unicodeScalars.filter { !Note.mdChars.contains($0) }
        snippet = String(String.UnicodeScalarView(snip).prefix(140))

        let ns = body as NSString
        let full = NSRange(location: 0, length: ns.length)
        let fenced = Note.fenceRE.stringByReplacingMatches(in: body, range: full, withTemplate: " ")
        let stripped = Note.headingRE.stringByReplacingMatches(in: fenced, range: NSRange(location: 0, length: (fenced as NSString).length), withTemplate: " ") as NSString
        var found = Set<String>()
        Note.tagRE.enumerateMatches(in: stripped as String, range: NSRange(location: 0, length: stripped.length)) { m, _, _ in
            if let m, m.numberOfRanges > 1 { found.insert(stripped.substring(with: m.range(at: 1))) }
        }
        tags = found.sorted()
        if stripped.range(of: "[[").location != NSNotFound {
            var links: [String] = []
            WikiLink.regex.enumerateMatches(in: stripped as String, range: NSRange(location: 0, length: stripped.length)) { m, _, _ in
                if let m { links.append(WikiLink.key(stripped.substring(with: m.range(at: 1)))) }
            }
            wikiLinks = Array(Set(links)).sorted()
        } else {
            wikiLinks = []
        }
        hasOpenTodo = Note.todoRE.firstMatch(in: body, range: full) != nil
        searchKey = Note.fold(body)
    }

    private static func withoutFrontMatter(_ body: String) -> String {
        let split = splittingFrontMatter(body)
        return split.rest
    }

    /// The front matter fence, when the note starts with one, and everything after it.
    private static func splittingFrontMatter(_ body: String) -> (head: String, rest: String) {
        let ns = body as NSString
        let full = NSRange(location: 0, length: ns.length)
        guard let match = frontMatterRE.firstMatch(in: body, range: full), match.range.location == 0 else { return ("", body) }
        let end = match.range.location + match.range.length
        return (ns.substring(to: end), ns.substring(from: end))
    }

    /// The leading heading line, including the newline after it, and everything below.
    /// The title field shows this line. The rendered note does not, and deleting body text must not remove it.
    static func titleHeadingSplit(_ body: String) -> (prefix: String, rest: String) {
        let normalized = body.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var index = 0
        while index < lines.count, lines[index].trimmingCharacters(in: .whitespaces).isEmpty { index += 1 }
        guard index < lines.count, lines[index].range(of: #"^ {0,3}#{1,6}[ \t]+"#, options: .regularExpression) != nil else { return ("", body) }
        var prefix = lines[0...index].joined(separator: "\n")
        if index + 1 < lines.count || normalized.hasSuffix("\n") { prefix += "\n" }
        return (prefix, lines[(index + 1)...].joined(separator: "\n"))
    }

    /// Puts a dropped title heading back. A body edit that already has a heading is left alone, so a rename can change it.
    static func keepingTitleHeading(previous: String, edited: String) -> String {
        let old = titleHeadingSplit(previous)
        guard !old.prefix.isEmpty, titleHeadingSplit(edited).prefix.isEmpty else { return edited }
        return old.prefix + edited
    }

    /// Puts `title` on the first line of the note. A heading keeps its level. An empty note becomes a heading.
    static func replacingTitle(_ body: String, with title: String) -> String {
        let name = title.replacingOccurrences(of: "[\r\n]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return body }
        let split = splittingFrontMatter(body)
        var lines = split.rest.components(separatedBy: "\n")
        let index = lines.firstIndex { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard let index else { return split.head + "# \(name)\n" }
        let trimmed = lines[index].trimmingCharacters(in: .whitespaces)
        if let hashes = trimmed.range(of: #"^#{1,6}(?=[ \t])"#, options: .regularExpression) {
            lines[index] = String(trimmed[hashes]) + " " + name
        } else {
            lines[index] = name
        }
        return split.head + lines.joined(separator: "\n")
    }

    static func fold(_ s: String) -> String { s.folding(options: .caseInsensitive, locale: .current) }

    /// `query` must already be folded with `Note.fold`.
    func matches(folded query: String) -> Bool {
        var key = searchKey
        var q = query
        return key.withUTF8 { k in
            q.withUTF8 { qb in
                guard qb.count > 0 else { return true }
                guard qb.count <= k.count, let kb = k.baseAddress, let qp = qb.baseAddress else { return false }
                return memmem(kb, k.count, qp, qb.count) != nil
            }
        }
    }
}
