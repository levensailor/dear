import AppKit
import WebKit

// From the repository root:
// swiftc Dear/Editor/{EditorAttributes,MarkdownHTML,RenderedEditing}.swift tools/check-rendered-editing.swift -o /tmp/dear-rendered-check
// /tmp/dear-rendered-check
//
// Not part of Native checks: it needs a logged-in GUI session and keyboard focus for a real window, so on the
// shared dear-mac runner it would steal focus from whoever is at the desk and fail when no one is logged in.
// Run it by hand after changing EditorAttributes, MarkdownHTML, or RenderedEditing.

@MainActor final class Harness: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    private let world = WKContentWorld.world(name: "DearRenderedEditor")
    private var web: WKWebView!
    private var window: NSWindow!
    private var loaded: CheckedContinuation<Void, Never>?
    private var changes: [String] = []

    func start(_ markdown: String) async {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.userContentController.add(self, contentWorld: world, name: "renderedEditor")
        config.userContentController.addUserScript(WKUserScript(source: RenderedEditing.script, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: world))
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 600, height: 600), configuration: config)
        web.navigationDelegate = self
        window = NSWindow(contentRect: web.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = web
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(web)
        let page = MarkdownHTML.editableBody(markdown)
        await withCheckedContinuation { continuation in
            loaded = continuation
            web.loadHTMLString("""
            <!doctype html><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src dear-asset:; style-src 'unsafe-inline'">
            <article id="doc" contenteditable="true" data-generation="test" data-title-prefix="\(MarkdownHTML.attr(page.titlePrefix))" data-trailing="\(MarkdownHTML.attr(page.trailing))">\(page.html)</article>
            """, baseURL: nil)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { loaded?.resume(); loaded = nil }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        if let text = (message.body as? [String: String])?["text"] { changes.append(text) }
    }

    func check(_ label: String, _ action: String, _ predicate: (String) -> Bool) async throws {
        changes.removeAll()
        let dom = try await web.callAsyncJavaScript(action + "; return document.getElementById('doc').innerHTML;", arguments: [:], in: nil, contentWorld: world)
        try await Task.sleep(for: .milliseconds(120))
        let text = changes.last ?? "<no change>"
        guard predicate(text) else {
            fatalError("\(label): \(String(reflecting: text)); DOM: \(String(describing: dom))")
        }
        print("PASS: \(label)")
    }
}

@main struct Verification {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let harness = Harness()
        let tail = "\n\n* Keep this marker\n  - [x] Nested task\n\n| Cell | Other |\n| :--- | ---: |\n| x | y |\n\n~~~swift\nlet x = 2\n~~~\n"
        let note = "\n# Title #\n\nHello __world__\nNext [[note|shown]] ![pic](assets/folder/image.png)" + tail
        await harness.start(note)
        try await harness.check("type in rendered paragraph and preserve sibling Markdown", """
        const p = document.querySelector('p'); getSelection().collapse(p.firstChild, 5);
        document.execCommand('insertText', false, '!');
        """) { $0 == "\n# Title #\n\nHello! **world**\nNext [[note|shown]] ![pic](assets/folder/image.png)" + tail }
        try await harness.check("native undo restores exact Markdown", "document.execCommand('undo')") { $0 == note }
        try await harness.check("apply toolbar bold", """
        const n = document.querySelector('p').firstChild; getSelection().setBaseAndExtent(n, 0, n, 5);
        window.dearEdit('bold', '', 'test');
        """) { $0.contains("**Hello** **world**") && $0.hasSuffix(tail) }
        try await harness.check("split a block and type a new paragraph", """
        const p = document.querySelector('p'); getSelection().collapse(p, p.childNodes.length);
        document.execCommand('insertParagraph'); document.execCommand('insertText', false, 'New paragraph');
        """) { $0.contains("![pic](assets/folder/image.png)\n\nNew paragraph\n\n* Keep") }
        try await harness.check("edit a table cell", """
        const cell = document.querySelector('td').firstChild; getSelection().collapse(cell, 1);
        document.execCommand('insertText', false, ' plus');
        """) { $0.contains("| :--- | ---: |\n| x plus | y |") }
        try await harness.check("edit a fenced code block", """
        const code = document.querySelector('code').firstChild; getSelection().collapse(code, code.length);
        document.execCommand('insertText', false, '3');
        """) { $0.hasSuffix("```swift\nlet x = 23\n```\n") }
        await harness.start("")
        try await harness.check("type into an empty note", """
        getSelection().collapse(document.getElementById('doc'), 0); document.execCommand('insertText', false, 'Fresh note');
        """) { $0 == "Fresh note" }
        try await harness.check("format a heading in a new note", "window.dearEdit('formatBlock', 'h2', 'test')") { $0 == "## Fresh note" }
        try await harness.check("format a checklist", "window.dearEdit('checklist', '', 'test')") { $0 == "- [ ] Fresh note" }
        await harness.start("A statement")
        try await harness.check("format a quote", """
        getSelection().collapse(document.querySelector('p').firstChild, 2); window.dearEdit('formatBlock', 'blockquote', 'test');
        """) { $0 == "> A statement" }
        try await harness.check("insert an editable table", """
        window.dearEdit('insertHTML', '<table><thead><tr><th>Column 1</th><th>Column 2</th></tr></thead><tbody><tr><td><br></td><td><br></td></tr></tbody></table><p><br></p>', 'test');
        """) { $0.contains("| Column 1 | Column 2 |\n| --- | --- |\n|  |  |") }
        try await harness.check("round-trip dangerous-looking and literal text", """
        const doc = document.getElementById('doc'); getSelection().selectAllChildren(doc);
        document.execCommand('insertText', false, '<b>not HTML</b> *literal*');
        """) { $0.contains(#"\<b\>not HTML\</b\> \*literal\*"#) }
    }
}
