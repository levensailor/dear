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
@MainActor
final class EditorController {
    #if canImport(AppKit)
    weak var textView: NSTextView?

    func perform(_ action: MarkdownAction) {
        guard let tv = textView else { return }
        let e = MarkdownFormat.edit(action, in: tv.string as NSString, selection: tv.selectedRange())
        // Its own undo step, not merged into the typing before or after it.
        tv.breakUndoCoalescing()
        if tv.shouldChangeText(in: e.range, replacementString: e.replacement) {
            tv.textStorage?.replaceCharacters(in: e.range, with: e.replacement)
            tv.didChangeText()
        }
        tv.breakUndoCoalescing()
        tv.setSelectedRange(e.selection)
        tv.scrollRangeToVisible(e.selection)
        tv.window?.makeFirstResponder(tv)
    }
    #else
    weak var textView: UITextView?
    /// Restyles and reports the text if UIKit did not send textViewDidChange for the edit.
    var afterEdit: ((UITextView) -> Void)?

    func perform(_ action: MarkdownAction) {
        guard let tv = textView else { return }
        let e = MarkdownFormat.edit(action, in: tv.text as NSString, selection: tv.selectedRange)
        guard let start = tv.position(from: tv.beginningOfDocument, offset: e.range.location),
              let end = tv.position(from: start, offset: e.range.length),
              let r = tv.textRange(from: start, to: end) else { return }
        tv.replace(r, withText: e.replacement)
        afterEdit?(tv)
        tv.selectedRange = e.selection
        tv.scrollRangeToVisible(e.selection)
    }
    #endif
}

#if canImport(AppKit)
struct MarkdownEditor: NSViewRepresentable {
    /// Text to show when the view is created or when `revision` changes (an outside edit).
    var text: String
    var revision: Int
    var style: EditorStyle
    var controller: EditorController? = nil
    var onChange: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSTextView.scrollableTextView()
        let tv = scroll.documentView as! NSTextView
        tv.delegate = context.coordinator
        tv.isRichText = false
        tv.allowsUndo = true
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.textContainerInset = NSSize(width: 32, height: 28)
        tv.string = text
        tv.textStorage?.delegate = context.coordinator
        scroll.drawsBackground = false
        tv.drawsBackground = false
        scroll.hasVerticalScroller = true
        context.coordinator.textView = tv
        context.coordinator.revision = revision
        context.coordinator.restyle(force: true)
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
        weak var textView: NSTextView?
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

        func textDidChange(_ notification: Notification) { commit() }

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
        tv.textContainerInset = UIEdgeInsets(top: 20, left: 16, bottom: 20, right: 16)
        tv.text = text
        tv.textStorage.delegate = context.coordinator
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

    final class Coordinator: NSObject, UITextViewDelegate, NSTextStorageDelegate {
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

        func sync(_ tv: UITextView) {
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
        }

        func textViewDidChange(_ tv: UITextView) {
            guard tv.markedTextRange == nil else { return }
            sync(tv)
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
