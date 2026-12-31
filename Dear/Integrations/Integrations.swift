import SwiftUI
import Observation
import OSLog
#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum IntegrationKind: String, Codable, CaseIterable, Identifiable {
    case github, gitlab, readwise, dev, songs, lightr, inspiration, prompts, recipes, skills, accounts, raindrop, calendar, house, countdown, topten, gifts, kanban, mindmap, vault, wordpress

    var id: String { rawValue }
    var title: String {
        switch self {
        case .github: "GitHub"
        case .gitlab: "GitLab"
        case .readwise: "Readwise"
        case .dev: "Dev Folder"
        case .songs: "Songs"
        case .lightr: "Lightr"
        case .inspiration: "Inspiration"
        case .prompts: "Prompts"
        case .recipes: "Recipes"
        case .skills: "Skills"
        case .accounts: "Accounts"
        case .raindrop: "Raindrop"
        case .calendar: "Calendar"
        case .house: "House"
        case .countdown: "Countdown"
        case .topten: "Top 10"
        case .gifts: "Wish List"
        case .kanban: "Kanban"
        case .mindmap: "Mind Map"
        case .vault: "Vault"
        case .wordpress: "WordPress"
        }
    }
    /// Canonical Lucide icon ID (shared with `shared/folder-icons.json` and Dear Web).
    var icon: String {
        switch self {
        case .github: "code"
        case .gitlab: "git-branch"
        case .readwise: ReadwiseModel.icon
        case .dev: "laptop"
        case .songs: "music"
        case .lightr: "flame"
        case .inspiration: "globe"
        case .prompts: "message-square"
        case .recipes: "utensils"
        case .skills: "file-text"
        case .accounts: "briefcase"
        case .raindrop: "bookmark"
        case .calendar: "calendar"
        case .house: "home"
        case .countdown: "calendar"
        case .topten: "star"
        case .gifts: "fa-gift"
        case .kanban: "file-text"
        case .mindmap: "lightbulb"
        case .vault: "fa-key"
        case .wordpress: "fa-rss"
        }
    }
    var summary: String {
        switch self {
        case .github: "Each repository you choose. The list shows the repo, and selecting it opens the README and files."
        case .gitlab: "Each project you choose. The list matches GitLab, and selecting one opens the README and files."
        case .readwise: "A note for each book, article, or podcast in Readwise, with its author, source, tags, and every highlight. Dear rewrites the highlights on each sync and keeps what you write under My notes."
        case .dev: "A project for every folder in your dev directory. Selecting one opens its files, and edits are saved in the folder."
        case .songs: "A lyrics editor with an iPhone stage view. Page breaks, pink and green cues, and chord pills land where you place them."
        case .lightr: "A lighter-wrap studio: collage, 3D preview, background removal, and a Letter print sheet."
        case .inspiration: "A plus adds a bubble. Click it to name it or fill it with a photo, then drag it. Click the globe to save its place."
        case .prompts: "A note for each project prompt. Write the instructions, pick the eleven menus, and Copy the compiled prompt. Optimize rewrites the instructions with a connected AI provider. Launch runs on the Mac."
        case .recipes: "A photo card for each recipe. Opening one shows its note: the photo, times and stars, ingredients, and instructions. Import from Paprika on the board reads a Paprika export (.paprikarecipes), and importing it again updates changed recipes instead of adding copies. A recipe without a photo gets a matching picture when one can be found."
        case .skills: "A list of skills. Opening one shows SKILL.md and the files in scripts, references, and assets. Install a skill from a URL or start one from the template. A Mac also keeps the files in ~/.agents/skills."
        case .accounts: "One tile for each monthly bill: the provider, account number, sign-in link, autopay, last payment, and a twelve-month line."
        case .raindrop: "Your Raindrop.io bookmarks from a Test token. Each collection is a folder and each bookmark a note with its link, excerpt, tags, note, and highlights. Edits, moves, and deletes sync both ways, and a deleted bookmark goes to Raindrop’s Trash."
        case .calendar: "Today and tomorrow’s events from Apple Calendar. Click an event to create or open its meeting note in your Meetings folder, optionally filled from a Prompts template."
        case .house: "A small tile for each chore, with a countdown badge in the corner. Two wheels set how often and save on their own, and Reset records that you did it today. An empty folder starts with everyday upkeep, from an oil change to an air filter every 3 months."
        case .countdown: "A full-width box for each event, with a large name and icon and the days, weeks, or months until it. Sooner events sit at the top. A plus box adds one, and Hide past events starts off."
        case .topten: "A tile for each ranked list, numbered 1 to 10. Click a slot to type in it, and it saves when you leave it. A plus adds a list for any topic, and an empty folder starts with nine lists from Comedies to Live Performances."
        case .gifts: "Lists of things you want and gifts you plan to give. Paste a product link to add it with its photo, price, and stock, or add a photo yourself by pasting, dropping, or choosing one. Mark each item Wanted, Purchased, or Received, and sort by priority or price. Item notes stay out of All Notes, Spotlight, and Siri."
        case .kanban: "A board of lanes and cards. You name the board, and that name is what shows under Integrations. A new board starts with one lane."
        case .mindmap: "A mind map with your map name at the center and branches around it, each top-level branch in its own color. You name the map, and that name shows under Integrations. Keep more maps as tabs above the canvas. Fold a branch to hide it behind a count, and zoom, pan, or fit the map to the window."
        case .vault: "Passwords, PINs, keys, tokens, and card or account numbers found in your notes on this device. Values stay masked until you unlock it with Touch ID, Face ID, or your device password."
        case .wordpress: "Publish a note to your self-hosted WordPress site as a draft post in block editor format. You sign in with an Application Password, which stays in this Mac’s Keychain. Images are left out for now."
        }
    }
    /// Empty for an integration that reads every note instead of owning a folder.
    var defaultFolder: String {
        switch self {
        case .github: "GitHub"
        case .gitlab: "GitLab"
        case .readwise: ReadwiseModel.folder
        case .dev: "Dev"
        case .songs: "Songs"
        case .lightr: "Lightr"
        case .inspiration: "Inspiration"
        case .prompts: "Prompts"
        case .recipes: "Recipes"
        case .skills: "Skills"
        case .accounts: "Accounts"
        case .raindrop: "Raindrop"
        case .calendar: "Meetings"
        case .house: "House"
        case .countdown: "Countdown"
        case .topten: "Top 10"
        case .gifts: "Gifts"
        case .kanban: "Board"
        case .mindmap: "Mind Map"
        case .vault: ""
        case .wordpress: ""
        }
    }
    var launchHelp: String {
        switch self {
        case .github: "Open on GitHub"
        case .gitlab: "Open on GitLab"
        case .readwise: "Open in Readwise"
        case .dev: "Open in VS Code"
        case .songs: "Open song"
        case .lightr: "Open wrap"
        case .inspiration: "Open globe"
        case .prompts: "Open prompt"
        case .recipes: "Open recipe"
        case .skills: "Open Skills Folder"
        case .accounts: "Open sign-in page"
        case .raindrop: "Open bookmark"
        case .calendar: "Open calendar event"
        case .house: "Mark the chore done"
        case .countdown: "Open countdown"
        case .topten: "Open the list"
        case .gifts: "Open item"
        case .kanban: "Open board"
        case .mindmap: "Open map"
        case .vault: "Open the note"
        case .wordpress: "Open in WordPress"
        }
    }
    /// One line for the marketplace, the same text as `shared/integrations.json` and the web marketplace.
    var tagline: String {
        switch self {
        case .kanban: "Named boards of lanes and cards that sync on every device."
        case .mindmap: "Mind maps of branches you fold, zoom, and pan, synced on every device."
        case .house: "A small tile for each chore, with a countdown and wheels for how often."
        case .countdown: "A full-width box for each event, with days, weeks, or months until it."
        case .topten: "A tile for each ranked list, with slots 1 to 10 you edit in place."
        case .gifts: "A wish list for anything you want from any store, plus the gifts you plan to give."
        case .accounts: "A tile for each monthly bill, with the last twelve months drawn on it."
        case .github: "A note for each repository you choose, from a personal access token."
        case .gitlab: "A note for each project on gitlab.com or your own server."
        case .readwise: "A note for each book, article, or podcast you highlight in Readwise."
        case .songs: "Write lyrics, page them for an iPhone, and drop chord pills on the screen."
        case .lightr: "Design a lighter wrap, preview it in 3D, and print a Letter sheet."
        case .inspiration: "Add a bubble, name it or fill it with a photo, and drag it on the globe."
        case .prompts: "Project prompts with Repo, Persona, UI, and the other menus, compiled and copied on every device."
        case .recipes: "A photo card for each recipe, with a Paprika importer to bring them all over."
        case .raindrop: "Your Raindrop.io bookmarks as notes, synced both ways."
        case .skills: "Agent skills with SKILL.md, scripts, references, and assets. Install from a URL or start from the template."
        case .calendar: "Today and tomorrow's Apple Calendar events, one click from a meeting note."
        case .vault: "Finds passwords and keys in your notes and keeps them masked."
        case .wordpress: "Publish notes to your self-hosted WordPress site as draft posts."
        case .dev: "A note for each project in a folder on your Mac."
        }
    }
    /// Where it can be added, in the marketplace's order.
    var platforms: [String] {
        switch self {
        case .kanban, .mindmap, .house, .countdown, .gifts, .accounts, .topten, .github, .gitlab, .readwise, .songs, .lightr, .inspiration, .prompts, .recipes, .skills, .raindrop: ["Mac", "iPhone", "Web"]
        case .calendar, .vault: ["Mac", "iPhone"]
        case .dev, .wordpress: ["Mac"]
        }
    }
    /// The marketplace order, shared with the web.
    static let marketplaceOrder: [IntegrationKind] = [.kanban, .mindmap, .house, .countdown, .gifts, .accounts, .topten, .github, .gitlab, .readwise, .songs, .lightr, .inspiration, .prompts, .recipes, .raindrop, .skills, .calendar, .vault, .wordpress, .dev]
    var isAvailable: Bool {
        #if os(macOS)
        true
        #else
        self != .dev && self != .wordpress
        #endif
    }
    var allowsMultiple: Bool { self != .songs && self != .lightr && self != .inspiration && self != .prompts && self != .recipes && self != .skills && self != .accounts && self != .raindrop && self != .calendar && self != .house && self != .countdown && self != .topten && self != .gifts && self != .vault && self != .readwise && self != .mindmap }
    var usesToken: Bool { self == .github || self == .gitlab }
    /// GitHub and GitLab let you pick which repositories get notes.
    var isRepoHost: Bool { usesToken }
}

