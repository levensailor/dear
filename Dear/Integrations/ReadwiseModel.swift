import Foundation

/// Readwise highlights as notes: one note per book, article, or podcast in a Readwise folder. The markdown matches
/// `web/src/readwise.ts`, and `shared/readwise-fixtures.json` pins it on both.
enum ReadwiseModel {
    static let folder = "Readwise"
    static let icon = "fa-quote-right"
    static let marker = "<!-- dear-readwise "
    static let myNotesHeading = "## My notes"
    static let syncEvery: TimeInterval = 15 * 60
    static let tokenURL = URL(string: "https://readwise.io/access_token")!
    static let api = "https://readwise.io/api/v2"
    /// Changed items are read in full this many at a time.
    static let idBatch = 50

    struct Tag: Decodable, Equatable {
        var name: String?
        init(name: String?) { self.name = name }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            name = c.lenient(String.self, .name)
        }
        enum CodingKeys: String, CodingKey { case name }
    }

    struct Highlight: Decodable, Equatable {
        var id: Int
        var text: String?
        var note: String?
        var location: Double?
        var tags: [Tag]?
        var isDeleted: Bool?
        var isDiscard: Bool?

        enum CodingKeys: String, CodingKey {
            case id, text, note, location, tags
            case isDeleted = "is_deleted", isDiscard = "is_discard"
        }

        init(id: Int, text: String?, note: String? = nil, location: Double? = nil, tags: [Tag]? = nil, isDeleted: Bool? = nil, isDiscard: Bool? = nil) {
            self.id = id; self.text = text; self.note = note; self.location = location; self.tags = tags
            self.isDeleted = isDeleted; self.isDiscard = isDiscard
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(Int.self, forKey: .id)
            text = c.lenient(String.self, .text)
            note = c.lenient(String.self, .note)
            location = c.lenient(Double.self, .location)
            tags = c.lenient([Lenient<Tag>].self, .tags)?.compactMap(\.value)
            isDeleted = c.lenient(Bool.self, .isDeleted)
            isDiscard = c.lenient(Bool.self, .isDiscard)
        }
    }

    struct Book: Decodable, Equatable {
        var userBookID: Int
        var isDeleted: Bool?
        var title: String?
        var readableTitle: String?
        var author: String?
        var category: String?
        var sourceURL: String?
        var uniqueURL: String?
        var readwiseURL: String?
        var bookTags: [Tag]?
        var highlights: [Highlight]?

        enum CodingKeys: String, CodingKey {
            case title, author, category, highlights
            case userBookID = "user_book_id", isDeleted = "is_deleted", readableTitle = "readable_title"
            case sourceURL = "source_url", uniqueURL = "unique_url", readwiseURL = "readwise_url", bookTags = "book_tags"
        }

        init(userBookID: Int, title: String? = nil, highlights: [Highlight]? = nil) {
            self.userBookID = userBookID
            self.title = title
            self.highlights = highlights
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            userBookID = try c.decode(Int.self, forKey: .userBookID)
            isDeleted = c.lenient(Bool.self, .isDeleted)
            title = c.lenient(String.self, .title)
            readableTitle = c.lenient(String.self, .readableTitle)
            author = c.lenient(String.self, .author)
            category = c.lenient(String.self, .category)
            sourceURL = c.lenient(String.self, .sourceURL)
            uniqueURL = c.lenient(String.self, .uniqueURL)
            readwiseURL = c.lenient(String.self, .readwiseURL)
            bookTags = c.lenient([Lenient<Tag>].self, .bookTags)?.compactMap(\.value)
            highlights = c.lenient([Lenient<Highlight>].self, .highlights)?.compactMap(\.value)
        }
    }

    struct Page: Decodable {
        var results: [Book]
        var nextPageCursor: String

        enum CodingKeys: String, CodingKey { case results, nextPageCursor }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            results = try c.decode([Lenient<Book>].self, forKey: .results).compactMap(\.value)
            if let text = c.lenient(String.self, .nextPageCursor) { nextPageCursor = text }
            else if let number = c.lenient(Int.self, .nextPageCursor) { nextPageCursor = String(number) }
            else { nextPageCursor = "" }
        }
    }

    struct Query: Equatable {
        var pageCursor: String?
        var updatedAfter: String?
        var ids: [Int] = []
        var includeDeleted = false
    }

    /// One unreadable entry does not lose the rest of the page.
    struct Lenient<T: Decodable>: Decodable {
        let value: T?
        init(from decoder: Decoder) throws { value = try? T(from: decoder) }
    }

    // MARK: Notes

    static func isRoot(_ folder: String) -> Bool {
        folder.range(of: #"^Readwise(?: \d+)?$"#, options: .regularExpression) != nil
    }

    /// The same record name on every client, so two devices syncing at once write one note.
    static func noteID(_ userBookID: Int) -> UUID { Kanban.noteID(kind: "readwise", folder: String(userBookID)) }

    static func readwiseID(_ body: String) -> Int? {
        guard let r = body.range(of: #"<!-- dear-readwise (\d+) -->"#, options: .regularExpression) else { return nil }
        let digits = body[r].dropFirst(marker.count).prefix { $0.isNumber }
        return Int(digits)
    }

    static func title(_ book: Book) -> String {
        let readable = oneLine(book.readableTitle)
        if !readable.isEmpty { return readable }
        let plain = oneLine(book.title)
        return plain.isEmpty ? "Untitled" : plain
    }

    /// Highlights still in Readwise, in reading order. Deleted and discarded ones leave.
    static func highlights(_ book: Book) -> [Highlight] {
        func at(_ h: Highlight) -> Double { h.location.flatMap { $0.isFinite ? $0 : nil } ?? .infinity }
        return (book.highlights ?? [])
            .filter { !($0.isDeleted ?? false) && !($0.isDiscard ?? false) && !trim($0.text ?? "").isEmpty }
            .sorted { a, b in at(a) != at(b) ? at(a) < at(b) : a.id < b.id }
    }

    /// Everything after the first `## My notes` line, exactly as written.
    static func kept(_ body: String) -> String {
        let rows = lines(body)
        guard let index = rows.firstIndex(where: { trimEnd($0) == myNotesHeading }) else { return "" }
        return rows[(index + 1)...].joined(separator: "\n")
    }

    static func body(_ book: Book, kept: String = "") -> String {
        var out = ["# \(title(book))", "\(marker)\(book.userBookID) -->", ""]
        var meta: [String] = []
        let author = oneLine(book.author)
        let category = categoryLabel(book.category)
        let source = [book.sourceURL, book.uniqueURL, book.readwiseURL].lazy.map(webURL).first { !$0.isEmpty } ?? ""
        let tags = tagNames(book.bookTags)
        if !author.isEmpty { meta.append("- Author: \(author)") }
        if !category.isEmpty { meta.append("- Category: \(category)") }
        if !source.isEmpty { meta.append("- Source: \(source)") }
        if !tags.isEmpty { meta.append("- Tags: \(tags.joined(separator: ", "))") }
        if !meta.isEmpty { out += meta + [""] }
        out += ["## Highlights", ""]
        let shown = highlights(book)
        if shown.isEmpty { out += ["_No highlights._", ""] }
        for h in shown {
            for line in lines(trim(h.text ?? "")).map(trimEnd) { out.append(line.isEmpty ? ">" : "> \(line)") }
            let note = lines(trim(h.note ?? "")).map(trimEnd).filter { !$0.isEmpty }
            let labels = tagNames(h.tags)
            if !note.isEmpty || !labels.isEmpty {
                out.append("")
                if let first = note.first { out.append("- Note: \(first)"); out += note.dropFirst().map { "  \($0)" } }
                if !labels.isEmpty { out.append("- Tags: \(labels.joined(separator: ", "))") }
            }
            out.append("")
        }
        return out.joined(separator: "\n") + "\n" + myNotesHeading + "\n" + kept
    }

    /// Dear owns everything above `## My notes` and rewrites it; the person's text below it stays.
    static func merge(_ existing: String, _ book: Book) -> String { body(book, kept: kept(existing)) }

    /// Highlights of an item that came back on more than one page join into one list.
    static func join(_ prior: Book, _ next: Book) -> Book {
        var rows: [Int: Highlight] = [:]
        var order: [Int] = []
        for h in (prior.highlights ?? []) + (next.highlights ?? []) {
            if rows[h.id] == nil { order.append(h.id) }
            rows[h.id] = h
        }
        var joined = next
        joined.highlights = order.compactMap { rows[$0] }
        return joined
    }

    static func exportURL(_ query: Query) -> URL {
        var parts = URLComponents(string: "\(api)/export/")!
        var items: [URLQueryItem] = []
        if let after = query.updatedAfter, !after.isEmpty { items.append(URLQueryItem(name: "updatedAfter", value: after)) }
        if !query.ids.isEmpty { items.append(URLQueryItem(name: "ids", value: query.ids.map(String.init).joined(separator: ","))) }
        if query.includeDeleted { items.append(URLQueryItem(name: "includeDeleted", value: "true")) }
        if let cursor = query.pageCursor, !cursor.isEmpty { items.append(URLQueryItem(name: "pageCursor", value: cursor)) }
        parts.queryItems = items.isEmpty ? nil : items
        return parts.url!
    }

    // MARK: Text

    private static let categories = ["books": "Book", "articles": "Article", "tweets": "Tweet", "podcasts": "Podcast", "supplementals": "Supplemental"]

    private static func categoryLabel(_ value: String?) -> String {
        let raw = oneLine(value)
        guard let first = raw.first else { return "" }
        return categories[raw.lowercased()] ?? first.uppercased() + raw.dropFirst()
    }

    private static func oneLine(_ value: String?) -> String {
        (value ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func webURL(_ value: String?) -> String {
        let url = oneLine(value)
        return url.range(of: #"^https?://\S+$"#, options: [.regularExpression, .caseInsensitive]) != nil ? url : ""
    }

    private static func tagNames(_ tags: [Tag]?) -> [String] {
        (tags ?? []).map { oneLine($0.name) }.filter { !$0.isEmpty }
    }

    private static func lines(_ value: String) -> [String] {
        value.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
    }

    private static func trim(_ value: String) -> String { value.trimmingCharacters(in: .whitespacesAndNewlines) }

    private static func trimEnd(_ value: String) -> String {
        var s = Substring(value)
        while let last = s.last, last.isWhitespace { s = s.dropLast() }
        return String(s)
    }
}

private extension KeyedDecodingContainer {
    /// A missing, null, or mistyped field reads as nil instead of failing the item.
    func lenient<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
        (try? decodeIfPresent(type, forKey: key)) ?? nil
    }
}
