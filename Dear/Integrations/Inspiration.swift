import ImageIO
import SwiftUI
import UniformTypeIdentifiers
import Vision
import WebKit
#if canImport(FoundationModels)
import FoundationModels
#endif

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

    /// The same CloudKit note id on every client for one Inspiration folder, matching `inspirationNoteID` on the web.
    static func noteID(folder: String) -> UUID {
        Kanban.noteID(kind: "inspiration", folder: folder.split(separator: "/").first.map(String.init) ?? folder)
    }

    static func isBoard(_ body: String) -> Bool {
        body.split(separator: "\n").contains { $0.hasPrefix("<!-- dear-inspiration ") && $0.hasSuffix(" -->") }
    }

    @MainActor
    static func boards(in folder: String, store: NoteStore) -> [Note] {
        let top = folder.split(separator: "/").first.map(String.init) ?? folder
        return store.notes.filter { note in
            !note.isTrashed && (note.folder == top || note.folder.hasPrefix(top + "/")) && isBoard(store.currentBody(note.id))
        }
    }

    /// The board a folder shows: its stable id when present, else the lowest id, so the web, Mac, and iPhone agree.
    @MainActor
    static func primary(in folder: String, store: NoteStore) -> Note? {
        let boards = Self.boards(in: folder, store: store)
        let id = Kanban.primaryBoardID(boards.map(\.id.uuidString), preferred: noteID(folder: folder).uuidString)
        return boards.first { $0.id.uuidString == id }
    }

    /// Bubbles, links, and photos of extra board notes join the primary board, matching `mergeBoards` on the web.
    static func merge(_ primary: String, _ extras: [String]) -> String? {
        func object(_ json: String) -> [String: Any]? {
            (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any]
        }
        guard var board = object(primary) else { return nil }
        var entities = board["entities"] as? [[String: Any]] ?? []
        var edges = board["edges"] as? [[String: Any]] ?? []
        var media = board["media"] as? [String: Any] ?? [:]
        var seen = Set(entities.compactMap { $0["id"] as? String })
        var linked = Set(edges.compactMap { $0["id"] as? String })
        for extra in extras.compactMap(object) {
            for item in extra["entities"] as? [[String: Any]] ?? [] {
                guard let id = item["id"] as? String, seen.insert(id).inserted else { continue }
                entities.append(item)
            }
            for edge in extra["edges"] as? [[String: Any]] ?? [] {
                guard let id = edge["id"] as? String, linked.insert(id).inserted else { continue }
                edges.append(edge)
            }
            for (key, value) in extra["media"] as? [String: Any] ?? [:] where media[key] == nil { media[key] = value }
        }
        let used = Set(entities.compactMap { $0["imageId"] as? String })
        media = media.filter { used.contains($0.key) }
        board["version"] = 1
        board["entities"] = entities
        board["edges"] = edges
        board["media"] = media
        guard let data = try? JSONSerialization.data(withJSONObject: board, options: [.withoutEscapingSlashes]) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// A folder keeps one board. Extra board notes (made by two clients at once, or a conflict copy) fold into the primary and go to the Trash.
    @MainActor
    static func fold(in folder: String, store: NoteStore) {
        let boards = Self.boards(in: folder, store: store)
        guard boards.count > 1, let primary = Self.primary(in: folder, store: store) else { return }
        let extras = boards.filter { $0.id != primary.id }
        guard let json = merge(boardJSON(store.currentBody(primary.id)), extras.map { boardJSON(store.currentBody($0.id)) }) else { return }
        let next = body(json: json)
        if next != store.currentBody(primary.id) { store.replaceBody(primary.id, with: next) }
        for extra in extras { store.trash(extra.id) }
    }
}

