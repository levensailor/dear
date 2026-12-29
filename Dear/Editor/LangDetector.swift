import Foundation

/// Pattern scores from https://github.com/ts95/lang-detector
enum LangDetector {
    struct Hit {
        let language: String
        let fence: String
        let points: Int
    }

    private struct File: Decodable {
        let languages: [Language]
    }

    private struct Language: Decodable {
        let name: String
        let fence: String
        let checkers: [Checker]
    }

    private struct Checker: Decodable {
        let pattern: String
        let points: Int
        let nearTop: Bool?
    }

    private struct CompiledChecker {
        let regex: NSRegularExpression
        let points: Int
        let nearTop: Bool
    }

    private struct CompiledLanguage {
        let name: String
        let fence: String
        let checkers: [CompiledChecker]
    }

    private static let compiled: [CompiledLanguage] = {
        let bundles = [Bundle.main, Bundle(for: BundleToken.self)]
        guard let data = bundles.lazy.compactMap({ $0.url(forResource: "lang-detector", withExtension: "json") }).first.flatMap({ try? Data(contentsOf: $0) }),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        return file.languages.map { language in
            CompiledLanguage(
                name: language.name,
                fence: language.fence,
                checkers: language.checkers.compactMap { checker in
                    guard let regex = try? NSRegularExpression(pattern: checker.pattern) else { return nil }
                    return CompiledChecker(regex: regex, points: checker.points, nearTop: checker.nearTop ?? false)
                }
            )
        }
    }()

    final class BundleToken {}

    private static func nearTop(_ index: Int, lineCount: Int) -> Bool {
        if lineCount <= 10 { return true }
        return Double(index) < Double(lineCount) / 10
    }

    private static func points(for line: String, checkers: [CompiledChecker]) -> Int {
        let ns = line as NSString
        let range = NSRange(location: 0, length: ns.length)
        return checkers.reduce(0) { total, checker in
            checker.regex.firstMatch(in: line, range: range) == nil ? total : total + checker.points
        }
    }

    static func detect(_ snippet: String) -> Hit {
        var lines = snippet
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\n{2,}", with: "\n", options: .regularExpression)
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        if lines.count > 500 {
            let step = Int(ceil(Double(lines.count) / 500))
            lines = lines.enumerated().compactMap { index, line in
                nearTop(index, lineCount: lines.count) || index % step == 0 ? line : nil
            }
        }

        var best = Hit(language: "Unknown", fence: "", points: 1)
        let lineCount = lines.count
        for language in compiled {
            var total = 0
            for (index, line) in lines.enumerated() {
                let checkers = nearTop(index, lineCount: lineCount)
                    ? language.checkers
                    : language.checkers.filter { !$0.nearTop }
                total += points(for: line, checkers: checkers)
            }
            if total > best.points {
                best = Hit(language: language.name, fence: language.fence, points: total)
            }
        }
        return best
    }
}

enum MarkdownFence {
    private struct File: Decodable {
        let languages: [String]
        let fromCatalog: [String: String]
    }

    private static let loaded: File = {
        let bundles = [Bundle.main, Bundle(for: LangDetector.BundleToken.self)]
        guard let data = bundles.lazy.compactMap({ $0.url(forResource: "markdown-fence-languages", withExtension: "json") }).first.flatMap({ try? Data(contentsOf: $0) }),
              let file = try? JSONDecoder().decode(File.self, from: data) else {
            return File(languages: [], fromCatalog: [:])
        }
        return file
    }()

    private static let supported = Set(loaded.languages)

    static func language(_ raw: String?, catalog: CodeCatalog = .shared) -> String {
        let token = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
            .first
            .map(String.init) ?? ""
        if token.isEmpty { return "" }
        let lower = token.lowercased()
        if supported.contains(lower) { return lower }
        let canonical = catalog.canonicalLanguage(lower)
        if let mapped = loaded.fromCatalog[canonical] { return mapped }
        return supported.contains(canonical) ? canonical : canonical
    }
}
