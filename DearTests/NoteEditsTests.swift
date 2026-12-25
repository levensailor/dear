import XCTest

final class NoteEditsTests: XCTestCase {
    private let doc = """
        # Trip

        Intro

        ## Packing
        - socks
        - charger

        ```
        ## not a heading
        ```

        ## Plans
        Day one
        """

    func testHeadingsSkipFencedCode() {
        XCTAssertEqual(NoteEdits.headings(doc).map(\.title), ["Trip", "Packing", "Plans"])
        XCTAssertEqual(NoteEdits.headings("## Done ##\n# C#").map(\.title), ["Done", "C#"])
    }

    func testHeadingsComeFromTheSyntaxTree() {
        let body = "---\n# a yaml comment\ntags: [a]\n---\n# Title\n\n````\n```\n## inside a longer fence\n```\n````\n\n"
            + "<!--\n## inside a comment\n-->\n\n> ## quoted\n\nSetext\n------\nunder it\n"
        let found = NoteEdits.headings(body)
        XCTAssertEqual(found.map(\.title), ["Title", "Setext"])
        XCTAssertEqual(found.map(\.level), [1, 2])
        XCTAssertEqual(found.map(\.line), [4, 18])
        XCTAssertEqual(found.map(\.lastLine), [4, 19])
    }

    func testReplaceSectionKeepsASetextHeading() throws {
        let body = "Plans\n-----\nold\n\n## Next\nkeep\n"
        XCTAssertEqual(try NoteEdits.readSection("Plans", in: body), "Plans\n-----\nold")
        XCTAssertEqual(try NoteEdits.replaceSection("Plans", in: body, with: "new"), "Plans\n-----\n\nnew\n\n## Next\nkeep\n")
    }

    func testReadSectionStopsAtTheNextHeadingAtItsLevel() throws {
        let packing = try NoteEdits.readSection("packing", in: doc)
        XCTAssertTrue(packing.hasPrefix("## Packing\n- socks"))
        XCTAssertTrue(packing.contains("## not a heading"))
        XCTAssertFalse(packing.contains("Plans"))
        XCTAssertEqual(try NoteEdits.readSection("## Plans", in: doc), "## Plans\nDay one")
        XCTAssertThrowsError(try NoteEdits.readSection("Food", in: doc)) { XCTAssertEqual($0 as? NoteEditError, .noSection("Food")) }
    }

    func testReplaceSectionKeepsTheHeadingAndTheRest() throws {
        let out = try NoteEdits.replaceSection("Packing", in: doc, with: "- passport\n")
        XCTAssertTrue(out.contains("## Packing\n\n- passport\n\n## Plans\nDay one"))
        XCTAssertFalse(out.contains("socks"))
        XCTAssertTrue(out.hasPrefix("# Trip\n\nIntro\n\n## Packing"))
    }

    func testReplaceSectionRefusesHiddenSecrets() {
        let body = "# Home\n\n## Wifi\npassword: Gr33n!\n\n## Plants\nWater weekly\n"
        XCTAssertThrowsError(try NoteEdits.replaceSection("Wifi", in: body, with: "new")) { XCTAssertEqual($0 as? NoteEditError, .holdsSecret) }
        XCTAssertNoThrow(try NoteEdits.replaceSection("Plants", in: body, with: "Water daily"))
    }

    func testDuplicateHeadingsAreAmbiguous() {
        XCTAssertThrowsError(try NoteEdits.readSection("Notes", in: "## Notes\na\n## Notes\nb")) {
            XCTAssertEqual($0 as? NoteEditError, .ambiguousSection("Notes", 2))
        }
    }

    func testReplaceNeedsExactlyOneMatch() throws {
        XCTAssertEqual(try NoteEdits.replace("Day one", with: "Day 1", in: doc).hasSuffix("Day 1"), true)
        XCTAssertThrowsError(try NoteEdits.replace("missing", with: "x", in: doc)) { XCTAssertEqual($0 as? NoteEditError, .noMatch) }
        XCTAssertThrowsError(try NoteEdits.replace("- ", with: "* ", in: doc)) { XCTAssertEqual($0 as? NoteEditError, .ambiguousMatch(2)) }
    }

    func testAppendJoinsListsAndStartsParagraphs() throws {
        XCTAssertEqual(try NoteEdits.append("- milk", to: "# List\n\n- eggs\n"), "# List\n\n- eggs\n- milk\n")
        XCTAssertEqual(try NoteEdits.append("Later.", to: "# Note\n\nFirst.\n\n"), "# Note\n\nFirst.\n\nLater.\n")
        XCTAssertEqual(try NoteEdits.append("Hi", to: ""), "Hi\n")
        XCTAssertThrowsError(try NoteEdits.append("  \n", to: "x")) { XCTAssertEqual($0 as? NoteEditError, .noText) }
    }

    func testRedactReplacesEverySecretWithItsKind() {
        let token = "ghp_" + "abcdefghijklmnopqrstuvwxyz0123456789"
        let out = NoteEdits.redact("wifi password: Gr33n!\ndeploy \(token)")
        XCTAssertEqual(out.count, 2)
        XCTAssertFalse(out.text.contains("Gr33n!"))
        XCTAssertFalse(out.text.contains(token))
        XCTAssertTrue(out.text.contains("[redacted password]"))
        XCTAssertEqual(NoteEdits.redact("nothing here").count, 0)
    }

    func testVersionChangesWithTheText() {
        XCTAssertEqual(NoteEdits.version("a"), NoteEdits.version("a"))
        XCTAssertNotEqual(NoteEdits.version("a"), NoteEdits.version("b"))
        XCTAssertEqual(NoteEdits.version("a").count, 12)
    }

    func testCaptureTitlesAndBodies() {
        XCTAssertEqual(NoteEdits.fallbackTitle("\n- [ ] Call the plumber about the sink\nmore"), "Call the plumber about the sink")
        XCTAssertEqual(NoteEdits.fallbackTitle("   "), NoteEdits.untitledCapture)
        let long = String(repeating: "word ", count: 30)
        XCTAssertLessThanOrEqual(NoteEdits.fallbackTitle(long).count, NoteEdits.fallbackTitleLength)
        XCTAssertEqual(NoteEdits.captureBody("buy milk", title: "Groceries"), "# Groceries\n\nbuy milk\n")
        XCTAssertEqual(NoteEdits.captureBody("# Mine\n\ntext", title: "Other"), "# Mine\n\ntext\n")
        XCTAssertEqual(NoteEdits.leadingHeading("\n## Agenda\n- one"), "Agenda")
    }
}