struct InspirationBoard: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    @Environment(\.bloodPalette) private var palette
    @Environment(\.dearChrome) private var chrome
    @State private var relay = InspirationRelay()
    let folder: String

    private var note: Note? {
        Inspiration.primary(in: folder, store: store)
    }

    private var boardIDs: [UUID] {
        Inspiration.boards(in: folder, store: store).map(\.id)
    }

    var body: some View {
        InspirationWeb(json: Inspiration.boardJSON(note?.body ?? Inspiration.emptyBody), theme: theme, palette: palette, relay: relay) { json in
            guard let note else { return }
            let next = Inspiration.body(json: json)
            if next != note.body { store.replaceBody(note.id, with: next) }
        }
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        #if os(iOS)
        .overlay(alignment: .topTrailing) {
            // The system Paste button reads the pasteboard without the "Allow Paste" prompt.
            PasteButton(supportedContentTypes: [.image]) { providers in
                Task { @MainActor in
                    if let clip = await InspirationClip.load(providers) { relay.paste(clip) }
                }
            }
            .labelStyle(.iconOnly)
            .buttonBorderShape(chrome.flat ? .roundedRectangle(radius: chrome.geometry.action) : .capsule)
            .buttonStyle(.bordered)
            .tint(theme.accentInk)
            .background(theme.backgroundColor, in: RoundedRectangle(cornerRadius: chrome.flat ? chrome.geometry.action : 100))
            .padding(12)
        }
        #endif
        .task(id: folder) {
            // A random id: this can run before iCloud has delivered the board, and a stable id would then overwrite it.
            if note == nil {
                store.createNamed(in: folder, body: Inspiration.emptyBody, name: "Inspiration")
            }
        }
        .onChange(of: boardIDs, initial: true) { _, ids in
            if ids.count > 1 { Inspiration.fold(in: folder, store: store) }
        }
    }
}

/// Hands an image from the SwiftUI Paste button to the board's web view.
private final class InspirationRelay {
    weak var bridge: InspirationBridge?
    weak var view: WKWebView?

    func paste(_ clip: InspirationClip) {
        guard let bridge, let view else { return }
        bridge.paste(clip, into: view)
    }
}

#if os(macOS)
private struct InspirationWeb: NSViewRepresentable {
    var json: String
    var theme: Theme
    var palette: BloodPalette
    var relay: InspirationRelay
    var onSave: (String) -> Void

    func makeCoordinator() -> InspirationBridge { InspirationBridge(onSave: onSave) }

    func makeNSView(context: Context) -> WKWebView {
        let view = context.coordinator.makeView()
        relay.bridge = context.coordinator
        relay.view = view
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.onSave = onSave
        context.coordinator.apply(theme, palette: palette, in: view)
        context.coordinator.show(json, in: view)
    }

    static func dismantleNSView(_ view: WKWebView, coordinator: InspirationBridge) {
        coordinator.stop(view)
    }
}
#else
private struct InspirationWeb: UIViewRepresentable {
    var json: String
    var theme: Theme
    var palette: BloodPalette
    var relay: InspirationRelay
    var onSave: (String) -> Void

    func makeCoordinator() -> InspirationBridge { InspirationBridge(onSave: onSave) }

    func makeUIView(context: Context) -> WKWebView {
        let view = context.coordinator.makeView()
        relay.bridge = context.coordinator
        relay.view = view
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        context.coordinator.onSave = onSave
        context.coordinator.apply(theme, palette: palette, in: view)
        context.coordinator.show(json, in: view)
    }

    static func dismantleUIView(_ view: WKWebView, coordinator: InspirationBridge) {
        coordinator.stop(view)
    }
}
#endif

