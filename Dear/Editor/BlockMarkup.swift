import Foundation

/// Converts a note's Markdown into WordPress block markup (the serialized form of Gutenberg's core blocks), for
/// publishing a note as a post. Publishing is one way, so nothing here reads block markup back.
/// Block syntax follows MarkdownHTML. Task items become plain list items, `[[wiki links]]` become their text, inline
/// `#tags` are dropped, and images are left out and counted so the caller can warn. Everything from the note is escaped.
/// `shared/wordpress-fixtures.json` pins the output.
enum BlockMarkup {
    struct Result: Equatable {
        var markup: String
        var skippedImages: Int
    }

    static func convert(_ markdown: String) -> Result {
        let r = Renderer()
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        let blocks = r.blocks(lines[...])
        return Result(markup: blocks.joined(separator: "\n\n"), skippedImages: r.skippedImages)
    }

    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let headingRE = re("^ {0,3}(#{1,6})\\s+(.*?)(?:\\s+#+)?\\s*$")
    private static let ruleRE = re("^ {0,3}([-*_])(?:\\s*\\1){2,}\\s*$")
    private static let listRE = re("^(\\s*)([-*+]|\\d{1,9}[.)])\\s+(.*)$")
    private static let fenceRE = re("^\\s*(```+|~~~+)\\s*([\\w+#.-]*)")
    private static let separatorRE = re("^\\s*\\|?\\s*:?-+:?\\s*(\\|\\s*:?-+:?\\s*)*\\|?\\s*$")

