import Foundation
import UniformTypeIdentifiers
import WebKit
#if canImport(UIKit)
import UIKit
#endif

extension WKWebView {
    /// Lets the pane fill show through the note so Appearance opacity can fade the page.
    func dearClearPageBackground() {
        #if os(macOS)
        setValue(false, forKey: "drawsBackground")
        #else
        isOpaque = false
        backgroundColor = .clear
        scrollView.backgroundColor = .clear
        #endif
        underPageBackgroundColor = .clear
    }
}

/// Serves `dear-asset:///<name>` from the note's attachments.
final class AssetSchemeHandler: NSObject, WKURLSchemeHandler {
    var files: [String: URL] = [:]
    private var stopped = Set<ObjectIdentifier>()

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, let file = files[url.lastPathComponent.lowercased()] else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        let id = ObjectIdentifier(task)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let data = try? Data(contentsOf: file)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.stopped.remove(id) == nil else { return }
                guard let data else { task.didFailWithError(URLError(.cannotOpenFile)); return }
                let mime = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
                task.didReceive(URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: nil))
                task.didReceive(data)
                task.didFinish()
            }
        }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) { stopped.insert(ObjectIdentifier(task)) }
}

/// Theme colors and the editor's font as CSS, then the document: editable on the Mac, read-only on the iPhone.
enum RenderedPage {
    private static func color(_ hex: String, _ fallback: String) -> String {
        hex.range(of: "^#[0-9A-Fa-f]{3,8}$", options: .regularExpression) != nil ? hex : fallback
    }

    static func fontFamily(_ name: String) -> String {
        switch name {
        case "System", "": "-apple-system, system-ui, sans-serif"
        case "Mono": "ui-monospace, 'SF Mono', Menlo, monospace"
        case "Serif": "ui-serif, 'New York', Georgia, serif"
        default: "'\(name.filter { !"'\"\\;{}<>".contains($0) })', -apple-system, system-ui, sans-serif"
        }
    }

    private static func page(css: String, body: String, needs: RichRender.Needs) -> String {
        """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src \(MarkdownHTML.assetScheme): data:; \(RichRender.policy)">
        \(RichRender.head(needs))<style>\(css)</style></head>
        <body>\(body)</body></html>
        """
    }

    static func html(text: String, style: EditorStyle, generation: String) -> String {
        let body = MarkdownHTML.editableBody(text)
        return page(css: css(style), body: """
            \(MarkdownHTML.propertyStrip(text))<article id="doc" aria-label="Markdown document" role="textbox" aria-multiline="true" contenteditable="true" data-generation="\(generation)" data-title-prefix="\(MarkdownHTML.attr(body.titlePrefix))" data-trailing="\(MarkdownHTML.attr(body.trailing))">\(body.html)</article>
            """, needs: RichRender.needs(body.html))
    }

    /// The note as it reads, without editing. The title heading is left to the title field, as in the editor.
    static func readOnlyHTML(text: String, style: EditorStyle) -> String {
        let html = MarkdownHTML.fragment(Note.titleHeadingSplit(text).rest)
        let phone = "body { padding: 14px 16px 48px; } article { min-height: 0; }"
        return page(css: css(style) + "\n" + phone, body: """
            \(MarkdownHTML.propertyStrip(text))<article id="doc" aria-label="Rendered note">\(html)</article>
            """, needs: RichRender.needs(html))
    }

