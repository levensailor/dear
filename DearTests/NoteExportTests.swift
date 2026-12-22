import XCTest

final class NoteExportTests: XCTestCase {
    private let photo = "data:image/png;base64,AAAA"

    private func fixture() throws -> String {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "export-fixture", withExtension: "md"))
        return try String(contentsOf: url, encoding: .utf8)
    }

    func testMarkdownHTMLRendersTheFixture() throws {
        let html = MarkdownHTML.fragment(try fixture())
        XCTAssertTrue(html.hasPrefix("<h1>Trip &amp; Plans</h1>\n"))
        XCTAssertTrue(html.contains("<strong>bags</strong>"))
        XCTAssertTrue(html.contains("<em>maps</em>"))
        XCTAssertTrue(html.contains("<a href=\"https://example.com/guide\" data-destination=\"https://example.com/guide\">the guide</a>"))
        XCTAssertTrue(html.contains("<a href=\"dear-note:Packing%20List\" class=\"wiki\" data-destination=\"Packing List\">Packing List</a>"))
        XCTAssertTrue(html.contains("<li class=\"task\"><input type=\"checkbox\" disabled> <span>Book the hotel</span>"))
        XCTAssertTrue(html.contains("<li class=\"task done\"><input type=\"checkbox\" checked disabled> <span>Renew passport</span>"))
        XCTAssertTrue(html.contains("<ol>\n<li>First"))
        XCTAssertTrue(html.contains("<th style=\"text-align:left\">Item</th><th style=\"text-align:right\">Cost</th>"))
        XCTAssertTrue(html.contains("<blockquote>\n<p>Keep the receipts.</p>\n</blockquote>"))
        XCTAssertTrue(html.contains("<pre><code class=\"language-swift\">let x = &quot;&lt;b&gt;not bold&lt;/b&gt;&quot;</code></pre>"))
        XCTAssertTrue(html.contains("<img src=\"dear-asset:///photo.png\""))
        XCTAssertTrue(html.contains("class=\"remote-image\""))
        XCTAssertFalse(html.contains("<img src=\"https:"), "a web picture must not load")
        XCTAssertFalse(html.contains("<script"))
        XCTAssertTrue(html.contains("&lt;script&gt;"))
        XCTAssertTrue(html.contains("<span class=\"tag\">#travel</span>"))
    }

    func testMarkdownExportInlinesAttachedPictures() throws {
        let md = NoteExport.markdown(try fixture(), images: ["photo.png": photo])
        XCTAssertTrue(md.contains("![Attached](\(photo) \"320 36 36\")"))
        XCTAssertTrue(md.contains("![Pasted](data:image/png;base64,iVBORw0KGgo=)"))
        XCTAssertTrue(md.contains("![Remote](https://example.com/cat.png)"))
        XCTAssertFalse(md.contains("assets/photo.png"))
        XCTAssertEqual(NoteExport.markdown("```\n![a](assets/photo.png)\n```", images: ["photo.png": photo]), "```\n![a](assets/photo.png)\n```")
        XCTAssertEqual(NoteExport.markdown(try fixture(), images: [:]), try fixture())
    }

    func testHTMLExportIsStandaloneAndOffline() throws {
        let html = NoteExport.html(title: "Trip & Plans", body: try fixture(), images: ["photo.png": photo])
        XCTAssertTrue(html.hasPrefix("<!DOCTYPE html>"))
        XCTAssertTrue(html.contains("<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; img-src data:; style-src 'unsafe-inline'\">"))
        XCTAssertTrue(html.contains("<title>Trip &amp; Plans</title>"))
        XCTAssertTrue(html.contains("<img src=\"\(photo)\" alt=\"Attached\">"))
        XCTAssertEqual(html.components(separatedBy: photo).count, 2)
        XCTAssertFalse(html.contains("dear-asset:"))
        XCTAssertFalse(html.contains("dear-note:"))
        XCTAssertFalse(html.contains("canvas-resize"))
        XCTAssertFalse(html.contains("contenteditable"))
        XCTAssertFalse(html.contains("<img src=\"http"))
        XCTAssertFalse(html.contains("<script"))
        XCTAssertFalse(html.contains("<link"))
    }

    func testHTMLExportShowsFrontMatterAsProperties() {
        let html = NoteExport.html(title: "Trip", body: "---\nstatus: draft\ntags: [travel]\n---\n# Trip\n", images: [:])
        XCTAssertTrue(html.contains("<span class=\"front-matter-key\">status</span> draft"))
        XCTAssertTrue(html.contains("<span class=\"front-matter-tag\">#travel</span>"))
        XCTAssertTrue(html.contains("<h1>Trip</h1>"))
        XCTAssertFalse(html.contains("<hr>"))
        XCTAssertEqual(NoteExport.markdown("---\nstatus: draft\n---\n![](assets/a.png)", images: ["a.png": photo]), "---\nstatus: draft\n---\n![](\(photo))")
    }

    func testMaskingHidesEverySecret() {
        let body = "Wifi password: Gr33n!Tea\nkey sk-abc and sk-abcdef"
        XCTAssertEqual(NoteExport.masked(body, secrets: ["sk-abc", "sk-abcdef", "Gr33n!Tea"]), "Wifi password: ••••\nkey •••• and ••••")
    }

    func testFileNames() {
        XCTAssertEqual(NoteExport.fileName("Trip/Plans: 2027", .pdf), "Trip-Plans- 2027.pdf")
        XCTAssertEqual(NoteExport.fileName("  ", .markdown), "Note.md")
    }
}