/// How an integration folder's notes are ordered.
enum IntegrationSort: String, Codable, CaseIterable, Identifiable {
    case lastUpdated, modified, created, title
    var id: String { rawValue }
    var title: String {
        switch self {
        case .lastUpdated: "Last Updated"
        case .modified: "Date Modified"
        case .created: "Date Created"
        case .title: "Title"
        }
    }
}

/// Which repositories a GitHub or GitLab integration offers.
enum RepoOwnership: String, Codable, CaseIterable, Identifiable {
    case all, personal, team
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "All"
        case .personal: "Personal"
        case .team: "Team and group"
        }
    }
}

struct IntegrationConfig: Codable, Identifiable, Hashable {
    var id = UUID()
    var kind: IntegrationKind
    var name: String
    /// Notes folder this integration owns.
    var folder: String
    /// GitLab server.
    var host = ""
    /// Signed-in user name (GitHub, GitLab).
    var account = ""
    var includeForks = true
    var includeArchived = true
    var ownership = RepoOwnership.all
    /// New repositories get a note automatically. Off: only the ones you choose.
    var autoInclude = true
    /// Every repository seen so far, and the ones chosen to have notes.
    var known: Set<String> = []
    var selected: Set<String> = []
    var sort = IntegrationSort.lastUpdated
    /// nil: titles A to Z, dates in the order set in Settings.
    var ascending: Bool?
    /// Dev: security-scoped bookmark to the chosen folder, and its path for display.
    var bookmark: Data?
    var path = ""
    /// WordPress: the site's https:// address and the user publishing. The application password is in the Keychain only.
    var site = ""
    var username = ""
    /// Calendar: optional Prompts note used as the meeting note template.
    var calendarTemplateID: UUID?
    var lastError: String?

    /// The name shown in the sidebar. A wish list saved before the rename still reads Wish List; its folder stays Gifts.
    var displayName: String { kind == .gifts ? Gifts.displayName(name) : name }

    init(kind: IntegrationKind, name: String, folder: String) {
        self.kind = kind
        self.name = name
        self.folder = folder
    }

    // Settings saved by older versions lack the newer fields; fill in defaults instead of failing.
    enum CodingKeys: String, CodingKey {
        case id, kind, name, folder, host, account, includeForks, includeArchived, ownership, autoInclude, known, selected
        case sort, ascending, bookmark, path, site, username, calendarTemplateID, lastError
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        kind = try c.decode(IntegrationKind.self, forKey: .kind)
        name = try c.decode(String.self, forKey: .name)
        folder = try c.decode(String.self, forKey: .folder)
        host = try c.decodeIfPresent(String.self, forKey: .host) ?? ""
        account = try c.decodeIfPresent(String.self, forKey: .account) ?? ""
        includeForks = try c.decodeIfPresent(Bool.self, forKey: .includeForks) ?? true
        includeArchived = try c.decodeIfPresent(Bool.self, forKey: .includeArchived) ?? true
        ownership = (try? c.decodeIfPresent(RepoOwnership.self, forKey: .ownership)) ?? .all
        autoInclude = try c.decodeIfPresent(Bool.self, forKey: .autoInclude) ?? true
        known = try c.decodeIfPresent(Set<String>.self, forKey: .known) ?? []
        selected = try c.decodeIfPresent(Set<String>.self, forKey: .selected) ?? []
        sort = (try? c.decodeIfPresent(IntegrationSort.self, forKey: .sort)) ?? .lastUpdated
        ascending = try c.decodeIfPresent(Bool.self, forKey: .ascending)
        bookmark = try c.decodeIfPresent(Data.self, forKey: .bookmark)
        path = try c.decodeIfPresent(String.self, forKey: .path) ?? ""
        site = try c.decodeIfPresent(String.self, forKey: .site) ?? ""
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? ""
        calendarTemplateID = try c.decodeIfPresent(UUID.self, forKey: .calendarTemplateID)
        lastError = try c.decodeIfPresent(String.self, forKey: .lastError)
    }
}

