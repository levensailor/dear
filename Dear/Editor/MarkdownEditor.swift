import SwiftUI

#if canImport(AppKit)
struct MarkdownEditor: NSViewRepresentable {
    @Binding var text: String
    var style: EditorStyle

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
        scroll.drawsBackground = false
        tv.drawsBackground = false
        scroll.hasVerticalScroller = true
        context.coordinator.textView = tv
        context.coordinator.restyle(force: true)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let c = context.coordinator
        c.parent = self
        guard let tv = c.textView else { return }
        if tv.string != text {
            let sel = tv.selectedRange()
            tv.string = text
            tv.setSelectedRange(NSRange(location: min(sel.location, (text as NSString).length), length: 0))
            c.restyle(force: true)
        } else {
            c.restyle(force: false)
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: MarkdownEditor
        weak var textView: NSTextView?
        private var lastStyle: EditorStyle?
        init(_ p: MarkdownEditor) { parent = p }

        func restyle(force: Bool) {
            guard let tv = textView, let storage = tv.textStorage else { return }
            if !force && lastStyle == parent.style { return }
            lastStyle = parent.style
            let s = parent.style
            tv.insertionPointColor = PlatformColor(hex: s.theme.accent)
            tv.selectedTextAttributes = [.backgroundColor: PlatformColor(hex: s.theme.accent).withAlphaComponent(0.28)]
            tv.typingAttributes = [.font: s.baseFont, .foregroundColor: PlatformColor(hex: s.theme.text)]
            MarkdownHighlighter.apply(to: storage, style: s)
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = textView, !tv.hasMarkedText() else { return }
            parent.text = tv.string
            lastStyle = nil
            restyle(force: true)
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
    @Binding var text: String
    var style: EditorStyle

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
        context.coordinator.textView = tv
        context.coordinator.restyle(force: true)
        return tv
    }

    func updateUIView(_ tv: UITextView, context: Context) {
        let c = context.coordinator
        c.parent = self
        if tv.text != text {
            let sel = tv.selectedRange
            tv.text = text
            tv.selectedRange = NSRange(location: min(sel.location, (text as NSString).length), length: 0)
            c.restyle(force: true)
        } else {
            c.restyle(force: false)
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: MarkdownEditor
        weak var textView: UITextView?
        private var lastStyle: EditorStyle?
        init(_ p: MarkdownEditor) { parent = p }

        func restyle(force: Bool) {
            guard let tv = textView else { return }
            if !force && lastStyle == parent.style { return }
            lastStyle = parent.style
            let s = parent.style
            tv.tintColor = PlatformColor(hex: s.theme.accent)
            tv.typingAttributes = [.font: s.baseFont, .foregroundColor: PlatformColor(hex: s.theme.text)]
            MarkdownHighlighter.apply(to: tv.textStorage, style: s)
        }

        func sync(_ tv: UITextView) {
            parent.text = tv.text
            lastStyle = nil
            restyle(force: true)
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
