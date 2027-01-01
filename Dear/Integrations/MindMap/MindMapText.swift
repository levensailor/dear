import Foundation

/// The text of a mind map node. A title is stored as one string: `\n` is a line break, `**bold**`, `*italic*`, and
/// `<u>underline</u>` are styles, and a backslash comes before a star, a backslash, or a tag that is only text. A plain
/// title is stored exactly as it reads. The web mirrors this file in `web/src/mindmap/text.ts`; the `text` cases in
/// `shared/mindmap-fixtures.json` hold the outputs both must produce. Offsets count UTF-16 units, as the text views do.
extension MindMap {
    /// A line breaks between words once it would pass this many characters.
    static let wrapAt = 40

    /// The styles text can have, one bit each, so a character can carry any mix of them.
    struct Marks: OptionSet, Hashable, Sendable {
        let rawValue: Int
        static let bold = Marks(rawValue: 1)
        static let italic = Marks(rawValue: 2)
        static let underline = Marks(rawValue: 4)
        static let all: Marks = [.bold, .italic, .underline]
    }

    /// A title without its markup. `marks` holds one entry for every UTF-16 unit of the text.
    struct StyledText: Equatable, Sendable {
        var units: [UInt16]
        var marks: [Marks]

        init(units: [UInt16], marks: [Marks]) {
            self.units = units
            self.marks = marks
        }

        init(_ text: String) {
            units = Array(text.utf16)
            marks = Array(repeating: [], count: units.count)
        }

        var text: String { String(decoding: units, as: UTF16.self) }
    }

    /// Neighboring characters that share their styles.
    struct TextRun: Equatable, Sendable {
        var text: String
        var marks: Marks
    }

    /// One drawn line: units `start` to `end`, with the next line starting at `next`, past the space or break between them.
    struct TextLine: Equatable, Sendable {
        var start: Int
        var end: Int
        var next: Int
    }

    private enum Unit {
        static let tab: UInt16 = 0x09
        static let newline: UInt16 = 0x0A
        static let carriageReturn: UInt16 = 0x0D
        static let space: UInt16 = 0x20
        static let star: UInt16 = 0x2A
        static let less: UInt16 = 0x3C
        static let backslash: UInt16 = 0x5C
    }

    private static let openTag = Array("<u>".utf16)
    private static let closeTag = Array("</u>".utf16)

    /// White space, from a fixed list so every client agrees on it.
    private static func blank(_ unit: UInt16) -> Bool {
        switch unit {
        case 0x20, 0x09...0x0D, 0x85, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000, 0xFEFF: true
        default: false
        }
    }

    private static func breaksLine(_ unit: UInt16) -> Bool { (0x0A...0x0D).contains(unit) || unit == 0x85 || unit == 0x2028 || unit == 0x2029 }
    private static func isControl(_ unit: UInt16) -> Bool { unit < 0x20 || unit == 0x7F }
    private static func wrapsHere(_ unit: UInt16) -> Bool { unit == Unit.space || unit == Unit.tab }

    private static func holds(_ tag: [UInt16], _ units: [UInt16], at index: Int) -> Bool {
        index + tag.count <= units.count && units[index..<(index + tag.count)].elementsEqual(tag)
    }

    // MARK: Reading and storing

    /// Plain text, or markup that may switch styles. `used` holds the styles it switches; markup that uses none is only text.
    private struct Piece {
        var units: [UInt16]
        var stars = 0
        var tag = 0
        var opens = false
        var closes = false
        var used: Marks = []
        var isMarkup: Bool { stars > 0 || tag != 0 }
    }

