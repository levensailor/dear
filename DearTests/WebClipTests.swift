import XCTest
@testable import Dear

final class WebClipTests: XCTestCase {
    func testParseFullPageClipRequest() {
        let raw: [String: Any] = [
            "type": "clip",
            "id": "clip-123",
            "title": "  Example Article  ",
            "url": " https://example.com/post ",
            "markdown": "\n# Heading\n\nBody text.\n",
            "selection": false,
        ]
        let req = WebClip.Request.parse(raw)
        XCTAssertEqual(
            req,
            WebClip.Request(
                id: "clip-123",
                title: "Example Article",
                url: "https://example.com/post",
                markdown: "# Heading\n\nBody text.",
                selection: false
            )
        )
    }

    func testParseSelectionClipRequest() {
        let raw: [String: Any] = [
            "type": "clip",
            "id": "clip-456",
            "title": "Snippet",
            "url": "https://example.com/post",
            "markdown": "Selected paragraph.",
            "selection": true,
        ]
        let req = WebClip.Request.parse(raw)
        XCTAssertEqual(req?.selection, true)
        XCTAssertEqual(req?.markdown, "Selected paragraph.")
    }

    func testParseRejectsInvalidRequests() {
        XCTAssertNil(WebClip.Request.parse(["type": "tree", "id": "1", "markdown": "x"]))
        XCTAssertNil(WebClip.Request.parse(["type": "clip", "id": "", "markdown": "x"]))
        XCTAssertNil(WebClip.Request.parse(["type": "clip", "id": "1", "markdown": "   "]))
    }

    func testClipResponseJSONFormat() {
        let ok = WebClip.Response.success(id: "clip-123", noteId: "11111111-2222-3333-4444-555555555555", title: "Example Article").jsonObject
        XCTAssertEqual(ok["type"] as? String, "clipResult")
        XCTAssertEqual(ok["id"] as? String, "clip-123")
        XCTAssertEqual(ok["ok"] as? Bool, true)
        XCTAssertEqual(ok["noteId"] as? String, "11111111-2222-3333-4444-555555555555")
        XCTAssertEqual(ok["title"] as? String, "Example Article")
        XCTAssertNil(ok["error"])

        let fail = WebClip.Response.failure(id: "clip-123", error: "Library not loaded.").jsonObject
        XCTAssertEqual(fail["type"] as? String, "clipResult")
        XCTAssertEqual(fail["id"] as? String, "clip-123")
        XCTAssertEqual(fail["ok"] as? Bool, false)
        XCTAssertEqual(fail["error"] as? String, "Library not loaded.")
        XCTAssertNil(fail["noteId"])
    }

    func testFormatNoteWithTitleAndURL() {
        let formatted = WebClip.formatNote(
            title: "Example Article",
            url: "https://example.com/post",
            markdown: "Paragraph one."
        )
        XCTAssertEqual(formatted.title, "Example Article")
        XCTAssertEqual(formatted.body, "# Example Article\n\nSource: https://example.com/post\n\nParagraph one.\n")
    }

    func testFormatNoteFallbacks() {
        let fromHost = WebClip.formatNote(title: "   ", url: "https://docs.example.com/page", markdown: "Hello")
        XCTAssertEqual(fromHost.title, "docs.example.com")

        let generic = WebClip.formatNote(title: "", url: "", markdown: "Hello")
        XCTAssertEqual(generic.title, "Clipped Page")
        XCTAssertEqual(generic.body, "# Clipped Page\n\nHello\n")
    }

    func testNativeHostAllowsStoreExtensionID() {
        XCTAssertEqual(BookmarksBridge.extensionID, "aokndmcookanboiiklabmamfancgakoh")
        XCTAssertEqual(BookmarksBridge.hostName, "com.levensailor.dear.bookmarks")
    }
}
