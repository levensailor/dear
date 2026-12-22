import XCTest

/// Fake keys only. Each is built at run time from a prefix and generated characters, so no key-shaped string sits in the source.
private struct Fake {
    static let alnum = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
    static let upper = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
    static let lower = "abcdefghijklmnopqrstuvwxyz0123456789"
    static let letters = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"
    static let hex = "0123456789abcdef"
    static let digits = "0123456789"
    static let base64 = alnum + "+/"
    static let base32 = "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"
    static let bech32 = "QPZRY9X8GF2TVDW0S3JN54KHCE6MUA7L"

    private var state: UInt64

    init(seed: UInt64) { state = seed }

    /// SplitMix64, so every run builds the same fixtures.
    mutating func callAsFunction(_ set: String, _ n: Int) -> String {
        let chars = Array(set)
        return String((0..<n).map { _ in
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            z ^= z >> 31
            return chars[Int(z % UInt64(chars.count))]
        })
    }
}

final class SecretScannerTests: XCTestCase {
    private struct Case {
        let id: String
        /// Text holding a fake key.
        let positive: String
        /// What the scanner should report; the whole positive when nil.
        var value: String? = nil
        /// A near miss the rule must not match.
        let negative: String
    }

    private func cases() -> [Case] {
        var g = Fake(seed: 103)
        let a = Fake.alnum, u = Fake.upper, l = Fake.lower, h = Fake.hex, d = Fake.digits, b = Fake.base64
        func uuid() -> String { "\(g(l, 8))-\(g(l, 4))-\(g(l, 4))-\(g(l, 4))-\(g(l, 12))" }
        let pkBody = g(b, 70)
        let urlPassword = g(a, 12)
        let teamsPath = "https://contoso.webhook.office.com/webhookb2/\(uuid())@\(uuid())/IncomingWebhook/"
        return [
            Case(id: "private-key", positive: "-----BEGIN OPENSSH PRIVATE KEY-----\n\(pkBody)\n-----END OPENSSH PRIVATE KEY-----",
                 negative: "-----BEGIN PUBLIC KEY-----\n\(pkBody)\n-----END PUBLIC KEY-----"),
            Case(id: "age-secret-key", positive: "AGE-SECRET-KEY-1" + g(Fake.bech32, 58), negative: "AGE-SECRET-KEY-1" + g(Fake.bech32, 57)),

            Case(id: "aws-access-token", positive: "AKIA" + g(Fake.base32, 16), negative: "AKIA" + g(Fake.base32, 15)),
            Case(id: "aws-bedrock-api-key-long-lived", positive: "ABSK" + g(a, 120), negative: "ABSK" + g(a, 100)),
            Case(id: "aws-bedrock-api-key-short-lived", positive: "bedrock-api-key-" + "YmVkcm9jay5hbWF6b25hd3MuY29t" + g(a, 40),
                 negative: "bedrock-api-key-" + g(a, 40)),

            Case(id: "github-pat", positive: "ghp_" + g(a, 36), negative: "ghp_" + g(a, 35)),
            Case(id: "github-oauth", positive: "gho_" + g(a, 36), negative: "gho_" + g(a, 37)),
            Case(id: "github-app-token", positive: "ghs_" + g(a, 36), negative: "ghs_" + g(a, 35)),
            Case(id: "github-refresh-token", positive: "ghr_" + g(a, 36), negative: "ghr_" + g(a, 35)),
            Case(id: "github-fine-grained-pat", positive: "github_pat_" + g(a, 22) + "_" + g(a, 59), negative: "github_pat_" + g(a, 40)),

            Case(id: "gitlab-pat-routable", positive: "glpat-" + g(a, 40) + "." + g(l, 9), negative: "glpat-" + g(a, 30) + ".AB"),
            Case(id: "gitlab-pat", positive: "glpat-" + g(a, 20), negative: "glpat-" + g(a, 19)),
            Case(id: "gitlab-ptt", positive: "glptt-" + g(h, 40), negative: "glptt-" + g(h, 39)),
            Case(id: "gitlab-rrt", positive: "GR1348941" + g(a, 20), negative: "GR1348941" + g(a, 19)),
            Case(id: "gitlab-runner-token-routable", positive: "glrt-t1_" + g(a, 30) + "." + g(l, 9), negative: "glrt-t1_" + g(a, 10) + "." + g(l, 9)),
            Case(id: "gitlab-runner-token", positive: "glrt-" + g(a, 20), negative: "glrt-" + g(a, 19)),
            Case(id: "gitlab-deploy-token", positive: "gldt-" + g(a, 20), negative: "gldt-" + g(a, 19)),
            Case(id: "gitlab-feed-token", positive: "glft-" + g(a, 20), negative: "glft-" + g(a, 19)),
            Case(id: "gitlab-feature-flag-client-token", positive: "glffct-" + g(a, 20), negative: "glffct-" + g(a, 19)),
            Case(id: "gitlab-incoming-mail-token", positive: "glimt-" + g(a, 25), negative: "glimt-" + g(a, 24)),
            Case(id: "gitlab-kubernetes-agent-token", positive: "glagent-" + g(a, 50), negative: "glagent-" + g(a, 49)),
            Case(id: "gitlab-oauth-app-secret", positive: "gloas-" + g(a, 64), negative: "gloas-" + g(a, 63)),
            Case(id: "gitlab-scim-token", positive: "glsoat-" + g(a, 20), negative: "glsoat-" + g(a, 19)),
            Case(id: "gitlab-cicd-job-token", positive: "glcbt-" + g(a, 3) + "_" + g(a, 20), negative: "glcbt-" + g(a, 3) + "_" + g(a, 19)),
            Case(id: "gitlab-session-cookie", positive: "_gitlab_session=" + g(l, 32), negative: "_gitlab_session=" + g(l, 31)),

            Case(id: "slack-config-access-token", positive: "xoxe.xoxp-1-" + g(u, 164), negative: "xoxe.xoxp-1-" + g(u, 100)),
            Case(id: "slack-config-refresh-token", positive: "xoxe-1-" + g(u, 146), negative: "xoxe-1-" + g(u, 100)),
            Case(id: "slack-bot-token", positive: "xoxb-" + g(d, 12) + "-" + g(d, 12) + "-" + g(a, 24), negative: "xoxb-" + g(d, 5) + "-" + g(a, 5)),
            Case(id: "slack-legacy-bot-token", positive: "xoxb-" + g(d, 9) + "-" + g(a, 22), negative: "xoxb-" + g(d, 9) + "-" + g(a, 10)),
            Case(id: "slack-user-token", positive: "xoxp-" + g(d, 12) + "-" + g(d, 12) + "-" + g(d, 12) + "-" + g(a, 32),
                 negative: "xoxp-" + g(d, 12) + "-" + g(d, 12) + "-" + g(d, 12) + "-" + g(a, 20)),
            Case(id: "slack-app-token", positive: "xapp-1-A" + g(u, 10) + "-" + g(d, 13) + "-" + g(h, 64), negative: "xapp-x-" + g(l, 10)),
            Case(id: "slack-legacy-token", positive: "xoxs-" + g(d, 10) + "-" + g(d, 10) + "-" + g(d, 10) + "-" + g(h, 64), negative: "xoxs-" + g(l, 10)),
            Case(id: "slack-legacy-workspace-token", positive: "xoxa-2-" + g(a, 30), negative: "xoxa-" + g(a, 5)),
            Case(id: "slack-webhook-url", positive: "https://hooks.slack.com/services/T" + g(u, 8) + "/B" + g(u, 8) + "/" + g(a, 24),
                 negative: "https://hooks.slack.com/services/" + g(a, 10)),

            Case(id: "stripe-access-token", positive: "sk_live_" + g(a, 24), negative: "sk_live_" + g(a, 5)),
            Case(id: "openai-api-key", positive: "sk-proj-" + g(a, 74) + "T3BlbkFJ" + g(a, 74), negative: "sk-proj-" + g(a, 74) + "T3Blbk" + g(a, 74)),
            Case(id: "anthropic-api-key", positive: "sk-ant-api03-" + g(a, 93) + "AA", negative: "sk-ant-api03-" + g(a, 93) + "AB"),
            Case(id: "anthropic-admin-api-key", positive: "sk-ant-admin01-" + g(a, 93) + "AA", negative: "sk-ant-admin01-" + g(a, 92) + "AA"),
            Case(id: "gcp-api-key", positive: "AIza" + g(a, 35), negative: "AIza" + g(a, 34)),
            Case(id: "twilio-api-key", positive: "SK" + g(h, 32), negative: "SK" + g(h, 31)),
            Case(id: "sendgrid-api-token", positive: "SG." + g(a, 22) + "." + g(a, 43), negative: "SG." + g(a, 22)),
            Case(id: "npm-access-token", positive: "npm_" + g(a, 36), negative: "npm_" + g(a, 35)),
            Case(id: "pypi-upload-token", positive: "pypi-" + "AgEIcHlwaS5vcmc" + g(a, 80), negative: "pypi-" + "AgEIcHlwaS5vcmc" + g(a, 20)),
            Case(id: "vercel-token", positive: "vcp_" + g(a, 56), negative: "vcp_" + g(a, 10)),

            Case(id: "1password-secret-key", positive: "A3-" + g(u, 6) + "-" + g(u, 11) + "-" + g(u, 5) + "-" + g(u, 5) + "-" + g(u, 5),
                 negative: "A3-" + g(u, 6) + "-" + g(u, 5)),
            Case(id: "1password-service-account-token", positive: "ops_eyJ" + g(a, 260), negative: "ops_eyJ" + g(a, 100)),
            Case(id: "adobe-client-secret", positive: "p8e-" + g(a, 32), negative: "p8e-" + g(a, 31)),
            Case(id: "airtable-personal-access-token", positive: "pat" + g(a, 14) + "." + g(h, 64), negative: "pat" + g(a, 14) + "." + g(h, 63)),
            Case(id: "alibaba-access-key-id", positive: "LTAI" + g(a, 20), negative: "LTAI" + g(a, 19)),
            Case(id: "artifactory-api-key", positive: "AKCp" + g(a, 69), negative: "AKCp" + g(a, 68)),
            Case(id: "atlassian-api-token", positive: "ATATT3" + g(a, 186), negative: "ATATT3" + g(a, 185)),
            Case(id: "cloudflare-origin-ca-key", positive: "v1.0-" + g(h, 24) + "-" + g(h, 146), negative: "v1.0-" + g(h, 24) + "-" + g(h, 100)),
            Case(id: "clojars-api-token", positive: "CLOJARS_" + g(l, 60), negative: "CLOJARS_" + g(l, 59)),
            Case(id: "databricks-api-token", positive: "dapi" + g(h, 32), negative: "dapi" + g(h, 31)),
            Case(id: "digitalocean-token", positive: "dop_v1_" + g(h, 64), negative: "dop_v1_" + g(h, 63)),
            Case(id: "doppler-api-token", positive: "dp.pt." + g(a, 43), negative: "dp.pt." + g(a, 42)),
            Case(id: "duffel-api-token", positive: "duffel_test_" + g(a, 43), negative: "duffel_test_" + g(a, 42)),
            Case(id: "dynatrace-api-token", positive: "dt0c01." + g(a, 24) + "." + g(a, 64), negative: "dt0c01." + g(a, 24) + "." + g(a, 63)),
            Case(id: "easypost-api-token", positive: "EZAK" + g(a, 54), negative: "EZAK" + g(a, 53)),
            Case(id: "facebook-page-access-token", positive: "EAAM" + g(a, 110), negative: "EAAM" + g(a, 50)),
            Case(id: "flutterwave-secret-key", positive: "FLWSECK_TEST-" + g(h, 32) + "-X", negative: "FLWSECK_TEST-" + g(h, 31) + "-X"),
            Case(id: "flutterwave-encryption-key", positive: "FLWSECK_TEST-" + g(h, 12), negative: "FLWSECK_TEST-" + g(h, 11)),
            Case(id: "flyio-access-token", positive: "fo1_" + g(a, 43), negative: "fo1_" + g(a, 42)),
            Case(id: "frameio-api-token", positive: "fio-u-" + g(a, 64), negative: "fio-u-" + g(a, 63)),
            Case(id: "grafana-api-key", positive: "eyJrIjoi" + g(a, 80), negative: "eyJrIjoi" + g(a, 50)),
            Case(id: "grafana-cloud-api-token", positive: "glc_" + g(a, 40), negative: "glc_" + g(a, 20)),
            Case(id: "grafana-service-account-token", positive: "glsa_" + g(a, 32) + "_" + g(h, 8), negative: "glsa_" + g(a, 32) + "_" + g(h, 7)),
            Case(id: "harness-api-key", positive: "pat." + g(a, 22) + "." + g(a, 24) + "." + g(a, 20), negative: "pat." + g(a, 22) + "." + g(a, 24) + "." + g(a, 19)),
            Case(id: "hashicorp-tf-api-token", positive: g(a, 14) + ".atlasv1." + g(a, 65), negative: g(a, 14) + ".atlasv1." + g(a, 40)),
            Case(id: "hashicorp-vault-service-token", positive: "hvs." + g(a, 100), negative: "hvs." + g(a, 50)),
            Case(id: "hashicorp-vault-batch-token", positive: "hvb." + g(a, 150), negative: "hvb." + g(a, 100)),
            Case(id: "heroku-api-key-v2", positive: "HRKU-AA" + g(a, 58), negative: "HRKU-AA" + g(a, 57)),
            Case(id: "huggingface-access-token", positive: "hf_" + g(Fake.letters, 34), negative: "hf_" + g(Fake.letters, 33)),
            Case(id: "huggingface-organization-api-token", positive: "api_org_" + g(Fake.letters, 34), negative: "api_org_" + g(Fake.letters, 33)),
            Case(id: "infracost-api-token", positive: "ico-" + g(a, 32), negative: "ico-" + g(a, 31)),
            Case(id: "intra42-client-secret", positive: "s-s4t2ud-" + g(h, 64), negative: "s-s4t2ud-" + g(h, 63)),
            Case(id: "linear-api-key", positive: "lin_api_" + g(a, 40), negative: "lin_api_" + g(a, 39)),
            Case(id: "maxmind-license-key", positive: g(a, 6) + "_" + g(a, 29) + "_mmk", negative: g(a, 6) + "_" + g(a, 28) + "_mmk"),
            Case(id: "microsoft-teams-webhook", positive: teamsPath + g(l, 32) + "/" + uuid(), negative: teamsPath + g(l, 32)),
            Case(id: "notion-api-token", positive: "ntn_" + g(d, 11) + g(a, 35), negative: "ntn_" + g(d, 11) + g(a, 30)),
            Case(id: "openshift-user-token", positive: "sha256~" + g(a, 43), negative: "sha256~" + g(a, 42)),
            Case(id: "perplexity-api-key", positive: "pplx-" + g(a, 48), negative: "pplx-" + g(a, 47)),
            Case(id: "planetscale-api-token", positive: "pscale_tkn_" + g(a, 43), negative: "pscale_tkn_" + g(a, 20)),
            Case(id: "planetscale-oauth-token", positive: "pscale_oauth_" + g(a, 43), negative: "pscale_oauth_" + g(a, 20)),
            Case(id: "planetscale-password", positive: "pscale_pw_" + g(a, 43), negative: "pscale_pw_" + g(a, 20)),
            Case(id: "postman-api-token", positive: "PMAK-" + g(h, 24) + "-" + g(h, 34), negative: "PMAK-" + g(h, 24) + "-" + g(h, 33)),
            Case(id: "prefect-api-token", positive: "pnu_" + g(a, 36), negative: "pnu_" + g(a, 35)),
            Case(id: "pulumi-api-token", positive: "pul-" + g(h, 40), negative: "pul-" + g(h, 39)),
            Case(id: "readme-api-token", positive: "rdme_" + g(l, 70), negative: "rdme_" + g(l, 69)),
            Case(id: "rubygems-api-token", positive: "rubygems_" + g(h, 48), negative: "rubygems_" + g(h, 47)),
            Case(id: "scalingo-api-token", positive: "tk-us-" + g(a, 48), negative: "tk-us-" + g(a, 47)),
            Case(id: "sendinblue-api-token", positive: "xkeysib-" + g(h, 64) + "-" + g(a, 16), negative: "xkeysib-" + g(h, 64) + "-" + g(a, 15)),
            Case(id: "sentry-org-token", positive: "sntrys_eyJpYXQiO" + g(a, 20) + "LCJyZWdpb25fdXJs" + g(a, 20) + "_" + g(a, 43),
                 negative: "sntrys_eyJpYXQiO" + g(a, 40) + "_" + g(a, 43)),
            Case(id: "sentry-user-token", positive: "sntryu_" + g(h, 64), negative: "sntryu_" + g(h, 63)),
            Case(id: "settlemint-access-token", positive: "sm_pat_" + g(a, 16), negative: "sm_pat_" + g(a, 15)),
            Case(id: "shippo-api-token", positive: "shippo_live_" + g(h, 40), negative: "shippo_live_" + g(h, 39)),
            Case(id: "shopify-token", positive: "shpat_" + g(h, 32), negative: "shpat_" + g(h, 31)),
            Case(id: "sourcegraph-access-token", positive: "sgp_local_" + g(h, 40), negative: "sgp_local_" + g(h, 39)),
            Case(id: "square-access-token", positive: "sq0atp-" + g(a, 30), negative: "sq0atp-" + g(a, 10)),

            Case(id: "jwt", positive: "eyJ" + g(a, 30) + ".eyJ" + g(a, 40) + "." + g(a, 43), negative: "eyJ" + g(a, 30) + ".abc" + g(a, 40) + "." + g(a, 43)),
            Case(id: "openai-anthropic-style-key", positive: "sk-" + g(a, 48), negative: "sk-" + g(a, 10)),
            Case(id: "url-credentials", positive: "postgres://admin:\(urlPassword)@db.example.com/app", value: urlPassword,
                 negative: "https://example.com/a:b@c"),
        ]
    }

