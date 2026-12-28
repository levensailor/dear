#if os(iOS)
import SwiftUI
import WebKit

/// The note as it reads on iPhone, with math and diagrams drawn by the same renderer as the Mac and the web.
/// Editing stays in the Markdown editor; Show Markdown returns to it.
struct RenderedNoteView: UIViewRepresentable {
    var text: String
    var style: EditorStyle
    /// The note's attachments by lowercased file name.
    var files: [String: URL]
    var onOpenLink: (LinkTarget) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let c = context.coordinator
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(c.assets, forURLScheme: MarkdownHTML.assetScheme)
        config.setURLSchemeHandler(c.renderFiles, forURLScheme: RichRender.scheme)
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.websiteDataStore = .nonPersistent()
        RenderedPage.installCodeTools(config.userContentController, in: Coordinator.world)
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = c
        view.dearClearPageBackground()
        c.assets.files = files
        c.load(view, html: RenderedPage.readOnlyHTML(text: text, style: style))
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        let c = context.coordinator
        let previous = c.parent
        c.parent = self
        if files != c.assets.files { c.assets.files = files }
        view.dearClearPageBackground()
        if text != previous.text {
            c.load(view, html: RenderedPage.readOnlyHTML(text: text, style: style))
        } else if style != previous.style {
            RenderedPage.restyle(view, in: Coordinator.world, style: style)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        static let world = WKContentWorld.world(name: "DearRenderedNote")
        var parent: RenderedNoteView
        let assets = AssetSchemeHandler()
        let renderFiles = RenderSchemeHandler()
        private var rich = RichRender.Needs()
        init(_ parent: RenderedNoteView) { self.parent = parent }

        func load(_ view: WKWebView, html: String) {
            rich = RichRender.needs(html)
            view.loadHTMLString(html, baseURL: nil)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            RenderedPage.restyle(webView, in: Self.world, style: parent.style)
            RichRender.draw(in: webView, world: Self.world, selector: "#doc", needs: rich)
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            let url = action.request.url
            // Allow only the page Dear loads; a tapped link opens where the Markdown editor would send it.
            if action.navigationType == .other, url == nil || url?.absoluteString == "about:blank" {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
            if action.navigationType == .linkActivated, let url, let target = MarkdownHTML.target(of: url) { parent.onOpenLink(target) }
        }
    }
}
#endif
