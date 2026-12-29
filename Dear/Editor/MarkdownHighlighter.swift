import SwiftUI

struct EditorStyle: Equatable {
    var theme: Theme
    var fontName: String
    var fontSize: Double
    var lineSpacing: Double

    var accentInk: PlatformColor {
        PlatformColor(hex: CodeThemePalette.adjustForContrast(fg: theme.accent, bg: theme.background, isDark: theme.isDark))
    }

    var baseFont: PlatformFont {
        let size = CGFloat(fontSize)
        switch fontName {
        case "System", "": return .systemFont(ofSize: size)
        case "Mono": return .monospacedSystemFont(ofSize: size - 1, weight: .regular)
        case "Serif":
            let base = PlatformFont.systemFont(ofSize: size)
            #if canImport(AppKit)
            if let d = base.fontDescriptor.withDesign(.serif), let f = NSFont(descriptor: d, size: size) { return f }
            #else
            if let d = base.fontDescriptor.withDesign(.serif) { return UIFont(descriptor: d, size: size) }
            #endif
            return base
        default: return PlatformFont(name: fontName, size: size) ?? .systemFont(ofSize: size)
        }
    }
}

extension PlatformFont {
    func adding(bold: Bool = false, italic: Bool = false) -> PlatformFont {
        #if canImport(AppKit)
        var t = fontDescriptor.symbolicTraits
        if bold { t.insert(.bold) }
        if italic { t.insert(.italic) }
        return NSFont(descriptor: fontDescriptor.withSymbolicTraits(t), size: pointSize) ?? self
        #else
        var t = fontDescriptor.symbolicTraits
        if bold { t.insert(.traitBold) }
        if italic { t.insert(.traitItalic) }
        return fontDescriptor.withSymbolicTraits(t).map { UIFont(descriptor: $0, size: pointSize) } ?? self
        #endif
    }

    func sized(_ s: CGFloat) -> PlatformFont {
        #if canImport(AppKit)
        return NSFont(descriptor: fontDescriptor, size: s) ?? self
        #else
        return withSize(s)
        #endif
    }
}

