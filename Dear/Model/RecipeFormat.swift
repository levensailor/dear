import Foundation
import Compression
import os

/// Recipes: one Markdown note per recipe, and the Paprika export reader that writes them.
/// Same rules as web/src/recipes.ts; the paprika cases in shared/import-fixtures.json keep the two in step.
enum RecipeFormat {
    static let log = Logger(subsystem: "com.levensailor.dear", category: "recipes")
    static let folderName = "Recipes"
    static let icon = "utensils"
    static let newTitle = "New recipe"

    struct Photo: Equatable { let name: String; let filename: String; let data: String }

    struct Recipe: Equatable {
        var uid = "", hash = "", name = "", description = "", ingredients = "", directions = "", notes = "", nutrition = ""
        var servings = "", prepTime = "", cookTime = "", totalTime = "", difficulty = ""
        var rating: Double = 0
        var categories: [String] = []
        var source = "", sourceURL = "", imageURL = "", created = ""
        var photo = "", photoData = "", photoLarge = ""
        var photos: [Photo] = []
    }

    /// Where a re-import finds the note: Paprika's uid, and the hash that changes when the recipe does.
    struct Marker: Equatable, Sendable { let uid: String; let hash: String }

    /// The picture a recipe note shows: full size first, then Paprika's thumbnail, then its web address.
    enum PhotoChoice: Equatable {
        case photos(name: String, data: String)
        case thumbnail(name: String, data: String)
        case url(String)
    }

    // MARK: Folder

