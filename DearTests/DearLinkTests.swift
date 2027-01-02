import XCTest

final class DearLinkTests: XCTestCase {
    private let id = UUID(uuidString: "6F1C2D3E-4F50-4617-8899-AABBCCDDEEFF")!
    private let token = "abc_DEF-123"

    private func parse(_ string: String, file: StaticString = #filePath, line: UInt = #line) throws -> DearLink.Request {
        let url = try XCTUnwrap(URL(string: string), file: file, line: line)
        switch DearLink.parse(url) {
        case .success(let request): return request
        case .failure(let failure): XCTFail("refused: \(failure)", file: file, line: line); throw failure
        }
    }

    private func failure(_ string: String) throws -> DearLink.Failure? {
        let url = try XCTUnwrap(URL(string: string))
        if case .failure(let failure) = DearLink.parse(url) { return failure }
        return nil
    }

    // MARK: Encoding

    private let awkward = [
        "Title with # hash",
        "a&b=c&token=forged",
        "1+1 = 2",
        "deer 🦌 family 👩‍👩‍👧 flag 🇺🇸",
        "line one\nline two\r\nline three\n",
        "100% literal %41 percent",
        "  spaces kept inside  ",
        "?/:@!$'()*,;",
    ]

    func testEveryRouteRoundTripsAwkwardText() throws {
        for text in awkward {
            let routes: [DearLink.Route] = [
                .create(title: DearLink.singleLine(text), text: text, folder: "Work/Inbox"),
                .append(id: id, text: text),
                .card(board: DearLink.singleLine(text), lane: DearLink.singleLine(text), title: DearLink.singleLine(text)),
                .search(query: DearLink.singleLine(text)),
            ]
            for route in routes {
                let url = DearLink.url(route, token: token)
                XCTAssertNil(url.fragment, "\(route.name): \(text)")
                let request = try parse(url.absoluteString)
                XCTAssertEqual(request.route, route, "\(route.name): \(text)")
                XCTAssertEqual(request.token, route.writes ? token : nil)
            }
        }
    }

    func testBuiltLinksEncodeReservedCharacters() {
        let url = DearLink.url(.append(id: id, text: "a#b&c+d e\n🦌"), token: token).absoluteString
        XCTAssertTrue(url.contains("text=a%23b%26c%2Bd%20e%0A%F0%9F%A6%8C"), url)
        XCTAssertFalse(url.contains("#"))
    }

    func testPercentEncodedParametersDecode() throws {
        let request = try parse("dear://v1/create?title=A%23B%20%F0%9F%A6%8C&text=x%26y%2Bz%0Anext&folder=Work%2FInbox&token=\(token)")
        XCTAssertEqual(request.route, .create(title: "A#B 🦌", text: "x&y+z\nnext", folder: "Work/Inbox"))
        XCTAssertEqual(request.token, token)
    }

    func testRawPlusIsALiteralPlus() throws {
        XCTAssertEqual(try parse("dear://v1/search?q=a+b").route, .search(query: "a+b"))
    }

    func testRawHashIsRefusedInsteadOfCuttingTheText() throws {
        XCTAssertEqual(try failure("dear://v1/append?id=\(id.uuidString)&text=before#after&token=\(token)"), .unencodedFragment)
    }

    func testInvalidPercentEncodingIsRefused() throws {
        XCTAssertEqual(try failure("dear://v1/append?id=\(id.uuidString)&text=%FF%FE&token=\(token)"), .invalid("text"))
    }

    func testRepeatedParameterIsRefused() throws {
        XCTAssertEqual(try failure("dear://v1/append?id=\(id.uuidString)&text=a&token=one&token=two"), .duplicate("token"))
    }

    func testTitlesBecomeOneLine() throws {
        let request = try parse("dear://v1/create?title=First%0ASecond%0D%0AThird&token=\(token)")
        XCTAssertEqual(request.route, .create(title: "First Second Third", text: "", folder: ""))
    }

    // MARK: Routes

