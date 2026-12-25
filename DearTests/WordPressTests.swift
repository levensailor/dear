import XCTest

final class WordPressTests: XCTestCase {
    private struct Fixtures: Decodable {
        struct Conversion: Decodable { var name: String; var markdown: [String]; var blocks: [String]; var skippedImages: Int }
        struct Site: Decodable { var input: String; var site: String? }
        struct Request: Decodable {
            var name: String
            var call: WordPressModel.Call
            var site: String
            var username: String
            var password: String
            var postID: Int?
            var title: String?
            var content: String?
            var method: String
            var url: String
            var body: WordPressModel.PostBody?
        }
        var conversions: [Conversion]
        var sites: [Site]
        var requests: [Request]
    }

    private func fixtures() throws -> Fixtures {
        let bundle = Bundle(for: Self.self)
        let url = try XCTUnwrap(bundle.url(forResource: "wordpress-fixtures", withExtension: "json"))
        return try JSONDecoder().decode(Fixtures.self, from: Data(contentsOf: url))
    }

    func testConversionsMatchTheFixtures() throws {
        for row in try fixtures().conversions {
            let result = BlockMarkup.convert(row.markdown.joined(separator: "\n"))
            XCTAssertEqual(result.markup, row.blocks.joined(separator: "\n"), row.name)
            XCTAssertEqual(result.skippedImages, row.skippedImages, row.name)
        }
    }

    func testEmptyNoteHasNoBlocks() {
        XCTAssertEqual(BlockMarkup.convert(""), BlockMarkup.Result(markup: "", skippedImages: 0))
        XCTAssertEqual(BlockMarkup.convert("#tag\n\n![](a.png)").markup, "")
    }

    func testOnlyHTTPSSiteAddressesAreAccepted() throws {
        for row in try fixtures().sites {
            XCTAssertEqual(WordPressModel.normalizedSite(row.input), row.site, row.input)
        }
    }

    func testRequestShapes() throws {
        for row in try fixtures().requests {
            let request: URLRequest?
            switch row.call {
            case .check:
                request = WordPressModel.checkRequest(site: row.site, username: row.username, password: row.password)
            case .create, .update:
                request = WordPressModel.publishRequest(site: row.site, username: row.username, password: row.password,
                                                        postID: row.postID, title: row.title ?? "", content: row.content ?? "")
            }
            let r = try XCTUnwrap(request, row.name)
            XCTAssertEqual(r.httpMethod, row.method, row.name)
            XCTAssertEqual(r.url?.absoluteString, row.url, row.name)
            let basic = "Basic " + Data("\(row.username):\(row.password)".utf8).base64EncodedString()
            XCTAssertEqual(r.value(forHTTPHeaderField: "Authorization"), basic, row.name)
            XCTAssertEqual(r.value(forHTTPHeaderField: "Accept"), "application/json", row.name)
            XCTAssertEqual(r.timeoutInterval, WordPressModel.timeout, row.name)
            if let expected = row.body {
                XCTAssertEqual(r.value(forHTTPHeaderField: "Content-Type"), "application/json; charset=utf-8", row.name)
                let sent = try JSONDecoder().decode(WordPressModel.PostBody.self, from: XCTUnwrap(r.httpBody, row.name))
                XCTAssertEqual(sent, expected, row.name)
                let keys = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(r.httpBody)) as? [String: Any]).keys.sorted()
                XCTAssertEqual(keys, expected.status == nil ? ["content", "title"] : ["content", "status", "title"], row.name)
            } else {
                XCTAssertNil(r.httpBody, row.name)
            }
            // The password travels only in the Authorization header.
            XCTAssertFalse(r.url?.absoluteString.contains(row.password) ?? true, row.name)
            XCTAssertFalse(String(data: r.httpBody ?? Data(), encoding: .utf8)?.contains(row.password) ?? false, row.name)
        }
    }

    func testFailuresAreFixedMessagesThatNeverRepeatTheReply() {
        let password = "abcd efgh ijkl mnop qrst uvwx"
        let reply = Data(#"{"code":"incorrect_password","message":"The password you entered for the username editor (abcd efgh ijkl mnop qrst uvwx) is incorrect."}"#.utf8)
        let cases: [(WordPressModel.Call, Int, Data, String)] = [
            (.check, 401, reply, "WordPress rejected the username or application password."),
            (.check, 401, Data(#"{"code":"rest_not_logged_in","message":"You are not currently logged in."}"#.utf8),
             "WordPress did not receive the sign-in. Some hosts remove the Authorization header; ask your host to pass it through."),
            (.check, 401, Data(#"{"code":"application_passwords_disabled"}"#.utf8), "Application Passwords are turned off for this WordPress site or user."),
            (.create, 403, Data(#"{"code":"rest_cannot_create","message":"Sorry, you are not allowed to create posts as this user."}"#.utf8),
             "This WordPress user can't create or edit posts."),
            (.update, 404, Data(#"{"code":"rest_post_invalid_id"}"#.utf8), "The linked WordPress post no longer exists."),
            (.check, 404, Data("<html>Not Found</html>".utf8), "No WordPress REST API was found at this address."),
            (.create, 301, Data(), "WordPress redirected to another address. Enter the site's final https:// address."),
            (.create, 500, Data("password=\(password)".utf8), "WordPress answered 500."),
        ]
        for (call, status, body, message) in cases {
            let failure = WordPressModel.failure(call, status: status, body: body)
            XCTAssertEqual(failure, message, "\(call) \(status)")
            XCTAssertFalse(failure?.contains(password) ?? false)
            XCTAssertFalse(failure?.contains("editor") ?? false)
        }
        XCTAssertNil(WordPressModel.failure(.create, status: 201, body: Data()))
        XCTAssertNil(WordPressModel.failure(.update, status: 200, body: Data()))
    }

    func testRepliesDecode() throws {
        let post = try JSONDecoder().decode(WordPressModel.Post.self, from: Data(#"{"id":42,"link":"https://example.com/?p=42","modified_gmt":"2026-12-24T14:15:11","status":"draft","title":{"raw":"My post"}}"#.utf8))
        XCTAssertEqual(post, WordPressModel.Post(id: 42, link: "https://example.com/?p=42", modifiedGMT: "2026-12-24T14:15:11", status: "draft"))
        let me = try JSONDecoder().decode(WordPressModel.User.self, from: Data(#"{"id":1,"name":"Jeff","username":"editor"}"#.utf8))
        XCTAssertEqual(me.shown, "editor")
        XCTAssertEqual(WordPressModel.User(id: 7).shown, "user 7")
    }

    func testEditURLAndKeychainAccount() throws {
        XCTAssertEqual(WordPressModel.editURL(site: "https://example.com/blog", postID: "42")?.absoluteString,
                       "https://example.com/blog/wp-admin/post.php?post=42&action=edit")
        XCTAssertNil(WordPressModel.editURL(site: "https://example.com", postID: "42&x=1"))
        let id = try XCTUnwrap(UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF"))
        XCTAssertEqual(WordPressModel.keychainAccount(id), "dear.wordpress.6F9619FF-8B86-D011-B42D-00C04FC964FF")
    }
}
