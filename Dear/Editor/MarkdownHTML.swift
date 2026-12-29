import Foundation

/// Renders a note's markdown as HTML. Everything from the note is escaped; links are kept only
/// for web and mail addresses, `[[wiki links]]` (as `dear-note:`) and attachments (as `dear-asset:`).
/// Pictures on the web are not loaded, so opening a note never contacts a server.
enum MarkdownHTML {
    static let noteScheme = "dear-note"
    static let assetScheme = "dear-asset"

    static func fragment(_ markdown: String) -> String {
        var html = ""
        renderBlocks(markdown.components(separatedBy: "\n")[...], into: &html)
        return html
    }

    static func editableBody(_ markdown: String) -> (html: String, trailing: String, titlePrefix: String) {
        let split = Note.titleHeadingSplit(markdown)
        let lines = split.rest.components(separatedBy: "\n")
        var out = ""
        var end = 0
        renderBlocks(lines[...], into: &out, interactive: true) { range, html in
            let before = lines[end..<range.lowerBound].joined(separator: "\n")
                + (range.lowerBound > end ? "\n" : "") + (end > 0 ? "\n" : "")
            let source = lines[range].joined(separator: "\n")
            let attributes = " data-block=\"\(range.lowerBound)\" data-before=\"\(attr(before))\" data-source=\"\(attr(source))\""
            let tagEnd = html.firstIndex { $0 == " " || $0 == ">" }!
            end = range.upperBound
            return html[..<tagEnd] + attributes + html[tagEnd...].dropLast()
        }
        let trailing = lines[end...].joined(separator: "\n")
        return (out, end > 0 && end < lines.count ? "\n" + trailing : trailing, split.prefix)
    }

    /// Front matter as one compact line above the editable document. The block itself rides in the title prefix, so it is saved exactly as written.
    static func propertyStrip(_ markdown: String) -> String {
        let head = FrontMatter.split(markdown).head
        guard !head.isEmpty else { return "" }
        let strip = FrontMatter.strip(FrontMatter.properties(head))
        guard !strip.tags.isEmpty || !strip.rows.isEmpty else { return "" }
        let rows = strip.rows.map { "<span class=\"front-matter-row\"><span class=\"front-matter-key\">\(escape($0.key))</span> \(escape($0.text))</span>" }
        let tags = strip.tags.map { "<span class=\"front-matter-tag\">#\(escape($0))</span>" }
        return "<div class=\"front-matter\" aria-label=\"Front matter\">" + (rows + tags).joined() + "</div>"
    }

    // MARK: Blocks

    private static func re(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression { try! NSRegularExpression(pattern: p, options: o) }
    private static let headingRE = re("^ {0,3}(#{1,6})\\s+(.*?)(?:\\s+#+)?\\s*$")
    private static let ruleRE = re("^ {0,3}([-*_])(?:\\s*\\1){2,}\\s*$")
    private static let listRE = re("^(\\s*)([-*+]|\\d{1,9}[.)])\\s+(.*)$")
    private static let fenceRE = re("^\\s*(```+|~~~+)\\s*([\\w+#.-]*)")
    /// Display math, as remark reads it: `$$` (or more) on its own line, closed by at least as many.
    private static let mathOpenRE = re("^( {0,3})(\\$\\$+)[^$]*$")
    private static let mathCloseRE = re("^ {0,3}(\\$\\$+)[ \\t]*$")
    private static let separatorRE = re("^\\s*\\|?\\s*:?-+:?\\s*(\\|\\s*:?-+:?\\s*)*\\|?\\s*$")

    private static func match(_ r: NSRegularExpression, _ s: String) -> [String]? {
        let ns = s as NSString
        guard let m = r.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
    }

    private static func isBlank(_ s: String) -> Bool { s.allSatisfy { $0 == " " || $0 == "\t" } }
    private static func isTableRow(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespaces).hasPrefix("|") }
    private static func isQuote(_ s: String) -> Bool { s.trimmingCharacters(in: .whitespaces).hasPrefix(">") }

