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

    static func markerLine(uid: String, hash: String) -> String {
        let id = markerPart(uid), version = markerPart(hash)
        return version.isEmpty ? "<!-- paprika:\(id) -->" : "<!-- paprika:\(id) \(version) -->"
    }

    private static let markerPattern = try! NSRegularExpression(pattern: "<!-- paprika:([A-Za-z0-9_-]+)(?: ([A-Za-z0-9_-]+))? -->")

    static func marker(in body: String) -> Marker? {
        let ns = body as NSString
        guard let m = markerPattern.firstMatch(in: body, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let hash = m.range(at: 2).location == NSNotFound ? "" : ns.substring(with: m.range(at: 2))
        return Marker(uid: ns.substring(with: m.range(at: 1)), hash: hash)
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
        if let m = marker(for: recipe) { blocks.append(markerLine(uid: m.uid, hash: m.hash)) }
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

    private static let photoPattern = try! NSRegularExpression(pattern: #"!\[[^\]\n]*\]\(\s*<?([^)\s>]+)>?"#)

    /// The first picture in a recipe note, for its card.
    static func photoTarget(_ body: String) -> String? {
        let ns = body as NSString
        guard let m = photoPattern.firstMatch(in: body, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return ns.substring(with: m.range(at: 1))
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
