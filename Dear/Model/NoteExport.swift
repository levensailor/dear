import Foundation

/// A note as a file to keep or send: its Markdown with attached pictures carried inside, or a standalone HTML page.
/// Nothing exported reaches the network: pictures become data URLs, and the page's policy blocks every fetch.
enum NoteExport {
    enum Format: String, CaseIterable, Identifiable {
        case markdown, html, pdf

        var id: String { rawValue }
        var title: String {
            switch self {
            case .markdown: "Markdown"
            case .html: "HTML"
            case .pdf: "PDF"
            }
        }
        var fileExtension: String {
            switch self {
            case .markdown: "md"
            case .html: "html"
            case .pdf: "pdf"
            }
        }
    }

    /// What a masked secret reads as in an exported file.
    static let mask = "••••"
    static let contentPolicy = "default-src 'none'; img-src data:; style-src 'unsafe-inline'"

    private static let imageRE = try! NSRegularExpression(pattern: #"!\[((?:\\[^\n]|[^\]\\\n])*)\]\(([^)\n]+)\)"#)
    private static let fenceRE = try! NSRegularExpression(pattern: "^\\s*(```+|~~~+)")
    /// In-app links, and the second copy of each picture the editor keeps for editing.
    private static let editorOnlyRE = try! NSRegularExpression(pattern: " (?:href|src)=\"(?:\(MarkdownHTML.noteScheme)|\(MarkdownHTML.assetScheme)):[^\"]*\"| data-destination=\"data:[^\"]*\"")
    private static let mimeTypes = [
        "png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "gif": "image/gif",
        "webp": "image/webp", "heic": "image/heic", "tiff": "image/tiff", "bmp": "image/bmp",
    ]

    static func fileName(_ title: String, _ format: Format) -> String {
        let base = title.replacingOccurrences(of: #"[/:\\?*"<>|\r\n]"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(base.isEmpty ? "Note" : base).\(format.fileExtension)"
    }

    static func dataURL(_ data: Data, fileExtension: String) -> String? {
        guard let mime = mimeTypes[fileExtension.lowercased()] else { return nil }
        return "data:\(mime);base64,\(data.base64EncodedString())"
    }

    /// The note with each attached picture (`![](assets/photo.png)`) pointing at its data URL.
    /// `images` is keyed by lowercased file name, as the editor matches attachments.
    /// Pictures already stored as data URLs, pictures on the web, and code blocks stay as written.
    static func markdown(_ body: String, images: [String: String]) -> String {
        guard !images.isEmpty else { return body }
        var fence: String?
        return body.components(separatedBy: "\n").map { line in
            if let open = fence {
                if line.trimmingCharacters(in: .whitespaces).hasPrefix(open) { fence = nil }
                return line
            }
            let ns = line as NSString
            if let m = fenceRE.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                fence = ns.substring(with: m.range(at: 1))
                return line
            }
            return inlineImages(line, images)
        }.joined(separator: "\n")
    }

    private static func inlineImages(_ line: String, _ images: [String: String]) -> String {
        let out = NSMutableString(string: line)
        for m in imageRE.matches(in: line, range: NSRange(location: 0, length: out.length)).reversed() {
            let raw = out.substring(with: m.range(at: 2))
            let image = ImageLayout.split(raw)
            guard !image.src.hasPrefix("data:"), case .file(let path) = LinkTarget.destination(image.src),
                  let url = images[(path as NSString).lastPathComponent.lowercased()] else { continue }
            let box = image.box.map { " \"\($0.width) \($0.x) \($0.y)\"" } ?? ""
            out.replaceCharacters(in: m.range(at: 2), with: url + box)
        }
        return out as String
    }

    /// Replaces each secret with `mask`, longest first so a value inside another is not left half shown.
    static func masked(_ body: String, secrets: [String]) -> String {
        secrets.filter { !$0.isEmpty }.sorted { $0.count > $1.count }
            .reduce(body) { $0.replacingOccurrences(of: $1, with: mask) }
    }

    /// A standalone page rendered by `MarkdownHTML`, with the editor's handles and in-app links removed.
    /// Front matter shows as the editor's property strip, not as raw YAML.
    static func html(title: String, body: String, images: [String: String]) -> String {
        let source = markdown(body, images: images)
        let fragment = (MarkdownHTML.propertyStrip(source) + MarkdownHTML.fragment(FrontMatter.split(source).rest))
            .replacingOccurrences(of: "<i class=\"canvas-resize\" aria-label=\"Resize image\"></i>", with: "")
            .replacingOccurrences(of: " contenteditable=\"false\"", with: "")
            .replacingOccurrences(of: " draggable=\"false\"", with: "")
        let page = editorOnlyRE.stringByReplacingMatches(in: fragment, range: NSRange(location: 0, length: (fragment as NSString).length), withTemplate: "")
        return """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="\(contentPolicy)">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(MarkdownHTML.escape(title))</title>
        <style>\(css)</style></head>
        <body><article>
        \(page)</article></body></html>

        """
    }

    static let css = """
    :root { color-scheme: light; }
    body { margin: 0; padding: 32px 24px 48px; color: #222; background: #fff; font: 16px/1.5 -apple-system, system-ui, sans-serif; }
    article { max-width: 46em; margin: 0 auto; overflow-wrap: break-word; }
    h1, h2, h3, h4, h5, h6 { color: #111; line-height: 1.15; margin: 1.1em 0 .45em; break-after: avoid; }
    article > :first-child { margin-top: 0; }
    p, ul, ol, pre, table, blockquote { margin: 0 0 .9em; }
    a { color: #2F6F8F; } a.wiki { text-decoration-style: dotted; }
    code { font-family: ui-monospace, 'SF Mono', Menlo, monospace; font-size: .92em; background: #EEE; padding: .1em .3em; }
    pre { background: #EEE; padding: 12px 14px; border: 1px solid #222; overflow-x: auto; white-space: pre-wrap; line-height: 1.4; }
    pre code { padding: 0; background: none; }
    blockquote { padding: 0 1em; border-left: 3px solid #E61919; color: #777; }
    .canvas-image { display: block; position: static; max-width: 100%; margin: 0 0 .9em; break-inside: avoid; }
    .canvas-image img, img { display: block; max-width: 100%; height: auto; }
    table { border-collapse: collapse; } th, td { border: 1px solid #BBB; padding: 4px 10px; vertical-align: top; }
    th { background: #EEE; text-align: left; } tr { break-inside: avoid; }
    ul, ol { padding-left: 1.6em; } li.task { list-style: none; } li.task > input { margin: 0 .45em 0 -1.35em; }
    li.task.done > span { text-decoration: line-through; color: #888; }
    .tag, .front-matter-tag { color: #7A5AA6; } del { color: #888; }
    .front-matter { display: flex; flex-wrap: wrap; gap: .3em .9em; margin: 0 0 .9em; padding-bottom: .55em; border-bottom: 1px solid #DDD; color: #888; font-size: .85em; }
    .front-matter-key { font-weight: 700; color: #222; }
    hr { border: 0; border-top: 1px solid #888; opacity: .5; margin: 1.4em 0; }
    @media print { body { padding: 0; } pre { border-color: #888; } }
    """
}