    func testOpenAcceptsUppercaseLowercaseAndTrailingSlash() throws {
        XCTAssertEqual(try parse("dear://v1/open?id=\(id.uuidString)").route, .open(id: id))
        XCTAssertEqual(try parse("dear://V1/open/?id=\(id.uuidString.lowercased())").route, .open(id: id))
    }

    func testBadLinksAreRefused() throws {
        XCTAssertEqual(try failure("dear://v2/open?id=\(id.uuidString)"), .unsupportedVersion("v2"))
        XCTAssertEqual(try failure("dear://v1/delete?id=\(id.uuidString)"), .unknownRoute("delete"))
        XCTAssertEqual(try failure("dear://v1/open"), .missing("id"))
        XCTAssertEqual(try failure("dear://v1/open?id=not-a-note"), .invalid("id"))
        XCTAssertEqual(try failure("dear://v1/append?id=\(id.uuidString)&text=%20%0A"), .missing("text"))
        XCTAssertEqual(try failure("dear://v1/create?text=%20"), .missing("title"))
        XCTAssertEqual(try failure("dear://v1/card?lane=x&title=y"), .missing("board"))
        XCTAssertEqual(try failure("dear://v1/card?board=x&lane=y"), .missing("title"))
        XCTAssertEqual(try failure("dear://v1/create?title=x&folder=_Trash"), .invalid("folder"))
        XCTAssertEqual(try failure("https://v1/open?id=\(id.uuidString)"), .notDearLink)
    }

    func testPlaidHostedCallbackIsNotANoteLink() throws {
        let url = try XCTUnwrap(URL(string: "dear://plaid/done"))
        XCTAssertTrue(DearLink.isPlaidCallback(url))
        XCTAssertEqual(try failure("dear://plaid/done"), .unsupportedVersion("plaid"))
        XCTAssertFalse(DearLink.isPlaidCallback(try XCTUnwrap(URL(string: "dear://v1/open?id=\(id.uuidString)"))))
    }

    func testTextTooLongIsRefused() throws {
        let text = String(repeating: "a", count: DearLink.maxTextBytes + 1)
        let url = DearLink.url(.append(id: id, text: text), token: token)
        guard case .failure(let failure) = DearLink.parse(url) else { return XCTFail("accepted") }
        XCTAssertEqual(failure, .tooLong("text"))
    }

    func testFolderPaths() {
        XCTAssertEqual(DearLink.folderPath(""), "")
        XCTAssertEqual(DearLink.folderPath("/Work/Inbox/"), "Work/Inbox")
        XCTAssertEqual(DearLink.folderPath(" Recipes "), "Recipes")
        XCTAssertNil(DearLink.folderPath("_Trash"))
        XCTAssertNil(DearLink.folderPath("Work/_Attachments"))
        XCTAssertNil(DearLink.folderPath("../outside"))
        XCTAssertNil(DearLink.folderPath(".hidden"))
        XCTAssertNil(DearLink.folderPath("Work//Inbox"))
        XCTAssertNil(DearLink.folderPath("a:b"))
        XCTAssertNil(DearLink.folderPath("line\nbreak"))
    }

    // MARK: Write token

    func testReadRoutesNeedNoToken() throws {
        XCTAssertNil(DearLink.authorize(try parse("dear://v1/open?id=\(id.uuidString)"), expected: token))
        XCTAssertNil(DearLink.authorize(try parse("dear://v1/search?q=x"), expected: nil))
    }

