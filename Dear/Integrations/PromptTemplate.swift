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
    private static let heading = #"^#{1,6}\s+"#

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

    static func body(title: String, template: String) -> String {
        let name = title.replacingOccurrences(of: #"[\r\n]+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "# \(name.isEmpty ? untitled : name)\n\n\(template.replacingOccurrences(of: "\r\n", with: "\n"))"
    }

    static func read(title: String, body: String) -> Prompt {
        var lines = body.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        func dropBlank() { while let first = lines.first, first.trimmingCharacters(in: .whitespaces).isEmpty { lines.removeFirst() } }
        dropBlank()
        var name = title == "Untitled" ? "" : title
        if let first = lines.first?.trimmingCharacters(in: .whitespaces), first.range(of: heading, options: .regularExpression) != nil {
            lines.removeFirst()
            let text = first.replacingOccurrences(of: heading, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
            if !text.isEmpty { name = text }
        }
        dropBlank()
        var template = lines.joined(separator: "\n")
        while let last = template.last, last.isWhitespace { template.removeLast() }
        return Prompt(title: name.isEmpty ? untitled : name, template: template)
    }

    private static func matches(_ text: String) -> [(range: Range<String.Index>, name: String)] {
        variable.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let whole = Range(match.range, in: text), let inner = Range(match.range(at: 1), in: text) else { return nil }
            return (whole, text[inner].trimmingCharacters(in: .whitespaces))
        }
    }
}