    private static func splitMarkup(_ source: [UInt16]) -> [Piece] {
        var pieces: [Piece] = []
        var plain: [UInt16] = []
        func stop(_ units: [UInt16], stars: Int, tag: Int) {
            if !plain.isEmpty { pieces.append(Piece(units: plain)) }
            plain = []
            pieces.append(Piece(units: units, stars: stars, tag: tag))
        }
        var i = 0
        while i < source.count {
            if source[i] == Unit.backslash, i + 1 < source.count, [Unit.backslash, Unit.star, Unit.less].contains(source[i + 1]) {
                plain.append(source[i + 1])
                i += 2
            } else if source[i] == Unit.star {
                var end = i + 1
                while end < source.count, source[end] == Unit.star { end += 1 }
                let run = Array(source[i..<end])
                if run.count > 3 { plain += run } else { stop(run, stars: run.count, tag: 0) }
                i = end
            } else if holds(openTag, source, at: i) {
                stop(openTag, stars: 0, tag: 1)
                i += openTag.count
            } else if holds(closeTag, source, at: i) {
                stop(closeTag, stars: 0, tag: -1)
                i += closeTag.count
            } else {
                plain.append(source[i])
                i += 1
            }
        }
        if !plain.isEmpty { pieces.append(Piece(units: plain)) }
        return pieces
    }

    /// Reads a stored title. One star switches italic, two bold, three both. Stars open only before a character and close
    /// only after one, so `5 * 3` stays as it is, and markup without a partner is only text.
    static func parseText(_ source: String) -> StyledText {
        let units = Array(source.utf16)
        guard units.contains(where: { $0 == Unit.backslash || $0 == Unit.star || $0 == Unit.less }) else { return StyledText(source) }
        var pieces = splitMarkup(units)
        var edge = true
        for i in pieces.indices {
            if pieces[i].isMarkup { pieces[i].closes = !edge } else { edge = blank(pieces[i].units[pieces[i].units.count - 1]) }
        }
        edge = true
        for i in pieces.indices.reversed() {
            if pieces[i].isMarkup { pieces[i].opens = !edge } else { edge = blank(pieces[i].units[0]) }
        }
        pair(.bold, in: &pieces) { $0.stars >= 2 }
        pair(.italic, in: &pieces) { $0.stars % 2 == 1 }
        var start: Int?
        for i in pieces.indices {
            if pieces[i].tag > 0 {
                if start == nil { start = i }
            } else if pieces[i].tag < 0, let open = start {
                pieces[open].used = .underline
                pieces[i].used = .underline
                start = nil
            }
        }

        var out = StyledText(units: [], marks: [])
        var bits: Marks = []
        for piece in pieces {
            let spent = (piece.used.contains(.bold) ? 2 : 0) + (piece.used.contains(.italic) ? 1 : 0)
            let spare: ArraySlice<UInt16> = piece.stars > 0 ? piece.units.dropFirst(spent) : piece.used.isEmpty ? piece.units[...] : []
            let opening = bits.isDisjoint(with: piece.used)
            if !opening { bits.formSymmetricDifference(piece.used) }
            out.units += spare
            out.marks += Array(repeating: bits, count: spare.count)
            if opening { bits.formSymmetricDifference(piece.used) }
        }
        return out
    }

    private static func pair(_ mark: Marks, in pieces: inout [Piece], carries: (Piece) -> Bool) {
        var open: Int?
        for i in pieces.indices where carries(pieces[i]) {
            if let start = open {
                guard pieces[i].closes else { continue }
                pieces[start].used.insert(mark)
                pieces[i].used.insert(mark)
                open = nil
            } else if pieces[i].opens {
                open = i
            }
        }
    }

    /// The styles a title can store: one never starts or ends on white space, where it would not show.
    private static func trimmedMarks(_ value: StyledText) -> [Marks] {
        var out = value.marks
        for mark in [Marks.bold, .italic, .underline] {
            var i = 0
            while i < out.count {
                guard out[i].contains(mark) else { i += 1; continue }
                var end = i
                while end < out.count, out[end].contains(mark) { end += 1 }
                var first = i
                var last = end
                while first < last, blank(value.units[first]) { first += 1 }
                while last > first, blank(value.units[last - 1]) { last -= 1 }
                for at in i..<end where at < first || at >= last { out[at].remove(mark) }
                i = end
            }
        }
        return out
    }