    static func isRoot(_ folder: String) -> Bool { matches(folder, #"^Recipes(?: [0-9]+)?$"#) }

    static func blank(_ title: String = newTitle) -> String {
        let shown = oneLine(title)
        return "# \(shown.isEmpty ? newTitle : shown)\n\n## Ingredients\n- \n\n## Instructions\n1. \n"
    }

    // MARK: Paprika JSON

    private static func text(_ value: Any?) -> String {
        if let s = value as? String { return s }
        if let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() {
            let d = n.doubleValue
            guard d.isFinite else { return "" }
            if d == d.rounded(), abs(d) < 1e15 { return String(Int64(d)) }
            return String(d)
        }
        return ""
    }

    /// A Paprika recipe from its JSON object. Missing or odd fields read as empty.
    static func parse(_ raw: Any) -> Recipe? {
        guard let row = raw as? [String: Any] else { return nil }
        var r = Recipe()
        r.uid = text(row["uid"]); r.hash = text(row["hash"]); r.name = text(row["name"]); r.description = text(row["description"])
        r.ingredients = text(row["ingredients"]); r.directions = text(row["directions"]); r.notes = text(row["notes"])
        r.nutrition = text(row["nutritional_info"]); r.servings = text(row["servings"]); r.prepTime = text(row["prep_time"])
        r.cookTime = text(row["cook_time"]); r.totalTime = text(row["total_time"]); r.difficulty = text(row["difficulty"])
        if let n = row["rating"] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() {
            r.rating = n.doubleValue.isFinite ? n.doubleValue : 0
        } else {
            let shown = text(row["rating"]).trimmingCharacters(in: .whitespacesAndNewlines)
            r.rating = shown.isEmpty ? 0 : (Double(shown).flatMap { $0.isFinite ? $0 : nil } ?? 0)
        }
        r.categories = (row["categories"] as? [Any])?.compactMap { $0 as? String } ?? []
        r.source = text(row["source"]); r.sourceURL = text(row["source_url"]); r.imageURL = text(row["image_url"])
        r.created = text(row["created"]); r.photo = text(row["photo"]); r.photoData = text(row["photo_data"])
        r.photoLarge = text(row["photo_large"])
        for item in row["photos"] as? [Any] ?? [] {
            guard let p = item as? [String: Any] else { continue }
            let data = text(p["data"])
            if !data.isEmpty { r.photos.append(Photo(name: text(p["name"]), filename: text(p["filename"]), data: data)) }
        }
        return r
    }

    /// One `.paprikarecipe`: gzip JSON as Paprika writes it, or plain JSON.
    static func recipe(from data: Data) -> Recipe? {
        let bytes = [UInt8](data)
        let raw: Data
        if bytes.count > 2, bytes[0] == 0x1f, bytes[1] == 0x8b {
            guard let out = gunzip(bytes) else { return nil }
            raw = out
        } else {
            raw = data
        }
        guard let json = try? JSONSerialization.jsonObject(with: raw) else { return nil }
        return parse(json)
    }

    /// One gzip member, inflated with the system's raw DEFLATE decoder.
    static func gunzip(_ bytes: [UInt8]) -> Data? {
        guard bytes.count >= 18, bytes[0] == 0x1f, bytes[1] == 0x8b, bytes[2] == 8 else { return nil }
        let flags = bytes[3]
        var i = 10
        if flags & 4 != 0 {
            guard i + 2 <= bytes.count else { return nil }
            i += 2 + (Int(bytes[i]) | Int(bytes[i + 1]) << 8)
        }
        if flags & 8 != 0 { while i < bytes.count, bytes[i] != 0 { i += 1 }; i += 1 }
        if flags & 16 != 0 { while i < bytes.count, bytes[i] != 0 { i += 1 }; i += 1 }
        if flags & 2 != 0 { i += 2 }
        let end = bytes.count - 8
        guard i < end else { return nil }
        let size = Int(bytes[end + 4]) | Int(bytes[end + 5]) << 8 | Int(bytes[end + 6]) << 16 | Int(bytes[end + 7]) << 24
        guard size > 0 else { return Data() }
        guard size <= 64 << 20 else { return nil }
        var out = [UInt8](repeating: 0, count: size)
        let n = bytes[i..<end].withUnsafeBufferPointer { src in
            out.withUnsafeMutableBufferPointer { dst in
                compression_decode_buffer(dst.baseAddress!, size, src.baseAddress!, src.count, nil, COMPRESSION_ZLIB)
            }
        }
        return n == size ? Data(out) : nil
    }

    // MARK: Text

    private static func matches(_ value: String, _ pattern: String) -> Bool {
        value.range(of: pattern, options: .regularExpression) != nil
    }

    private static func oneLine(_ value: String) -> String {
        value.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Paragraph text: Windows line ends go, trailing spaces go, and runs of blank lines become one.
    private static func clean(_ value: String) -> String {
        let unix = value.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = unix.components(separatedBy: "\n").map { $0.replacingOccurrences(of: #"[ \t]+$"#, with: "", options: .regularExpression) }
        return lines.joined(separator: "\n")
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\n"))
    }

    private static let listMarker = #"^(?:[-*•]|[0-9]+[.)])\s+"#

    /// A short line such as "Prep" or "Make Rue" that names the group under it.
    private static func isGroupName(_ line: String) -> Bool {
        let words = line.split(whereSeparator: { $0.isWhitespace }).count
        guard line.unicodeScalars.count <= 24, words <= 3 else { return false }
        if let last = line.unicodeScalars.last, ".!?,;:".unicodeScalars.contains(last) { return false }
        if let first = line.unicodeScalars.first, "#>*•-0123456789".unicodeScalars.contains(first) { return false }
        return true
    }

    /// Paprika's ingredients or directions as a list. Blank lines keep the groups apart. A short line that stands alone
    /// before the next group, or that opens a group of long steps, stays a plain line naming that group, and numbering
    /// starts again under it.
    static func list(_ value: String, numbered: Bool) -> String {
        var blocks: [[String]] = []
        var block: [String] = []
        for raw in clean(value).components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !line.isEmpty { block.append(line) } else if !block.isEmpty { blocks.append(block); block = [] }
        }
        if !block.isEmpty { blocks.append(block) }
        var out: [String] = []
        var pending = ""
        var n = 1
        for (index, lines) in blocks.enumerated() {
            if lines.count == 1, index < blocks.count - 1, isGroupName(lines[0]) {
                if !pending.isEmpty { out.append(pending) }
                pending = lines[0]
                continue
            }
            var items = lines
            var heading = ""
            if lines.count > 1, isGroupName(lines[0]), lines[1].unicodeScalars.count >= 60 {
                heading = lines[0]
                items = Array(lines.dropFirst())
            }
            if !pending.isEmpty, !heading.isEmpty { out.append(pending); pending = "" }
            let title = pending.isEmpty ? heading : pending
            pending = ""
            if !title.isEmpty { n = 1 }
            var rows: [String] = []
            for item in items {
                let stripped = item.replacingOccurrences(of: listMarker, with: "", options: .regularExpression)
                let body = stripped.isEmpty ? item : stripped
                if numbered { rows.append("\(n). \(body)"); n += 1 } else { rows.append("- \(body)") }
            }
            out.append((title.isEmpty ? rows : [title] + rows).joined(separator: "\n"))
        }
        if !pending.isEmpty { out.append(pending) }
        return out.joined(separator: "\n\n")
    }

    /// Categories as nested tags: "Merican" becomes #recipes/merican.
    static func categoryTags(_ categories: [String]) -> String {
        var out: [String] = []
        for raw in categories {
            let slug = oneLine(raw).lowercased().replacingOccurrences(of: " ", with: "-")
                .replacingOccurrences(of: #"[^\p{L}\p{N}_-]"#, with: "", options: .regularExpression)
            if !slug.isEmpty, !out.contains(slug) { out.append(slug) }
        }
        return out.map { "#recipes/\($0)" }.joined(separator: " ")
    }

    /// Times, servings, difficulty, stars, and category tags on one line. Empty parts are left out.
    static func meta(_ recipe: Recipe) -> String {
        var parts: [String] = []
        func add(_ label: String, _ value: String) { let shown = oneLine(value); if !shown.isEmpty { parts.append("\(label) \(shown)") } }
        add("Prep", recipe.prepTime)
        add("Cook", recipe.cookTime)
        add("Total", recipe.totalTime)
        add("Serves", recipe.servings)
        add("Difficulty", recipe.difficulty)
        let stars = Int(max(0, min(5, recipe.rating.rounded())))
        if stars > 0 { parts.append(String(repeating: "★", count: stars)) }
        let tags = categoryTags(recipe.categories)
        if !tags.isEmpty { parts.append(tags) }
        return parts.joined(separator: " · ")
    }

    private static func sourceLine(_ recipe: Recipe) -> String {
        var parts: [String] = []
        let source = oneLine(recipe.source)
        let url = oneLine(recipe.sourceURL)
        if !source.isEmpty { parts.append(source) }
        if !url.isEmpty { parts.append(isWebAddress(url) ? "<\(url)>" : url) }
        return parts.isEmpty ? "" : "Source: \(parts.joined(separator: " · "))"
    }

    private static func isWebAddress(_ value: String) -> Bool {
        value.range(of: #"^https?://\S+$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    private static func markerPart(_ value: String) -> String {
        value.replacingOccurrences(of: "[^A-Za-z0-9_-]", with: "", options: .regularExpression)
    }

    private static let markerPattern = try! NSRegularExpression(pattern: "<!-- paprika:([A-Za-z0-9_-]+)(?: ([A-Za-z0-9_-]+))? -->")

    /// The line earlier imports ended a recipe note with. Notes keep it only until `migrate` moves it to the store.
    static func marker(in body: String) -> Marker? {
        let ns = body as NSString
        guard let m = markerPattern.firstMatch(in: body, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let hash = m.range(at: 2).location == NSNotFound ? "" : ns.substring(with: m.range(at: 2))
        return Marker(uid: ns.substring(with: m.range(at: 1)), hash: hash)
    }

    static func stripMarker(_ body: String) -> String {
        guard let range = body.range(of: #"\n*<!-- paprika:[A-Za-z0-9_-]+(?: [A-Za-z0-9_-]+)? -->[ \t]*"#, options: .regularExpression) else { return body }
        return body.replacingCharacters(in: range, with: "")
    }

    static func marker(for recipe: Recipe) -> Marker? {
        let uid = markerPart(recipe.uid)
        return uid.isEmpty ? nil : Marker(uid: uid, hash: markerPart(recipe.hash))
    }

    /// The recipe note. `photo` is the picture's Markdown line, which differs between the apps and the web.
    static func markdown(_ recipe: Recipe, photo: String? = nil) -> String {
        let name = oneLine(recipe.name)
        var blocks = ["# \(name.isEmpty ? "Untitled" : name)"]
        if let photo, !photo.isEmpty { blocks.append(photo) }
        let line = meta(recipe)
        if !line.isEmpty { blocks.append(line) }
        let description = clean(recipe.description)
        if !description.isEmpty { blocks.append(description) }
        let ingredients = list(recipe.ingredients, numbered: false)
        if !ingredients.isEmpty { blocks.append("## Ingredients\n\(ingredients)") }
        let directions = list(recipe.directions, numbered: true)
        if !directions.isEmpty { blocks.append("## Instructions\n\(directions)") }
        let nutrition = clean(recipe.nutrition)
        if !nutrition.isEmpty { blocks.append("## Nutrition\n\(nutrition)") }
        let notes = [clean(recipe.notes), sourceLine(recipe)].filter { !$0.isEmpty }.joined(separator: "\n\n")
        if !notes.isEmpty { blocks.append("## Notes\n\(notes)") }
        return blocks.joined(separator: "\n\n") + "\n"
    }

    // MARK: Photo

    private static func photoName(_ name: String, fallback: String) -> String {
        let cleaned = name.replacingOccurrences(of: #"[/\\:]"#, with: "-", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        let id = markerPart(fallback)
        let base = cleaned.isEmpty ? "\(id.isEmpty ? "photo" : id).jpg" : cleaned
        return base.range(of: #"\.(?:jpe?g|png|gif|webp|heic)$"#, options: [.regularExpression, .caseInsensitive]) != nil ? base : "\(base).jpg"
    }

    static func photo(_ recipe: Recipe) -> PhotoChoice? {
        let large = recipe.photos.first { !recipe.photoLarge.isEmpty && $0.filename == recipe.photoLarge } ?? recipe.photos.first
        if let large { return .photos(name: photoName(large.filename, fallback: recipe.uid), data: large.data) }
        if !recipe.photoData.isEmpty { return .thumbnail(name: photoName(recipe.photo, fallback: recipe.uid), data: recipe.photoData) }
        let url = oneLine(recipe.imageURL)
        return isWebAddress(url) ? .url(url) : nil
    }

    /// The Markdown line for a recipe picture at `target`.
    static func photoLine(_ target: String) -> String { "![photo](\(target))" }

    private static let photoPattern = try! NSRegularExpression(pattern: #"!\[([^\]\n]*)\]\(\s*<?([^)\s>]+)>?"#)

    private static func isPlaceholderAlt(_ alt: String) -> Bool { matches(alt, "^placeholder(?: · |$)") }

    /// Every picture in a note: its alt text and target.
    private static func pictures(_ body: String) -> [(alt: String, target: String)] {
        let ns = body as NSString
        return photoPattern.matches(in: body, range: NSRange(location: 0, length: ns.length)).map {
            (ns.substring(with: $0.range(at: 1)), ns.substring(with: $0.range(at: 2)))
        }
    }

    /// A recipe note's card picture: the first real photo, or else the placeholder found for it.
    static func photoTarget(_ body: String) -> String? {
        let all = pictures(body)
        return (all.first { !isPlaceholderAlt($0.alt) } ?? all.first)?.target
    }

    static func hasRealPhoto(_ body: String) -> Bool { pictures(body).contains { !isPlaceholderAlt($0.alt) } }

    // MARK: The store

    /// `_recipes.md` in a Recipes folder: which note each Paprika recipe became, so a re-import updates or skips it, and
    /// whether its placeholder photo was looked for. The note bodies stay free of import bookkeeping.
    static let storeBase = "_recipes"

    struct StoreEntry: Equatable { var uid: String; var hash: String; var note: UUID; var checked: Bool }
    struct NoteText: Equatable { var id: UUID; var body: String }
    enum ImportAction: String { case add, same, update }

    /// The same note id for one Recipes folder's `_recipes.md` on every client, matching `recipeStoreID` on the web.
    static func storeID(folder: String) -> UUID {
        Kanban.noteID(kind: "recipes", folder: folder.split(separator: "/").first.map(String.init) ?? folder)
    }

    private static let storeHead = "---\nrecipes: paprika\n---\n"
    private static let storeLine = try! NSRegularExpression(pattern: "^- ([A-Za-z0-9_-]+) ([A-Za-z0-9_-]+|-) ([0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12})( checked)?$")

    static func isStore(path: String, body: String) -> Bool {
        let file = ((path as NSString).lastPathComponent as NSString).deletingPathExtension.lowercased()
        return file == storeBase || file.hasPrefix(storeBase + " ") || body.hasPrefix(storeHead)
    }

    static func readStore(_ body: String) -> [StoreEntry] {
        var out: [StoreEntry] = []
        for raw in body.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let ns = line as NSString
            guard let m = storeLine.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)),
                  let note = UUID(uuidString: ns.substring(with: m.range(at: 3))) else { continue }
            let uid = ns.substring(with: m.range(at: 1))
            let hash = ns.substring(with: m.range(at: 2))
            let entry = StoreEntry(uid: uid, hash: hash == "-" ? "" : hash, note: note, checked: m.range(at: 4).location != NSNotFound)
            if let i = out.firstIndex(where: { $0.uid == uid }) { out[i] = entry } else { out.append(entry) }
        }
        return out
    }

    /// Sorted by uid, so two clients writing the same entries write the same text.
    static func storeBody(_ entries: [StoreEntry]) -> String {
        var byUid: [String: StoreEntry] = [:]
        for entry in entries {
            let uid = markerPart(entry.uid)
            if !uid.isEmpty { byUid[uid] = StoreEntry(uid: uid, hash: markerPart(entry.hash), note: entry.note, checked: entry.checked) }
        }
        let lines = byUid.values.sorted { Array($0.uid.utf16).lexicographicallyPrecedes(Array($1.uid.utf16)) }
            .map { "- \($0.uid) \($0.hash.isEmpty ? "-" : $0.hash) \($0.note.uuidString)\($0.checked ? " checked" : "")" }
        let list = lines.isEmpty ? "" : "\n" + lines.joined(separator: "\n") + "\n"
        return "\(storeHead)# \(storeBase)\n\nDear keeps this note to match Paprika re-imports. Leave it as it is.\n\(list)"
    }

    /// Notes still ending in an earlier import's marker: the marker moves into the store and comes off the note.
    /// `changed` lists the notes to save, after the store is saved.
    static func migrate(_ notes: [NoteText], entries: [StoreEntry]) -> (entries: [StoreEntry], changed: [NoteText]) {
        var out = entries
        var changed: [NoteText] = []
        for note in notes {
            guard let m = marker(in: note.body) else { continue }
            let entry = StoreEntry(uid: m.uid, hash: m.hash, note: note.id, checked: false)
            if let i = out.firstIndex(where: { $0.uid == m.uid }) {
                if out[i].note != note.id { out[i] = entry }
            } else {
                out.append(entry)
            }
            changed.append(NoteText(id: note.id, body: stripMarker(note.body)))
        }
        return (out, changed)
    }

    /// What a re-import does with one recipe: add a note, leave its note alone, or rewrite it because the recipe changed.
    static func importAction(_ entry: StoreEntry?, hash: String, exists: (UUID) -> Bool) -> ImportAction {
        guard let entry, exists(entry.note) else { return .add }
        return entry.hash == hash ? .same : .update
    }

    // MARK: Placeholder photos

    /// A picture found for a recipe without one. `credit` says where it came from and under what license.
    struct PlaceholderPhoto: Equatable, Sendable { var url: String; var credit: String }
    enum PlaceholderResult: Equatable { case found(PlaceholderPhoto), notFound, failed }
    typealias PhotoLookup = () async throws -> PlaceholderPhoto?

    /// How a placeholder is looked for, injected so tests can stand in for the network. Each may throw on a failed request.
    struct PlaceholderSources {
        var pagePhoto: (String) async throws -> PlaceholderPhoto?
        var getJSON: (String) async throws -> Any
    }

    private static let titlesWithoutSearch: Set<String> = [newTitle.lowercased(), "untitled"]

    static func cleanCredit(_ value: String) -> String {
        var text = value.replacingOccurrences(of: "<[^>]*>", with: " ", options: .regularExpression)
        for (entity, char) in [("&amp;", "&"), ("&quot;", "\""), ("&#39;", "'"), ("&#039;", "'"), ("&nbsp;", " ")] {
            text = text.replacingOccurrences(of: entity, with: char)
        }
        text = text.replacingOccurrences(of: #"[\[\]()<>\\]"#, with: " ", options: .regularExpression)
        let line = oneLine(text)
        guard line.unicodeScalars.count > 160 else { return line }
        return String(String.UnicodeScalarView(line.unicodeScalars.prefix(160))).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A picture address that stays one Markdown link target.
    private static func linkTarget(_ url: String) -> String {
        var out = ""
        for ch in url.trimmingCharacters(in: .whitespacesAndNewlines) {
            switch ch {
            case " ": out += "%20"
            case "(": out += "%28"
            case ")": out += "%29"
            case "<": out += "%3C"
            case ">": out += "%3E"
            default: out.append(ch)
            }
        }
        return out
    }

    /// The placeholder's Markdown line. Its alt text marks it, so a real photo added later wins the card and replaces it.
    static func placeholderLine(_ photo: PlaceholderPhoto) -> String {
        let credit = cleanCredit(photo.credit)
        return "![\(credit.isEmpty ? "placeholder" : "placeholder · \(credit)")](\(linkTarget(photo.url)))"
    }

    /// The placeholder goes where an imported photo would: right under the title. A note that has any picture is left alone.
    static func withPlaceholder(_ body: String, _ photo: PlaceholderPhoto) -> String {
        if photoTarget(body) != nil { return body }
        let line = placeholderLine(photo)
        guard body.hasPrefix("# ") else { return "\(line)\n\n\(body)" }
        let head = body.firstIndex(of: "\n").map { String(body[..<$0]) } ?? body
        let rest = String(body.dropFirst(head.count))
        return "\(head)\n\n\(line)\(rest.hasPrefix("\n") ? rest : "\n" + rest)"
    }

    /// Once a note has a real photo, its placeholder line comes out.
    static func withoutPlaceholder(_ body: String) -> String {
        guard hasRealPhoto(body) else { return body }
        return body.replacingOccurrences(of: #"\n*!\[placeholder(?: · [^\]\n]*)?\]\([^)\n]*\)[ \t]*"#, with: "", options: .regularExpression)
    }

    private static let sourcePattern = try! NSRegularExpression(pattern: #"^Source:.*<(https?://[^\s>]+)>[ \t]*$"#, options: [.anchorsMatchLines])

    /// The recipe page from the note's `Source:` line.
    static func sourceURL(in body: String) -> String? {
        let ns = body as NSString
        guard let m = sourcePattern.firstMatch(in: body, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    static func searchTitle(_ title: String) -> String {
        let shown = oneLine(title)
        return !shown.isEmpty && !titlesWithoutSearch.contains(shown.lowercased()) ? shown : ""
    }

    /// The characters JavaScript's `encodeURIComponent` leaves alone, so both apps ask for the same address.
    private static let uriComponent = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'()")

    private static func encodeComponent(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: uriComponent) ?? ""
    }

    static func openverseURL(_ title: String) -> String {
        "https://api.openverse.org/v1/images/?q=\(encodeComponent(searchTitle(title)))&page_size=5&mature=false"
    }

    static func commonsURL(_ title: String) -> String {
        let search = encodeComponent("\(searchTitle(title)) filetype:bitmap")
        return "https://commons.wikimedia.org/w/api.php?action=query&format=json&formatversion=2&origin=*&generator=search&gsrnamespace=6&gsrlimit=5&gsrsearch=\(search)&prop=imageinfo&iiprop=url%7Cextmetadata&iiextmetadatafilter=Artist%7CLicenseShortName%7CObjectName&iiurlwidth=640"
    }

    private static func https(_ value: Any?) -> String {
        guard let s = value as? String, s.range(of: #"^https://\S+$"#, options: [.regularExpression, .caseInsensitive]) != nil else { return "" }
        return s
    }

    private static func licenseName(_ license: String, _ version: String) -> String {
        switch license.lowercased() {
        case "cc0": return "CC0"
        case "pdm": return "Public Domain Mark"
        case "": return ""
        case let name: return oneLine("CC \(name.uppercased()) \(version)")
        }
    }

    private static func credit(title: String, by person: String, license: String, via site: String) -> String {
        let named = [title.isEmpty ? "" : "\"\(title)\"", person.isEmpty ? "" : "by \(person)"].filter { !$0.isEmpty }.joined(separator: " ")
        return [named, license, "via \(site)"].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// The first Openverse result with a picture: its thumbnail, with title, creator, and license as the credit.
    static func openversePhoto(_ data: Any?) -> PlaceholderPhoto? {
        guard let results = (data as? [String: Any])?["results"] as? [Any] else { return nil }
        for case let row as [String: Any] in results {
            if (row["mature"] as? Bool) == true { continue }
            var url = https(row["thumbnail"])
            if url.isEmpty { url = https(row["url"]) }
            guard !url.isEmpty else { continue }
            return PlaceholderPhoto(url: url, credit: credit(title: cleanCredit(text(row["title"])), by: cleanCredit(text(row["creator"])),
                                                             license: licenseName(text(row["license"]), text(row["license_version"])), via: "Openverse"))
        }
        return nil
    }

    /// The best-ranked Wikimedia Commons file with a thumbnail, credited from its file page.
    static func commonsPhoto(_ data: Any?) -> PlaceholderPhoto? {
        guard let pages = ((data as? [String: Any])?["query"] as? [String: Any])?["pages"] as? [Any] else { return nil }
        let ranked = pages.compactMap { $0 as? [String: Any] }
            .sorted { (($0["index"] as? NSNumber)?.doubleValue ?? .infinity) < (($1["index"] as? NSNumber)?.doubleValue ?? .infinity) }
        for page in ranked {
            guard let info = (page["imageinfo"] as? [Any])?.first as? [String: Any] else { continue }
            let url = https(info["thumburl"])
            guard !url.isEmpty else { continue }
            let meta = info["extmetadata"] as? [String: Any] ?? [:]
            func value(_ key: String) -> String { cleanCredit(text((meta[key] as? [String: Any])?["value"])) }
            return PlaceholderPhoto(url: url, credit: credit(title: value("ObjectName"), by: value("Artist"), license: value("LicenseShortName"), via: "Wikimedia Commons"))
        }
        return nil
    }

    /// In order: the recipe page's own picture, then Openverse, then Wikimedia Commons.
    static func placeholderLookups(title: String, source: String?, sources: PlaceholderSources) -> [PhotoLookup] {
        var lookups: [PhotoLookup] = []
        if let source, !source.isEmpty { lookups.append { try await sources.pagePhoto(source) } }
        if !searchTitle(title).isEmpty {
            lookups.append { openversePhoto(try await sources.getJSON(openverseURL(title))) }
            lookups.append { commonsPhoto(try await sources.getJSON(commonsURL(title))) }
        }
        return lookups
    }

    /// The first lookup that finds a picture. When none does, `failed` means a request failed and the next pass tries again.
    static func findPlaceholder(_ lookups: [PhotoLookup]) async -> PlaceholderResult {
        var failed = false
        for lookup in lookups {
            do {
                if let photo = try await lookup(), !photo.url.isEmpty { return .found(photo) }
            } catch {
                failed = true
            }
        }
        return failed ? .failed : .notFound
    }

    // MARK: Dates

    private static let createdPattern = try! NSRegularExpression(pattern: "^([0-9]{4})-([0-9]{2})-([0-9]{2})[ T]([0-9]{2}):([0-9]{2}):([0-9]{2})")

    /// Paprika's "2022-12-13 22:50:50", read as the local time it was written in.
    static func createdParts(_ value: String) -> [Int]? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let ns = trimmed as NSString
        guard let m = createdPattern.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (1...6).compactMap { Int(ns.substring(with: m.range(at: $0))) }
    }

    static func created(_ value: String) -> Date? {
        guard let p = createdParts(value), p.count == 6 else { return nil }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: p[3], minute: p[4], second: p[5]))
    }
}