enum MarkdownHighlighter {
    private static func re(_ p: String, _ o: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p, options: o)
    }
    private static let heading = re("^(#{1,6})[ \\t]+")
    private static let hr = re("^\\s*(---+|\\*\\*\\*+|___+)\\s*$")
    private static let todo = re("^(\\s*[-*+]\\s)(\\[[ xX]\\])(\\s)")
    private static let listMarker = re("^\\s*([-*+]|\\d+[.)])\\s")
    private static let bold = re("(\\*\\*|__)(?=\\S)(.+?)(?<=\\S)\\1")
    private static let italicStar = re("(?<![\\*\\w])\\*(?=\\S)([^*\\n]+?)(?<=\\S)\\*(?![\\*\\w])")
    private static let italicUnder = re("(?<![_\\w])_(?=\\S)([^_\\n]+?)(?<=\\S)_(?![_\\w])")
    private static let strike = re("~~[^~\\n]+~~")
    private static let inlineCode = re("`[^`\\n]+`")
    private static let mdLink = re("!?\\[([^\\]\\n]*)\\]\\(([^)\\n]+)\\)")
    private static let tableSeparator = re("^\\s*\\|?\\s*:?-+:?\\s*(\\|\\s*:?-+:?\\s*)*\\|?\\s*$")
    private static let url = re("https?://[^\\s)>\\]]+")
    private static let tag = re("(?<![\\w#&/])#[\\p{L}][\\p{L}\\p{N}_\\-/]*")

    /// Number of code-fence lines (``` or ~~~ after optional indentation) that start before `limit`.
    static func fenceLines(in ns: NSString, before limit: Int? = nil) -> Int {
        let end = min(limit ?? ns.length, ns.length)
        var starts = Set<Int>()
        for marker in ["```", "~~~"] {
            var searchFrom = 0
            while searchFrom < end {
                let r = ns.range(of: marker, options: [.literal], range: NSRange(location: searchFrom, length: ns.length - searchFrom))
                if r.location == NSNotFound { break }
                let lineStart = ns.lineRange(for: NSRange(location: r.location, length: 0)).location
                if lineStart >= end { break }
                let lead = ns.substring(with: NSRange(location: lineStart, length: r.location - lineStart))
                if lead.allSatisfy({ $0 == " " || $0 == "\t" }) { starts.insert(lineStart) }
                searchFrom = NSMaxRange(r)
            }
        }
        return starts.count
    }

    /// Styles `range` (expanded to whole lines), or the whole text when `range` is nil.
    /// A keystroke restyles only the edited lines; callers pass nil when a code fence changed.
    static func apply(to storage: NSTextStorage, style: EditorStyle, range: NSRange? = nil) {
        let t = style.theme
        let base = style.baseFont
        let mono = PlatformFont.monospacedSystemFont(ofSize: base.pointSize - 1, weight: .regular)
        let text = PlatformColor(hex: t.text), dim = PlatformColor(hex: t.secondary)
        let accent = style.accentInk, headingC = PlatformColor(hex: t.heading)
        let codeC = PlatformColor(hex: t.code), codeBG = PlatformColor(hex: t.codeBackground)
        let quoteC = PlatformColor(hex: t.quote), linkC = PlatformColor(hex: t.link), tagC = PlatformColor(hex: t.tag)
        let scale: [CGFloat] = [1.65, 1.4, 1.2, 1.1, 1.05, 1.0]
        let headingFonts = scale.map { base.sized(base.pointSize * $0).adding(bold: true) }

        let para = NSMutableParagraphStyle()
        para.lineSpacing = CGFloat(style.lineSpacing)
        // One bridge for the whole pass (reading `storage.string` per regex call copies the text each time).
        let str = storage.string
        let ns = str as NSString
        let full = NSRange(location: 0, length: ns.length)
        let frontEnd = FrontMatter.headLength(ns)
        // Finding the code blocks reads every line of the note, so it happens once per pass, and only when there is a fence.
        let blocks = fenceLines(in: ns) == 0 ? [] : CodeBlocks.parse(str)
        var target: NSRange = range.map { r in
            let clamped = NSRange(location: min(r.location, ns.length), length: min(r.length, ns.length - min(r.location, ns.length)))
            return expandToCodeBlocks(blocks, expandToTables(ns, ns.lineRange(for: clamped)))
        } ?? full
        if target.location < frontEnd { target = NSUnionRange(target, NSRange(location: 0, length: frontEnd)) }
        guard target.length > 0 || target.location == 0 else { return }

        storage.beginEditing()
        storage.setAttributes([.font: base, .foregroundColor: text, .paragraphStyle: para], range: target)

        var inFence = target.location == 0 ? false : fenceLines(in: ns, before: target.location) % 2 == 1
        ns.enumerateSubstrings(in: target, options: [.byLines, .substringNotRequired]) { _, line, _, _ in
            guard line.length > 0 else { return }
            if line.location < frontEnd {
                storage.addAttributes([.font: mono, .foregroundColor: dim], range: line)
                return
            }
            let s = ns.substring(with: line)
            let u = s.utf8
            let firstNonSpace: UInt8 = u.first { $0 != 32 && $0 != 9 } ?? 0
            if firstNonSpace == UInt8(ascii: "`") || firstNonSpace == UInt8(ascii: "~") {
                let trimmed = s.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                    inFence.toggle()
                    storage.addAttributes([.font: mono, .foregroundColor: codeC, .backgroundColor: codeBG], range: line)
                    return
                }
            }
            if inFence {
                storage.addAttributes([.font: mono, .foregroundColor: codeC, .backgroundColor: codeBG], range: line)
                return
            }
            let local = NSRange(location: 0, length: line.length)
            switch firstNonSpace {
            case UInt8(ascii: "#"):
                if let m = heading.firstMatch(in: s, range: local) {
                    let level = m.range(at: 1).length
                    storage.addAttributes([.font: headingFonts[level - 1], .foregroundColor: headingC], range: line)
                    storage.addAttribute(.foregroundColor, value: dim, range: NSRange(location: line.location, length: m.range.length))
                }
            case UInt8(ascii: ">"):
                storage.addAttribute(.foregroundColor, value: quoteC, range: line)
            case UInt8(ascii: "-"), UInt8(ascii: "*"), UInt8(ascii: "_"), UInt8(ascii: "+"), UInt8(ascii: "0")...UInt8(ascii: "9"):
                if hr.firstMatch(in: s, range: local) != nil {
                    storage.addAttribute(.foregroundColor, value: dim, range: line)
                    return
                } else if let m = todo.firstMatch(in: s, range: local) {
                    let box = m.range(at: 2)
                    let done = (s as NSString).substring(with: box).lowercased().contains("x")
                    storage.addAttribute(.foregroundColor, value: accent, range: NSRange(location: line.location + m.range(at: 1).location, length: m.range(at: 1).length + box.length))
                    storage.addAttribute(.dearTask, value: done, range: NSRange(location: line.location + box.location, length: box.length))
                    if done {
                        let restStart = line.location + m.range.length
                        let rest = NSRange(location: restStart, length: max(0, NSMaxRange(line) - restStart))
                        storage.addAttributes([.foregroundColor: dim, .strikethroughStyle: NSUnderlineStyle.single.rawValue], range: rest)
                    }
                } else if let m = listMarker.firstMatch(in: s, range: local) {
                    storage.addAttribute(.foregroundColor, value: accent, range: NSRange(location: line.location + m.range(at: 1).location, length: m.range(at: 1).length))
                }
            default:
                break
            }

            func each(_ r: NSRegularExpression, _ body: (NSRange) -> Void) {
                r.enumerateMatches(in: str, range: line) { m, _, _ in if let m { body(m.range) } }
            }
            func font(at loc: Int) -> PlatformFont { (storage.attribute(.font, at: loc, effectiveRange: nil) as? PlatformFont) ?? base }
            // Cheap byte checks skip regexes that cannot match this line.
            var hasTick = false, hasStar = false, hasUnder = false, hasTilde = false, hasBracket = false, hasColon = false, hasHash = false
            for b in u {
                switch b {
                case UInt8(ascii: "`"): hasTick = true
                case UInt8(ascii: "*"): hasStar = true
                case UInt8(ascii: "_"): hasUnder = true
                case UInt8(ascii: "~"): hasTilde = true
                case UInt8(ascii: "["): hasBracket = true
                case UInt8(ascii: ":"): hasColon = true
                case UInt8(ascii: "#"): hasHash = true
                default: break
                }
            }
            if hasTick {
                each(inlineCode) { r in storage.addAttributes([.font: mono, .foregroundColor: codeC, .backgroundColor: codeBG], range: r) }
            }
            if hasStar || hasUnder {
                each(bold) { r in
                    storage.addAttribute(.font, value: font(at: r.location).adding(bold: true), range: r)
                    storage.addAttribute(.foregroundColor, value: dim, range: NSRange(location: r.location, length: 2))
                    storage.addAttribute(.foregroundColor, value: dim, range: NSRange(location: NSMaxRange(r) - 2, length: 2))
                }
                for r in [hasStar ? italicStar : nil, hasUnder ? italicUnder : nil].compactMap({ $0 }) {
                    each(r) { rng in
                        storage.addAttribute(.font, value: font(at: rng.location).adding(italic: true), range: rng)
                        storage.addAttribute(.foregroundColor, value: dim, range: NSRange(location: rng.location, length: 1))
                        storage.addAttribute(.foregroundColor, value: dim, range: NSRange(location: NSMaxRange(rng) - 1, length: 1))
                    }
                }
            }
            if hasTilde {
                each(strike) { r in storage.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue, .foregroundColor: dim], range: r) }
            }
            if hasColon {
                each(url) { r in
                    let target = URL(string: ns.substring(with: r)).map { LinkTarget.url($0).encoded }
                    storage.addAttributes([.foregroundColor: linkC, .underlineStyle: NSUnderlineStyle.single.rawValue], range: r)
                    if let target { storage.addAttribute(.dearLink, value: target, range: r) }
                }
            }
            if hasBracket {
                mdLink.enumerateMatches(in: str, range: line) { m, _, _ in
                    guard let m else { return }
                    let dest = LinkTarget.destination(ImageLayout.split(ns.substring(with: m.range(at: 2))).src)
                    storage.addAttributes([.foregroundColor: linkC, .underlineStyle: NSUnderlineStyle.single.rawValue,
                                           .dearLink: dest.encoded], range: m.range)
                    if case .file(let name) = dest, ns.character(at: m.range.location) == 0x21, // "!"
                       s.trimmingCharacters(in: .whitespaces).utf16.count == m.range.length {
                        storage.addAttribute(.dearImage, value: (name as NSString).lastPathComponent, range: line)
                    }
                }
                WikiLink.regex.enumerateMatches(in: str, range: line) { m, _, _ in
                    guard let m else { return }
                    let r = m.range, name = m.range(at: 1), alias = m.range(at: 2)
                    let title = ns.substring(with: name).trimmingCharacters(in: .whitespaces)
                    storage.addAttributes([.foregroundColor: linkC, .dearLink: LinkTarget.wiki(title).encoded], range: r)
                    // Dim the brackets, and the target when a different text is shown.
                    let shown = alias.location != NSNotFound ? alias : name
                    storage.addAttribute(.foregroundColor, value: dim, range: NSRange(location: r.location, length: shown.location - r.location))
                    storage.addAttribute(.foregroundColor, value: dim, range: NSRange(location: NSMaxRange(shown), length: NSMaxRange(r) - NSMaxRange(shown)))
                    storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: shown)
                }
            }
            if hasHash {
                each(tag) { r in storage.addAttribute(.foregroundColor, value: tagC, range: r) }
            }
        }
        alignTables(in: target, storage: storage, str: str, ns: ns, dim: dim)
        if CodeTokenizer.isEnabled {
            highlightCodeBlocks(blocks, in: target, storage: storage, theme: t, mono: mono)
        }
        storage.endEditing()
    }

    /// Expands an edit range to include any enclosing fenced code block so syntax tokens stay consistent.
    private static func expandToCodeBlocks(_ blocks: [FencedCodeBlock], _ range: NSRange) -> NSRange {
        guard range.length > 0 else { return range }
        var out = range
        for block in blocks {
            if NSIntersectionRange(block.blockRange, out).length > 0 {
                out = NSUnionRange(out, block.blockRange)
            }
        }
        return out
    }

    private static func highlightCodeBlocks(_ blocks: [FencedCodeBlock], in target: NSRange, storage: NSTextStorage, theme: Theme, mono: PlatformFont) {
        guard !blocks.isEmpty else { return }
        let palette = CodeThemePalette.roleHexColors(for: CodeThemePalette.ThemeColors(
            isDark: theme.isDark,
            text: theme.text,
            secondary: theme.secondary,
            accent: theme.accent,
            heading: theme.heading,
            code: theme.code,
            codeBackground: theme.codeBackground,
            quote: theme.quote,
            link: theme.link,
            tag: theme.tag
        ))
        var roleColors: [CodeRole: PlatformColor] = [:]
        for (role, hex) in palette { roleColors[role] = PlatformColor(hex: hex) }
        let boldMono = mono.adding(bold: true)
        let italicMono = mono.adding(italic: true)

        for block in blocks {
            guard !block.language.isEmpty,
                  block.contentRange.length > 0,
                  NSIntersectionRange(block.contentRange, target).length > 0 else { continue }
            let tokens = CodeTokenizer.shared.tokenize(code: block.content, language: block.language)
            for token in tokens {
                let loc = block.contentRange.location + token.range.location
                guard loc >= 0, loc + token.range.length <= storage.length else { continue }
                let absRange = NSRange(location: loc, length: token.range.length)
                if let color = roleColors[token.role] {
                    storage.addAttribute(.foregroundColor, value: color, range: absRange)
                }
                if token.role == .keyword {
                    storage.addAttribute(.font, value: boldMono, range: absRange)
                } else if token.role == .comment {
                    storage.addAttribute(.font, value: italicMono, range: absRange)
                }
            }
        }
    }

    // MARK: Tables

    private static func isTableLine(_ ns: NSString, _ line: NSRange) -> Bool {
        var i = line.location
        while i < NSMaxRange(line) {
            let c = ns.character(at: i)
            if c == 32 || c == 9 { i += 1; continue }
            return c == 124   // "|"
        }
        return false
    }

    /// Editing one cell changes every row's alignment, so restyle whole tables.
    private static func expandToTables(_ ns: NSString, _ lines: NSRange) -> NSRange {
        var r = lines
        guard r.length > 0 else { return r }
        if isTableLine(ns, ns.lineRange(for: NSRange(location: r.location, length: 0))) {
            while r.location > 0 {
                let prev = ns.lineRange(for: NSRange(location: r.location - 1, length: 0))
                guard isTableLine(ns, prev) else { break }
                r = NSUnionRange(prev, r)
            }
        }
        if NSMaxRange(r) > 0, isTableLine(ns, ns.lineRange(for: NSRange(location: NSMaxRange(r) - 1, length: 0))) {
            while NSMaxRange(r) < ns.length {
                let next = ns.lineRange(for: NSRange(location: NSMaxRange(r), length: 0))
                guard isTableLine(ns, next) else { break }
                r = NSUnionRange(r, next)
            }
        }
        return r
    }

    /// Lines up the columns of markdown tables by adding space (kerning) before each pipe. The text never changes.
    private static func alignTables(in target: NSRange, storage: NSTextStorage, str: String, ns: NSString, dim: PlatformColor) {
        var block: [NSRange] = []
        func flush() {
            defer { block = [] }
            guard block.count >= 2, tableSeparator.firstMatch(in: str, range: block[1]) != nil else { return }
            align(block, storage: storage, ns: ns, dim: dim)
        }
        ns.enumerateSubstrings(in: target, options: [.byLines, .substringNotRequired]) { _, line, _, _ in
            if line.length > 0 && isTableLine(ns, line) { block.append(line) } else { flush() }
        }
        flush()
    }

    private static func align(_ rows: [NSRange], storage: NSTextStorage, ns: NSString, dim: PlatformColor) {
        // Pipe positions per row, skipping escaped pipes.
        let pipes: [[Int]] = rows.map { line in
            var out: [Int] = []
            for i in line.location..<NSMaxRange(line) where ns.character(at: i) == 124 && (i == line.location || ns.character(at: i - 1) != 92) {
                out.append(i)
            }
            return out
        }
        let columns = pipes.map { max(0, $0.count - 1) }.max() ?? 0
        guard columns > 0 else { return }
        var widths = [CGFloat](repeating: 0, count: columns)
        var cellWidths: [[CGFloat]] = []
        for p in pipes {
            var row: [CGFloat] = []
            for k in 0..<max(0, p.count - 1) {
                let cell = NSRange(location: p[k] + 1, length: p[k + 1] - p[k] - 1)
                let w = cell.length > 0 ? ceil(storage.attributedSubstring(from: cell).size().width) : 0
                row.append(w)
                widths[k] = max(widths[k], w)
            }
            cellWidths.append(row)
        }
        for (r, p) in pipes.enumerated() {
            for i in p { storage.addAttribute(.foregroundColor, value: dim, range: NSRange(location: i, length: 1)) }
            for (k, w) in cellWidths[r].enumerated() where widths[k] > w {
                storage.addAttribute(.kern, value: widths[k] - w, range: NSRange(location: p[k + 1] - 1, length: 1))
            }
        }
        // The separator row is structure, not content.
        storage.addAttribute(.foregroundColor, value: dim, range: rows[1])
    }
}

