import SwiftUI
import UniformTypeIdentifiers

/// A picture on the pasteboard wins over a link or a file name. A paragraph of text still wins.
enum PastedImage {
    static func textAllowsPicture(_ text: String?) -> Bool {
        let trimmed = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !Self.singleLine(text) { return false }
        if trimmed.isEmpty { return true }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") { return true }
        let ext = (trimmed as NSString).pathExtension.lowercased()
        return ["png", "jpg", "jpeg", "gif", "webp", "heic", "tif", "tiff", "bmp"].contains(ext)
            && !trimmed.contains("/") && !trimmed.contains("\\")
    }

    /// A paragraph of text still wins. A caption, file name, or link does not.
    static func singleLine(_ text: String?) -> Bool {
        let trimmed = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.contains(where: \.isNewline) && trimmed.count <= 300
    }
}

/// Shared incremental-restyle bookkeeping for both platforms.
/// A keystroke restyles only the edited lines; a full pass happens on load, style change, or when a code fence changes.
final class RestyleTracker {
    private var edited: NSRange?
    private var fenceCount = 0

    func reset(_ text: NSString) {
        edited = nil
        fenceCount = MarkdownHighlighter.fenceLines(in: text)
    }

    /// Record an edit reported by the text storage (range in post-edit coordinates).
    func noteEdit(_ range: NSRange) {
        edited = edited.map { NSUnionRange($0, range) } ?? range
    }

    /// Returns the range to restyle, or nil for a full restyle.
    func takeRange(text: NSString) -> NSRange? {
        defer { edited = nil }
        guard let r = edited else { return nil }
        let fences = MarkdownHighlighter.fenceLines(in: text)
        if fences != fenceCount { fenceCount = fences; return nil }
        let clamped = NSRange(location: min(r.location, text.length), length: min(r.length, text.length - min(r.location, text.length)))
        let lines = text.lineRange(for: clamped)
        let s = text.substring(with: lines)
        if s.contains("```") || s.contains("~~~") { return nil }
        return lines
    }
}

/// Lets toolbar buttons format the text in the editor. Edits go through the text view, so they are undoable.
@MainActor @Observable
final class EditorController {
    /// The title typed after an unclosed `[[`; nil when not in a wiki link.
    var wikiQuery: String?
    /// Note titles matching `wikiQuery`, and the highlighted one.
    var wikiSuggestions: [String] = []
    var wikiSelected = 0
    /// Mac: where the caret is, in the editor's coordinates (top-left origin), to place the suggestion list.
    var caretRect: CGRect = .zero
    var typing = false
    @ObservationIgnored private var typingTask: Task<Void, Never>?

