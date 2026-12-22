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