    private enum Kind { case escaped, code, image, wiki, link, url, boldItalic, bold, italic, strike, tag }
    private static let inlineRules: [(Kind, NSRegularExpression)] = [
        (.escaped, re(#"\\([[:punct:]])"#)),
        (.code, re(#"(?<!`)(`+)(?!`)([^\n]+?)(?<!`)\1(?!`)"#)),
        (.image, re(#"!\[((?:\\[^\n]|[^\]\\\n])*)\]\(([^)\n]+)\)"#)),
        (.wiki, WikiLink.regex),
        (.link, re(#"\[((?:\\[^\n]|[^\]\\\n])*)\]\(([^)\n]+)\)"#)),
        (.url, re("\\bhttps?://[^\\s<>()\\[\\]]+[^\\s<>()\\[\\].,;:!?'\"]")),
        (.boldItalic, re(#"\*{3}(?=\S)(.+?)(?<=\S)\*{3}"#)),
        (.bold, re("\\*\\*(?=\\S)(.+?)(?<=\\S)\\*\\*|(?<![\\p{L}\\p{N}])__(?=\\S)(.+?)(?<=\\S)__(?![\\p{L}\\p{N}])")),
        (.strike, re("~~(?=\\S)(.+?)(?<=\\S)~~")),
        (.italic, re("\\*(?=[^\\s*])([^*\\n]+?)(?<=\\S)\\*|(?<![\\p{L}\\p{N}_])_(?=[^\\s_])([^_\\n]+?)(?<=\\S)_(?![\\p{L}\\p{N}_])")),
        (.tag, re("(?<![\\p{L}\\p{N}&#/])#([\\p{L}][\\p{L}\\p{N}_\\-/]*)")),
    ]

    private static func match(_ r: NSRegularExpression, _ s: String) -> [String]? {
        let ns = s as NSString
        guard let m = r.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
    }

    private static func isBlank(_ s: String) -> Bool { s.allSatisfy { $0 == " " || $0 == "\t" } }
    private static func isTableRow(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespaces).hasPrefix("|") }
    private static func isQuote(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespaces).hasPrefix(">") }
    private static func escape(_ s: String) -> String { MarkdownHTML.escape(s) }

    private static func indent(_ s: String) -> Int {
        var n = 0
        for c in s { if c == " " { n += 1 } else if c == "\t" { n += 4 } else { break } }
        return n
    }

    private static func startsBlock(_ lines: ArraySlice<String>, at i: Int) -> Bool {
        let l = lines[i]
        if match(headingRE, l) != nil || match(ruleRE, l) != nil || match(fenceRE, l) != nil || isQuote(l) { return true }
        if match(listRE, l) != nil { return true }
        return isTableRow(l) && i + 1 < lines.endIndex && match(separatorRE, lines[i + 1]) != nil
    }

    private static func block(_ name: String, attributes: String? = nil, _ html: String) -> String {
        let open = attributes.map { "<!-- wp:\(name) \($0) -->" } ?? "<!-- wp:\(name) -->"
        return "\(open)\n\(html)\n<!-- /wp:\(name) -->"
    }

    private struct ListItem { var text: String; var children: [ListNode] }
    private struct ListNode { var ordered: Bool; var start: Int; var items: [ListItem] }
    private struct FlatItem { var indent: Int; var ordered: Bool; var number: Int; var text: String }

    private final class Renderer {
        var skippedImages = 0

        func blocks(_ lines: ArraySlice<String>) -> [String] {
            var out: [String] = []
            var i = lines.startIndex
            while i < lines.endIndex {
                let line = lines[i]
                if isBlank(line) { i += 1; continue }

                if let f = match(fenceRE, line) {
                    let marker = f[1]
                    var code: [String] = []
                    i += 1
                    while i < lines.endIndex, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(marker) { code.append(lines[i]); i += 1 }
                    if i < lines.endIndex { i += 1 }
                    out.append(block("code", "<pre class=\"wp-block-code\"><code>\(escape(code.joined(separator: "\n")))</code></pre>"))
                    continue
                }
                if let h = match(headingRE, line) {
                    i += 1
                    let n = h[1].count
                    let text = inline(h[2])
                    if text.isEmpty { continue }
                    out.append(block("heading", attributes: n == 2 ? nil : "{\"level\":\(n)}", "<h\(n) class=\"wp-block-heading\">\(text)</h\(n)>"))
                    continue
                }
                if match(ruleRE, line) != nil {
                    out.append(block("separator", "<hr class=\"wp-block-separator has-alpha-channel-opacity\"/>"))
                    i += 1; continue
                }
                if isTableRow(line), i + 1 < lines.endIndex, match(separatorRE, lines[i + 1]) != nil {
                    var rows: [String] = [line]
                    let sep = lines[i + 1]
                    i += 2
                    while i < lines.endIndex, isTableRow(lines[i]) { rows.append(lines[i]); i += 1 }
                    out.append(table(header: rows[0], separator: sep, body: rows.dropFirst()))
                    continue
                }
                if isQuote(line) {
                    var inner: [String] = []
                    while i < lines.endIndex, isQuote(lines[i]) {
                        var t = Substring(lines[i].trimmingCharacters(in: .whitespaces).dropFirst())
                        if t.hasPrefix(" ") { t = t.dropFirst() }
                        inner.append(String(t)); i += 1
                    }
                    let content = blocks(inner[...])
                    if !content.isEmpty { out.append(block("quote", "<blockquote class=\"wp-block-quote\">\(content.joined(separator: "\n\n"))</blockquote>")) }
                    continue
                }
                if match(listRE, line) != nil {
                    var flat: [FlatItem] = []
                    i = listItems(lines, from: i, into: &flat)
                    var at = 0
                    for node in tree(flat, &at, minIndent: 0) { out.append(list(node)) }
                    continue
                }
                // Paragraph: line breaks are kept, as typed.
                var para: [String] = []
                while i < lines.endIndex, !isBlank(lines[i]), para.isEmpty || !startsBlock(lines, at: i) {
                    para.append(lines[i]); i += 1
                }
                let shown = para.map(inline).filter { !$0.isEmpty }
                if !shown.isEmpty { out.append(block("paragraph", "<p>\(shown.joined(separator: "<br>"))</p>")) }
            }
            return out
        }

        /// Reads a run of list items. A wrapped line joins the item above with a line break.
        private func listItems(_ lines: ArraySlice<String>, from start: Int, into flat: inout [FlatItem]) -> Int {
            var i = start
            while i < lines.endIndex {
                let line = lines[i]
                guard let m = match(listRE, line) else {
                    if !isBlank(line), indent(line) > 0, !flat.isEmpty {
                        let more = inline(line)
                        let last = flat.count - 1
                        if !more.isEmpty { flat[last].text = flat[last].text.isEmpty ? more : flat[last].text + "<br>" + more }
                        i += 1; continue
                    }
                    break
                }
                let ordered = m[2].first!.isNumber
                var text = m[3]
                let lower = text.lowercased()
                if lower == "[ ]" || lower == "[x]" { text = "" }
                else if lower.hasPrefix("[ ] ") || lower.hasPrefix("[x] ") { text = String(text.dropFirst(4)) }
                flat.append(FlatItem(indent: indent(m[1]), ordered: ordered, number: ordered ? Int(m[2].dropLast()) ?? 1 : 1, text: inline(text)))
                i += 1
            }
            return i
        }

        /// Nests items by indentation. A change between bulleted and numbered at one level starts a new list.
        private func tree(_ flat: [FlatItem], _ i: inout Int, minIndent: Int) -> [ListNode] {
            var lists: [ListNode] = []
            while i < flat.count, flat[i].indent >= minIndent {
                let f = flat[i]
                if lists.last?.ordered != f.ordered { lists.append(ListNode(ordered: f.ordered, start: f.number, items: [])) }
                var item = ListItem(text: f.text, children: [])
                i += 1
                if i < flat.count, flat[i].indent > f.indent { item.children = tree(flat, &i, minIndent: f.indent + 1) }
                lists[lists.count - 1].items.append(item)
            }
            return lists
        }

        private func list(_ node: ListNode) -> String {
            let tag = node.ordered ? "ol" : "ul"
            var attributes: String?
            var startAttribute = ""
            if node.ordered {
                attributes = node.start == 1 ? "{\"ordered\":true}" : "{\"ordered\":true,\"start\":\(node.start)}"
                if node.start != 1 { startAttribute = " start=\"\(node.start)\"" }
            }
            let items = node.items.map { item in
                block("list-item", "<li>\(item.text)\(item.children.map(list).joined())</li>")
            }
            return block("list", attributes: attributes, "<\(tag)\(startAttribute) class=\"wp-block-list\">\(items.joined(separator: "\n\n"))</\(tag)>")
        }

        private func cells(_ row: String) -> [String] {
            var s = row.trimmingCharacters(in: .whitespaces)
            if s.hasPrefix("|") { s.removeFirst() }
            if s.hasSuffix("|") && !s.hasSuffix("\\|") { s.removeLast() }
            var result: [String] = [], cur = "", escaped = false
            for c in s {
                if escaped { cur.append(c); escaped = false; continue }
                if c == "\\" { escaped = true; cur.append(c); continue }
                if c == "|" { result.append(cur.trimmingCharacters(in: .whitespaces)); cur = ""; continue }
                cur.append(c)
            }
            result.append(cur.trimmingCharacters(in: .whitespaces))
            return result.map { $0.replacingOccurrences(of: "\\|", with: "|") }
        }

        private func table(header: String, separator: String, body: ArraySlice<String>) -> String {
            let aligns = cells(separator).map { c -> String in
                switch (c.hasPrefix(":"), c.hasSuffix(":")) {
                case (true, true): " class=\"has-text-align-center\" data-align=\"center\""
                case (false, true): " class=\"has-text-align-right\" data-align=\"right\""
                case (true, false): " class=\"has-text-align-left\" data-align=\"left\""
                default: ""
                }
            }
            func row(_ r: String, _ tag: String) -> String {
                let cs = cells(r)
                return "<tr>" + cs.indices.map { "<\(tag)\($0 < aligns.count ? aligns[$0] : "")>\(inline(cs[$0]))</\(tag)>" }.joined() + "</tr>"
            }
            let html = "<figure class=\"wp-block-table\"><table class=\"has-fixed-layout\"><thead>" + row(header, "th")
                + "</thead><tbody>" + body.map { row($0, "td") }.joined() + "</tbody></table></figure>"
            return block("table", attributes: "{\"hasFixedLayout\":true}", html)
        }

        // MARK: Inline

        func inline(_ text: String) -> String {
            let ns = text as NSString
            var out = "", pos = 0
            while pos < ns.length {
                // The match that starts first wins; on a tie, the earlier rule.
                var best: (Kind, NSTextCheckingResult)?
                for (kind, r) in inlineRules {
                    guard let m = r.firstMatch(in: text, range: NSRange(location: pos, length: ns.length - pos)) else { continue }
                    if best == nil || m.range.location < best!.1.range.location { best = (kind, m) }
                }
                guard let (kind, m) = best else { break }
                out += escape(ns.substring(with: NSRange(location: pos, length: m.range.location - pos)))
                if kind == .tag || kind == .image {
                    // Dropped, along with the space before it, so no double space is left behind.
                    if out.hasSuffix(" ") { out.removeLast() }
                    if kind == .image { skippedImages += 1 }
                } else {
                    out += render(kind, m, ns)
                }
                pos = NSMaxRange(m.range)
            }
            if pos < ns.length { out += escape(ns.substring(from: pos)) }
            return out.trimmingCharacters(in: .whitespaces)
        }

        private func group(_ m: NSTextCheckingResult, _ ns: NSString, _ i: Int) -> String? {
            i < m.numberOfRanges && m.range(at: i).location != NSNotFound ? ns.substring(with: m.range(at: i)) : nil
        }

        private func unescapeLabel(_ text: String) -> String {
            text.replacingOccurrences(of: #"\\([\[\]\\])"#, with: "$1", options: .regularExpression)
        }

        private func render(_ kind: Kind, _ m: NSTextCheckingResult, _ ns: NSString) -> String {
            let whole = ns.substring(with: m.range)
            switch kind {
            case .escaped:
                return escape(String(whole.dropFirst()))
            case .code:
                var code = group(m, ns, 2) ?? ""
                if code.hasPrefix(" "), code.hasSuffix(" "), !isBlank(code) { code = String(code.dropFirst().dropLast()) }
                return "<code>\(escape(code))</code>"
            case .image, .tag:
                return ""
            case .wiki:
                let title = (group(m, ns, 1) ?? "").trimmingCharacters(in: .whitespaces)
                let shown = group(m, ns, 2).map { unescapeLabel($0.trimmingCharacters(in: .whitespaces)) }.flatMap { $0.isEmpty ? nil : $0 } ?? title
                return escape(shown)
            case .link:
                let label = inline(group(m, ns, 1) ?? "")
                switch LinkTarget.destination(group(m, ns, 2) ?? "") {
                case .url(let u): return "<a href=\"\(escape(u.absoluteString))\">\(label)</a>"
                case .file, .wiki: return label
                }
            case .url:
                guard let u = URL(string: whole) else { return escape(whole) }
                return "<a href=\"\(escape(u.absoluteString))\">\(escape(whole))</a>"
            case .boldItalic:
                return "<strong><em>\(inline(group(m, ns, 1) ?? ""))</em></strong>"
            case .bold:
                return "<strong>\(inline(group(m, ns, 1) ?? group(m, ns, 2) ?? ""))</strong>"
            case .italic:
                return "<em>\(inline(group(m, ns, 1) ?? group(m, ns, 2) ?? ""))</em>"
            case .strike:
                return "<s>\(inline(group(m, ns, 1) ?? ""))</s>"
            }
        }
    }
}
