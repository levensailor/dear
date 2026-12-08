import SwiftUI
import Observation
import LocalAuthentication
#if canImport(FoundationModels)
import FoundationModels
#endif
#if os(macOS)
import AppKit
#else
import UIKit
import UniformTypeIdentifiers
#endif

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

// MARK: On-device model

enum VaultAI {
    /// Whether Apple Intelligence can be used, and a line for the Vault's status.
    static var status: (available: Bool, message: String) {
        #if canImport(FoundationModels)
        if #available(macOS 26, iOS 26, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return (true, "Apple Intelligence (on device) is also reading notes that mention passwords, codes or keys.")
            case .unavailable(.appleIntelligenceNotEnabled):
                return (false, "Using pattern detection. Turn on Apple Intelligence in System Settings to also find secrets the patterns miss.")
            case .unavailable(.modelNotReady):
                return (false, "Using pattern detection while Apple Intelligence finishes downloading.")
            default:
                return (false, "Using pattern detection (Apple Intelligence isn't available on this device).")
            }
        }
        #endif
        return (false, "Using pattern detection. Smarter detection needs Apple Intelligence (macOS 26 or iOS 26).")
    }

    /// Asks the on-device model for secrets in a snippet. Only values that appear verbatim in the note are kept.
    static func scan(_ snippet: String, note text: String) async -> [SecretHit] {
        #if canImport(FoundationModels)
        if #available(macOS 26, iOS 26, *) {
            return await VaultModelScan.scan(snippet, note: text)
        }
        #endif
        return []
    }
}

#if canImport(FoundationModels)
@available(macOS 26, iOS 26, *)
@Generable
struct VaultAIItem {
    @Guide(description: "One of: password, apiKey, pin, card, account, other")
    var kind: String
    @Guide(description: "The secret exactly as written in the note, character for character")
    var value: String
}

@available(macOS 26, iOS 26, *)
@Generable
struct VaultAIResult {
    @Guide(description: "Every secret value in the note; empty if there are none")
    var items: [VaultAIItem]
}

@available(macOS 26, iOS 26, *)
enum VaultModelScan {
    static func scan(_ snippet: String, note text: String) async -> [SecretHit] {
        let session = LanguageModelSession(instructions: """
            You help a person find secrets in their own private notes so they can protect them: passwords, PINs, \
            door or alarm codes, API keys, tokens, account numbers. Copy each value exactly. Ignore usernames, \
            email addresses, URLs, and words that only talk about passwords without giving one.
            """)
        guard let r = try? await session.respond(to: "Note:\n\(snippet)", generating: VaultAIResult.self) else { return [] }
        return r.content.items.compactMap { item in
            let v = SecretScanner.clean(item.value)
            guard v.count >= 3, text.contains(v) else { return nil }
            let kind = SecretKind(rawValue: item.kind) ?? .other
            let line = text.components(separatedBy: "\n").first { $0.contains(v) } ?? ""
            return SecretHit(kind: kind, value: v, context: SecretScanner.mask(line, v))
        }
    }
}
#endif

// MARK: Vault state

@MainActor
@Observable
final class VaultModel {
    struct Finding: Identifiable, Hashable {
        let id: String
        let noteID: UUID
        let noteTitle: String
        let hit: SecretHit
        let byAI: Bool
    }

    private(set) var unlocked = false
    private(set) var findings: [Finding] = []
    private(set) var scanning = false
    private(set) var progress = 0.0
    private(set) var authError: String?
    private(set) var revealed: Set<String> = []
    let ai = VaultAI.status

    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var lockTask: Task<Void, Never>?

    func unlock(notes: [Note]) async {
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else {
            authError = err?.localizedDescription ?? "This device has no password or Touch ID set up."
            return
        }
        do {
            guard try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "unlock the Vault") else { return }
        } catch {
            authError = (error as? LAError)?.code == .userCancel ? nil : error.localizedDescription
            return
        }
        authError = nil
        unlocked = true
        // Locks itself after five minutes.
        lockTask?.cancel()
        lockTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(300))
            if !Task.isCancelled { self?.lock() }
        }
        scan(notes)
    }

    func lock() {
        scanTask?.cancel()
        lockTask?.cancel()
        unlocked = false
        findings = []
        revealed = []
        scanning = false
    }

    private func scan(_ notes: [Note]) {
        scanTask?.cancel()
        let input = notes.filter { !$0.isTrashed }.map { (id: $0.id, title: $0.title, body: $0.body) }
        let useAI = ai.available
        scanning = true
        progress = 0
        scanTask = Task { [weak self] in
            // Patterns over every note, off the main thread.
            let found = await Task.detached(priority: .userInitiated) { () -> [Finding] in
                var out: [Finding] = []
                for n in input {
                    for h in SecretScanner.scan(n.body) {
                        out.append(Finding(id: "\(n.id.uuidString)|\(h.value)", noteID: n.id, noteTitle: n.title, hit: h, byAI: false))
                    }
                }
                return out
            }.value
            guard let self, !Task.isCancelled else { return }
            self.findings = found
            // Then the on-device model, only on notes that talk about credentials.
            if useAI {
                let candidates = input.compactMap { n in SecretScanner.snippets(n.body).map { (n, $0) } }
                for (i, (n, snippet)) in candidates.enumerated() {
                    if Task.isCancelled { return }
                    let known = Set(self.findings.filter { $0.noteID == n.id }.map(\.hit.value))
                    for h in await VaultAI.scan(snippet, note: n.body) where !known.contains(h.value) {
                        self.findings.append(Finding(id: "\(n.id.uuidString)|\(h.value)", noteID: n.id, noteTitle: n.title, hit: h, byAI: true))
                    }
                    self.progress = Double(i + 1) / Double(max(1, candidates.count))
                }
            }
            self.scanning = false
            self.progress = 1
        }
    }

    func toggleReveal(_ f: Finding) {
        if revealed.contains(f.id) { revealed.remove(f.id); return }
        revealed.insert(f.id)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(15))
            self?.revealed.remove(f.id)
        }
    }

    /// Copies a secret; it's marked concealed (clipboard managers skip it) and cleared after a minute.
    func copy(_ f: Finding) {
        let value = f.hit.value
        #if os(macOS)
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(value, forType: .string)
        pb.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        let count = pb.changeCount
        Task {
            try? await Task.sleep(for: .seconds(60))
            if pb.changeCount == count { pb.clearContents() }
        }
        #else
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: value]],
                                      options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(60)])
        #endif
    }
}
