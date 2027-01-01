import XCTest

final class MindMapTextTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Label: Decodable { var name: String; var body: String; var label: String; var expected: String?; var shown: String }
        struct Parse: Decodable { var source: String; var runs: [[MarkRun]]; var stored: String; var plain: String }
        struct Format: Decodable { var name: String; var text: String; var marks: [[Int]]; var stored: String }
        struct Wrap: Decodable { var text: String; var limit: Int?; var lines: [String] }
        struct Toggle: Decodable { var mark: String; var titles: [String]; var expected: [String] }
        struct Text: Decodable { var parse: [Parse]; var format: [Format]; var wrap: [Wrap]; var toggle: [Toggle] }
        var labels: [Label]
        var text: Text
    }

    private enum MarkRun: Decodable {
        case text(String), marks(Int)
        init(from decoder: Decoder) throws {
            let box = try decoder.singleValueContainer()
            if let text = try? box.decode(String.self) { self = .text(text) }
            else { self = .marks(try box.decode(Int.self)) }
        }
    }

    private func fixtures() throws -> Fixtures {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "mindmap-fixtures", withExtension: "json"))
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }

    private func styled(_ text: String, _ marks: [[Int]]) -> MindMap.StyledText {
        var value = MindMap.StyledText(text)
        for span in marks {
            for i in span[0]..<span[1] { value.marks[i] = MindMap.Marks(rawValue: span[2]) }
        }
        return value
    }

    private func runs(_ value: MindMap.StyledText) -> [(String, Int)] {
        MindMap.markRuns(value.marks, in: 0..<value.marks.count).map {
            (String(decoding: value.units[$0.range], as: UTF16.self), $0.marks.rawValue)
        }
    }

    private func mark(_ name: String) -> MindMap.Marks {
        switch name {
        case "bold": .bold
        case "italic": .italic
        default: .underline
        }
    }

    func testAStoredTitleReadsIntoTheSharedStyles() throws {
        for item in try fixtures().text.parse {
            let value = MindMap.parseText(item.source)
            let got = runs(value)
            XCTAssertEqual(got.map(\.0), item.runs.map { run -> String in
                if case .text(let text) = run[0] { return text }
                return ""
            }, item.source)
            XCTAssertEqual(got.map(\.1), item.runs.map { run -> Int in
                if case .marks(let bits) = run[1] { return bits }
                return -1
            }, item.source)
            XCTAssertEqual(MindMap.cleanTitle(item.source), item.stored, item.source)
            XCTAssertEqual(MindMap.cleanTitle(item.stored), item.stored, item.source)
            XCTAssertEqual(MindMap.plainTitle(item.stored), item.plain, item.source)
        }
    }

    func testStyledTextIsStoredWithItsMarkup() throws {
        for item in try fixtures().text.format {
            let value = styled(item.text, item.marks)
            XCTAssertEqual(MindMap.formatText(value), item.stored, item.name)
            XCTAssertEqual(MindMap.parseText(item.stored).text, item.text, item.name)
        }
    }

    func testATitleWrapsAfterFortyCharacters() throws {
        XCTAssertEqual(MindMap.wrapAt, 40)
        for item in try fixtures().text.wrap {
            let units = Array(item.text.utf16)
            let lines = MindMap.wrapText(units, limit: item.limit ?? MindMap.wrapAt)
            XCTAssertEqual(lines.map { String(decoding: units[$0.start..<$0.end], as: UTF16.self) }, item.lines, item.text)
        }
        let long = "An extremely long branch title that will clamp at the maximum width"
        XCTAssertEqual(MindMap.nodeSize(long).width, 348)
        XCTAssertEqual(MindMap.nodeSize(long).height, 50)
        XCTAssertEqual(MindMap.nodeSize("Goals").height, 34)
    }

    func testAStyleGoesOnASetOfTitlesTogether() throws {
        for item in try fixtures().text.toggle {
            XCTAssertEqual(MindMap.toggleTitles(item.titles, mark(item.mark)), item.expected, item.titles.joined(separator: ", "))
        }
        XCTAssertEqual(MindMap.titleMarks("***one** two*"), .italic)
        XCTAssertEqual(MindMap.titleMarks(""), [])
    }

    func testTheMapCenterKeepsItsStylesAndLineBreaks() throws {
        for item in try fixtures().labels {
            XCTAssertEqual(MindMap.relabeled(item.body, to: item.label), item.expected, item.name)
            let doc = try XCTUnwrap(MindMap.parse(item.expected ?? item.body), item.name)
            XCTAssertEqual(MindMap.label(doc), item.shown, item.name)
            XCTAssertEqual(MindMap.labelName(item.shown), doc.name, item.name)
            XCTAssertEqual(MindMap.body(doc), item.expected ?? item.body, item.name)
        }
        let body = "# Plans\n\n<!-- dear-mindmap {\"v\":1,\"label\":\"*Plans*\"} -->\n"
        XCTAssertEqual(MindMap.rename(body, to: "Trips"), "# Trips\n\n<!-- dear-mindmap {\"v\":1} -->\n")
        XCTAssertEqual(MindMap.label(MindMap.Doc(name: "A *b* c", version: 1)), "A \\*b\\* c")
        XCTAssertEqual(MindMap.plainTitle(MindMap.plainSource("A *b* c")), "A *b* c")
    }

    func testStylingNodesCarriesTheMapCenterAlong() {
        func node(_ id: String, _ title: String, trashed: Int64 = 0) -> MindMap.Node {
            MindMap.Node(id: id, board: "B", parent: "", rank: "a0", title: title, collapsed: false, color: "", rev: 1, trashed: trashed, modified: 0)
        }
        let nodes = [node("A", "Goals"), node("B", "**Plans**"), node("T", "Gone", trashed: 4)]
        let all = MindMap.styled(["A", "B", "T"], with: .bold, in: nodes, now: 9)
        XCTAssertEqual(all.nodes.map { [$0.id, $0.title, "\($0.rev)", "\($0.modified)"] }, [["A", "**Goals**", "2", "9"]])
        XCTAssertNil(all.label)
        let center = MindMap.styled(["A"], with: .underline, in: nodes, label: "My map", now: 9)
        XCTAssertEqual(center.nodes.first?.title, "<u>Goals</u>")
        XCTAssertEqual(center.label, "<u>My map</u>")
    }

    func testRenamingKeepsLineBreaksAndStyles() {
        let plain = MindMap.Node(id: "A", board: "B", parent: "", rank: "a0", title: "Goals", collapsed: false, color: "", rev: 1, trashed: 0, modified: 0)
        let renamed = MindMap.renamed(plain, title: "  **Goals** \n for 2027 ", now: 5)
        XCTAssertEqual(renamed?.title, "**Goals**\n for 2027")
        XCTAssertNil(MindMap.renamed(renamed!, title: "**Goals**\n for 2027\n", now: 6))
        XCTAssertNil(MindMap.renamed(plain, title: " \n ", now: 6))
    }
}
