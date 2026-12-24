import XCTest

/// `shared/rich-fixtures.json` is also read by `web/test/rich.test.ts`, so the Mac, iPhone, and web find the same math and diagrams.
final class RichMarkdownTests: XCTestCase {
    private struct Block: Decodable, Equatable {
        let kind: String
        let display: Bool
        let text: String
    }

    private struct Case: Decodable {
        let markdown: String
        let blocks: [Block]
    }

    private struct Fixtures: Decodable {
        let note: String
        let noteBlocks: [Block]
        let cases: [Case]
    }

    private let placeholder = try! NSRegularExpression(
        pattern: #"<(?:div|span) class="(dear-math(?: dear-math-display)?|dear-diagram)" contenteditable="false" data-(?:tex|diagram)="([^"]*)""#)

    private func fixtures() throws -> Fixtures {
        let url = try XCTUnwrap(Bundle(for: RichMarkdownTests.self).url(forResource: "rich-fixtures", withExtension: "json"))
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }

    private func unescape(_ s: String) -> String {
        s.replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private func blocks(_ markdown: String) -> [Block] {
        let html = MarkdownHTML.fragment(markdown)
        let ns = html as NSString
        return placeholder.matches(in: html, range: NSRange(location: 0, length: ns.length)).map { m in
            let cls = ns.substring(with: m.range(at: 1))
            return Block(kind: cls == "dear-diagram" ? "diagram" : "math",
                         display: cls != "dear-math",
                         text: unescape(ns.substring(with: m.range(at: 2))))
        }
    }

    func testFixtureNoteBlocks() throws {
        let file = try fixtures()
        let name = (file.note as NSString).deletingPathExtension
        let url = try XCTUnwrap(Bundle(for: RichMarkdownTests.self).url(forResource: name, withExtension: "md"))
        let note = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(blocks(note), file.noteBlocks)
    }

    func testCases() throws {
        for item in try fixtures().cases {
            XCTAssertEqual(blocks(item.markdown), item.blocks, item.markdown)
        }
    }

    func testPlaceholdersKeepTheirMarkdown() {
        let html = MarkdownHTML.fragment("```mermaid\nflowchart LR\n  A --> B\n```")
        XCTAssertTrue(html.contains("data-markdown=\"```mermaid\nflowchart LR\n  A --&gt; B\n```\""), html)
        XCTAssertTrue(html.contains("<pre><code>flowchart LR"), html)
    }
}