    /// True if a line begins a block other than a paragraph (so a paragraph stops before it).
    private static func startsBlock(_ lines: ArraySlice<String>, at i: Int) -> Bool {
        let l = lines[i]
        if match(headingRE, l) != nil || match(ruleRE, l) != nil || match(fenceRE, l) != nil || match(mathOpenRE, l) != nil || isQuote(l) { return true }
        if match(listRE, l) != nil { return true }
        return isTableRow(l) && i + 1 < lines.endIndex && match(separatorRE, lines[i + 1]) != nil
    }

    private static func renderBlocks(_ lines: ArraySlice<String>, into result: inout String, interactive: Bool = false,
                                     wrap: ((Range<Int>, String) -> String)? = nil) {
        var i = lines.startIndex
        while i < lines.endIndex {
            let line = lines[i]
            if isBlank(line) { i += 1; continue }
            let start = i
            var out = ""
            defer { result += wrap?(start..<i, out) ?? out }

            if let f = match(fenceRE, line) {
                let marker = f[1]
                var code: [String] = []
                i += 1
                while i < lines.endIndex, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix(marker) { code.append(lines[i]); i += 1 }
                if i < lines.endIndex { i += 1 }
                let body = code.joined(separator: "\n"), source = lines[start..<i].joined(separator: "\n")
                if f[2] == "math" { out += mathBlock(body, source: source); continue }
                if f[2] == "mermaid" { out += diagram(body, source: source); continue }
                let lang = f[2].isEmpty ? "" : " class=\"language-\(attr(f[2]))\""
                out += "<pre><code\(lang)>\(escape(body))</code></pre>\n"
                continue
            }
            if let f = match(mathOpenRE, line) {
                let indent = f[1].count, size = f[2].count
                var tex: [String] = []
                i += 1
                while i < lines.endIndex {
                    if let close = match(mathCloseRE, lines[i]), close[1].count >= size { break }
                    var content = Substring(lines[i])
                    for _ in 0..<indent where content.hasPrefix(" ") { content = content.dropFirst() }
                    tex.append(String(content)); i += 1
                }
                if i < lines.endIndex { i += 1 }
                out += mathBlock(tex.joined(separator: "\n"), source: lines[start..<i].joined(separator: "\n"))
                continue
            }
            if let h = match(headingRE, line) {
                let n = h[1].count
                out += "<h\(n)>\(inline(h[2]))</h\(n)>\n"
                i += 1; continue
            }
            if match(ruleRE, line) != nil { out += "<hr>\n"; i += 1; continue }
            if isTableRow(line), i + 1 < lines.endIndex, match(separatorRE, lines[i + 1]) != nil {
                var rows: [String] = [line]
                let sep = lines[i + 1]
                i += 2
                while i < lines.endIndex, isTableRow(lines[i]) { rows.append(lines[i]); i += 1 }
                out += table(header: rows[0], separator: sep, body: rows.dropFirst())
                continue
            }
            if isQuote(line) {
                var inner: [String] = []
                while i < lines.endIndex, isQuote(lines[i]) {
                    var t = Substring(lines[i].trimmingCharacters(in: .whitespaces).dropFirst())
                    if t.hasPrefix(" ") { t = t.dropFirst() }
                    inner.append(String(t)); i += 1
                }
                out += "<blockquote>\n"
                renderBlocks(inner[...], into: &out, interactive: interactive)
                out += "</blockquote>\n"
                continue
            }
            if match(listRE, line) != nil {
                i = list(lines, from: i, into: &out, interactive: interactive)
                continue
            }
            // Paragraph: line breaks are kept, as typed.
            var para: [String] = []
            while i < lines.endIndex, !isBlank(lines[i]), para.isEmpty || !startsBlock(lines, at: i) {
                para.append(lines[i].trimmingCharacters(in: .whitespaces)); i += 1
            }
            out += "<p>\(para.map(inline).joined(separator: "<br>"))</p>\n"
        }
    }

    // Math and diagrams are drawn by shared/render/render.js. Until then (and in exports) the source shows.
    // data-markdown keeps the block as typed, so the rendered editor writes it back unchanged.
    private static func mathBlock(_ tex: String, source: String) -> String {
        "<div class=\"dear-math dear-math-display\" contenteditable=\"false\" data-tex=\"\(attr(tex))\" data-markdown=\"\(attr(source))\">\(escape(tex))</div>\n"
    }

