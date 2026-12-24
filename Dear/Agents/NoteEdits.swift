import Foundation
import CryptoKit

enum NoteEditError: LocalizedError, Equatable {
    case noText
    case noNote(String)
    case noSection(String)
    case ambiguousSection(String, Int)
    case noMatch
    case ambiguousMatch(Int)
    case stale(current: String)
    case holdsSecret
    case readOnly(String)
    case badFolder(String)
    case saveFailed

    var errorDescription: String? {
        switch self {
        case .noText: "There is no text to save."
        case .noNote(let key): "No note matches “\(key)”."
        case .noSection(let heading): "The note has no heading “\(heading)”."
        case .ambiguousSection(let heading, let count): "\(count) headings are named “\(heading)”. Use str_replace instead."
        case .noMatch: "The text to replace is not in the note. Read the note again; redacted secrets cannot be matched."
        case .ambiguousMatch(let count): "The text to replace appears \(count) times. Include more of the surrounding text."
        case .stale(let current): "The note changed since it was read. Its version is now \(current); read it again."
        case .holdsSecret: "That part of the note holds a secret Dear hid from you, so it can only be edited in Dear."
        case .readOnly(let why): why
        case .badFolder(let name): "“\(name)” can't be used as a folder."
        case .saveFailed: "Dear couldn't save the note."
        }
    }
}