    func testWriteRoutesFailClosed() throws {
        let writes = [
            "dear://v1/create?title=x",
            "dear://v1/append?id=\(id.uuidString)&text=x",
            "dear://v1/card?board=b&title=x",
        ]
        for link in writes {
            XCTAssertEqual(DearLink.authorize(try parse(link), expected: token), .tokenMissing, link)
            XCTAssertEqual(DearLink.authorize(try parse(link + "&token="), expected: token), .tokenMissing, link)
            XCTAssertEqual(DearLink.authorize(try parse(link + "&token=wrong"), expected: token), .tokenMismatch, link)
            XCTAssertEqual(DearLink.authorize(try parse(link + "&token=\(token.dropLast())"), expected: token), .tokenMismatch, link)
            XCTAssertEqual(DearLink.authorize(try parse(link + "&token=\(token)x"), expected: token), .tokenMismatch, link)
            XCTAssertEqual(DearLink.authorize(try parse(link + "&token=\(token)"), expected: nil), .tokenMismatch, "no token on this device: \(link)")
            XCTAssertEqual(DearLink.authorize(try parse(link + "&token=\(token)"), expected: ""), .tokenMismatch, link)
            XCTAssertNil(DearLink.authorize(try parse(link + "&token=\(token)"), expected: token), link)
        }
    }

    func testGeneratedTokensAreLongURLSafeAndDifferent() {
        let a = DearLink.WriteToken.generate(), b = DearLink.WriteToken.generate()
        XCTAssertEqual(a.count, 43)
        XCTAssertNotEqual(a, b)
        XCTAssertNil(a.rangeOfCharacter(from: DearLink.unreserved.inverted), a)
        XCTAssertEqual(DearLink.encode(a), a)
    }

    func testFailureMessagesNeverRepeatTheToken() {
        let failures: [DearLink.Failure] = [.tokenMissing, .tokenMismatch, .invalid("token"), .duplicate("token")]
        for failure in failures {
            XCTAssertFalse(failure.message.contains(token))
            XCTAssertFalse(failure.kind.contains(token))
        }
    }

    // MARK: Note text

    func testNewNoteBody() {
        XCTAssertEqual(DearLink.body(title: "Inbox", text: ""), "# Inbox\n\n")
        XCTAssertEqual(DearLink.body(title: "Inbox", text: "first"), "# Inbox\n\nfirst\n")
        XCTAssertEqual(DearLink.body(title: "", text: "just text\n"), "just text\n")
    }

    func testAppendingPutsTextOnItsOwnLine() {
        XCTAssertEqual(DearLink.appending("new", to: ""), "new\n")
        XCTAssertEqual(DearLink.appending("new", to: "# Inbox\n"), "# Inbox\nnew\n")
        XCTAssertEqual(DearLink.appending("new\n", to: "# Inbox"), "# Inbox\nnew\n")
        XCTAssertEqual(DearLink.appending("a\nb", to: "x\n"), "x\na\nb\n")
    }

    // MARK: Kanban

    func testLaneByNameIdOrFirst() {
        var doc = Kanban.fresh(name: "Home", laneID: "lane-1")
        doc = Kanban.addLane(doc, id: "lane-2")
        doc = Kanban.renameLane(doc, lane: "lane-2", name: "Doing")
        XCTAssertEqual(DearLink.lane(in: doc, named: "")?.id, "lane-1")
        XCTAssertEqual(DearLink.lane(in: doc, named: "to do")?.id, "lane-1")
        XCTAssertEqual(DearLink.lane(in: doc, named: " DOING ")?.id, "lane-2")
        XCTAssertEqual(DearLink.lane(in: doc, named: "lane-2")?.id, "lane-2")
        XCTAssertNil(DearLink.lane(in: doc, named: "Done"))
    }

    func testBoardMatchesIdNameOrFolder() {
        XCTAssertTrue(DearLink.boardMatches(id.uuidString.lowercased(), id: id, name: "Home", folder: "Home"))
        XCTAssertFalse(DearLink.boardMatches(UUID().uuidString, id: id, name: "Home", folder: "Home"))
        XCTAssertTrue(DearLink.boardMatches("home", id: id, name: "Home", folder: "Chores"))
        XCTAssertTrue(DearLink.boardMatches("Chores", id: id, name: "Home", folder: "Chores"))
        XCTAssertTrue(DearLink.boardMatches("Café", id: id, name: "cafe", folder: "x"))
        XCTAssertFalse(DearLink.boardMatches("Work", id: id, name: "Home", folder: "Chores"))
    }
}
