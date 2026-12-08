import Foundation
import Compression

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
}

struct ImportResult {
    var imported = 0
    var duplicates = 0
    var locked = 0
    var attachments = 0
    var attachmentsAdded = 0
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
    struct Entry { let name: String; let method: Int; let compSize: Int; let size: Int; let offset: Int }
    let data: Data
    let entries: [Entry]

    private static func u16(_ d: Data, _ o: Int) -> Int { Int(d[d.startIndex + o]) | Int(d[d.startIndex + o + 1]) << 8 }
    private static func u32(_ d: Data, _ o: Int) -> Int { u16(d, o) | u16(d, o + 2) << 16 }

    init(url: URL) throws {
        let d = try Data(contentsOf: url, options: .alwaysMapped)
        data = d
        guard d.count > 22 else { throw ImportError.notAZip }
        var eocd = -1
        var i = d.count - 22
        let stop = max(0, d.count - 22 - 65535)
        while i >= stop {
            if d[i] == 0x50, d[i + 1] == 0x4b, d[i + 2] == 0x05, d[i + 3] == 0x06 { eocd = i; break }
            i -= 1
        }
        guard eocd >= 0 else { throw ImportError.notAZip }
        let count = Self.u16(d, eocd + 10)
        let cdOffset = Self.u32(d, eocd + 16)
        if count == 0xFFFF || cdOffset == 0xFFFF_FFFF {
            throw ImportError.unsupported("This backup is larger than 4 GB (zip64), which isn't supported yet. Export to Markdown folders from Bear instead.")
        }
        var out: [Entry] = []
        out.reserveCapacity(count)
        var p = cdOffset
        for _ in 0..<count {
            guard p + 46 <= d.count, Self.u32(d, p) == 0x02014b50 else { throw ImportError.notAZip }
            let method = Self.u16(d, p + 10)
            let comp = Self.u32(d, p + 20), size = Self.u32(d, p + 24)
            let nameLen = Self.u16(d, p + 28), extraLen = Self.u16(d, p + 30), commentLen = Self.u16(d, p + 32)
            let local = Self.u32(d, p + 42)
            let name = String(decoding: d.subdata(in: (d.startIndex + p + 46)..<(d.startIndex + p + 46 + nameLen)), as: UTF8.self)
            out.append(Entry(name: name, method: method, compSize: comp, size: size, offset: local))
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

    /// Reads a .bear2bk (zip of .textbundle folders) without extracting it to disk.
    static func readBackup(_ url: URL) throws -> (items: [ImportItem], result: ImportResult) {
        let zip = try ZipReader(url: url)
        var texts: [String: ZipReader.Entry] = [:]
        var infos: [String: ZipReader.Entry] = [:]
        var assets: [String: [ZipReader.Entry]] = [:]
        var result = ImportResult()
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
        items.sort { $0.modified < $1.modified }
        return (items, result)
    }

    /// Reads a folder of .md/.markdown/.txt files and .textbundle folders (Bear's Markdown or TextBundle export).
    static func readFolder(_ source: URL) -> (items: [ImportItem], result: ImportResult) {
        let fm = FileManager.default
        var items: [ImportItem] = []
        var result = ImportResult()
        guard let en = fm.enumerator(at: source, includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey], options: [.skipsHiddenFiles]) else { return (items, result) }
        let srcPath = source.standardizedFileURL.path
        for case let url as URL in en {
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            var textURL: URL?
            var m = Meta()
            var atts: [ImportAttachment] = []
            if isDir, url.pathExtension == "textbundle" {
                textURL = ["text.md", "text.markdown", "text.txt"].map { url.appendingPathComponent($0) }.first { fm.fileExists(atPath: $0.path) }
                m = meta(from: try? Data(contentsOf: url.appendingPathComponent("info.json")))
                let assetDir = url.appendingPathComponent("assets")
                if let a = try? fm.contentsOfDirectory(atPath: assetDir.path) {
                    result.attachments += a.count
                    atts = a.filter { !$0.hasPrefix(".") }.map { n in
                        let f = assetDir.appendingPathComponent(n)
                        return ImportAttachment(name: n, read: { try? Data(contentsOf: f) })
                    }
                }
                en.skipDescendants()
            } else if !isDir, ["md", "markdown", "txt"].contains(url.pathExtension.lowercased()) {
                textURL = url
            }
            guard let textURL, let body = try? String(contentsOf: textURL, encoding: .utf8) else { continue }
            if m.locked { result.locked += 1; continue }
            let parent = url.deletingLastPathComponent().standardizedFileURL.path
            let rel = parent.count > srcPath.count ? String(parent.dropFirst(srcPath.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/")) : ""
            let date = m.modified ?? (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? Date()
            items.append(ImportItem(body: body, modified: date, pinned: m.pinned, trashed: m.trashed, archived: m.archived, folder: rel, attachments: atts))
        }
        return (items, result)
    }
}
