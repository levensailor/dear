import Foundation

enum CodeRole: String, CaseIterable, Codable, Hashable, Sendable {
    case keyword
    case string
    case number
    case comment
    case title
    case type
    case attribute
    case meta
}

struct CodeLanguage: Codable, Hashable, Sendable {
    let id: String
    let name: String
    let aliases: [String]
    let extensions: [String]
}

struct CodeLanguageCatalogFile: Codable {
    let languages: [CodeLanguage]
}

struct CodeRoleSpec: Codable {
    let themeField: String
}

struct CodeRolesFile: Codable {
    let roles: [String: CodeRoleSpec]
    let scopes: [String: String]
}

final class CodeCatalog: @unchecked Sendable {
    static let shared = CodeCatalog()

    let languages: [CodeLanguage]
    let roleThemeFields: [CodeRole: String]
    private let aliasToID: [String: String]
    private let idToLang: [String: CodeLanguage]
    private let scopeToRoleMap: [String: CodeRole]

    init(bundle: Bundle? = nil) {
        let bundles = [bundle, Bundle.main, Bundle(for: CodeCatalog.self)].compactMap { $0 }
        let langData = Self.loadResource(name: "code-languages", ext: "json", bundles: bundles)
        let roleData = Self.loadResource(name: "code-roles", ext: "json", bundles: bundles)

        let decodedLangs = langData.flatMap { try? JSONDecoder().decode(CodeLanguageCatalogFile.self, from: $0) }?.languages ?? []
        self.languages = decodedLangs

        var aliasMap: [String: String] = [:]
        var idMap: [String: CodeLanguage] = [:]
        for lang in decodedLangs {
            idMap[lang.id] = lang
            aliasMap[lang.id.lowercased()] = lang.id
            aliasMap[lang.name.lowercased()] = lang.id
            for alias in lang.aliases {
                aliasMap[alias.lowercased()] = lang.id
            }
        }
        self.aliasToID = aliasMap
        self.idToLang = idMap

        let decodedRoles = roleData.flatMap { try? JSONDecoder().decode(CodeRolesFile.self, from: $0) }
        var fields: [CodeRole: String] = [
            .keyword: "accent",
            .string: "tag",
            .number: "link",
            .comment: "secondary",
            .title: "code",
            .type: "heading",
            .attribute: "quote",
            .meta: "text",
        ]
        if let rawRoles = decodedRoles?.roles {
            for (k, v) in rawRoles {
                if let role = CodeRole(rawValue: k) { fields[role] = v.themeField }
            }
        }
        self.roleThemeFields = fields

        var scopes: [String: CodeRole] = [:]
        if let rawScopes = decodedRoles?.scopes {
            for (k, v) in rawScopes {
                if let role = CodeRole(rawValue: v) { scopes[k] = role }
            }
        }
        self.scopeToRoleMap = scopes
    }

    private static func loadResource(name: String, ext: String, bundles: [Bundle]) -> Data? {
        for b in bundles {
            if let url = b.url(forResource: name, withExtension: ext), let data = try? Data(contentsOf: url) {
                return data
            }
        }
        return nil
    }

    func canonicalLanguage(_ raw: String) -> String {
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
            .first
            .map(String.init) ?? ""
        if token.isEmpty { return "" }
        let lower = token.lowercased()
        return aliasToID[lower] ?? lower
    }

    func displayName(for id: String) -> String {
        let canonical = canonicalLanguage(id)
        if canonical.isEmpty { return "Plain Text" }
        return idToLang[canonical]?.name ?? canonical
    }

    func scopeToRole(_ className: String) -> CodeRole? {
        for token in className.split(whereSeparator: { $0.isWhitespace }) {
            let s = String(token)
            guard s.hasPrefix("hljs-") else { continue }
            let scope = String(s.dropFirst(5))
            if let exact = scopeToRoleMap[scope] { return exact }
            let base = scope.split(whereSeparator: { $0 == "_" || $0 == "." || $0 == "-" }).first.map(String.init) ?? scope
            if let fallback = scopeToRoleMap[base] { return fallback }
        }
        return nil
    }
}

struct FencedCodeBlock: Equatable, Sendable {
    let fenceChar: Character
    let fenceLength: Int
    let indent: Int
    let info: String
    let language: String
    let content: String
    let copyText: String
    let blockRange: NSRange
    let contentRange: NSRange
}