    private func rule(_ id: String) throws -> SecretRule {
        try XCTUnwrap(SecretScanner.tokens.first { $0.id == id }, "no rule \(id)")
    }

    func testEveryRuleHasFixtures() {
        let covered = Set(cases().map(\.id))
        for r in SecretScanner.tokens {
            XCTAssertTrue(covered.contains(r.id), "\(r.id) needs a positive and a negative fixture")
        }
        XCTAssertEqual(covered.count, cases().count, "duplicate fixture ids")
    }

    func testEachRuleFindsItsKey() throws {
        for c in cases() {
            let r = try rule(c.id)
            let expected = c.value ?? c.positive
            XCTAssertEqual(SecretScanner.matches(r, in: "My note\n\(c.positive)\nmore"), [expected], c.id)
            let hits = SecretScanner.scan("Saved here: \(c.positive)\n")
            XCTAssertTrue(hits.contains { $0.value == expected && $0.kind == r.kind }, "\(c.id) not found by scan: \(hits.map(\.value))")
            XCTAssertFalse(hits.contains { $0.context.contains(expected) }, "\(c.id) left unmasked in context")
        }
    }

    func testEachRuleSkipsItsNearMiss() throws {
        for c in cases() {
            XCTAssertEqual(SecretScanner.matches(try rule(c.id), in: "My note\n\(c.negative)\nmore"), [], c.id)
        }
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

    func testLabeledAndCardStillWork() {
        let hits = SecretScanner.scan("wifi password: Gr33n!house\nCard 4111 1111 1111 1111\n")
        XCTAssertTrue(hits.contains { $0.kind == .password && $0.value == "Gr33n!house" })
        XCTAssertTrue(hits.contains { $0.kind == .card })
        XCTAssertFalse(hits.contains { $0.context.contains("Gr33n!house") })
    }

    func testKeyFollowedByPunctuationIsFound() {
        var g = Fake(seed: 7)
        let key = "ghp_" + g(Fake.alnum, 36)
        XCTAssertEqual(SecretScanner.scan("The token (\(key)).").map(\.value), [key])
        XCTAssertEqual(SecretScanner.scan("`\(key)`, then").map(\.value), [key])
    }

    func testOneKeyIsReportedOnce() {
        var g = Fake(seed: 8)
        let key = "sk-ant-api03-" + g(Fake.alnum, 93) + "AA"
        XCTAssertEqual(SecretScanner.scan("api_key = \(key)").map(\.value), [key])
    }

    func testInlineImagesAreSkipped() {
        var g = Fake(seed: 9)
        let image = "![photo](data:image/jpeg;base64,\(g(Fake.base64, 400))/AKIA\(g(Fake.base32, 16))/4111111111111111/\(g(Fake.base64, 400))==)"
        XCTAssertEqual(SecretScanner.scan(image), [])
        let key = "ghp_" + g(Fake.alnum, 36)
        XCTAssertEqual(SecretScanner.scan("\(image)\nand \(key)").map(\.value), [key])
    }

    func testOrdinaryProseHasNoSecrets() {
        let prose = """
            Ask the desk about task-based skeletons, patio pattern books and the Asian market on Saturday.
            The skill file at ~/.agents/skills/review/SKILL.md uses sk-style names; see dapi and hvs docs.
            Patch notes: pat.dev, sat. evening, glc_ and ico- prefixes, A3 paper, SG. Jones, and v1.0-beta.
            Our API docs live at https://example.com/docs and the build ran 1234-5678 times.
            """
        XCTAssertEqual(SecretScanner.scan(prose).map(\.value), [])
    }

    func testDemoLibraryHasNoSecrets() throws {
        let root = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "demo-library", withExtension: nil))
        let files = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "md" }
        XCTAssertFalse(files.isEmpty)
        for url in files {
            let hits = SecretScanner.scan(try String(contentsOf: url, encoding: .utf8))
            XCTAssertEqual(hits.map(\.value), [], url.lastPathComponent)
        }
    }

    /// Prints the time to scan a 1 MB note with the rules before and after the gitleaks port, for the PR.
    func testScanningOneMegabyteStaysFast() throws {
        let demo = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "demo-library", withExtension: nil))
        let sample = try XCTUnwrap(FileManager.default.enumerator(at: demo, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "md" }
            .map { try String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n\n")
        var prose = ""
        while prose.utf8.count < 1_000_000 { prose += sample + "\n\n" }
        var g = Fake(seed: 11)
        let image = "Before the photo.\n![photo](data:image/jpeg;base64,\(g(Fake.base64, 1_000_000))=)\nAfter it."

        func time(_ f: () -> Void) -> Double {
            let start = Date()
            f()
            return Date().timeIntervalSince(start) * 1000
        }
        for (name, note) in [("prose", prose), ("image", image)] {
            let before = time { _ = LegacySecretScanner.scan(note) }
            let after = time { _ = SecretScanner.scan(note) }
            var ran: [SecretRule] = []
            let keywords = time { ran = SecretScanner.candidates(note) }
            let rules = time { for r in ran { _ = SecretScanner.matches(r, in: note) } }
            print(String(format: "SecretScanner 1 MB %@ note: before %.0f ms, after %.0f ms (keyword pass %.0f ms; %ld of %ld rules ran in %.0f ms: %@)",
                         name, before, after, keywords, ran.count, SecretScanner.tokens.count, rules, ran.map(\.id).joined(separator: ",")))
            XCTAssertLessThan(after, max(before * 3, 500), "\(name) scan got much slower")
        }
    }
}

