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

#if canImport(AppKit)
struct MarkdownEditor: NSViewRepresentable {
    /// Text to show when the view is created or when `revision` changes (an outside edit).
    var text: String
    var revision: Int
    var style: EditorStyle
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
                tv.string = text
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

        func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions, range editedRange: NSRange, changeInLength delta: Int) {
            if editedMask.contains(.editedCharacters) { tracker.noteEdit(editedRange) }
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = textView, let storage = tv.textStorage, !tv.hasMarkedText() else { return }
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
        return tv
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        let c = context.coordinator
        c.parent = self
        if revision != c.revision {
            c.revision = revision
            if tv.text != text {
                let sel = tv.selectedRange
                tv.text = text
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
            if editedMask.contains(.editedCharacters) { tracker.noteEdit(editedRange) }
        }

        func sync(_ tv: UITextView) {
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
