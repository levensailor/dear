import SwiftUI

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

    func setWiki(_ query: String?, suggestions: [String]) {
        if wikiQuery != query { wikiQuery = query }
        if wikiSuggestions != suggestions { wikiSuggestions = suggestions; wikiSelected = 0 }
    }

    #if canImport(AppKit)
    @ObservationIgnored weak var textView: NSTextView?

    func perform(_ action: MarkdownAction) {
        guard let tv = textView else { return }
        EditorEdits.apply(MarkdownFormat.edit(action, in: tv.string as NSString, selection: tv.selectedRange()), to: tv)
    }

    func completeWiki(_ title: String) {
        guard let tv = textView, let q = WikiLink.openQuery(in: tv.string as NSString, caret: tv.selectedRange().location) else { return }
        EditorEdits.apply(EditorEdits.wikiCompletion(title, replacing: q.range, in: tv.string as NSString), to: tv)
        setWiki(nil, suggestions: [])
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

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event)
        if case .link(let t)? = hit(event, links: true) {
            let item = NSMenuItem(title: "Open Link", action: #selector(openLinkItem(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = t.encoded
            menu?.insertItem(.separator(), at: 0)
            menu?.insertItem(item, at: 0)
        }
        return menu
    }

    @objc private func openLinkItem(_ sender: NSMenuItem) {
        if let s = sender.representedObject as? String, let t = LinkTarget(encoded: s) { onOpenLink?(t) }
    }

    weak var controller: EditorController?
}

struct MarkdownEditor: NSViewRepresentable {
    /// Text to show when the view is created or when `revision` changes (an outside edit).
    var text: String
    var revision: Int
    var style: EditorStyle
    var controller: EditorController? = nil
    var onOpenLink: ((LinkTarget) -> Void)? = nil
    /// Note titles matching what's typed after `[[`.
    var titleCompletions: ((String) -> [String])? = nil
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
        c.textView = tv
        c.revision = revision
        c.restyle(force: true)
        controller?.textView = tv
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let c = context.coordinator
        c.parent = self
        guard let tv = c.textView else { return }
        // Only an outside edit replaces the text; typing never round-trips through SwiftUI.
        if revision != c.revision {
            c.revision = revision
            if tv.string != text {
                let sel = tv.selectedRange()
                c.loadingText = true
                tv.string = text
                c.loadingText = false
                tv.setSelectedRange(NSRange(location: min(sel.location, (text as NSString).length), length: 0))
                c.restyle(force: true)
                return
            }
        }
        c.restyle(force: false)
    }

    final class Coordinator: NSObject, NSTextViewDelegate, NSTextStorageDelegate {
        var parent: MarkdownEditor
        weak var textView: DearTextView?
        var revision = 0
        private var lastStyle: EditorStyle?
        private let tracker = RestyleTracker()
        init(_ p: MarkdownEditor) { parent = p }

        /// Full restyle when forced or when the style changed; otherwise nothing.
        func restyle(force: Bool) {
            guard let tv = textView, let storage = tv.textStorage else { return }
            if !force && lastStyle == parent.style { return }
            lastStyle = parent.style
            let s = parent.style
            tv.insertionPointColor = PlatformColor(hex: s.theme.accent)
            tv.selectedTextAttributes = [.backgroundColor: PlatformColor(hex: s.theme.accent).withAlphaComponent(0.28)]
            tv.typingAttributes = [.font: s.baseFont, .foregroundColor: PlatformColor(hex: s.theme.text)]
            tracker.reset(storage.string as NSString)
            MarkdownHighlighter.apply(to: storage, style: s)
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
            } else {
                tracker.reset(ns)
                MarkdownHighlighter.apply(to: storage, style: parent.style)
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
            guard selector == #selector(NSResponder.insertNewline(_:)),
                  let r = ListContinuation.handleNewline(in: tv.string as NSString, selection: tv.selectedRange()) else { return false }
            tv.insertText(r.replacement, replacementRange: r.range)
            return true
        }
    }
}
#else
struct MarkdownEditor: UIViewRepresentable {
    var text: String
    var revision: Int
    var style: EditorStyle
    var controller: EditorController? = nil
    var onOpenLink: ((LinkTarget) -> Void)? = nil
    var titleCompletions: ((String) -> [String])? = nil
    var onChange: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let tv = UITextView()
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
        context.coordinator.textView = tv
        context.coordinator.revision = revision
        context.coordinator.restyle(force: true)
        controller?.textView = tv
        controller?.afterEdit = { [weak coordinator = context.coordinator] tv in coordinator?.syncIfNeeded(tv) }
        return tv
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        let c = context.coordinator
        c.parent = self
        if revision != c.revision {
            c.revision = revision
            if tv.text != text {
                let sel = tv.selectedRange
                c.loadingText = true
                tv.text = text
                c.loadingText = false
                tv.selectedRange = NSRange(location: min(sel.location, (text as NSString).length), length: 0)
                c.restyle(force: true)
                return
            }
        }
        c.restyle(force: false)
    }

    final class Coordinator: NSObject, UITextViewDelegate, NSTextStorageDelegate, UIGestureRecognizerDelegate {
        var parent: MarkdownEditor
        weak var textView: UITextView?
        var revision = 0
        private var lastStyle: EditorStyle?
        private let tracker = RestyleTracker()
        init(_ p: MarkdownEditor) { parent = p }

        func restyle(force: Bool) {
            guard let tv = textView else { return }
            if !force && lastStyle == parent.style { return }
            lastStyle = parent.style
            let s = parent.style
            tv.tintColor = PlatformColor(hex: s.theme.accent)
            tv.typingAttributes = [.font: s.baseFont, .foregroundColor: PlatformColor(hex: s.theme.text)]
            tracker.reset(tv.textStorage.string as NSString)
            MarkdownHighlighter.apply(to: tv.textStorage, style: s)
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
            guard range.location < tv.textStorage.length,
                  let s = tv.textStorage.attribute(.dearLink, at: range.location, effectiveRange: nil) as? String,
                  let t = LinkTarget(encoded: s) else { return nil }
            let open = UIAction(title: "Open Link", image: UIImage(systemName: "arrow.up.right.square")) { [weak self] _ in self?.parent.onOpenLink?(t) }
            return UIMenu(children: [open] + suggestedActions)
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
            } else {
                tracker.reset(ns)
                MarkdownHighlighter.apply(to: storage, style: parent.style)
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