    /// The markup between two characters with different styles.
    private static func switchMarks(from: Marks, to: Marks) -> [UInt16] {
        let changed = from.symmetricDifference(to)
        var out: [UInt16] = []
        if changed.contains(.underline), from.contains(.underline) { out += closeTag }
        if changed.contains(.bold) { out += [Unit.star, Unit.star] }
        if changed.contains(.italic) { out.append(Unit.star) }
        if changed.contains(.underline), to.contains(.underline) { out += openTag }
        return out
    }

    /// The stored form of a title. Text that reads back the same is left alone; otherwise characters that look like markup
    /// are escaped.
    static func formatText(_ value: StyledText) -> String {
        let marks = trimmedMarks(value)
        let text = value.text
        if marks.allSatisfy(\.isEmpty), parseText(text).units == value.units { return text }
        var out: [UInt16] = []
        var bits: Marks = []
        for (i, unit) in value.units.enumerated() {
            if marks[i] != bits {
                out += switchMarks(from: bits, to: marks[i])
                bits = marks[i]
            }
            let tag = unit == Unit.less && (holds(openTag, value.units, at: i) || holds(closeTag, value.units, at: i))
            if unit == Unit.backslash || unit == Unit.star || tag { out.append(Unit.backslash) }
            out.append(unit)
        }
        out += switchMarks(from: bits, to: [])
        return String(decoding: out, as: UTF16.self)
    }

    /// A title in its one canonical form: `\n` line breaks, no other control characters, and no white space around it or
    /// before a break.
    static func cleanTitle(_ source: String) -> String {
        let value = parseText(source)
        var out = StyledText(units: [], marks: [])
        for (i, unit) in value.units.enumerated() {
            if breaksLine(unit) {
                if unit == Unit.carriageReturn, i + 1 < value.units.count, value.units[i + 1] == Unit.newline { continue }
                while let last = out.units.last, last != Unit.newline, blank(last) {
                    out.units.removeLast()
                    out.marks.removeLast()
                }
                out.units.append(Unit.newline)
            } else if isControl(unit) {
                let before = i > 0 ? value.units[i - 1] : Unit.newline
                if isControl(before), !breaksLine(before) { continue }
                out.units.append(Unit.space)
            } else {
                out.units.append(unit)
            }
            out.marks.append(value.marks[i])
        }
        guard let first = out.units.firstIndex(where: { !blank($0) }), let last = out.units.lastIndex(where: { !blank($0) }) else { return "" }
        return formatText(StyledText(units: Array(out.units[first...last]), marks: Array(out.marks[first...last])))
    }

    /// A title as one line of plain text, for tabs, menus, and labels.
    static func plainTitle(_ source: String) -> String {
        parseText(source).units.split(separator: Unit.newline)
            .compactMap { line -> String? in
                guard let first = line.firstIndex(where: { !blank($0) }), let last = line.lastIndex(where: { !blank($0) }) else { return nil }
                return String(decoding: line[first...last], as: UTF16.self)
            }
            .joined(separator: " ")
    }

    /// The stored form of text that has no styles, so stars in a map's name stay stars.
    static func plainSource(_ text: String) -> String { formatText(StyledText(text)) }

    // MARK: Lines

    /// Breaks text into lines of at most `limit` characters between words. A word longer than a line is split.
    static func wrapText(_ units: [UInt16], limit: Int = wrapAt) -> [TextLine] {
        var lines: [TextLine] = []
        var start = 0
        while true {
            let found = units[start...].firstIndex(of: Unit.newline)
            let stop = found ?? units.count
            let after = found.map { $0 + 1 } ?? units.count
            while true {
                var at = start
                var count = 0
                while at < stop, count < limit {
                    at += at + 1 < stop && UTF16.isTrailSurrogate(units[at + 1]) ? 2 : 1
                    count += 1
                }
                if at >= stop {
                    lines.append(TextLine(start: start, end: stop, next: after))
                    break
                }
                var space = at
                while space > start, !wrapsHere(units[space]) { space -= 1 }
                var end = space
                while end > start, wrapsHere(units[end - 1]) { end -= 1 }
                var next = space
                if space == start || end == start {
                    end = at
                    next = at
                } else {
                    while next < stop, wrapsHere(units[next]) { next += 1 }
                }
                if next >= stop {
                    lines.append(TextLine(start: start, end: end, next: after))
                    break
                }
                lines.append(TextLine(start: start, end: end, next: next))
                start = next
            }
            if found == nil { return lines }
            start = after
        }
    }

