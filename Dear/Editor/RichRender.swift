import Foundation
import WebKit

/// Draws math and Mermaid diagrams in a note's web view with shared/render, the same files the web app loads.
/// The scripts run in the app's content world, so the note itself still cannot run any.
enum RichRender {
    static let scheme = "dear-render"
    static let policy = "style-src 'unsafe-inline' \(scheme):; font-src \(scheme):"

    struct Needs: Equatable {
        var math = false
        var diagrams = false
        var any: Bool { math || diagrams }
    }

    static func needs(_ html: String) -> Needs {
        Needs(math: html.contains("class=\"dear-math"), diagrams: html.contains("class=\"dear-diagram\""))
    }

    /// Stylesheets for the page head. KaTeX's fonts load from the app bundle through `dear-render:`.
    static func head(_ needs: Needs) -> String {
        guard needs.any else { return "" }
        return "<link rel=\"stylesheet\" href=\"\(scheme):///render.css\">" + (needs.math ? "<link rel=\"stylesheet\" href=\"\(scheme):///katex.min.css\">" : "")
    }

    /// The page's theme colors for render.css, so diagrams follow light and dark mode.
    static let themeVariables = "--dear-render-ink: var(--text); --dear-render-paper: var(--bg); --dear-render-surface: var(--code-bg); --dear-render-accent: var(--accent);"

    private static var scripts: [String: String] = [:]

    private static func script(_ needs: Needs) -> String? {
        let names = (needs.math ? ["katex.min"] : []) + (needs.diagrams ? ["mermaid.min"] : []) + ["render"]
        let key = names.joined(separator: "+")
        if let cached = scripts[key] { return cached }
        var parts: [String] = []
        for name in names {
            guard let url = Bundle.main.url(forResource: name, withExtension: "js", subdirectory: "render"),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            parts.append(text)
        }
        let joined = parts.joined(separator: "\n;\n") + "\n;void 0;"
        scripts[key] = joined
        return joined
    }

    /// Loads the renderers into `world` and draws everything under `selector`. Blocks that were untouched
    /// before drawing are handed to `window.dearRenderedBlocks` in that world, if the page defines it.
    static func draw(in webView: WKWebView, world: WKContentWorld, selector: String, needs: Needs) {
        guard needs.any, let source = script(needs) else { return }
        webView.evaluateJavaScript(source, in: nil, in: world) { _ in }
        webView.callAsyncJavaScript("""
            const root = document.querySelector(selector);
            if (!root || !window.DearRender) return;
            const drawn = new Map(Array.from(root.children, node => [node, node.outerHTML]));
            await window.DearRender.apply(root);
            window.dearRenderedBlocks?.(drawn);
            """, arguments: ["selector": selector], in: nil, in: world, completionHandler: nil)
    }
}

/// Serves `dear-render:///<file>` and `dear-render:///fonts/<file>` from the app bundle's render folder.
final class RenderSchemeHandler: NSObject, WKURLSchemeHandler {
    private static let types = ["css": "text/css", "js": "text/javascript", "woff2": "font/woff2"]

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        let parts = (task.request.url?.path ?? "").split(separator: "/").map(String.init)
        let safe = !parts.isEmpty && parts.count <= 2 && (parts.count == 1 || parts[0] == "fonts")
            && parts.allSatisfy { $0.range(of: "^[A-Za-z0-9_-]+\\.[a-z0-9]+$", options: .regularExpression) != nil }
        let name = parts.last ?? ""
        let ext = (name as NSString).pathExtension
        guard safe, let url = task.request.url, let mime = Self.types[ext],
              let file = Bundle.main.url(forResource: (name as NSString).deletingPathExtension, withExtension: ext,
                                         subdirectory: (["render"] + parts.dropLast()).joined(separator: "/")),
              let data = try? Data(contentsOf: file) else {
            task.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        task.didReceive(URLResponse(url: url, mimeType: mime, expectedContentLength: data.count, textEncodingName: ext == "woff2" ? nil : "utf-8"))
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}
