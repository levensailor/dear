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
        config.setURLSchemeHandler(c.renderFiles, forURLScheme: RichRender.scheme)
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(c, contentWorld: Coordinator.world, name: "renderedEditor")
        config.userContentController.addUserScript(WKUserScript(source: RenderedEditing.script, injectionTime: .atDocumentEnd,
                                                                forMainFrameOnly: true, in: Coordinator.world))
        RenderedPage.installCodeTools(config.userContentController, in: Coordinator.world)
        let wv = DearRenderedWebView(frame: .zero, configuration: config)
        wv.registerForDraggedTypes([.fileURL, .png, .tiff, NSPasteboard.PasteboardType("public.jpeg"), NSPasteboard.PasteboardType("public.heic")])
        wv.onAttach = { [weak c] items in c?.deliver(items) }
        wv.onPasteImage = { [weak c] in c?.acceptGeneralPasteboard() ?? false }
        wv.onSendMenu = { [weak c] in c?.sendMenuItem() }
        wv.navigationDelegate = c
        wv.dearClearPageBackground()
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
            wv.dearClearPageBackground()
            RenderedPage.restyle(wv, in: Coordinator.world, style: style)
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
        let renderFiles = RenderSchemeHandler()
        private var rich = RichRender.Needs()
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
            let html = RenderedPage.html(text: parent.text, style: parent.style, generation: generation)
            rich = RichRender.needs(html)
            webView?.loadHTMLString(html, baseURL: nil)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // An OS or accent change may have arrived while the page was loading.
            RenderedPage.restyle(webView, in: Self.world, style: parent.style)
            RichRender.draw(in: webView, world: Self.world, selector: "#doc", needs: rich)
        }

        func run(_ script: String, arguments: [String: Any] = [:]) {
            webView?.callAsyncJavaScript(script, arguments: arguments, in: nil, in: Self.world, completionHandler: nil)
        }

        private func insertPasted(_ text: String, insideCode: Bool) {
            if !insideCode, CodeDetect.pastedMarkdown(text) != nil {
                let language = MarkdownFence.language(CodeDetect.detectLanguage(text))
                run("window.dearInsertPaste?.(text, language, generation)", arguments: ["text": text, "language": language, "generation": generation])
                return
            }
            edit("insertText", text)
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
            if let text = payload["pasteText"], !text.isEmpty {
                insertPasted(text, insideCode: payload["insideCode"] == "1")
                return
            }
            if payload["readPasteboard"] != nil {
                if !acceptGeneralPasteboard(), let text = payload["fallback"], !text.isEmpty {
                    insertPasted(text, insideCode: payload["insideCode"] == "1")
                }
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

/// View menu. A new key so an older showPreview=false does not keep source mode.
struct RenderMarkdownToggle: View {
    @AppStorage("renderMarkdown") private var renderMarkdown = true
    var body: some View {
        Toggle(renderMarkdown ? "Show Markdown" : "Render Markdown", isOn: $renderMarkdown)
            .keyboardShortcut("p", modifiers: [.command, .shift])
    }
}
#endif
