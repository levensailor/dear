import Foundation
import Compression
import CryptoKit

struct ImportAttachment {
    let name: String
    let read: () -> Data?
}

struct ImportItem {
    var body: String
    var modified: Date
    var pinned = false
    var trashed = false
    var archived = false
    var folder = ""
    var attachments: [ImportAttachment] = []
    /// Set on a Paprika recipe, so a second import updates or skips its note instead of adding a copy.
    var recipe: RecipeFormat.Marker? = nil
}

struct ImportResult {
    var imported = 0
    var duplicates = 0
    var updated = 0
    var locked = 0
    var attachments = 0
    var attachmentsAdded = 0
    /// Paprika exports Import Notes left for the Recipes board's Import from Paprika.
    var recipes = 0
}

enum ImportError: LocalizedError {
    case notAZip, unsupported(String)
    var errorDescription: String? {
        switch self {
        case .notAZip: "This file is not a valid backup archive."
        case .unsupported(let s): s
        }
    }
}

/// Minimal zip reader (store + deflate, no zip64). A .bear2bk backup is a zip of .textbundle folders.
struct ZipReader {
    struct Entry { let name: String; let method: Int; let compSize: Int; let size: Int; let offset: Int; let modified: Date? }
    let data: Data
    let entries: [Entry]

    private static func u16(_ d: Data, _ o: Int) -> Int { Int(d[d.startIndex + o]) | Int(d[d.startIndex + o + 1]) << 8 }
    private static func u32(_ d: Data, _ o: Int) -> Int { u16(d, o) | u16(d, o + 2) << 16 }

    /// A DOS date and time, in local time as ZIP tools write them.
    private static func dosDate(_ date: Int, _ time: Int) -> Date? {
        guard date != 0 else { return nil }
        return Calendar.current.date(from: DateComponents(year: 1980 + (date >> 9), month: (date >> 5) & 15, day: date & 31,
                                                          hour: time >> 11, minute: (time >> 5) & 63, second: (time & 31) * 2))
    }

    init(url: URL) throws {
        try self.init(data: Data(contentsOf: url, options: .alwaysMapped))
    }

    init(data d: Data) throws {
        data = d
        guard d.count > 22 else { throw ImportError.notAZip }
        var eocd = -1
        var i = d.count - 22
        let stop = max(0, d.count - 22 - 65535)
        while i >= stop {
            if d[d.startIndex + i] == 0x50, d[d.startIndex + i + 1] == 0x4b, d[d.startIndex + i + 2] == 0x05, d[d.startIndex + i + 3] == 0x06 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ImportError.notAZip }
        let count = Self.u16(d, eocd + 10)
        let cdOffset = Self.u32(d, eocd + 16)
        if count == 0xFFFF || cdOffset == 0xFFFF_FFFF {
            throw ImportError.unsupported("This archive is larger than 4 GB (zip64), which isn't supported yet. Unzip it and choose the folder instead.")
        }
        var out: [Entry] = []
        out.reserveCapacity(count)
        var p = cdOffset
        for _ in 0..<count {
            guard p + 46 <= d.count, Self.u32(d, p) == 0x02014b50 else { throw ImportError.notAZip }
            let method = Self.u16(d, p + 10)
            let modified = Self.dosDate(Self.u16(d, p + 14), Self.u16(d, p + 12))
            let comp = Self.u32(d, p + 20), size = Self.u32(d, p + 24)
            let nameLen = Self.u16(d, p + 28), extraLen = Self.u16(d, p + 30), commentLen = Self.u16(d, p + 32)
            let local = Self.u32(d, p + 42)
            guard p + 46 + nameLen <= d.count else { throw ImportError.notAZip }
            let name = String(decoding: d.subdata(in: (d.startIndex + p + 46)..<(d.startIndex + p + 46 + nameLen)), as: UTF8.self)
            out.append(Entry(name: name, method: method, compSize: comp, size: size, offset: local, modified: modified))
            p += 46 + nameLen + extraLen + commentLen
        }
        entries = out
    }