    /// The places where an open title wraps at a space: the last space before each line that does not follow a line break.
    static func wrapSpaces(_ units: [UInt16]) -> Set<Int> {
        var spaces: Set<Int> = []
        for line in wrapText(units).dropLast() where line.next > line.end && units[line.next - 1] != Unit.newline { spaces.insert(line.next - 1) }
        return spaces
    }

    /// Runs of equal styles among units `range`, for drawing and for the text views.
    static func markRuns(_ marks: [Marks], in range: Range<Int>) -> [(range: Range<Int>, marks: Marks)] {
        var runs: [(range: Range<Int>, marks: Marks)] = []
        var from = range.lowerBound
        while from < range.upperBound {
            var to = from + 1
            while to < range.upperBound, marks[to] == marks[from] { to += 1 }
            runs.append((from..<to, marks[from]))
            from = to
        }
        return runs
    }

    private final class CachedLines {
        let lines: [[TextRun]]
        init(_ lines: [[TextRun]]) { self.lines = lines }
    }

    private static let lineCache: NSCache<NSString, CachedLines> = {
        let cache = NSCache<NSString, CachedLines>()
        cache.countLimit = 2000
        return cache
    }()

    /// A title's drawn lines. Every client draws these, so a map breaks its lines in the same places everywhere. The board
    /// asks for them on every frame of a pan or zoom, so they are kept.
    static func titleLines(_ source: String) -> [[TextRun]] {
        let key = source as NSString
        if let known = lineCache.object(forKey: key) { return known.lines }
        let value = parseText(source)
        let lines = wrapText(value.units).map { line in
            markRuns(value.marks, in: line.start..<line.end).map { TextRun(text: String(decoding: value.units[$0.range], as: UTF16.self), marks: $0.marks) }
        }
        lineCache.setObject(CachedLines(lines), forKey: key)
        return lines
    }

    /// How many characters a title's longest line has, and how many lines.
    static func titleSize(_ source: String) -> (columns: Int, lines: Int) {
        let lines = titleLines(source)
        let columns = lines.map { line in line.reduce(0) { $0 + $1.text.unicodeScalars.count } }.max() ?? 0
        return (columns, lines.count)
    }

    // MARK: Styles

    /// The styles that every visible character in `range` has.
    static func marks(in value: StyledText, _ range: Range<Int>) -> Marks {
        var bits = Marks.all
        var seen = false
        for i in range where !blank(value.units[i]) {
            bits.formIntersection(value.marks[i])
            seen = true
        }
        return seen ? bits : []
    }

    /// The styles text typed at `offset` takes: those of the character before it, or at the start of a line the one after.
    static func marks(at offset: Int, in value: StyledText) -> Marks {
        let inLine = offset > 0 && value.units[offset - 1] != Unit.newline
        let startsText = !inLine && offset < value.units.count && value.units[offset] != Unit.newline
        let index = startsText ? offset : offset - 1
        return value.marks.indices.contains(index) ? value.marks[index] : []
    }

    /// The styles a whole title has.
    static func titleMarks(_ source: String) -> Marks {
        let value = parseText(source)
        return marks(in: value, 0..<value.units.count)
    }

    static func marked(_ value: StyledText, _ mark: Marks, on: Bool, in range: Range<Int>) -> StyledText {
        var next = value
        for i in range {
            if on { next.marks[i].formUnion(mark) } else { next.marks[i].subtract(mark) }
        }
        return next
    }

    /// Switches a style on a set of titles together: on for all of them, or off when every one already has it throughout.
    static func toggleTitles(_ titles: [String], _ mark: Marks) -> [String] {
        let values = titles.map(parseText)
        let on = !values.allSatisfy { marks(in: $0, 0..<$0.units.count).contains(mark) }
        return values.map { formatText(marked($0, mark, on: on, in: 0..<$0.units.count)) }
    }
}