    static func css(_ style: EditorStyle) -> String {
        let t = style.theme
        return """
        :root {
          color-scheme: \(t.isDark ? "dark" : "light");
          --bg: \(color(t.background, "#FFFFFF")); --text: \(color(t.text, "#222222")); --secondary: \(color(t.secondary, "#888888"));
          --accent: \(color(t.accent, "#E61919")); --heading: \(color(t.heading, "#111111")); --code: \(color(t.code, "#111111"));
          --code-bg: \(color(t.codeBackground, "#EEEEEE")); --quote: \(color(t.quote, "#777777")); --link: \(color(t.link, "#2F6F8F"));
          --tag: \(color(t.tag, "#7A5AA6"));
          \(RichRender.themeVariables)
        }
        html, body { background: transparent; }
        body { margin: 0; padding: 28px 37px 64px; color: var(--text); font-family: \(fontFamily(style.fontName));
               font-size: \(Int(style.fontSize))px; line-height: calc(1.3em + \(Int(style.lineSpacing))px); -webkit-font-smoothing: antialiased; }
        article { position: relative; max-width: 46em; min-height: calc(100vh - 92px); overflow-wrap: break-word; outline: none; caret-color: var(--accent); }
        .canvas-image { display: inline-block; position: relative; max-width: 100%; vertical-align: top; cursor: grab; touch-action: none; }
        .canvas-image.placed { position: absolute; z-index: 4; max-width: none; margin: 0; }
        .canvas-image img { display: block; height: auto; pointer-events: none; user-select: none; }
        .canvas-image:not(.placed) img { max-width: min(100%, 480px); }
        .canvas-image.placed img { width: 100%; }
        .canvas-resize { position: absolute; right: -6px; bottom: -6px; width: 14px; height: 14px; border: 2px solid #fff; border-radius: 50%; background: var(--accent); cursor: nwse-resize; box-shadow: 0 0 0 1px rgba(0,0,0,.28); }
        .canvas-image.is-selected, .image-chip.is-selected { outline: 2px solid var(--accent); outline-offset: 2px; }
        .image-menu { position: fixed; z-index: 50; min-width: 9rem; padding: 4px; background: var(--menu-bg, var(--bg)); color: var(--menu-fg, var(--text)); border: 1px solid var(--menu-fg, var(--text)); }
        .image-menu button { display: block; width: 100%; text-align: left; background: transparent; color: inherit; border: 0; padding: 6px 10px; font: inherit; cursor: pointer; }
        .image-menu button:hover { background: var(--menu-accent, var(--accent)); color: var(--menu-bg, var(--bg)); }
        h1, h2, h3, h4, h5, h6 { color: var(--heading); line-height: 0.95; letter-spacing: -0.03em; margin: 1.1em 0 .45em; }
        article > :first-child { margin-top: 0; }
        h1 { font-size: 2em; } h2 { font-size: 1.45em; } h3 { font-size: 1.2em; } h4 { font-size: 1.1em; } h5 { font-size: 1.05em; } h6 { font-size: 1em; }
        p, ul, ol, pre, table, blockquote { margin: 0 0 .9em; }
        a { color: var(--link); } a.wiki { text-decoration-style: dotted; } a.remote-image::before { content: "\\1F5BC  "; }
        code { font-family: ui-monospace, 'SF Mono', Menlo, monospace; font-size: .92em; color: var(--code); background: var(--code-bg);
               padding: .1em .3em; border-radius: 0; }
        pre { background: var(--code-bg); padding: 12px 14px; border: 1px solid var(--text); border-radius: 0; overflow-x: auto; line-height: 1.4; }
        pre code { padding: 0; background: none; }
        blockquote { padding: 0 1em; border-left: 3px solid var(--accent); color: var(--quote); }
        img { max-width: 100%; border-radius: 0; }
        table { border-collapse: collapse; }
        th, td { border: 1px solid color-mix(in srgb, var(--secondary) 45%, transparent); padding: 4px 10px; vertical-align: top; }
        th { background: var(--code-bg); text-align: left; }
        ul, ol { padding-left: 1.6em; }
        li:has(> input[type=checkbox]) { list-style: none; }
        li > input[type=checkbox] { margin: 0 .45em 0 -1.35em; accent-color: var(--accent); }
        li:has(> input:checked) { color: var(--secondary); } li:has(> input:checked) > span { text-decoration: line-through; }
        .tag { color: var(--tag); } del { color: var(--secondary); }
        hr { border: 0; border-top: 1px solid var(--secondary); opacity: .5; margin: 1.4em 0; }
        .front-matter { max-width: 46em; display: flex; flex-wrap: wrap; gap: .3em .9em; margin: 0 0 .9em; padding-bottom: .55em;
               border-bottom: 1px dashed color-mix(in srgb, var(--secondary) 45%, transparent); font-size: .82em; color: var(--secondary); user-select: text; }
        .front-matter-row { overflow-wrap: anywhere; } .front-matter-key { font-weight: 700; color: var(--text); } .front-matter-tag { color: var(--tag); }
        ::selection { background: color-mix(in srgb, var(--accent) 28%, transparent); }
        """
    }
}