    func read(_ e: Entry) -> Data? {
        let o = e.offset
        guard o + 30 <= data.count, Self.u32(data, o) == 0x04034b50 else { return nil }
        let start = o + 30 + Self.u16(data, o + 26) + Self.u16(data, o + 28)
        guard start + e.compSize <= data.count else { return nil }
        let raw = data.subdata(in: (data.startIndex + start)..<(data.startIndex + start + e.compSize))
        switch e.method {
        case 0: return raw
        case 8:
            guard e.size > 0 else { return Data() }
            var out = [UInt8](repeating: 0, count: e.size)
            let n = raw.withUnsafeBytes { src in
                out.withUnsafeMutableBytes { dst in
                    compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, e.size,
                                              src.bindMemory(to: UInt8.self).baseAddress!, raw.count, nil, COMPRESSION_ZLIB)
                }
            }
            return n == e.size ? Data(out) : nil
        default: return nil
        }
    }
}

enum BearImport {
    struct Meta { var modified: Date?; var pinned = false; var trashed = false; var archived = false; var locked = false }

    /// A note or attachment found in a folder or archive. `path` uses "/" and is relative to what was chosen.
    struct SourceFile { let path: String; let modified: Date?; let read: () -> Data? }

    static func meta(from json: Data?) -> Meta {
        var m = Meta()
        guard let json, let root = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let b = root["net.shinyfrog.bear"] as? [String: Any] else { return m }
        let f = ISO8601DateFormatter()
        if let s = b["modificationDate"] as? String { m.modified = f.date(from: s) }
        m.pinned = (b["pinned"] as? Int ?? 0) == 1
        m.trashed = (b["trashed"] as? Int ?? 0) == 1
        m.archived = (b["archived"] as? Int ?? 0) == 1
        m.locked = (b["locked"] as? Int ?? 0) == 1
        return m
    }

    static func isPaprika(_ path: String) -> Bool { ["paprikarecipe", "paprikarecipes"].contains(ext(path)) }

    /// A chosen file: a Markdown note, an Evernote export, an Apple Notes HTML export, or an archive.
    /// A Paprika export is counted in `recipes` and left for `readRecipes`.
    static func readFile(_ url: URL) throws -> (items: [ImportItem], result: ImportResult) {
        var result = ImportResult()
        if isPaprika(url.lastPathComponent) {
            result.recipes = 1
            return ([], result)
        }
        guard ["md", "markdown", "txt", "enex", "html", "htm"].contains(url.pathExtension.lowercased()) else { return try readArchive(url) }
        let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        let items = convert([SourceFile(path: url.lastPathComponent, modified: date, read: { try? Data(contentsOf: url) })], &result)
        return (items, result)
    }

    /// Reads a .bear2bk backup or a ZIP export (Notion, Obsidian, Lex, Mem, Evernote) without extracting it to disk.
    static func readArchive(_ url: URL) throws -> (items: [ImportItem], result: ImportResult) {
        let zip = try ZipReader(url: url)
        var result = ImportResult()
        var items = readBundles(zip, &result)
        var files: [SourceFile] = []
        collect(zip, prefix: "", nested: false, into: &files)
        items += convert(files, &result)
        items.sort { $0.modified < $1.modified }
        return (items, result)
    }

    /// The Recipes board's Import from Paprika: a `.paprikarecipes` archive or a single `.paprikarecipe`, one note per
    /// recipe in `folder`.
    static func readRecipes(_ url: URL, folder: String) throws -> [ImportItem] {
        var result = ImportResult()
        let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        var files: [SourceFile] = []
        if ext(url.lastPathComponent) == "paprikarecipe" {
            files = [SourceFile(path: url.lastPathComponent, modified: date, read: { try? Data(contentsOf: url) })]
        } else {
            let zip = try ZipReader(url: url)
            collect(zip, prefix: "", nested: false, into: &files)
        }
        var items: [ImportItem] = []
        for file in files.sorted(by: { $0.path < $1.path }) where ext(file.path) == "paprikarecipe" {
            guard let data = file.read(), let recipe = RecipeFormat.recipe(from: data) else { continue }
            items.append(recipeItem(recipe, folder: folder, modified: file.modified ?? date, &result))
        }
        return items
    }