    func noteTyping() {
        typing = true
        typingTask?.cancel()
        typingTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled else { return }
            typing = false
        }
    }

    func setWiki(_ query: String?, suggestions: [String]) {
        if wikiQuery != query { wikiQuery = query }
        if wikiSuggestions != suggestions { wikiSuggestions = suggestions; wikiSelected = 0 }
    }

    /// Board lanes a selection can be sent to, and what sending does. Set by the note view.
    @ObservationIgnored var selectionTargets: (() -> [KanbanTarget])?
    @ObservationIgnored var sendSelection: ((String, KanbanTarget) -> Void)?

    #if canImport(AppKit)
    /// "Send Selection to" with one item per lane. `fetch` reads the selected text when an item is chosen.
    func sendMenuItem(fetch: @escaping (@escaping (String) -> Void) -> Void) -> NSMenuItem? {
        guard let targets = selectionTargets?(), !targets.isEmpty, let send = sendSelection else { return nil }
        let menu = NSMenu()
        for target in targets {
            let action = MenuAction { fetch { text in send(text, target) } }
            let entry = NSMenuItem(title: target.label, action: #selector(MenuAction.fire(_:)), keyEquivalent: "")
            entry.target = action
            entry.representedObject = action
            menu.addItem(entry)
        }
        let item = NSMenuItem(title: "Send Selection to", action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }
    #else
    func sendMenu(selection: String) -> UIMenu? {
        guard let targets = selectionTargets?(), !targets.isEmpty, let send = sendSelection else { return nil }
        let actions = targets.map { target in
            UIAction(title: target.label, image: UIImage(systemName: "rectangle.split.3x1")) { _ in send(selection, target) }
        }
        return UIMenu(title: "Send Selection to", image: UIImage(systemName: "paperplane"), children: actions)
    }
    #endif

    #if canImport(AppKit)
    @ObservationIgnored weak var textView: NSTextView?
    @ObservationIgnored weak var renderedEditor: RenderedMarkdownEditor.Coordinator?

    func perform(_ action: MarkdownAction) {
        if let renderedEditor { renderedEditor.perform(action); return }
        guard let tv = textView else { return }
        EditorEdits.apply(MarkdownFormat.edit(action, in: tv.string as NSString, selection: tv.selectedRange()), to: tv)
    }

    func completeWiki(_ title: String) {
        guard let tv = textView, let q = WikiLink.openQuery(in: tv.string as NSString, caret: tv.selectedRange().location) else { return }
        EditorEdits.apply(EditorEdits.wikiCompletion(title, replacing: q.range, in: tv.string as NSString), to: tv)
        setWiki(nil, suggestions: [])
    }

    /// Inserts markdown for attached files at the caret, each on its own line.
    func insertAttachments(_ parts: [String]) {
        guard !parts.isEmpty else { return }
        if let renderedEditor { renderedEditor.insertAttachments(parts); return }
        guard let tv = textView else { return }
        EditorEdits.apply(EditorEdits.attachmentInsertion(parts, in: tv.string as NSString, selection: tv.selectedRange()), to: tv)
    }
    #else
    @ObservationIgnored weak var textView: UITextView?
    /// Restyles and reports the text if UIKit did not send textViewDidChange for the edit.
    @ObservationIgnored var afterEdit: ((UITextView) -> Void)?

    func perform(_ action: MarkdownAction) {
        guard let tv = textView else { return }
        EditorEdits.apply(MarkdownFormat.edit(action, in: tv.text as NSString, selection: tv.selectedRange), to: tv, afterEdit: afterEdit)
    }

    func completeWiki(_ title: String) {
        guard let tv = textView, let q = WikiLink.openQuery(in: tv.text as NSString, caret: tv.selectedRange.location) else { return }
        EditorEdits.apply(EditorEdits.wikiCompletion(title, replacing: q.range, in: tv.text as NSString), to: tv, afterEdit: afterEdit)
        setWiki(nil, suggestions: [])
    }

    func insertAttachments(_ parts: [String]) {
        guard let tv = textView, !parts.isEmpty else { return }
        EditorEdits.apply(EditorEdits.attachmentInsertion(parts, in: tv.text as NSString, selection: tv.selectedRange), to: tv, afterEdit: afterEdit)
    }
    #endif
}

/// Applying a `TextEdit` to the text view as one undoable step.
@MainActor
enum EditorEdits {
    /// Replaces the partial title with the full one and closes the link (unless `]]` already follows).
    static func wikiCompletion(_ title: String, replacing range: NSRange, in text: NSString) -> TextEdit {
        let after = NSMaxRange(range)
        let closed = after + 2 <= text.length && text.substring(with: NSRange(location: after, length: 2)) == "]]"
        let replacement = closed ? title : title + "]]"
        let caret = range.location + (title as NSString).length + 2
        return TextEdit(range: range, replacement: replacement, selection: NSRange(location: caret, length: 0))
    }

    /// Puts attachment markdown in place of the selection, each on its own line, with the caret on the line after.
    static func attachmentInsertion(_ parts: [String], in text: NSString, selection sel: NSRange) -> TextEdit {
        let newline: unichar = 10
        var s = parts.joined(separator: "\n")
        let end = NSMaxRange(sel)
        if sel.location > 0 && text.character(at: sel.location - 1) != newline { s = "\n" + s }
        let followedByNewline = end < text.length && text.character(at: end) == newline
        if !followedByNewline { s += "\n" }
        let caret = sel.location + (s as NSString).length + (followedByNewline ? 1 : 0)
        return TextEdit(range: sel, replacement: s, selection: NSRange(location: caret, length: 0))
    }

    #if canImport(AppKit)
    static func apply(_ e: TextEdit, to tv: NSTextView, select: Bool = true) {
        let old = tv.selectedRange()
        // Its own undo step, not merged into the typing before or after it.
        tv.breakUndoCoalescing()
        if tv.shouldChangeText(in: e.range, replacementString: e.replacement) {
            tv.textStorage?.replaceCharacters(in: e.range, with: e.replacement)
            tv.didChangeText()
        }
        tv.breakUndoCoalescing()
        if select {
            tv.setSelectedRange(e.selection)
            tv.scrollRangeToVisible(e.selection)
            tv.window?.makeFirstResponder(tv)
        } else {
            let delta = (e.replacement as NSString).length - e.range.length
            let loc = old.location > e.range.location ? max(e.range.location, old.location + delta) : old.location
            tv.setSelectedRange(NSRange(location: min(loc, (tv.string as NSString).length), length: 0))
        }
    }
    #else
    static func apply(_ e: TextEdit, to tv: UITextView, select: Bool = true, afterEdit: ((UITextView) -> Void)?) {
        guard let start = tv.position(from: tv.beginningOfDocument, offset: e.range.location),
              let end = tv.position(from: start, offset: e.range.length),
              let r = tv.textRange(from: start, to: end) else { return }
        let old = tv.selectedRange
        tv.replace(r, withText: e.replacement)
        afterEdit?(tv)
        if select {
            tv.selectedRange = e.selection
            tv.scrollRangeToVisible(e.selection)
        } else if tv.isFirstResponder {
            tv.selectedRange = old
        }
    }
    #endif
}

/// Finds the task box or link at a character index (a click lands between characters, so both sides count).
enum EditorHit {
    case task(NSRange)
    case link(LinkTarget)

    static func at(_ index: Int, in storage: NSTextStorage, links: Bool) -> EditorHit? {
        for j in [index, index - 1] where j >= 0 && j < storage.length {
            let line = (storage.string as NSString).lineRange(for: NSRange(location: j, length: 0))
            var r = NSRange()
            if storage.attribute(.dearTask, at: j, longestEffectiveRange: &r, in: line) != nil { return .task(r) }
            if links, let s = storage.attribute(.dearLink, at: j, longestEffectiveRange: &r, in: line) as? String,
               let t = LinkTarget(encoded: s) { return .link(t) }
        }
        return nil
    }
}

/// An image line is one object. Backspace and Delete remove the whole picture, not one markdown character.
enum ImageText {
    static func line(covering index: Int, in storage: NSTextStorage) -> NSRange? {
        guard index >= 0, index < storage.length else { return nil }
        var range = NSRange()
        guard storage.attribute(.dearImage, at: index, effectiveRange: &range) != nil else { return nil }
        return (storage.string as NSString).lineRange(for: range)
    }

    /// The image a backspace at `caret` should remove: the picture under the caret, or the one on the line just above.
    static func backwardLine(caret: Int, in storage: NSTextStorage) -> NSRange? {
        guard caret > 0, let direct = line(covering: caret - 1, in: storage) else {
            let ns = storage.string as NSString
            guard caret >= 2, ns.character(at: caret - 1) == 10, let line = line(covering: caret - 2, in: storage),
                  NSMaxRange(line) == caret else { return nil }
            return line
        }
        return direct
    }

    /// Grows a selection so every image it touches is removed whole.
    static func deletion(_ proposed: NSRange, in storage: NSTextStorage) -> NSRange {
        let ns = storage.string as NSString
        guard proposed.length > 0, ns.length > 0 else { return proposed }
        var start = proposed.location
        var end = min(NSMaxRange(proposed), ns.length)
        var index = start
        var changed = false
        while index < end {
            if let line = line(covering: index, in: storage) {
                start = min(start, line.location)
                end = max(end, min(NSMaxRange(line), ns.length))
                changed = true
                index = max(index + 1, NSMaxRange(line))
            } else {
                index += 1
            }
        }
        return changed ? NSRange(location: start, length: end - start) : proposed
    }

    /// The picture drawn under a line, when the click lands on the bitmap rather than the markdown.
    static func pictureLine(at point: CGPoint, origin: CGPoint, layout: NSTextLayoutManager, storage: NSTextStorage) -> NSRange? {
        let local = CGPoint(x: point.x - origin.x, y: point.y - origin.y)
        guard let fragment = layout.textLayoutFragment(for: local) as? ImageLayoutFragment,
              let rect = fragment.pictureRect(in: fragment.layoutFragmentFrame), rect.contains(local) else { return nil }
        return line(covering: fragment.characterIndex, in: storage)
    }
}

#if canImport(AppKit)
/// The Mac editor: clicking a task box toggles it, and Cmd-click (or the menu) opens a link.
final class DearTextView: NSTextView {
    var onToggleTask: ((NSRange) -> Void)?
    var onOpenLink: ((LinkTarget) -> Void)?

    private func index(at event: NSEvent) -> Int {
        characterIndexForInsertion(at: convert(event.locationInWindow, from: nil))
    }

    private func hit(_ event: NSEvent, links: Bool) -> EditorHit? {
        guard let storage = textStorage else { return nil }
        let i = index(at: event)
        return i == NSNotFound ? nil : EditorHit.at(i, in: storage, links: links)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 1, !hasMarkedText() {
            switch hit(event, links: event.modifierFlags.contains(.command)) {
            case .task(let r)?: onToggleTask?(r); return
            case .link(let t)?: onOpenLink?(t); return
            case nil: break
            }
        }
        super.mouseDown(with: event)
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        if hit(event, links: event.modifierFlags.contains(.command)) != nil { NSCursor.pointingHand.set() }
    }

    override func deleteBackward(_ sender: Any?) {
        if deleteImage(forward: false) { return }
        super.deleteBackward(sender)
    }

    override func deleteForward(_ sender: Any?) {
        if deleteImage(forward: true) { return }
        super.deleteForward(sender)
    }

    /// Removes a whole picture when Backspace or Delete touches its line.
    private func deleteImage(forward: Bool) -> Bool {
        guard let storage = textStorage else { return false }
        let sel = selectedRange()
        let target: NSRange
        if sel.length > 0 {
            let expanded = ImageText.deletion(sel, in: storage)
            guard expanded != sel else { return false }
            target = expanded
        } else if forward {
            guard let line = ImageText.line(covering: sel.location, in: storage) else { return false }
            target = line
        } else if let line = ImageText.backwardLine(caret: sel.location, in: storage) {
            target = line
        } else {
            return false
        }
        insertText("", replacementRange: target)
        return true
    }

    private func imageLine(at event: NSEvent) -> NSRange? {
        guard let storage = textStorage, storage.length > 0 else { return nil }
        let point = convert(event.locationInWindow, from: nil)
        if let layout = textLayoutManager,
           let line = ImageText.pictureLine(at: point, origin: textContainerOrigin, layout: layout, storage: storage) {
            return line
        }
        let i = index(at: event)
        guard i != NSNotFound else { return nil }
        let probe = min(i, storage.length - 1)
        return ImageText.line(covering: probe, in: storage) ?? ImageText.backwardLine(caret: min(i, storage.length), in: storage)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        var menu = super.menu(for: event)
        if let line = imageLine(at: event) {
            let host = menu ?? NSMenu()
            menu = host
            let item = NSMenuItem(title: "Delete Image", action: #selector(deleteImageItem(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = NSValue(range: line)
            host.insertItem(item, at: 0)
        }
        if case .link(let t)? = hit(event, links: true) {
            let host = menu ?? NSMenu()
            menu = host
            let item = NSMenuItem(title: "Open Link", action: #selector(openLinkItem(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = t.encoded
            host.insertItem(.separator(), at: 0)
            host.insertItem(item, at: 0)
        }
        let selected = selectedRange()
        if selected.length > 0 {
            let text = (string as NSString).substring(with: selected)
            if let item = controller?.sendMenuItem(fetch: { done in done(text) }) {
                let host = menu ?? NSMenu()
                menu = host
                host.insertItem(.separator(), at: 0)
                host.insertItem(item, at: 0)
            }
        }
        return menu
    }

    @objc private func deleteImageItem(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? NSValue else { return }
        insertText("", replacementRange: value.rangeValue)
    }

    @objc private func openLinkItem(_ sender: NSMenuItem) {
        if let s = sender.representedObject as? String, let t = LinkTarget(encoded: s) { onOpenLink?(t) }
    }

    weak var controller: EditorController?

    // MARK: Pasting and dropping files

    /// Files or a picture pasted or dropped in become attachments. Set this, then call `updateDragTypeRegistration()`.
    var onAttach: (([AttachmentSource]) -> Void)?

    /// What on a pasteboard should become attachments. Picture bytes win over a file URL, which the sandbox often cannot read.
    static func attachments(from pb: NSPasteboard) -> [AttachmentSource]? {
        if let image = pastedImage(from: pb), PastedImage.singleLine(pb.string(forType: .string)) { return [image] }
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            let files = urls.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true }
            return files.isEmpty ? nil : files.map { .file($0) }
        }
        return nil
    }

    /// PNG, JPEG, TIFF, or any picture AppKit can read from the pasteboard, including a screenshot.
    private static func pastedImage(from pb: NSPasteboard) -> AttachmentSource? {
        if let png = pb.data(forType: .png), png.count > 8 { return .data(png, ext: "png") }
        for (type, ext) in [(NSPasteboard.PasteboardType("public.jpeg"), "jpg"), (NSPasteboard.PasteboardType("public.jpg"), "jpg")] {
            if let data = pb.data(forType: type), data.count > 8 { return .data(data, ext: ext) }
        }
        if let tiff = pb.data(forType: .tiff), let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]), png.count > 8 {
            return .data(png, ext: "png")
        }
        guard NSImage.canInit(with: pb), let image = NSImage(pasteboard: pb),
              let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]), png.count > 8 else { return nil }
        return .data(png, ext: "png")
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        onAttach == nil ? super.readablePasteboardTypes : super.readablePasteboardTypes + [.fileURL, .png, .tiff]
    }

    override func paste(_ sender: Any?) {
        if let onAttach, let items = Self.attachments(from: .general) { onAttach(items); return }
        if pasteDetectedCode(NSPasteboard.general.string(forType: .string), into: string, at: selectedRange()) { return }
        super.paste(sender)
    }

    /// Wraps a pasted snippet in a language fence when the detector says it is code.
    private func pasteDetectedCode(_ text: String?, into note: String, at selection: NSRange) -> Bool {
        guard let text, !text.isEmpty else { return false }
        if CodeBlocks.caretInsideFence(note, at: selection.location) { return false }
        guard let wrapped = CodeDetect.pastedMarkdown(text) else { return false }
        let ns = note as NSString
        let prefix = selection.location > 0 && ns.character(at: selection.location - 1) != 10 ? "\n" : ""
        let end = NSMaxRange(selection)
        let suffix = end < ns.length && ns.character(at: end) != 10 ? "\n" : ""
        insertText(prefix + wrapped + suffix, replacementRange: selection)
        return true
    }

    override func dragOperation(for dragInfo: NSDraggingInfo, type: NSPasteboard.PasteboardType) -> NSDragOperation {
        if onAttach != nil, dragInfo.draggingSource as? NSTextView !== self,
           Self.attachments(from: dragInfo.draggingPasteboard) != nil { return .copy }
        return super.dragOperation(for: dragInfo, type: type)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let onAttach, sender.draggingSource as? NSTextView !== self, let items = Self.attachments(from: sender.draggingPasteboard) {
            let i = characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil))
            if i != NSNotFound { setSelectedRange(NSRange(location: i, length: 0)) }
            window?.makeFirstResponder(self)
            onAttach(items)
            return true
        }
        return super.performDragOperation(sender)
    }
}

