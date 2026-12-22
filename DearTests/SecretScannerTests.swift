import XCTest

final class SecretScannerTests: XCTestCase {
    func testLabeledPasswordIsFoundAndMasked() {
        let hits = SecretScanner.scan("Notes\nwifi password: Gr33n!\nmore")
        XCTAssertEqual(hits, [SecretHit(kind: .password, value: "Gr33n!", context: "wifi password: ••••")])
    }

    func testOrdinaryProseIsNotASecret() {
        XCTAssertEqual(SecretScanner.scan("The password is reset weekly."), [])
        XCTAssertEqual(SecretScanner.scan("Remember to change the password tomorrow"), [])
    }

    func testKnownTokenFormats() {
        let github = "ghp_" + "abcdefghijklmnopqrstuvwxyz0123456789"
        let hits = SecretScanner.scan("deploy with \(github) and AKIAIOSFODNN7EXAMPLE")
        XCTAssertEqual(Set(hits.map(\.value)), [github, "AKIAIOSFODNN7EXAMPLE"])
        XCTAssertTrue(hits.allSatisfy { $0.kind == .apiKey })
    }

    func testCardNumbersNeedAValidChecksum() {
        XCTAssertEqual(SecretScanner.scan("card 4111 1111 1111 1111").map(\.kind), [.card])
        XCTAssertEqual(SecretScanner.scan("card 4111 1111 1111 1112"), [])
        XCTAssertTrue(SecretScanner.luhn([4, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1]))
    }

    func testCleanStripsWrappingAndTrailingPunctuation() {
        XCTAssertEqual(SecretScanner.clean("`hunter22`."), "hunter22")
        XCTAssertEqual(SecretScanner.clean("\"s3cret\");"), "s3cret")
    }

    func testSnippetsKeepOnlyCredentialLinesWithContext() {
        let text = "a\nb\nc\nthe door code is 1234\nd\ne"
        XCTAssertEqual(SecretScanner.snippets(text), "c\nthe door code is 1234\nd")
        XCTAssertNil(SecretScanner.snippets("nothing to see here"))
    }
}
