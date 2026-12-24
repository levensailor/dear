import CryptoKit
import Foundation
import UniformTypeIdentifiers

/// Skills on disk as MCP's Skills extension (SEP-2640, `io.modelcontextprotocol/skills`) serves them. Each
/// `<root>/<name>/SKILL.md` is a skill, and every file in its folder is the resource `skill://<name>/<path>`.
/// The folder is read on every call, so a skill added, edited, or trashed in Dear shows up without a restart.
/// Reads never leave the skill's own folder: `..`, encoded separators, hidden files, and symlinks out are refused.
struct SkillCatalog {
    static let extensionID = "io.modelcontextprotocol/skills"
    static let scheme = "skill://"
    static let skillFile = "SKILL.md"
    static let directoryMime = "inode/directory"
    /// Per-skill limits every conforming host accepts.
    static let maxResources = 512
    static let maxBytes = 16 << 20

    struct Problem: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    let root: URL
    /// Folder names whose only Dear note is in the Trash.
    var hidden: Set<String> = []

    private static let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")

    static func uri(_ name: String, _ path: [String] = [skillFile]) -> String {
        scheme + ([name] + path).map { $0.addingPercentEncoding(withAllowedCharacters: unreserved) ?? $0 }.joined(separator: "/")
    }

    /// A single path part a person could have made in Finder: no separators, no `.` or `..`, nothing hidden.
    static func validSegment(_ part: String) -> Bool {
        !part.isEmpty && !part.hasPrefix(".") && !part.contains("/") && !part.contains("\\") && !part.contains("\0")
    }

    /// The skill name and the file path inside it. Anything that could point outside the skill is refused.
    static func parse(_ uri: String) throws -> (name: String, path: [String]) {
        guard uri.hasPrefix(scheme) else { throw Problem("Not a skill:// URI: \(uri)") }
        let raw = uri.dropFirst(scheme.count)
        guard !raw.contains("?"), !raw.contains("#") else { throw Problem("No skill resource is served at \(uri)") }
        var parts: [String] = []
        for piece in raw.split(separator: "/", omittingEmptySubsequences: false) {
            guard let part = String(piece).removingPercentEncoding, validSegment(part) else {
                throw Problem("\(uri) points outside the skill's folder.")
            }
            parts.append(part)
        }
        guard let name = parts.first else { throw Problem("No skill resource is served at \(uri)") }
        return (name, Array(parts.dropFirst()))
    }

    // MARK: Skills

    /// Folder names that hold a SKILL.md, in Finder order.
    func names() -> [String] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(atPath: root.path) else { return [] }
        return items.filter { name in
            Self.validSegment(name) && !hidden.contains(name)
                && fm.fileExists(atPath: root.appendingPathComponent(name).appendingPathComponent(Self.skillFile).path)
        }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    /// Entries for `skills/list`. A skill over the size limits is left out rather than served half-listed.
    func list() -> [[String: Any]] { names().compactMap { try? entry(named: $0) } }

    /// The entry `skills/get` returns for the URI of a skill's SKILL.md.
    func entry(uri: String) throws -> [String: Any] {
        let (name, path) = try Self.parse(uri)
        guard path == [Self.skillFile] else { throw Problem("No skill is served at \(uri)") }
        return try entry(named: name)
    }

    func entry(named name: String) throws -> [String: Any] {
        let dir = try directory(of: name)
        let files = try self.files(in: dir)
        guard let skill = files.first(where: { $0.path == [Self.skillFile] }) else { throw Problem("No skill is served at \(Self.uri(name))") }
        let text = String(decoding: skill.data, as: UTF8.self)
        var front = Self.frontmatter(text)
        if (front["name"] as? String ?? "").isEmpty { front["name"] = name }
        if (front["description"] as? String ?? "").isEmpty { front["description"] = Self.firstLine(text) }
        return [
            "uri": Self.uri(name),
            "frontmatter": front,
            "resources": files.map { file -> [String: Any] in
                let hex = SHA256.hash(data: file.data).map { String(format: "%02x", $0) }.joined()
                return ["uri": Self.uri(name, file.path), "digest": "sha256:\(hex)", "size": file.data.count]
            },
        ]
    }

    /// Each SKILL.md as a resource, for clients that browse `resources/list`.
    func resources() -> [[String: Any]] {
        names().compactMap { name -> [String: Any]? in
            guard let entry = try? entry(named: name), let front = entry["frontmatter"] as? [String: Any] else { return nil }
            return ["uri": Self.uri(name), "name": front["name"] as? String ?? name,
                    "description": front["description"] as? String ?? "", "mimeType": "text/markdown"]
        }
    }