/// Ties a note to the thing it represents (a repo, a folder, a song).
struct ExternalLink: Codable, Hashable {
    var integration: UUID
    var externalID: String
    /// Web URL, or a local folder path for Dev.
    var target: String
    /// Bookmarks: hash of the bookmark both sides agreed on at the last sync.
    var baseHash: String?
    /// When the repo, folder or song was created and last changed (for sorting).
    var created: Date?
    var updated: Date?
    /// The sync moved this note to the Trash (repository unchosen or filtered out), so it may bring it back.
    /// A note the user trashed stays there.
    var hidden: Bool?
    /// GitHub list fields, saved with the link so the repo card survives relaunch.
    var fullName: String?
    var detail: String?
    var language: String?
    var stars: Int?
    var forks: Int?
    /// "public", "private", or "internal".
    var visibility: String?
    var homepage: String?
    /// GitLab project list. Absent for other links.
    var namespace: String?
    var role: String?
    var issues: Int?
    var mergeRequests: Int?
    var pipeline: String?
    /// WordPress post: `modified_gmt` from the last push.
    var modifiedGMT: String?
}

/// A note published to a WordPress site, for the site's panel.
struct PublishedPost: Identifiable {
    let noteID: UUID
    let link: ExternalLink
    var id: String { IntegrationStore.postKey(noteID, site: link.integration) }
}

/// Bookmarks a sync wanted to delete from Chrome; held until the user confirms.
struct PendingDeletes: Identifiable {
    let id = UUID()
    let integration: UUID
    let items: [(noteID: UUID, externalID: String, title: String)]
}

struct IntegrationError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// Decodes what it can: one unreadable entry (say, an integration type that no longer exists) doesn't lose the rest.
private struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}

@MainActor
@Observable
final class IntegrationStore {
    private(set) var configs: [IntegrationConfig] = []
    private(set) var links: [UUID: ExternalLink] = [:]
    /// WordPress posts made from notes, by `postKey`. Kept apart from `links`, so a published note keeps its title
    /// field, its folder, and any integration it already belongs to.
    private(set) var posts: [String: ExternalLink] = [:]
    private(set) var syncing: Set<UUID> = []
    /// Everything the last fetch returned, for choosing repositories.
    private(set) var items: [UUID: [RemoteItem]] = [:]
    var pendingDeletes: PendingDeletes?
    /// A Skills integration whose folder the sandbox could not read. The sidebar asks the user to choose it.
    var skillsGrant: UUID?
    /// True while Skills is the open sidebar item. Disk sync runs then, and once more when leaving so edits reach the files.
    var skillsPaneOpen = false
    @ObservationIgnored private var askedSkillsAccess: Set<UUID> = []

    @ObservationIgnored private weak var notes: NoteStore?
    @ObservationIgnored private weak var settings: AppSettings?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastRun: [UUID: Date] = [:]
    @ObservationIgnored private var saveScheduled = false
    /// True while a sync moves notes itself, so the trash hook doesn't read it as the user removing a repo.
    @ObservationIgnored private var quiet = false

    private static var fileURL: URL { NoteStore.supportDir.appendingPathComponent("integrations.json") }

    private struct Persisted: Encodable {
        var configs: [IntegrationConfig]
        var links: [String: ExternalLink]
        var posts: [String: ExternalLink]
    }
    private struct Loaded: Decodable {
        var configs: [Lossy<IntegrationConfig>]?
        var links: [String: ExternalLink]?
        var posts: [String: ExternalLink]?
    }

    /// The kind saved by the Lyrics integration, which Songs replaced. It no longer decodes as an `IntegrationKind`.
    private static let retiredLyricsKind = "crutch"
    /// The kind saved by the Chrome Bookmarks integration, which Raindrop replaced. Notes are never trashed.
    private static let retiredBookmarksKind = "bookmarks"
    private struct SavedKind: Decodable {
        var id: UUID
        var kind: String
        var folder: String
    }
    private struct SavedKinds: Decodable {
        var configs: [Lossy<SavedKind>]?
        var links: [String: ExternalLink]?
    }

    // MARK: Lifecycle

    func start(notes: NoteStore, settings: AppSettings? = nil) {
        guard self.notes == nil else { return }
        self.notes = notes
        self.settings = settings
        var retiredFolders: [String] = []
        var retiredLinks: [UUID] = []
        var retiredBookmarkFolders: [String] = []
        if let d = try? Data(contentsOf: Self.fileURL), let p = try? JSONDecoder().decode(Loaded.self, from: d) {
            configs = (p.configs ?? []).compactMap(\.value)
            let ids = Set(configs.map(\.id))
            links = Dictionary(uniqueKeysWithValues: (p.links ?? [:]).compactMap { k, v in
                UUID(uuidString: k).flatMap { ids.contains(v.integration) ? ($0, v) : nil }
            })
            posts = (p.posts ?? [:]).filter { ids.contains($0.value.integration) }
            if let saved = try? JSONDecoder().decode(SavedKinds.self, from: d) {
                let retired = (saved.configs ?? []).compactMap(\.value).filter { $0.kind == Self.retiredLyricsKind }
                let retiredIDs = Set(retired.map(\.id))
                retiredFolders = retired.map(\.folder).filter { !$0.isEmpty }
                retiredLinks = (saved.links ?? [:]).compactMap { k, v in retiredIDs.contains(v.integration) ? UUID(uuidString: k) : nil }
                let retiredBookmarks = (saved.configs ?? []).compactMap(\.value).filter { $0.kind == Self.retiredBookmarksKind }
                retiredBookmarkFolders = retiredBookmarks.map(\.folder).filter { !$0.isEmpty }
            }
        }
        if let settings {
            settings.setLocalIntegrationFolders(configs.map(\.folder))
            for c in configs where !c.folder.isEmpty && settings.folderIcons[c.folder] == nil {
                settings.setFolderIcon(c.kind.icon, for: c.folder)
            }
        }
        // Reading each token once moves any saved by an older version to this-device-only storage.
        for c in configs where c.kind.usesToken { _ = Keychain.get(c.id.uuidString) }
        notes.onTrash = { [weak self] id in self?.noteTrashed(id) }
        notes.onRestore = { [weak self] id in self?.noteRestored(id) }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        Task { @MainActor [weak self, retiredFolders, retiredLinks, retiredBookmarkFolders] in
            // First pass once the notes are loaded.
            while notes.isLoaded == false { try? await Task.sleep(for: .milliseconds(300)) }
            self?.retireLyrics(folders: retiredFolders, links: retiredLinks)
            self?.retireChromeBookmarks(folders: retiredBookmarkFolders)
            self?.adoptSongs()
            self?.mergeMindMaps()
            self?.tick()
        }
    }

    /// Dev every 5 minutes, repositories every 30, Raindrop every minute.
    private func tick() {
        adoptPrompts()
        adoptRecipes()
        adoptCountdown()
        adoptRaindrop()
        mergeMindMaps()
        for c in configs {
            if c.kind == .accounts || c.kind == .calendar || c.kind == .house || c.kind == .countdown || c.kind == .topten || c.kind == .gifts || c.kind == .kanban || c.kind == .mindmap || c.kind == .songs || c.kind == .lightr || c.kind == .inspiration || c.kind == .prompts || c.kind == .recipes || c.kind == .vault || c.kind == .wordpress { continue }
            if c.kind == .skills && !skillsPaneOpen { continue }
            let every: TimeInterval = switch c.kind {
            case .dev: 5 * 60
            case .github, .gitlab: 30 * 60
            case .readwise: ReadwiseModel.syncEvery
            case .skills: skillsPaneOpen ? 15 : 24 * 60 * 60
            case .accounts, .calendar, .house, .countdown, .topten, .gifts, .kanban, .mindmap, .songs, .lightr, .inspiration, .prompts, .recipes, .vault, .wordpress: 24 * 60 * 60
            case .raindrop: Raindrop.pollInterval - 5
            }
            if let last = lastRun[c.id], Date().timeIntervalSince(last) < every { continue }
            if c.kind == .readwise && !Readwise.isDue() { continue }
            sync(c.id)
        }
    }