enum CodeBlocks {
    static func parse(_ markdown: String, catalog: CodeCatalog = .shared) -> [FencedCodeBlock] {
        var blocks: [FencedCodeBlock] = []
        let ns = markdown as NSString
        var offset = 0

        struct OpenFence {
            let fenceChar: Character
            let fenceLength: Int
            let indent: Int
            let info: String
            let startOffset: Int
            let contentStartOffset: Int
            var contentLines: [String]
        }
        var open: OpenFence?

        let lines = markdown.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        for (i, line) in lines.enumerated() {
            let lineUTF16 = (line as NSString).length
            let lineStart = offset
            let lineEnd = offset + lineUTF16
            let nextOffset = i + 1 < lines.count ? lineEnd + 1 : lineEnd

            if open == nil {
                if let match = matchOpeningFence(line) {
                    open = OpenFence(
                        fenceChar: match.char,
                        fenceLength: match.length,
                        indent: match.indent,
                        info: match.info,
                        startOffset: lineStart,
                        contentStartOffset: nextOffset,
                        contentLines: []
                    )
                }
            } else if var current = open {
                if isClosingFence(line, char: current.fenceChar, minLength: current.fenceLength) {
                    let rawContent = current.contentLines.joined(separator: "\n")
                    let contentEnd = max(current.contentStartOffset, lineStart - 1)
                    blocks.append(FencedCodeBlock(
                        fenceChar: current.fenceChar,
                        fenceLength: current.fenceLength,
                        indent: current.indent,
                        info: current.info,
                        language: catalog.canonicalLanguage(current.info),
                        content: rawContent,
                        copyText: stripCommonIndent(rawContent, maxIndent: current.indent),
                        blockRange: NSRange(location: current.startOffset, length: lineEnd - current.startOffset),
                        contentRange: NSRange(location: current.contentStartOffset, length: max(0, contentEnd - current.contentStartOffset))
                    ))
                    open = nil
                } else {
                    current.contentLines.append(line)
                    open = current
                }
            }
            offset = nextOffset
        }

        if let current = open {
            let rawContent = current.contentLines.joined(separator: "\n")
            blocks.append(FencedCodeBlock(
                fenceChar: current.fenceChar,
                fenceLength: current.fenceLength,
                indent: current.indent,
                info: current.info,
                language: catalog.canonicalLanguage(current.info),
                content: rawContent,
                copyText: stripCommonIndent(rawContent, maxIndent: current.indent),
                blockRange: NSRange(location: current.startOffset, length: ns.length - current.startOffset),
                contentRange: NSRange(location: current.contentStartOffset, length: max(0, ns.length - current.contentStartOffset))
            ))
        }
        return blocks
    }

    static func wrapInFence(_ code: String, language: String? = nil, catalog: CodeCatalog = .shared) -> String {
        var clean = code.replacingOccurrences(of: "\r\n", with: "\n")
        if clean.hasSuffix("\n") { clean.removeLast() }
        var longest = 2
        var run = 0
        for ch in clean {
            if ch == "`" {
                run += 1
                if run > longest { longest = run }
            } else {
                run = 0
            }
        }
        let fence = String(repeating: "`", count: longest + 1)
        let lang = language.map { MarkdownFence.language($0, catalog: catalog) } ?? ""
        return "\(fence)\(lang)\n\(clean)\n\(fence)"
    }

    static func caretInsideFence(_ markdown: String, at location: Int, catalog: CodeCatalog = .shared) -> Bool {
        parse(markdown, catalog: catalog).contains { block in
            location >= block.contentRange.location && location <= NSMaxRange(block.blockRange)
        }
    }

    private static func matchOpeningFence(_ line: String) -> (indent: Int, char: Character, length: Int, info: String)? {
        var idx = line.startIndex
        var indent = 0
        while idx < line.endIndex && line[idx] == " " {
            indent += 1
            idx = line.index(after: idx)
        }
        guard idx < line.endIndex, line[idx] == "`" || line[idx] == "~" else { return nil }
        let ch = line[idx]
        var len = 0
        while idx < line.endIndex && line[idx] == ch {
            len += 1
            idx = line.index(after: idx)
        }
        guard len >= 3 else { return nil }
        let info = String(line[idx...]).trimmingCharacters(in: .whitespaces)
        if ch == "`" && info.contains("`") { return nil }
        return (indent, ch, len, info)
    }

    private static func isClosingFence(_ line: String, char: Character, minLength: Int) -> Bool {
        var idx = line.startIndex
        while idx < line.endIndex && line[idx] == " " {
            idx = line.index(after: idx)
        }
        var len = 0
        while idx < line.endIndex && line[idx] == char {
            len += 1
            idx = line.index(after: idx)
        }
        guard len >= minLength else { return false }
        while idx < line.endIndex {
            if !line[idx].isWhitespace { return false }
            idx = line.index(after: idx)
        }
        return true
    }

    private static func stripCommonIndent(_ text: String, maxIndent: Int) -> String {
        guard maxIndent > 0 else { return text }
        return text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            var idx = line.startIndex
            var count = 0
            while count < maxIndent && idx < line.endIndex && line[idx] == " " {
                count += 1
                idx = line.index(after: idx)
            }
            return String(line[idx...])
        }.joined(separator: "\n")
    }
}