    // MARK: Files

    /// One `resources/read` content item: text when the bytes are UTF-8, otherwise base64.
    func read(_ uri: String) throws -> [String: Any] {
        let (name, path) = try Self.parse(uri)
        let dir = try directory(of: name)
        guard !path.isEmpty else { throw Problem("\(uri) is a directory resource.") }
        let file = try inside(dir, path)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory) else { throw Problem("No skill resource is served at \(uri)") }
        guard !isDirectory.boolValue else { throw Problem("\(uri) is a directory resource.") }
        let data = try Data(contentsOf: file)
        guard data.count <= Self.maxBytes else { throw Problem("\(uri) is larger than 16 MiB.") }
        var content: [String: Any] = ["uri": uri, "mimeType": Self.mime(path.last ?? "", data)]
        if let text = Self.text(data) { content["text"] = text } else { content["blob"] = data.base64EncodedString() }
        return content
    }

    /// The direct children of a directory resource, for `resources/directory/read`.
    func children(_ uri: String) throws -> [[String: Any]] {
        let (name, path) = try Self.parse(uri)
        let dir = try directory(of: name)
        let target = try path.isEmpty ? dir : inside(dir, path)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: target.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw Problem("\(uri) is not a directory resource.")
        }
        let items = (try? FileManager.default.contentsOfDirectory(atPath: target.path)) ?? []
        return items.filter(Self.validSegment).sorted().compactMap { item -> [String: Any]? in
            guard let url = try? inside(dir, path + [item]) else { return nil }
            var childIsDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &childIsDirectory) else { return nil }
            let mime = childIsDirectory.boolValue ? Self.directoryMime : Self.mime(item, (try? Data(contentsOf: url)) ?? Data())
            return ["uri": Self.uri(name, path + [item]), "name": item, "mimeType": mime]
        }
    }

    /// The skill's folder with symlinks resolved, so every later check compares real paths.
    private func directory(of name: String) throws -> URL {
        guard Self.validSegment(name), !hidden.contains(name) else { throw Problem("No skill is served at \(Self.uri(name))") }
        let dir = root.appendingPathComponent(name, isDirectory: true).resolvingSymlinksInPath()
        guard FileManager.default.fileExists(atPath: dir.appendingPathComponent(Self.skillFile).path) else {
            throw Problem("No skill is served at \(Self.uri(name))")
        }
        return dir
    }

    /// A path inside the skill's folder after symlinks resolve, or an error.
    private func inside(_ dir: URL, _ path: [String]) throws -> URL {
        guard path.allSatisfy(Self.validSegment) else { throw Problem("That path points outside the skill's folder.") }
        let url = path.reduce(dir) { $0.appendingPathComponent($1) }.resolvingSymlinksInPath()
        guard url.path.hasPrefix(dir.path + "/") else { throw Problem("That path points outside the skill's folder.") }
        return url
    }

    private struct File {
        let path: [String]
        let data: Data
    }

    /// SKILL.md first, then every other visible file in the folder.
    private func files(in dir: URL) throws -> [File] {
        let fm = FileManager.default
        guard let walker = fm.enumerator(atPath: dir.path) else { throw Problem("Dear can't read \(dir.lastPathComponent).") }
        var out: [File] = []
        var total = 0
        while let relative = walker.nextObject() as? String {
            let path = relative.split(separator: "/").map(String.init)
            guard path.allSatisfy(Self.validSegment) else {
                if path.last?.hasPrefix(".") == true { walker.skipDescendants() }
                continue
            }
            guard let url = try? inside(dir, path) else { continue }
            var isDirectory: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDirectory), !isDirectory.boolValue,
                  let data = try? Data(contentsOf: url) else { continue }
            total += data.count
            out.append(File(path: path, data: data))
            guard out.count <= Self.maxResources, total <= Self.maxBytes else {
                throw Problem("\(dir.lastPathComponent) has more than \(Self.maxResources) files or 16 MiB.")
            }
        }
        return out.sorted { a, b in
            if (a.path == [Self.skillFile]) != (b.path == [Self.skillFile]) { return a.path == [Self.skillFile] }
            return a.path.joined(separator: "/") < b.path.joined(separator: "/")
        }
    }

    /// Text only when decoding and encoding again gives the same bytes, so digests match what the host reads.
    private static func text(_ data: Data) -> String? {
        guard let text = String(data: data, encoding: .utf8), !text.contains("\0"), Data(text.utf8) == data else { return nil }
        return text
    }

    static func mime(_ file: String, _ data: Data) -> String {
        let ext = (file as NSString).pathExtension.lowercased()
        if ext == "md" || ext == "markdown" { return "text/markdown" }
        if let type = UTType(filenameExtension: ext), let mime = type.preferredMIMEType { return mime }
        return text(data) == nil ? "application/octet-stream" : "text/plain"
    }

    // MARK: Frontmatter

    /// The first line of prose under the front matter, without heading marks.
    static func firstLine(_ text: String) -> String {
        let body = frontmatterBlock(text).map { String(text[$0.upperBound...]) } ?? text
        for line in body.split(whereSeparator: \.isNewline) {
            let plain = line.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: #"^#+\s*"#, with: "", options: .regularExpression)
            if !plain.isEmpty { return plain }
        }
        return ""
    }

    private static func frontmatterBlock(_ text: String) -> Range<String.Index>? {
        text.range(of: #"\A---[ \t]*\r?\n(?:[\s\S]*?\r?\n)?---[ \t]*(?:\r?\n|\z)"#, options: .regularExpression)
    }

    /// SKILL.md's YAML front matter as a JSON object: maps, lists, block text, quoted and typed scalars.
    static func frontmatter(_ text: String) -> [String: Any] {
        guard let block = frontmatterBlock(text) else { return [:] }
        var lines = text[block].components(separatedBy: "\n").map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }
        lines.removeFirst()
        while let last = lines.last, last.trimmingCharacters(in: .whitespaces) != "---" { lines.removeLast() }
        if !lines.isEmpty { lines.removeLast() }
        var reader = YAMLReader(lines: lines)
        return reader.map(indent: 0)
    }
}

