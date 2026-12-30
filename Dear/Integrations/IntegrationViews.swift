import SwiftUI
import LocalAuthentication
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// MARK: Add integration

/// One presentation of the add sheet. A nil kind opens on the picker.
struct AddIntegrationRequest: Identifiable {
    let id = UUID()
    let kind: IntegrationKind?
}

/// Pick a type, set its options, then authenticate. A kind chosen in the marketplace opens straight on its setup.
struct AddIntegrationSheet: View {
    @Environment(IntegrationStore.self) private var integrations
    @Environment(\.dismiss) private var dismiss
    @State private var kind: IntegrationKind?

    init(initial: IntegrationKind? = nil) {
        _kind = State(initialValue: initial)
    }

    var body: some View {
        NavigationStack {
            Group {
                if let kind {
                    IntegrationSetup(kind: kind, back: { self.kind = nil }, done: { dismiss() })
                } else {
                    picker
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
        #if os(macOS)
        .frame(width: 560, height: 640)
        #endif
    }

    private var picker: some View {
        List {
            Section {
                ForEach(IntegrationKind.allCases.filter(\.isAvailable)) { k in
                    let taken = !k.allowsMultiple && integrations.isAdded(k)
                    Button { kind = k } label: {
                        HStack(alignment: .top, spacing: 12) {
                            FolderIconView(iconID: k.icon, size: 20, lineWidth: 1.75).foregroundStyle(.tint).frame(width: 32, height: 28)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(k.title).font(.headline)
                                Text(taken ? "Already added." : k.summary).font(.callout).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 6)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(taken)
                }
            } header: { PlateHeader(title: "Choose an integration") }
        }
        .navigationTitle("Add Integration")
    }
}

/// A labeled text field that reads as a field: label above, placeholder inside, text from the left.
struct EntryField: View {
    let label: String
    let prompt: String
    @Binding var text: String
    var secure = false
    var paste = false
    var focused: FocusState<Bool>.Binding? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .textCase(nil)
                .tracking(0.8)
            HStack {
                field
                    .labelsHidden()
                    .designField(focus: focused, native: .setup)
                    .multilineTextAlignment(.leading)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                if paste {
                    Button { text = Self.clipboard().trimmingCharacters(in: .whitespacesAndNewlines) } label: {
                        Label("Paste", systemImage: "doc.on.clipboard")
                    }
                    .designAlternative()
                    .help("Paste from the clipboard")
                }
            }
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private var field: some View {
        if secure {
            SecureField(label, text: $text, prompt: Text(prompt))
        } else {
            TextField(label, text: $text, prompt: Text(prompt))
        }
    }

    static func clipboard() -> String {
        #if os(macOS)
        NSPasteboard.general.string(forType: .string) ?? ""
        #else
        UIPasteboard.general.string ?? ""
        #endif
    }
}

private struct IntegrationSetup: View {
    @Environment(IntegrationStore.self) private var integrations
    let kind: IntegrationKind
    let back: () -> Void
    let done: () -> Void

    @State private var draft: IntegrationConfig
    @State private var token = ""
    @State private var host = ""
    @State private var folder: URL?
    @State private var pickFolder = false
    @State private var verified: String?
    @State private var items: [RemoteItem]?
    @State private var checking = false
    @State private var error: String?
    @State private var boardName = ""
    @State private var username = ""
    @FocusState private var tokenFocused: Bool

    init(kind: IntegrationKind, back: @escaping () -> Void, done: @escaping () -> Void) {
        self.kind = kind
        self.back = back
        self.done = done
        _draft = State(initialValue: IntegrationConfig(kind: kind, name: kind.title, folder: kind.defaultFolder))
    }

    var body: some View {
        Form {
            Section { Text(kind.summary).foregroundStyle(.secondary) }
            serverSection
            Section("Authenticate") { auth }
            if let error { Section { Label("Error: \(error)", systemImage: "exclamationmark.triangle").foregroundStyle(.red) } }
            if kind.isRepoHost, let items {
                RepoOptions(config: $draft)
                Section("Repositories") { RepoPicker(items: RepoSources.eligible(items, draft), selected: $draft.selected) }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(kind.title)
        .toolbar {
            ToolbarItem(placement: .navigation) { Button { back() } label: { Label("Back", systemImage: "chevron.left") } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Add") { add() }
                    .designCommitment()
                    .disabled(checking || verified == nil || ((kind == .kanban || kind == .mindmap) && boardName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
            }
        }
        .fileImporter(isPresented: $pickFolder, allowedContentTypes: [.folder]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            folder = url
            draft.bookmark = RepoSources.makeBookmark(url)
            if kind == .skills {
                probeSkills()
            } else {
                let count = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles))?
                    .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }.count ?? 0
                verified = "\(count) folders"
            }
        }
        .fileDialogDefaultDirectory(folderStart)
        .onChange(of: token) { _, _ in if kind.usesToken || kind == .raindrop || kind == .readwise || kind == .wordpress { verified = nil; items = nil } }
        .onChange(of: host) { _, _ in if kind == .gitlab || kind == .wordpress { verified = nil; items = nil } }
        .onChange(of: username) { _, _ in if kind == .wordpress { verified = nil } }
        .onAppear { if kind.usesToken || kind == .raindrop || (kind == .readwise && !integrations.hasReadwiseToken) { tokenFocused = true } }
    }

    /// The user's home folder (in the sandbox, NSHomeDirectory() is the app's container).
    static var realHome: String {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir { return String(cString: dir) }
        return NSHomeDirectory()
    }

    @ViewBuilder private var serverSection: some View {
        switch kind {
        case .gitlab:
            Section { EntryField(label: "Server", prompt: "https://gitlab.com", text: $host) }
        case .dev:
            Section {
                LabeledContent("Opens with", value: Self.hasVSCode ? "Visual Studio Code" : "VS Code (not found; install it to use the launch button)")
            }
        case .github:
            EmptyView()
        case .readwise:
            Section {
                Label("Each item gets a note in the Readwise folder. Dear syncs on launch and every 15 minutes, and anything you write under My notes stays.", systemImage: "quote.bubble")
                    .font(.callout).foregroundStyle(.secondary)
            }
        case .skills:
            Section {
                Label("Skills already in ~/.agents/skills are added automatically, named after their folder, with the default icon when a file has none. New skills start from the template and stay in step with SKILL.md.", systemImage: "doc.text")
                    .font(.callout).foregroundStyle(.secondary)
            }
        case .accounts:
            Section {
                Label("Dear adds Power, Water, Mortgage/Rent, Gym, and Internet when the folder is empty. A plus tile adds another bill.", systemImage: "rectangle.grid.2x2")
                    .font(.callout).foregroundStyle(.secondary)
            }
        case .house:
            Section {
                Label("Dear adds household chores when the folder is empty. Each tile shows the time left. Done records that you did it today.", systemImage: "house")
                    .font(.callout).foregroundStyle(.secondary)
            }
        case .countdown:
            Section {
                Label("A plus box adds an event with a name, a date, and an icon. Sooner events sit at the top. Hide past events starts off.", systemImage: "calendar")
                    .font(.callout).foregroundStyle(.secondary)
            }
        case .gifts:
            Section {
                Label("Dear starts with My wish list. Paste a product link or choose Add item, then mark each item Wanted, Purchased, or Received. An item without a photo takes one you paste, drop, or choose. Item notes stay out of All Notes, Spotlight, and Siri.", systemImage: "gift")
                    .font(.callout).foregroundStyle(.secondary)
            }
        case .topten:
            Section {
                Label("Dear adds Comedies, Horror Movies, Christmas Movies, Actors, TV Series, Albums, Fast Food Restaurants, Books, and Live Performances, skipping any list already there. Click a slot on a tile to type in it. A plus tile adds a list for any topic.", systemImage: "list.number")
                    .font(.callout).foregroundStyle(.secondary)
            }
        case .songs:
            Section {
                Label("A song list, a lyrics editor, and an iPhone showing where each page lands. Pink and green cues, page breaks, and chord pills stay in the note.", systemImage: "iphone")
                    .font(.callout).foregroundStyle(.secondary)
            }
        case .lightr:
            Section {
                Label("A flat wrap, a lighter preview, background removal, and a six-slot Letter sheet. Designs sync as notes.", systemImage: "flame")
                    .font(.callout).foregroundStyle(.secondary)
            }
        case .prompts:
            Section {
                Label("A note for each project prompt. Write the instructions, pick the eleven menus, and Copy the compiled prompt. Optimize rewrites the instructions with a connected AI provider. Launch runs on the Mac.", systemImage: "text.bubble")
                    .font(.callout).foregroundStyle(.secondary)
            }
        case .recipes:
            Section {
                Label("A photo card for each recipe. To bring recipes from Paprika, export them as .paprikarecipes and choose that file with Import from Paprika on the board; importing it again updates changed recipes.", systemImage: "fork.knife")
                    .font(.callout).foregroundStyle(.secondary)
            }
        case .inspiration:
            Section {
                Label("A plus adds a bubble. Click a bubble to name it or add a photo that fills the circle. Drag it, then click the globe to save its place.", systemImage: "globe")
                    .font(.callout).foregroundStyle(.secondary)
            }
        case .kanban:
            Section {
                EntryField(label: "Board name", prompt: "Work", text: $boardName)
                Label("This name replaces Kanban under Integrations. You can add another board later.", systemImage: "rectangle.split.3x1")
                    .font(.callout).foregroundStyle(.secondary)
            }
        case .mindmap:
            Section {
                EntryField(label: "Map name", prompt: "Plans", text: $boardName)
                Label("This name is the center of your first map and shows under Integrations. Add more maps with the + in the tab bar above the map.", systemImage: "point.3.connected.trianglepath.dotted")
                    .font(.callout).foregroundStyle(.secondary)
            }
        case .raindrop:
            Section {
                Label("Each collection becomes a folder and each bookmark a note with its link, excerpt, tags, note, and highlights. Edits, new notes, and moves go back to Raindrop; a trashed note goes to Raindrop's Trash.", systemImage: "bookmark")
                    .font(.callout).foregroundStyle(.secondary)
            }
        case .calendar:
            Section {
                Label("Shows today and tomorrow's events from Apple Calendar (including iCloud, Google, Exchange, and Outlook accounts on this device). Click an event to create or open its meeting note in your Meetings folder.", systemImage: "calendar")
                    .font(.callout).foregroundStyle(.secondary)
            }
        case .wordpress:
            Section {
                EntryField(label: "Site address", prompt: "https://blog.example.com", text: $host)
                EntryField(label: "Username", prompt: "Your WordPress username", text: $username)
                Label("Self-hosted WordPress 5.6 or later, over https. Each note you publish becomes a draft post; nothing is published until you do it in WordPress.", systemImage: "doc.richtext")
                    .font(.callout).foregroundStyle(.secondary)
            }
        case .vault:
            Section {
                Label("The Vault reads every note on this device and owns no folder. Unlocking scans again; it locks after five minutes and clears a copied value from the clipboard after a minute.", systemImage: "lock.shield")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var auth: some View {
        switch kind {
        case .github, .gitlab:
            EntryField(label: "Personal access token", prompt: "Paste your token here", text: $token, secure: true, paste: true, focused: $tokenFocused)
            Link(destination: tokenURL) {
                Label(kind == .github ? "Create a token on GitHub (scopes: repo, read:org)" : "Create a token on GitLab (scope: read_api)", systemImage: "arrow.up.forward.square")
            }
            verifyRow("Sign In", enabled: !token.isEmpty) {
                let user = kind == .github
                    ? try await RepoSources.githubUser(token: token)
                    : try await RepoSources.gitlabUser(host: host, token: token)
                var probe = IntegrationConfig(kind: kind, name: kind.title, folder: "")
                probe.host = host
                probe.account = user
                let fetched = try await RepoSources.items(for: probe, token: token)
                draft.account = user
                draft.known = Set(fetched.map(\.id))
                draft.selected = draft.known
                items = fetched
                return "Signed in as \(user): \(fetched.count) repositories"
            }
        case .readwise:
            if integrations.hasReadwiseToken && token.isEmpty {
                Label("Using the Readwise token already saved in Dear.", systemImage: "checkmark.circle")
                    .onAppear { if verified == nil { verified = "Ready" } }
            } else {
                EntryField(label: "Access token", prompt: "Paste your Readwise token here", text: $token, secure: true, paste: true, focused: $tokenFocused)
                Link(destination: ReadwiseModel.tokenURL) {
                    Label("Get a token from Readwise", systemImage: "arrow.up.forward.square")
                }
                verifyRow("Check Token", enabled: !token.isEmpty) {
                    try await Readwise.checkToken(token)
                    return "Token accepted"
                }
            }
        case .skills:
            #if os(macOS)
            HStack {
                Text(folder.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? (verified == nil ? "Dear cannot read ~/.agents/skills yet" : "~/.agents/skills"))
                    .foregroundStyle(verified == nil && folder == nil ? .secondary : .primary)
                Spacer()
                Button(verified == nil ? "Choose ~/.agents/skills…" : "Change…") { pickFolder = true }
                    .designAlternative()
            }
            .onAppear { if folder == nil { probeSkills() } }
            #else
            Label("Skills live in ~/.agents/skills on a Mac.", systemImage: "checkmark.circle")
                .onAppear { if verified == nil { verified = "Ready" } }
            #endif
        case .accounts:
            Label("No sign-in is required. Bill amounts are the ones you enter.", systemImage: "checkmark.circle")
                .onAppear { if verified == nil { verified = "Ready" } }
        case .house:
            Label("No sign-in is required. The schedule is the one you keep.", systemImage: "checkmark.circle")
                .onAppear { if verified == nil { verified = "Ready" } }
        case .countdown:
            Label("No sign-in is required. Countdowns stay in your notes and sync with your other devices.", systemImage: "checkmark.circle")
                .onAppear { if verified == nil { verified = "Ready" } }
        case .gifts:
            Label("No sign-in is required. Your wish lists stay in your notes and sync with your other devices.", systemImage: "checkmark.circle")
                .onAppear { if verified == nil { verified = "Ready" } }
        case .topten:
            Label("No sign-in is required. The lists stay in your notes and sync with your other devices.", systemImage: "checkmark.circle")
                .onAppear { if verified == nil { verified = "Ready" } }
        case .songs:
            Label("No sign-in is required. Songs stay in your notes and sync with your other devices.", systemImage: "checkmark.circle")
                .onAppear { if verified == nil { verified = "Ready" } }
        case .lightr:
            Label("No sign-in is required. Wraps stay in your notes and sync with your other devices.", systemImage: "checkmark.circle")
                .onAppear { if verified == nil { verified = "Ready" } }
        case .prompts:
            Label("No sign-in is required. Prompts stay in your notes and sync with your other devices.", systemImage: "checkmark.circle")
                .onAppear { if verified == nil { verified = "Ready" } }
        case .recipes:
            Label("No sign-in is required. Recipes stay in your notes and sync with your other devices.", systemImage: "checkmark.circle")
                .onAppear { if verified == nil { verified = "Ready" } }
        case .inspiration:
            Label("No sign-in is required. The globe stays in your notes and syncs with your other devices.", systemImage: "checkmark.circle")
                .onAppear { if verified == nil { verified = "Ready" } }
        case .kanban:
            Label("No sign-in is required. The board syncs with your other devices.", systemImage: "checkmark.circle")
                .onAppear { if verified == nil { verified = "Ready" } }
        case .mindmap:
            Label("No sign-in is required. The map syncs with your other devices.", systemImage: "checkmark.circle")
                .onAppear { if verified == nil { verified = "Ready" } }
        case .vault:
            Label("Unlocks with Touch ID, Face ID, or your device password. Nothing it finds leaves the device.", systemImage: "checkmark.circle")
                .onAppear { if verified == nil { verified = "Ready" } }
        case .calendar:
            CalendarAuthRow(verified: $verified, error: $error)
        case .wordpress:
            EntryField(label: "Application password", prompt: "xxxx xxxx xxxx xxxx xxxx xxxx", text: $token, secure: true, paste: true, focused: $tokenFocused)
            Link(destination: WordPressModel.applicationPasswordsHelp) {
                Label("Create one in wp-admin under Users, Profile, Application Passwords", systemImage: "arrow.up.forward.square")
            }
            Text("Saved in this Mac's Keychain only. It never goes into your notes, iCloud, or logs.")
                .font(.caption).foregroundStyle(.secondary)
            verifyRow("Check Connection", enabled: !token.isEmpty && !host.isEmpty && !username.isEmpty) {
                let user = try await WordPress.check(site: host, username: username, password: token)
                return "Signed in as \(user)"
            }
        case .raindrop:
            if !RaindropTokenSync.token.isEmpty && token.isEmpty {
                Label("Raindrop token active. Right-click the integration and choose Raindrop Token to update or revoke it.", systemImage: "checkmark.circle")
                    .onAppear { if verified == nil { verified = "Ready" } }
            } else {
                EntryField(label: "Test token", prompt: "Paste your Raindrop test token here", text: $token, secure: true, paste: true, focused: $tokenFocused)
                Link(destination: Raindrop.tokenSettingsURL) {
                    Label("Create an app in Raindrop, then copy its Test token", systemImage: "arrow.up.forward.square")
                }
                verifyRow("Sign In", enabled: !token.isEmpty) {
                    let name = try await Raindrop.Client(token: token).user()
                    return "Signed in as \(name)"
                }
            }
        case .dev:
            HStack {
                Text(folder.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "No folder chosen").foregroundStyle(folder == nil ? .secondary : .primary)
                Spacer()
                Button(folder == nil ? "Choose ~/dev…" : "Change…") { pickFolder = true }
                    .designAlternative()
            }
            if let verified { Label(verified, systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
        }
    }

    private var tokenURL: URL {
        if kind == .github { return URL(string: "https://github.com/settings/tokens/new?scopes=repo,read:org&description=Dear")! }
        return URL(string: RepoSources.normalizedHost(host) + "/-/user_settings/personal_access_tokens?name=Dear&scopes=read_api")!
    }

    private func verifyRow(_ title: String, enabled: Bool, _ check: @escaping () async throws -> String) -> some View {
        HStack {
            Button {
                guard !checking else { return }
                checking = true
                error = nil
                Task {
                    do { verified = try await check() } catch { self.error = error.localizedDescription; verified = nil }
                    checking = false
                }
            } label: {
                ZStack {
                    Text(title).hidden()
                    Text("Checking…").hidden()
                    Text(checking ? "Checking…" : error == nil ? title : "Retry")
                }
            }
            .designAlternative()
            .disabled(!enabled || checking)
            if checking { ProgressView().controlSize(.small).accessibilityLabel("Checking connection") }
            Spacer()
            if let verified { Label(verified, systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
        }
    }

    private var folderStart: URL {
        #if os(macOS)
        if kind == .skills { return SkillsSync.root }
        return URL(fileURLWithPath: Self.realHome + "/dev", isDirectory: true)
        #else
        URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        #endif
    }

    private func probeSkills() {
        #if os(macOS)
        do {
            let n = try SkillsSync.skillCount(bookmark: draft.bookmark)
            verified = n == 1 ? "1 skill" : "\(n) skills"
            error = nil
        } catch {
            verified = nil
            self.error = error.localizedDescription
        }
        #endif
    }

    private static var hasVSCode: Bool {
        #if os(macOS)
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.VSCode") != nil
        #else
        false
        #endif
    }

    private func add() {
        var c = draft
        c.folder = integrations.uniqueFolder(kind.defaultFolder)
        switch kind {
        case .github:
            if integrations.isAdded(.github) { c.name = "GitHub (\(c.account))" }
        case .gitlab:
            c.host = RepoSources.normalizedHost(host)
            if let h = URL(string: c.host)?.host, h != "gitlab.com" { c.name = "GitLab (\(h))" }
        case .dev:
            c.path = folder?.path ?? ""
            c.name = folder.map { "Dev (\(($0.path as NSString).abbreviatingWithTildeInPath))" } ?? "Dev"
        case .skills:
            c.bookmark = draft.bookmark
            c.path = folder?.path ?? ""
        case .readwise, .accounts, .raindrop, .calendar, .house, .countdown, .topten, .gifts, .songs, .lightr, .inspiration, .prompts, .recipes, .vault:
            break
        case .wordpress:
            c.site = WordPressModel.normalizedSite(host) ?? ""
            c.username = username.trimmingCharacters(in: .whitespacesAndNewlines)
            if let h = URL(string: c.site)?.host { c.name = "WordPress (\(h))" }
        case .kanban:
            let typed = boardName.trimmingCharacters(in: .whitespacesAndNewlines)
            let base = NoteStore.folderName(typed) ?? "Board"
            c.folder = integrations.uniqueBoardFolder(base)
            c.name = c.folder
        case .mindmap:
            let typed = boardName.trimmingCharacters(in: .whitespacesAndNewlines)
            let base = NoteStore.folderName(typed) ?? MindMap.defaultMapName
            c.folder = integrations.uniqueBoardFolder(base)
            c.name = c.folder
        }
        integrations.add(c, token: kind.usesToken || kind == .raindrop || kind == .readwise || kind == .wordpress ? token : nil, items: items)
        done()
    }
}

// MARK: Repositories

/// Which repositories a GitHub or GitLab integration offers.
struct RepoOptions: View {
    @Binding var config: IntegrationConfig

    var body: some View {
        Section("Show") {
            Picker("Projects", selection: $config.ownership) {
                ForEach(RepoOwnership.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Toggle("Include forks", isOn: $config.includeForks)
            Toggle("Include archived", isOn: $config.includeArchived)
            Toggle("Add new repositories automatically", isOn: $config.autoInclude)
        }
    }
}

/// Checkboxes for choosing which repositories get notes.
struct RepoPicker: View {
    let items: [RemoteItem]
    @Binding var selected: Set<String>
    @State private var query = ""

    var body: some View {
        let shown = query.isEmpty ? items : items.filter { $0.fullName.localizedCaseInsensitiveContains(query) || $0.name.localizedCaseInsensitiveContains(query) }
        let chosen = items.filter { selected.contains($0.id) }.count
        HStack {
            TextField("Filter", text: $query, prompt: Text("Filter repositories"))
                .labelsHidden().designField()
            Button("All") { selected.formUnion(shown.map(\.id)) }.designAlternative()
            Button("None") { selected.subtract(shown.map(\.id)) }.designAlternative()
        }
        Text("\(chosen) of \(items.count) chosen").font(.caption).foregroundStyle(.secondary)
        ForEach(shown) { item in
            Toggle(isOn: Binding(get: { selected.contains(item.id) }, set: { if $0 { selected.insert(item.id) } else { selected.remove(item.id) } })) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name)
                    Text(subtitle(item)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            #if os(macOS)
            .toggleStyle(.checkbox)
            #endif
        }
    }

    private func subtitle(_ i: RemoteItem) -> String {
        var parts = [i.fullName]
        if i.fork { parts.append("fork") }
        if i.archived { parts.append("archived") }
        return parts.joined(separator: " · ")
    }
}

/// "Choose Repositories and Options…" for an existing GitHub or GitLab integration.
struct IntegrationOptionsSheet: View {
    @Environment(IntegrationStore.self) private var integrations
    @Environment(\.dismiss) private var dismiss
    @State private var draft: IntegrationConfig
    @State private var items: [RemoteItem]?
    @State private var error: String?
    @State private var newToken = ""

    init(config: IntegrationConfig) { _draft = State(initialValue: config) }

    var body: some View {
        NavigationStack {
            Form {
                RepoOptions(config: $draft)
                Section("Repositories") {
                    if let items {
                        RepoPicker(items: RepoSources.eligible(items, draft), selected: $draft.selected)
                    } else if let error {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                    } else {
                        ProgressView("Loading repositories…")
                    }
                }
                Section {
                    Text("Repositories you uncheck, or that the options above hide, move their notes to the Trash. Checking one again brings its note back.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Token") {
                    EntryField(label: "Replace personal access token", prompt: "Paste a new token here", text: $newToken, secure: true, paste: true)
                    HStack {
                        Text("This token is saved for the Mac, iPhone, and web app. It stays out of your notes.").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Use This Token") {
                            integrations.setToken(newToken, for: draft.id)
                            newToken = ""
                            Task { await load() }
                        }
                        .designCommitment()
                        .disabled(newToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(draft.displayName)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { integrations.apply(draft); dismiss() }.designCommitment() }
            }
            .task { await load() }
        }
        #if os(macOS)
        .frame(width: 560, height: 640)
        #endif
    }

    private func load() async {
        error = nil
        do {
            let fetched = try await integrations.loadItems(draft.id)
            // Repositories that appeared since the last sync start out chosen if "add new" is on.
            for i in fetched where !draft.known.contains(i.id) {
                draft.known.insert(i.id)
                if draft.autoInclude { draft.selected.insert(i.id) }
            }
            items = fetched
        } catch { self.error = error.localizedDescription }
    }
}

/// "Raindrop Token…": once a token is saved, a compact control to update or revoke it on every device.
struct RaindropTokenSheet: View {
    @Environment(IntegrationStore.self) private var integrations
    @Environment(\.dismiss) private var dismiss
    @State private var active = !RaindropTokenSync.token.isEmpty
    @State private var replacing = false
    @State private var account: String?
    @State private var newToken = ""
    @State private var checking = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Token") {
                    if active && !replacing {
                        HStack {
                            Label(account.map { "Raindrop token active · \($0)" } ?? "Raindrop token active", systemImage: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Spacer()
                            Button("Update") { replacing = true }
                            Button("Revoke", role: .destructive) {
                                RaindropTokenSync.save("", integrations: integrations)
                                active = false
                                account = nil
                            }
                        }
                    } else {
                        EntryField(label: "Test token", prompt: "Paste your Raindrop test token here", text: $newToken, secure: true, paste: true)
                        Link(destination: Raindrop.tokenSettingsURL) {
                            Label("Create an app in Raindrop, then copy its Test token", systemImage: "arrow.up.forward.square")
                        }
                        HStack {
                            Text("This token is saved for the Mac, iPhone, and web app. It stays out of your notes.").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            if checking { ProgressView().controlSize(.small) }
                            if replacing { Button("Cancel") { replacing = false; newToken = "" } }
                            Button("Use This Token") { Task { await use() } }
                                .designCommitment()
                                .disabled(checking || newToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
                if let error { Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) } }
            }
            .formStyle(.grouped)
            .navigationTitle("Raindrop Token")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .task { await loadAccount() }
        }
        #if os(macOS)
        .frame(width: 520, height: 300)
        #endif
    }

    private func loadAccount() async {
        let token = RaindropTokenSync.token
        guard !token.isEmpty else { return }
        account = try? await Raindrop.Client(token: token).user()
    }

    private func use() async {
        let token = newToken.trimmingCharacters(in: .whitespacesAndNewlines)
        checking = true
        error = nil
        defer { checking = false }
        do {
            let name = try await Raindrop.Client(token: token).user()
            RaindropTokenSync.save(token, integrations: integrations)
            account = name
            active = true
            replacing = false
            newToken = ""
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// The shared Readwise token. Once saved it is a compact control with Update and Revoke.
struct ReadwiseTokenSheet: View {
    @Environment(IntegrationStore.self) private var integrations
    @Environment(\.dismiss) private var dismiss
    @State private var saved = false
    @State private var editing = false
    @State private var token = ""
    @State private var checking = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Token") {
                    if saved && !editing {
                        HStack {
                            Label("Readwise token active", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
                            Spacer()
                            Button("Update") { editing = true }
                            Button("Revoke", role: .destructive) {
                                integrations.revokeReadwise()
                                saved = false
                            }
                        }
                    } else {
                        EntryField(label: "Access token", prompt: "Paste your Readwise token here", text: $token, secure: true, paste: true)
                        Link(destination: ReadwiseModel.tokenURL) {
                            Label("Get a token from Readwise", systemImage: "arrow.up.forward.square")
                        }
                        HStack {
                            if saved { Button("Cancel") { editing = false; token = "" } }
                            Spacer()
                            if checking { ProgressView().controlSize(.small) }
                            Button("Save Token") { save() }
                                .designCommitment()
                                .disabled(checking || token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    if let error { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) }
                    Text("This token is saved for the Mac, iPhone, and web app. Revoking stops syncing; your Readwise notes stay.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Readwise")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { saved = integrations.hasReadwiseToken }
        }
        #if os(macOS)
        .frame(width: 480, height: 300)
        #endif
    }

    private func save() {
        checking = true
        error = nil
        Task {
            do {
                try await Readwise.checkToken(token)
                integrations.setReadwiseToken(token)
                token = ""
                saved = true
                editing = false
            } catch { self.error = error.localizedDescription }
            checking = false
        }
    }
}

// MARK: WordPress

/// A WordPress site under Integrations: its address, the sign-in, and the notes published there.
struct WordPressPanel: View {
    @Environment(IntegrationStore.self) private var integrations
    @Environment(NoteStore.self) private var store
    @Environment(\.openURL) private var openURL
    let configID: UUID
    @State private var newPassword = ""
    @State private var checking = false
    @State private var verified: String?
    @State private var error: String?
    @State private var hasPassword = false

    var body: some View {
        if let c = integrations.config(configID) {
            Form {
                Section("Site") {
                    LabeledContent("Address", value: c.site)
                    LabeledContent("Username", value: c.username)
                    LabeledContent("Application password", value: hasPassword ? "Saved on this Mac" : "Not saved on this Mac")
                    HStack {
                        Button("Check Connection") { check(c, password: WordPress.password(for: c.id), replacing: false) }
                            .designAlternative()
                            .disabled(checking || !hasPassword)
                        if checking { ProgressView().controlSize(.small) }
                        Spacer()
                        if let verified { Label(verified, systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
                    }
                }
                Section("Replace Application Password") {
                    EntryField(label: "Application password", prompt: "xxxx xxxx xxxx xxxx xxxx xxxx", text: $newPassword, secure: true, paste: true)
                    HStack {
                        Text("Saved in this Mac's Keychain only. It never goes into your notes, iCloud, or logs.").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Use This Password") { check(c, password: newPassword, replacing: true) }
                            .designCommitment()
                            .disabled(checking || newPassword.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                if let error { Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) } }
                Section("Published Notes") {
                    let published = integrations.publishedPosts(site: c.id)
                    if published.isEmpty {
                        Text("Open a note, choose Share, then Publish to WordPress (draft).").foregroundStyle(.secondary)
                    }
                    ForEach(published) { item in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(store.note(item.noteID)?.title ?? "Deleted note")
                                Text(subtitle(item.link)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let url = WordPressModel.editURL(site: c.site, postID: item.link.externalID) {
                                Button("Edit in WordPress") { openURL(url) }
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(c.displayName)
            .onAppear { hasPassword = WordPress.hasPassword(c.id) }
        }
    }

    private func subtitle(_ link: ExternalLink) -> String {
        let pushed = link.updated.map { " · pushed \($0.formatted(date: .abbreviated, time: .shortened))" } ?? ""
        return "Post \(link.externalID)\(pushed)"
    }

    /// The password is saved only after WordPress accepts it.
    private func check(_ c: IntegrationConfig, password: String, replacing: Bool) {
        checking = true
        error = nil
        verified = nil
        Task {
            do {
                let user = try await WordPress.check(site: c.site, username: c.username, password: password)
                if replacing {
                    WordPress.setPassword(password, for: c.id)
                    newPassword = ""
                    hasPassword = true
                }
                verified = "Signed in as \(user)"
            } catch {
                self.error = error.localizedDescription
            }
            checking = false
        }
    }
}

// MARK: Launch button

/// The launch logo beside an integration note's title.
struct LaunchButton: View {
    @Environment(IntegrationStore.self) private var integrations
    let noteID: UUID
    let kind: IntegrationKind

    var body: some View {
        Button { integrations.launch(noteID) } label: { Image(systemName: "arrow.up.forward.app") }
            .buttonStyle(.borderless)
            .help(kind.launchHelp)
    }
}

// MARK: Vault

struct VaultView: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    @Binding var selection: Set<UUID>
    @State private var model = VaultModel()

    var body: some View {
        Group {
            if model.unlocked { unlocked } else { locked }
        }
        .scrollContentBackground(.hidden)
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .navigationTitle("Vault")
        .toolbar {
            if model.unlocked {
                ToolbarItem { Button { model.lock() } label: { Label("Lock", systemImage: "lock") }.help("Lock the Vault") }
            }
        }
        .onDisappear { model.lock() }
    }

    private var locked: some View {
        VStack(spacing: 14) {
            Image(systemName: "lock.shield").font(.system(size: 40)).foregroundStyle(theme.accentInk)
            Text("VAULT")
                .font(.system(size: 72, weight: .black))
                .tracking(-2)
                .foregroundStyle(theme.textColor)
            Text("[ LOCKED ]")
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .tracking(1.6)
                .foregroundStyle(theme.accentInk)
            Text("Unlock to find passwords, keys and other secrets in your notes.")
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(theme.secondaryColor)
                .multilineTextAlignment(.center)
            Button("Unlock") { Task { await model.unlock(notes: store.notes) } }
                .designPrimaryButton().keyboardShortcut(.defaultAction)
            if let e = model.authError { Text(e).font(.callout).foregroundStyle(.red) }
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var unlocked: some View {
        let groups = Dictionary(grouping: model.findings, by: \.noteID)
        let order = model.findings.map(\.noteID).reduce(into: [UUID]()) { if !$0.contains($1) { $0.append($1) } }
        return List {
            Section {
                Group {
                    if model.scanning {
                        ProgressView(value: model.progress) { Text("Scanning notes…") }
                    }
                    Label(model.ai.message, systemImage: model.ai.available ? "sparkles" : "text.magnifyingglass")
                        .font(.caption).foregroundStyle(theme.secondaryColor)
                    if !model.scanning {
                        Text(model.findings.isEmpty ? "No secrets found." : "\(model.findings.count) secrets in \(order.count) notes.")
                            .font(.callout)
                    }
                }
                .edgeToEdgeRow()
                .edgeToEdgeClearRow()
            }
            ForEach(order, id: \.self) { noteID in
                Section(groups[noteID]?.first?.noteTitle ?? "Note") {
                    ForEach(groups[noteID] ?? []) { f in row(f).edgeToEdgeRow().edgeToEdgeClearRow() }
                }
            }
        }
        .edgeToEdgeList()
    }

    private func row(_ f: VaultModel.Finding) -> some View {
        let shown = model.revealed.contains(f.id)
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: f.hit.kind.icon).frame(width: 20).foregroundStyle(theme.accentInk)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(f.hit.kind.title).font(.caption).foregroundStyle(theme.secondaryColor)
                    if f.byAI { Image(systemName: "sparkles").font(.caption2).foregroundStyle(theme.secondaryColor).help("Found by Apple Intelligence") }
                }
                Text(shown ? f.hit.value : "••••••••••")
                    .font(.body.monospaced()).lineLimit(shown ? 6 : 1)
                    .textSelection(.enabled)
                if !f.hit.context.isEmpty { Text(f.hit.context).font(.caption).foregroundStyle(theme.secondaryColor).lineLimit(1) }
            }
            Spacer(minLength: 0)
            Button { model.toggleReveal(f) } label: { Image(systemName: shown ? "eye.slash" : "eye") }
                .buttonStyle(.borderless).help(shown ? "Hide" : "Show for 15 seconds")
            Button { model.copy(f) } label: { Image(systemName: "doc.on.doc") }
                .buttonStyle(.borderless).help("Copy (cleared from the clipboard after a minute)")
            Button { selection = [f.noteID] } label: { Image(systemName: "arrow.right.circle") }
                .buttonStyle(.borderless).help("Open the note")
        }
        .padding(.vertical, 2)
    }
}