    /// Serial queue: writes land in order, so an older copy never replaces a newer one.
    private static let io = DispatchQueue(label: "com.levensailor.dear.integrations", qos: .utility)

    private func save() {
        guard !saveScheduled else { return }
        saveScheduled = true
        Task { @MainActor [weak self] in
            guard let self, self.saveScheduled else { return }   // flush may have written already
            self.write()
        }
    }

    /// The file holds a link for every repository, so it is encoded and written off the main thread.
    private func write() {
        saveScheduled = false
        let p = Persisted(configs: configs, links: Dictionary(uniqueKeysWithValues: links.map { ($0.key.uuidString, $0.value) }), posts: posts)
        let url = Self.fileURL
        Self.io.async {
            guard let d = try? JSONEncoder().encode(p) else { return }
            try? d.write(to: url, options: .atomic)
            NoteStore.protect(url)
        }
    }

    /// Waits for unsaved changes to reach the disk, for when the app goes inactive or quits.
    func flush() {
        if saveScheduled { write() }
        Self.io.sync {}
    }

    // MARK: Queries

    func config(_ id: UUID) -> IntegrationConfig? { configs.first { $0.id == id } }

    /// Folders owned by integrations; the sidebar lists them under Integrations instead of Folders.
    var ownedFolders: Set<String> { Set(configs.map(\.folder).filter { !$0.isEmpty }) }

    func launchKind(for noteID: UUID) -> IntegrationKind? {
        if let note = notes?.note(noteID), Raindrop.owns(folder: note.folder), !BookmarkSync.isMarker(note),
           Raindrop.launchURL(body: notes?.currentBody(noteID) ?? "") != nil {
            return .raindrop
        }
        guard let l = links[noteID], let c = config(l.integration) else { return nil }
        #if os(iOS)
        if c.kind == .dev { return nil }
        #endif
        return c.kind
    }

    /// The repo integration a note belongs to, for "Remove from GitHub".
    func repoIntegration(for noteID: UUID) -> IntegrationConfig? {
        guard let l = links[noteID], let c = config(l.integration), c.kind.isRepoHost else { return nil }
        return c
    }

    func isAdded(_ kind: IntegrationKind) -> Bool { configs.contains { $0.kind == kind } }

    func uniqueFolder(_ base: String) -> String {
        let taken = ownedFolders
        var name = base, n = 2
        while taken.contains(name) { name = "\(base) \(n)"; n += 1 }
        return name
    }

    /// A board name that does not already belong to a folder or another integration.
    func uniqueBoardFolder(_ base: String) -> String {
        let taken = ownedFolders.union(notes?.folders ?? [])
        var name = base, n = 2
        while taken.contains(name) { name = "\(base) \(n)"; n += 1 }
        return name
    }

    // MARK: Changes

    func add(_ config: IntegrationConfig, token: String?, items fetched: [RemoteItem]? = nil) {
        if config.kind == .raindrop {
            if let token, !token.isEmpty { RaindropTokenSync.save(token, integrations: self) }
        } else if config.kind == .wordpress {
            if let token, !token.isEmpty { WordPress.setPassword(token, for: config.id) }
        } else if let token, !token.isEmpty, config.kind == .readwise {
            Keychain.set(token, for: Readwise.tokenAccount)
            HostTokenSync.markSaved(kind: .readwise, host: "")
        } else if let token, !token.isEmpty {
            Keychain.set(token, for: config.id.uuidString)
            if config.kind.usesToken {
                let host = config.kind == .gitlab ? RepoSources.normalizedHost(config.host) : "https://github.com"
                Keychain.set(token, for: config.kind == .github ? HostTokenSync.githubAccount : HostTokenSync.gitlabAccount(host))
                HostTokenSync.markSaved(kind: config.kind, host: host)
            }
        }
        if config.kind.isRepoHost {
            RepoSelectionSync.forget(config.folder)
            RepoSelectionSync.recordChange(from: IntegrationConfig(kind: config.kind, name: config.name, folder: config.folder), to: config)
        }
        configs.append(config)
        if !config.folder.isEmpty { settings?.setFolderIcon(config.kind.icon, for: config.folder) }
        if let fetched { items[config.id] = fetched }
        publishFolders()
        save()
        if config.kind == .accounts { seedAccounts(config) }
        else if config.kind == .house { seedHouse(config) }
        else if config.kind == .topten { seedTopTen(config) }
        else if config.kind == .gifts { seedGifts(config) }
        else if config.kind == .songs || config.kind == .lightr || config.kind == .prompts || config.kind == .recipes || config.kind == .countdown || config.kind == .vault || config.kind == .wordpress || config.kind == .calendar { }
        else if config.kind == .inspiration { seedInspiration(config) }
        else if config.kind == .kanban { seedKanban(config) }
        else if config.kind == .mindmap { seedMindMap(config) }
        else { sync(config.id) }
        if config.kind.usesToken || config.kind == .readwise { Task { await HostTokenSync.refresh(self) } }
    }

    /// The first time Accounts is added to an empty folder, start with the five common bills.
    private func seedAccounts(_ config: IntegrationConfig) {
        guard let notes else { return }
        let folder = config.folder
        let occupied = notes.notes.contains { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }
        if occupied { return }
        for title in Accounts.starterTitles {
            notes.createNamed(in: folder, body: Accounts.body(title: title), name: title)
        }
    }

    /// One globe note holds the Inspiration board, including resized media as data URLs.
    private func seedInspiration(_ config: IntegrationConfig) {
        guard let notes else { return }
        let folder = config.folder
        let occupied = notes.notes.contains { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }
        if occupied { return }
        notes.createNamed(in: folder, body: Inspiration.emptyBody, name: "Inspiration")
    }

    /// `_gifts.md` with My wish list, under the id every device derives for the folder, so two devices never make two.
    private func seedGifts(_ config: IntegrationConfig) {
        guard let notes else { return }
        let folder = config.folder
        let id = Gifts.configID(folder: folder)
        if notes.note(id) != nil { return }
        let occupied = notes.notes.contains { !$0.isTrashed && $0.folder == folder && Gifts.isConfig(path: $0.path, body: notes.currentBody($0.id)) }
        if occupied { return }
        notes.createNamed(in: folder, body: Gifts.configBody(Gifts.freshConfig()), name: Gifts.configFileBase, id: id)
    }

    /// A new board is one note holding a single To do lane, shared by every signed-in device. Cards are their own records.
    private func seedKanban(_ config: IntegrationConfig) {
        guard let notes else { return }
        let folder = config.folder
        let occupied = notes.notes.contains { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }
        if occupied { return }
        notes.createNamed(in: folder, body: Kanban.body(Kanban.fresh(name: config.name)), name: config.name, id: Kanban.noteID(folder: folder))
    }

