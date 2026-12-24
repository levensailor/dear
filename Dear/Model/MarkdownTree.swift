import Foundation
import Markdown

/// Block structure from swift-markdown (cmark-gfm), so the Mac and iPhone read a note the way the web's remark does.
/// Mirrors web/src/markdownTree.ts; shared/frontmatter-fixtures.json and shared/prompt-fixtures.json check both.
enum MarkdownTree {
    struct Heading: Equatable {
        let level: Int
        /// First and last line, counted from 0. A setext heading ends on its `===` or `---` line.
        let lines: ClosedRange<Int>
        /// The heading as a reader sees it: no markers, emphasis, or link targets.
        let text: String
    }

    /// Headings at the top level of `text`, so not inside code, quotes, lists, or HTML. `text` must break lines with "\n".
    /// A stray "\r" counts as a space, since the parser would end a line there and shift every line number after it.
    static func headings(_ text: String) -> [Heading] {
        Document(parsing: text.replacingOccurrences(of: "\r", with: " "), options: [.disableSmartOpts]).children.compactMap { child in
            guard let heading = child as? Markdown.Heading, let range = heading.range else { return nil }
            return Heading(level: heading.level, lines: (range.lowerBound.line - 1)...(range.upperBound.line - 1),
                           text: heading.plainText.trimmingCharacters(in: CharacterSet(charactersIn: " \t")))
        }
    }

    /// The lines of the heading that opens `lines`, after any blank lines, when it can name the note: an ATX heading or
    /// a setext heading over one line of text. Only the first block is parsed, since nothing after a blank line changes it.
    static func leadingHeading(_ lines: [String]) -> ClosedRange<Int>? {
        func blank(_ line: String) -> Bool { line.allSatisfy { $0 == " " || $0 == "\t" || $0 == "\r" } }
        guard let first = lines.firstIndex(where: { !blank($0) }) else { return nil }
        var end = first + 1
        while end < lines.count, !blank(lines[end]) { end += 1 }
        let block = lines[first..<end].map { $0.hasSuffix("\r") ? String($0.dropLast()) : $0 }.joined(separator: "\n")
        guard let heading = headings(block).first, heading.lines.lowerBound == 0, heading.lines.count <= 2 else { return nil }
        return (first + heading.lines.lowerBound)...(first + heading.lines.upperBound)
    }
}