/// Enough YAML for skill front matter. It never loops forever: a line it can't read is skipped.
private struct YAMLReader {
    var lines: [String]
    var i = 0

    static func indent(_ line: String) -> Int { line.prefix { $0 == " " }.count }

    static func isBlank(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.isEmpty || t.hasPrefix("#")
    }

    mutating func skipBlank() { while i < lines.count, Self.isBlank(lines[i]) { i += 1 } }

    static func isItem(_ text: String) -> Bool { text == "-" || text.hasPrefix("- ") }

    mutating func map(indent: Int) -> [String: Any] {
        var out: [String: Any] = [:]
        while true {
            skipBlank()
            guard i < lines.count, Self.indent(lines[i]) == indent else { break }
            let text = String(lines[i].dropFirst(indent))
            guard !Self.isItem(text) else { break }
            i += 1
            guard let pair = Self.keyValue(text) else { continue }
            out[pair.key] = value(pair.rest, indent: indent)
        }
        return out
    }

    mutating func sequence(indent: Int) -> [Any] {
        var out: [Any] = []
        while true {
            skipBlank()
            guard i < lines.count, Self.indent(lines[i]) == indent else { break }
            let text = String(lines[i].dropFirst(indent))
            guard Self.isItem(text) else { break }
            let after = text.dropFirst()
            let item = after.trimmingCharacters(in: .whitespaces)
            if item.isEmpty {
                i += 1
                out.append(nested(under: indent) ?? NSNull())
            } else if !"\"'[{".contains(item.first!), Self.keyValue(item) != nil {
                let inner = indent + 1 + after.prefix { $0 == " " }.count
                lines[i] = String(repeating: " ", count: inner) + item
                out.append(map(indent: inner))
            } else {
                i += 1
                out.append(plain(item, indent: indent))
            }
        }
        return out
    }

    /// A map or list indented under the line just read.
    mutating func nested(under indent: Int) -> Any? {
        skipBlank()
        guard i < lines.count else { return nil }
        let inner = Self.indent(lines[i])
        let text = String(lines[i].dropFirst(inner))
        if inner == indent, Self.isItem(text) { return sequence(indent: inner) }
        guard inner > indent else { return nil }
        return Self.isItem(text) ? sequence(indent: inner) : map(indent: inner)
    }

