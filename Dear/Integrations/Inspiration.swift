import SwiftUI
import WebKit

enum Inspiration {
    static func isRoot(_ folder: String) -> Bool {
        folder.range(of: #"^Inspiration(?: \d+)?$"#, options: .regularExpression) != nil
    }

    static func isTree(_ folder: String) -> Bool {
        guard let top = folder.split(separator: "/").first else { return false }
        return isRoot(String(top))
    }

    static let emptyBody = "# Inspiration\n\n<!-- dear-inspiration {\"version\":1,\"entities\":[],\"edges\":[],\"media\":{}} -->\n"

    static func boardJSON(_ body: String) -> String {
        guard let line = body.split(separator: "\n").first(where: { $0.hasPrefix("<!-- dear-inspiration ") && $0.hasSuffix(" -->") }) else {
            return #"{"entities":[],"edges":[],"media":{}}"#
        }
        let json = String(line.dropFirst("<!-- dear-inspiration ".count).dropLast(4))
        return json.isEmpty ? #"{"entities":[],"edges":[],"media":{}}"# : json
    }

    static func body(json: String) -> String {
        "# Inspiration\n\n<!-- dear-inspiration \(json) -->\n"
    }
}

struct InspirationBoard: View {
    @Environment(NoteStore.self) private var store
    let folder: String

    private var note: Note? {
        store.ordered.first { !$0.isTrashed && $0.folder == folder }
    }

    var body: some View {
        InspirationWeb(json: Inspiration.boardJSON(note?.body ?? Inspiration.emptyBody)) { json in
            guard let note else { return }
            let next = Inspiration.body(json: json)
            if next != note.body { store.replaceBody(note.id, with: next) }
        }
        .background(Color(red: 0.027, green: 0.031, blue: 0.047))
        .task(id: folder) {
            if note == nil {
                store.createNamed(in: folder, body: Inspiration.emptyBody, name: "Inspiration")
            }
        }
    }
}

#if os(macOS)
private struct InspirationWeb: NSViewRepresentable {
    var json: String
    var onSave: (String) -> Void

    func makeCoordinator() -> InspirationBridge { InspirationBridge(onSave: onSave) }

    func makeNSView(context: Context) -> WKWebView {
        context.coordinator.makeView()
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.onSave = onSave
        context.coordinator.show(json, in: view)
    }
}
#else
private struct InspirationWeb: UIViewRepresentable {
    var json: String
    var onSave: (String) -> Void

    func makeCoordinator() -> InspirationBridge { InspirationBridge(onSave: onSave) }

    func makeUIView(context: Context) -> WKWebView {
        context.coordinator.makeView()
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.onSave = onSave
        context.coordinator.show(json, in: view)
    }
}
#endif

private final class InspirationBridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    var onSave: (String) -> Void
    private var loaded = false
    private var pending = ""
    private var shown = ""

    init(onSave: @escaping (String) -> Void) { self.onSave = onSave }

    func makeView() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: "inspiration")
        #if os(iOS)
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        #endif
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = self
        #if os(macOS)
        view.setValue(false, forKey: "drawsBackground")
        #else
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.isScrollEnabled = false
        view.scrollView.bounces = false
        #endif
        if let html = Bundle.main.url(forResource: "inspiration", withExtension: "html", subdirectory: "inspiration") {
            view.loadFileURL(html, allowingReadAccessTo: html.deletingLastPathComponent())
        }
        return view
    }

    func show(_ json: String, in view: WKWebView) {
        pending = json
        guard loaded, json != shown else { return }
        shown = json
        guard let data = try? JSONEncoder().encode(json),
              let literal = String(data: data, encoding: .utf8) else { return }
        let script = "window.DearInspirationHost && window.DearInspirationHost.load(JSON.parse(\(literal)))"
        view.evaluateJavaScript(script, completionHandler: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        shown = ""
        show(pending, in: webView)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let text = message.body as? String else { return }
        shown = text
        onSave(text)
    }
}
