import Foundation

enum SecretKind: String, CaseIterable {
    case password, apiKey, privateKey, pin, card, account, other

    var title: String {
        switch self {
        case .password: "Password"
        case .apiKey: "API key or token"
        case .privateKey: "Private key"
        case .pin: "PIN or code"
        case .card: "Card number"
        case .account: "Account or ID number"
        case .other: "Secret"
        }
    }
    var icon: String {
        switch self {
        case .password: "key"
        case .apiKey: "key.horizontal"
        case .privateKey: "lock.doc"
        case .pin: "circle.grid.3x3"
        case .card: "creditcard"
        case .account: "building.columns"
        case .other: "eye.slash"
        }
    }
}

struct SecretHit: Hashable {
    let kind: SecretKind
    let value: String
    /// The line the secret is on, with the secret masked.
    let context: String
}

/// A known key format. Group 1 is the value. The regex only runs on text that contains one of the keywords.
struct SecretRule {
    let id: String
    /// Lowercase ASCII.
    let keywords: [String]
    let regex: NSRegularExpression
    let kind: SecretKind
    /// The format alone proves it's a secret; otherwise the value also gets the prose checks the labeled patterns use.
    var exact = true
}

/// Finds secrets with patterns: known key formats, and values after words like "password" or "door code".
/// Runs anywhere and fast; the on-device model (when available) adds what the patterns miss.
enum SecretScanner {
    private static func re(_ p: String, _ opts: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p, options: opts)
    }

    /// A token that stands alone: not inside a longer word, so `ghp_` + 37 characters is not a GitHub token.
    private static func token(_ id: String, _ keywords: [String], _ body: String, _ kind: SecretKind = .apiKey) -> SecretRule {
        SecretRule(id: id, keywords: keywords, regex: re("(?<![\\w-])(\(body))(?![\\w-])"), kind: kind)
    }

    private static func pattern(_ id: String, _ keywords: [String], _ p: String, _ kind: SecretKind, _ opts: NSRegularExpression.Options = [], exact: Bool = true) -> SecretRule {
        SecretRule(id: id, keywords: keywords, regex: re(p, opts), kind: kind, exact: exact)
    }

    private static let uuid = "[a-z0-9]{8}-(?:[a-z0-9]{4}-){3}[a-z0-9]{12}"

    /// Formats that are secrets wherever they appear, adapted from the gitleaks rules (MIT, see THIRD_PARTY_NOTICES.md).
    /// More specific rules come first: a later rule's match that overlaps an earlier one is dropped.
    static let tokens: [SecretRule] = [
        pattern("private-key", ["-----begin"], "(-----BEGIN[ A-Z0-9_-]{0,100}PRIVATE KEY(?: BLOCK)?-----[\\s\\S]{64,}?KEY(?: BLOCK)?-----)", .privateKey, .caseInsensitive),
        token("age-secret-key", ["age-secret-key-1"], "AGE-SECRET-KEY-1[QPZRY9X8GF2TVDW0S3JN54KHCE6MUA7L]{58}", .privateKey),

        token("aws-access-token", ["akia", "asia", "abia", "acca", "a3t"], "(?:A3T[A-Z0-9]|AKIA|ASIA|ABIA|ACCA)[A-Z2-7]{16}"),
        token("aws-bedrock-api-key-long-lived", ["absk"], "ABSK[A-Za-z0-9+/]{109,269}={0,2}"),
        token("aws-bedrock-api-key-short-lived", ["bedrock-api-key-"], "bedrock-api-key-YmVkcm9jay5hbWF6b25hd3MuY29t[A-Za-z0-9+/=_-]*"),

        token("github-pat", ["ghp_"], "ghp_[0-9a-zA-Z]{36}"),
        token("github-oauth", ["gho_"], "gho_[0-9a-zA-Z]{36}"),
        token("github-app-token", ["ghu_", "ghs_"], "(?:ghu|ghs)_[0-9a-zA-Z]{36}"),
        token("github-refresh-token", ["ghr_"], "ghr_[0-9a-zA-Z]{36}"),
        token("github-fine-grained-pat", ["github_pat_"], "github_pat_[0-9A-Za-z_]{82}"),

        token("gitlab-pat-routable", ["glpat-"], "glpat-[0-9a-zA-Z_-]{27,300}\\.[0-9a-z]{2}[0-9a-z]{7}"),
        token("gitlab-pat", ["glpat-"], "glpat-[0-9a-zA-Z_-]{20}"),
        token("gitlab-ptt", ["glptt-"], "glptt-[0-9a-f]{40}"),
        token("gitlab-rrt", ["gr1348941"], "GR1348941[0-9a-zA-Z_-]{20}"),
        token("gitlab-runner-token-routable", ["glrt-"], "glrt-t\\d_[0-9a-zA-Z_-]{27,300}\\.[0-9a-z]{2}[0-9a-z]{7}"),
        token("gitlab-runner-token", ["glrt-"], "glrt-[0-9a-zA-Z_-]{20}"),
        token("gitlab-deploy-token", ["gldt-"], "gldt-[0-9a-zA-Z_-]{20}"),
        token("gitlab-feed-token", ["glft-"], "glft-[0-9a-zA-Z_-]{20}"),
        token("gitlab-feature-flag-client-token", ["glffct-"], "glffct-[0-9a-zA-Z_-]{20}"),
        token("gitlab-incoming-mail-token", ["glimt-"], "glimt-[0-9a-zA-Z_-]{25}"),
        token("gitlab-kubernetes-agent-token", ["glagent-"], "glagent-[0-9a-zA-Z_-]{50}"),
        token("gitlab-oauth-app-secret", ["gloas-"], "gloas-[0-9a-zA-Z_-]{64}"),
        token("gitlab-scim-token", ["glsoat-"], "glsoat-[0-9a-zA-Z_-]{20}"),
        token("gitlab-cicd-job-token", ["glcbt-"], "glcbt-[0-9a-zA-Z]{1,5}_[0-9a-zA-Z_-]{20}"),
        token("gitlab-session-cookie", ["_gitlab_session="], "_gitlab_session=[0-9a-z]{32}"),

        token("slack-config-access-token", ["xoxe.xox"], "(?i:xoxe\\.xox[bp]-\\d-[A-Z0-9]{163,166})"),
        token("slack-config-refresh-token", ["xoxe-"], "(?i:xoxe-\\d-[A-Z0-9]{146})"),
        token("slack-bot-token", ["xoxb-"], "xoxb-[0-9]{10,13}-[0-9]{10,13}[a-zA-Z0-9-]*"),
        token("slack-legacy-bot-token", ["xoxb-"], "xoxb-[0-9]{8,14}-[a-zA-Z0-9]{18,26}"),
        token("slack-user-token", ["xoxp-", "xoxe-"], "xox[pe](?:-[0-9]{10,13}){3}-[a-zA-Z0-9-]{28,34}"),
        token("slack-app-token", ["xapp-"], "(?i:xapp-\\d-[A-Z0-9]+-\\d+-[a-z0-9]+)"),
        token("slack-legacy-token", ["xoxo-", "xoxs-"], "xox[os]-\\d+-\\d+-\\d+-[a-fA-F\\d]+"),
        token("slack-legacy-workspace-token", ["xoxa-", "xoxr-"], "xox[ar]-(?:\\d-)?[0-9a-zA-Z]{8,48}"),
        token("slack-webhook-url", ["hooks.slack.com"], "(?:https?://)?hooks\\.slack\\.com/(?:services|workflows|triggers)/[A-Za-z0-9+/]{43,56}"),

        token("stripe-access-token", ["sk_test_", "sk_live_", "sk_prod_", "rk_test_", "rk_live_", "rk_prod_"], "(?:sk|rk)_(?:test|live|prod)_[a-zA-Z0-9]{10,99}"),
        token("openai-api-key", ["t3blbkfj"], "sk-(?:proj|svcacct|admin)-(?:[A-Za-z0-9_-]{74}|[A-Za-z0-9_-]{58})T3BlbkFJ(?:[A-Za-z0-9_-]{74}|[A-Za-z0-9_-]{58})|sk-[a-zA-Z0-9]{20}T3BlbkFJ[a-zA-Z0-9]{20}"),
        token("anthropic-api-key", ["sk-ant-api03-"], "sk-ant-api03-[a-zA-Z0-9_-]{93}AA"),
        token("anthropic-admin-api-key", ["sk-ant-admin01-"], "sk-ant-admin01-[a-zA-Z0-9_-]{93}AA"),
        token("gcp-api-key", ["aiza"], "AIza[0-9A-Za-z_-]{35}"),
        token("twilio-api-key", ["sk"], "SK[0-9a-fA-F]{32}"),
        token("sendgrid-api-token", ["sg."], "SG\\.(?i:[a-z0-9=_.-]{66})"),
        token("npm-access-token", ["npm_"], "(?i:npm_[a-z0-9]{36})"),
        token("pypi-upload-token", ["pypi-ageichlwas5vcmc"], "pypi-AgEIcHlwaS5vcmc[0-9A-Za-z_-]{50,1000}"),
        // Not in gitleaks: Vercel's token prefixes (personal, integration, app, refresh, API key).
        token("vercel-token", ["vcp_", "vci_", "vca_", "vcr_", "vck_"], "vc[piark]_[A-Za-z0-9]{24,}"),

        token("1password-secret-key", ["a3-"], "A3-[A-Z0-9]{6}-(?:[A-Z0-9]{11}|[A-Z0-9]{6}-[A-Z0-9]{5})-[A-Z0-9]{5}-[A-Z0-9]{5}-[A-Z0-9]{5}", .other),
        token("1password-service-account-token", ["ops_eyj"], "ops_eyJ[a-zA-Z0-9+/]{250,}={0,3}"),
        token("adobe-client-secret", ["p8e-"], "p8e-(?i:[a-z0-9]{32})"),
        token("airtable-personal-access-token", ["pat"], "pat[A-Za-z0-9]{14}\\.[a-f0-9]{64}"),
        token("alibaba-access-key-id", ["ltai"], "LTAI(?i:[a-z0-9]{20})"),
        token("artifactory-api-key", ["akcp"], "AKCp[A-Za-z0-9]{69}"),
        token("atlassian-api-token", ["atatt3"], "ATATT3[A-Za-z0-9_=-]{186}"),
        token("cloudflare-origin-ca-key", ["v1.0-"], "v1\\.0-[a-f0-9]{24}-[a-f0-9]{146}"),
        token("clojars-api-token", ["clojars_"], "(?i:CLOJARS_[a-z0-9]{60})"),
        token("databricks-api-token", ["dapi"], "dapi[a-f0-9]{32}(?:-\\d)?"),
        token("digitalocean-token", ["dop_v1_", "doo_v1_", "dor_v1_"], "do[por]_v1_[a-f0-9]{64}"),
        token("doppler-api-token", ["dp.pt."], "dp\\.pt\\.(?i:[a-z0-9]{43})"),
        token("duffel-api-token", ["duffel_"], "duffel_(?:test|live)_(?i:[a-z0-9_=-]{43})"),
        token("dynatrace-api-token", ["dt0c01."], "dt0c01\\.(?i:[a-z0-9]{24}\\.[a-z0-9]{64})"),
        token("easypost-api-token", ["ezak", "eztk"], "EZ[AT]K(?i:[a-z0-9]{54})"),
        token("facebook-page-access-token", ["eaam", "eaac"], "EAA[MC](?i:[a-z0-9]{100,})"),
        token("flutterwave-secret-key", ["flwseck_test-"], "FLWSECK_TEST-(?i:[a-h0-9]{32})-X"),
        token("flutterwave-encryption-key", ["flwseck_test-"], "FLWSECK_TEST-(?i:[a-h0-9]{12})"),
        token("flyio-access-token", ["fo1_", "fm1", "fm2_"], "fo1_[0-9A-Za-z_-]{43}|fm1[ar]_[a-zA-Z0-9+/]{100,}={0,3}|fm2_[a-zA-Z0-9+/]{100,}={0,3}"),
        token("frameio-api-token", ["fio-u-"], "fio-u-(?i:[a-z0-9_=-]{64})"),
        token("grafana-api-key", ["eyjrijoi"], "(?i:eyJrIjoi[A-Za-z0-9]{70,400}={0,3})"),
        token("grafana-cloud-api-token", ["glc_"], "(?i:glc_[A-Za-z0-9+/]{32,400}={0,3})"),
        token("grafana-service-account-token", ["glsa_"], "(?i:glsa_[A-Za-z0-9]{32}_[A-Fa-f0-9]{8})"),
        token("harness-api-key", ["pat.", "sat."], "(?:pat|sat)\\.[a-zA-Z0-9_-]{22}\\.[a-zA-Z0-9]{24}\\.[a-zA-Z0-9]{20}"),
        token("hashicorp-tf-api-token", ["atlasv1"], "(?i:[a-z0-9]{14})\\.atlasv1\\.(?i:[a-z0-9_=-]{60,70})"),
        token("hashicorp-vault-service-token", ["hvs."], "hvs\\.[0-9A-Za-z_-]{90,120}"),
        token("hashicorp-vault-batch-token", ["hvb."], "hvb\\.[0-9A-Za-z_-]{138,300}"),
        token("heroku-api-key-v2", ["hrku-aa"], "HRKU-AA[0-9a-zA-Z_-]{58}"),
        token("huggingface-access-token", ["hf_"], "hf_(?i:[a-z]{34})"),
        token("huggingface-organization-api-token", ["api_org_"], "api_org_(?i:[a-z]{34})"),
        token("infracost-api-token", ["ico-"], "ico-[a-zA-Z0-9]{32}"),
        token("intra42-client-secret", ["s-s4t2"], "s-s4t2(?:ud|af)-(?i:[a-f0-9]{64})"),
        token("linear-api-key", ["lin_api_"], "lin_api_(?i:[a-z0-9]{40})"),
        token("maxmind-license-key", ["_mmk"], "[A-Za-z0-9]{6}_[A-Za-z0-9]{29}_mmk"),
        token("microsoft-teams-webhook", ["webhook.office.com"], "https://[a-z0-9]+\\.webhook\\.office\\.com/webhookb2/\(uuid)@\(uuid)/IncomingWebhook/[a-z0-9]{32}/\(uuid)"),
        token("notion-api-token", ["ntn_"], "ntn_[0-9]{11}[A-Za-z0-9]{35}"),
        token("openshift-user-token", ["sha256~"], "sha256~[0-9A-Za-z_-]{43}"),
        token("perplexity-api-key", ["pplx-"], "pplx-[a-zA-Z0-9]{48}"),
        token("planetscale-api-token", ["pscale_tkn_"], "pscale_tkn_(?i:[a-z0-9_=.-]{32,64})"),
        token("planetscale-oauth-token", ["pscale_oauth_"], "pscale_oauth_[0-9A-Za-z_=.-]{32,64}"),
        token("planetscale-password", ["pscale_pw_"], "pscale_pw_(?i:[a-z0-9_=.-]{32,64})", .password),
        token("postman-api-token", ["pmak-"], "PMAK-(?i:[a-f0-9]{24}-[a-f0-9]{34})"),
        token("prefect-api-token", ["pnu_"], "pnu_[a-zA-Z0-9]{36}"),
        token("pulumi-api-token", ["pul-"], "pul-[a-f0-9]{40}"),
        token("readme-api-token", ["rdme_"], "rdme_[a-z0-9]{70}"),
        token("rubygems-api-token", ["rubygems_"], "rubygems_[a-f0-9]{48}"),
        token("scalingo-api-token", ["tk-us-"], "tk-us-[0-9A-Za-z_-]{48}"),
        token("sendinblue-api-token", ["xkeysib-"], "xkeysib-[a-f0-9]{64}-(?i:[a-z0-9]{16})"),
        token("sentry-org-token", ["sntrys_eyjpyxqio"], "sntrys_eyJpYXQiO[a-zA-Z0-9+/]{10,200}(?:LCJyZWdpb25fdXJs|InJlZ2lvbl91cmwi|cmVnaW9uX3VybCI6)[a-zA-Z0-9+/]{10,200}={0,2}_[a-zA-Z0-9+/]{43}"),
        token("sentry-user-token", ["sntryu_"], "sntryu_[a-f0-9]{64}"),
        token("settlemint-access-token", ["sm_pat_", "sm_aat_", "sm_sat_"], "sm_(?:pat|aat|sat)_[a-zA-Z0-9]{16}"),
        token("shippo-api-token", ["shippo_"], "shippo_(?:live|test)_[a-fA-F0-9]{40}"),
        token("shopify-token", ["shpat_", "shpca_", "shppa_", "shpss_"], "shp(?:at|ca|pa|ss)_[a-fA-F0-9]{32}"),
        token("sourcegraph-access-token", ["sgp_"], "sgp_(?:[a-fA-F0-9]{16}|local)_[a-fA-F0-9]{40}|sgp_[a-fA-F0-9]{40}"),
        token("square-access-token", ["eaaa", "sq0atp-"], "(?:EAAA|sq0atp-)[0-9A-Za-z_-]{22,60}"),

        // Broad formats Dear already found, after the exact ones above.
        token("jwt", ["eyj"], "ey[a-zA-Z0-9]{17,}\\.ey[a-zA-Z0-9/_-]{17,}\\.(?:[a-zA-Z0-9/_-]{10,}={0,2})?"),
        token("openai-anthropic-style-key", ["sk-"], "sk-(?:ant-|proj-)?[A-Za-z0-9_-]{20,}"),
        pattern("url-credentials", ["://"], "\\b[a-zA-Z][a-zA-Z0-9+.\\-]*://[^\\s:/@]+:([^\\s@/]+)@", .password, exact: false),
    ]

    /// A value after a telling word. Group 1 is the value.
    private static let labeled: [(NSRegularExpression, SecretKind)] = [
        (re("\\b(?:password|passwd|pwd|passphrase|pw)\\b\\s*(?:[:=]|is|-)\\s*([^\\s]+)", .caseInsensitive), .password),
        // Without a separator, only a value that looks like one (has a digit or symbol): "wifi password Gr33n!", not "password tomorrow".
        (re("\\b(?:password|passwd|pwd|passphrase|pw)\\s+(?=[^\\s]*[0-9!@#$%^&*?])([^\\s]+)", .caseInsensitive), .password),
        (re("\\bpass\\b\\s*(?:[:=]|is)\\s*([^\\s]+)", .caseInsensitive), .password),
        (re("\\b(?:passcode|pin(?: code| number)?)\\b\\s*(?:[:=#]|is)?\\s*([0-9]{3,8})\\b", .caseInsensitive), .pin),
        (re("\\b(?:door|gate|garage|alarm|lock|safe|lockbox|keypad|access|entry|security|combo)\\s+code\\b\\s*(?:[:=#]|is)?\\s*([A-Za-z0-9#*]{3,12})(?![A-Za-z0-9])", .caseInsensitive), .pin),
        (re("\\bcombination\\b\\s*(?:[:=]|is)?\\s*([0-9][0-9\\-\\s]{2,14}[0-9])", .caseInsensitive), .pin),
        (re("\\b(?:api[ _-]?key|secret(?:[ _-]?key)?|access[ _-]?key|client[ _-]?secret|auth[ _-]?token|token|bearer)\\b\\s*[:=]\\s*([^\\s]{8,})", .caseInsensitive), .apiKey),
        (re("\\b(?:account|acct)(?:\\s*(?:number|no\\.?|#))?\\s*[:=#]?\\s*([0-9]{6,17})\\b", .caseInsensitive), .account),
        (re("\\brouting(?:\\s*(?:number|no\\.?|#))?\\s*[:=#]?\\s*([0-9]{9})\\b", .caseInsensitive), .account),
        (re("\\b(?:ssn|social security(?: number)?)\\b\\s*[:=#]?\\s*([0-9]{3}-?[0-9]{2}-?[0-9]{4})\\b", .caseInsensitive), .account),
    ]

    private static let card = re("\\b(?:\\d[ -]?){12,18}\\d\\b")

    /// Inline images: random base64 can look like a key or a card number.
    private static let dataURL = re("data:[A-Za-z0-9.+/-]+;base64,[A-Za-z0-9+/=]+")

    /// Words that follow "password" in ordinary prose, not secrets.
    private static let stopwords: Set<String> = [
        "is", "the", "a", "an", "to", "for", "and", "or", "of", "in", "on", "it", "my", "your", "our", "their", "this", "that",
        "reset", "manager", "managers", "protected", "required", "changed", "change", "here", "below", "above", "same", "none",
        "n/a", "na", "tbd", "field", "policy", "hint", "hints", "rules", "expired", "expires", "less", "free", "login", "with",
        "when", "was", "be", "been", "will", "should", "must", "can", "not", "ask", "see", "use", "using", "unknown", "?",
        "1password", "bitwarden", "lastpass", "keychain", "vault", "stored", "saved", "in", "via", "from",
    ]

    private static let hintWords = re("\\b(?:password|passwd|pwd|passphrase|passcode|pin|code|combo|combination|secret|token|api[ _-]?key|key|login|credential|credentials|ssn|account|routing|wi-?fi|serial|license)\\b", .caseInsensitive)

    static func clean(_ raw: String) -> String {
        var v = raw
        let wrap = CharacterSet(charactersIn: "`\"'*“”‘’<>")
        v = v.trimmingCharacters(in: wrap)
        while let last = v.last, ".,;:)]".contains(last) { v.removeLast() }
        return v.trimmingCharacters(in: wrap)
    }

    private static func plausible(_ v: String, _ kind: SecretKind) -> Bool {
        if stopwords.contains(v.lowercased()) { return false }
        if v.hasPrefix("http") || v.hasPrefix("[") || v.hasPrefix("(") || v.hasPrefix("#") { return false }
        switch kind {
        case .pin, .account, .card: return v.count >= 3
        default: return v.count >= 4
        }
    }

    static func luhn(_ digits: [Int]) -> Bool {
        var sum = 0
        for (i, d) in digits.reversed().enumerated() {
            if i % 2 == 1 { let x = d * 2; sum += x > 9 ? x - 9 : x } else { sum += d }
        }
        return sum % 10 == 0
    }

    static func mask(_ line: String, _ value: String) -> String {
        var l = line.replacingOccurrences(of: value, with: "••••").trimmingCharacters(in: .whitespaces)
        if l.count > 90 { l = String(l.prefix(90)) + "…" }
        return l
    }

    private static func line(in ns: NSString, at range: NSRange) -> String {
        ns.substring(with: ns.lineRange(for: NSRange(location: range.location, length: 0))).trimmingCharacters(in: .newlines)
    }

    /// Keyword bytes grouped by their first two lowercase bytes, so one pass over a note finds every rule worth running.
    private static let keywordIndex: [[(bytes: [UInt8], rule: Int)]] = {
        var index = [[(bytes: [UInt8], rule: Int)]](repeating: [], count: 1 << 16)
        for (i, rule) in tokens.enumerated() {
            for k in rule.keywords {
                let b = Array(k.utf8)
                precondition(b.count >= 2 && b == Array(k.lowercased().utf8), "\(rule.id): keywords are lowercase, 2+ bytes")
                index[Int(b[0]) << 8 | Int(b[1])].append((b, i))
            }
        }
        return index
    }()

    private static let keywordPairs: [Bool] = keywordIndex.map { !$0.isEmpty }

    /// The token rules whose keywords appear in the text (case-insensitive), in table order.
    static func candidates(_ text: String) -> [SecretRule] {
        var wanted = [Bool](repeating: false, count: tokens.count)
        var left = tokens.count
        let index = keywordIndex
        func find(_ b: UnsafeBufferPointer<UInt8>) {
            guard b.count >= 2 else { return }
            keywordPairs.withUnsafeBufferPointer { pairs in
                var i = 0
                let end = b.count - 1
                while i < end && left > 0 {
                    let key = Int(b[i]) << 8 | Int(b[i + 1])
                    if pairs[key] {
                        for (k, rule) in index[key] where !wanted[rule] && i + k.count <= b.count {
                            var j = 2
                            while j < k.count && b[i + j] == k[j] { j += 1 }
                            if j == k.count { wanted[rule] = true; left -= 1 }
                        }
                    }
                    i += 1
                }
            }
        }
        var lowered = text.lowercased()
        if lowered.utf8.withContiguousStorageIfAvailable(find) == nil {
            lowered.makeContiguousUTF8()
            _ = lowered.utf8.withContiguousStorageIfAvailable(find)
        }
        return tokens.indices.filter { wanted[$0] }.map { tokens[$0] }
    }

    /// The values one rule finds, for tests and tuning.
    static func matches(_ rule: SecretRule, in text: String) -> [String] {
        let ns = text as NSString
        return rule.regex.matches(in: text, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            guard m.numberOfRanges > 1, m.range(at: 1).location != NSNotFound else { return nil }
            return ns.substring(with: m.range(at: 1))
        }
    }

    static func scan(_ text: String) -> [SecretHit] {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        var out: [SecretHit] = []
        var seen = Set<String>()
        var taken: [NSRange] = []
        if text.contains(";base64,") {
            taken = dataURL.matches(in: text, range: full).map(\.range)
        }
        func isFree(_ r: NSRange) -> Bool { !taken.contains { NSIntersectionRange($0, r).length > 0 } }
        func add(_ kind: SecretKind, _ raw: String, _ range: NSRange, checked: Bool) {
            guard isFree(range) else { return }
            let v = kind == .privateKey ? raw : clean(raw)
            guard checked ? v.count >= 4 : plausible(v, kind), seen.insert(v).inserted else { return }
            taken.append(range)
            let ctx = kind == .privateKey && v.contains("\n") ? (v.components(separatedBy: "\n").first ?? "Private key") : mask(line(in: ns, at: range), v)
            out.append(SecretHit(kind: kind, value: v, context: ctx))
        }
        func each(_ r: NSRegularExpression, _ body: (String, NSRange) -> Void) {
            r.enumerateMatches(in: text, range: full) { m, _, _ in
                guard let m, m.numberOfRanges > 1, m.range(at: 1).location != NSNotFound else { return }
                body(ns.substring(with: m.range(at: 1)), m.range(at: 1))
            }
        }
        for rule in candidates(text) {
            each(rule.regex) { add(rule.kind, $0, $1, checked: rule.exact) }
        }
        for (r, kind) in labeled {
            each(r) { add(kind, $0, $1, checked: false) }
        }
        card.enumerateMatches(in: text, range: full) { m, _, _ in
            guard let m else { return }
            let s = ns.substring(with: m.range)
            let digits = s.compactMap(\.wholeNumberValue)
            guard (13...19).contains(digits.count), luhn(digits), Set(digits).count > 1 else { return }
            add(.card, s, m.range, checked: false)
        }
        return out
    }

    /// Lines that mention credentials (with a line of context each side), for the on-device model to read.
    static func snippets(_ text: String, limit: Int = 1800) -> String? {
        let lines = text.components(separatedBy: "\n")
        var keep = IndexSet()
        for (i, l) in lines.enumerated() where hintWords.firstMatch(in: l, range: NSRange(location: 0, length: (l as NSString).length)) != nil {
            keep.insert(integersIn: max(0, i - 1)...min(lines.count - 1, i + 1))
        }
        guard !keep.isEmpty else { return nil }
        var s = keep.map { lines[$0] }.joined(separator: "\n")
        if s.count > limit { s = String(s.prefix(limit)) }
        return s
    }
}