    private static func readBundles(_ zip: ZipReader, _ result: inout ImportResult) -> [ImportItem] {
        var texts: [String: ZipReader.Entry] = [:]
        var infos: [String: ZipReader.Entry] = [:]
        var assets: [String: [ZipReader.Entry]] = [:]
        for e in zip.entries {
            guard let r = e.name.range(of: ".textbundle/") else { continue }
            let key = String(e.name[..<r.lowerBound])
            let rest = e.name[r.upperBound...]
            if rest == "text.md" || rest == "text.markdown" || rest == "text.txt" { texts[key] = e }
            else if rest == "info.json" { infos[key] = e }
            else if rest.hasPrefix("assets/"), !rest.hasSuffix("/") { result.attachments += 1; assets[key, default: []].append(e) }
        }
        var items: [ImportItem] = []
        items.reserveCapacity(texts.count)
        for (key, te) in texts {
            let m = meta(from: infos[key].flatMap { zip.read($0) })
            if m.locked { result.locked += 1; continue }
            guard let d = zip.read(te) else { continue }
            let body = String(decoding: d, as: UTF8.self)
            if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
            let atts = (assets[key] ?? []).map { e in
                ImportAttachment(name: (e.name as NSString).lastPathComponent, read: { zip.read(e) })
            }
            items.append(ImportItem(body: body, modified: m.modified ?? Date(), pinned: m.pinned, trashed: m.trashed, archived: m.archived, attachments: atts))
        }
        return items
    }

    /// Every file in the archive outside Bear's bundles. Notion splits big exports into Part ZIPs inside the download.
    private static func collect(_ zip: ZipReader, prefix: String, nested: Bool, into files: inout [SourceFile]) {
        for e in zip.entries where !e.name.hasSuffix("/") && !e.name.contains(".textbundle/") {
            let path = prefix.isEmpty ? e.name : "\(prefix)/\(e.name)"
            if ImportFormats.skipPath(path) { continue }
            if !nested, e.name.lowercased().hasSuffix(".zip") {
                if let data = zip.read(e), let inner = try? ZipReader(data: data) {
                    collect(inner, prefix: (path as NSString).deletingLastPathComponent, nested: true, into: &files)
                }
                continue
            }
            files.append(SourceFile(path: path, modified: e.modified, read: { zip.read(e) }))
        }
    }

