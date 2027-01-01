import SwiftUI
import Observation
#if canImport(AppKit)
import AppKit
typealias MindMapFont = NSFont
typealias MindMapInk = NSColor
#else
import UIKit
typealias MindMapFont = UIFont
typealias MindMapInk = UIColor
#endif

extension NSAttributedString.Key {
    /// The styles of a character in an open title. They are kept beside its font, since a main node's font is bold either way.
    static let mindMapMarks = NSAttributedString.Key("dear.mindmap.marks")
}

/// How an open title is drawn: in the painter's font, line height, and color, at the board's zoom, so it sits where the
/// painter would draw it.
struct MindMapTitleLook: Equatable {
    var root: Bool
    var scale: CGFloat
    var color: Color

    var ink: MindMapInk { MindMapInk(color) }

    func font(_ marks: MindMap.Marks) -> MindMapFont {
        let bold = marks.contains(.bold)
        let weight: MindMapFont.Weight = root ? (bold ? .black : .bold) : (bold ? .bold : .regular)
        let size = MindMapPainter.titleSize(root: root) * scale
        let upright = MindMapFont.systemFont(ofSize: size, weight: weight)
        guard marks.contains(.italic) else { return upright }
        let descriptor = upright.fontDescriptor
        #if canImport(AppKit)
        return NSFont(descriptor: descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.italic)), size: size) ?? upright
        #else
        return descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.traitItalic)).map { UIFont(descriptor: $0, size: size) } ?? upright
        #endif
    }

    func attributes(_ marks: MindMap.Marks) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.minimumLineHeight = MindMapPainter.lineHeight(root: root) * scale
        paragraph.maximumLineHeight = paragraph.minimumLineHeight
        var out: [NSAttributedString.Key: Any] = [.font: font(marks), .foregroundColor: ink, .paragraphStyle: paragraph, .mindMapMarks: marks.rawValue]
        if marks.contains(.underline) { out[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        return out
    }
}

/// Wraps an open title's lines where the map wraps them. In the layout the space at the end of a wrapped line acts as a
/// line break; in the text it stays a space, so the caret, undo, and the saved title never meet the wrap.
final class MindMapTitleWrap: NSObject, NSLayoutManagerDelegate {
    private(set) var spaces: Set<Int> = []

    /// Finds the wraps again after an edit, and lays the text out again when they moved.
    func update(_ text: String, in manager: NSLayoutManager) {
        let units = Array(text.utf16)
        let next = MindMap.wrapSpaces(units)
        guard next != spaces else { return }
        spaces = next
        let all = NSRange(location: 0, length: units.count)
        manager.invalidateGlyphs(forCharacterRange: all, changeInLength: 0, actualCharacterRange: nil)
        manager.invalidateLayout(forCharacterRange: all, actualCharacterRange: nil)
    }

    func layoutManager(_ layoutManager: NSLayoutManager, shouldGenerateGlyphs glyphs: UnsafePointer<CGGlyph>,
                       properties props: UnsafePointer<NSLayoutManager.GlyphProperty>, characterIndexes charIndexes: UnsafePointer<Int>,
                       font aFont: MindMapFont, forGlyphRange glyphRange: NSRange) -> Int {
        let indexes = UnsafeBufferPointer(start: charIndexes, count: glyphRange.length)
        guard indexes.contains(where: { spaces.contains($0) }) else { return 0 }
        var properties = Array(UnsafeBufferPointer(start: props, count: glyphRange.length))
        for (i, index) in indexes.enumerated() where spaces.contains(index) { properties[i] = .controlCharacter }
        layoutManager.setGlyphs(glyphs, properties: properties, characterIndexes: charIndexes, font: aFont, forGlyphRange: glyphRange)
        return glyphRange.length
    }

    func layoutManager(_ layoutManager: NSLayoutManager, shouldUse action: NSLayoutManager.ControlCharacterAction,
                       forControlCharacterAt charIndex: Int) -> NSLayoutManager.ControlCharacterAction {
        spaces.contains(charIndex) ? .lineBreak : action
    }
}

#if canImport(AppKit)
/// The text view of an open title. Return saves it; Shift-Return or Option-Return adds a line.
final class MindMapTitleView: NSTextView {
    var onReturn: () -> Void = {}
    var onBreak: () -> Void = {}
    var onEscape: () -> Void = {}
    var onOpen: () -> Void = {}
    var onMark: (MindMap.Marks) -> Void = { _ in }
    private var opened = false

