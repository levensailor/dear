import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(NoteStore.self) private var store
    @Environment(IntegrationStore.self) private var integrations
    @Environment(SemanticSearchStore.self) private var semantic
    @State private var organizeResult: String?
    @State private var bridgeURL = ""
    @State private var bridgeToken = ""
    @State private var findStatements = false
    @State private var statementNote = ""
    @State private var writeToken = ""
    @State private var showToken = false
    @State private var tokenNote = ""
    @State private var confirmRegenerate = false
    @State private var linkCounts: [String: Int] = [:]
    @AppStorage(DearLinkStats.enabledKey) private var countLinks = false
    @Environment(\.openURL) private var openURL
    #if os(macOS)
    @Environment(Updater.self) private var updater
    #endif

    @Environment(\.dearChrome) private var chrome
    @Environment(\.bloodPalette) private var palette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    private var current: Theme? { settings.allThemes.first { $0.id == settings.themeID } }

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
            if settings.chromeStyle.flat {
                Section("Theme") {
                    Text(settings.chromeStyle == .te
                         ? "Teenage Engineering Light and Dark follow System, or the light or dark side of the last Liquid Glass theme."
                         : "Blood Light and Blood Dark follow System, or the light or dark side of the last Liquid Glass theme.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
            Section("Theme") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: 10)], spacing: 10) {
                    swatch(id: AppSettings.systemThemeID, name: "System", bg: .dearLight, fg: .dearDark)
                    ForEach(settings.allThemes) { t in swatch(id: t.id, name: t.name, bg: t, fg: t) }
                }
                if let c = current {
                    if c.isCustom {
                        customEditor(c)
                    } else {
                        Button("Duplicate “\(c.name)” to customize") { settings.duplicate(c) }
                    }
                }
            }
            }
            Section("Editor") {
                Picker("Font", selection: $settings.fontName) {
                    ForEach(AppSettings.fontChoices, id: \.self) { Text($0).tag($0) }
                }
                HStack { Text("Size"); Slider(value: $settings.fontSize, in: 11...28, step: 1); Text("\(Int(settings.fontSize))").monospacedDigit() }
                HStack { Text("Line spacing"); Slider(value: $settings.lineSpacing, in: 0...14, step: 1); Text("\(Int(settings.lineSpacing))").monospacedDigit() }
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
            Section("Statements") {
                TextField("Bridge URL", text: $bridgeURL, prompt: Text("https://"))
                SecureField("Read token", text: $bridgeToken)
                Toggle("Find account statements in email", isOn: $findStatements)
                HStack {
                    Button("Save") {
                        statementNote = Statements.save(url: bridgeURL, token: bridgeToken, enabled: findStatements) ?? "Saved"
                    }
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
                }
                if !statementNote.isEmpty { Text(statementNote).font(.caption).foregroundStyle(.secondary) }
                Text("Dear matches each tile’s provider, and the last four digits of the account number when you set one. A month is saved only when the message has one amount. The Gmail sign-in stays on the bill service.")
                    .font(.caption).foregroundStyle(.secondary)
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
            bridgeURL = Statements.url
            bridgeToken = Statements.token
            findStatements = Statements.enabled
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

    private func swatch(id: String, name: String, bg: Theme, fg: Theme) -> some View {
        Button { settings.themeID = id } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Aa").font(.system(size: 22, weight: .black)).foregroundStyle(fg.accentColor)
                Text(name).font(.system(size: 10, weight: .bold, design: .monospaced)).textCase(.uppercase).tracking(0.6).foregroundStyle(fg.textColor).lineLimit(1)
            }
            .padding(8).frame(maxWidth: .infinity, alignment: .leading)
            .background(Rectangle().fill(bg.backgroundColor))
            .overlay(Rectangle().stroke(settings.themeID == id ? fg.accentColor : fg.textColor.opacity(0.35), lineWidth: settings.themeID == id ? 2 : 1))
        }.buttonStyle(.plain)
    }

    @ViewBuilder private func customEditor(_ c: Theme) -> some View {
        TextField("Name", text: Binding(get: { c.name }, set: { var t = c; t.name = $0; settings.update(t) }))
        Toggle("Dark theme", isOn: Binding(get: { c.isDark }, set: { var t = c; t.isDark = $0; settings.update(t) }))
        ForEach(colorFields, id: \.0) { label, kp in
            ColorPicker(label, selection: Binding(get: { Color(hex: c[keyPath: kp]) }, set: { var t = c; t[keyPath: kp] = $0.hexString; settings.update(t) }))
        }
        Button("Delete this theme", role: .destructive) { settings.deleteCustom(c) }
    }

    private var colorFields: [(String, WritableKeyPath<Theme, String>)] {
        [("Background", \.background), ("Sidebar", \.sidebar), ("Text", \.text), ("Secondary text", \.secondary),
         ("Accent", \.accent), ("Headings", \.heading), ("Code", \.code), ("Code background", \.codeBackground),
         ("Quotes", \.quote), ("Links", \.link), ("Tags", \.tag)]
    }
}
