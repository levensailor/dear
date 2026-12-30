import Foundation

/// Static checks for SKILL.md lines. Same rules as `web/src/skillChecks.ts`, from `shared/skill-checks.json`.
/// Runs on the device only, never changes the note, and never blocks the skill.
enum SkillCheck {
    struct Rule: Decodable {
        var id: String
        var reason: String
        var patterns: [String]
    }

    struct Finding: Hashable {
        var line: Int
        var rule: String
        var reason: String
        var text: String
    }

    struct ReviewLine: Hashable, Identifiable {
        var line: Int
        var text: String
        var reasons: [String]
        var id: Int { line }
    }

    private struct File: Decodable { var rules: [Rule] }

    private struct Compiled {
        let rule: Rule
        let patterns: [NSRegularExpression]
    }

    static let rules: [Rule] = {
        let url = Bundle.main.url(forResource: "skill-checks", withExtension: "json")
            ?? Bundle.main.url(forResource: "skill-checks", withExtension: "json", subdirectory: "shared")
        guard let url, let data = try? Data(contentsOf: url), let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        return file.rules
    }()

    private static let compiled = compile(rules)
    private static let cache: NSCache<NSString, Box> = {
        let cache = NSCache<NSString, Box>()
        cache.countLimit = 300
        return cache
    }()

    private final class Box {
        let findings: [Finding]
        init(_ findings: [Finding]) { self.findings = findings }
    }

    private static func compile(_ rules: [Rule]) -> [Compiled] {
        rules.map { rule in
            Compiled(rule: rule, patterns: rule.patterns.compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) })
        }
    }

    /// Each line that matches a rule, ordered by line and then by rule.
    static func findings(in text: String) -> [Finding] {
        let key = text as NSString
        if let known = cache.object(forKey: key) { return known.findings }
        let found = findings(in: text, compiled: compiled)
        cache.setObject(Box(found), forKey: key)
        return found
    }

    static func findings(in text: String, rules: [Rule]) -> [Finding] {
        findings(in: text, compiled: compile(rules))
    }

    /// The findings grouped by line, for the skill view and the tile badge.
    static func review(_ text: String) -> [ReviewLine] {
        var lines: [ReviewLine] = []
        for finding in findings(in: text) {
            if lines.last?.line == finding.line {
                lines[lines.count - 1].reasons.append(finding.reason)
            } else {
                lines.append(ReviewLine(line: finding.line, text: finding.text, reasons: [finding.reason]))
            }
        }
        return lines
    }

    static func linesToReview(_ count: Int) -> String {
        count == 1 ? "1 line to review" : "\(count) lines to review"
    }

    /// Tile and review-panel data for one skill. Rebuilt only when that skill's text changes.
    struct Card: Equatable {
        var title: String
        var icon: String?
        var review: Int
        var lines: [ReviewLine]
        var body: String
    }

    @MainActor private static var cards: [UUID: Card] = [:]

    /// Name, icon, and lines to review for a skill tile. A click that does not change the text reuses the last card.
    @MainActor static func card(id: UUID, title: String, body: String, linkName: String?) -> Card {
        if let known = cards[id], known.body == body { return known }
        let lines = review(body)
        let card = Card(
            title: frontMatter("name", in: body) ?? linkName ?? title,
            icon: frontMatter("icon", in: body),
            review: lines.count,
            lines: lines,
            body: body
        )
        cards[id] = card
        return card
    }

    /// Reads one front-matter field. Skill tiles use this so a click does not reparse every SKILL.md.
    private static func frontMatter(_ key: String, in body: String) -> String? {
        guard let block = body.range(of: #"\A---\r?\n([\s\S]*?)\r?\n---"#, options: .regularExpression) else { return nil }
        let start = body.index(block.lowerBound, offsetBy: body[block.lowerBound...].hasPrefix("---\r\n") ? 5 : 4)
        let prefix = key + ":"
        for line in body[start..<block.upperBound].split(whereSeparator: \.isNewline).dropLast() {
            let text = String(line)
            guard text.hasPrefix(prefix) else { continue }
            var value = text.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
            if (value.hasPrefix("\"") && value.hasSuffix("\"") && value.count >= 2) || (value.hasPrefix("'") && value.hasSuffix("'") && value.count >= 2) {
                value = String(value.dropFirst().dropLast())
            }
            if value.isEmpty || value == ">" || value == "|" { return nil }
            return String(value)
        }
        return nil
    }

    private static func findings(in text: String, compiled: [Compiled]) -> [Finding] {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        var out: [Finding] = []
        for (index, line) in lines.enumerated() {
            let range = NSRange(line.startIndex..., in: line)
            for entry in compiled where entry.patterns.contains(where: { $0.firstMatch(in: line, range: range) != nil }) {
                out.append(Finding(line: index + 1, rule: entry.rule.id, reason: entry.rule.reason, text: line.trimmingCharacters(in: .whitespaces)))
            }
        }
        return out
    }
}
