#if os(macOS)
import SwiftUI
import WebKit
import UniformTypeIdentifiers

/// Edits the styled document in WebKit and saves the resulting Markdown through the note store.
struct RenderedMarkdownEditor: NSViewRepresentable {
    var noteID: UUID
    var text: String
    var revision: Int
    var style: EditorStyle
    var controller: EditorController
    /// The note's attachments by lowercased file name.
    var files: [String: URL]
    var onOpenLink: (LinkTarget) -> Void
    var onAttach: (([AttachmentSource]) -> Void)? = nil
    var onChange: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let c = context.coordinator
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(c.assets, forURLScheme: MarkdownHTML.assetScheme)
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(c, contentWorld: Coordinator.world, name: "renderedEditor")
        config.userContentController.addUserScript(WKUserScript(source: RenderedEditing.script, injectionTime: .atDocumentEnd,
                                                                forMainFrameOnly: true, in: Coordinator.world))
        let wv = DearRenderedWebView(frame: .zero, configuration: config)
        wv.registerForDraggedTypes([.fileURL, .png, .tiff, NSPasteboard.PasteboardType("public.jpeg"), NSPasteboard.PasteboardType("public.heic")])
        wv.onAttach = { [weak c] items in c?.deliver(items) }
        wv.onPasteImage = { [weak c] in c?.acceptGeneralPasteboard() ?? false }
        wv.onSendMenu = { [weak c] in c?.sendMenuItem() }
        wv.navigationDelegate = c
        wv.underPageBackgroundColor = PlatformColor(hex: style.theme.background)
        c.webView = wv
        c.assets.files = files
        controller.renderedEditor = c
        c.load()
        return wv
    }

    func updateNSView(_ wv: WKWebView, context: Context) {
        let c = context.coordinator
        let previous = c.parent
        c.parent = self
        (wv as? DearRenderedWebView)?.onAttach = { [weak c] items in c?.deliver(items) }
        let filesChanged = files != c.assets.files
        if filesChanged { c.assets.files = files }
        if noteID != previous.noteID || revision != previous.revision {
            c.load()
            return
        }
        if style != previous.style {
            wv.underPageBackgroundColor = PlatformColor(hex: style.theme.background)
            c.run("document.querySelector('style').textContent = css", arguments: ["css": RenderedPage.css(style)])
        }
        if filesChanged {
            c.run("for (const image of document.images) { if (!image.naturalWidth) image.src = image.getAttribute('src'); }")
        }
    }

    static func dismantleNSView(_ wv: WKWebView, coordinator: Coordinator) {
        wv.configuration.userContentController.removeScriptMessageHandler(forName: "renderedEditor", contentWorld: Coordinator.world)
        if coordinator.parent.controller.renderedEditor === coordinator { coordinator.parent.controller.renderedEditor = nil }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        static let world = WKContentWorld.world(name: "DearRenderedEditor")
        var parent: RenderedMarkdownEditor
        weak var webView: WKWebView?
        let assets = AssetSchemeHandler()
        private var generation = ""
        private var windowsNewlines = false
        private var incoming: [String: IncomingImage] = [:]
        private var pending: [AttachmentSource] = []
        private var flushScheduled = false
        private var handledPasteChange = 0
        private var recentDelivery = ""
        private var recentDeliveryAt = Date.distantPast
        init(_ p: RenderedMarkdownEditor) { parent = p }

        private struct IncomingImage {
            var type: String
            var total: Int
            var parts: [Int: String] = [:]
        }

        func load() {
            generation = UUID().uuidString
            windowsNewlines = parent.text.contains("\r\n") && !parent.text.replacingOccurrences(of: "\r\n", with: "").contains("\n")
            webView?.loadHTMLString(RenderedPage.html(text: parent.text, style: parent.style, generation: generation), baseURL: nil)
        }

        func run(_ script: String, arguments: [String: Any] = [:]) {
            webView?.callAsyncJavaScript(script, arguments: arguments, in: nil, in: Self.world, completionHandler: nil)
        }

        private func edit(_ command: String, _ value: String = "") {
            guard let wv = webView else { return }
            if let window = wv.window, (window.firstResponder as? NSView)?.isDescendant(of: wv) != true {
                window.makeFirstResponder(wv)
            }
            run("window.dearEdit?.(command, value, generation)", arguments: ["command": command, "value": value, "generation": generation])
        }

        func perform(_ action: MarkdownAction) {
            switch action {
            case .bold: edit("bold")
            case .italic: edit("italic")
            case .heading(let level): edit("formatBlock", level == 0 ? "p" : "h\(level)")
            case .code: edit("formatBlock", "pre")
            case .quote: edit("formatBlock", "blockquote")
            case .checklist: edit("checklist")
            case .table:
                edit("insertHTML", "<table><thead><tr><th>Column 1</th><th>Column 2</th></tr></thead><tbody><tr><td><br></td><td><br></td></tr></tbody></table><p><br></p>")
            }
        }

        func insertAttachments(_ parts: [String]) {
            edit("insertHTML", MarkdownHTML.fragment(parts.joined(separator: "\n\n")) + "<p><br></p>")
        }

        /// Reads the page's selected text when a lane is chosen.
        func sendMenuItem() -> NSMenuItem? {
            parent.controller.sendMenuItem { [weak self] done in
                self?.webView?.callAsyncJavaScript("return String(window.getSelection() ?? '')", arguments: [:], in: nil, in: Self.world) { result in
                    if case .success(let value) = result, let text = value as? String, !text.isEmpty { done(text) }
                }
            }
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let payload = message.body as? [String: String],
                  payload["generation"] == generation else { return }
            if let id = payload["imageStart"] {
                let total = Int(payload["total"] ?? "") ?? 0
                guard (1...80).contains(total) else { return }
                incoming[id] = IncomingImage(type: payload["type"] ?? "image/png", total: total)
                return
            }
            if let id = payload["imageChunk"], var image = incoming[id], let index = Int(payload["index"] ?? ""), let data = payload["data"] {
                let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=")
                guard index >= 0, index < image.total, data.count <= 250_000, data.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
                    incoming[id] = nil
                    return
                }
                image.parts[index] = data
                incoming[id] = image
                return
            }
            if payload["readPasteboard"] != nil {
                if !acceptGeneralPasteboard(), let text = payload["fallback"], !text.isEmpty { edit("insertText", text) }
                return
            }
            if let id = payload["imageEnd"], let image = incoming.removeValue(forKey: id) {
                guard image.parts.count == image.total else { return }
                let joined = (0..<image.total).compactMap { image.parts[$0] }.joined()
                guard let bytes = Data(base64Encoded: joined), !bytes.isEmpty, bytes.count <= NoteStore.attachmentLimit else { return }
                queue(.data(bytes, ext: Self.imageExtension(image.type)))
                return
            }
            if let text = payload["text"] {
                parent.onChange(windowsNewlines ? text.replacingOccurrences(of: "\n", with: "\r\n") : text)
            } else if let link = payload["link"], let url = URL(string: link), let target = MarkdownHTML.target(of: url) {
                parent.onOpenLink(target)
            }
        }

        private func queue(_ source: AttachmentSource) {
            pending.append(source)
            guard !flushScheduled else { return }
            flushScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let batch = self.pending
                self.pending = []
                self.flushScheduled = false
                if !batch.isEmpty { self.deliver(batch) }
            }
        }

        private static func imageExtension(_ type: String) -> String {
            switch type.lowercased() {
            case "image/jpeg", "image/jpg": return "jpg"
            case "image/gif": return "gif"
            case "image/webp": return "webp"
            case "image/heic": return "heic"
            case "image/bmp": return "bmp"
            default: return "png"
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void) {
            let url = action.request.url
            // Allow only the document Dear loads; never navigate the editing surface.
            if action.navigationType == .other, url == nil || url?.absoluteString == "about:blank" {
                decisionHandler(.allow)
                return
            }
            decisionHandler(.cancel)
            if action.navigationType == .linkActivated, let url, let t = MarkdownHTML.target(of: url) { parent.onOpenLink(t) }
        }

        /// One paste can arrive from the key command and from the page. Keep one copy.
        func deliver(_ items: [AttachmentSource]) {
            let key = items.map { item -> String in
                switch item {
                case .file(let url): return "f:" + url.path
                case .data(let data, let ext): return "d:\(ext):\(data.count):\(data.prefix(24).hashValue)"
                }
            }.joined(separator: "|")
            let now = Date()
            if key == recentDelivery, now.timeIntervalSince(recentDeliveryAt) < 0.5 { return }
            recentDelivery = key
            recentDeliveryAt = now
            parent.onAttach?(items)
        }

        /// A picture on the general pasteboard becomes an attachment. Returns whether one was taken.
        func acceptGeneralPasteboard() -> Bool {
            let board = NSPasteboard.general
            guard let items = DearTextView.attachments(from: board) else { return false }
            if board.changeCount != handledPasteChange {
                handledPasteChange = board.changeCount
                deliver(items)
            }
            return true
        }
    }
}