private final class InspirationBridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    private static let boardHandler = "inspiration"
    private static let describeHandler = "inspirationDescribe"

    var onSave: (String) -> Void
    private var loaded = false
    private var pending = ""
    private var shown = ""
    private var appearance: (Theme, BloodPalette)?
    private var themed = ""
    #if os(macOS)
    private var pasteMonitor: Any?
    #endif

    init(onSave: @escaping (String) -> Void) { self.onSave = onSave }

    func makeView() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.userContentController.add(self, name: Self.boardHandler)
        config.userContentController.add(self, name: Self.describeHandler)
        #if os(iOS)
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        #endif
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = self
        view.uiDelegate = self
        #if os(macOS)
        view.setValue(false, forKey: "drawsBackground")
        watchPaste(view)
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

    /// Keep the raw globe signal separate from the readable foreground on the inspector.
    func apply(_ theme: Theme, palette: BloodPalette, in view: WKWebView) {
        appearance = (theme, palette)
        let css = { (hex: String) in hex.hasPrefix("#") ? hex : "#" + hex }
        let colors: [String: Any] = [
            "id": theme.id, "dark": theme.isDark, "background": css(theme.background),
            "sidebar": css(theme.sidebar), "text": css(theme.text),
            "accent": css(theme.accent), "link": css(theme.link),
            "button": css(palette.button), "buttonText": css(palette.buttonText),
        ]
        guard loaded, let data = try? JSONSerialization.data(withJSONObject: colors, options: [.sortedKeys]),
              let json = String(data: data, encoding: .utf8), json != themed else { return }
        themed = json
        view.evaluateJavaScript("window.DearInspirationHost && window.DearInspirationHost.theme(\(json)); void 0", completionHandler: nil)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        shown = ""
        themed = ""
        if let (theme, palette) = appearance { apply(theme, palette: palette, in: webView) }
        show(pending, in: webView)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let text = message.body as? String else { return }
        if message.name == Self.describeHandler {
            describe(text, in: message.webView)
            return
        }
        shown = text
        onSave(text)
    }

    func stop(_ view: WKWebView) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: Self.boardHandler)
        view.configuration.userContentController.removeScriptMessageHandler(forName: Self.describeHandler)
        #if os(macOS)
        if let pasteMonitor { NSEvent.removeMonitor(pasteMonitor) }
        pasteMonitor = nil
        #endif
    }

    /// Adds a pasted image to the globe, which makes a bubble and asks `describe` for its name.
    func paste(_ clip: InspirationClip, into view: WKWebView) {
        guard loaded, let image = InspirationClip.dataURL(clip.data), let url = Self.literal(image),
              let data = try? JSONSerialization.data(withJSONObject: clip.hints),
              let hints = String(data: data, encoding: .utf8) else { return }
        view.evaluateJavaScript("window.DearInspirationHost && window.DearInspirationHost.paste(\(url), \(hints)); void 0", completionHandler: nil)
    }

    private struct DescribeAsk: Decodable {
        let id: String
        let image: String
        let hints: [String: String]
    }

    private func describe(_ text: String, in view: WKWebView?) {
        guard let ask = try? JSONDecoder().decode(DescribeAsk.self, from: Data(text.utf8)),
              let comma = ask.image.firstIndex(of: ","),
              let image = Data(base64Encoded: String(ask.image[ask.image.index(after: comma)...])) else { return }
        let id = ask.id, hints = ask.hints
        Task.detached(priority: .userInitiated) { [weak view] in
            let title = await InspirationNamer.title(for: image, hints: hints)
            await InspirationBridge.answer(id, title: title, in: view)
        }
    }

    @MainActor private static func answer(_ id: String, title: String, in view: WKWebView?) {
        guard let view, let id = literal(id), let name = literal(title) else { return }
        view.evaluateJavaScript("window.DearInspirationHost && window.DearInspirationHost.described(\(id), \(name)); void 0", completionHandler: nil)
    }

    private static func literal(_ text: String) -> String? {
        guard let data = try? JSONEncoder().encode(text) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    #if os(macOS)
    /// Without this, WKWebView on the Mac ignores the bubble's file input.
    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.allowedContentTypes = [.image]
        let finish: (NSApplication.ModalResponse) -> Void = { response in
            completionHandler(response == .OK ? panel.urls : nil)
        }
        if let window = webView.window {
            panel.beginSheetModal(for: window, completionHandler: finish)
        } else {
            panel.begin(completionHandler: finish)
        }
    }

    /// Command-V with an image on the pasteboard goes to the globe; anything else pastes as usual.
    private func watchPaste(_ view: WKWebView) {
        pasteMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self, weak view] event in
            guard let self, let view,
                  event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
                  event.charactersIgnoringModifiers?.lowercased() == "v",
                  let window = view.window, event.window === window,
                  let responder = window.firstResponder as? NSView,
                  responder === view || responder.isDescendant(of: view),
                  let clip = InspirationClip.pasteboard(.general) else { return event }
            self.paste(clip, into: view)
            return nil
        }
    }
    #endif
}

