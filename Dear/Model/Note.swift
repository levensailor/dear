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
    private static let tagRE = try! NSRegularExpression(pattern: "(?:^|\\s)#([\\p{L}][\\p{L}\\p{N}_\\-/]*)", options: [.anchorsMatchLines])
    private static let todoRE = try! NSRegularExpression(pattern: "^\\s*[-*+]\\s\\[ \\]", options: [.anchorsMatchLines])
    private static let mdChars = CharacterSet(charactersIn: "#*_`>[]~")

    private mutating func derive() {
        var first: String?
        var rest: [String] = []
        body.enumerateLines { line, stop in
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.isEmpty { return }
            if first == nil { first = t; return }
            rest.append(t)
            if rest.count >= 3 { stop = true }
        }
        let rawTitle = (first ?? "").replacingOccurrences(of: "^#+\\s*", with: "", options: .regularExpression)
        title = rawTitle.isEmpty ? "Untitled" : rawTitle
        let snip = rest.joined(separator: " ").unicodeScalars.filter { !Note.mdChars.contains($0) }
        snippet = String(String.UnicodeScalarView(snip).prefix(140))

        let ns = body as NSString
        let full = NSRange(location: 0, length: ns.length)
        let stripped = Note.fenceRE.stringByReplacingMatches(in: body, range: full, withTemplate: " ") as NSString
        var found = Set<String>()
        Note.tagRE.enumerateMatches(in: stripped as String, range: NSRange(location: 0, length: stripped.length)) { m, _, _ in
            if let m, m.numberOfRanges > 1 { found.insert(stripped.substring(with: m.range(at: 1))) }
        }
        tags = found.sorted()
        hasOpenTodo = Note.todoRE.firstMatch(in: body, range: full) != nil
    }
}