/// Cmd-V, and a picture dropped on the page. The page asks for the pasteboard when it cannot see the image.
final class DearRenderedWebView: WKWebView {
    var onAttach: (([AttachmentSource]) -> Void)?
    var onPasteImage: (() -> Bool)?
    var onSendMenu: (() -> NSMenuItem?)?

    private func pasteImage() -> Bool { onPasteImage?() ?? false }

    /// WebKit offers Copy only when text is selected, so that is when a selection can go to a board.
    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        let copies = menu.items.contains { $0.identifier?.rawValue == "WKMenuItemIdentifierCopy" || $0.action == #selector(NSText.copy(_:)) }
        guard copies, let item = onSendMenu?() else { return }
        menu.insertItem(.separator(), at: 0)
        menu.insertItem(item, at: 0)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        DearTextView.attachments(from: sender.draggingPasteboard) == nil ? super.draggingEntered(sender) : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let onAttach, let items = DearTextView.attachments(from: sender.draggingPasteboard) else {
            return super.performDragOperation(sender)
        }
        onAttach(items)
        return true
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if event.type == .keyDown, event.keyCode == 9, flags.contains(.command),
           !flags.contains(.shift), !flags.contains(.option), !flags.contains(.control), pasteImage() {
            return true
        }
        return super.performKeyEquivalent(with: event)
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

/// Theme colors and the editor's font as CSS, then the editable document.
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

    static func html(text: String, style: EditorStyle, generation: String) -> String {
        let body = MarkdownHTML.editableBody(text)
        return """
        <!DOCTYPE html>
        <html><head><meta charset="utf-8">
        <meta http-equiv="Content-Security-Policy" content="default-src 'none'; img-src \(MarkdownHTML.assetScheme): data:; style-src 'unsafe-inline'">
        <style>\(css(style))</style></head>
        <body>\(MarkdownHTML.propertyStrip(text))<article id="doc" aria-label="Markdown document" role="textbox" aria-multiline="true" contenteditable="true" data-generation="\(generation)" data-title-prefix="\(MarkdownHTML.attr(body.titlePrefix))" data-trailing="\(MarkdownHTML.attr(body.trailing))">\(body.html)</article></body></html>
        """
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
        }
        html { background: var(--bg); }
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

/// View menu. A new key so an older showPreview=false does not keep source mode.
struct RenderMarkdownToggle: View {
    @AppStorage("renderMarkdown") private var renderMarkdown = true
    var body: some View {
        Toggle(renderMarkdown ? "Show Markdown" : "Render Markdown", isOn: $renderMarkdown)
            .keyboardShortcut("p", modifiers: [.command, .shift])
    }
}
#endif