/// An image from the pasteboard and what came with it: a file name, link, text or HTML.
private struct InspirationClip {
    static let maxPixels = 1024
    var data: Data
    var hints: [String: String]

    private static func clipped(_ text: String, _ limit: Int = 200) -> String {
        String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(limit))
    }

    #if os(macOS)
    static func pasteboard(_ board: NSPasteboard) -> InspirationClip? {
        var hints: [String: String] = [:]
        if let html = board.string(forType: .html) { hints["html"] = String(html.prefix(20_000)) }
        if let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], let file = files.first {
            guard UTType(filenameExtension: file.pathExtension)?.conforms(to: .image) == true,
                  let data = try? Data(contentsOf: file) else { return nil }
            hints["name"] = file.lastPathComponent
            return InspirationClip(data: data, hints: hints)
        }
        if let text = board.string(forType: .string) { hints["text"] = clipped(text) }
        if let link = board.string(forType: .URL), link.lowercased().hasPrefix("http") { hints["url"] = String(link.prefix(500)) }
        let types: [NSPasteboard.PasteboardType] = [.png, NSPasteboard.PasteboardType(UTType.jpeg.identifier), NSPasteboard.PasteboardType(UTType.heic.identifier), .tiff]
        for type in types {
            if let data = board.data(forType: type), data.count > 8 { return InspirationClip(data: data, hints: hints) }
        }
        return nil
    }
    #endif

    static func load(_ providers: [NSItemProvider]) async -> InspirationClip? {
        for provider in providers {
            guard let type = provider.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .image) == true }) else { continue }
            let data: Data? = await withCheckedContinuation { done in
                _ = provider.loadDataRepresentation(forTypeIdentifier: type) { data, _ in done.resume(returning: data) }
            }
            guard let data, data.count > 8 else { continue }
            var hints: [String: String] = [:]
            if let name = provider.suggestedName, !name.isEmpty { hints["name"] = name }
            return InspirationClip(data: data, hints: hints)
        }
        return nil
    }

    /// A data URL no wider or taller than `maxPixels`: PNG when the image has transparency, JPEG otherwise.
    static func dataURL(_ data: Data) -> String? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let opaque = [CGImageAlphaInfo.none, CGImageAlphaInfo.noneSkipFirst, CGImageAlphaInfo.noneSkipLast].contains(image.alphaInfo)
        let type = opaque ? UTType.jpeg : UTType.png
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return "data:\(type.preferredMIMEType ?? "image/jpeg");base64,\((out as Data).base64EncodedString())"
    }
}

/// Names a pasted image on this device: Apple Intelligence when it is on, otherwise Vision labels and text.
enum InspirationNamer {
    static let maxLength = 15
    static let minLength = 3
    private static let vague: Set<String> = ["outdoor", "indoor", "structure", "material", "textile", "people", "adult", "liquid", "sky", "art", "illustrations", "graphic", "machine", "conveyance", "interior_room", "wood_processed"]
    private static let texty: Set<String> = ["document", "screenshot", "text", "printed_page", "poster", "sign", "menu", "receipt", "handwriting", "book"]

