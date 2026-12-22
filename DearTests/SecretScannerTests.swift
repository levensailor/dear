import XCTest

final class SecretScannerTests: XCTestCase {
    private func run(_ s: String, count: Int) -> String { String(repeating: s, count: count) }

    private func assertFound(_ value: String, _ kind: SecretKind = .apiKey, file: StaticString = #filePath, line: UInt = #line) {
        let hits = SecretScanner.scan("config\nvalue \(value) here\n")
        XCTAssertTrue(hits.contains { $0.value == value && $0.kind == kind }, "missed \(value.prefix(12))…", file: file, line: line)
    }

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

    func testGitleaksPrefixedTokens() {
        let hex64 = run("a1", count: 32)
        let samples: [(String, SecretKind)] = [
            ("sk_" + "prod_" + run("Ab1", count: 8), .apiKey),
            ("xapp-" + "1-A0B1C2D3E4-1234567890-abcdef0123", .apiKey),
            ("xoxe-" + "1234567890-1234567890-1234567890-" + run("aB3", count: 10), .apiKey),
            ("glptt-" + run("0f", count: 20), .apiKey),
            ("GR1348941" + run("aB_", count: 7).prefix(20), .apiKey),
            ("SG." + run("aB3_", count: 16) + "xy", .apiKey),
            ("npm_" + run("aB3", count: 12), .apiKey),
            ("pypi-" + "AgEIcHlwaS5vcmc" + run("aB3-", count: 15), .apiKey),
            ("dop_" + "v1_" + hex64, .apiKey),
            ("doo_" + "v1_" + hex64, .apiKey),
            ("dor_" + "v1_" + hex64, .apiKey),
            ("shpat_" + run("0f", count: 16), .apiKey),
            ("shpss_" + run("0f", count: 16), .apiKey),
            ("hf_" + run("aB", count: 17), .apiKey),
            (run("aB", count: 7) + ".atlasv1." + run("aB3", count: 22), .apiKey),
            ("dp.pt." + run("aB3", count: 14) + "x", .apiKey),
            ("lin_api_" + run("aB3d", count: 10), .apiKey),
            ("PMAK-" + run("0f", count: 12) + "-" + run("0f", count: 17), .apiKey),
            ("dapi" + run("0f", count: 16), .apiKey),
            ("HRKU-AA" + run("aB3_", count: 14) + "aB", .apiKey),
            ("ATATT3" + run("aB3_", count: 46) + "aB", .apiKey),
            ("ntn_" + "12345678901" + run("aB3", count: 11) + "aB", .apiKey),
            ("ops_eyJ" + run("aB3+", count: 63), .apiKey),
            ("glsa_" + run("aB3d", count: 8) + "_" + run("0f", count: 4), .apiKey),
            ("pul-" + run("0f", count: 20), .apiKey),
            ("pscale_pw_" + run("aB3_", count: 9), .password),
            ("pplx-" + run("aB3", count: 16), .apiKey),
            ("AGE-SECRET-KEY-1" + run("QPZRY9X8GF2TVDW0S3JN54KHCE6MUA7L", count: 2).prefix(58), .privateKey),
        ]
        for (value, kind) in samples { assertFound(value, kind) }
    }

    func testSlackWebhookURL() {
        assertFound("https://" + "hooks.slack.com/services/" + run("aB3/", count: 11))
    }

    func testProseIsNotFlagged() {
        let text = """
            Run npm_install before the demo and ask hf_team about the pul-request.
            The password is in 1password, see the reset policy.
            Visit https://example.com/docs for the dapi guide.
            """
        XCTAssertEqual(SecretScanner.scan(text), [])
    }

    func testLabeledAndCardStillWork() {
        let hits = SecretScanner.scan("wifi password: Gr33n!house\nCard 4111 1111 1111 1111\n")
        XCTAssertTrue(hits.contains { $0.kind == .password && $0.value == "Gr33n!house" })
        XCTAssertTrue(hits.contains { $0.kind == .card })
        XCTAssertFalse(hits.contains { $0.context.contains("Gr33n!house") })
    }
}