    /// A new map is one note holding its name, with the starter branches as node records every device shares.
    private func seedMindMap(_ config: IntegrationConfig) {
        guard let notes else { return }
        let folder = config.folder
        let occupied = notes.notes.contains { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }
        if occupied { return }
        let id = MindMap.noteID(folder: folder)
        guard notes.createNamed(in: folder, body: MindMap.body(MindMap.fresh(name: config.name)), name: MindMap.defaultMapName, id: id) != nil else { return }
        notes.mindmap.seed(board: id)
    }

    private static let mindmapLog = Logger(subsystem: "com.levensailor.dear", category: "mindmap")

    /// Folds multiple Mind Map integrations into one primary integration's tabs.
    /// Idempotent and safe when two devices migrate concurrently or one device empties a folder remotely.
    private func mergeMindMaps() {
        guard let notes, notes.isLoaded else { return }
        let configFolders = configs
            .filter { $0.kind == .mindmap }
            .map { MindMap.topFolder($0.folder) }
            .filter { !$0.isEmpty }
        let maps: [MindMap.MergeMap] = notes.notes.compactMap { note in
            guard note.holdsBoard else { return nil }
            let body = notes.currentBody(note.id)
            guard notes.mindmap.isMap(note, body: body), let doc = MindMap.parse(body) else { return nil }
            return MindMap.MergeMap(
                id: note.id.uuidString,
                folder: note.isTrashed ? Note.trashFolder : MindMap.topFolder(note.folder),
                rank: doc.rank,
                home: doc.home,
                trashed: note.isTrashed,
                modified: note.modified.timeIntervalSince1970 * 1000
            )
        }
        var primaryIDs: [String: String] = [:]
        for f in configFolders { primaryIDs[f] = MindMap.noteID(folder: f).uuidString }
        for m in maps {
            let f = m.trashed ? MindMap.topFolder(m.home) : MindMap.topFolder(m.folder)
            if !f.isEmpty, f != Note.trashFolder, primaryIDs[f] == nil {
                primaryIDs[f] = MindMap.noteID(folder: f).uuidString
            }
        }
        guard let plan = MindMap.mergePlan(folders: configFolders, maps: maps, folderPrimaryIDs: primaryIDs) else { return }

        var movedCount = 0
        for move in plan.moves {
            guard let id = UUID(uuidString: move.id), notes.note(id) != nil else { continue }
            if let updated = MindMap.reranked(notes.currentBody(id), rank: move.rank) {
                notes.replaceBody(id, with: updated)
            }
            notes.moveNote(id, toFolder: move.toFolder)
            movedCount += 1
        }

        var rehomedCount = 0
        for rehome in plan.rehomes {
            guard let id = UUID(uuidString: rehome.id), notes.note(id) != nil else { continue }
            if let updated = MindMap.closed(notes.currentBody(id), home: rehome.home) {
                notes.replaceBody(id, with: updated)
                rehomedCount += 1
            }
        }

        // Preserve selected tab if primary had none remembered.
        let primaryTabKey = "dear.mindmap.tab.\(plan.primary)"
        if UserDefaults.standard.string(forKey: primaryTabKey) == nil {
            for folder in plan.removeFolders {
                if let saved = UserDefaults.standard.string(forKey: "dear.mindmap.tab.\(folder)"), !saved.isEmpty {
                    UserDefaults.standard.set(saved, forKey: primaryTabKey)
                    break
                }
            }
        }

        let removedSet = Set(plan.removeFolders)
        let beforeCount = configs.count
        configs.removeAll { c in
            guard c.kind == .mindmap else { return false }
            let top = MindMap.topFolder(c.folder)
            guard removedSet.contains(top) else { return false }
            // Only remove the integration entry once no non-trashed map notes remain in its folder.
            return !notes.notes.contains { note in
                !note.isTrashed && (note.folder == top || note.folder.hasPrefix(top + "/"))
                    && notes.mindmap.isMap(note, body: notes.currentBody(note.id))
            }
        }
        let removedCount = beforeCount - configs.count
        if removedCount > 0 {
            for folder in plan.removeFolders {
                let empty = !notes.notes.contains { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }
                if empty { settings?.retireIntegrationFolder(folder) }
            }
            publishFolders()
            save()
        }

        if movedCount > 0 || rehomedCount > 0 || removedCount > 0 {
            Self.mindmapLog.info("Merged mind map integrations: moved \(movedCount, privacy: .public) maps, rehomed \(rehomedCount, privacy: .public) trashed maps, removed \(removedCount, privacy: .public) entries")
        }
    }

    /// Chrome Bookmarks, retired for Raindrop, leaves every existing note in `Bookmarks/...` untouched as an ordinary
    /// note with no sync. The folder leaves Integrations, and iCloud links are left alone so older clients never trash notes.
    private func retireChromeBookmarks(folders: [String]) {
        guard !folders.isEmpty else { return }
        for folder in folders { settings?.retireIntegrationFolder(folder) }
        publishFolders()
        save()
    }

    private static func syncNotes(_ notes: NoteStore, keeping wanted: (Note) -> Bool = { _ in true }) -> [Raindrop.SyncNote] {
        notes.notes.filter(wanted).map {
            Raindrop.SyncNote(id: $0.id, path: $0.path, body: notes.currentBody($0.id),
                              modified: $0.modified.timeIntervalSince1970 * 1000, trashed: $0.isTrashed, editing: notes.isEditing($0.id))
        }
    }

    /// The window asks after every save, so only the old Bookmarks folder is read.
    var legacyBookmarkCount: Int {
        guard let notes else { return 0 }
        let old = Self.syncNotes(notes, keeping: { $0.folder == "Bookmarks" || $0.folder.hasPrefix("Bookmarks/") })
        return BookmarkMigration.legacyNotes(from: old).count
    }

    var showRetiredBookmarksNotice: Bool {
        !configs.contains(where: { $0.kind == .raindrop })
            && !UserDefaults.standard.bool(forKey: BookmarkMigration.noticeDismissedKey)
            && legacyBookmarkCount > 0
    }

    func dismissRetiredBookmarksNotice() {
        UserDefaults.standard.set(true, forKey: BookmarkMigration.noticeDismissedKey)
    }

    var showImportBookmarksOffer: Bool {
        configs.contains(where: { $0.kind == .raindrop })
            && !RaindropTokenSync.token.isEmpty
            && !UserDefaults.standard.bool(forKey: BookmarkMigration.migrationDoneKey)
            && legacyBookmarkCount > 0
    }

    func declineLegacyBookmarksImport() {
        UserDefaults.standard.set(true, forKey: BookmarkMigration.migrationDoneKey)
        UserDefaults.standard.set(true, forKey: BookmarkMigration.noticeDismissedKey)
    }

    func importLegacyBookmarksToRaindrop() async throws -> BookmarkMigration.Result {
        guard let notes, let raindrop = configs.first(where: { $0.kind == .raindrop }) else {
            return BookmarkMigration.Result(imported: 0, skipped: 0, collectionsCreated: 0)
        }
        let token = RaindropTokenSync.token
        guard !token.isEmpty else { throw IntegrationError("Add your Raindrop Test token first.") }
        let library = RaindropSync.Library(notes: notes, root: raindrop.folder)
        let result = try await BookmarkMigration.run(client: Raindrop.Client(token: token), host: library, notes: Self.syncNotes(notes), legacyRoot: "Bookmarks", raindropRoot: raindrop.folder)
        UserDefaults.standard.set(true, forKey: BookmarkMigration.migrationDoneKey)
        UserDefaults.standard.set(true, forKey: BookmarkMigration.noticeDismissedKey)
        lastRun[raindrop.id] = nil
        sync(raindrop.id)
        return result
    }

