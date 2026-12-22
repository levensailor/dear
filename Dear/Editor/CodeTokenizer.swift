import Foundation
import JavaScriptCore

struct CodeToken: Equatable, Sendable {
    let range: NSRange
    let role: CodeRole
}

/// Runs the pinned highlight.js common-set bundle in JavaScriptCore, confined to a serial queue.
final class CodeTokenizer: @unchecked Sendable {
    static let shared = CodeTokenizer()
    static let enabledDefaultsKey = "dear.codeHighlight"

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledDefaultsKey) as? Bool ?? true
    }

    private let queue = DispatchQueue(label: "com.levensailor.dear.codeTokenizer", qos: .userInitiated)
    private var context: JSContext?
    private let catalog: CodeCatalog
    private let bundle: Bundle?

    init(bundle: Bundle? = nil, catalog: CodeCatalog = .shared) {
        self.bundle = bundle
        self.catalog = catalog
    }

    private func ensureContext() -> JSContext? {
        if let context { return context }
        let bundles = [bundle, Bundle.main, Bundle(for: CodeTokenizer.self)].compactMap { $0 }
        var script: String?
        for b in bundles {
            if let url = b.url(forResource: "highlight.min", withExtension: "js", subdirectory: "code")
                ?? b.url(forResource: "highlight.min", withExtension: "js"),
               let text = try? String(contentsOf: url, encoding: .utf8) {
                script = text
                break
            }
        }
        guard let script, let ctx = JSContext() else { return nil }
        ctx.evaluateScript(script)
        self.context = ctx
        return ctx
    }

    func tokenize(code: String, language: String) -> [CodeToken] {
        let canonical = catalog.canonicalLanguage(language)
        guard !canonical.isEmpty, canonical != "plaintext" else { return [] }
        return queue.sync {
            guard let ctx = ensureContext(),
                  let api = ctx.objectForKeyedSubscript("DearHighlight"),
                  let result = api.invokeMethod("highlight", withArguments: [code, canonical]),
                  let html = result.objectForKeyedSubscript("value")?.toString(),
                  !html.isEmpty else {
                return []
            }
            return Self.parseHighlightHTML(html, catalog: catalog)
        }
    }

    func highlightAuto(_ code: String) -> String? {
        queue.sync {
            guard let ctx = ensureContext(),
                  let api = ctx.objectForKeyedSubscript("DearHighlight"),
                  let result = api.invokeMethod("highlightAuto", withArguments: [code]),
                  let lang = result.objectForKeyedSubscript("language")?.toString(),
                  !lang.isEmpty else {
                return nil
            }
            return lang
        }
    }

    /// Parses highlight.js `<span class="hljs-...">...</span>` HTML into UTF-16 NSRange tokens.
    static func parseHighlightHTML(_ html: String, catalog: CodeCatalog = .shared) -> [CodeToken] {
        var tokens: [CodeToken] = []
        var stack: [CodeRole?] = []
        var utf16Offset = 0
        var i = html.startIndex

        while i < html.endIndex {
            if html[i] == "<" {
                guard let close = html[i...].firstIndex(of: ">") else { break }
                let tagContent = html[html.index(after: i)..<close]
                if tagContent.hasPrefix("/span") {
                    if !stack.isEmpty { stack.removeLast() }
                } else if tagContent.hasPrefix("span") {
                    var role: CodeRole? = nil
                    if let classRange = tagContent.range(of: "class=\"") {
                        let rest = tagContent[classRange.upperBound...]
                        if let quoteEnd = rest.firstIndex(of: "\"") {
                            let className = String(rest[..<quoteEnd])
                            role = catalog.scopeToRole(className)
                        }
                    }
                    stack.append(role)
                }
                i = html.index(after: close)
            } else {
                let nextTag = html[i...].firstIndex(of: "<") ?? html.endIndex
                let rawChunk = String(html[i..<nextTag])
                let decoded = decodeEntities(rawChunk)
                let len = (decoded as NSString).length
                if len > 0, let activeRole = stack.reversed().compactMap({ $0 }).first {
                    tokens.append(CodeToken(range: NSRange(location: utf16Offset, length: len), role: activeRole))
                }
                utf16Offset += len
                i = nextTag
            }
        }
        return tokens
    }

    private static func decodeEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return text
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#x27;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}
