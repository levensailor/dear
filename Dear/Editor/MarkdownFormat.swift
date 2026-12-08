import Foundation

enum MarkdownAction: Equatable {
    case bold, italic, code, quote, checklist, table
    case heading(Int)   // 0 = body text
}

/// One replacement plus where the selection goes afterwards (UTF-16 ranges, like NSString).
struct TextEdit: Equatable {
    var range: NSRange
    var replacement: String
    var selection: NSRange
}

/// Pure text transforms behind the editor's formatting buttons. Each action toggles: applying it twice restores the text.
enum MarkdownFormat {
    static func edit(_ action: MarkdownAction, in text: NSString, selection sel: NSRange) -> TextEdit {
        switch action {
        case .bold: return toggleInline("*", count: 2, text, sel)
        case .italic: return toggleInline("*", count: 1, text, sel)
        case .code:
            let multiLine = text.substring(with: sel).contains("\n")
            if multiLine || (sel.length == 0 && isBlankLine(text, at: sel.location)) || isFenced(text, sel) { return toggleFence(text, sel) }
            return toggleInline("`", count: 1, text, sel)
        case .quote: return transformLines(text, sel, quote)
        case .checklist: return transformLines(text, sel, checklist)
        case .heading(let level): return transformLines(text, sel) { heading($0, level: level) }
        case .table: return insertTable(text, sel)
        }
    }

    /// Checks or unchecks the task whose `[ ]` box contains `index`. Nil when there's no box there.
    static func toggleTask(in text: NSString, box: NSRange) -> TextEdit? {
        guard box.length == 3, NSMaxRange(box) <= text.length else { return nil }
        let inner = NSRange(location: box.location + 1, length: 1)
        let mark = text.substring(with: inner)
        guard text.substring(with: NSRange(location: box.location, length: 1)) == "[",
              text.substring(with: NSRange(location: box.location + 2, length: 1)) == "]" else { return nil }
        let next = mark == " " ? "x" : " "
        return TextEdit(range: inner, replacement: next, selection: NSRange(location: NSMaxRange(box), length: 0))
    }

    // MARK: Inline (bold, italic, code)

    private static func toggleInline(_ marker: Character, count k: Int, _ text: NSString, _ original: NSRange) -> TextEdit {
        let c = (String(marker) as NSString).character(at: 0)
        // With no selection, act on the word under the cursor.
        let sel = original.length == 0 ? wordRange(text, at: original.location) : original
        let left = run(text, from: sel.location - 1, step: -1, of: c, limit: sel.location)
        let right = run(text, from: NSMaxRange(sel), step: 1, of: c, limit: text.length - NSMaxRange(sel))
        if present(min(left, right), k: k, marker: marker) {
            // markers just outside the selection: remove them
            let outer = NSRange(location: sel.location - k, length: sel.length + 2 * k)
            let cursor = original.length == 0 ? original.location - k : sel.location - k
            return TextEdit(range: outer, replacement: text.substring(with: sel),
                            selection: NSRange(location: cursor, length: original.length == 0 ? 0 : sel.length))
        }
        if sel.length > 2 * k {
            // markers inside the selection: remove them
            let inL = run(text, from: sel.location, step: 1, of: c, limit: sel.length)
            let inR = run(text, from: NSMaxRange(sel) - 1, step: -1, of: c, limit: sel.length)
            if present(min(inL, inR), k: k, marker: marker) {
                let inner = NSRange(location: sel.location + k, length: sel.length - 2 * k)
                return TextEdit(range: sel, replacement: text.substring(with: inner),
                                selection: NSRange(location: sel.location, length: inner.length))
            }
        }
        let m = String(repeating: marker, count: k)
        let cursor = original.length == 0 ? original.location + k : sel.location + k
        return TextEdit(range: sel, replacement: m + text.substring(with: sel) + m,
                        selection: NSRange(location: cursor, length: original.length == 0 ? 0 : sel.length))
    }

    /// Whether a run of `n` markers contains this style: `*` = italic (odd runs), `**` = bold (2+).
    private static func present(_ n: Int, k: Int, marker: Character) -> Bool {
        if marker == "*" && k == 1 { return n % 2 == 1 }
        return n >= k
    }

    private static func run(_ text: NSString, from start: Int, step: Int, of c: unichar, limit: Int) -> Int {
        var n = 0, i = start
        while n < limit, i >= 0, i < text.length, text.character(at: i) == c { n += 1; i += step }
        return n
    }

    private static func isWordChar(_ u: unichar) -> Bool {
        guard let s = Unicode.Scalar(u) else { return false }
        return CharacterSet.alphanumerics.contains(s)
    }

    private static func wordRange(_ text: NSString, at loc: Int) -> NSRange {
        var a = loc, b = loc
        while a > 0, isWordChar(text.character(at: a - 1)) { a -= 1 }
        while b < text.length, isWordChar(text.character(at: b)) { b += 1 }
        return NSRange(location: a, length: b - a)
    }

    // MARK: Code blocks

    private static func isBlankLine(_ text: NSString, at loc: Int) -> Bool {
        lineParts(text, text.lineRange(for: NSRange(location: loc, length: 0))).lines.allSatisfy(isBlank)
    }

    private static func isFence(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.hasPrefix("```") || t.hasPrefix("~~~")
    }

    private static func isFenced(_ text: NSString, _ sel: NSRange) -> Bool {
        let lines = lineParts(text, text.lineRange(for: sel)).lines
        return lines.count >= 2 && isFence(lines[0]) && isFence(lines[lines.count - 1])
    }

