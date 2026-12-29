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
        \(RichRender.head(needs))<style id="dear-page-style">\(css)</style></head>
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
        return page(css: css(style), body: """
            \(MarkdownHTML.propertyStrip(text))<article id="doc" aria-label="Rendered note">\(html)</article>
            """, needs: RichRender.needs(html))
    }

    /// Keep the editing DOM, undo stack and scroll position intact when appearance changes.
    @MainActor static func restyle(_ view: WKWebView, in world: WKContentWorld, style: EditorStyle) {
        view.callAsyncJavaScript("""
            const sheet = document.getElementById('dear-page-style');
            if (sheet && sheet.textContent !== css) sheet.textContent = css;
            """, arguments: ["css": css(style)], in: nil, in: world, completionHandler: nil)
    }

    /// Keep code tools outside #doc: its exact DOM is used to recover original Markdown
    /// and must not change when a label updates or a different profile is selected.
    @MainActor static func installCodeTools(_ controller: WKUserContentController, in world: WKContentWorld) {
        let script = #"""
        (() => {
          const sheet = document.getElementById('dear-page-style'), doc = document.getElementById('doc');
          if (!sheet || !doc) return;
          const tools = new Map();
          function shortForm(raw) {
            const token = String(raw || '').trim().split(/\s+/)[0].toLowerCase();
            const names = { javascript: 'js', js: 'js', typescript: 'ts', ts: 'ts', tsx: 'tsx', python: 'py', py: 'py', ruby: 'rb', rb: 'rb', yaml: 'yaml', yml: 'yaml', cpp: 'cpp', csharp: 'cs', cs: 'cs', kotlin: 'kt', rust: 'rs', bash: 'sh', sh: 'sh', markdown: 'md', xml: 'html', html: 'html', makefile: 'make', objectivec: 'm', plaintext: 'txt', text: 'txt' };
            if (!token) return '.txt';
            return '.' + (names[token] || token.replace(/^\./, ''));
          }
          function header(pre) {
            const bar = document.createElement('div'), label = document.createElement('span');
            bar.className = 'code-tools';
            label.className = 'code-lang-pill';
            label.textContent = shortForm(pre.firstElementChild.className.replace(/^language-/, ''));
            const button = document.createElement('button');
            button.type = 'button';
            button.className = 'code-copy-btn';
            button.setAttribute('aria-label', 'Copy code');
            button.innerHTML = '<svg viewBox="0 0 16 16" width="13" height="13" aria-hidden="true"><rect x="5.5" y="5.5" width="8" height="8" rx="1.2" fill="none" stroke="currentColor" stroke-width="1.4"/><path d="M3.5 10.5h-1A1.5 1.5 0 0 1 1 9V2.5A1.5 1.5 0 0 1 2.5 1H9a1.5 1.5 0 0 1 1.5 1.5v1" fill="none" stroke="currentColor" stroke-width="1.4"/></svg>';
            button.setAttribute('aria-live', 'polite');
            let timer;
            button.addEventListener('click', async () => {
              const text = (pre.querySelector('code')?.textContent || '').replace(/\n$/, '');
              let copied = false;
              try {
                if (navigator.clipboard?.writeText) {
                  await navigator.clipboard.writeText(text);
                  copied = true;
                } else {
                  // Local WebKit pages can lack the async Clipboard API. Supply the plain
                  // payload to the copy event without selecting or changing editor text.
                  const put = event => {
                    event.preventDefault();
                    if (!event.clipboardData) return;
                    event.clipboardData.setData('text/plain', text);
                    copied = true;
                  };
                  document.addEventListener('copy', put, true);
                  try { copied = document.execCommand('copy') && copied; }
                  finally { document.removeEventListener('copy', put, true); }
                }
              } catch { copied = false; }
              clearTimeout(timer);
              button.classList.toggle('is-copied', copied);
              button.setAttribute('aria-label', copied ? 'Copied' : 'Retry copy');
              if (copied) timer = setTimeout(() => { button.classList.remove('is-copied'); button.setAttribute('aria-label', 'Copy code'); }, 1800);
            });
            bar.append(label, button);
            document.body.append(bar);
            return bar;
          }
          function layout() {
            const blocks = new Set(doc.querySelectorAll('pre:has(> code):not(.dear-diagram pre)'));
            for (const [pre, bar] of tools) {
              if (!blocks.has(pre)) { bar.remove(); tools.delete(pre); }
            }
            for (const pre of blocks) {
              if (!tools.has(pre)) tools.set(pre, header(pre));
              const rect = pre.getBoundingClientRect();
              Object.assign(tools.get(pre).style, {
                left: (rect.right + scrollX - tools.get(pre).offsetWidth - 8) + 'px',
                top: (rect.top + scrollY + 6) + 'px',
              });
            }
          }
          const resize = new ResizeObserver(layout), changes = new MutationObserver(layout);
          function refresh() {
            if (getComputedStyle(doc).getPropertyValue('--code-tools').trim() !== '0') {
              resize.observe(document.body);
              resize.observe(doc);
              changes.observe(doc, { childList: true, subtree: true });
              layout();
            } else {
              resize.disconnect();
              changes.disconnect();
              tools.forEach(bar => bar.remove());
              tools.clear();
            }
          }
          new MutationObserver(refresh).observe(sheet, { childList: true });
          refresh();
        })();
        """#
        controller.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: world))
    }

    private static func profileCSS(_ theme: Theme) -> String {
        let profile = ChromeStyle.parse(theme.id.split(separator: "-").first.map(String.init))
        switch profile {
        case .liquid: return ""
        case .blood: return """
            :root { --corner: 3px; }
            .front-matter { border-bottom-style: solid; }
            pre { border-color: var(--line); }
            blockquote { border-color: var(--signal); }
            """
        case .te: return """
            :root { --corner: 2px; }
            pre { border: 0; }
            .front-matter-key { font: 600 .95em ui-monospace, monospace; }
            .image-menu button:active { color: var(--text); background: var(--bg); }
            """
        case .cisco: return """
            :root { --corner: 6px; }
            pre { border-color: var(--line); }
            .front-matter { border-bottom-style: solid; }
            blockquote { border-left-width: 4px; }
            """
        case .duolingo: return """
            :root { --corner: 14px; }
            pre { border: 2px solid var(--line); }
            code { border-radius: 5px; }
            .image-menu { border-width: 2px; }
            """
        case .playstation: return """
            :root { --corner: 8px; }
            pre { border-color: var(--line); }
            .image-menu button { border-radius: 999px; }
            :is(a, button):focus-visible { outline-color: var(--text); box-shadow: 0 0 0 3px #1eaedb; }
            """
        case .brutalism: return """
            pre, th, td, .image-menu { border: 2px solid var(--text); }
            blockquote { border-left: 5px solid var(--text); color: var(--text); }
            .front-matter { border-bottom: 2px solid var(--text); }
            a { text-decoration-thickness: 2px; }
            ::selection { background: var(--text); color: var(--bg); }
            """
        case .bento: return """
            :root { --corner: 12px; }
            pre { border: none; }
            .front-matter { border-bottom-style: solid; }
            .image-menu { padding: 7px; }
            """
        case .huggingface: return """
            :root { --corner: 7px; --code-tools: 1; }
            pre { border-color: var(--line); }
            .front-matter-tag { border: 1px solid var(--line); border-radius: 5px; padding: 1px 5px; }
            """
        case .miro: return """
            :root { --corner: 8px; }
            pre { border-color: var(--line); }
            .image-menu { border-color: var(--line); box-shadow: 0 4px 16px #0003; }
            .canvas-image.is-selected { outline-width: 3px; }
            """
        case .nike: return """
            pre { border: 0; }
            .image-menu { border-radius: 8px; }
            .image-menu button { border-radius: 999px; font-weight: 600; }
            .image-menu button:hover { text-decoration: underline; }
            blockquote { border-color: var(--text); color: var(--text); }
            """
        }
    }

    static func css(_ style: EditorStyle) -> String {
        let t = style.theme
        let accent = CodeThemePalette.adjustForContrast(fg: t.accent, bg: t.background, isDark: t.isDark)
        return """
        :root {
          color-scheme: \(t.isDark ? "dark" : "light");
          --bg: \(color(t.background, "#FFFFFF")); --text: \(color(t.text, "#222222")); --secondary: \(color(t.secondary, "#888888"));
          --signal: \(color(t.accent, "#E61919")); --accent: \(color(accent, "#222222"));
          --heading: \(color(t.heading, "#111111")); --code: \(color(t.code, "#111111"));
          --code-bg: \(color(t.codeBackground, "#EEEEEE")); --quote: \(color(t.quote, "#777777")); --link: \(color(t.link, "#2F6F8F"));
          --tag: \(color(t.tag, "#7A5AA6")); --line: color-mix(in srgb, var(--text) 28%, var(--bg)); --corner: 0px; --code-tools: 1;
          \(RichRender.themeVariables)
        }
        html, body { background: transparent; }
        body { margin: 0; padding: 28px 37px 64px; color: var(--text); font-family: \(fontFamily(style.fontName));
               font-size: \(Int(style.fontSize))px; line-height: calc(1.3em + \(Int(style.lineSpacing))px); -webkit-font-smoothing: antialiased; }
        article { position: relative; max-width: 46em; min-height: calc(100vh - 92px); overflow-wrap: break-word; outline: none; caret-color: var(--accent); }
        body:has(article:not([contenteditable])) { padding: 14px 16px 48px; }
        @media (max-width: 500px) { body:has(article:not([contenteditable])) { padding: 14px 20px 48px; } }
        article:not([contenteditable]) { min-height: 0; }
        .canvas-image { display: inline-block; position: relative; max-width: 100%; vertical-align: top; cursor: grab; touch-action: none; }
        .canvas-image.placed { position: absolute; z-index: 4; max-width: none; margin: 0; }
        .canvas-image img { display: block; height: auto; pointer-events: none; user-select: none; }
        .canvas-image:not(.placed) img { max-width: min(100%, 480px); }
        .canvas-image.placed img { width: 100%; }
        .canvas-resize { position: absolute; right: -6px; bottom: -6px; width: 14px; height: 14px; border: 2px solid var(--bg); border-radius: 50%; background: var(--accent); cursor: nwse-resize; box-shadow: 0 0 0 1px var(--text); }
        .canvas-image.is-selected, .image-chip.is-selected { outline: 2px solid var(--accent); outline-offset: 2px; box-shadow: 0 0 0 2px var(--bg); }
        .image-menu { position: fixed; z-index: 50; min-width: 9rem; padding: 4px; background: var(--bg); color: var(--text); border: 1px solid var(--text); border-radius: var(--corner); }
        .image-menu button { display: block; width: 100%; text-align: left; background: transparent; color: inherit; border: 0; border-radius: var(--corner); padding: 6px 10px; font: inherit; cursor: pointer; }
        .image-menu button:hover { background: var(--accent); color: var(--bg); }
        .image-menu button:active { background: var(--text); color: var(--bg); }
        :is(a, button):focus-visible { outline: 2px solid var(--text); outline-offset: 3px; box-shadow: 0 0 0 3px var(--bg); }
        h1, h2, h3, h4, h5, h6 { color: var(--heading); line-height: 0.95; letter-spacing: -0.03em; margin: 1.1em 0 .45em; }
        article > :first-child { margin-top: 0; }
        h1 { font-size: 2em; } h2 { font-size: 1.45em; } h3 { font-size: 1.2em; } h4 { font-size: 1.1em; } h5 { font-size: 1.05em; } h6 { font-size: 1em; }
        p, ul, ol, pre, table, blockquote { margin: 0 0 .9em; }
        a { color: var(--link); } a.wiki { text-decoration-style: dotted; } a.remote-image::before { content: "\\1F5BC  "; }
        code { font-family: ui-monospace, 'SF Mono', Menlo, monospace; font-size: .92em; color: var(--code); background: var(--code-bg);
               padding: .1em .3em; border-radius: 0; }
        pre { background: var(--code-bg); color: var(--code); padding: 28px 14px 12px; border: 1px solid var(--text); border-radius: var(--corner); overflow-x: auto; line-height: 1.4; }
        .code-tools { position: absolute; z-index: 3; display: inline-flex; align-items: center; gap: 6px; user-select: none; }
        .code-lang-pill { font: 11px ui-monospace, 'SF Mono', Menlo, monospace; padding: 2px 8px; border-radius: 999px;
               background: color-mix(in srgb, var(--text) 14%, var(--code-bg)); color: var(--text); }
        .code-copy-btn { display: inline-flex; align-items: center; justify-content: center; width: 22px; height: 22px; padding: 0;
               border: 0; border-radius: 999px; background: color-mix(in srgb, var(--text) 14%, var(--code-bg)); color: var(--text); cursor: pointer; }
        .code-copy-btn svg { display: block; width: 13px; height: 13px; flex: none; }
        .code-copy-btn:hover, .code-copy-btn.is-copied { background: color-mix(in srgb, var(--text) 24%, var(--code-bg)); }
        pre, code { caret-color: var(--code); }
        pre code { padding: 0; background: none; }
        blockquote { padding: 0 1em; border-left: 3px solid var(--accent); color: var(--quote); }
        img { max-width: 100%; border-radius: 0; }
        table { border-collapse: collapse; }
        th, td { border: 1px solid color-mix(in srgb, var(--secondary) 45%, transparent); padding: 4px 10px; vertical-align: top; }
        th { background: var(--code-bg); text-align: left; }
        ul, ol { padding-left: 1.6em; }
        li:has(> input[type=checkbox]) { list-style: none; }
        li > input[type=checkbox] { margin: 0 .45em 0 -1.35em; accent-color: var(--accent); cursor: pointer; }
        li:has(> input:checked) { color: var(--secondary); } li:has(> input:checked) > span { text-decoration: line-through; }
        .tag { color: var(--tag); } del { color: var(--secondary); }
        hr { border: 0; border-top: 1px solid var(--secondary); opacity: .5; margin: 1.4em 0; }
        .front-matter { max-width: 46em; display: flex; flex-wrap: wrap; gap: .3em .9em; margin: 0 0 .9em; padding-bottom: .55em;
               border-bottom: 1px dashed color-mix(in srgb, var(--secondary) 45%, transparent); font-size: .82em; color: var(--secondary); user-select: text; }
        .front-matter-row { overflow-wrap: anywhere; } .front-matter-key { font-weight: 700; color: var(--text); } .front-matter-tag { color: var(--tag); }
        ::selection { background: var(--accent); color: var(--bg); }
        \(profileCSS(t))
        """
    }
}