    static func make() -> MindMapTitleView {
        // TextKit 1: the wraps come from its layout manager's delegate.
        let view = MindMapTitleView(usingTextLayoutManager: false)
        view.importsGraphics = false
        view.allowsUndo = true
        view.usesFontPanel = false
        view.usesRuler = false
        view.drawsBackground = false
        view.focusRingType = .none
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.size = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = true
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.isContinuousSpellCheckingEnabled = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.setAccessibilityLabel("Node title")
        return view
    }

    var span: NSRange {
        get { selectedRange() }
        set { setSelectedRange(newValue) }
    }
    var composing: Bool { hasMarkedText() }
    var contents: NSTextStorage { textStorage ?? NSTextStorage() }
    var manager: NSLayoutManager? { layoutManager }

    func show(_ look: MindMapTitleLook) {
        insertionPointColor = look.ink
        selectedTextAttributes = [.backgroundColor: look.ink.withAlphaComponent(0.3)]
    }

    func add(_ text: String) { insertText(text, replacementRange: selectedRange()) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil, !opened else { return }
        opened = true
        DispatchQueue.main.async { [weak self] in
            guard let self, let window = self.window else { return }
            window.makeFirstResponder(self)
            self.onOpen()
        }
    }

    override func insertNewline(_ sender: Any?) {
        if NSEvent.modifierFlags.contains(.shift) { onBreak() } else { onReturn() }
    }

    override func insertNewlineIgnoringFieldEditor(_ sender: Any?) { onBreak() }
    override func insertLineBreak(_ sender: Any?) { onBreak() }
    override func insertTab(_ sender: Any?) { onReturn() }
    override func insertBacktab(_ sender: Any?) { onReturn() }
    override func cancelOperation(_ sender: Any?) { onEscape() }

    /// Command or Control with B, I, or U styles the selection, as the header buttons do.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let chord = flags.contains(.command) || flags.contains(.control)
        guard chord, !flags.contains(.option), !flags.contains(.shift),
              let letter = event.charactersIgnoringModifiers?.lowercased() else {
            return super.performKeyEquivalent(with: event)
        }
        switch letter {
        case "b": onMark(.bold); return true
        case "i": onMark(.italic); return true
        case "u": onMark(.underline); return true
        default: return super.performKeyEquivalent(with: event)
        }
    }

    /// A title keeps its own styles, so what is pasted or dropped brings only its text.
    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] { [.string] }
    override func paste(_ sender: Any?) { pasteAsPlainText(sender) }
}
#else
/// The text view of an open title. Return saves it, and with a keyboard attached Shift-Return or Option-Return adds a line.
/// On the screen's keyboard the header's Line Break button does that.
final class MindMapTitleView: UITextView {
    var onReturn: () -> Void = {}
    var onBreak: () -> Void = {}
    var onEscape: () -> Void = {}
    var onOpen: () -> Void = {}
    var onMark: (MindMap.Marks) -> Void = { _ in }
    private var opened = false

    static func make() -> MindMapTitleView {
        // TextKit 1: the wraps come from its layout manager's delegate.
        let view = MindMapTitleView(usingTextLayoutManager: false)
        view.backgroundColor = .clear
        view.isScrollEnabled = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.returnKeyType = .done
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.accessibilityLabel = "Node title"
        return view
    }

    var span: NSRange {
        get { selectedRange }
        set { selectedRange = newValue }
    }
    var composing: Bool { markedTextRange != nil }
    var contents: NSTextStorage { textStorage }
    var manager: NSLayoutManager? { layoutManager }

    func show(_ look: MindMapTitleLook) { tintColor = look.ink }