    private static func toggleFence(_ text: NSString, _ sel: NSRange) -> TextEdit {
        let lr = text.lineRange(for: sel)
        let (lines, nl) = lineParts(text, lr)
        if lines.count >= 2, isFence(lines[0]), isFence(lines[lines.count - 1]) {
            let inner = lines.dropFirst().dropLast().joined(separator: "\n")
            return TextEdit(range: lr, replacement: inner + nl,
                            selection: NSRange(location: lr.location, length: (inner as NSString).length))
        }
        let block = lines.joined(separator: "\n")
        let len = (block as NSString).length
        return TextEdit(range: lr, replacement: "```\n" + block + "\n```" + nl,
                        selection: NSRange(location: lr.location + 4, length: len))
    }

    // MARK: Line prefixes (quote, checklist, heading)

    /// Lines covered by `lr` without their final terminator, plus that terminator ("" at the end of the text).
    private static func lineParts(_ text: NSString, _ lr: NSRange) -> (lines: [String], nl: String) {
        var block = text.substring(with: lr)
        var nl = ""
        if block.hasSuffix("\n") { block.removeLast(); nl = "\n" }
        return (block.components(separatedBy: "\n"), nl)
    }

    private static func isBlank(_ s: String) -> Bool { s.allSatisfy { $0 == " " || $0 == "\t" } }

    private static func transformLines(_ text: NSString, _ sel: NSRange, _ f: ([String]) -> [String]) -> TextEdit {
        let lr = text.lineRange(for: sel)
        let (lines, nl) = lineParts(text, lr)
        let out = f(lines)
        let block = out.joined(separator: "\n")
        let selection: NSRange
        if sel.length == 0 && lines.count == 1 {
            // keep the cursor on the same character, shifted by the prefix change
            let oldLen = (lines[0] as NSString).length, newLen = (out[0] as NSString).length
            let pos = min(max(sel.location + newLen - oldLen, lr.location), lr.location + newLen)
            selection = NSRange(location: oldLen == 0 ? lr.location + newLen : pos, length: 0)
        } else {
            selection = NSRange(location: lr.location, length: (block as NSString).length)
        }
        return TextEdit(range: lr, replacement: block + nl, selection: selection)
    }

    private static func quote(_ lines: [String]) -> [String] {
        let content = lines.filter { !isBlank($0) }
        if !content.isEmpty && content.allSatisfy({ $0.hasPrefix(">") }) {
            return lines.map { $0.hasPrefix("> ") ? String($0.dropFirst(2)) : $0.hasPrefix(">") ? String($0.dropFirst()) : $0 }
        }
        return lines.map { "> " + $0 }
    }

    private static let checkRe = try! NSRegularExpression(pattern: "^([ \\t]*)[-*+] \\[[ xX]\\] ?")
    private static let listRe = try! NSRegularExpression(pattern: "^([ \\t]*)(?:[-*+]|\\d+[.)]) ")
    private static let indentRe = try! NSRegularExpression(pattern: "^[ \\t]*")
    private static let headRe = try! NSRegularExpression(pattern: "^(#{1,6})[ \\t]+")

    private static func match(_ re: NSRegularExpression, _ s: String) -> NSTextCheckingResult? {
        re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length))
    }

    private static func checklist(_ lines: [String]) -> [String] {
        let skipBlank = lines.count > 1
        let content = lines.filter { !isBlank($0) }
        if !content.isEmpty && content.allSatisfy({ match(checkRe, $0) != nil }) {
            return lines.map { l in
                guard let m = match(checkRe, l) else { return l }
                let ns = l as NSString
                return ns.substring(with: m.range(at: 1)) + ns.substring(from: m.range.length)
            }
        }
        return lines.map { l in
            if skipBlank && isBlank(l) { return l }
            if match(checkRe, l) != nil { return l }
            let ns = l as NSString
            if let m = match(listRe, l) { return ns.substring(with: m.range(at: 1)) + "- [ ] " + ns.substring(from: m.range.length) }
            let indent = match(indentRe, l)?.range.length ?? 0
            return ns.substring(to: indent) + "- [ ] " + ns.substring(from: indent)
        }
    }

    private static func heading(_ lines: [String], level: Int) -> [String] {
        let skipBlank = lines.count > 1
        return lines.map { l in
            if skipBlank && isBlank(l) { return l }
            var rest = l, current = 0
            if let m = match(headRe, l) { current = m.range(at: 1).length; rest = (l as NSString).substring(from: m.range.length) }
            if level == 0 || current == level { return rest }
            return String(repeating: "#", count: level) + " " + rest
        }
    }

    // MARK: Table

    static let tableTemplate = "| Column 1 | Column 2 | Column 3 |\n| --- | --- | --- |\n|  |  |  |"

    /// Inserts a table on its own lines after the cursor's line, with "Column 1" selected.
    private static func insertTable(_ text: NSString, _ sel: NSRange) -> TextEdit {
        let lr = text.lineRange(for: NSRange(location: NSMaxRange(sel), length: 0))
        let (lines, nl) = lineParts(text, lr)
        let blank = lines.allSatisfy(isBlank)
        let at = blank ? lr.location : NSMaxRange(lr) - (nl as NSString).length
        let prefix = blank ? "" : "\n\n"
        let replaced = blank ? NSRange(location: lr.location, length: lr.length - (nl as NSString).length) : NSRange(location: at, length: 0)
        // a following text line would otherwise be read as another table row
        var suffix = ""
        let next = NSMaxRange(lr)
        if next < text.length, !lineParts(text, text.lineRange(for: NSRange(location: next, length: 0))).lines.allSatisfy(isBlank) { suffix = "\n" }
        return TextEdit(range: replaced, replacement: prefix + tableTemplate + suffix,
                        selection: NSRange(location: at + (prefix as NSString).length + 2, length: 8))
    }
}