    /// Lyrics, retired for Songs, mirrored a lyrics site into a folder. Those copies go to the Trash, the folder leaves
    /// Integrations, and the iCloud links go. Nothing is sent to the lyrics site.
    private func retireLyrics(folders: [String], links retiredLinks: [UUID]) {
        guard let notes, !folders.isEmpty || !retiredLinks.isEmpty else { return }
        for id in retiredLinks { notes.cloudLinkChanged(id, nil, kind: "") }
        for folder in folders {
            let copies = notes.notes.filter { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }.map(\.id)
            quiet = true
            for id in copies { notes.trash(id) }
            quiet = false
            settings?.retireIntegrationFolder(folder)
        }
        publishFolders()
        save()
    }

    /// Notes already written into a Songs folder become the Songs integration.
    private func adoptSongs() {
        guard !configs.contains(where: { $0.kind == .songs }), let notes else { return }
        let folder = notes.notes.compactMap { note -> String? in
            guard !note.isTrashed, note.body.contains("<!-- dear-song ") else { return nil }
            let top = note.folder.split(separator: "/").first.map(String.init) ?? ""
            return Songs.isRoot(top) ? top : nil
        }.first
        guard let folder else { return }
        var config = IntegrationConfig(kind: .songs, name: "Songs", folder: folder)
        config.id = UUID()
        configs.append(config)
        if !folder.isEmpty { settings?.setFolderIcon(IntegrationKind.songs.icon, for: folder) }
        publishFolders()
        save()
    }

    /// A Prompts folder added on another device becomes the Prompts integration here. One removed here stays retired.
    private func adoptPrompts() {
        guard !configs.contains(where: { $0.kind == .prompts }), let settings else { return }
        guard let folder = settings.publishedIntegrationFolders.first(where: { PromptTemplate.isRoot($0) && !ownedFolders.contains($0) }) else { return }
        var config = IntegrationConfig(kind: .prompts, name: IntegrationKind.prompts.title, folder: folder)
        config.id = UUID()
        configs.append(config)
        if settings.folderIcons[folder] == nil { settings.setFolderIcon(IntegrationKind.prompts.icon, for: folder) }
        publishFolders()
        save()
    }

    /// A Recipes folder added on another device, or by a web import, becomes the Recipes integration here.
    private func adoptRecipes() {
        guard !configs.contains(where: { $0.kind == .recipes }), let settings else { return }
        guard let folder = settings.publishedIntegrationFolders.first(where: { RecipeFormat.isRoot($0) && !ownedFolders.contains($0) }) else { return }
        var config = IntegrationConfig(kind: .recipes, name: IntegrationKind.recipes.title, folder: folder)
        config.id = UUID()
        configs.append(config)
        if settings.folderIcons[folder] == nil { settings.setFolderIcon(IntegrationKind.recipes.icon, for: folder) }
        publishFolders()
        save()
    }

    /// A Countdown folder added on another device becomes the Countdown integration here.
    private func adoptCountdown() {
        guard !configs.contains(where: { $0.kind == .countdown }), let settings else { return }
        guard let folder = settings.publishedIntegrationFolders.first(where: { Countdown.isRoot($0) && !ownedFolders.contains($0) }) else { return }
        var config = IntegrationConfig(kind: .countdown, name: IntegrationKind.countdown.title, folder: folder)
        config.id = UUID()
        configs.append(config)
        if settings.folderIcons[folder] == nil { settings.setFolderIcon(IntegrationKind.countdown.icon, for: folder) }
        publishFolders()
        save()
    }

    /// The Recipes integration's folder, for an import. A Paprika import adds Recipes when it is missing.
    var recipesFolder: String? { configs.first { $0.kind == .recipes }?.folder }

    @discardableResult
    func ensureRecipes() -> String {
        if let folder = recipesFolder { return folder }
        let config = IntegrationConfig(kind: .recipes, name: IntegrationKind.recipes.title, folder: IntegrationKind.recipes.defaultFolder)
        add(config, token: nil)
        return recipesFolder ?? config.folder
    }

    /// A Raindrop folder added on another device becomes the Raindrop integration here once the token has synced.
    private func adoptRaindrop() {
        guard !configs.contains(where: { $0.kind == .raindrop }), !RaindropTokenSync.token.isEmpty, let settings else { return }
        guard let folder = settings.publishedIntegrationFolders.first(where: { Raindrop.isRoot($0) && !ownedFolders.contains($0) }) else { return }
        var config = IntegrationConfig(kind: .raindrop, name: IntegrationKind.raindrop.title, folder: folder)
        config.id = UUID()
        configs.append(config)
        if settings.folderIcons[folder] == nil { settings.setFolderIcon(IntegrationKind.raindrop.icon, for: folder) }
        publishFolders()
        save()
    }

    /// A Raindrop token saved here or arriving from iCloud starts a fresh pass.
    func raindropTokenChanged() {
        for c in configs where c.kind == .raindrop {
            RaindropSync.forget(c.id)
            lastRun[c.id] = nil
            sync(c.id)
        }
    }

    /// The first time House is added to an empty folder, start the catch-up chores from today.
    private func seedHouse(_ config: IntegrationConfig) {
        guard let notes else { return }
        let folder = config.folder
        let occupied = notes.notes.contains { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }
        if occupied { return }
        let done = House.today()
        for seed in House.seeds {
            guard let unit = House.Unit(rawValue: seed.unit) else { continue }
            let chore = House.Chore(room: seed.room, name: seed.name, every: seed.every, unit: unit, done: done)
            notes.createNamed(in: folder, body: House.body(chore), name: seed.name)
        }
    }

    /// Adds the starter lists the folder does not have yet, so adding Top 10 again never makes a second copy.
    private func seedTopTen(_ config: IntegrationConfig) {
        guard let notes else { return }
        let folder = config.folder
        let existing = notes.notes.filter { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }.map(\.title)
        for topic in TopTen.missing(existing: existing) {
            notes.createNamed(in: folder, body: TopTen.body(topic: topic), name: topic)
        }
    }

    /// Notes stay where they are (they become ordinary notes); only the links and the token go.
    func remove(_ id: UUID) {
        if let c = config(id) {
            settings?.retireIntegrationFolder(c.folder)
            if c.kind.isRepoHost { RepoSelectionSync.forget(c.folder) }
            if c.kind == .raindrop { RaindropSync.forget(c.id) }
        }
        configs.removeAll { $0.id == id }
        links = links.filter { $0.value.integration != id }
        posts = posts.filter { $0.value.integration != id }
        items[id] = nil
        Keychain.delete(id.uuidString)
        Keychain.delete(WordPressModel.keychainAccount(id))
        lastRun[id] = nil
        publishFolders()
        save()
    }

    private func publishFolders() {
        settings?.setLocalIntegrationFolders(configs.map(\.folder))
    }

