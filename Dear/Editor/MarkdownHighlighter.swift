import SwiftUI

struct EditorStyle: Equatable {
    var theme: Theme
    var fontName: String
    var fontSize: Double
    var lineSpacing: Double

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
    private static let quote = re("^\\s*>")
    private static let hr = re("^\\s*(---+|\\*\\*\\*+|___+)\\s*$")
    private static let todo = re("^(\\s*[-*+]\\s)(\\[[ xX]\\])(\\s)")
    private static let listMarker = re("^\\s*([-*+]|\\d+[.)])\\s")
    private static let bold = re("(\\*\\*|__)(?=\\S)(.+?)(?<=\\S)\\1")
    private static let italicStar = re("(?<![\\*\\w])\\*(?=\\S)([^*\\n]+?)(?<=\\S)\\*(?![\\*\\w])")
    private static let italicUnder = re("(?<![_\\w])_(?=\\S)([^_\\n]+?)(?<=\\S)_(?![_\\w])")
    private static let strike = re("~~[^~\\n]+~~")
    private static let inlineCode = re("`[^`\\n]+`")
    private static let link = re("\\[[^\\]\\n]+\\]\\([^)\\n]+\\)|\\[\\[[^\\]\\n]+\\]\\]")
    private static let url = re("https?://[^\\s)>\\]]+")
    private static let tag = re("(?<![\\w#&/])#[\\p{L}][\\p{L}\\p{N}_\\-/]*")

    static func apply(to storage: NSTextStorage, style: EditorStyle) {
        let t = style.theme
        let base = style.baseFont
        let mono = PlatformFont.monospacedSystemFont(ofSize: base.pointSize - 1, weight: .regular)
        let text = PlatformColor(hex: t.text), dim = PlatformColor(hex: t.secondary)
        let accent = PlatformColor(hex: t.accent), headingC = PlatformColor(hex: t.heading)
        let codeC = PlatformColor(hex: t.code), codeBG = PlatformColor(hex: t.codeBackground)
        let quoteC = PlatformColor(hex: t.quote), linkC = PlatformColor(hex: t.link), tagC = PlatformColor(hex: t.tag)

        let para = NSMutableParagraphStyle()
        para.lineSpacing = CGFloat(style.lineSpacing)
        let full = NSRange(location: 0, length: storage.length)
        let ns = storage.string as NSString

        storage.beginEditing()
        storage.setAttributes([.font: base, .foregroundColor: text, .paragraphStyle: para], range: full)

        var inFence = false
        ns.enumerateSubstrings(in: full, options: [.byLines, .substringNotRequired]) { _, line, _, _ in
            let s = ns.substring(with: line)
            let trimmed = s.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
                inFence.toggle()
                storage.addAttributes([.font: mono, .foregroundColor: dim, .backgroundColor: codeBG], range: line)
                return
            }
            if inFence {
                storage.addAttributes([.font: mono, .foregroundColor: codeC, .backgroundColor: codeBG], range: line)
                return
            }
            if let m = heading.firstMatch(in: s, range: NSRange(location: 0, length: line.length)) {
                let level = m.range(at: 1).length
                let scale: [CGFloat] = [1.65, 1.4, 1.2, 1.1, 1.05, 1.0]
                let f = base.sized(base.pointSize * scale[level - 1]).adding(bold: true)
                storage.addAttributes([.font: f, .foregroundColor: headingC], range: line)
                storage.addAttribute(.foregroundColor, value: dim,
                                     range: NSRange(location: line.location, length: m.range.length))
            } else if quote.firstMatch(in: s, range: NSRange(location: 0, length: line.length)) != nil {
                storage.addAttribute(.foregroundColor, value: quoteC, range: line)
            } else if hr.firstMatch(in: s, range: NSRange(location: 0, length: line.length)) != nil {
                storage.addAttribute(.foregroundColor, value: dim, range: line)
                return
            } else if let m = todo.firstMatch(in: s, range: NSRange(location: 0, length: line.length)) {
                let box = m.range(at: 2)
                let done = ns.substring(with: NSRange(location: line.location + box.location, length: box.length)).lowercased().contains("x")
                storage.addAttribute(.foregroundColor, value: accent, range: NSRange(location: line.location + m.range(at: 1).location, length: m.range(at: 1).length + box.length))
                if done {
                    let restStart = line.location + m.range.length
                    let rest = NSRange(location: restStart, length: max(0, NSMaxRange(line) - restStart))
                    storage.addAttributes([.foregroundColor: dim, .strikethroughStyle: NSUnderlineStyle.single.rawValue], range: rest)
                }
            } else if let m = listMarker.firstMatch(in: s, range: NSRange(location: 0, length: line.length)) {
                storage.addAttribute(.foregroundColor, value: accent, range: NSRange(location: line.location + m.range(at: 1).location, length: m.range(at: 1).length))
            }

            func each(_ r: NSRegularExpression, _ body: (NSRange, NSTextCheckingResult) -> Void) {
                r.enumerateMatches(in: storage.string, range: line) { m, _, _ in if let m { body(m.range, m) } }
            }
            func font(at loc: Int) -> PlatformFont { (storage.attribute(.font, at: loc, effectiveRange: nil) as? PlatformFont) ?? base }

            each(inlineCode) { r, _ in
                storage.addAttributes([.font: mono, .foregroundColor: codeC, .backgroundColor: codeBG], range: r)
            }
            each(bold) { r, _ in
                storage.addAttribute(.font, value: font(at: r.location).adding(bold: true), range: r)
                storage.addAttribute(.foregroundColor, value: dim, range: NSRange(location: r.location, length: 2))
                storage.addAttribute(.foregroundColor, value: dim, range: NSRange(location: NSMaxRange(r) - 2, length: 2))
            }
            for r in [italicStar, italicUnder] {
                each(r) { rng, _ in
                    storage.addAttribute(.font, value: font(at: rng.location).adding(italic: true), range: rng)
                    storage.addAttribute(.foregroundColor, value: dim, range: NSRange(location: rng.location, length: 1))
                    storage.addAttribute(.foregroundColor, value: dim, range: NSRange(location: NSMaxRange(rng) - 1, length: 1))
                }
            }
            each(strike) { r, _ in
                storage.addAttributes([.strikethroughStyle: NSUnderlineStyle.single.rawValue, .foregroundColor: dim], range: r)
            }
            each(link) { r, _ in storage.addAttributes([.foregroundColor: linkC, .underlineStyle: NSUnderlineStyle.single.rawValue], range: r) }
            each(url) { r, _ in storage.addAttributes([.foregroundColor: linkC, .underlineStyle: NSUnderlineStyle.single.rawValue], range: r) }
            each(tag) { r, _ in storage.addAttribute(.foregroundColor, value: tagC, range: r) }
        }
        storage.endEditing()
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
}