    func add(_ text: String) { insertText(text) }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, !opened else { return }
        opened = true
        DispatchQueue.main.async { [weak self] in
            guard let self, self.window != nil else { return }
            self.becomeFirstResponder()
            self.onOpen()
        }
    }

    override var keyCommands: [UIKeyCommand]? {
        var commands = [
            UIKeyCommand(input: "\r", modifierFlags: .shift, action: #selector(addLine)),
            UIKeyCommand(input: "\r", modifierFlags: .alternate, action: #selector(addLine)),
            UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(leave)),
        ]
        for flags: UIKeyModifierFlags in [.command, .control] {
            commands += [
                UIKeyCommand(input: "b", modifierFlags: flags, action: #selector(toggleBold)),
                UIKeyCommand(input: "i", modifierFlags: flags, action: #selector(toggleItalic)),
                UIKeyCommand(input: "u", modifierFlags: flags, action: #selector(toggleUnderline)),
            ]
        }
        for command in commands { command.wantsPriorityOverSystemBehavior = true }
        return (super.keyCommands ?? []) + commands
    }

    @objc private func addLine() { onBreak() }
    @objc private func leave() { onEscape() }
    @objc private func toggleBold() { onMark(.bold) }
    @objc private func toggleItalic() { onMark(.italic) }
    @objc private func toggleUnderline() { onMark(.underline) }
}
#endif

/// One title open for typing. The text view edits it; this keeps its styles, wraps its lines as the map does, and reports
/// the title as it stands after every edit, undo included.
@MainActor
final class MindMapTitleSession: NSObject {
    let view = MindMapTitleView.make()
    private(set) var title: String
    var onChange: (String) -> Void = { _ in }
    /// The styles of the selected text, or of what is typed next.
    var onMarks: (MindMap.Marks) -> Void = { _ in }
    private var look: MindMapTitleLook
    let wrap = MindMapTitleWrap()
    private var addingLine = false
    private var checkScheduled = false
    #if canImport(AppKit)
    /// The title's own undo, so nothing is left behind in the window's once it closes.
    let history: UndoManager? = UndoManager()
    #else
    var history: UndoManager? { view.undoManager }
    #endif

    init(title: String, look: MindMapTitleLook) {
        self.title = title
        self.look = look
        super.init()
        view.manager?.delegate = wrap
        view.delegate = self
        view.show(look)
        view.contents.setAttributedString(attributed(MindMap.parseText(title)))
        view.contents.delegate = self
        view.typingAttributes = look.attributes([])
        rewrap()
        view.onBreak = { [weak self] in self?.insertBreak() }
        view.onOpen = { [weak self] in self?.selectAll() }
        view.onMark = { [weak self] mark in self?.toggle(mark) }
    }

    /// The title as the text view holds it.
    var styled: MindMap.StyledText {
        let contents = view.contents
        var value = MindMap.StyledText(contents.string)
        contents.enumerateAttribute(.mindMapMarks, in: NSRange(location: 0, length: contents.length)) { found, range, _ in
            let marks = MindMap.Marks(rawValue: found as? Int ?? 0)
            for i in range.location..<NSMaxRange(range) { value.marks[i] = marks }
        }
        return value
    }

    var marks: MindMap.Marks {
        let span = view.span
        if span.length > 0 { return MindMap.marks(in: styled, span.location..<NSMaxRange(span)) }
        return MindMap.Marks(rawValue: view.typingAttributes[.mindMapMarks] as? Int ?? 0)
    }

    func selectAll() { view.span = NSRange(location: 0, length: view.contents.length) }

    /// Redraws the text when the board zooms or changes color.
    func show(_ next: MindMapTitleLook) {
        guard next != look else { return }
        let typing = MindMap.Marks(rawValue: view.typingAttributes[.mindMapMarks] as? Int ?? 0)
        look = next
        view.show(next)
        draw(styled.marks)
        view.typingAttributes = next.attributes(typing)
    }

    func toggle(_ mark: MindMap.Marks) {
        let span = view.span
        guard span.length > 0 else {
            view.typingAttributes = look.attributes(marks.symmetricDifference(mark))
            onMarks(marks)
            return
        }
        let range = span.location..<NSMaxRange(span)
        let value = styled
        let on = !MindMap.marks(in: value, range).contains(mark)
        setMarks(MindMap.marked(value, mark, on: on, in: range).marks, from: value.marks)
    }

    func insertBreak() {
        addingLine = true
        view.add("\n")
        addingLine = false
    }

    /// Changes only styles, never characters, so undo steps on either side still fit the text.
    private func setMarks(_ next: [MindMap.Marks], from last: [MindMap.Marks]) {
        #if canImport(AppKit)
        view.breakUndoCoalescing()
        #endif
        history?.registerUndo(withTarget: self) { session in
            MainActor.assumeIsolated { session.setMarks(last, from: next) }
        }
        draw(next)
        check()
    }

    private func draw(_ marks: [MindMap.Marks]) {
        let contents = view.contents
        guard marks.count == contents.length else { return }
        contents.beginEditing()
        for run in MindMap.markRuns(marks, in: 0..<marks.count) { contents.setAttributes(look.attributes(run.marks), range: NSRange(run.range)) }
        contents.endEditing()
    }

    private func attributed(_ value: MindMap.StyledText) -> NSAttributedString {
        let out = NSMutableAttributedString(string: value.text)
        for run in MindMap.markRuns(value.marks, in: 0..<value.marks.count) { out.setAttributes(look.attributes(run.marks), range: NSRange(run.range)) }
        return out
    }

    private func rewrap() {
        if let manager = view.manager { wrap.update(view.contents.string, in: manager) }
    }

    /// After any change: wraps the lines again and reports the title and the styles at the selection. Text an input method
    /// is still composing waits until it is done.
    private func check() {
        guard !view.composing else { return }
        rewrap()
        let next = MindMap.formatText(styled)
        if next != title {
            title = next
            onChange(next)
        }
        onMarks(marks)
    }

    /// What is typed next takes the styles around the caret. In a title just emptied it keeps the styles it had.
    private func selectionMoved() {
        guard !view.composing else { return }
        let span = view.span
        let value = styled
        if span.length == 0, !value.units.isEmpty { view.typingAttributes = look.attributes(MindMap.marks(at: min(span.location, value.units.count), in: value)) }
        onMarks(marks)
    }

    /// Undo and redo change the text without the usual notice, so every edit to the storage is checked once it is over.
    private func storageChanged() {
        guard !checkScheduled else { return }
        checkScheduled = true
        DispatchQueue.main.async { [weak self] in
            self?.checkScheduled = false
            self?.check()
        }
    }
}

#if canImport(AppKit)
extension MindMapTitleSession: NSTextViewDelegate, NSTextStorageDelegate {
    func textDidChange(_ notification: Notification) { check() }
    func textViewDidChangeSelection(_ notification: Notification) { selectionMoved() }
    func undoManager(for view: NSTextView) -> UndoManager? { history }

    nonisolated func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions, range editedRange: NSRange, changeInLength delta: Int) {
        guard editedMask.contains(.editedCharacters) else { return }
        MainActor.assumeIsolated { storageChanged() }
    }
}
#else
extension MindMapTitleSession: UITextViewDelegate, NSTextStorageDelegate {
    func textViewDidChange(_ textView: UITextView) { check() }
    func textViewDidChangeSelection(_ textView: UITextView) { selectionMoved() }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard text == "\n", !addingLine else { return true }
        view.onReturn()
        return false
    }

    nonisolated func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorage.EditActions, range editedRange: NSRange, changeInLength delta: Int) {
        guard editedMask.contains(.editedCharacters) else { return }
        MainActor.assumeIsolated { storageChanged() }
    }
}
#endif