struct MarkdownEditor: NSViewRepresentable {
    var noteID: UUID
    /// Text to show when the view is created or when `revision` changes (an outside edit).
    var text: String
    var revision: Int
    var style: EditorStyle
    var controller: EditorController? = nil
    var onOpenLink: ((LinkTarget) -> Void)? = nil
    /// Note titles matching what's typed after `[[`.
    var titleCompletions: ((String) -> [String])? = nil
    /// The note's image files by lowercased name, drawn under their `![](…)` lines.
    var images: [String: URL] = [:]
    var onAttach: (([AttachmentSource]) -> Void)? = nil
    /// Skills stay plain text: no Markdown styling, code highlighting, or inline pictures.
    var plain = false
    var onChange: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.drawsBackground = false
        let size = scroll.contentSize
        // TextKit 2 (the default for a text view made this way); nothing here touches the layout manager.
        let tv = DearTextView(frame: NSRect(origin: .zero, size: size))
        tv.minSize = NSSize(width: 0, height: size.height)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.containerSize = NSSize(width: size.width, height: CGFloat.greatestFiniteMagnitude)
        tv.textContainer?.widthTracksTextView = true
        tv.delegate = context.coordinator
        tv.isRichText = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.usesFindBar = true
        tv.isIncrementalSearchingEnabled = true
        tv.textContainerInset = NSSize(width: 32, height: 28)
        tv.string = text
        tv.textStorage?.delegate = context.coordinator
        tv.drawsBackground = false
        scroll.documentView = tv
        let c = context.coordinator
        tv.onToggleTask = { [weak c] r in c?.toggleTask(r) }
        tv.onOpenLink = { [weak c] t in c?.parent.onOpenLink?(t) }
        tv.controller = controller
        if onAttach != nil { tv.onAttach = { [weak c] items in c?.parent.onAttach?(items) } }
        tv.updateDragTypeRegistration()
        c.inline.files = images
        c.inline.onLoaded = { [weak c] in c?.invalidateImages() }
        c.inline.next = tv.textLayoutManager?.delegate
        tv.textLayoutManager?.delegate = c.inline
        tv.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(c, selector: #selector(Coordinator.frameChanged), name: NSView.frameDidChangeNotification, object: tv)
        c.textView = tv
        c.noteID = noteID
        c.revision = revision
        c.restyle(force: true)
        controller?.textView = tv
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let c = context.coordinator
        c.parent = self
        guard let tv = c.textView else { return }
        let switching = c.noteID != noteID
        if switching { c.noteID = noteID }
        // Only an outside edit, or another note, replaces the text. Typing never round-trips through SwiftUI.
        if switching || revision != c.revision {
            c.revision = revision
            if switching || tv.string != text {
                let sel = tv.selectedRange()
                c.loadingText = true
                tv.string = text
                c.loadingText = false
                let caret = switching ? 0 : min(sel.location, (text as NSString).length)
                tv.setSelectedRange(NSRange(location: caret, length: 0))
                c.restyle(force: true)
                return
            }
        }
        c.restyle(force: false)
        if !plain && images != c.inline.files {
            c.inline.files = images
            c.applyImages(nil)
            c.invalidateImages()
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
        var parent: MarkdownEditor
        weak var textView: DearTextView?
        var noteID: UUID?
        var revision = 0
        private var lastStyle: EditorStyle?
        private var lastPlain = false
        private let tracker = RestyleTracker()
        let inline = InlineImages()
        init(_ p: MarkdownEditor) { parent = p }

        private var textWidth: CGFloat {
            guard let tv = textView else { return 0 }
            return tv.bounds.width - 2 * tv.textContainerInset.width - 2 * (tv.textContainer?.lineFragmentPadding ?? 0)
        }

        /// Spacing under picture lines in `range` (all lines when nil), after highlighting.
        func applyImages(_ range: NSRange?) {
            guard let storage = textView?.textStorage else { return }
            storage.beginEditing()
            inline.applySpacing(to: storage, in: range, width: textWidth)
            storage.endEditing()
        }

        func invalidateImages() {
            guard let tv = textView, let storage = tv.textStorage else { return }
            InlineImages.invalidate(storage, in: tv.textLayoutManager)
            tv.needsDisplay = true
        }

        @objc func frameChanged() {
            guard abs(textWidth - inline.width) > 0.5 else { return }
            applyImages(nil)
            invalidateImages()
        }

        /// Full restyle when forced or when the style changed; otherwise nothing.
        func restyle(force: Bool) {
            guard let tv = textView, let storage = tv.textStorage else { return }
            if !force && lastStyle == parent.style && lastPlain == parent.plain { return }
            lastStyle = parent.style
            lastPlain = parent.plain
            let s = parent.style
            let accent = s.accentInk
            tv.insertionPointColor = accent
            tv.selectedTextAttributes = [.backgroundColor: accent, .foregroundColor: PlatformColor(hex: s.theme.background)]
            tv.typingAttributes = [.font: s.baseFont, .foregroundColor: PlatformColor(hex: s.theme.text)]
            tracker.reset(storage.string as NSString)
            if parent.plain {
                applyPlain(to: storage, style: s)
                return
            }
            MarkdownHighlighter.apply(to: storage, style: s)
            applyImages(nil)
        }

        private func applyPlain(to storage: NSTextStorage, style: EditorStyle) {
            let para = NSMutableParagraphStyle()
            para.lineSpacing = CGFloat(style.lineSpacing)
            storage.beginEditing()
            storage.setAttributes([
                .font: style.baseFont,
                .foregroundColor: PlatformColor(hex: style.theme.text),
                .paragraphStyle: para,
            ], range: NSRange(location: 0, length: storage.length))
            storage.endEditing()
        }

        @MainActor func toggleTask(_ box: NSRange) {
            guard let tv = textView, let e = MarkdownFormat.toggleTask(in: tv.string as NSString, box: box) else { return }
            EditorEdits.apply(e, to: tv, select: false)
        }

        /// True while the text is replaced from outside (a revision change), which is not a user edit.
        var loadingText = false
        private var dirty = false
        private var commitScheduled = false

        func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions, range editedRange: NSRange, changeInLength delta: Int) {
            guard editedMask.contains(.editedCharacters), !loadingText else { return }
            tracker.noteEdit(editedRange)
            dirty = true
            // Undo and redo change the text without sending textDidChange; this catches every edit.
            guard !commitScheduled else { return }
            commitScheduled = true
            DispatchQueue.main.async { [weak self] in
                self?.commitScheduled = false
                self?.commit()
            }
        }

        func textDidChange(_ notification: Notification) {
            commit()
            updateWiki()
        }

        func textViewDidChangeSelection(_ notification: Notification) { updateWiki() }

        /// Esc hides the list for the link being typed until the caret leaves it.
        private var dismissedAt: Int?

        /// Shows matching titles while the caret follows an unclosed `[[`.
        @MainActor private func updateWiki() {
            guard let tv = textView, let controller = parent.controller else { return }
            let sel = tv.selectedRange()
            guard sel.length == 0, !tv.hasMarkedText(), let q = WikiLink.openQuery(in: tv.string as NSString, caret: sel.location) else {
                dismissedAt = nil
                controller.setWiki(nil, suggestions: [])
                return
            }
            if dismissedAt == q.range.location { controller.setWiki(nil, suggestions: []); return }
            dismissedAt = nil
            controller.setWiki(q.query, suggestions: parent.titleCompletions?(q.query) ?? [])
            if let window = tv.window, let scroll = tv.enclosingScrollView {
                let screen = tv.firstRect(forCharacterRange: NSRange(location: sel.location, length: 0), actualRange: nil)
                let r = scroll.convert(window.convertFromScreen(screen), from: nil)
                let y = scroll.isFlipped ? r.minY : scroll.bounds.height - r.maxY
                controller.caretRect = CGRect(x: r.minX, y: y, width: max(r.width, 1), height: r.height)
            }
        }

        /// Restyles the edited lines and reports the text, once per edit.
        private func commit() {
            guard dirty, let tv = textView, let storage = tv.textStorage, !tv.hasMarkedText() else { return }
            dirty = false
            let ns = storage.string as NSString
            if let r = tracker.takeRange(text: ns) {
                MarkdownHighlighter.apply(to: storage, style: parent.style, range: r)
                applyImages(r)
            } else {
                tracker.reset(ns)
                MarkdownHighlighter.apply(to: storage, style: parent.style)
                applyImages(nil)
            }
            parent.onChange(tv.string)
        }

        func textView(_ tv: NSTextView, doCommandBy selector: Selector) -> Bool {
            // The wiki suggestion list takes the arrows, Return, Tab and Esc while it's showing.
            if let c = parent.controller, c.wikiQuery != nil, !c.wikiSuggestions.isEmpty {
                switch selector {
                case #selector(NSResponder.moveDown(_:)):
                    c.wikiSelected = min(c.wikiSelected + 1, c.wikiSuggestions.count - 1); return true
                case #selector(NSResponder.moveUp(_:)):
                    c.wikiSelected = max(c.wikiSelected - 1, 0); return true
                case #selector(NSResponder.insertNewline(_:)), #selector(NSResponder.insertTab(_:)):
                    c.completeWiki(c.wikiSuggestions[min(c.wikiSelected, c.wikiSuggestions.count - 1)]); return true
                case #selector(NSResponder.cancelOperation(_:)):
                    dismissedAt = WikiLink.openQuery(in: tv.string as NSString, caret: tv.selectedRange().location)?.range.location
                    c.setWiki(nil, suggestions: []); return true
                default:
                    break
                }
            }
            if selector == #selector(NSResponder.insertTab(_:)) || selector == #selector(NSResponder.insertBacktab(_:)),
               let r = ListContinuation.handleTab(in: tv.string as NSString, selection: tv.selectedRange(), outdent: selector == #selector(NSResponder.insertBacktab(_:))) {
                tv.insertText(r.replacement, replacementRange: r.range)
                tv.setSelectedRange(NSRange(location: r.caret, length: 0))
                return true
            }
            guard selector == #selector(NSResponder.insertNewline(_:)),
                  let r = ListContinuation.handleNewline(in: tv.string as NSString, selection: tv.selectedRange()) else { return false }
            tv.insertText(r.replacement, replacementRange: r.range)
            return true
        }
    }
}
#else
/// Pastes a picture as an attachment, and reports width changes so pictures can be resized.
final class DearUITextView: UITextView {
    var onAttach: (([AttachmentSource]) -> Void)?
    var onWidthChange: (() -> Void)?
    var lastTouch = CGPoint.zero
    private var lastWidth: CGFloat = 0

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let point = touches.first?.location(in: self) { lastTouch = point }
        super.touchesBegan(touches, with: event)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if abs(bounds.width - lastWidth) > 0.5 { lastWidth = bounds.width; onWidthChange?() }
    }

    /// A picture on the pasteboard. A paragraph of text still wins; a link or file name does not.
    static func pastedPicture() -> AttachmentSource? {
        let pb = UIPasteboard.general
        guard pb.hasImages, PastedImage.textAllowsPicture(pb.string) else { return nil }
        for (type, ext) in [(UTType.png, "png"), (UTType.jpeg, "jpg"), (UTType.heic, "heic"), (UTType.gif, "gif")] {
            if let d = pb.data(forPasteboardType: type.identifier) { return .data(d, ext: ext) }
        }
        return pb.image?.pngData().map { .data($0, ext: "png") }
    }

    override func paste(_ sender: Any?) {
        if let onAttach, let p = Self.pastedPicture() { onAttach([p]); return }
        if pasteDetectedCode(UIPasteboard.general.string, into: text, at: selectedRange) { return }
        super.paste(sender)
    }

    /// Wraps a pasted snippet in a language fence when the detector says it is code.
    private func pasteDetectedCode(_ text: String?, into note: String, at selection: NSRange) -> Bool {
        guard let text, !text.isEmpty else { return false }
        if CodeBlocks.caretInsideFence(note, at: selection.location) { return false }
        guard let wrapped = CodeDetect.pastedMarkdown(text) else { return false }
        let ns = note as NSString
        let prefix = selection.location > 0 && ns.character(at: selection.location - 1) != 10 ? "\n" : ""
        let end = NSMaxRange(selection)
        let suffix = end < ns.length && ns.character(at: end) != 10 ? "\n" : ""
        let inserted = prefix + wrapped + suffix
        selectedRange = selection
        insertText(inserted)
        return true
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)), onAttach != nil, UIPasteboard.general.hasImages { return true }
        return super.canPerformAction(action, withSender: sender)
    }
}