    /// `stamp: false` is for choices that arrived from iCloud with their own times.
    func update(_ id: UUID, stamp: Bool = true, _ change: (inout IntegrationConfig) -> Void) {
        guard let i = configs.firstIndex(where: { $0.id == id }) else { return }
        var c = configs[i]
        change(&c)
        guard c != configs[i] else { return }
        if stamp { RepoSelectionSync.recordChange(from: configs[i], to: c) }
        configs[i] = c
        save()
    }

    /// Options or chosen repositories changed: apply them now.
    func apply(_ config: IntegrationConfig, shared: Bool = false) {
        let before = self.config(config.id)?.selected ?? []
        update(config.id, stamp: !shared) { $0 = config }
        // Repositories checked again bring their notes back from the Trash.
        let rechosen = config.selected.subtracting(before)
        for (id, l) in links where l.integration == config.id && rechosen.contains(l.externalID) {
            var l = l
            l.hidden = true
            setLink(id, l)
        }
        if let notes, let fetched = items[config.id], let c = self.config(config.id) {
            reconcileQuietly(fetched, c, notes)
        }
        lastRun[config.id] = nil
        sync(config.id)
    }

    /// Options and choices made on another device or the web app. Applied like Save in the options sheet.
    func applySharedSelection(_ config: IntegrationConfig) {
        guard let current = self.config(config.id), current != config else { return }
        apply(config, shared: true)
    }

    func setLink(_ noteID: UUID, _ link: ExternalLink?) {
        guard links[noteID] != link else { return }
        links[noteID] = link
        save()
        let cloudKind = link.flatMap { config($0.integration)?.kind.rawValue }
        if let cloudKind, ["github", "gitlab", "dev", "readwise"].contains(cloudKind) {
            notes?.cloudLinkChanged(noteID, link, kind: cloudKind)
        } else if link == nil {
            notes?.cloudLinkChanged(noteID, nil, kind: "")
        }
    }

    // MARK: WordPress

    nonisolated static func postKey(_ noteID: UUID, site: UUID) -> String { "\(noteID.uuidString)/\(site.uuidString)" }

    func post(_ noteID: UUID, site: UUID) -> ExternalLink? { posts[Self.postKey(noteID, site: site)] }

    /// Stays on this device in the integrations file, like `links`. Never in the note or iCloud.
    func setPost(_ noteID: UUID, site: UUID, _ link: ExternalLink?) {
        let key = Self.postKey(noteID, site: site)
        guard posts[key] != link else { return }
        posts[key] = link
        save()
    }

    /// Newest push first.
    func publishedPosts(site: UUID) -> [PublishedPost] {
        posts.compactMap { key, link -> PublishedPost? in
            guard link.integration == site, let noteID = key.split(separator: "/").first.flatMap({ UUID(uuidString: String($0)) }) else { return nil }
            return PublishedPost(noteID: noteID, link: link)
        }
        .sorted { ($0.link.updated ?? .distantPast) > ($1.link.updated ?? .distantPast) }
    }

    func setSort(_ id: UUID, _ sort: IntegrationSort, ascending: Bool?) {
        update(id) { $0.sort = sort; $0.ascending = ascending }
    }

    /// "Remove from GitHub": the note goes to the Trash and the repository is no longer chosen.
    func removeFromIntegration(_ noteID: UUID) { notes?.trash(noteID) }

    /// Raindrop notes carry their link in the note, so the hooks find the integration by folder or stamp.
    private func raindropConfig(for id: UUID) -> IntegrationConfig? {
        guard !RaindropSync.applying, let notes, let note = notes.note(id), RaindropSync.owns(note, body: notes.currentBody(id)) else { return nil }
        return configs.first { $0.kind == .raindrop }
    }

    private func noteTrashed(_ id: UUID) {
        if !quiet, let c = raindropConfig(for: id) {
            sync(c.id)
            return
        }
        guard !quiet, let l = links[id], let c = config(l.integration) else { return }
        if c.kind == .skills {
            #if os(macOS)
            SkillsSync.remove(l.externalID, config: c)
            #endif
            return
        }
        guard c.kind.isRepoHost else { return }
        update(c.id) { $0.selected.remove(l.externalID) }
    }

    /// Restoring a removed repository's note chooses the repository again and puts the note back in its folder.
    private func noteRestored(_ id: UUID) {
        if !quiet, let c = raindropConfig(for: id) {
            // The pass puts the note back in its Raindrop folder and brings the bookmark back from Raindrop's Trash.
            sync(c.id)
            return
        }
        guard !quiet, let l = links[id], let c = config(l.integration) else { return }
        guard c.kind.isRepoHost else { return }
        update(c.id) { $0.selected.insert(l.externalID) }
        var link = l
        link.hidden = nil
        setLink(id, link)
        quiet = true
        notes?.moveNote(id, toFolder: c.folder)
        quiet = false
    }

    private func reconcileQuietly(_ fetched: [RemoteItem], _ c: IntegrationConfig, _ notes: NoteStore) {
        quiet = true
        defer { quiet = false }
        RepoSources.reconcile(fetched, config: c, notes: notes, integrations: self)
    }

    // MARK: Sync

    func sync(_ id: UUID) {
        guard let c = config(id), let notes, notes.isLoaded, !notes.importing, !syncing.contains(id) else { return }
        lastRun[id] = Date()
        syncing.insert(id)
        Task { @MainActor in
            defer { syncing.remove(id) }
            do {
                switch c.kind {
                case .github, .gitlab, .dev:
                    let fetched = try await RepoSources.items(for: c, token: try token(for: c))
                    items[id] = fetched
                    if let c = config(id) { reconcileQuietly(fetched, c, notes) }
                case .skills:
                    try await SkillsSync.reconcile(config: c, notes: notes, integrations: self)
                case .readwise:
                    try await Readwise.sync(config: c, notes: notes, integrations: self)
                case .accounts, .calendar, .house, .countdown, .topten, .gifts, .kanban, .mindmap, .songs, .lightr, .inspiration, .prompts, .recipes, .vault, .wordpress:
                    break
                case .raindrop:
                    try await RaindropSync.run(config: c, notes: notes, integrations: self)
                }
                // Nothing changes after a sync that went well, so it does not rewrite the file or redraw the sidebar.
                update(id) { $0.lastError = nil }
                askedSkillsAccess.remove(id)
            } catch {
                update(id) { $0.lastError = error.localizedDescription }
                #if os(macOS)
                if error is SkillsSync.AccessError, !askedSkillsAccess.contains(id) {
                    askedSkillsAccess.insert(id)
                    skillsGrant = id
                }
                #endif
            }
        }
    }

    /// Fetches the repository list for the chooser when no sync has filled it yet.
    func loadItems(_ id: UUID) async throws -> [RemoteItem] {
        if let cached = items[id] { return cached }
        guard let c = config(id) else { return [] }
        let fetched = try await RepoSources.items(for: c, token: try token(for: c))
        items[id] = fetched
        return fetched
    }

    func repoOverview(for noteID: UUID) async throws -> RepoOverview {
        let id = try repoIdentity(noteID)
        switch id.kind {
        case .github: return try await RepoSources.githubOverview(token: id.token, fullName: id.fullName)
        case .gitlab: return try await RepoSources.gitlabOverview(token: id.token, host: id.host, projectID: id.projectID, fullName: id.fullName)
        default: throw IntegrationError("This note is not a repository.")
        }
    }