/// Enter on a list, todo or quote line continues it; Enter on an empty item removes the marker.
enum ListContinuation {
    private static let todo = try! NSRegularExpression(pattern: "^(\\s*)([-*+])\\s\\[[ xX]\\]\\s(.*)$")
    private static let bullet = try! NSRegularExpression(pattern: "^(\\s*)([-*+])\\s(.*)$")
    private static let ordered = try! NSRegularExpression(pattern: "^(\\s*)(\\d+)([.)])\\s(.*)$")
    private static let quote = try! NSRegularExpression(pattern: "^(\\s*>\\s?)(.*)$")

    /// Returns the range to replace and its replacement, or nil to let the default newline happen.
    static func handleNewline(in text: NSString, selection: NSRange) -> (range: NSRange, replacement: String)? {
        guard selection.length == 0 else { return nil }
        let lr = text.lineRange(for: NSRange(location: selection.location, length: 0))
        var contentLen = lr.length
        while contentLen > 0, ["\n", "\r"].contains(text.substring(with: NSRange(location: lr.location + contentLen - 1, length: 1))) { contentLen -= 1 }
        let content = NSRange(location: lr.location, length: contentLen)
        guard selection.location == NSMaxRange(content) else { return nil }
        let line = text.substring(with: content)
        let full = NSRange(location: 0, length: (line as NSString).length)
        func g(_ m: NSTextCheckingResult, _ i: Int) -> String { (line as NSString).substring(with: m.range(at: i)) }

        func result(prefix: String, rest: String) -> (NSRange, String) {
            rest.trimmingCharacters(in: .whitespaces).isEmpty ? (content, "") : (selection, "\n" + prefix)
        }
        if let m = todo.firstMatch(in: line, range: full) { return result(prefix: g(m, 1) + g(m, 2) + " [ ] ", rest: g(m, 3)) }
        if let m = bullet.firstMatch(in: line, range: full) { return result(prefix: g(m, 1) + g(m, 2) + " ", rest: g(m, 3)) }
        if let m = ordered.firstMatch(in: line, range: full) {
            let next = (Int(g(m, 2)) ?? 0) + 1
            return result(prefix: g(m, 1) + "\(next)" + g(m, 3) + " ", rest: g(m, 4))
        }
        if let m = quote.firstMatch(in: line, range: full) { return result(prefix: g(m, 1), rest: g(m, 2)) }
        return nil
    }