    private static func diagram(_ code: String, source: String) -> String {
        "<div class=\"dear-diagram\" contenteditable=\"false\" data-diagram=\"\(attr(code))\" data-markdown=\"\(attr(source))\"><pre><code>\(escape(code))</code></pre></div>\n"
    }

    private static func indent(_ s: String) -> Int {
        var n = 0
        for c in s { if c == " " { n += 1 } else if c == "\t" { n += 4 } else { break } }
        return n
    }

    /// A run of list items, nested by indentation. Returns the index after the list.
    private static func list(_ lines: ArraySlice<String>, from start: Int, into out: inout String, interactive: Bool) -> Int {
        var stack: [(indent: Int, tag: String)] = []
        var i = start
        func close(to count: Int) {
            while stack.count > count { out += "</li></\(stack.removeLast().tag)>\n" }
        }
        while i < lines.endIndex {
            let line = lines[i]
            guard let m = match(listRE, line) else {
                // A wrapped line of the item above.
                if !isBlank(line), indent(line) > 0, !stack.isEmpty { out += "<br>" + inline(line.trimmingCharacters(in: .whitespaces)); i += 1; continue }
                break
            }
            let ind = indent(m[1])
            let tag = m[2].first!.isNumber ? "ol" : "ul"
            if stack.isEmpty {
                let n = tag == "ol" ? Int(m[2].dropLast()) ?? 1 : 1
                out += n == 1 ? "<\(tag)>\n" : "<\(tag) start=\"\(n)\">\n"
                stack.append((ind, tag))
            } else {
                // Back out of deeper lists; the item then belongs to the list it lines up with.
                while stack.count > 1, ind < stack[stack.count - 1].indent { close(to: stack.count - 1) }
                let top = stack[stack.count - 1]
                if ind > top.indent {
                    out += "\n<\(tag)>\n"
                    stack.append((ind, tag))
                } else if top.tag != tag {
                    close(to: stack.count - 1)
                    out += "<\(tag)>\n"
                    stack.append((ind, tag))
                } else {
                    out += "</li>\n"
                }
            }
            var text = m[3]
            var cls = ""
            if text.hasPrefix("[ ] ") || text == "[ ]" {
                text = String(text.dropFirst(3)); cls = " class=\"task\""
                text = "<input type=\"checkbox\"\(interactive ? " contenteditable=\"false\"" : " disabled")> <span>" + inline(text.trimmingCharacters(in: .whitespaces)) + "</span>"
            } else if text.lowercased().hasPrefix("[x] ") || text.lowercased() == "[x]" {
                text = String(text.dropFirst(3)); cls = " class=\"task done\""
                text = "<input type=\"checkbox\" checked\(interactive ? " contenteditable=\"false\"" : " disabled")> <span>" + inline(text.trimmingCharacters(in: .whitespaces)) + "</span>"
            } else {
                text = inline(text)
            }
            out += "<li\(cls)>\(text)"
            i += 1
        }
        close(to: 0)
        return i
    }

    private static func cells(_ row: String) -> [String] {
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

    private static func table(header: String, separator: String, body: ArraySlice<String>) -> String {
        let aligns = cells(separator).map { c -> String in
            switch (c.hasPrefix(":"), c.hasSuffix(":")) {
            case (true, true): " style=\"text-align:center\""
            case (false, true): " style=\"text-align:right\""
            case (true, false): " style=\"text-align:left\""
            default: ""
            }
        }
        func row(_ r: String, _ tag: String) -> String {
            let cs = cells(r)
            return "<tr>" + cs.indices.map { "<\(tag)\($0 < aligns.count ? aligns[$0] : "")>\(inline(cs[$0]))</\(tag)>" }.joined() + "</tr>\n"
        }
        return "<table>\n<thead>\n" + row(header, "th") + "</thead>\n<tbody>\n" + body.map { row($0, "td") }.joined() + "</tbody>\n</table>\n"
    }

    // MARK: Inline

    private enum Kind { case escaped, code, math, image, wiki, link, url, boldItalic, bold, italic, strike, tag }
    private static let inlineRules: [(Kind, NSRegularExpression)] = [
        (.escaped, re(#"\\([[:punct:]])"#)),
        (.code, re(#"(?<!`)(`+)(?!`)([^\n]+?)(?<!`)\1(?!`)"#)),
        // Pandoc's dollar rules, as on the web: `$` or `$$` then a non-space; the same run closes after a
        // non-space and before anything but a digit. So "$5 and $10" stays text.
        (.math, re(#"(?<![\\$])(\$\$?)(?!\$)(?=\S)([^\n]*?[^\s$])\1(?![$0-9])"#)),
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

    static func inline(_ text: String) -> String {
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
            out += render(kind, m, ns)
            pos = NSMaxRange(m.range)
        }
        if pos < ns.length { out += escape(ns.substring(from: pos)) }
        return out
    }

    private static func group(_ m: NSTextCheckingResult, _ ns: NSString, _ i: Int) -> String? {
        i < m.numberOfRanges && m.range(at: i).location != NSNotFound ? ns.substring(with: m.range(at: i)) : nil
    }

    private static func unescapeLabel(_ text: String) -> String {
        text.replacingOccurrences(of: #"\\([\[\]\\])"#, with: "$1", options: .regularExpression)
    }

    private static func render(_ kind: Kind, _ m: NSTextCheckingResult, _ ns: NSString) -> String {
        let whole = ns.substring(with: m.range)
        switch kind {
        case .escaped:
            return escape(String(whole.dropFirst()))
        case .code:
            var code = group(m, ns, 2) ?? ""
            if code.hasPrefix(" "), code.hasSuffix(" "), !isBlank(code) { code = String(code.dropFirst().dropLast()) }
            return "<code>\(escape(code))</code>"
        case .math:
            return "<span class=\"dear-math\" contenteditable=\"false\" data-tex=\"\(attr(group(m, ns, 2) ?? ""))\" data-markdown=\"\(attr(whole))\">\(escape(whole))</span>"
        case .image:
            let alt = unescapeLabel(group(m, ns, 1) ?? "")
            let raw = group(m, ns, 2) ?? ""
            let image = ImageLayout.split(raw)
            if image.src.hasPrefix("data:image/") {
                return ImageLayout.html(alt: alt, destination: image.src, asset: image.src, box: image.box)
            }
            switch LinkTarget.destination(image.src) {
            case .file(let path):
                return ImageLayout.html(alt: alt, destination: image.src, asset: assetURL(path), box: image.box)
            case .url(let u):
                // Not loaded: a link instead, so the editor never fetches images from the web.
                return "<a href=\"\(attr(u.absoluteString))\" class=\"remote-image\" data-destination=\"\(attr(image.src))\" data-alt=\"\(attr(alt))\">\(escape(alt.isEmpty ? u.absoluteString : alt))</a>"
            case .wiki:
                return escape(whole)
            }
        case .wiki:
            let title = (group(m, ns, 1) ?? "").trimmingCharacters(in: .whitespaces)
            let shown = group(m, ns, 2).map { unescapeLabel($0.trimmingCharacters(in: .whitespaces)) }.flatMap { $0.isEmpty ? nil : $0 } ?? title
            return "<a href=\"\(attr(noteURL(title)))\" class=\"wiki\" data-destination=\"\(attr(title))\">\(escape(shown))</a>"
        case .link:
            let label = inline(group(m, ns, 1) ?? ""), dest = group(m, ns, 2) ?? ""
            switch LinkTarget.destination(dest) {
            case .url(let u): return "<a href=\"\(attr(u.absoluteString))\" data-destination=\"\(attr(dest))\">\(label)</a>"
            case .file(let path): return "<a href=\"\(attr(assetURL(path)))\" data-destination=\"\(attr(dest))\">\(label)</a>"
            case .wiki: return escape(whole)
            }
        case .url:
            guard let u = URL(string: whole) else { return escape(whole) }
            return "<a href=\"\(attr(u.absoluteString))\" data-destination=\"\(attr(whole))\" data-autolink>\(escape(whole))</a>"
        case .boldItalic:
            return "<strong><em>\(inline(group(m, ns, 1) ?? ""))</em></strong>"
        case .bold:
            return "<strong>\(inline(group(m, ns, 1) ?? group(m, ns, 2) ?? ""))</strong>"
        case .italic:
            return "<em>\(inline(group(m, ns, 1) ?? group(m, ns, 2) ?? ""))</em>"
        case .strike:
            return "<del>\(inline(group(m, ns, 1) ?? ""))</del>"
        case .tag:
            return "<span class=\"tag\">\(escape(whole))</span>"
        }
    }

    private static var pathAllowed: CharacterSet {
        var s = CharacterSet.urlPathAllowed
        s.remove(charactersIn: "/?#()")
        return s
    }

    /// `dear-asset:///<file name>`: attachments are matched by file name, as in the editor.
    static func assetURL(_ path: String) -> String {
        let name = (path as NSString).lastPathComponent
        return "\(assetScheme):///" + (name.addingPercentEncoding(withAllowedCharacters: pathAllowed) ?? "")
    }

    static func noteURL(_ title: String) -> String {
        "\(noteScheme):" + (title.addingPercentEncoding(withAllowedCharacters: pathAllowed) ?? "")
    }

    /// The link a rendered-editor click asks for, or nil for anything else.
    static func target(of url: URL) -> LinkTarget? {
        switch url.scheme?.lowercased() {
        case "http", "https", "mailto": return .url(url)
        case noteScheme:
            let raw = url.absoluteString.dropFirst(noteScheme.count + 1)
            return .wiki(String(raw).removingPercentEncoding ?? String(raw))
        case assetScheme:
            return .file(url.lastPathComponent)
        default: return nil
        }
    }

    static func escape(_ s: String) -> String {
        var r = ""
        r.reserveCapacity(s.utf8.count)
        for c in s.unicodeScalars {
            switch c {
            case "&": r += "&amp;"
            case "<": r += "&lt;"
            case ">": r += "&gt;"
            case "\"": r += "&quot;"
            case "'": r += "&#39;"
            default: r.unicodeScalars.append(c)
            }
        }
        return r
    }

    static func attr(_ s: String) -> String { escape(s) }
}

/// A pasted picture's size and position, stored as the image title: `![](src "width x y")`.
enum ImageLayout {
    struct Box: Equatable { var width: Int; var x: Int; var y: Int }

    static func split(_ raw: String) -> (src: String, box: Box?) {
        guard raw.hasSuffix("\""), let mark = raw.range(of: " \"", options: .backwards) else { return (raw, nil) }
        let src = String(raw[..<mark.lowerBound])
        let parts = raw[mark.upperBound...].dropLast().split(separator: " ")
        guard parts.count == 3, let width = Int(parts[0]), let x = Int(parts[1]), let y = Int(parts[2]),
              (48...4000).contains(width), (0...8000).contains(x), (0...8000).contains(y), !src.isEmpty else { return (raw, nil) }
        return (src, Box(width: width, x: x, y: y))
    }

    static func html(alt: String, destination: String, asset: String, box: Box?) -> String {
        let placed = box == nil ? "" : " placed"
        let style = box.map { " style=\"width:\($0.width)px;left:\($0.x)px;top:\($0.y)px\"" } ?? ""
        let width = box.map { String($0.width) } ?? ""
        let x = box.map { String($0.x) } ?? ""
        let y = box.map { String($0.y) } ?? ""
        return "<span class=\"canvas-image\(placed)\" contenteditable=\"false\" data-destination=\"\(MarkdownHTML.attr(destination))\" data-alt=\"\(MarkdownHTML.attr(alt))\" data-width=\"\(width)\" data-x=\"\(x)\" data-y=\"\(y)\"\(style)><img src=\"\(MarkdownHTML.attr(asset))\" alt=\"\(MarkdownHTML.attr(alt))\" draggable=\"false\"><i class=\"canvas-resize\" aria-label=\"Resize image\"></i></span>"
    }
}
