import Foundation

/// Text rules for notes from other apps: Obsidian vaults, Notion and Lex exports, Bear folders, and Evernote .enex files.
/// They match web/src/importer.ts; shared/import-fixtures.json keeps the two in step.
enum ImportFormats {
    static let reservedFolderPattern = #"^(?:Skills|GitHub|GitLab|Dev|Accounts|Bookmarks|Raindrop|House|Top 10|Gifts|Songs|Lightr|Inspiration|Prompts|_Trash)(?: \d+)?$"#

    static func isReservedFolder(_ name: String) -> Bool {
        name.range(of: reservedFolderPattern, options: .regularExpression) != nil
    }

    private static func regex(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    private static func whole(_ s: String) -> NSRange { NSRange(location: 0, length: (s as NSString).length) }

    private static func matches(_ re: NSRegularExpression, _ s: String) -> Bool { re.firstMatch(in: s, range: whole(s)) != nil }

    /// `template` must not contain `$` or `\`.
    private static func replace(_ s: String, _ re: NSRegularExpression, _ template: String) -> String {
        re.stringByReplacingMatches(in: s, range: whole(s), withTemplate: template)
    }

    /// Each match, with its groups (nil when a group took no part), replaced by `transform`.
    private static func replace(_ s: String, _ re: NSRegularExpression, _ transform: ([String?]) -> String) -> String {
        let ns = s as NSString
        var out = ""
        var last = 0
        for m in re.matches(in: s, range: whole(s)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            out += transform(groups(m, ns))
            last = m.range.location + m.range.length
        }
        return out + ns.substring(from: last)
    }

    private static func groups(_ m: NSTextCheckingResult, _ ns: NSString) -> [String?] {
        (0..<m.numberOfRanges).map { i in
            let r = m.range(at: i)
            return r.location == NSNotFound ? nil : ns.substring(with: r)
        }
    }

    private static func all(_ re: NSRegularExpression, _ s: String) -> [[String?]] {
        let ns = s as NSString
        return re.matches(in: s, range: whole(s)).map { groups($0, ns) }
    }

    // MARK: Names and folders

    private static let notionID = regex(" [0-9a-f]{32}$", .caseInsensitive)
    private static let unsafe = regex(#"[\\:?*"<>|]"#)
    private static let edges = regex(#"^[\s.]+|[\s.]+$"#)
    private static let trailingEdge = regex(#"[\s.]+$"#)
    private static let noteExtension = regex(#"\.(?:md|markdown|txt|enex|html?)$"#, .caseInsensitive)

    private static func segment(_ raw: String) -> String {
        var s = replace(replace(replace(raw, notionID, ""), unsafe, "-"), edges, "")
        if s.count > 60 { s = replace(String(s.prefix(60)), trailingEdge, "") }
        return s
    }

    /// A note name from its file. The extension and Notion's 32-character page id come off.
    static func cleanName(_ file: String) -> String {
        let s = segment(replace(file, noteExtension, ""))
        return s.isEmpty ? "Untitled" : s
    }

    /// Hidden folders (.obsidian, .trash) and macOS ZIP metadata are not notes.
    static func skipPath(_ path: String) -> Bool {
        path.components(separatedBy: "/").contains { $0.hasPrefix(".") || $0 == "__MACOSX" }
    }

    /// The Dear folder for an imported file. A top folder named like an integration gets "Imported " in front.
    static func importFolder(_ path: String) -> String {
        var parts = path.components(separatedBy: "/").dropLast().map(segment).filter { !$0.isEmpty }
        if let first = parts.first, isReservedFolder(first) || first.lowercased() == "_attachments" { parts[0] = "Imported \(first)" }
        return parts.joined(separator: "/")
    }

    // MARK: Titles

    private static let frontMatter = regex(#"\A---\n[\s\S]*?\n---(?:\n|\z)"#)
    private static let titleHeading = regex(#"^ {0,3}#[ \t]"#)
    private static let spaces = regex(#"\s+"#)
    private static let leadingNewlines = regex(#"\A\n+"#)

    /// The note text with its name as a heading, unless it already starts with one. Front matter stays on top.
    static func titled(_ name: String, _ text: String) -> String {
        var clean = text
        if clean.unicodeScalars.first == "\u{FEFF}" { clean = String(clean.unicodeScalars.dropFirst()) }
        clean = clean.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let ns = clean as NSString
        var head = frontMatter.firstMatch(in: clean, range: whole(clean)).map { ns.substring(with: $0.range) } ?? ""
        let rest = ns.substring(from: (head as NSString).length)
        let first = rest.components(separatedBy: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if let first, matches(titleHeading, first) { return clean }
        if !head.isEmpty, !head.hasSuffix("\n") { head += "\n" }
        let title = replace(name, spaces, " ").trimmingCharacters(in: .whitespaces)
        let shown = title.isEmpty ? "Untitled" : title
        guard first != nil else { return "\(head)# \(shown)\n" }
        return "\(head)# \(shown)\n\n\(replace(rest, leadingNewlines, ""))"
    }

    // MARK: Embeds and links

    private static let embed = regex(#"!\[\[([^\]|#\n]+)(?:#[^\]|\n]*)?(?:\|[^\]\n]*)?\]\]|!\[([^\]\n]*)\]\(\s*(<[^>\n]+>|[^)\s]+)(?:\s+"[^"\n]*")?\s*\)"#)
    private static let pageLink = regex(#"(?<!!)\[([^\]\n]*)\]\(\s*(<[^>\n]+>|[^)\s]+)\s*\)"#)
    private static let scheme = regex("^[a-z][a-z0-9+.-]*:", .caseInsensitive)
    private static let anchor = regex("#.*$")

    private static func unwrap(_ target: String) -> String {
        target.count >= 2 && target.hasPrefix("<") && target.hasSuffix(">") ? String(target.dropFirst().dropLast()) : target
    }

    /// Rewrites picture embeds: Obsidian's `![[file]]` and Markdown's `![alt](path)`. `link` returns new Markdown, or nil to keep the original.
    static func rewriteEmbeds(_ body: String, _ link: (_ alt: String, _ target: String) -> String?) -> String {
        replace(body, embed) { g in
            if let wiki = g[1] { return link("", wiki.trimmingCharacters(in: .whitespaces)) ?? g[0]! }
            let raw = unwrap(g[3] ?? "")
            if matches(scheme, raw) { return g[0]! }
            return link(g[2] ?? "", raw.removingPercentEncoding ?? raw) ?? g[0]!
        }
    }

    private static func normalize(_ path: String) -> String {
        var out: [Substring] = []
        for part in path.split(separator: "/") where part != "." {
            if part == ".." { _ = out.popLast() } else { out.append(part) }
        }
        return out.joined(separator: "/")
    }

    /// The file an embed points at: beside the note, from the top of the import, then any file with that name (Obsidian's shortest links).
    static func resolveAttachment(_ target: String, dir: String, files: [String]) -> String? {
        for path in [normalize(dir.isEmpty ? target : "\(dir)/\(target)"), normalize(target)] where files.contains(path) { return path }
        guard let name = target.components(separatedBy: "/").last?.lowercased(), !name.isEmpty else { return nil }
        return files.first { $0.components(separatedBy: "/").last?.lowercased() == name }
    }

    /// Links between exported pages (Notion, or Obsidian with Markdown links) become Dear [[wiki links]].
    static func noteLinks(_ body: String) -> String {
        replace(body, pageLink) { g in
            let raw = unwrap(g[2] ?? "")
            if matches(scheme, raw) { return g[0]! }
            let file = replace(raw.removingPercentEncoding ?? raw, anchor, "").components(separatedBy: "/").last ?? ""
            return file.lowercased().hasSuffix(".md") ? "[[\(cleanName(file))]]" : g[0]!
        }
    }

    // MARK: Evernote

    private static let tagJunk = regex(#"[^\p{L}\p{N}_/-]"#)
    private static let startsWithLetter = regex(#"^\p{L}"#)

    /// Tags as Dear hashtags. Spaces become dashes; a tag must start with a letter.
    static func tagLine(_ tags: [String]) -> String {
        var out: [String] = []
        for raw in tags {
            let tag = replace(replace(raw.trimmingCharacters(in: .whitespacesAndNewlines), spaces, "-"), tagJunk, "")
            if matches(startsWithLetter, tag), !out.contains(tag) { out.append(tag) }
        }
        return out.map { "#\($0)" }.joined(separator: " ")
    }

    private static let enexDatePattern = regex(#"^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z$"#)

    /// An ENEX time such as 20260623T190504Z, always UTC.
    static func enexDate(_ value: String) -> Date? {
        let s = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let m = enexDatePattern.firstMatch(in: s, range: whole(s)) else { return nil }
        let n = groups(m, s as NSString).dropFirst().map { Int($0 ?? "") ?? 0 }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: n[0], month: n[1], day: n[2], hour: n[3], minute: n[4], second: n[5]))
    }

    private static let entity = regex("&(#x[0-9a-f]+|#[0-9]+|[a-z]+);", .caseInsensitive)
    private static let namedEntities = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " "]

    static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return replace(text, entity) { g in
            let code = g[1]!
            if code.hasPrefix("#") {
                let hex = code.dropFirst().first == "x" || code.dropFirst().first == "X"
                let n = hex ? Int(code.dropFirst(2), radix: 16) : Int(code.dropFirst())
                if let n, n > 0, n <= 0x10FFFF, !(0xD800...0xDFFF).contains(n), let scalar = Unicode.Scalar(n) { return String(Character(scalar)) }
                return g[0]!
            }
            return namedEntities[code.lowercased()] ?? g[0]!
        }
    }

    struct EnexResource: Equatable { var mime: String; var name: String; var data: String }
    struct EnexNote: Equatable { var title: String; var created: Date?; var updated: Date?; var tags: [String]; var content: String; var resources: [EnexResource] }

    private static let enexNote = regex(#"<note>([\s\S]*?)</note>"#)
    private static let enexContent = regex(#"<content>\s*(?:<!\[CDATA\[([\s\S]*?)\]\]>|([\s\S]*?))\s*</content>"#)
    private static let enexResource = regex(#"<resource>([\s\S]*?)</resource>"#)
    private static let enexTag = regex(#"<tag>([\s\S]*?)</tag>"#)

    private static func field(_ xml: String, _ tag: String) -> String? {
        let re = regex("<\(tag)(?:\\s[^>]*)?>([\\s\\S]*?)</\(tag)>")
        guard let m = re.firstMatch(in: xml, range: whole(xml)) else { return nil }
        return (xml as NSString).substring(with: m.range(at: 1))
    }

    /// The notes in an Evernote export. Each attachment keeps its base64 data; ENML is converted later.
    static func parseEnex(_ xml: String) -> [EnexNote] {
        all(enexNote, xml).map { g -> EnexNote in
            let raw = g[1] ?? ""
            let ns = raw as NSString
            var content = ""
            var rest = raw
            if let m = enexContent.firstMatch(in: raw, range: whole(raw)) {
                let parts = groups(m, ns)
                content = parts[1] ?? decodeEntities(parts[2] ?? "")
                rest = ns.replacingCharacters(in: m.range, with: "")
            }
            let resources = all(enexResource, rest).map { r -> EnexResource in
                let res = r[1] ?? ""
                return EnexResource(mime: decodeEntities(field(res, "mime") ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                                    name: decodeEntities(field(res, "file-name") ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                                    data: replace(field(res, "data") ?? "", spaces, ""))
            }
            let meta = replace(rest, enexResource, "")
            return EnexNote(title: decodeEntities(field(meta, "title") ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
                            created: enexDate(field(meta, "created") ?? ""),
                            updated: enexDate(field(meta, "updated") ?? ""),
                            tags: all(enexTag, meta).map { decodeEntities($0[1] ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty },
                            content: content,
                            resources: resources)
        }
    }

    private static let enmlToken = regex(#"<!--[\s\S]*?-->|<!\[CDATA\[[\s\S]*?\]\]>|<\?[\s\S]*?\?>|<![^>]*>|</?([a-zA-Z][\w:-]*)((?:[^>"']|"[^"]*"|'[^']*')*)>|[^<]+|<"#)
    private static let attribute = regex(#"([\w:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')"#)
    private static let listPrefix = regex(#"^\s*(?:[-*] (?:\[[ x]\] )?|\d+\. )?$"#)
    private static let codeBlockStyle = regex(#"en-codeblock\s*:\s*true"#)
    private static let todoStyle = regex(#"en-todo\s*:\s*true"#)
    private static let checkedStyle = regex(#"en-checked\s*:\s*true"#)
    private static let web = regex("^https?:", .caseInsensitive)
    private static let lineEndSpace = regex(#"[ \t]+$"#)
    private static let extraBlankLines = regex(#"\n{3,}"#)
    private static let outerNewlines = regex(#"\A\n+|\n+\z"#)

    private static func attributes(_ text: String) -> [String: String] {
        var out: [String: String] = [:]
        for g in all(attribute, text) { out[g[1]!.lowercased()] = decodeEntities(g[2] ?? g[3] ?? "") }
        return out
    }

    /// Evernote's note XML as Markdown. `media` returns the Markdown for an attachment, found by its MD5 hash.
    static func enmlToMarkdown(_ enml: String, media: (_ hash: String, _ type: String) -> String) -> String {
        struct List { var ordered: Bool; var todo: Bool; var n: Int }
        var out = ""
        var lists: [List] = []
        var links: [String] = []
        var divs: [Bool] = []
        var code = 0
        var hidden = 0
        func lineStart() -> Bool {
            let line = out.range(of: "\n", options: .backwards).map { String(out[$0.upperBound...]) } ?? out
            return matches(listPrefix, line)
        }
        func newline() { if !out.isEmpty, !lineStart() { out += "\n" } }
        func blank() { newline(); if !out.isEmpty, !out.hasSuffix("\n\n") { out += "\n" } }
        let source = enml.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for g in all(enmlToken, source) {
            let raw = g[0]!
            guard let name = g[1]?.lowercased() else {
                if raw.hasPrefix("<"), raw != "<" { continue }
                if hidden > 0 { continue }
                var text = decodeEntities(raw)
                if code == 0 {
                    text = replace(text, spaces, " ")
                    if (out.isEmpty || out.hasSuffix("\n") || out.hasSuffix(" ")), text.hasPrefix(" ") { text.removeFirst() }
                }
                out += text
                continue
            }
            let closing = raw.hasPrefix("</")
            let opening = !closing && !raw.hasSuffix("/>")
            if name == "en-crypt" {
                if opening { hidden += 1 } else if closing { hidden = max(0, hidden - 1) }
                continue
            }
            if hidden > 0 { continue }
            let attrs: [String: String] = closing ? [:] : attributes(g[2] ?? "")
            switch name {
            case "br": out += "\n"
            case "div":
                if closing {
                    if divs.popLast() == true { newline(); out += "```\n\n"; code = max(0, code - 1) } else { newline() }
                } else if opening {
                    let block = code == 0 && matches(codeBlockStyle, attrs["style"] ?? "")
                    divs.append(block)
                    if block { blank(); out += "```\n"; code += 1 } else if code == 0 { newline() }
                }
            case "p": blank()
            case "pre":
                if closing { newline(); out += "```\n\n"; code = max(0, code - 1) } else if opening { blank(); out += "```\n"; code += 1 }
            case "h1", "h2", "h3", "h4", "h5", "h6":
                blank()
                if !closing { out += String(repeating: "#", count: Int(String(name.dropFirst())) ?? 1) + " " }
            case "b", "strong": if code == 0 { out += "**" }
            case "i", "em": if code == 0 { out += "*" }
            case "s", "strike", "del": if code == 0 { out += "~~" }
            case "code": if code == 0 { out += "`" }
            case "a":
                if closing {
                    if let href = links.popLast(), !href.isEmpty { out += "](\(href))" }
                } else if opening {
                    let href = attrs["href"] ?? ""
                    links.append(href)
                    if !href.isEmpty { out += "[" }
                }
            case "ul", "ol":
                if closing {
                    _ = lists.popLast()
                    if lists.isEmpty { blank() } else { newline() }
                } else if opening {
                    newline()
                    lists.append(List(ordered: name == "ol", todo: matches(todoStyle, attrs["style"] ?? ""), n: 0))
                }
            case "li":
                if closing { newline(); break }
                if !out.isEmpty, !out.hasSuffix("\n") { out += "\n" }
                let indent = String(repeating: "  ", count: max(0, lists.count - 1))
                if let list = lists.last, list.todo {
                    out += "\(indent)- [\(matches(checkedStyle, attrs["style"] ?? "") ? "x" : " ")] "
                } else if let list = lists.last, list.ordered {
                    lists[lists.count - 1].n += 1
                    out += "\(indent)\(list.n + 1). "
                } else {
                    out += "\(indent)- "
                }
            case "en-todo":
                if !closing { out += "\(out.isEmpty || out.hasSuffix("\n") ? "- " : "")[\(attrs["checked"] == "true" ? "x" : " ")] " }
            case "hr": blank(); out += "---\n\n"
            case "en-media": if !closing { out += media(attrs["hash"] ?? "", attrs["type"] ?? "") }
            case "img":
                if !closing, let src = attrs["src"], matches(web, src) { out += "![\(attrs["alt"] ?? "")](\(src))" }
            case "table": newline()
            case "tr": if closing { newline() }
            case "td", "th": if opening, !out.isEmpty, !out.hasSuffix("\n") { out += " | " }
            default: break
            }
        }
        let trimmed = out.components(separatedBy: "\n").map { replace($0, lineEndSpace, "") }.joined(separator: "\n")
        let text = replace(replace(trimmed, extraBlankLines, "\n\n"), outerNewlines, "")
        return text.isEmpty ? "" : text + "\n"
    }

    // MARK: Apple Notes / HTML exports

    struct HtmlNote: Equatable { var title: String; var created: Date?; var updated: Date?; var tags: [String]; var body: String }

    private static let isoDatePattern = regex(#"^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::(\d{2}))?(?:\.\d+)?(Z|[+-]\d{2}:?\d{2})?)?$"#)
    private static let htmlTitleTag = regex(#"<title(?:\s[^>]*)?>([\s\S]*?)</title>"#, .caseInsensitive)
    private static let htmlMetaTag = regex(#"<meta\b((?:[^>"']|"[^"]*"|'[^']*')*)>"#, .caseInsensitive)
    private static let htmlBodyTag = regex(#"<body(?:\s[^>]*)?>([\s\S]*?)</body>"#, .caseInsensitive)
    private static let htmlListPrefix = regex(#"^\s*(?:>\s*)*(?:[-*] (?:\[[ x]\] )?|\d+\. )?$"#)
    private static let checkedWord = regex(#"\bchecked\b"#, .caseInsensitive)
    private static let uncheckedWord = regex(#"\bunchecked\b"#, .caseInsensitive)

    /// An ISO-8601 or ENEX date from an HTML meta tag, always UTC when no offset is given.
    static func htmlDate(_ value: String) -> Date? {
        let s = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if let d = enexDate(s) { return d }
        guard let m = isoDatePattern.firstMatch(in: s, range: whole(s)) else { return nil }
        let g = groups(m, s as NSString)
        let tz = g[7] ?? "Z"
        let normalizedTz: String
        if tz.count == 5, (tz.hasPrefix("+") || tz.hasPrefix("-")) {
            normalizedTz = "\(tz.prefix(3)):\(tz.suffix(2))"
        } else {
            normalizedTz = tz
        }
        let iso = "\(g[1]!)-\(g[2]!)-\(g[3]!)T\(g[4] ?? "00"):\(g[5] ?? "00"):\(g[6] ?? "00")\(normalizedTz)"
        return ISO8601DateFormatter().date(from: iso)
    }

    /// Extracts title, dates, tags, and body HTML from an Apple Notes or generic HTML export.
    static func parseHtmlNote(_ html: String) -> HtmlNote {
        let ns = html as NSString
        let title: String
        if let m = htmlTitleTag.firstMatch(in: html, range: whole(html)) {
            title = replace(decodeEntities(ns.substring(with: m.range(at: 1))), spaces, " ").trimmingCharacters(in: .whitespaces)
        } else {
            title = ""
        }
        var created: Date?
        var updated: Date?
        var tags: [String] = []
        for g in all(htmlMetaTag, html) {
            let attrs = attributes(g[1] ?? "")
            let name = (attrs["name"] ?? attrs["property"] ?? "").lowercased()
            let content = (attrs["content"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if content.isEmpty { continue }
            if name == "created" || name == "creation-date" || name == "date" {
                if created == nil { created = htmlDate(content) }
            } else if name == "modified" || name == "updated" || name == "modification-date" {
                if updated == nil { updated = htmlDate(content) }
            } else if name == "keywords" || name == "tags" {
                for part in content.components(separatedBy: ",") {
                    let tag = part.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !tag.isEmpty, !tags.contains(tag) { tags.append(tag) }
                }
            }
        }
        let body: String
        if let m = htmlBodyTag.firstMatch(in: html, range: whole(html)) {
            body = ns.substring(with: m.range(at: 1))
        } else {
            body = html
        }
        return HtmlNote(title: title, created: created, updated: updated, tags: tags, body: body)
    }

    /// Converts Apple Notes / HTML export markup to Markdown. `media` turns an `<img src>` into Markdown.
    static func htmlToMarkdown(_ html: String, media: (_ src: String, _ alt: String) -> String) -> String {
        struct List { var ordered: Bool; var n: Int }
        var out = ""
        var lists: [List] = []
        var links: [String] = []
        var code = 0
        var hidden = 0
        var quote = 0
        func lineStart() -> Bool {
            let line = out.range(of: "\n", options: .backwards).map { String(out[$0.upperBound...]) } ?? out
            return matches(htmlListPrefix, line)
        }
        func newline() { if !out.isEmpty, !lineStart() { out += "\n" } }
        func blank() { newline(); if !out.isEmpty, !out.hasSuffix("\n\n") { out += "\n" } }
        let source = html.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for g in all(enmlToken, source) {
            let raw = g[0]!
            guard let name = g[1]?.lowercased() else {
                if raw.hasPrefix("<"), raw != "<" { continue }
                if hidden > 0 { continue }
                var text = decodeEntities(raw)
                if code == 0 {
                    text = replace(text, spaces, " ")
                    if (out.isEmpty || out.hasSuffix("\n") || out.hasSuffix(" ")), text.hasPrefix(" ") { text.removeFirst() }
                }
                if quote > 0, !text.isEmpty, (out.isEmpty || out.hasSuffix("\n")) { out += String(repeating: "> ", count: quote) }
                out += text
                continue
            }
            let closing = raw.hasPrefix("</")
            let opening = !closing && !raw.hasSuffix("/>")
            if name == "head" || name == "style" || name == "script" || name == "noscript" {
                if opening { hidden += 1 } else if closing { hidden = max(0, hidden - 1) }
                continue
            }
            if hidden > 0 { continue }
            let rawAttrs = g[2] ?? ""
            let attrs: [String: String] = closing ? [:] : attributes(rawAttrs)
            switch name {
            case "br": out += "\n"
            case "div":
                if closing { newline() } else if opening, code == 0 { newline() }
            case "p": blank()
            case "blockquote":
                if closing { quote = max(0, quote - 1); blank() } else if opening { blank(); quote += 1 }
            case "pre":
                if closing { newline(); out += "```\n\n"; code = max(0, code - 1) } else if opening { blank(); out += "```\n"; code += 1 }
            case "h1", "h2", "h3", "h4", "h5", "h6":
                blank()
                if !closing { out += String(repeating: "#", count: Int(String(name.dropFirst())) ?? 1) + " " }
            case "b", "strong": if code == 0 { out += "**" }
            case "i", "em": if code == 0 { out += "*" }
            case "s", "strike", "del": if code == 0 { out += "~~" }
            case "code": if code == 0 { out += "`" }
            case "a":
                if closing {
                    if let href = links.popLast(), !href.isEmpty { out += "](\(href))" }
                } else if opening {
                    let href = attrs["href"] ?? ""
                    links.append(href)
                    if !href.isEmpty { out += "[" }
                }
            case "ul", "ol":
                if closing {
                    _ = lists.popLast()
                    if lists.isEmpty { blank() } else { newline() }
                } else if opening {
                    newline()
                    lists.append(List(ordered: name == "ol", n: 0))
                }
            case "li":
                if closing { newline(); break }
                if !out.isEmpty, !out.hasSuffix("\n") { out += "\n" }
                let indent = String(repeating: "  ", count: max(0, lists.count - 1))
                let cls = (attrs["class"] ?? "").lowercased()
                if attrs["data-checked"] == "true" || matches(checkedWord, cls) {
                    out += "\(indent)- [x] "
                } else if attrs["data-checked"] == "false" || matches(uncheckedWord, cls) {
                    out += "\(indent)- [ ] "
                } else if let list = lists.last, list.ordered {
                    lists[lists.count - 1].n += 1
                    out += "\(indent)\(list.n + 1). "
                } else {
                    out += "\(indent)- "
                }
            case "input":
                if !closing, (attrs["type"] ?? "").lowercased() == "checkbox" {
                    let checked = attrs["checked"] != nil || matches(checkedWord, rawAttrs)
                    if out.hasSuffix("- ") {
                        out += "[\(checked ? "x" : " ")] "
                    } else {
                        out += "\(out.isEmpty || out.hasSuffix("\n") ? "- " : "")[\(checked ? "x" : " ")] "
                    }
                }
            case "hr": blank(); out += "---\n\n"
            case "img":
                if !closing, let src = attrs["src"], !src.isEmpty { out += media(src, attrs["alt"] ?? "") }
            case "table": newline()
            case "tr": if closing { newline() }
            case "td", "th": if opening, !out.isEmpty, !out.hasSuffix("\n") { out += " | " }
            default: break
            }
        }
        let trimmed = out.components(separatedBy: "\n").map { replace($0, lineEndSpace, "") }.joined(separator: "\n")
        let text = replace(replace(trimmed, extraBlankLines, "\n\n"), outerNewlines, "")
        return text.isEmpty ? "" : text + "\n"
    }
}