    /// Tab nests a list line under the item above. Shift+Tab removes one indent.
    static func handleTab(in text: NSString, selection: NSRange, outdent: Bool) -> (range: NSRange, replacement: String, caret: Int)? {
        guard selection.length == 0 else { return nil }
        let lr = text.lineRange(for: NSRange(location: selection.location, length: 0))
        var contentLen = lr.length
        while contentLen > 0, ["\n", "\r"].contains(text.substring(with: NSRange(location: lr.location + contentLen - 1, length: 1))) { contentLen -= 1 }
        let content = NSRange(location: lr.location, length: contentLen)
        let line = text.substring(with: content)
        guard line.range(of: #"^\s*(?:[-*+]|\d+[.)])\s"#, options: .regularExpression) != nil else { return nil }
        if outdent {
            let cut = line.hasPrefix("  ") ? 2 : (line.hasPrefix("\t") || line.hasPrefix(" ") ? 1 : 0)
            guard cut > 0 else { return nil }
            let next = (line as NSString).substring(from: cut)
            return (content, next, max(content.location, selection.location - cut))
        }
        guard content.location > 0 else { return nil }
        let previous = text.lineRange(for: NSRange(location: content.location - 1, length: 0))
        var previousLen = previous.length
        while previousLen > 0, ["\n", "\r"].contains(text.substring(with: NSRange(location: previous.location + previousLen - 1, length: 1))) { previousLen -= 1 }
        let previousLine = text.substring(with: NSRange(location: previous.location, length: previousLen))
        guard let previousMark = previousLine.range(of: #"^\s*(?:[-*+]|\d+[.)])\s"#, options: .regularExpression),
              let mark = line.range(of: #"^\s*"#, options: .regularExpression) else { return nil }
        let previousIndent = previousLine[..<previousMark.upperBound].prefix(while: { $0 == " " || $0 == "\t" }).count
        let indent = line[mark].count
        guard indent < previousIndent + 2 else { return nil }
        return (NSRange(location: content.location, length: 0), "  ", selection.location + 2)
    }
}
