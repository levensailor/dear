import SwiftUI
import Observation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum IntegrationKind: String, Codable, CaseIterable, Identifiable {
    case github, gitlab, dev, crutch, vault

    var id: String { rawValue }
    var title: String {
        switch self {
        case .github: "GitHub"
        case .gitlab: "GitLab"
        case .dev: "Dev Folder"
        case .crutch: "Crutch"
        case .vault: "Vault"
        }
    }
    var icon: String {
        switch self {
        case .github: "chevron.left.forwardslash.chevron.right"
        case .gitlab: "point.3.connected.trianglepath.dotted"
        case .dev: "laptopcomputer"
        case .crutch: "music.mic"
        case .vault: "lock.shield"
        }
    }
    var summary: String {
        switch self {
        case .github: "A note for every repository you can access. The launch button opens the repo on GitHub."
        case .gitlab: "A note for every project you're a member of, on gitlab.com or your own server."
        case .dev: "A note for every folder in your dev directory. The launch button opens it in VS Code."
        case .crutch: "Your Crutch songs as notes, synced both ways with the Crutch web app."
        case .vault: "Finds passwords, keys and other secrets in your notes and keeps them masked behind Touch ID."
        }
    }
    var defaultFolder: String {
        switch self {
        case .github: "GitHub"
        case .gitlab: "GitLab"
        case .dev: "Dev"
        case .crutch: "Crutch"
        case .vault: ""
        }
    }
    var launchHelp: String {
        switch self {
        case .github: "Open on GitHub"
        case .gitlab: "Open on GitLab"
        case .dev: "Open in VS Code"
        case .crutch: "Open in Crutch"
        case .vault: ""
        }
    }
    var isAvailable: Bool {
        #if os(macOS)
        true
        #else
        self != .dev
        #endif
    }
    var allowsMultiple: Bool { self == .github || self == .gitlab || self == .dev }
    var usesToken: Bool { self == .github || self == .gitlab }
}

struct IntegrationConfig: Codable, Identifiable, Hashable {
    var id = UUID()
    var kind: IntegrationKind
    var name: String
    /// Notes folder this integration owns. Empty for Vault.
    var folder: String
    /// GitLab server or Crutch site.
    var host = ""
    /// Signed-in user name (GitHub, GitLab).
    var account = ""
    var includeForks = true
    var includeArchived = true
    /// Dev: security-scoped bookmark to the chosen folder, and its path for display.
    var bookmark: Data?
    var path = ""
    var lastSync: Date?
    var lastError: String?
}

/// Ties a note to the thing it represents (a repo, a folder, a song).
struct ExternalLink: Codable, Hashable {
    var integration: UUID
    var externalID: String
    /// Web URL, or a local folder path for Dev.
    var target: String
    /// Crutch: hash of the title and lyrics both sides agreed on at the last sync.
    var baseHash: String?
}

/// Songs a sync wanted to delete from Crutch; held until the user confirms (protects the band's setlist).
struct PendingDeletes: Identifiable {
    let id = UUID()
    let integration: UUID
    let items: [(noteID: UUID, songID: String, title: String)]
}

struct IntegrationError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

@MainActor
@Observable
final class IntegrationStore {
    private(set) var configs: [IntegrationConfig] = []
    private(set) var links: [UUID: ExternalLink] = [:]
    private(set) var syncing: Set<UUID> = []
    var pendingDeletes: PendingDeletes?

    @ObservationIgnored private weak var notes: NoteStore?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastRun: [UUID: Date] = [:]
    @ObservationIgnored private var saveScheduled = false

    private static var fileURL: URL { NoteStore.supportDir.appendingPathComponent("integrations.json") }

    private struct Persisted: Codable {
        var configs: [IntegrationConfig] = []
        var links: [String: ExternalLink] = [:]
    }

    // MARK: Lifecycle

    func start(notes: NoteStore) {
        guard self.notes == nil else { return }
        self.notes = notes
        if let d = try? Data(contentsOf: Self.fileURL), let p = try? JSONDecoder().decode(Persisted.self, from: d) {
            configs = p.configs
            links = Dictionary(uniqueKeysWithValues: p.links.compactMap { k, v in UUID(uuidString: k).map { ($0, v) } })
        }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        Task { @MainActor [weak self] in
            // First pass once the notes are loaded.
            while notes.isLoaded == false { try? await Task.sleep(for: .milliseconds(300)) }
            self?.tick()
        }
    }

    /// Crutch every minute (it's two-way), Dev every 5 minutes, repositories every 30.
    private func tick() {
        for c in configs {
            let every: TimeInterval = switch c.kind {
            case .crutch: 55
            case .dev: 5 * 60
            case .github, .gitlab: 30 * 60
            case .vault: .infinity
            }
            if let last = lastRun[c.id], Date().timeIntervalSince(last) < every { continue }
            sync(c.id)
        }
    }

