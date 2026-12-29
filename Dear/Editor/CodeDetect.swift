import Foundation

enum CodeDetect {
    private static func re(_ pattern: String, _ options: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    private static let fencePrefix = re("^(`{3,}|~{3,})")
    private static let singleURL = re("^https?://\\S+$")
    private static let shebang = re("^#!\\s*/")
    private static let keywordLine = re("^\\s*(import\\s|export\\s|from\\s+\\S+\\s+import|package\\s+\\w|func\\s|fn\\s|def\\s|class\\s|struct\\s|enum\\s|interface\\s|type\\s+\\w+\\s*=|const\\s|let\\s|var\\s|public\\s|private\\s|SELECT\\s|FROM\\s|WHERE\\s|ORDER\\s+BY\\s|GROUP\\s+BY\\s|INSERT\\s|UPDATE\\s|DELETE\\s|CREATE\\s+TABLE|set\\s+-[euo]|if\\s*\\(|for\\s*\\(|while\\s*\\(|return\\s)", [.caseInsensitive])
    private static let braceEOL = re("[{};]\\s*$")
    private static let operators = re("(=>|->|::|===|!==|\\|\\||&&)")
    private static let xmlStart = re("^\\s*</?[a-zA-Z][\\w-]*(\\s|>)")
    private static let xmlEnd = re("</[a-zA-Z][\\w-]*>\\s*$")
    private static let indentedCode = re("^( {2,}|\\t)[^\\s-*+]")
    private static let proseSentence = re("^[A-Z][a-z]+(\\s+[a-zA-Z0-9,'\"-]+){5,}[.!?]$")

    private static func matches(_ regex: NSRegularExpression, _ text: String) -> Bool {
        let ns = text as NSString
        return regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) != nil
    }

    static func isLikelyCode(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        if matches(fencePrefix, trimmed) { return false }
        if matches(singleURL, trimmed) { return false }

        let lines = trimmed.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if let first = lines.first, matches(shebang, first) { return true }

        if (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) || (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")) {
            if let data = trimmed.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data),
               obj is [String: Any] || obj is [Any] {
                return true
            }
        }

        var score = 0
        let keywordCount = lines.filter { matches(keywordLine, $0) }.count
        if keywordCount >= 1 { score += 2 }
        if keywordCount >= 2 { score += 2 }

        let braceCount = lines.filter { matches(braceEOL, $0) }.count
        if braceCount >= 2 { score += 2 }
        if matches(operators, trimmed) { score += 2 }
        if matches(xmlStart, trimmed) && matches(xmlEnd, trimmed) { score += 3 }

        let indentCount = lines.filter { matches(indentedCode, $0) }.count
        if indentCount >= 2 && lines.count >= 3 { score += 1 }

        let proseCount = lines.filter { matches(proseSentence, $0.trimmingCharacters(in: .whitespaces)) }.count
        if proseCount >= 1 && braceCount == 0 && keywordCount == 0 { score -= 3 }

        let detected = LangDetector.detect(trimmed)
        if detected.language != "Unknown" && detected.points >= 6 { score += 2 }

        return score >= 3
    }

    /// Markdown for a paste that is code, or nil when the paste should stay plain text.
    static func pastedMarkdown(_ text: String, catalog: CodeCatalog = .shared) -> String? {
        guard isLikelyCode(text) else { return nil }
        return CodeBlocks.wrapInFence(text, language: detectLanguage(text, catalog: catalog), catalog: catalog)
    }

    static func detectLanguage(_ text: String, catalog: CodeCatalog = .shared) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let firstLine = trimmed.split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""

        if firstLine.hasPrefix("#!") {
            if matches(re("\\b(bash|sh|zsh)\\b"), firstLine) { return "bash" }
            if matches(re("\\bpython[0-9.]*\\b"), firstLine) { return "python" }
            if matches(re("\\bnode\\b"), firstLine) { return "javascript" }
            if matches(re("\\bruby\\b"), firstLine) { return "ruby" }
            if matches(re("\\bperl\\b"), firstLine) { return "perl" }
            if matches(re("\\bphp\\b"), firstLine) { return "php" }
        }

        if (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) || (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")) {
            if let data = trimmed.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data),
               obj is [String: Any] || obj is [Any] {
                return "json"
            }
        }

        if matches(re("^\\s*import\\s+(SwiftUI|Foundation|UIKit|AppKit)\\b", [.anchorsMatchLines]), trimmed)
            || matches(re("\\bsome\\s+View\\b"), trimmed) { return "swift" }
        if matches(re("^\\s*package\\s+\\w+\\s*$", [.anchorsMatchLines]), trimmed)
            && matches(re("\\bfunc\\s+\\w+\\s*\\("), trimmed) { return "go" }
        if matches(re("\\bfn\\s+\\w+\\s*\\("), trimmed)
            && (matches(re("\\blet\\s+(mut\\s+)?\\w+"), trimmed) || matches(re("println!|vec!"), trimmed)) { return "rust" }
        if matches(re("^\\s*(SELECT|INSERT\\s+INTO|UPDATE\\s+\\w+\\s+SET|DELETE\\s+FROM|CREATE\\s+TABLE)\\b", [.caseInsensitive, .anchorsMatchLines]), trimmed) { return "sql" }
        if matches(re("^\\s*(export\\s+)?(function|const|interface|type)\\s+\\w+.*:\\s*(string|number|boolean|void|unknown|any)\\b", [.anchorsMatchLines]), trimmed) { return "typescript" }
        if matches(re("^\\s*def\\s+\\w+\\s*\\([^)]*\\)\\s*:", [.anchorsMatchLines]), trimmed) { return "python" }
        if matches(re("^\\s*set\\s+-[euo]+", [.anchorsMatchLines]), trimmed)
            || matches(re("\\b(fi|done|esac)\\s*$", [.anchorsMatchLines]), trimmed) { return "bash" }

        let detected = LangDetector.detect(trimmed)
        if detected.language != "Unknown" && detected.points > 1 {
            return detected.fence
        }

        if let auto = CodeTokenizer.shared.highlightAuto(trimmed) {
            return catalog.canonicalLanguage(auto)
        }
        return nil
    }
}