/// Lets the header's style buttons and their shortcuts act on the open title.
@MainActor @Observable
final class MindMapTitleController {
    /// The styles of the selected text, or of what is typed next.
    private(set) var marks: MindMap.Marks = []
    @ObservationIgnored private weak var session: MindMapTitleSession?

    func attach(_ session: MindMapTitleSession) {
        self.session = session
        session.onMarks = { [weak self] marks in
            if self?.marks != marks { self?.marks = marks }
        }
    }

    func toggle(_ mark: MindMap.Marks) { session?.toggle(mark) }
    func insertBreak() { session?.insertBreak() }

    /// Puts the caret back in the open title after a header button takes the click.
    func focus() {
        guard let session else { return }
        #if canImport(AppKit)
        session.view.window?.makeFirstResponder(session.view)
        #else
        session.view.becomeFirstResponder()
        #endif
    }
}

/// A node's title open in place, drawn as the painter draws it. Return saves it, Escape leaves it as it was.
struct MindMapTitleEditor {
    /// The title when it opened. Edits go out through `onChange` and never come back in.
    var title: String
    var look: MindMapTitleLook
    var controller: MindMapTitleController
    var onChange: (String) -> Void
    var onCommit: () -> Void
    var onCancel: () -> Void

    @MainActor func makeCoordinator() -> MindMapTitleSession { MindMapTitleSession(title: title, look: look) }

    @MainActor fileprivate func connect(_ session: MindMapTitleSession) -> MindMapTitleView {
        controller.attach(session)
        update(session)
        return session.view
    }

    @MainActor fileprivate func update(_ session: MindMapTitleSession) {
        session.onChange = onChange
        session.view.onReturn = onCommit
        session.view.onEscape = onCancel
        session.show(look)
    }
}

#if canImport(AppKit)
extension MindMapTitleEditor: NSViewRepresentable {
    func makeNSView(context: Context) -> MindMapTitleView { connect(context.coordinator) }
    func updateNSView(_ view: MindMapTitleView, context: Context) { update(context.coordinator) }
}
#else
extension MindMapTitleEditor: UIViewRepresentable {
    func makeUIView(context: Context) -> MindMapTitleView { open(context.coordinator) }
    func updateUIView(_ view: MindMapTitleView, context: Context) { update(context.coordinator) }
}
#endif