    /// Up to 15 characters of whole words, or "" when fewer than 3 are left. Matches `bubbleTitle` in globe.js.
    static func clean(_ raw: String) -> String {
        let allowed = CharacterSet.letters.union(.decimalDigits).union(CharacterSet(charactersIn: "'&- "))
        let scalars = raw.replacingOccurrences(of: "_", with: " ").unicodeScalars.map { allowed.contains($0) ? $0 : " " }
        let words = String(String.UnicodeScalarView(scalars)).split(whereSeparator: \.isWhitespace).map(String.init)
        var out = ""
        for word in words {
            let next = out.isEmpty ? word : out + " " + word
            if next.count > maxLength { break }
            out = next
        }
        if out.isEmpty, let first = words.first { out = String(first.prefix(maxLength)) }
        out = out.trimmingCharacters(in: CharacterSet(charactersIn: "'&- "))
        guard out.count >= minLength else { return "" }
        return out.prefix(1).uppercased() + out.dropFirst()
    }

    static func title(for data: Data, hints: [String: String]) async -> String {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return "" }
        let seen = look(at: image)
        #if canImport(FoundationModels)
        if #available(macOS 26, iOS 26, *), let named = await InspirationModelNamer.title(labels: seen.labels, text: seen.headline, hints: hints) {
            return named
        }
        #endif
        let guess = clean(hints["guess"] ?? "")
        if !guess.isEmpty { return guess }
        let headline = clean(seen.headline)
        if !headline.isEmpty, seen.labels.first.map({ texty.contains($0) }) ?? true { return headline }
        if let label = seen.labels.first(where: { !vague.contains($0) && !texty.contains($0) }) { return clean(label) }
        return headline
    }

    /// Vision's labels, most confident first, and the largest line of text.
    static func look(at image: CGImage) -> (labels: [String], headline: String) {
        let classify = VNClassifyImageRequest()
        let read = VNRecognizeTextRequest()
        read.recognitionLevel = .fast
        read.usesLanguageCorrection = false
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([classify, read])
        let labels = (classify.results ?? [])
            .filter { $0.confidence > 0.3 }
            .sorted { $0.confidence > $1.confidence }
            .map(\.identifier)
        let lines = (read.results ?? []).compactMap { observation -> (text: String, height: CGFloat)? in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            return (text, observation.boundingBox.height)
        }
        return (labels, lines.max { $0.height < $1.height }?.text ?? "")
    }
}

#if canImport(FoundationModels)
@available(macOS 26, iOS 26, *)
@Generable
struct InspirationAITitle {
    @Guide(description: "A title of 3 to 15 characters, one word or a short phrase naming the picture's topic")
    var title: String
}

@available(macOS 26, iOS 26, *)
enum InspirationModelNamer {
    static func title(labels: [String], text: String, hints: [String: String]) async -> String? {
        guard case .available = SystemLanguageModel.default.availability else { return nil }
        var lines: [String] = []
        if !labels.isEmpty { lines.append("Vision recognized, most likely first: " + labels.prefix(6).map { $0.replacingOccurrences(of: "_", with: " ") }.joined(separator: ", ")) }
        if !text.isEmpty { lines.append("Largest text in the picture: " + String(text.prefix(200))) }
        for key in ["alt", "title", "name", "url", "text"] {
            if let value = hints[key], !value.isEmpty { lines.append("\(key): " + String(value.prefix(200))) }
        }
        guard !lines.isEmpty else { return nil }
        let session = LanguageModelSession(instructions: """
            You name pictures on a personal mood board. Give a title of 3 to 15 characters, \
            one word or a short phrase naming the picture's topic, from what was recognized in it.
            """)
        guard let reply = try? await session.respond(to: "Picture:\n\(lines.joined(separator: "\n"))", generating: InspirationAITitle.self) else { return nil }
        let title = InspirationNamer.clean(reply.content.title)
        return title.isEmpty ? nil : title
    }
}
#endif