    mutating func value(_ rest: String, indent: Int) -> Any {
        if rest.isEmpty || rest.hasPrefix("#") { return nested(under: indent) ?? NSNull() }
        if rest.range(of: #"^[|>][+-]?\d?[+-]?(\s+#.*)?$"#, options: .regularExpression) != nil { return block(rest, indent: indent) }
        return plain(rest, indent: indent)
    }

    /// A scalar, with plain text continued on deeper lines joined by spaces.
    mutating func plain(_ text: String, indent: Int) -> Any {
        guard !"\"'[{".contains(text.first ?? " ") else { return Self.scalar(text) }
        var joined = Self.stripComment(text)
        var continued = false
        while i < lines.count, !Self.isBlank(lines[i]), Self.indent(lines[i]) > indent {
            joined += " " + lines[i].trimmingCharacters(in: .whitespaces)
            continued = true
            i += 1
        }
        return continued ? joined : Self.scalar(text)
    }

    mutating func block(_ header: String, indent: Int) -> String {
        var body: [String] = []
        while i < lines.count, lines[i].trimmingCharacters(in: .whitespaces).isEmpty || Self.indent(lines[i]) > indent {
            body.append(lines[i])
            i += 1
        }
        let content = body.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map(Self.indent).min() ?? 0
        var rows = body.map { $0.trimmingCharacters(in: .whitespaces).isEmpty ? "" : String($0.dropFirst(content)) }
        var trailing = 0
        while rows.last == "" { rows.removeLast(); trailing += 1 }
        var text: String
        if header.hasPrefix("|") {
            text = rows.joined(separator: "\n")
        } else {
            text = ""
            var previousText = false
            for row in rows {
                if row.isEmpty { text += "\n"; previousText = false }
                else { text += (previousText ? " " : "") + row; previousText = true }
            }
        }
        if rows.isEmpty { return "" }
        if header.contains("-") { return text }
        if header.contains("+") { return text + String(repeating: "\n", count: trailing + 1) }
        return text + "\n"
    }

    static func keyValue(_ text: String) -> (key: String, rest: String)? {
        var search = text.startIndex
        while let colon = text[search...].firstIndex(of: ":") {
            let next = text.index(after: colon)
            if next == text.endIndex || text[next] == " " || text[next] == "\t" {
                var key = text[..<colon].trimmingCharacters(in: .whitespaces)
                if key.count >= 2, let q = key.first, q == "\"" || q == "'", key.last == q { key = String(key.dropFirst().dropLast()) }
                guard !key.isEmpty else { return nil }
                return (key, String(text[next...]).trimmingCharacters(in: .whitespaces))
            }
            search = next
        }
        return nil
    }

    static func stripComment(_ text: String) -> String {
        guard let hash = text.range(of: #"\s#"#, options: .regularExpression) else { return text }
        return String(text[..<hash.lowerBound]).trimmingCharacters(in: .whitespaces)
    }

    static func scalar(_ raw: String) -> Any {
        let text = raw.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("\""), let end = text.dropFirst().lastIndex(of: "\"") {
            var out = "", escaped = false
            for ch in text[text.index(after: text.startIndex)..<end] {
                if escaped {
                    switch ch { case "n": out.append("\n"); case "t": out.append("\t"); default: out.append(ch) }
                    escaped = false
                } else if ch == "\\" { escaped = true } else { out.append(ch) }
            }
            return out
        }
        if text.hasPrefix("'"), let end = text.dropFirst().lastIndex(of: "'") {
            return String(text[text.index(after: text.startIndex)..<end]).replacingOccurrences(of: "''", with: "'")
        }
        if text.hasPrefix("["), text.hasSuffix("]") {
            let inner = text.dropFirst().dropLast().trimmingCharacters(in: .whitespaces)
            return inner.isEmpty ? [Any]() : split(inner).map(scalar)
        }
        if text.hasPrefix("{"), text.hasSuffix("}") {
            var out: [String: Any] = [:]
            for pair in split(String(text.dropFirst().dropLast())) {
                if let entry = keyValue(pair) { out[entry.key] = scalar(entry.rest) }
            }
            return out
        }
        let plain = stripComment(text)
        switch plain {
        case "", "~", "null", "Null", "NULL": return NSNull()
        case "true", "True", "TRUE": return true
        case "false", "False", "FALSE": return false
        default: break
        }
        if plain.range(of: #"^[-+]?[0-9]+$"#, options: .regularExpression) != nil, let n = Int(plain) { return n }
        if plain.range(of: #"^[-+]?(\.[0-9]+|[0-9]+(\.[0-9]*)?)([eE][-+]?[0-9]+)?$"#, options: .regularExpression) != nil, let d = Double(plain) { return d }
        return plain
    }

    /// Splits a flow list on commas outside quotes and brackets.
    static func split(_ text: String) -> [String] {
        var parts: [String] = [], current = "", depth = 0
        var quote: Character?
        for ch in text {
            if let q = quote { current.append(ch); if ch == q { quote = nil }; continue }
            switch ch {
            case "\"", "'": quote = ch; current.append(ch)
            case "[", "{": depth += 1; current.append(ch)
            case "]", "}": depth -= 1; current.append(ch)
            case "," where depth == 0: parts.append(current); current = ""
            default: current.append(ch)
            }
        }
        parts.append(current)
        return parts.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }
}
