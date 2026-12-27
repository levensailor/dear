import Foundation

struct Note: Identifiable, Equatable, Hashable {
    static let trashFolder = NotePaths.trashFolder

    let id: UUID
    /// Path relative to the notes root, e.g. "Recipes/Pasta.md".
    var path: String { didSet { locate() } }
    var modified: Date
    var body: String { didSet { derive() } }

    /// The folder part of `path`, or "" at the root. Lists read it for every note, so it is worked out once per path.
    private(set) var folder = ""
    /// A bookmark folder's `_folder.md`, which no list shows.
    private(set) var isFolderMarker = false
    /// The text holds a Kanban board or a mind map, so the general lists leave the note out.
    private(set) var holdsBoard = false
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
        locate()
        derive()
    }

    private mutating func locate() {
        let dir = (path as NSString).deletingLastPathComponent
        folder = dir == "." ? "" : dir
        isFolderMarker = BookmarkSync.isMarkerPath(path)
    }

    var isTrashed: Bool { NotePaths.isTrashed(path) }

    private static let fenceRE = try! NSRegularExpression(pattern: "```[\\s\\S]*?(```|$)|`[^`\\n]*`")
    private static let headingRE = try! NSRegularExpression(pattern: "^#{1,6}[ \\t]+.*$", options: [.anchorsMatchLines])
    private static let tagRE = try! NSRegularExpression(pattern: "(?:^|\\s)#([\\p{L}][\\p{L}\\p{N}_\\-/]*)", options: [.anchorsMatchLines])
    private static let todoRE = try! NSRegularExpression(pattern: "^\\s*[-*+]\\s\\[ \\]", options: [.anchorsMatchLines])
    private static let mdChars = CharacterSet(charactersIn: "#*_`>[]~")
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
        let prose = FrontMatter.split(body).rest
        var first: String?
        var rest: [String] = []
        prose.enumerateLines { line, stop in
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { return }
            if first == nil { first = t; return }
            let p = Note.plain(t)
            if p.isEmpty { return }
            rest.append(p)
            if rest.count >= 3 { stop = true }
        }
        title = FrontMatter.noteTitle(body)
        titleKey = WikiLink.key(title)
        let snip = rest.joined(separator: " ").unicodeScalars.filter { !Note.mdChars.contains($0) }
        snippet = String(String.UnicodeScalarView(snip).prefix(140))

        let ns = body as NSString
        let full = NSRange(location: 0, length: ns.length)
        let fenced = Note.fenceRE.stringByReplacingMatches(in: prose, range: NSRange(location: 0, length: (prose as NSString).length), withTemplate: " ")
        let stripped = Note.headingRE.stringByReplacingMatches(in: fenced, range: NSRange(location: 0, length: (fenced as NSString).length), withTemplate: " ") as NSString
        var found = Set(FrontMatter.noteTags(body))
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
        holdsBoard = Kanban.looksLikeBoard(body) || MindMap.looksLikeMap(body)
        searchKey = Note.fold(body)
    }

    /// Front matter and the leading heading line, including the newline after it, then everything below.
    /// The title field shows the heading. The rendered note does not, and deleting body text must not remove it.
    static func titleHeadingSplit(_ body: String) -> (prefix: String, rest: String) {
        let parts = FrontMatter.titleParts(body)
        return (parts.front + parts.heading, parts.rest)
    }

    /// Puts a dropped title heading back under the front matter. A body edit that already has a heading is left alone, so a rename can change it.
    static func keepingTitleHeading(previous: String, edited: String) -> String {
        let old = FrontMatter.titleParts(previous)
        guard !old.heading.isEmpty, FrontMatter.titleParts(edited).heading.isEmpty else { return edited }
        let split = FrontMatter.split(edited)
        return split.head + old.heading + split.rest
    }

    /// Puts `title` where the note's title comes from. A heading keeps its level. An empty note becomes a heading.
    static func replacingTitle(_ body: String, with title: String) -> String {
        FrontMatter.retitled(body, title)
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
