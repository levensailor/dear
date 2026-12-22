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

/// Finds secrets with patterns: known key formats, and values after words like "password" or "door code".
/// Runs anywhere and fast; the on-device model (when available) adds what the patterns miss.
enum SecretScanner {
    private static func re(_ p: String, _ opts: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: p, options: opts)
    }

    /// Formats that are secrets wherever they appear. Group 1 is the value.
    private static let tokens: [(NSRegularExpression, SecretKind)] = [
        (re("(-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\\s\\S]+?-----END [A-Z0-9 ]*PRIVATE KEY-----)"), .privateKey),
        (re("\\b(gh[pousr]_[A-Za-z0-9]{36,255})\\b"), .apiKey),
        (re("\\b(github_pat_[A-Za-z0-9_]{22,255})\\b"), .apiKey),
        (re("\\b(glpat-[A-Za-z0-9_\\-]{20,})"), .apiKey),
        (re("\\b((?:AKIA|ASIA)[0-9A-Z]{16})\\b"), .apiKey),
        (re("\\b(xox[abprs]-[A-Za-z0-9-]{10,})"), .apiKey),
        (re("\\b((?:sk|rk)_(?:live|test)_[A-Za-z0-9]{16,})"), .apiKey),
        (re("\\b(sk-(?:ant-|proj-)?[A-Za-z0-9_\\-]{20,})"), .apiKey),
        (re("\\b(AIza[0-9A-Za-z_\\-]{35})"), .apiKey),
        (re("\\b(eyJ[A-Za-z0-9_-]{8,}\\.[A-Za-z0-9_-]{8,}\\.[A-Za-z0-9_-]{8,})"), .apiKey),
        (re("\\b[a-zA-Z][a-zA-Z0-9+.\\-]*://[^\\s:/@]+:([^\\s@/]+)@"), .password),
    ] + gitleaks

    /// Prefixed token formats from the gitleaks rule catalog (MIT, Copyright (c) 2019 Zachary Rice),
    /// limited to rules a token's own prefix identifies. Group 1 is the value.
    private static let gitleaks: [(NSRegularExpression, SecretKind)] = [
        (re("\\b(sk_prod_[A-Za-z0-9]{10,99})"), .apiKey),
        (re("\\b(rk_prod_[A-Za-z0-9]{10,99})"), .apiKey),
        (re("\\b(xoxe(?:-[0-9]{10,13}){3}-[A-Za-z0-9-]{28,34})"), .apiKey),
        (re("\\b(xapp-\\d-[A-Za-z0-9]+-\\d+-[A-Za-z0-9]+)"), .apiKey),
        (re("((?:https?://)?hooks\\.slack\\.com/(?:services|workflows|triggers)/[A-Za-z0-9+/]{43,56})"), .apiKey),
        (re("\\b(glptt-[0-9a-f]{40})"), .apiKey),
        (re("\\b(GR1348941[A-Za-z0-9_\\-]{20})"), .apiKey),
        (re("\\b(SG\\.[A-Za-z0-9=_\\-.]{66})"), .apiKey),
        (re("\\b(npm_[A-Za-z0-9]{36})\\b"), .apiKey),
        (re("\\b(pypi-AgEIcHlwaS5vcmc[A-Za-z0-9_\\-]{50,1000})"), .apiKey),
        (re("\\b(do[opr]_v1_[a-f0-9]{64})\\b"), .apiKey),
        (re("\\b(shp(?:at|ss)_[a-fA-F0-9]{32})\\b"), .apiKey),
        (re("\\b(hf_[A-Za-z]{34})\\b"), .apiKey),
        (re("\\b([A-Za-z0-9]{14}\\.atlasv1\\.[A-Za-z0-9\\-_=]{60,70})"), .apiKey),
        (re("\\b(dp\\.pt\\.[A-Za-z0-9]{43})"), .apiKey),
        (re("\\b(lin_api_[A-Za-z0-9]{40})\\b"), .apiKey),
        (re("\\b(PMAK-[a-fA-F0-9]{24}-[a-fA-F0-9]{34})\\b"), .apiKey),
        (re("\\b(dapi[a-f0-9]{32}(?:-\\d)?)\\b"), .apiKey),
        (re("\\b(HRKU-AA[0-9A-Za-z_\\-]{58})"), .apiKey),
        (re("\\b(ATATT3[A-Za-z0-9_\\-=]{186})"), .apiKey),
        (re("\\b(ntn_[0-9]{11}[A-Za-z0-9]{35})\\b"), .apiKey),
        (re("\\b(ops_eyJ[A-Za-z0-9+/]{250,}={0,3})"), .apiKey),
        (re("\\b(glsa_[A-Za-z0-9]{32}_[A-Fa-f0-9]{8})\\b"), .apiKey),
        (re("\\b(pul-[a-f0-9]{40})\\b"), .apiKey),
        (re("\\b(pscale_pw_[A-Za-z0-9_=.\\-]{32,64})"), .password),
        (re("\\b(pplx-[A-Za-z0-9]{48})\\b"), .apiKey),
        (re("\\b(AGE-SECRET-KEY-1[QPZRY9X8GF2TVDW0S3JN54KHCE6MUA7L]{58})\\b"), .privateKey),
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
        if v.hasPrefix("[") || v.hasPrefix("(") || v.hasPrefix("#") { return false }
        if v.hasPrefix("http") && !v.contains("hooks.slack.com/") { return false }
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

    static func scan(_ text: String) -> [SecretHit] {
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        var out: [SecretHit] = []
        var seen = Set<String>()
        func add(_ kind: SecretKind, _ raw: String, _ range: NSRange) {
            let v = kind == .privateKey ? raw : clean(raw)
            guard plausible(v, kind), seen.insert(v).inserted else { return }
            let ctx = kind == .privateKey ? (v.components(separatedBy: "\n").first ?? "Private key") : mask(line(in: ns, at: range), v)
            out.append(SecretHit(kind: kind, value: v, context: ctx))
        }
        for (r, kind) in tokens + labeled {
            r.enumerateMatches(in: text, range: full) { m, _, _ in
                guard let m, m.numberOfRanges > 1, m.range(at: 1).location != NSNotFound else { return }
                add(kind, ns.substring(with: m.range(at: 1)), m.range(at: 1))
            }
        }
        card.enumerateMatches(in: text, range: full) { m, _, _ in
            guard let m else { return }
            let s = ns.substring(with: m.range)
            let digits = s.compactMap(\.wholeNumberValue)
            guard (13...19).contains(digits.count), luhn(digits), Set(digits).count > 1 else { return }
            add(.card, s, m.range)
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