/// The token table before the gitleaks port, kept only to time the change.
private enum LegacySecretScanner {
    private static func re(_ p: String, _ opts: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p, options: opts)
    }

    private static let patterns: [NSRegularExpression] = [
        re("(-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\\s\\S]+?-----END [A-Z0-9 ]*PRIVATE KEY-----)"),
        re("\\b(gh[pousr]_[A-Za-z0-9]{36,255})\\b"),
        re("\\b(github_pat_[A-Za-z0-9_]{22,255})\\b"),
        re("\\b(glpat-[A-Za-z0-9_\\-]{20,})"),
        re("\\b((?:AKIA|ASIA)[0-9A-Z]{16})\\b"),
        re("\\b(xox[abprs]-[A-Za-z0-9-]{10,})"),
        re("\\b((?:sk|rk)_(?:live|test)_[A-Za-z0-9]{16,})"),
        re("\\b(sk-(?:ant-|proj-)?[A-Za-z0-9_\\-]{20,})"),
        re("\\b(AIza[0-9A-Za-z_\\-]{35})"),
        re("\\b(eyJ[A-Za-z0-9_-]{8,}\\.[A-Za-z0-9_-]{8,}\\.[A-Za-z0-9_-]{8,})"),
        re("\\b[a-zA-Z][a-zA-Z0-9+.\\-]*://[^\\s:/@]+:([^\\s@/]+)@"),
        re("\\b(?:password|passwd|pwd|passphrase|pw)\\b\\s*(?:[:=]|is|-)\\s*([^\\s]+)", .caseInsensitive),
        re("\\b(?:password|passwd|pwd|passphrase|pw)\\s+(?=[^\\s]*[0-9!@#$%^&*?])([^\\s]+)", .caseInsensitive),
        re("\\bpass\\b\\s*(?:[:=]|is)\\s*([^\\s]+)", .caseInsensitive),
        re("\\b(?:passcode|pin(?: code| number)?)\\b\\s*(?:[:=#]|is)?\\s*([0-9]{3,8})\\b", .caseInsensitive),
        re("\\b(?:door|gate|garage|alarm|lock|safe|lockbox|keypad|access|entry|security|combo)\\s+code\\b\\s*(?:[:=#]|is)?\\s*([A-Za-z0-9#*]{3,12})(?![A-Za-z0-9])", .caseInsensitive),
        re("\\bcombination\\b\\s*(?:[:=]|is)?\\s*([0-9][0-9\\-\\s]{2,14}[0-9])", .caseInsensitive),
        re("\\b(?:api[ _-]?key|secret(?:[ _-]?key)?|access[ _-]?key|client[ _-]?secret|auth[ _-]?token|token|bearer)\\b\\s*[:=]\\s*([^\\s]{8,})", .caseInsensitive),
        re("\\b(?:account|acct)(?:\\s*(?:number|no\\.?|#))?\\s*[:=#]?\\s*([0-9]{6,17})\\b", .caseInsensitive),
        re("\\brouting(?:\\s*(?:number|no\\.?|#))?\\s*[:=#]?\\s*([0-9]{9})\\b", .caseInsensitive),
        re("\\b(?:ssn|social security(?: number)?)\\b\\s*[:=#]?\\s*([0-9]{3}-?[0-9]{2}-?[0-9]{4})\\b", .caseInsensitive),
        re("\\b((?:\\d[ -]?){12,18}\\d)\\b"),
    ]

    static func scan(_ text: String) -> Int {
        let full = NSRange(location: 0, length: (text as NSString).length)
        return patterns.reduce(0) { $0 + $1.numberOfMatches(in: text, range: full) }
    }
}