struct MarkdownEditor: UIViewRepresentable {
    var noteID: UUID
    var text: String
    var revision: Int
    var style: EditorStyle
    var controller: EditorController? = nil
    var onOpenLink: ((LinkTarget) -> Void)? = nil
    var titleCompletions: ((String) -> [String])? = nil
    var images: [String: URL] = [:]
    var onAttach: (([AttachmentSource]) -> Void)? = nil
    /// Skills stay plain text: no Markdown styling, code highlighting, or inline pictures.
    var plain = false
    var onChange: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let tv = DearUITextView(usingTextLayoutManager: true)
        tv.delegate = context.coordinator
        tv.backgroundColor = .clear
        tv.autocapitalizationType = .sentences
        tv.smartQuotesType = .no
        tv.smartDashesType = .no
        tv.alwaysBounceVertical = true
        tv.keyboardDismissMode = .interactive
        tv.isFindInteractionEnabled = true
        tv.textContainerInset = UIEdgeInsets(top: 20, left: 16, bottom: 20, right: 16)
        tv.text = text
        tv.textStorage.delegate = context.coordinator
        // Taps on a task box (or on a link while not typing) act instead of moving the caret.
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped(_:)))
        tap.delegate = context.coordinator
        tv.addGestureRecognizer(tap)
        let c = context.coordinator
        if onAttach != nil { tv.onAttach = { [weak c] items in c?.parent.onAttach?(items) } }
        tv.onWidthChange = { [weak c] in c?.widthChanged() }
        c.inline.files = images
        c.inline.onLoaded = { [weak c] in c?.invalidateImages() }
        c.inline.next = tv.textLayoutManager?.delegate
        tv.textLayoutManager?.delegate = c.inline
        context.coordinator.textView = tv
        context.coordinator.noteID = noteID
        context.coordinator.revision = revision
        context.coordinator.restyle(force: true)
        controller?.textView = tv
        controller?.afterEdit = { [weak coordinator = context.coordinator] tv in coordinator?.syncIfNeeded(tv) }
        return tv
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        let c = context.coordinator
        c.parent = self
        let switching = c.noteID != noteID
        if switching { c.noteID = noteID }
        if switching || revision != c.revision {
            c.revision = revision
            if switching || tv.text != text {
                let sel = tv.selectedRange
                c.loadingText = true
                tv.text = text
                c.loadingText = false
                let caret = switching ? 0 : min(sel.location, (tv.text as NSString).length)
                tv.selectedRange = NSRange(location: caret, length: 0)
                c.restyle(force: true)
                return
            }
        }
        c.restyle(force: false)
        if !plain && images != c.inline.files {
            c.inline.files = images
            c.applyImages(nil)
            c.invalidateImages()
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate, NSTextStorageDelegate, UIGestureRecognizerDelegate {
        var parent: MarkdownEditor
        weak var textView: UITextView?
        var noteID: UUID?
        var revision = 0
        private var lastStyle: EditorStyle?
        private var lastPlain = false
        private let tracker = RestyleTracker()
        let inline = InlineImages()
        init(_ p: MarkdownEditor) { parent = p }

        private var textWidth: CGFloat {
            guard let tv = textView else { return 0 }
            return tv.bounds.width - tv.textContainerInset.left - tv.textContainerInset.right - 2 * tv.textContainer.lineFragmentPadding
        }

        func applyImages(_ range: NSRange?) {
            guard let storage = textView?.textStorage else { return }
            storage.beginEditing()
            inline.applySpacing(to: storage, in: range, width: textWidth)
            storage.endEditing()
        }

        func invalidateImages() {
            guard let tv = textView else { return }
            InlineImages.invalidate(tv.textStorage, in: tv.textLayoutManager)
            tv.setNeedsDisplay()
        }

        func widthChanged() {
            guard abs(textWidth - inline.width) > 0.5 else { return }
            applyImages(nil)
            invalidateImages()
        }

        func restyle(force: Bool) {
            guard let tv = textView else { return }
            if !force && lastStyle == parent.style && lastPlain == parent.plain { return }
            lastStyle = parent.style
            lastPlain = parent.plain
            let s = parent.style
            tv.tintColor = s.accentInk
            tv.typingAttributes = [.font: s.baseFont, .foregroundColor: PlatformColor(hex: s.theme.text)]
            tracker.reset(tv.textStorage.string as NSString)
            if parent.plain {
                let para = NSMutableParagraphStyle()
                para.lineSpacing = CGFloat(s.lineSpacing)
                tv.textStorage.beginEditing()
                tv.textStorage.setAttributes([
                    .font: s.baseFont,
                    .foregroundColor: PlatformColor(hex: s.theme.text),
                    .paragraphStyle: para,
                ], range: NSRange(location: 0, length: tv.textStorage.length))
                tv.textStorage.endEditing()
                return
            }
            MarkdownHighlighter.apply(to: tv.textStorage, style: s)
            applyImages(nil)
        }

        // MARK: Taps on tasks and links

        private func hit(_ g: UIGestureRecognizer) -> EditorHit? {
            guard let tv = textView, tv.markedTextRange == nil,
                  let pos = tv.closestPosition(to: g.location(in: tv)) else { return nil }
            return EditorHit.at(tv.offset(from: tv.beginningOfDocument, to: pos), in: tv.textStorage, links: !tv.isFirstResponder)
        }

        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool { hit(g) != nil }

        func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UITapGestureRecognizer && other.view === g.view
        }

        @MainActor @objc func tapped(_ g: UITapGestureRecognizer) {
            guard let tv = textView else { return }
            switch hit(g) {
            case .task(let box)?:
                if let e = MarkdownFormat.toggleTask(in: tv.text as NSString, box: box) {
                    EditorEdits.apply(e, to: tv, select: false) { [weak self] tv in self?.syncIfNeeded(tv) }
                }
            case .link(let t)?:
                parent.onOpenLink?(t)
            case nil:
                break
            }
        }

        func textView(_ tv: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            var items: [UIMenuElement] = []
            if let line = imageLine(range, in: tv) {
                items.append(UIAction(title: "Delete Image", image: UIImage(systemName: "trash")) { [weak self] _ in
                    guard let self, let tv = self.textView else { return }
                    self.replace(line, with: "", in: tv)
                })
            }
            if range.location < tv.textStorage.length,
               let s = tv.textStorage.attribute(.dearLink, at: range.location, effectiveRange: nil) as? String,
               let t = LinkTarget(encoded: s) {
                items.append(UIAction(title: "Open Link", image: UIImage(systemName: "arrow.up.right.square")) { [weak self] _ in self?.parent.onOpenLink?(t) })
            }
            if range.length > 0, let send = parent.controller?.sendMenu(selection: (tv.text as NSString).substring(with: range)) {
                items.append(send)
            }
            return items.isEmpty ? nil : UIMenu(children: items + suggestedActions)
        }

        private func imageLine(_ range: NSRange, in tv: UITextView) -> NSRange? {
            guard tv.textStorage.length > 0 else { return nil }
            if let view = tv as? DearUITextView, let layout = tv.textLayoutManager,
               let line = ImageText.pictureLine(at: view.lastTouch, origin: CGPoint(x: tv.textContainerInset.left, y: tv.textContainerInset.top), layout: layout, storage: tv.textStorage) {
                return line
            }
            let probe = min(max(0, range.location), tv.textStorage.length - 1)
            if let line = ImageText.line(covering: probe, in: tv.textStorage) { return line }
            return range.location > 0 ? ImageText.line(covering: range.location - 1, in: tv.textStorage) : nil
        }

        @discardableResult
        private func replace(_ range: NSRange, with text: String, in tv: UITextView) -> Bool {
            guard let start = tv.position(from: tv.beginningOfDocument, offset: range.location),
                  let end = tv.position(from: start, offset: range.length),
                  let span = tv.textRange(from: start, to: end) else { return false }
            tv.replace(span, withText: text)
            sync(tv)
            return true
        }

        // MARK: Editing

        func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorage.EditActions, range editedRange: NSRange, changeInLength delta: Int) {
            guard editedMask.contains(.editedCharacters), !loadingText else { return }
            tracker.noteEdit(editedRange)
            synced = false
            guard !syncScheduled else { return }
            syncScheduled = true
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.syncScheduled = false
                if let tv = self.textView { self.syncIfNeeded(tv) }
            }
        }

        var loadingText = false
        private var synced = true
        private var syncScheduled = false

        /// After a programmatic edit or undo: sync only if textViewDidChange did not already.
        func syncIfNeeded(_ tv: UITextView) {
            guard !synced, tv.markedTextRange == nil else { return }
            sync(tv)
        }

        @MainActor func sync(_ tv: UITextView) {
            synced = true
            let storage = tv.textStorage
            let ns = storage.string as NSString
            if let r = tracker.takeRange(text: ns) {
                MarkdownHighlighter.apply(to: storage, style: parent.style, range: r)
                applyImages(r)
            } else {
                tracker.reset(ns)
                MarkdownHighlighter.apply(to: storage, style: parent.style)
                applyImages(nil)
            }
            parent.onChange(tv.text)
            updateWikiQuery(tv)
        }

        func textViewDidChange(_ tv: UITextView) {
            guard tv.markedTextRange == nil else { return }
            sync(tv)
        }

        func textViewDidChangeSelection(_ tv: UITextView) { updateWikiQuery(tv) }

        @MainActor private func updateWikiQuery(_ tv: UITextView) {
            let q = tv.selectedRange.length == 0 && tv.markedTextRange == nil
                ? WikiLink.openQuery(in: tv.text as NSString, caret: tv.selectedRange.location)?.query : nil
            parent.controller?.setWiki(q, suggestions: q.map { parent.titleCompletions?($0) ?? [] } ?? [])
        }

        func textView(_ tv: UITextView, shouldChangeTextIn range: NSRange, replacementText replacement: String) -> Bool {
            if range.length > 0 {
                var target = ImageText.deletion(range, in: tv.textStorage)
                if target == range, range.length == 1, let line = ImageText.backwardLine(caret: NSMaxRange(range), in: tv.textStorage) {
                    target = line
                }
                if target != range { return !replace(target, with: replacement, in: tv) }
            }
            if replacement == "\t", range.length == 0,
               let r = ListContinuation.handleTab(in: tv.text as NSString, selection: range, outdent: false),
               let start = tv.position(from: tv.beginningOfDocument, offset: r.range.location),
               let end = tv.position(from: start, offset: r.range.length),
               let tr = tv.textRange(from: start, to: end) {
                tv.replace(tr, withText: r.replacement)
                if let caret = tv.position(from: tv.beginningOfDocument, offset: r.caret) { tv.selectedTextRange = tv.textRange(from: caret, to: caret) }
                sync(tv)
                return false
            }
            guard replacement == "\n", range.length == 0,
                  let r = ListContinuation.handleNewline(in: tv.text as NSString, selection: range),
                  let start = tv.position(from: tv.beginningOfDocument, offset: r.range.location),
                  let end = tv.position(from: start, offset: r.range.length),
                  let tr = tv.textRange(from: start, to: end) else { return true }
            tv.replace(tr, withText: r.replacement)
            sync(tv)
            return false
        }
    }
}
#endif