/// Text operations on a note body. Everything here is pure so the App Intents, the MCP server, and the tests agree.
enum NoteEdits {
    /// A short fingerprint of a body. An edit that names an older version fails instead of overwriting newer text.
    static func version(_ body: String) -> String {
        SHA256.hash(data: Data(body.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Secrets

    /// The body with every detected secret replaced by a marker naming its kind, and how many were replaced.
    static func redact(_ text: String) -> (text: String, count: Int) {
        let hits = SecretScanner.scan(text).sorted { $0.value.count > $1.value.count }
        guard !hits.isEmpty else { return (text, 0) }
        var out = text
        for hit in hits { out = out.replacingOccurrences(of: hit.value, with: "[redacted \(hit.kind.title.lowercased())]") }
        return (out, hits.count)
    }

    static func holdsSecret(_ text: String) -> Bool { !SecretScanner.scan(text).isEmpty }

    // MARK: Headings and sections

    struct Heading: Equatable {
        let level: Int
        let title: String
        /// Line index of the heading.
        let line: Int
        /// Line index of the heading's last line. A setext heading ends on its `===` or `---` line.
        let lastLine: Int
    }

    private static let headingRE = try! NSRegularExpression(pattern: #"^ {0,3}(#{1,6})[ \t]+(.*?)(?:[ \t]+#+)?[ \t]*$"#)

    private static func lines(_ body: String) -> (lines: [String], trailingNewline: Bool) {
        let normalized = body.replacingOccurrences(of: "\r\n", with: "\n")
        var lines = normalized.components(separatedBy: "\n")
        let trailing = normalized.hasSuffix("\n")
        if trailing { lines.removeLast() }
        return (lines, trailing)
    }

    private static func join(_ lines: [String], trailingNewline: Bool) -> String {
        lines.joined(separator: "\n") + (trailingNewline ? "\n" : "")
    }

    /// Top-level headings, top to bottom. Front matter, code, quotes, lists, and HTML hold none.
    static func headings(_ body: String) -> [Heading] {
        let all = lines(body).lines
        let head = FrontMatter.split(body.replacingOccurrences(of: "\r\n", with: "\n")).head
        let skipped = head.reduce(0) { $1 == "\n" ? $0 + 1 : $0 }
        let prose = all.dropFirst(skipped).joined(separator: "\n")
        return MarkdownTree.headings(prose).compactMap { found in
            let first = found.lines.lowerBound + skipped, last = found.lines.upperBound + skipped
            guard last < all.count else { return nil }
            let title: String
            if first == last {
                let ns = all[first] as NSString
                title = headingRE.firstMatch(in: all[first], range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range(at: 2)) } ?? ""
            } else {
                title = all[first..<last].map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
            }
            return Heading(level: found.level, title: title, line: first, lastLine: last)
        }
    }

    private static func key(_ heading: String) -> String {
        heading.trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: #"^#{1,6}[ \t]*"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// The heading's first and last lines and the line where its section ends (the next heading at the same or a higher level).
    private static func section(_ heading: String, in body: String) throws -> (start: Int, headingEnd: Int, end: Int) {
        let all = headings(body)
        let wanted = key(heading)
        let found = all.filter { key($0.title) == wanted }
        guard let match = found.first else { throw NoteEditError.noSection(heading) }
        guard found.count == 1 else { throw NoteEditError.ambiguousSection(heading, found.count) }
        let end = all.first { $0.line > match.line && $0.level <= match.level }?.line ?? lines(body).lines.count
        return (match.line, match.lastLine, end)
    }

    /// The heading line and everything under it.
    static func readSection(_ heading: String, in body: String) throws -> String {
        let r = try section(heading, in: body)
        let all = lines(body).lines
        return all[r.start..<r.end].joined(separator: "\n").trimmingCharacters(in: .newlines)
    }

    /// Keeps the heading and replaces what is under it, up to the next heading at its level or above.
    static func replaceSection(_ heading: String, in body: String, with content: String) throws -> String {
        let r = try section(heading, in: body)
        let split = lines(body)
        let old = split.lines[(r.headingEnd + 1)..<r.end].joined(separator: "\n")
        if holdsSecret(old) { throw NoteEditError.holdsSecret }
        var out = Array(split.lines[...r.headingEnd])
        let text = content.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .newlines)
        if !text.isEmpty {
            out.append("")
            out.append(contentsOf: text.components(separatedBy: "\n"))
        }
        if r.end < split.lines.count {
            out.append("")
            out.append(contentsOf: split.lines[r.end...])
        }
        return join(out, trailingNewline: split.trailingNewline || r.end >= split.lines.count)
    }

    // MARK: Replace and append

    /// Replaces `old` with `new`. `old` must appear exactly once.
    static func replace(_ old: String, with new: String, in body: String) throws -> String {
        guard !old.isEmpty else { throw NoteEditError.noMatch }
        var count = 0
        var searchRange = body.startIndex..<body.endIndex
        var first: Range<String.Index>?
        while let r = body.range(of: old, range: searchRange) {
            count += 1
            if first == nil { first = r }
            searchRange = r.upperBound..<body.endIndex
        }
        guard let first else { throw NoteEditError.noMatch }
        guard count == 1 else { throw NoteEditError.ambiguousMatch(count) }
        return body.replacingCharacters(in: first, with: new)
    }

    private static let listItemRE = try! NSRegularExpression(pattern: #"^\s*(?:[-*+]|\d+[.)])\s"#)

    private static func isListItem(_ line: String?) -> Bool {
        guard let line else { return false }
        return listItemRE.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) != nil
    }

    /// Adds text at the end. A list item added under a list joins it; anything else starts a new paragraph.
    static func append(_ text: String, to body: String) throws -> String {
        let addition = text.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .newlines)
        guard !addition.trimmingCharacters(in: .whitespaces).isEmpty else { throw NoteEditError.noText }
        let base = body.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression)
        guard !base.isEmpty else { return addition + "\n" }
        let joinsList = isListItem(base.components(separatedBy: "\n").last) && isListItem(addition.components(separatedBy: "\n").first)
        return base + (joinsList ? "\n" : "\n\n") + addition + "\n"
    }

    // MARK: Capture

    /// The title a heading at the top of `text` already gives, if any.
    static func leadingHeading(_ text: String) -> String? {
        guard let first = text.components(separatedBy: "\n").first(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) else { return nil }
        let ns = first as NSString
        guard let m = headingRE.firstMatch(in: first, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let title = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespaces)
        return title.isEmpty ? nil : title
    }

    static let fallbackTitleLength = 60
    static let untitledCapture = "Quick note"

    /// A title from the first line, for when Apple Intelligence is off or has no answer.
    static func fallbackTitle(_ text: String) -> String {
        let first = text.components(separatedBy: "\n").first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        var t = first.replacingOccurrences(of: #"^\s*(?:#{1,6}\s+|[-*+]\s+(?:\[[ xX]\]\s+)?|>\s*|\d+[.)]\s+)"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        if t.count > fallbackTitleLength {
            let cut = String(t.prefix(fallbackTitleLength))
            t = cut.range(of: " ", options: .backwards).map { String(cut[..<$0.lowerBound]) } ?? cut
        }
        t = t.trimmingCharacters(in: CharacterSet(charactersIn: " .,;:-"))
        return t.isEmpty ? untitledCapture : t
    }

    /// A captured note: the text under a title heading, unless the text starts with its own heading.
    static func captureBody(_ text: String, title: String) -> String {
        let body = text.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if leadingHeading(body) != nil { return body + "\n" }
        return "# \(title)\n\n\(body)\n"
    }
}