    /// Reads a folder: Markdown notes (Obsidian vaults, Notion and Bear exports), .textbundle folders, and Evernote .enex files.
    static func readFolder(_ source: URL) -> (items: [ImportItem], result: ImportResult) {
        let fm = FileManager.default
        var items: [ImportItem] = []
        var files: [SourceFile] = []
        var result = ImportResult()
        guard let en = fm.enumerator(at: source, includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey], options: [.skipsHiddenFiles]) else { return (items, result) }
        let srcPath = source.standardizedFileURL.path
        func relative(_ url: URL) -> String {
            let full = url.standardizedFileURL.path
            return full.count > srcPath.count ? String(full.dropFirst(srcPath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/")) : url.lastPathComponent
        }
        for case let url as URL in en {
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            let rel = relative(url)
            if ImportFormats.skipPath(rel) { if isDir { en.skipDescendants() }; continue }
            if isDir, url.pathExtension == "textbundle" {
                en.skipDescendants()
                guard let textURL = ["text.md", "text.markdown", "text.txt"].map({ url.appendingPathComponent($0) }).first(where: { fm.fileExists(atPath: $0.path) }),
                      let body = try? String(contentsOf: textURL, encoding: .utf8) else { continue }
                let m = meta(from: try? Data(contentsOf: url.appendingPathComponent("info.json")))
                if m.locked { result.locked += 1; continue }
                let assetDir = url.appendingPathComponent("assets")
                var atts: [ImportAttachment] = []
                if let a = try? fm.contentsOfDirectory(atPath: assetDir.path) {
                    result.attachments += a.count
                    atts = a.filter { !$0.hasPrefix(".") }.map { n in
                        let f = assetDir.appendingPathComponent(n)
                        return ImportAttachment(name: n, read: { try? Data(contentsOf: f) })
                    }
                }
                let date = m.modified ?? (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
                items.append(ImportItem(body: body, modified: date, pinned: m.pinned, trashed: m.trashed, archived: m.archived,
                                        folder: ImportFormats.importFolder(rel), attachments: atts))
                continue
            }
            if isDir { continue }
            let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            files.append(SourceFile(path: rel, modified: date, read: { try? Data(contentsOf: url) }))
        }
        items += convert(files, &result)
        return (items, result)
    }

    private static let noteExtensions: Set<String> = ["md", "markdown", "txt"]
    private static let htmlExtensions: Set<String> = ["html", "htm"]

    private static func ext(_ path: String) -> String { (path as NSString).pathExtension.lowercased() }

    private static func md5(_ data: Data) -> String { Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    /// Markdown that shows an attachment, written the way NoteStore writes pasted files.
    private static func assetLink(_ alt: String, _ name: String) -> String {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove(charactersIn: "()")
        let path = "assets/" + (name.addingPercentEncoding(withAllowedCharacters: allowed) ?? name)
        let image = ["png", "jpg", "jpeg", "gif", "heic", "webp", "tiff", "bmp"].contains(ext(name))
        let label = (alt.isEmpty && !image ? name : alt).replacingOccurrences(of: "[", with: "(").replacingOccurrences(of: "]", with: ")")
        return image ? "![\(label)](\(path))" : "[\(label)](\(path))"
    }

    /// A Paprika recipe as a note in `folder`. Its full-size photo, or else the thumbnail, becomes the note's attachment.
    private static func recipeItem(_ recipe: RecipeFormat.Recipe, folder: String, modified: Date?, _ result: inout ImportResult) -> ImportItem {
        var atts: [ImportAttachment] = []
        var photo: String?
        func attach(_ name: String, _ base64: String) -> Bool {
            guard let bytes = Data(base64Encoded: base64, options: .ignoreUnknownCharacters), !bytes.isEmpty else { return false }
            atts.append(ImportAttachment(name: name, read: { bytes }))
            photo = assetLink("photo", name)
            return true
        }
        switch RecipeFormat.photo(recipe) {
        case .photos(let name, let data):
            if !attach(name, data), !recipe.photoData.isEmpty { _ = attach(name, recipe.photoData) }
        case .thumbnail(let name, let data): _ = attach(name, data)
        case .url(let url): photo = RecipeFormat.photoLine(url)
        case nil: break
        }
        result.attachments += atts.count
        return ImportItem(body: RecipeFormat.markdown(recipe, photo: photo),
                          modified: RecipeFormat.created(recipe.created) ?? modified ?? Date(),
                          folder: folder, attachments: atts, recipe: RecipeFormat.marker(for: recipe))
    }

    /// Markdown notes, Evernote exports, and Apple Notes HTML exports. Pictures and files they embed become the note's attachments.
    /// Paprika exports are counted in `recipes`, for the Recipes board's Import from Paprika.
    static func convert(_ files: [SourceFile], _ result: inout ImportResult) -> [ImportItem] {
        let sorted = files.sorted { $0.path < $1.path }
        result.recipes += sorted.filter { isPaprika($0.path) }.count
        let others = sorted.filter { !noteExtensions.contains(ext($0.path)) && ext($0.path) != "enex" && !htmlExtensions.contains(ext($0.path)) && !isPaprika($0.path) }
        let paths = others.map(\.path)
        var byPath: [String: SourceFile] = [:]
        for f in others { byPath[f.path] = f }
        var items: [ImportItem] = []
        for file in sorted {
            if noteExtensions.contains(ext(file.path)) {
                guard let data = file.read() else { continue }
                let text = String(decoding: data, as: UTF8.self)
                if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { continue }
                let dir = (file.path as NSString).deletingLastPathComponent
                var atts: [ImportAttachment] = []
                var names: [String: String] = [:]
                let body = ImportFormats.rewriteEmbeds(ImportFormats.noteLinks(text)) { alt, target in
                    guard let path = ImportFormats.resolveAttachment(target, dir: dir, files: paths), let source = byPath[path] else { return nil }
                    if let known = names[path] { return assetLink(alt, known) }
                    let name = NotePaths.uniqueName((path as NSString).lastPathComponent, taken: Set(names.values.map { $0.lowercased() }))
                    names[path] = name
                    atts.append(ImportAttachment(name: name, read: source.read))
                    return assetLink(alt, name)
                }
                result.attachments += atts.count
                let name = ImportFormats.cleanName((file.path as NSString).lastPathComponent)
                items.append(ImportItem(body: ImportFormats.titled(name, body), modified: file.modified ?? Date(),
                                        folder: ImportFormats.importFolder(file.path), attachments: atts))
            } else if ext(file.path) == "enex" {
                guard let data = file.read() else { continue }
                let folder = ImportFormats.importFolder((file.path as NSString).deletingPathExtension + "/note")
                for note in ImportFormats.parseEnex(String(decoding: data, as: UTF8.self)) {
                    var resources: [String: (resource: ImportFormats.EnexResource, data: Data)] = [:]
                    for r in note.resources {
                        if let d = Data(base64Encoded: r.data, options: .ignoreUnknownCharacters) { resources[md5(d)] = (r, d) }
                    }
                    var atts: [ImportAttachment] = []
                    var names: [String: String] = [:]
                    let markdown = ImportFormats.enmlToMarkdown(note.content) { hash, _ in
                        let key = hash.lowercased()
                        guard let hit = resources[key] else { return "" }
                        if let known = names[key] { return assetLink("", known) }
                        let subtype = hit.resource.mime.split(separator: "/").last.map(String.init) ?? "bin"
                        let wanted = hit.resource.name.isEmpty ? "\(key).\(subtype == "jpeg" ? "jpg" : subtype)" : hit.resource.name
                        let name = NotePaths.uniqueName(wanted, taken: Set(names.values.map { $0.lowercased() }))
                        names[key] = name
                        let bytes = hit.data
                        atts.append(ImportAttachment(name: name, read: { bytes }))
                        return assetLink("", name)
                    }
                    result.attachments += atts.count
                    let tags = ImportFormats.tagLine(note.tags)
                    let text = tags.isEmpty ? markdown : "\(markdown)\(markdown.isEmpty ? "" : "\n")\(tags)\n"
                    items.append(ImportItem(body: ImportFormats.titled(note.title.isEmpty ? "Untitled" : note.title, text),
                                            modified: note.updated ?? note.created ?? file.modified ?? Date(),
                                            folder: folder, attachments: atts))
                }
            } else if htmlExtensions.contains(ext(file.path)) {
                guard let data = file.read() else { continue }
                let parsed = ImportFormats.parseHtmlNote(String(decoding: data, as: UTF8.self))
                let dir = (file.path as NSString).deletingLastPathComponent
                var atts: [ImportAttachment] = []
                var names: [String: String] = [:]
                let markdown = ImportFormats.htmlToMarkdown(parsed.body) { src, alt in
                    if src.lowercased().hasPrefix("http://") || src.lowercased().hasPrefix("https://") {
                        return "![\(alt)](\(src))"
                    }
                    if src.lowercased().hasPrefix("data:image/"), let comma = src.firstIndex(of: ",") {
                        let header = String(src[src.index(src.startIndex, offsetBy: 11)..<comma]).lowercased()
                        guard header.contains(";base64") else { return "" }
                        let subtype = header.components(separatedBy: ";").first ?? "png"
                        let b64 = String(src[src.index(after: comma)...])
                        guard let bytes = Data(base64Encoded: b64, options: .ignoreUnknownCharacters) else { return "" }
                        let key = md5(bytes)
                        if let known = names[key] { return assetLink(alt, known) }
                        let wanted = "\(key).\(subtype == "jpeg" ? "jpg" : subtype)"
                        let name = NotePaths.uniqueName(wanted, taken: Set(names.values.map { $0.lowercased() }))
                        names[key] = name
                        atts.append(ImportAttachment(name: name, read: { bytes }))
                        return assetLink(alt, name)
                    }
                    let decoded = src.removingPercentEncoding ?? src
                    guard let path = ImportFormats.resolveAttachment(decoded, dir: dir, files: paths), let source = byPath[path] else { return "" }
                    if let known = names[path] { return assetLink(alt, known) }
                    let name = NotePaths.uniqueName((path as NSString).lastPathComponent, taken: Set(names.values.map { $0.lowercased() }))
                    names[path] = name
                    atts.append(ImportAttachment(name: name, read: source.read))
                    return assetLink(alt, name)
                }
                if markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && parsed.title.isEmpty { continue }
                result.attachments += atts.count
                let tags = ImportFormats.tagLine(parsed.tags)
                let text = tags.isEmpty ? markdown : "\(markdown)\(markdown.isEmpty ? "" : "\n")\(tags)\n"
                let name = parsed.title.isEmpty ? ImportFormats.cleanName((file.path as NSString).lastPathComponent) : parsed.title
                items.append(ImportItem(body: ImportFormats.titled(name, text),
                                        modified: parsed.updated ?? parsed.created ?? file.modified ?? Date(),
                                        folder: ImportFormats.importFolder(file.path), attachments: atts))
            }
        }
        return items
    }
}
