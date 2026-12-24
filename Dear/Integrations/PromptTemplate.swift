import Foundation

/// Prompt notes: a `# Title` heading over a template with `{{name}}` variables.
/// Same rules as `web/src/prompts.ts`, checked by `shared/prompt-fixtures.json`.
enum PromptTemplate {
    static let untitled = "Untitled prompt"

    struct Prompt: Equatable {
        var title: String
        var template: String
    }

    private static let variable = try! NSRegularExpression(pattern: #"\{\{\s*([^{}\r\n]+?)\s*\}\}"#)
    private static let heading = #"^#{1,6}(?:\s+|$)"#

    static func isRoot(_ folder: String) -> Bool {
        folder.range(of: #"^Prompts(?: \d+)?$"#, options: .regularExpression) != nil
    }

    static func isTree(_ folder: String) -> Bool {
        guard let top = folder.split(separator: "/").first else { return false }
        return isRoot(String(top))
    }

    /// Each `{{name}}` once, in the order it first appears.
    static func variables(_ template: String) -> [String] {
        var names: [String] = []
        for (_, name) in matches(template) where !name.isEmpty && !names.contains(name) {
            names.append(name)
        }
        return names
    }

    /// Fills every `{{name}}` that has a value. One without a value stays as written.
    static func fill(_ template: String, values: [String: String]) -> String {
        var result = ""
        var cursor = template.startIndex
        for (range, name) in matches(template) {
            result += template[cursor..<range.lowerBound]
            if !name.isEmpty, let value = values[name], !value.isEmpty {
                result += value
            } else {
                result += template[range]
            }
            cursor = range.upperBound
        }
        result += template[cursor...]
        return result
    }

    static func body(title: String, template: String, results: String = "") -> String {
        let name = title.replacingOccurrences(of: #"[\r\n]+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let base = "# \(name.isEmpty ? untitled : name)\n\n\(template.replacingOccurrences(of: "\r\n", with: "\n"))"
        let saved = results.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !saved.isEmpty else { return base }
        return "\(trimmedEnd(base))\n\n## Results\n\n\(saved)"
    }

    static func read(title: String, body: String) -> Prompt {
        let parts = lines(body)
        let fallback = title == "Untitled" ? "" : title
        let name = parts.title.isEmpty ? fallback : parts.title
        return Prompt(title: name.isEmpty ? untitled : name, template: trimmedEnd(parts.template.joined(separator: "\n")))
    }

    // MARK: Results

    /// A copy made this long after a prompt copy can still be saved as that prompt's result.
    static let resultWindow: TimeInterval = 10 * 60
    /// Shorter copies are treated as a name or a link, not an answer.
    static let resultMinLength = 80

    /// Saved answers under the prompt's `## Results` heading, newest first.
    static func results(_ body: String) -> String {
        lines(body).results.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// One saved answer, with the values that produced it, placed above the earlier ones.
    static func addResult(_ previous: String, stamp: String, values: [(String, String)], text: String) -> String {
        var lines = ["### \(stamp)"]
        let shown = values.filter { !$0.1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.map { name, value in
            "- **\(name)**: \(value.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces))"
        }
        if !shown.isEmpty { lines.append(""); lines.append(contentsOf: shown) }
        lines.append("")
        lines.append(text.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines))
        let entry = lines.joined(separator: "\n")
        let earlier = previous.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return earlier.isEmpty ? entry : "\(entry)\n\n\(earlier)"
    }

    /// The newest long copy made within the window after a prompt was copied, if any. Clips are newest first.
    static func resultCandidate(copied: String, at: Date, clips: [(text: String, date: Date)]) -> String? {
        let sent = copied.trimmingCharacters(in: .whitespacesAndNewlines)
        for clip in clips {
            let text = clip.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let gap = clip.date.timeIntervalSince(at)
            guard gap > 0, gap <= resultWindow, text.utf16.count >= resultMinLength, text != sent else { continue }
            return text
        }
        return nil
    }

    // MARK: Fill from Clipboard

    enum ClipKind: String { case email, url, error, code }

    /// What kind of clipboard text a variable wants, from its name.
    static func clipKind(_ name: String) -> ClipKind? {
        let key = name.lowercased()
        if key.range(of: "e-?mail", options: .regularExpression) != nil { return .email }
        if key.range(of: "url|link|href|website", options: .regularExpression) != nil { return .url }
        if key.range(of: "error|exception|traceback|stack|crash", options: .regularExpression) != nil { return .error }
        if key.range(of: "code|snippet|diff", options: .regularExpression) != nil { return .code }
        return nil
    }

    static func clipFits(_ kind: ClipKind, _ text: String) -> Bool {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        func has(_ pattern: String) -> Bool { value.range(of: pattern, options: .regularExpression) != nil }
        switch kind {
        case .email: return has(#"^[^\s@]+@[^\s@]+\.[A-Za-z]{2,}$"#)
        case .url: return has(#"(?i)^https?://\S+$"#)
        case .error: return has(#"(?i)(error|exception|traceback|panic|fatal|failed)\b"#)
        case .code: return value.contains("\n") && has(#"(?m)[{};]|=>|^\s*(def|func|function|class|import|const|let|var|return)\b"#)
        }
    }

    /// The newest clipboard text that fits a variable's name. Texts are newest first.
    static func clip(for name: String, in texts: [String]) -> String? {
        guard let kind = clipKind(name) else { return nil }
        return texts.first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && clipFits(kind, $0) }?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func lines(_ body: String) -> (title: String, template: [String], results: [String]) {
        let text = body.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        func blank(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespaces).isEmpty }
        var name = ""
        var start = lines.firstIndex { !blank($0) } ?? lines.count
        if let title = MarkdownTree.leadingHeading(lines) {
            let first = lines[title.lowerBound].trimmingCharacters(in: .whitespaces)
            name = title.count == 1 ? first.replacingOccurrences(of: heading, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces) : first
            start = title.upperBound + 1
        }
        while start < lines.count, blank(lines[start]) { start += 1 }
        guard let split = MarkdownTree.headings(text).first(where: { $0.level == 2 && $0.text == "Results" && $0.lines.lowerBound >= start }) else {
            return (name, Array(lines[start...]), [])
        }
        return (name, Array(lines[start..<split.lines.lowerBound]), Array(lines[(split.lines.upperBound + 1)...]))
    }

    private static func trimmedEnd(_ text: String) -> String {
        var text = text
        while let last = text.last, last.isWhitespace { text.removeLast() }
        return text
    }

    private static func matches(_ text: String) -> [(range: Range<String.Index>, name: String)] {
        variable.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let whole = Range(match.range, in: text), let inner = Range(match.range(at: 1), in: text) else { return nil }
            return (whole, text[inner].trimmingCharacters(in: .whitespaces))
        }
    }
}
