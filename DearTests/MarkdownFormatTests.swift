import XCTest

final class MarkdownFormatTests: XCTestCase {
    private func apply(_ edit: TextEdit, to text: String) -> String {
        (text as NSString).replacingCharacters(in: edit.range, with: edit.replacement)
    }

    /// Applies `action`, then applies it again at the selection it left. Returns the text after each step.
    private func toggleTwice(_ action: MarkdownAction, _ text: String, _ selection: NSRange) -> (once: String, twice: String) {
        let first = MarkdownFormat.edit(action, in: text as NSString, selection: selection)
        let once = apply(first, to: text)
        let second = MarkdownFormat.edit(action, in: once as NSString, selection: first.selection)
        return (once, apply(second, to: once))
    }

    func testBoldRoundTripsOnTheWordUnderTheCursor() {
        let first = MarkdownFormat.edit(.bold, in: "alpha beta", selection: NSRange(location: 2, length: 0))
        XCTAssertEqual(apply(first, to: "alpha beta"), "**alpha** beta")
        XCTAssertEqual(first.selection, NSRange(location: 4, length: 0))
        XCTAssertEqual(toggleTwice(.bold, "alpha beta", NSRange(location: 2, length: 0)).twice, "alpha beta")
    }

    func testItalicRoundTripsOnASelection() {
        let result = toggleTwice(.italic, "one two", NSRange(location: 4, length: 3))
        XCTAssertEqual(result.once, "one *two*")
        XCTAssertEqual(result.twice, "one two")
    }

    func testItalicInsideBoldAddsAThirdMarker() {
        let edit = MarkdownFormat.edit(.italic, in: "**beta**", selection: NSRange(location: 3, length: 0))
        XCTAssertEqual(apply(edit, to: "**beta**"), "***beta***")
    }

    func testLinePrefixesRoundTrip() {
        let all = NSRange(location: 0, length: 7)
        XCTAssertEqual(toggleTwice(.quote, "one\ntwo", all).once, "> one\n> two")
        XCTAssertEqual(toggleTwice(.quote, "one\ntwo", all).twice, "one\ntwo")
        XCTAssertEqual(toggleTwice(.checklist, "one\ntwo", all).once, "- [ ] one\n- [ ] two")
        XCTAssertEqual(toggleTwice(.checklist, "one\ntwo", all).twice, "one\ntwo")
        XCTAssertEqual(toggleTwice(.heading(2), "Title", NSRange(location: 0, length: 0)).once, "## Title")
        XCTAssertEqual(toggleTwice(.heading(2), "Title", NSRange(location: 0, length: 0)).twice, "Title")
    }

    func testBodyTextRemovesOnlyTheCursorLineHeading() {
        let edit = MarkdownFormat.edit(.heading(0), in: "## First\nSecond", selection: NSRange(location: 4, length: 0))
        XCTAssertEqual(apply(edit, to: "## First\nSecond"), "First\nSecond")
    }

    func testCodeFenceWrapsAndUnwrapsLines() {
        let text = "one\ntwo"
        let wrapped = apply(MarkdownFormat.edit(.code, in: text as NSString, selection: NSRange(location: 0, length: 7)), to: text)
        XCTAssertEqual(wrapped, "```\none\ntwo\n```")
        let whole = NSRange(location: 0, length: (wrapped as NSString).length)
        XCTAssertEqual(apply(MarkdownFormat.edit(.code, in: wrapped as NSString, selection: whole), to: wrapped), text)
    }

    func testTableGoesBelowTheLineWithTheFirstHeaderSelected() {
        let edit = MarkdownFormat.edit(.table, in: "Title", selection: NSRange(location: 5, length: 0))
        let result = apply(edit, to: "Title")
        XCTAssertEqual(result, "Title\n\n" + MarkdownFormat.tableTemplate)
        XCTAssertEqual((result as NSString).substring(with: edit.selection), "Column 1")
    }

    func testTaskBoxToggles() throws {
        let text = "  - [ ] One\n  - [x] Two"
        let box = NSRange(location: 4, length: 3)
        let checked = apply(try XCTUnwrap(MarkdownFormat.toggleTask(in: text as NSString, box: box)), to: text)
        XCTAssertEqual(checked, "  - [x] One\n  - [x] Two")
        XCTAssertEqual(apply(try XCTUnwrap(MarkdownFormat.toggleTask(in: checked as NSString, box: box)), to: checked), text)
        XCTAssertNil(MarkdownFormat.toggleTask(in: text as NSString, box: NSRange(location: 0, length: 3)))
    }
}
