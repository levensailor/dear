import SwiftUI
import LocalAuthentication
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

// MARK: Add integration

/// Pick a type, set its options, then authenticate.
struct AddIntegrationSheet: View {
    @Environment(IntegrationStore.self) private var integrations
    @Environment(\.dismiss) private var dismiss
    @State private var kind: IntegrationKind?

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
        .frame(width: 520, height: 520)
        #endif
    }

    private var picker: some View {
        List {
            Section {
                ForEach(IntegrationKind.allCases.filter(\.isAvailable)) { k in
                    let taken = !k.allowsMultiple && integrations.isAdded(k)
                    Button { kind = k } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: k.icon).font(.title2).frame(width: 32)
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
            } header: { Text("Choose an integration") }
        }
        .navigationTitle("Add Integration")
    }
}

private struct IntegrationSetup: View {
    @Environment(IntegrationStore.self) private var integrations
    let kind: IntegrationKind
    let back: () -> Void
    let done: () -> Void

    @State private var token = ""
    @State private var host = ""
    @State private var includeForks = true
    @State private var includeArchived = true
    @State private var folder: URL?
    @State private var bookmark: Data?
    @State private var pickFolder = false
    @State private var verified: String?
    @State private var checking = false
    @State private var error: String?

    var body: some View {
        Form {
            Section { Text(kind.summary).foregroundStyle(.secondary) }
            options
            Section("Authenticate") { auth }
            if let error { Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.red) } }
        }
        .formStyle(.grouped)
        .navigationTitle(kind.title)
        .toolbar {
            ToolbarItem(placement: .navigation) { Button { back() } label: { Label("Back", systemImage: "chevron.left") } }
            ToolbarItem(placement: .confirmationAction) { Button("Add") { add() }.disabled(verified == nil) }
        }
        .fileImporter(isPresented: $pickFolder, allowedContentTypes: [.folder]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            folder = url
            bookmark = RepoSources.makeBookmark(url)
            let count = (try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles))?
                .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }.count ?? 0
            verified = "\(count) folders"
        }
        .fileDialogDefaultDirectory(URL(fileURLWithPath: Self.realHome + "/dev", isDirectory: true))
        .onChange(of: token) { _, _ in if kind.usesToken { verified = nil } }
        .onChange(of: host) { _, _ in if kind == .gitlab || kind == .crutch { verified = nil } }
    }

    /// The user's home folder (in the sandbox, NSHomeDirectory() is the app's container).
    static var realHome: String {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir { return String(cString: dir) }
        return NSHomeDirectory()
    }

    @ViewBuilder private var options: some View {
        switch kind {
        case .github:
            Section("Options") {
                Toggle("Include forks", isOn: $includeForks)
                Toggle("Include archived repositories", isOn: $includeArchived)
            }
        case .gitlab:
            Section("Options") {
                TextField("Server", text: $host, prompt: Text("https://gitlab.com"))
                Toggle("Include archived projects", isOn: $includeArchived)
            }
        case .crutch:
            Section("Options") {
                TextField("Crutch site", text: $host, prompt: Text(CrutchAPI.defaultHost))
                Label("Edits sync both ways about once a minute. A new note in the Crutch folder becomes a new song, and moving a song's note to the Trash deletes the song from Crutch.", systemImage: "arrow.triangle.2.circlepath")
                    .font(.callout).foregroundStyle(.secondary)
            }
        case .dev:
            Section("Options") {
                LabeledContent("Opens with", value: Self.hasVSCode ? "Visual Studio Code" : "VS Code (not found; install it to use the launch button)")
            }
        case .vault:
            Section("Options") {
                Label(VaultAI.status.message, systemImage: "sparkles").font(.callout).foregroundStyle(.secondary)
                Label("Nothing leaves this device. Secrets stay masked until you reveal them, and the Vault locks itself after five minutes.", systemImage: "lock")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private var auth: some View {
        switch kind {
        case .github, .gitlab:
            SecureField("Personal access token", text: $token)
            Link(destination: tokenURL) { Label(kind == .github ? "Create a token on GitHub (repo, read:org)" : "Create a token on GitLab (read_api)", systemImage: "arrow.up.forward.square") }
            verifyRow("Sign In", enabled: !token.isEmpty) {
                let user = kind == .github
                    ? try await RepoSources.githubUser(token: token)
                    : try await RepoSources.gitlabUser(host: host, token: token)
                return "Signed in as \(user)"
            }
        case .crutch:
            verifyRow("Connect", enabled: true) {
                let n = try await CrutchAPI(host: host).list().count
                return "Connected: \(n) songs"
            }
        case .dev:
            HStack {
                Text(folder.map { ($0.path as NSString).abbreviatingWithTildeInPath } ?? "No folder chosen").foregroundStyle(folder == nil ? .secondary : .primary)
                Spacer()
                Button(folder == nil ? "Choose ~/dev…" : "Change…") { pickFolder = true }
            }
            if let verified { Label(verified, systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
        case .vault:
            verifyRow("Confirm with Touch ID", enabled: true) {
                let ctx = LAContext()
                guard try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "set up the Vault") else { throw IntegrationError("Not confirmed.") }
                return "Confirmed"
            }
        }
    }

    private var tokenURL: URL {
        if kind == .github { return URL(string: "https://github.com/settings/tokens/new?scopes=repo,read:org&description=Dear")! }
        return URL(string: RepoSources.normalizedHost(host) + "/-/user_settings/personal_access_tokens?name=Dear&scopes=read_api")!
    }

    private func verifyRow(_ title: String, enabled: Bool, _ check: @escaping () async throws -> String) -> some View {
        HStack {
            Button(title) {
                checking = true
                error = nil
                Task {
                    do { verified = try await check() } catch { self.error = error.localizedDescription; verified = nil }
                    checking = false
                }
            }
            .disabled(!enabled || checking)
            if checking { ProgressView().controlSize(.small) }
            Spacer()
            if let verified { Label(verified, systemImage: "checkmark.circle.fill").foregroundStyle(.green) }
        }
    }

    private static var hasVSCode: Bool {
        #if os(macOS)
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.VSCode") != nil
        #else
        false
        #endif
    }

    private func add() {
        var c = IntegrationConfig(kind: kind, name: kind.title, folder: integrations.uniqueFolder(kind.defaultFolder))
        c.includeForks = includeForks
        c.includeArchived = includeArchived
        switch kind {
        case .github:
            c.account = verified?.replacingOccurrences(of: "Signed in as ", with: "") ?? ""
            if integrations.isAdded(.github) { c.name = "GitHub (\(c.account))" }
        case .gitlab:
            c.host = RepoSources.normalizedHost(host)
            c.account = verified?.replacingOccurrences(of: "Signed in as ", with: "") ?? ""
            if let h = URL(string: c.host)?.host, h != "gitlab.com" { c.name = "GitLab (\(h))" }
        case .crutch:
            c.host = CrutchAPI(host: host).base
        case .dev:
            c.bookmark = bookmark
            c.path = folder?.path ?? ""
            c.name = folder.map { "Dev (\(($0.path as NSString).abbreviatingWithTildeInPath))" } ?? "Dev"
        case .vault:
            c.folder = ""
        }
        integrations.add(c, token: kind.usesToken ? token : nil)
        done()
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
    @Binding var selection: UUID?
    @State private var model = VaultModel()

    var body: some View {
        Group {
            if model.unlocked { unlocked } else { locked }
        }
        .scrollContentBackground(.hidden)
        .background(theme.backgroundColor)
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
            Image(systemName: "lock.shield").font(.system(size: 56)).foregroundStyle(theme.accentColor)
            Text("The Vault is locked").font(.title3)
            Text("Unlock to find passwords, keys and other secrets in your notes.").foregroundStyle(theme.secondaryColor).multilineTextAlignment(.center)
            Button("Unlock") { Task { await model.unlock(notes: store.notes) } }
                .buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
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
            ForEach(order, id: \.self) { noteID in
                Section(groups[noteID]?.first?.noteTitle ?? "Note") {
                    ForEach(groups[noteID] ?? []) { f in row(f) }
                }
            }
        }
    }

    private func row(_ f: VaultModel.Finding) -> some View {
        let shown = model.revealed.contains(f.id)
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: f.hit.kind.icon).frame(width: 20).foregroundStyle(theme.accentColor)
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
            Button { selection = f.noteID } label: { Image(systemName: "arrow.right.circle") }
                .buttonStyle(.borderless).help("Open the note")
        }
        .padding(.vertical, 2)
    }
}