    private func save() {
        guard !saveScheduled else { return }
        saveScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.saveScheduled = false
            let p = Persisted(configs: self.configs, links: Dictionary(uniqueKeysWithValues: self.links.map { ($0.key.uuidString, $0.value) }))
            if let d = try? JSONEncoder().encode(p) { try? d.write(to: Self.fileURL, options: .atomic) }
        }
    }

    // MARK: Queries

    func config(_ id: UUID) -> IntegrationConfig? { configs.first { $0.id == id } }

    /// Folders owned by integrations; the sidebar lists them under Integrations instead of Folders.
    var ownedFolders: Set<String> { Set(configs.map(\.folder).filter { !$0.isEmpty }) }

    func launchKind(for noteID: UUID) -> IntegrationKind? {
        guard let l = links[noteID], let c = config(l.integration) else { return nil }
        #if os(iOS)
        if c.kind == .dev { return nil }
        #endif
        return c.kind
    }

    func isAdded(_ kind: IntegrationKind) -> Bool { configs.contains { $0.kind == kind } }

    func uniqueFolder(_ base: String) -> String {
        let taken = ownedFolders
        var name = base, n = 2
        while taken.contains(name) { name = "\(base) \(n)"; n += 1 }
        return name
    }

    // MARK: Changes

    func add(_ config: IntegrationConfig, token: String?) {
        if let token, !token.isEmpty { Keychain.set(token, for: config.id.uuidString) }
        configs.append(config)
        save()
        sync(config.id)
    }

    /// Notes stay where they are (they become ordinary notes); only the links and the token go.
    func remove(_ id: UUID) {
        configs.removeAll { $0.id == id }
        links = links.filter { $0.value.integration != id }
        Keychain.delete(id.uuidString)
        lastRun[id] = nil
        save()
    }

    private func update(_ id: UUID, _ change: (inout IntegrationConfig) -> Void) {
        guard let i = configs.firstIndex(where: { $0.id == id }) else { return }
        change(&configs[i])
        save()
    }

    func setLink(_ noteID: UUID, _ link: ExternalLink?) {
        if links[noteID] != link { links[noteID] = link; save() }
    }

    // MARK: Sync

    func sync(_ id: UUID) {
        guard let c = config(id), c.kind != .vault, let notes, notes.isLoaded, !notes.importing, !syncing.contains(id) else { return }
        lastRun[id] = Date()
        syncing.insert(id)
        Task { @MainActor in
            defer { syncing.remove(id) }
            do {
                switch c.kind {
                case .github, .gitlab, .dev:
                    let items = try await RepoSources.items(for: c, token: Keychain.get(id.uuidString) ?? "")
                    RepoSources.reconcile(items, config: c, notes: notes, integrations: self)
                case .crutch:
                    try await CrutchSync.run(config: c, notes: notes, integrations: self)
                case .vault:
                    break
                }
                update(id) { $0.lastSync = Date(); $0.lastError = nil }
            } catch {
                update(id) { $0.lastError = error.localizedDescription }
            }
        }
    }

    func confirmPendingDeletes(_ delete: Bool) {
        guard let p = pendingDeletes, let c = config(p.integration) else { pendingDeletes = nil; return }
        pendingDeletes = nil
        Task { @MainActor in
            if delete {
                for item in p.items { try? await CrutchAPI(host: c.host).delete(item.songID) }
            }
            // Either way the notes are no longer tied to those songs. Kept songs come back as notes on the next sync.
            for item in p.items { setLink(item.noteID, nil) }
        }
    }

    // MARK: Launch

    func launch(_ noteID: UUID) {
        guard let l = links[noteID], let c = config(l.integration) else { return }
        if c.kind == .dev {
            #if os(macOS)
            openInVSCode(path: l.target, config: c)
            #endif
            return
        }
        guard let url = URL(string: l.target) else { return }
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #else
        UIApplication.shared.open(url)
        #endif
    }

    #if os(macOS)
    private func openInVSCode(path: String, config: IntegrationConfig) {
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        let root = RepoSources.resolveBookmark(config)
        let scoped = root?.startAccessingSecurityScopedResource() ?? false
        let ws = NSWorkspace.shared
        if let app = ws.urlForApplication(withBundleIdentifier: "com.microsoft.VSCode") {
            ws.open([folder], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
                if scoped { root?.stopAccessingSecurityScopedResource() }
                if error != nil {
                    DispatchQueue.main.async { _ = Self.openVSCodeURL(path) }
                }
            }
        } else {
            if scoped { root?.stopAccessingSecurityScopedResource() }
            if !Self.openVSCodeURL(path) { ws.open(folder) }
        }
    }

    @discardableResult
    private static func openVSCodeURL(_ path: String) -> Bool {
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path
        guard let url = URL(string: "vscode://file\(encoded)/") else { return false }
        return NSWorkspace.shared.open(url)
    }
    #endif
}