    func repoEntries(for noteID: UUID, path: String) async throws -> [RepoEntry] {
        let id = try repoIdentity(noteID)
        switch id.kind {
        case .github: return try await RepoSources.githubContents(token: id.token, fullName: id.fullName, path: path)
        case .gitlab: return try await RepoSources.gitlabContents(token: id.token, host: id.host, projectID: id.projectID, fullName: id.fullName, path: path)
        default: throw IntegrationError("This note is not a repository.")
        }
    }

    func repoFile(for noteID: UUID, path: String) async throws -> RepoBlob {
        let id = try repoIdentity(noteID)
        switch id.kind {
        case .github: return try await RepoSources.githubFile(token: id.token, fullName: id.fullName, path: path)
        case .gitlab: return try await RepoSources.gitlabFile(token: id.token, host: id.host, projectID: id.projectID, path: path)
        default: throw IntegrationError("This note is not a repository.")
        }
    }

    private func repoIdentity(_ noteID: UUID) throws -> (kind: IntegrationKind, token: String, host: String, projectID: String, fullName: String) {
        guard let link = links[noteID], let c = config(link.integration), c.kind == .github || c.kind == .gitlab else {
            throw IntegrationError("This note is not a repository.")
        }
        let fullName = link.fullName ?? RepoSources.githubFullName(from: link.target)
        guard let fullName, fullName.contains("/") else { throw IntegrationError("This repository has no name yet. Sync and try again.") }
        return (c.kind, try token(for: c), RepoSources.normalizedHost(c.host), link.externalID, fullName)
    }

    /// The Keychain entry for this integration, or the token saved from another Dear app for the same host.
    private func token(for c: IntegrationConfig) throws -> String {
        guard c.kind.usesToken else { return "" }
        if let t = Keychain.get(c.id.uuidString), !t.isEmpty { return t }
        let shared = c.kind == .github ? Keychain.get(HostTokenSync.githubAccount) : Keychain.get(HostTokenSync.gitlabAccount(c.host))
        if let shared, !shared.isEmpty {
            Keychain.set(shared, for: c.id.uuidString)
            return shared
        }
        throw IntegrationError("Add your token again on this device: right-click \(c.name) and choose Choose Repositories and Options.")
    }

    /// Tokens stored for GitHub and GitLab, including an empty string when this device has no Keychain entry.
    func repoHostTokens() -> [(kind: IntegrationKind, host: String, token: String)] {
        configs.compactMap { c in
            guard c.kind == .github || c.kind == .gitlab else { return nil }
            let host = c.kind == .gitlab ? RepoSources.normalizedHost(c.host) : "https://github.com"
            return (c.kind, host, Keychain.get(c.id.uuidString) ?? "")
        }
    }

    /// Writes a token that arrived from iCloud. An unchanged token does not start another sync.
    func useSharedToken(_ token: String, kind: IntegrationKind, host: String) {
        if kind == .readwise {
            guard (Keychain.get(Readwise.tokenAccount) ?? "") != token else { return }
            if token.isEmpty { Keychain.delete(Readwise.tokenAccount) } else { Keychain.set(token, for: Readwise.tokenAccount) }
            if !token.isEmpty { syncReadwise() }
            return
        }
        let account = kind == .github ? HostTokenSync.githubAccount : HostTokenSync.gitlabAccount(host)
        if (Keychain.get(account) ?? "") != token {
            if token.isEmpty { Keychain.delete(account) } else { Keychain.set(token, for: account) }
        }
        let origin = RepoSources.normalizedHost(host)
        for c in configs where c.kind == kind && (kind != .gitlab || RepoSources.normalizedHost(c.host) == origin) {
            if (Keychain.get(c.id.uuidString) ?? "") == token { continue }
            if token.isEmpty { Keychain.delete(c.id.uuidString) }
            else { Keychain.set(token, for: c.id.uuidString) }
            items[c.id] = nil
            lastRun[c.id] = nil
            sync(c.id)
        }
    }

    /// Remembers a Skills folder the user chose and reads it again.
    func grantSkillsFolder(_ id: UUID, _ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let bookmark = RepoSources.makeBookmark(url) else { return }
        update(id) { $0.bookmark = bookmark; $0.path = url.path; $0.lastError = nil }
        askedSkillsAccess.remove(id)
        skillsGrant = nil
        sync(id)
    }

    /// Replaces an integration's token (from the options sheet).
    func setToken(_ token: String, for id: UUID) {
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, let c = config(id), c.kind.usesToken else { return }
        Keychain.set(t, for: id.uuidString)
        let host = c.kind == .gitlab ? RepoSources.normalizedHost(c.host) : "https://github.com"
        Keychain.set(t, for: c.kind == .github ? HostTokenSync.githubAccount : HostTokenSync.gitlabAccount(host))
        HostTokenSync.markSaved(kind: c.kind, host: host)
        items[id] = nil
        Task { await HostTokenSync.refresh(self) }
    }

    // MARK: Readwise

    func linkReadwise(_ noteID: UUID, link: ExternalLink) {
        var link = link
        link.created = links[noteID]?.created ?? Date()
        link.updated = links[noteID]?.updated ?? link.created
        setLink(noteID, link)
    }

    /// Trashes a note without the trash hook reading it as the user removing something.
    func trashQuietly(_ noteID: UUID) {
        quiet = true
        notes?.trash(noteID)
        quiet = false
    }

    var hasReadwiseToken: Bool { !Readwise.token().isEmpty }

    /// Saves the shared Readwise token and syncs now.
    func setReadwiseToken(_ token: String) {
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        Keychain.set(t, for: Readwise.tokenAccount)
        HostTokenSync.markSaved(kind: .readwise, host: "")
        Task { await HostTokenSync.refresh(self) }
        syncReadwise()
    }

    /// Removes the token on every device and stops syncing. The notes stay.
    func revokeReadwise() {
        Keychain.delete(Readwise.tokenAccount)
        HostTokenSync.markSaved(kind: .readwise, host: "")
        Task { await HostTokenSync.refresh(self) }
    }

    /// Sync Now: skips the 15-minute wait.
    func syncReadwise() {
        for c in configs where c.kind == .readwise {
            lastRun[c.id] = nil
            sync(c.id)
        }
    }

    func confirmPendingDeletes(_ delete: Bool) {
        guard let p = pendingDeletes, config(p.integration)?.kind == .raindrop else { pendingDeletes = nil; return }
        pendingDeletes = nil
        RaindropSync.answer(p.items, delete: delete, config: p.integration)
        lastRun[p.integration] = nil
        sync(p.integration)
    }

    // MARK: Launch

    func launch(_ noteID: UUID) {
        if let note = notes?.note(noteID), Raindrop.owns(folder: note.folder), !BookmarkSync.isMarker(note),
           let url = Raindrop.launchURL(body: notes?.currentBody(noteID) ?? "") {
            openExternal(url)
            return
        }
        guard let l = links[noteID], let c = config(l.integration) else { return }
        if c.kind == .skills {
            #if os(macOS)
            if let handle = try? SkillsSync.open(c) {
                NSWorkspace.shared.open(handle.root)
                handle.stop()
            } else {
                skillsGrant = c.id
            }
            #endif
            return
        }
        if c.kind == .dev {
            #if os(macOS)
            openInVSCode(path: l.target, config: c)
            #endif
            return
        }
        guard let url = URL(string: l.target) else { return }
        openExternal(url)
    }

    private func openExternal(_ url: URL) {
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
