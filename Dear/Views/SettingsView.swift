import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(NoteStore.self) private var store
    @Environment(IntegrationStore.self) private var integrations
    @Environment(SemanticSearchStore.self) private var semantic
    @State private var organizeResult: String?
    @State private var writeToken = ""
    @State private var showToken = false
    @State private var tokenNote = ""
    @State private var confirmRegenerate = false
    @State private var linkCounts: [String: Int] = [:]
    @AppStorage(DearLinkStats.enabledKey) private var countLinks = false
    #if os(macOS)
    @Environment(Updater.self) private var updater
    #endif

    @Environment(\.dearChrome) private var chrome
    @Environment(\.bloodPalette) private var palette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.dearTheme) private var theme

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section("Design System") {
                Picker("Design System", selection: $settings.chromeStyle) {
                    ForEach(ChromeStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                .accessibilityLabel("Design System")
                HStack {
                    ColorPicker("Accent color", selection: Binding(
                        get: { theme.accentColor },
                        set: { settings.accentColor = $0.hexString }
                    ), supportsOpacity: false)
                    Button("Reset") { settings.accentColor = nil }
                        .buttonStyle(.borderless)
                        .disabled(settings.accentColor == nil)
                        .accessibilityLabel("Reset accent color")
                }
                HStack {
                    Text("Opacity")
                    Slider(value: $settings.sectionOpacity, in: SectionOpacity.minimum...SectionOpacity.maximum, step: SectionOpacity.step)
                    Text("\(Int(settings.sectionOpacity))%")
                        .monospacedDigit()
                        .frame(minWidth: 40, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("Opacity")
                .accessibilityValue("\(Int(settings.sectionOpacity)) percent")
                Picker("Apply to", selection: $settings.opacityScope) {
                    ForEach(OpacityScope.allCases) { scope in
                        Text(scope.title).tag(scope)
                    }
                }
                .pickerStyle(.segmented)
                .accessibilityLabel("Opacity scope")
                if reduceTransparency {
                    Text("Reduce Transparency is on, so every section stays solid.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Section("Editor · \(chrome.title)") {
                Picker("Font", selection: $settings.fontName) {
                    ForEach(AppSettings.fontChoices, id: \.self) { Text($0).tag($0) }
                }
                HStack { Text("Size"); Slider(value: $settings.fontSize, in: 11...28, step: 1); Text("\(Int(settings.fontSize))").monospacedDigit() }
                HStack { Text("Line spacing"); Slider(value: $settings.lineSpacing, in: 0...14, step: 1); Text("\(Int(settings.lineSpacing))").monospacedDigit() }
                Button("Reset editor defaults") { settings.resetTypography() }
                    .designAlternative()
            }
            Section("Notes") {
                Picker("Default sort", selection: $settings.sortDirection) {
                    ForEach(SortDirection.allCases) { Text($0.title).tag($0) }
                }
            }
            Section("Semantic Search") {
                @Bindable var semantic = semantic
                Toggle("Search by meaning, related notes, and duplicates", isOn: $semantic.isEnabled)
                Text("On-device Apple Natural Language model (\(SemanticIndexEngine.modelDownloadSize), downloaded by macOS/iOS when turned on). Embeddings stay on this device and are never synced to iCloud.")
                    .font(.caption).foregroundStyle(.secondary)
                if !semantic.statusMessage.isEmpty {
                    Text(semantic.statusMessage).font(.caption).foregroundStyle(.secondary)
                }
                if semantic.isEnabled {
                    HStack {
                        Button("Rebuild Index") {
                            let inputs = store.notes.map { SemanticNoteInput(id: $0.id.uuidString, path: $0.path, title: $0.title, body: $0.body) }
                            Task { await semantic.reconcile(notes: inputs) }
                        }
                        .disabled(semantic.isIndexing)
                        Button("Clear Index") { semantic.clearIndex() }
                            .disabled(semantic.isIndexing)
                    }
                }
            }
            Section("Organization") {
                Toggle("Clean up empty notes", isOn: $settings.cleanEmptyNotes)
                Toggle("Auto archive unread notes", isOn: $settings.autoArchive)
                if settings.autoArchive {
                    Picker("Not read in", selection: $settings.archiveAfterMonths) {
                        ForEach(AppSettings.archiveChoices, id: \.self) { Text(Self.duration($0)).tag($0) }
                    }
                }
                Toggle("Organize notes on startup", isOn: $settings.organizeOnStartup)
                HStack {
                    Button("Organize Now") {
                        organizeResult = store.organize(cleanEmpty: settings.cleanEmptyNotes,
                                                        archiveAfterMonths: settings.autoArchive ? settings.archiveAfterMonths : nil,
                                                        skipFolders: integrations.ownedFolders).summary
                    }
                    .disabled(!settings.cleanEmptyNotes && !settings.autoArchive)
                    if let organizeResult { Text(organizeResult).font(.caption).foregroundStyle(.secondary) }
                }
                Text("Empty notes go to the Trash. Notes you haven't opened or edited in that long move to the \(NoteStore.archiveFolder) folder. Pinned notes and integration folders are left alone.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("AI providers") {
                Text("Optimize uses a saved key, or a command-line tool already signed in on this Mac. Keys stay out of notes and sync through your private iCloud database.")
                    .font(.caption).foregroundStyle(.secondary)
                AIProviderSettings()
            }
            .id("ai-providers")
            Section("Statements") {
                StatementSettingsForm()
            }
            linksSection
            #if os(macOS)
            Section("AI agents (MCP)") {
                AgentServerSettings()
            }
            Section("Updates") {
                if updater.isAvailable {
                    @Bindable var updater = updater
                    Toggle("Check for updates automatically", isOn: $updater.automaticallyChecks)
                    Button("Check Now") { updater.checkForUpdates() }.disabled(!updater.canCheck)
                } else {
                    Text("Updates are off in development builds.").foregroundStyle(.secondary)
                }
            }
            #endif
            Section("Storage") {
                LabeledContent("iCloud sync", value: store.syncStatus)
                if let url = store.rootURL { LabeledContent("Local folder") { Text(url.path).textSelection(.enabled).font(.caption).foregroundStyle(.secondary) } }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(chrome.flat ? .hidden : .automatic)
        .background(chrome.flat ? Color(hex: palette.paper) : Color.clear)
        .onAppear {
            writeToken = DearWriteTokenStore.current()
            linkCounts = DearLinkStats.counts()
        }
        .navigationTitle("Settings")
        #if os(macOS)
        .frame(width: 520, height: 720)
        #endif
    }

    /// The `dear://v1` write token and the local link counters.
    @ViewBuilder private var linksSection: some View {
        Section("Links") {
            LabeledContent("Write token") {
                Text(showToken ? writeToken : String(repeating: "•", count: 12) + String(writeToken.suffix(4)))
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
            }
            HStack {
                Button("Copy") {
                    ClipboardStore.copySecret(writeToken)
                    tokenNote = "Copied. Paste it into the launcher's Dear token setting."
                }
                Button(showToken ? "Hide" : "Show") { showToken.toggle() }
                Button("Regenerate", role: .destructive) { confirmRegenerate = true }
            }
            .confirmationDialog("Regenerate the write token?", isPresented: $confirmRegenerate) {
                Button("Regenerate", role: .destructive) {
                    writeToken = DearWriteTokenStore.regenerate()
                    tokenNote = "New token made. Paste it into each launcher again."
                }
            } message: {
                Text("Launchers that have the old token can't change notes until you paste the new one.")
            }
            if !tokenNote.isEmpty { Text(tokenNote).font(.caption).foregroundStyle(.secondary) }
            Text("Launchers such as Raycast use dear://v1 links. Opening and searching notes needs nothing; creating notes, adding text, and adding Kanban cards need this token. It stays on this device and is not synced to iCloud.")
                .font(.caption).foregroundStyle(.secondary)
            Toggle("Count link use on this device", isOn: $countLinks)
            if countLinks {
                Text(DearLinkStats.names.map { "\($0) \(linkCounts[$0] ?? 0)" }.joined(separator: " · "))
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                Button("Reset Counts") {
                    DearLinkStats.reset()
                    linkCounts = [:]
                }
            }
            #if os(macOS)
            titlesIndexStatus
            #endif
        }
    }

    #if os(macOS)
    @ViewBuilder private var titlesIndexStatus: some View {
        LabeledContent("Launcher index") {
            Text(TitlesIndexWriter.fileURL.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
        }
        if !store.titlesIndex.problem.isEmpty {
            Text(store.titlesIndex.problem).font(.caption).foregroundStyle(.secondary)
            Button("Allow Application Support…") {
                if BookmarksAccess.request() { store.titlesIndex.rewrite(store.titlesIndexSources()) }
            }
        }
        Text("Titles, folders, and kinds of the notes outside the Trash, so a launcher can search without opening Dear. Note text is never written there.")
            .font(.caption).foregroundStyle(.secondary)
    }
    #endif

    static func duration(_ months: Int) -> String {
        if months % 12 == 0 { let y = months / 12; return y == 1 ? "1 year" : "\(y) years" }
        return months == 1 ? "1 month" : "\(months) months"
    }

}

/// Bridge address, read token, and Gmail connect. Settings and the Accounts board share this form.
struct StatementSettingsForm: View {
    @Environment(\.openURL) private var openURL
    @State private var bridgeURL = ""
    @State private var bridgeToken = ""
    @State private var findStatements = false
    @State private var statementNote = ""

    var body: some View {
        Group {
            TextField("Bridge URL", text: $bridgeURL, prompt: Text("https://"))
            SecureField("Read token", text: $bridgeToken)
            Toggle("Find account statements in email", isOn: $findStatements)
            HStack {
                Button("Save") {
                    statementNote = Statements.save(url: bridgeURL, token: bridgeToken, enabled: findStatements) ?? "Saved"
                }
                .designAlternative()
                Button("Connect Gmail") {
                    if let problem = Statements.save(url: bridgeURL, token: bridgeToken, enabled: findStatements) {
                        statementNote = problem
                    } else if let url = Statements.connectURL() {
                        statementNote = "Saved"
                        openURL(url)
                    } else {
                        statementNote = "Add the bridge address and read token first."
                    }
                }
                .designCommitment()
            }
            if !statementNote.isEmpty { Text(statementNote).font(.caption).foregroundStyle(.secondary) }
            Text("Dear matches each tile’s provider, and the last four digits of the account number when you set one. A month is saved only when the message has one amount. The Gmail sign-in stays on the bill service.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .onAppear {
            bridgeURL = Statements.url
            bridgeToken = Statements.token
            findStatements = Statements.enabled
        }
    }
}
