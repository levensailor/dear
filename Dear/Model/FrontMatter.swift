import Foundation

/// YAML front matter: a `---` block that starts the note. It lives in the markdown body, so it syncs as written and every
/// edit here leaves its bytes alone. Mirrors web/src/frontMatter.ts; both check shared/frontmatter-fixtures.json.
enum FrontMatter {
    enum Value: Equatable {
        case text(String)
        case list([String])

        var text: String {
            switch self {
            case .text(let value): value
            case .list(let items): items.joined(separator: ", ")
            }
        }
    }

    struct Property: Equatable {
        var key: String
        var value: Value
    }

    /// Front matter, then the blank lines and heading the title field shows, then everything below. Joined, they are the note.
    struct TitleParts: Equatable {
        var front: String
        var heading: String
        var rest: String
    }

    private static func re(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: options)
    }
    private static let fence = re(#"\A---[ \t]*\r?\n(?:[\s\S]*?\r?\n)?---[ \t]*(?:\r?\n|\z)"#)
    private static let keyLine = re(#"^([^\s#:'"-][^:]*?)[ \t]*:(?:[ \t]+(.*?))?[ \t]*$"#)
    private static let listItem = re(#"^-(?:[ \t]|$)"#)
    private static let headingLine = re(#"^#{1,6}[ \t]"#)
    private static let titleHeading = re(#"^ {0,3}#{1,6}[ \t]+"#)
    private static let tagShape = re(#"^\p{L}[\p{L}\p{N}_/-]*$"#)
    private static let blockScalar = re(#"^[|>][+-]?\d*$"#)
    private static let titleKey = re(#"^title[ \t]*:"#)
    private static let indented = re(#"^[ \t]+\S"#)
    private static let unsafePlain = re(#"^[-?:,\[\]{}#&*!|>'"%@`]|: | #|:$"#)
    private static let reserved = re(#"^(?:true|false|yes|no|on|off|null|~|[-+]?(?:\d[\d_]*)?\.?\d+(?:e[-+]?\d+)?)$"#, [.caseInsensitive])

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }
    private static func trim(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private static func stripCR(_ line: String) -> String { line.hasSuffix("\r") ? String(line.dropLast()) : line }
    /// Split on "\n" by UTF-16 unit, so a "\r\n" pair leaves its "\r" on the line.
    private static func lines(_ text: String) -> [String] { (text as NSString).components(separatedBy: "\n") }

    /// UTF-16 length of the leading `---` block, or 0.
    static func headLength(_ text: NSString) -> Int {
        fence.firstMatch(in: text as String, range: NSRange(location: 0, length: text.length))?.range.length ?? 0
    }

    /// The leading `---` block, fences and final line break included, and everything after it.
    static func split(_ body: String) -> (head: String, rest: String) {
        let ns = body as NSString
        let length = headLength(ns)
        guard length > 0 else { return ("", body) }
        return (ns.substring(to: length), ns.substring(from: length))
    }

    private static let embeddedImage = re(#"^image[ \t]*:[ \t]*["']?data:"#)

    /// The note as a share link publishes it. A photo held in front matter, such as a Wish List item's retailer thumbnail, stays in private iCloud.
    static func shareBody(_ body: String) -> String {
        let (head, rest) = split(body)
        guard !head.isEmpty else { return body }
        return lines(head).filter { !matches(embeddedImage, $0) }.joined(separator: "\n") + rest
    }

    private static func scalar(_ raw: String) -> String {
        let text = trim(raw)
        if text.count >= 2, text.hasPrefix("\""), text.hasSuffix("\"") {
            return unescape(String(text.dropFirst().dropLast()))
        }
        if text.count >= 2, text.hasPrefix("'"), text.hasSuffix("'") {
            return String(text.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        }
        return trim(text.replacingOccurrences(of: #"(?:^|[ \t])#.*$"#, with: "", options: .regularExpression))
    }

    private static func parse(_ raw: String) -> Value {
        let text = trim(raw)
        if text.hasPrefix("["), text.hasSuffix("]") {
            return .list(String(text.dropFirst().dropLast()).components(separatedBy: ",").map(scalar).filter { !$0.isEmpty })
        }
        return .text(scalar(text))
    }

    /// Top-level keys in order. Lists stay lists; folded text, block text, and nested maps become one line for display.
    static func properties(_ head: String) -> [Property] {
        guard !head.isEmpty else { return [] }
        let all = lines(head).map(stripCR)
        var close = all.count - 1
        while close > 0, all[close].replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression) != "---" { close -= 1 }
        var out: [Property] = []
        var i = 1
        while i < close {
            let line = all[i]
            let ns = line as NSString
            guard let m = keyLine.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { i += 1; continue }
            let key = ns.substring(with: m.range(at: 1))
            let raw = m.range(at: 2).location == NSNotFound ? "" : ns.substring(with: m.range(at: 2))
            var nested: [String] = []
            while i + 1 < close {
                let next = all[i + 1]
                guard trim(next).isEmpty || next.hasPrefix(" ") || next.hasPrefix("\t") || (raw.isEmpty && matches(listItem, next)) else { break }
                nested.append(next)
                i += 1
            }
            let block = nested.map(trim).filter { !$0.isEmpty && !$0.hasPrefix("#") }
            let value: Value
            if matches(blockScalar, raw) {
                value = .text(block.joined(separator: raw.hasPrefix("|") ? "\n" : " "))
            } else if !raw.isEmpty {
                value = parse(([raw] + block).joined(separator: " "))
            } else if !block.isEmpty, block.allSatisfy({ matches(listItem, $0) }) {
                value = .list(block.map { scalar(String($0.dropFirst())) }.filter { !$0.isEmpty })
            } else {
                value = .text(block.joined(separator: ", "))
            }
            out.append(Property(key: key, value: value))
            i += 1
        }
        return out
    }

    /// The `title` key, on one line, or "".
    static func title(_ properties: [Property]) -> String {
        guard let found = properties.first(where: { $0.key == "title" }) else { return "" }
        return trim(found.value.text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression))
    }

    /// `tags` (or `tag`) as a list, a comma list, or words. A leading # is dropped and anything that is not a tag is skipped.
    static func tags(_ properties: [Property]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for property in properties where property.key == "tags" || property.key == "tag" {
            let items: [String]
            switch property.value {
            case .list(let list): items = list
            case .text(let text): items = text.contains(",") ? text.components(separatedBy: ",") : text.components(separatedBy: .whitespacesAndNewlines)
            }
            for item in items {
                var tag = trim(item)
                if tag.hasPrefix("#") { tag.removeFirst() }
                if matches(tagShape, tag), seen.insert(tag).inserted { out.append(tag) }
            }
        }
        return out
    }

    /// Properties for the rendered view's strip. The note title already shows in the header, so `title` never repeats here.
    static func strip(_ properties: [Property]) -> (tags: [String], rows: [(key: String, text: String)]) {
        let rows = properties.filter { !["title", "tags", "tag"].contains($0.key) }
            .map { (key: $0.key, text: $0.value.text) }.filter { !$0.text.isEmpty }
        return (tags(properties), rows)
    }

    /// `\"`, `\\`, `\n`, `\r`, and `\t` inside double quotes. Any other backslash stays as written.
    private static func unescape(_ text: String) -> String {
        var out = ""
        var pending = false
        for ch in text {
            if pending {
                pending = false
                switch ch {
                case "n": out.append("\n")
                case "r": out.append("\r")
                case "t": out.append("\t")
                case "\"", "\\": out.append(ch)
                default: out.append("\\"); out.append(ch)
                }
            } else if ch == "\\" {
                pending = true
            } else {
                out.append(ch)
            }
        }
        if pending { out.append("\\") }
        return out
    }

    private static func isControl(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value < 0x20 || scalar.value == 0x7F || scalar.value == 0x2028 || scalar.value == 0x2029
    }

    /// One front matter value on one line. Line breaks and tabs become `\n`, `\r`, and `\t` inside double quotes, and other
    /// control characters are dropped, so a value can never start another key or close the block with `---`.
    /// Matches `yamlString` in web/src/frontMatter.ts.
    static func yamlString(_ text: String) -> String {
        let hasControl = text.unicodeScalars.contains(where: isControl)
        let padded = text != text.trimmingCharacters(in: .whitespaces)
        guard hasControl || padded || matches(unsafePlain, text) || matches(reserved, text) else { return text }
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default: if !isControl(scalar) { out.unicodeScalars.append(scalar) }
            }
        }
        return out + "\""
    }

    /// The block with its `title` line set to `title`.
    private static func withTitle(_ head: String, _ title: String) -> String {
        var all = lines(head)
        guard let index = all.indices.first(where: { $0 > 0 && matches(titleKey, all[$0]) }) else { return head }
        let cr = all[index].hasSuffix("\r") ? "\r" : ""
        var end = index + 1
        while end < all.count, matches(indented, all[end]) { end += 1 }
        all.replaceSubrange(index..<end, with: ["title: \(yamlString(title))\(cr)"])
        return all.joined(separator: "\n")
    }

    /// The first line under the front matter, and the front matter `title` when it names the note instead.
    private static func titleLine(_ body: String) -> (head: String, rest: String, lines: [String], index: Int?, first: String, fromFront: String) {
        let (head, rest) = split(body)
        let all = lines(rest)
        let index = all.firstIndex { !trim($0).isEmpty }
        let first = index.map { trim(all[$0]) } ?? ""
        let fromFront = matches(headingLine, first) ? "" : title(properties(head))
        return (head, rest, all, index, first, fromFront)
    }

    /// A heading under the front matter names the note. Otherwise the front matter `title` does, then the first line.
    static func noteTitle(_ body: String) -> String {
        let line = titleLine(body)
        if !line.fromFront.isEmpty { return line.fromFront }
        let plain = line.first.replacingOccurrences(of: #"^#+\s*"#, with: "", options: .regularExpression)
        return plain.isEmpty ? "Untitled" : plain
    }

    /// Tags written in the front matter.
    static func noteTags(_ body: String) -> [String] {
        let head = split(body).head
        return head.isEmpty ? [] : tags(properties(head))
    }

    /// Puts `title` where the note's title comes from. A heading keeps its level. An empty note becomes a heading.
    static func retitled(_ body: String, _ title: String) -> String {
        let name = trim(title.replacingOccurrences(of: "[\r\n]+", with: " ", options: .regularExpression))
        guard !name.isEmpty else { return body }
        var line = titleLine(body)
        if !line.fromFront.isEmpty { return withTitle(line.head, name) + line.rest }
        guard let index = line.index else { return line.head + "# \(name)\n" }
        let cr = line.lines[index].hasSuffix("\r") ? "\r" : ""
        if let hashes = line.first.range(of: #"^#{1,6}(?=[ \t])"#, options: .regularExpression) {
            line.lines[index] = String(line.first[hashes]) + " " + name + cr
        } else {
            line.lines[index] = name + cr
        }
        return line.head + line.lines.joined(separator: "\n")
    }

    /// The same note retitled "<title> (conflict copy)", wherever its title comes from.
    static func conflictCopyBody(_ body: String) -> String {
        var line = titleLine(body)
        if !line.fromFront.isEmpty { return withTitle(line.head, line.fromFront + " (conflict copy)") + line.rest }
        guard let index = line.index else { return line.head + "# Untitled (conflict copy)\n" }
        let cr = line.lines[index].hasSuffix("\r") ? "\r" : ""
        line.lines[index] = trim(line.lines[index]) + " (conflict copy)" + cr
        return line.head + line.lines.joined(separator: "\n")
    }

    static func titleParts(_ body: String) -> TitleParts {
        let (head, rest) = split(body)
        let all = lines(rest)
        var index = 0
        while index < all.count, trim(all[index]).isEmpty { index += 1 }
        guard index < all.count, matches(titleHeading, stripCR(all[index])) else { return TitleParts(front: head, heading: "", rest: rest) }
        var heading = all[0...index].joined(separator: "\n")
        if index + 1 < all.count { heading += "\n" }
        return TitleParts(front: head, heading: heading, rest: all[(index + 1)...].joined(separator: "\n"))
    }

    /// What the source view edits: the whole note except the title heading. Front matter stays, as written.
    static func sourceText(_ body: String) -> String {
        let parts = titleParts(body)
        return parts.front + parts.rest
    }

    /// The note after a source view edit: the title heading goes back under whatever front matter the edit left.
    static func fromSourceText(_ body: String, _ edited: String) -> String {
        let heading = titleParts(body).heading
        guard !heading.isEmpty else { return edited }
        let (head, rest) = split(edited)
        return head + heading + rest
    }
}
