#if os(macOS)
import SwiftUI
import WebKit
import UniformTypeIdentifiers

/// The note rendered read-only (View > Show Preview, Cmd-Shift-P). Pictures come from the note's attachments;
/// page scripts are off and nothing loads from the web.
struct MarkdownPreview: NSViewRepresentable {
    var text: String
    var style: EditorStyle
    /// The note's attachments by lowercased file name.
    var files: [String: URL]
    var onOpenLink: (LinkTarget) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let c = context.coordinator
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(c.assets, forURLScheme: MarkdownHTML.assetScheme)
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.websiteDataStore = .nonPersistent()
        let wv = WKWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = c
        wv.underPageBackgroundColor = PlatformColor(hex: style.theme.background)
        c.webView = wv
        c.assets.files = files
        c.load(text: text, style: style)
        return wv
    }

    func updateNSView(_ wv: WKWebView, context: Context) {
        let c = context.coordinator
        c.parent = self
        if style != c.style || files != c.assets.files {
            // New colors, fonts or files: a fresh page (a picture that failed before is asked for again).
            c.assets.files = files
            wv.underPageBackgroundColor = PlatformColor(hex: style.theme.background)
            c.load(text: text, style: style)
        } else if text != c.text {
            c.update(text)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var parent: MarkdownPreview
        weak var webView: WKWebView?
        let assets = AssetSchemeHandler()
        private(set) var text = ""
        private(set) var style: EditorStyle?
        private var pending: DispatchWorkItem?
        init(_ p: MarkdownPreview) { parent = p }

        func load(text: String, style: EditorStyle) {
            pending?.cancel()
            self.text = text
            self.style = style
            webView?.loadHTMLString(PreviewPage.html(body: MarkdownHTML.render(text), style: style), baseURL: nil)
        }

        /// Swaps in the new body after a short pause, keeping the scroll position.
        func update(_ text: String) {
            self.text = text
            pending?.cancel()
            let work = DispatchWorkItem { [weak self] in
                guard let self, let wv = self.webView else { return }
                let html = MarkdownHTML.render(self.text)
                guard let data = try? JSONEncoder().encode([html]), let json = String(data: data, encoding: .utf8) else { return }
                wv.evaluateJavaScript("document.getElementById('doc').innerHTML = \(json)[0]; 0")
            }
            pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            let url = action.request.url
            // Only the page Dear loads itself; every click is handled here instead.
            if action.navigationType == .other, url == nil || url?.absoluteString == "about:blank" {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
            if action.navigationType == .linkActivated, let url, let t = MarkdownHTML.target(of: url) { parent.onOpenLink(t) }
        }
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
        DispatchQueue.global(qos: .userInitiated).async {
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

/// The preview's page: theme colors and the editor's font as CSS, then the rendered note.
enum PreviewPage {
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

    static func html(body: String, style: EditorStyle) -> String {
        let t = style.theme
        return """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src \(MarkdownHTML.assetScheme):; style-src 'unsafe-inline'">
        <style>
        :root {
          color-scheme: \(t.isDark ? "dark" : "light");
          --bg: \(color(t.background, "#FFFFFF")); --text: \(color(t.text, "#222222")); --secondary: \(color(t.secondary, "#888888"));
          --accent: \(color(t.accent, "#B5532A")); --heading: \(color(t.heading, "#222222")); --code: \(color(t.code, "#8A3B12"));
          --code-bg: \(color(t.codeBackground, "#EEEEEE")); --quote: \(color(t.quote, "#777777")); --link: \(color(t.link, "#2F6F8F"));
          --tag: \(color(t.tag, "#7A5AA6"));
        }
        html { background: var(--bg); }
        body { margin: 0; padding: 28px 37px 64px; color: var(--text); font-family: \(fontFamily(style.fontName));
               font-size: \(Int(style.fontSize))px; line-height: calc(1.3em + \(Int(style.lineSpacing))px); -webkit-font-smoothing: antialiased; }
        article { max-width: 46em; overflow-wrap: break-word; }
        h1, h2, h3, h4, h5, h6 { color: var(--heading); line-height: 1.25; margin: 1.1em 0 .45em; }
        article > :first-child { margin-top: 0; }
        h1 { font-size: 1.65em; } h2 { font-size: 1.4em; } h3 { font-size: 1.2em; } h4 { font-size: 1.1em; } h5 { font-size: 1.05em; } h6 { font-size: 1em; }
        p, ul, ol, pre, table, blockquote { margin: 0 0 .9em; }
        a { color: var(--link); } a.wiki { text-decoration-style: dotted; } a.remote-image::before { content: "\\1F5BC  "; }
        code { font-family: ui-monospace, 'SF Mono', Menlo, monospace; font-size: .92em; color: var(--code); background: var(--code-bg);
               padding: .1em .3em; border-radius: 4px; }
        pre { background: var(--code-bg); padding: 12px 14px; border-radius: 8px; overflow-x: auto; line-height: 1.4; }
        pre code { padding: 0; background: none; }
        blockquote { padding: 0 1em; border-left: 3px solid var(--accent); color: var(--quote); }
        img { max-width: 100%; border-radius: 6px; }
        table { border-collapse: collapse; }
        th, td { border: 1px solid color-mix(in srgb, var(--secondary) 45%, transparent); padding: 4px 10px; vertical-align: top; }
        th { background: var(--code-bg); text-align: left; }
        ul, ol { padding-left: 1.6em; }
        li.task { list-style: none; } li.task > input { margin: 0 .45em 0 -1.35em; accent-color: var(--accent); opacity: 1; }
        li.done { color: var(--secondary); } li.done > span { text-decoration: line-through; }
        .tag { color: var(--tag); } del { color: var(--secondary); }
        hr { border: 0; border-top: 1px solid var(--secondary); opacity: .5; margin: 1.4em 0; }
        ::selection { background: color-mix(in srgb, var(--accent) 28%, transparent); }
        </style></head>
        <body><article id="doc">\(body)</article></body></html>
        """
    }
}

/// View > Show Preview.
struct PreviewToggle: View {
    @AppStorage("showPreview") private var showPreview = false
    var body: some View {
        Toggle("Show Preview", isOn: $showPreview).keyboardShortcut("p", modifiers: [.command, .shift])
    }
}
#endif
