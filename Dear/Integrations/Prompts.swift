import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

/// The Prompts board: tabs for each prompt, the instructions, the ten project menus, and the compiled prompt.
struct PromptsBoard: View {
    @Environment(NoteStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(ClipboardStore.self) private var clipboard
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    @Environment(\.bloodPalette) private var palette
    let folder: String
    @State private var selected: UUID?
    @State private var title = ""
    @State private var instructions = ""
    @State private var context: [PromptProject.ContextItem] = []
    @State private var source = false
    @State private var loaded: UUID?
    @State private var loadedBody = ""
    @State private var copied = false
    @State private var openSheet: ComponentID?
    @State private var identities = PromptCatalog.Identities.empty
    @State private var status = ""
    @State private var memo = NoteMemo<Row>()
    @State private var modelOptions: [PromptAI.Option] = []
    @State private var installedCLIs: Set<String> = []
    @State private var providerModels: [String: [String]] = [:]
    @State private var pickedModel = ""
    @State private var contextURL = ""
    @State private var askingURL = false
    @State private var pickingContext = false

    private struct Row: Identifiable {
        let id: UUID
        let title: String
    }

    private static let wideWidth: CGFloat = 280 + 320 + 14 + 2 * 16

    private var prompts: [Row] {
        let inFolder = store.ordered.filter { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }
        let read = inFolder.map { note -> Row in
            let body = store.currentBody(note.id)
            return memo.value(for: note, body: body) {
                Row(id: note.id, title: PromptProject.read(title: note.title, body: body).title)
            }
        }
        return read.sorted { $0.title.localizedCompare($1.title) == .orderedAscending }
    }

    private var selectedBody: String { selected.map { store.currentBody($0) } ?? "" }
    private var config: [String: Any] { selected.map { store.prompts.config(for: $0) } ?? PromptCatalog.clone() }
    private var compiled: String {
        PromptProject.compile(config: config, title: title.isEmpty ? PromptTemplate.untitled : title, body: instructions, context: context, identities: identities)
    }
    private var missing: [String] {
        guard let selected else { return [] }
        return PromptCatalog.missingRequired(config, hasSecret: store.prompts.hasSecrets(for: selected), catalog: PromptCatalog.catalog(for: identities))
    }
    private var visibleModelOptions: [PromptAI.Option] {
        let current = pickedModel.isEmpty ? PromptCatalog.string(config, "model.model_id") : pickedModel
        if current.isEmpty || modelOptions.contains(where: { $0.id == current }) { return modelOptions }
        return modelOptions + [PromptAI.Option(id: current, label: current, source: "Saved")]
    }

    @ViewBuilder
    private var connectAIControl: some View {
        #if os(macOS)
        SettingsLink {
            Text("Connect AI in Settings")
        }
        .accessibilityLabel("Connect AI in Settings")
        #else
        Button("Connect AI in Settings") {
            NotificationCenter.default.post(name: Notification.Name("dearOpenSettings"), object: "ai")
        }
        .accessibilityLabel("Connect AI in Settings")
        #endif
    }

    private func rememberPickedModel(_ value: String) {
        pickedModel = value
        guard let selected, !value.isEmpty else { return }
        var next = config
        PromptCatalog.set(&next, "model.model_id", value)
        store.prompts.saveConfig(selected, next)
    }

    private func syncPickedModel() {
        let saved = PromptCatalog.string(config, "model.model_id")
        if !saved.isEmpty { pickedModel = saved }
        else if pickedModel.isEmpty, let first = visibleModelOptions.first { rememberPickedModel(first.id) }
    }
    private var line: Color { theme.textColor.opacity(0.22) }
    private var muted: Color { theme.textColor.opacity(0.72) }

    var body: some View {
        let all = prompts
        VStack(spacing: 0) {
            #if os(macOS)
            if let openSheet, let selected {
                PromptComponentSheet(componentID: openSheet.id, noteID: selected, identities: identities, asPage: true) {
                    self.openSheet = nil
                }
                .environment(store)
                .environment(settings)
                .environment(clipboard)
            } else {
                board(all)
            }
            #else
            board(all)
            #endif
        }
        .foregroundStyle(theme.textColor)
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .onAppear {
            loadSelected()
            #if os(macOS)
            identities = PromptIdentities.detect()
            installedCLIs = Set(PromptAI.cliRoutes.map(\.binary).filter { PromptIdentities.which($0) != nil })
            #endif
            Task { await refreshModels() }
            syncPickedModel()
        }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("dearAICredentialsChanged"))) { _ in
            Task { await refreshModels() }
        }
        .onChange(of: selected) { _, _ in
            loadSelected()
            pickedModel = PromptCatalog.string(config, "model.model_id")
            syncPickedModel()
        }
        .onChange(of: selectedBody) { _, body in
            guard body != loadedBody else { return }
            loadSelected()
        }
        .onChange(of: all.map(\.id)) { _, ids in
            if selected == nil || !ids.contains(selected!) { selected = ids.first }
        }
        .onChange(of: title) { _, value in
            nameEmptyPrompt(value)
        }
        #if os(iOS)
        .sheet(item: $openSheet) { item in
            if let selected {
                PromptComponentSheet(componentID: item.id, noteID: selected, identities: identities)
                    .environment(store)
                    .environment(settings)
                    .environment(clipboard)
            }
        }
        #endif
    }

    @ViewBuilder
    private func board(_ all: [Row]) -> some View {
        toolbar
        tabBar(all)
        GeometryReader { geo in
            if geo.size.width >= Self.wideWidth {
                HStack(alignment: .top, spacing: 14) {
                    panel(fill: true) { editor }
                    panel(fill: true) { preview }.frame(width: 320)
                }
                .padding(16)
            } else {
                ScrollView {
                    VStack(spacing: 14) {
                        panel(fill: false) { editor }
                        panel(fill: false) { preview }
                    }
                    .padding(16)
                }
            }
        }
        toolDock
    }

    private var toolbar: some View {
        let lines = PromptCatalog.summaries(config)
        return VStack(alignment: .leading, spacing: 8) {
            #if os(macOS)
            promptOptionGroups(lines)
            #else
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), alignment: .leading, spacing: 8) {
                ForEach(PromptCatalog.pills(PromptCatalog.catalog(for: identities)), id: \.componentID) { component in
                    let id = component["id"] as? String ?? ""
                    let count = missing.filter { key in
                        PromptCatalog.sheetGroups(id, catalog: PromptCatalog.catalog(for: identities)).contains { group in
                            PromptCatalog.dicts(group["fields"]).contains { ($0["key"] as? String) == key }
                        }
                    }.count
                    Button {
                        openMenus(id)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(component["label"] as? String ?? id).font(.system(size: 12, weight: .heavy)).lineLimit(1).minimumScaleFactor(0.7)
                            Text(lines[id] ?? "").font(.system(size: 11)).foregroundStyle(muted).lineLimit(1)
                            if count > 0 { Text("\(count)").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.accentColor) }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .designTile()
                    }
                    .buttonStyle(.plain)
                }
            }
            #endif
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
    }

    private var toolDock: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                #if os(macOS)
                Button(action: launch) { Label("Launch", systemImage: "paperplane.fill") }.buttonStyle(PromptsButtonStyle()).disabled(selected == nil)
                #else
                Button { status = "Launch runs on the Mac." } label: { Label("Launch", systemImage: "paperplane.fill") }.buttonStyle(PromptsButtonStyle()).disabled(selected == nil)
                #endif
                Button(action: optimize) { Label("Optimize", systemImage: "sparkles") }.buttonStyle(PromptsButtonStyle()).disabled(selected == nil || modelOptions.isEmpty)
                Picker("Optimize model", selection: $pickedModel) {
                    if visibleModelOptions.isEmpty {
                        Text("No model").tag("")
                    }
                    ForEach(visibleModelOptions) { option in
                        Text(option.label).tag(option.id)
                    }
                }
                .labelsHidden()
                .frame(minWidth: 180)
                .disabled(selected == nil || visibleModelOptions.isEmpty)
                .accessibilityLabel("Optimize model")
                .onChange(of: pickedModel) { _, value in
                    rememberPickedModel(value)
                }
                if modelOptions.isEmpty {
                    connectAIControl
                }
                ButtonGroup {
                    Button { askingURL = true } label: { Label("Add URL", systemImage: "link") }
                        .disabled(selected == nil)
                    if urlCount > 0 {
                        ButtonGroupSeparator()
                        Text("\(urlCount)")
                            .font(.system(size: 12))
                            .foregroundStyle(muted)
                            .padding(.horizontal, 10)
                            .accessibilityLabel("\(urlCount) \(urlCount == 1 ? "URL" : "URLs")")
                    }
                }
                ButtonGroup {
                    Button(action: pickContextFiles) { Label("Add files or folder", systemImage: "folder") }
                        .disabled(selected == nil)
                    if fileCount > 0 {
                        ButtonGroupSeparator()
                        Text("\(fileCount)")
                            .font(.system(size: 12))
                            .foregroundStyle(muted)
                            .padding(.horizontal, 10)
                            .accessibilityLabel("\(fileCount) \(fileCount == 1 ? "file" : "files")")
                    }
                }
                Spacer(minLength: 0)
                if !status.isEmpty { Text(status).font(.system(size: 12)).foregroundStyle(muted) }
            }
            if !context.isEmpty { contextStrip }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .overlay(alignment: .top) { Rectangle().fill(theme.textColor.opacity(0.12)).frame(height: 1) }
        .fileImporter(isPresented: $pickingContext, allowedContentTypes: [.item, .folder], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { addContextURLs(urls) }
        }
        .alert("Add URL", isPresented: $askingURL) {
            TextField("URL", text: $contextURL)
            Button("Add", action: addContextURL)
            Button("Cancel", role: .cancel) { contextURL = "" }
        } message: {
            Text("Enter a URL to add as prompt context.")
        }
    }

    private var urlCount: Int { context.filter { $0.kind == "link" || $0.kind == "api-doc" }.count }
    private var fileCount: Int { context.filter { $0.kind == "document" || $0.kind == "folder" }.count }

    private func tabBar(_ prompts: [Row]) -> some View {
        HStack(spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(prompts) { prompt in
                        tab(prompt)
                    }
                }
                .padding(.horizontal, 8)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Prompts")
            Button(action: { create() }) {
                Image(systemName: "plus").font(.system(size: 13, weight: .semibold)).frame(width: 28, height: 28).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.textColor)
            .help("New prompt")
            .accessibilityLabel("New prompt")
        }
        .padding(.horizontal, 8)
        .padding(.top, 8)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.textColor.opacity(0.12)).frame(height: 1) }
    }

    private func tab(_ prompt: Row) -> some View {
        let selectedTab = selected == prompt.id
        let radius = chrome.geometry.row
        let shape = UnevenRoundedRectangle(topLeadingRadius: radius, topTrailingRadius: radius)
        let name = selectedTab ? (title.isEmpty ? PromptTemplate.untitled : title) : prompt.title
        return HStack(spacing: 4) {
            Button {
                save()
                selected = prompt.id
            } label: {
                Text(verbatim: name)
                    .font(.system(size: 12, weight: selectedTab ? .semibold : .regular))
                    .lineLimit(1)
                    .frame(maxWidth: 160, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(name)
            Button {
                close(prompt.id)
            } label: {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).frame(width: 16, height: 16)
            }
            .buttonStyle(.plain)
            .help("Close tab")
            .accessibilityLabel("Close \(name)")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: 30)
        .background(shape.fill(selectedTab ? theme.backgroundColor : theme.textColor.opacity(0.05)))
        .overlay(shape.stroke(theme.textColor.opacity(selectedTab ? 0.16 : 0.08), lineWidth: 1))
        .designTab(active: selectedTab)
    }

    private func panel<Content: View>(fill: Bool, @ViewBuilder _ content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return content()
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: fill ? .infinity : nil, alignment: .topLeading)
            .background {
                if chrome.flat { Color.clear.designTile() }
                else { shape.fill(theme.backgroundColor).overlay(shape.strokeBorder(line, lineWidth: 1)) }
            }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            if selected == nil {
                Text("No prompts yet. Name Untitled prompt to create one.")
                    .font(.system(size: 13))
                    .foregroundStyle(muted)
            }
            TextField(PromptTemplate.untitled, text: $title)
                .font(.system(size: 28, weight: .heavy))
                .textFieldStyle(.plain)
                .padding(.top, 4)
                .padding(.bottom, 8)
                .overlay(alignment: .bottom) { Rectangle().fill(line).frame(height: 2) }
                .onSubmit { nameEmptyPrompt(title) }
                .accessibilityLabel("Prompt title")
            HStack {
                Button(source ? "Show rendered" : "Show source") { source.toggle() }.buttonStyle(PromptsButtonStyle())
                Spacer()
                if let selected {
                    Button("Delete prompt", role: .destructive) { close(selected) }
                        .buttonStyle(PromptsButtonStyle(tint: .danger))
                }
                Button("Save prompt", action: save).buttonStyle(PromptsButtonStyle()).disabled(selected == nil)
            }
            if source {
                TextEditor(text: $instructions)
                    .font(.system(size: 15, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .padding(12)
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(line, lineWidth: 1))
                    .disabled(selected == nil)
                    .accessibilityLabel("Instructions")
            } else {
                ScrollView {
                    Text(LocalizedStringKey(instructions.isEmpty ? " " : instructions))
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .textSelection(.enabled)
                }
                .padding(12)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(line, lineWidth: 1))
                .accessibilityLabel("Instructions")
            }
        }
    }

    private var contextStrip: some View {
        HStack {
            ForEach(Array(context.enumerated()), id: \.offset) { index, item in
                HStack(spacing: 4) {
                    Text(item.value).font(.system(size: 12)).lineLimit(1)
                    Button("×") { context.remove(at: index) }.buttonStyle(.plain)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .designTile()
            }
        }
    }

    private func addContextURL() {
        let value = contextURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard selected != nil, !value.isEmpty else { return }
        context.append(PromptProject.ContextItem(kind: "link", value: value))
        contextURL = ""
        save()
    }

    private func pickContextFiles() {
        #if os(macOS)
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Add"
        panel.message = "Choose files or a folder to add as prompt context."
        guard panel.runModal() == .OK else { return }
        addContextURLs(panel.urls)
        #else
        pickingContext = true
        #endif
    }

    private func addContextURLs(_ urls: [URL]) {
        for url in urls {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            let name = url.lastPathComponent
            guard !name.isEmpty else { continue }
            var isDirectory: ObjCBool = false
            let folder = url.hasDirectoryPath || (FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue)
            let kind = folder ? "folder" : "document"
            if context.contains(where: { $0.kind == kind && $0.value == name }) { continue }
            context.append(PromptProject.ContextItem(kind: kind, value: name))
        }
        save()
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("COMPILED PROMPT").font(.system(size: 12, weight: .heavy)).tracking(0.96)
            if !missing.isEmpty {
                Text("\(missing.count) required \(missing.count == 1 ? "field is" : "fields are") still empty.")
                    .font(.system(size: 13))
                    .foregroundStyle(muted)
            }
            ScrollView {
                Text(verbatim: compiled)
                    .font(.system(size: 13, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .padding(12)
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(line, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            .accessibilityLabel("Compiled prompt")
            Button(copied ? "Copied" : "Copy", action: copy)
                .buttonStyle(PromptsButtonStyle(tint: .accent, wide: true))
                .disabled(selected == nil || compiled.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    private func loadSelected() {
        guard let selected, let note = store.note(selected) else {
            title = PromptTemplate.untitled; instructions = ""; context = []; loaded = nil; loadedBody = ""; return
        }
        let body = store.currentBody(selected)
        let noteRead = PromptProject.read(title: note.title, body: body)
        title = noteRead.title
        instructions = noteRead.instructions
        context = noteRead.context
        loaded = selected
        loadedBody = body
        if store.prompts.projects[selected] == nil { store.prompts.saveConfig(selected, PromptCatalog.clone()) }
    }

    private func save() {
        guard let selected else { return }
        let body = PromptProject.body(title: title, instructions: instructions, context: context)
        loadedBody = body
        store.replaceBody(selected, with: body)
    }

    private func create(named name: String = PromptTemplate.untitled) {
        save()
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? PromptTemplate.untitled : trimmed
        let body = PromptProject.body(title: finalName, instructions: "")
        guard let id = store.createNamed(in: folder, body: body, name: finalName) else { return }
        store.prompts.saveConfig(id, PromptCatalog.clone())
        loaded = nil
        title = finalName
        selected = id
    }

    private func nameEmptyPrompt(_ value: String) {
        guard selected == nil else { return }
        let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name != PromptTemplate.untitled else { return }
        create(named: name)
    }

    private func close(_ id: UUID) {
        if selected == id { save() }
        store.trash(id)
        if selected == id { selected = nil }
    }

    #if os(macOS)
    private func promptOptionGroups(_ lines: [String: String]) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), alignment: .leading, spacing: 8) {
            ForEach(PromptCatalog.pills(PromptCatalog.catalog(for: identities)), id: \.componentID) { component in
                let id = component["id"] as? String ?? ""
                let label = component["label"] as? String ?? id
                let choice = (lines[id] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let chosen = !choice.isEmpty && choice.lowercased() != "none"
                ButtonGroup {
                    Button {
                        openMenus(id)
                    } label: {
                        Label(label, systemImage: promptOptionIcon(id))
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if chosen {
                        ButtonGroupSeparator()
                        Button {
                            openMenus(id)
                        } label: {
                            Text(choice)
                                .font(.system(size: 12))
                                .foregroundStyle(muted)
                                .lineLimit(1)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(chosen ? "\(label), \(choice)" : label)
            }
        }
    }

    private func promptOptionIcon(_ id: String) -> String {
        switch id {
        case "scm": "externaldrive"
        case "auth": "person.2"
        case "ui": "paintbrush"
        case "data": "cylinder"
        case "quality": "checkmark.seal"
        case "ship": "shippingbox"
        case "integrations": "puzzlepiece"
        case "logs": "doc.text"
        case "docs": "doc.on.doc"
        case "env": "list.bullet.rectangle"
        default: "square.grid.2x2"
        }
    }
    #endif

    private func openMenus(_ id: String) {
        save()
        if selected == nil { create(named: title) }
        guard selected != nil else { return }
        openSheet = ComponentID(id: id)
    }

    private func copy() {
        save()
        let text = compiled
        clipboard.copy(ClipboardEntry(id: UUID(), text: text, image: nil, date: Date()))
        copied = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            copied = false
        }
    }

    #if os(macOS)
    private func launch() {
        save()
        guard let selected else { return }
        do {
            let folder = try PromptLaunch.run(title: title, prompt: compiled, config: config, secrets: store.prompts, noteID: selected, identities: identities)
            status = "Launched \(folder.lastPathComponent)"
        } catch {
            status = error.localizedDescription
        }
    }
    #endif

    private func refreshModels() async {
        var keys: [String: String] = [:]
        var models: [String: [String]] = [:]
        for provider in AICredentialSync.providers {
            let key = AICredentialSync.key(provider)
            keys[provider] = key
            if !key.isEmpty { models[provider] = await PromptOptimize.listModels(provider: provider, key: key) }
        }
        providerModels = models
        modelOptions = PromptAI.options(installed: installedCLIs, keys: keys, models: models)
        syncPickedModel()
    }

    private func optimize() {
        save()
        guard let selected else { return }
        status = "Optimizing…"
        Task {
            do {
                let rewritten = try await PromptOptimize.run(compiled: compiled, config: config)
                let body = PromptProject.body(title: "\(title) optimized", instructions: rewritten, context: [PromptProject.ContextItem(kind: "document", value: "Reference context")])
                    + "\n## Reference context\n\n\(compiled)\n"
                guard let id = store.createNamed(in: folder, body: body, name: "\(title) optimized") else { return }
                store.prompts.saveConfig(id, config)
                self.selected = id
                status = "Opened the optimized prompt"
            } catch {
                status = error.localizedDescription
            }
        }
    }
}

private struct ComponentID: Identifiable {
    var id: String
}

private struct PromptComponentSheet: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dearTheme) private var theme
    let componentID: String
    let noteID: UUID
    let identities: PromptCatalog.Identities
    var asPage = false
    private var muted: Color { theme.textColor.opacity(0.72) }
    var onClose: (() -> Void)? = nil
    @State private var draft: [String: Any] = [:]
    @State private var currentID: String

    init(componentID: String, noteID: UUID, identities: PromptCatalog.Identities, asPage: Bool = false, onClose: (() -> Void)? = nil) {
        self.componentID = componentID
        self.noteID = noteID
        self.identities = identities
        self.asPage = asPage
        self.onClose = onClose
        _currentID = State(initialValue: componentID)
    }

    private func closePage() {
        store.prompts.saveConfig(noteID, draft)
        if let onClose { onClose() } else { dismiss() }
    }

    private var catalog: [String: Any] { PromptCatalog.catalog(for: identities) }
    private var components: [[String: Any]] { PromptCatalog.pills(catalog) }
    private var component: [String: Any] {
        PromptCatalog.dicts(catalog["components"]).first { ($0["id"] as? String) == currentID } ?? [:]
    }

    var body: some View {
        ThemedRoot {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    if asPage {
                        Button("Back") { closePage() }
                            .buttonStyle(PromptsButtonStyle())
                    }
                    Text(component["label"] as? String ?? "Settings").font(.system(size: 18, weight: .heavy))
                    Spacer()
                    Button("Done") { closePage() }
                    .buttonStyle(PromptsButtonStyle(tint: .accent))
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 8)
                if !asPage {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
                        ForEach(components, id: \.componentID) { item in
                            let id = item["id"] as? String ?? ""
                            Button(item["label"] as? String ?? id) { currentID = id }
                                .buttonStyle(PromptsButtonStyle(tint: id == currentID ? .accent : .plain))
                        }
                    }
                    .padding(.horizontal, 20)
                }
                Text(component["description"] as? String ?? "")
                    .font(.system(size: 13))
                    .foregroundStyle(theme.textColor.opacity(0.72))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 10)
                if asPage {
                    ScrollView { settingsGroups.padding(20) }
                } else {
                    settingsGroups
                        .padding(20)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .foregroundStyle(theme.textColor)
            .background(theme.backgroundColor)
        }
        .onAppear { draft = store.prompts.config(for: noteID) }
        #if os(macOS)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        #else
        .presentationDetents([.large])
        #endif
    }

    @ViewBuilder private var settingsGroups: some View {
        let groups = PromptCatalog.sheetGroups(currentID, catalog: catalog).filter { PromptCatalog.evaluate(PromptCatalog.dict($0["visible_when"]), draft) }
        #if os(macOS)
        HStack(alignment: .top, spacing: 16) {
            ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                groupColumn(group)
            }
        }
        #else
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 16, alignment: .top)], alignment: .leading, spacing: 16) {
            ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                groupColumn(group)
            }
        }
        #endif
    }

    private func groupColumn(_ group: [String: Any]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(group["title"] as? String ?? "").font(.system(size: 12, weight: .heavy))
            if let detail = group["description"] as? String, !detail.isEmpty {
                Text(detail).font(.system(size: 12)).foregroundStyle(theme.textColor.opacity(0.72))
            }
            ForEach(Array(PromptCatalog.dicts(group["fields"]).enumerated()), id: \.offset) { _, field in
                if PromptCatalog.evaluate(PromptCatalog.dict(field["visible_when"]), draft) {
                    fieldView(field)
                }
            }
            #if os(macOS)
            ForEach(Array(PromptCatalog.dicts(group["links"]).enumerated()), id: \.offset) { _, link in
                if (link["kind"] as? String) == "oauth_helper", let provider = link["provider"] as? String {
                    Button(link["label"] as? String ?? "Sign in") {
                        Task { try? await PromptOAuth.start(provider: provider, noteID: noteID, store: store.prompts) }
                    }
                }
            }
            #endif
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    @ViewBuilder private func fieldView(_ field: [String: Any]) -> some View {
        let key = field["key"] as? String ?? ""
        let label = field["label"] as? String ?? key
        let kind = field["kind"] as? String ?? "text"
        switch kind {
        case "secret":
            SecureField(label, text: secretBinding(key))
        case "boolean":
            Toggle(label, isOn: boolBinding(key))
        case "select":
            if asPage {
                choiceGroup(label: label, key: key, field: field, multiple: false)
            } else {
                Picker(label, selection: stringBinding(key)) {
                    ForEach(options(field), id: \.self) { Text($0.label).tag($0.id) }
                }
            }
        case "multiselect":
            if asPage {
                choiceGroup(label: label, key: key, field: field, multiple: true)
            } else {
                VStack(alignment: .leading) {
                    Text(label).font(.system(size: 12, weight: .heavy))
                    ForEach(options(field), id: \.id) { option in
                        Toggle(option.label, isOn: listContains(key, option.id, exclusive: option.exclusive))
                    }
                }
            }
        case "number":
            Stepper("\(label): \(PromptCatalog.int(draft, key))", value: intBinding(key))
        case "color":
            TextField(label, text: stringBinding(key))
        case "envlist":
            envList(key, label)
        case "list":
            TextField(label, text: listBinding(key), axis: .vertical)
        default:
            if key == "ui.theme" {
                VStack(alignment: .leading) {
                    if asPage {
                        choiceGroup(label: label, key: key, field: field, multiple: false)
                    } else {
                        Picker(label, selection: stringBinding(key)) {
                            ForEach(options(field), id: \.self) { Text($0.label).tag($0.id) }
                        }
                    }
                    Text(PromptCatalog.theme(PromptCatalog.string(draft, key))["summary"] as? String ?? "")
                        .font(.system(size: 12))
                }
            } else {
                TextField(label, text: stringBinding(key))
            }
        }
    }

    private func choiceGroup(label: String, key: String, field: [String: Any], multiple: Bool) -> some View {
        let items = options(field)
        let selected = multiple ? Set(PromptCatalog.list(draft, key)) : Set([PromptCatalog.string(draft, key)])
        return VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 12, weight: .heavy))
            ForEach(items, id: \.id) { option in
                let on = selected.contains(option.id)
                ButtonGroup {
                    Button {
                        if multiple {
                            listContains(key, option.id, exclusive: option.exclusive).wrappedValue.toggle()
                        } else {
                            PromptCatalog.set(&draft, key, option.id)
                        }
                    } label: {
                        Label(option.label, systemImage: on ? "checkmark.circle.fill" : "circle")
                            .font(.system(size: 12, weight: on ? .semibold : .regular))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    if on {
                        ButtonGroupSeparator()
                        Text("Selected")
                            .font(.system(size: 12))
                            .foregroundStyle(muted)
                            .padding(.horizontal, 10)
                    }
                }
            }
        }
    }

    private func options(_ field: [String: Any]) -> [Option] {
        PromptCatalog.dicts(field["options"]).map {
            Option(id: $0["id"] as? String ?? "", label: $0["label"] as? String ?? "", exclusive: $0["exclusive"] as? Bool ?? false)
        }
    }

    private struct Option: Hashable { var id: String; var label: String; var exclusive: Bool }

    private func stringBinding(_ key: String) -> Binding<String> {
        Binding(get: { PromptCatalog.string(draft, key) }, set: { PromptCatalog.set(&draft, key, $0) })
    }
    private func boolBinding(_ key: String) -> Binding<Bool> {
        Binding(get: { PromptCatalog.bool(draft, key) }, set: { PromptCatalog.set(&draft, key, $0) })
    }
    private func intBinding(_ key: String) -> Binding<Int> {
        Binding(get: { PromptCatalog.int(draft, key) }, set: { PromptCatalog.set(&draft, key, $0) })
    }
    private func listBinding(_ key: String) -> Binding<String> {
        Binding(get: { PromptCatalog.list(draft, key).joined(separator: "\n") }, set: { PromptCatalog.set(&draft, key, $0.split(separator: "\n").map(String.init)) })
    }
    private func secretBinding(_ key: String) -> Binding<String> {
        Binding(get: { store.prompts.secret(noteID: noteID, path: key) }, set: { store.prompts.saveSecret(noteID: noteID, path: key, value: $0) })
    }
    private func listContains(_ key: String, _ id: String, exclusive: Bool) -> Binding<Bool> {
        Binding(get: { PromptCatalog.list(draft, key).contains(id) }, set: { on in
            var next = PromptCatalog.list(draft, key)
            if on {
                next = exclusive ? [id] : next.filter { $0 != id } + [id]
                if !exclusive { next.removeAll { item in optionsFor(key).first { $0.id == item }?.exclusive == true } }
            } else {
                next.removeAll { $0 == id }
            }
            PromptCatalog.set(&draft, key, next)
        })
    }
    private func optionsFor(_ key: String) -> [Option] {
        for (_, field) in PromptCatalog.fields(catalog) where (field["key"] as? String) == key {
            return options(field)
        }
        return []
    }

    @ViewBuilder private func envList(_ key: String, _ label: String) -> some View {
        let rows = PromptCatalog.dicts(PromptCatalog.get(draft, key))
        VStack(alignment: .leading) {
            Text(label).font(.system(size: 12, weight: .heavy))
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                HStack {
                    TextField("Name", text: envName(key, index))
                    if row["secret"] as? Bool == true {
                        SecureField("Secret", text: secretBinding("env.\(row["name"] as? String ?? "")"))
                    } else {
                        TextField("Value", text: envValue(key, index))
                    }
                    Toggle("Secret", isOn: envSecret(key, index))
                }
            }
            Button("Add variable") {
                var next = rows
                next.append(["name": "", "value": "", "secret": false])
                PromptCatalog.set(&draft, key, next)
            }
        }
    }

    private func envName(_ key: String, _ index: Int) -> Binding<String> {
        Binding(get: {
            PromptCatalog.dicts(PromptCatalog.get(draft, key))[safe: index]?["name"] as? String ?? ""
        }, set: { value in
            var rows = PromptCatalog.dicts(PromptCatalog.get(draft, key))
            guard rows.indices.contains(index) else { return }
            rows[index]["name"] = value
            PromptCatalog.set(&draft, key, rows)
        })
    }
    private func envValue(_ key: String, _ index: Int) -> Binding<String> {
        Binding(get: {
            PromptCatalog.dicts(PromptCatalog.get(draft, key))[safe: index]?["value"] as? String ?? ""
        }, set: { value in
            var rows = PromptCatalog.dicts(PromptCatalog.get(draft, key))
            guard rows.indices.contains(index) else { return }
            rows[index]["value"] = value
            PromptCatalog.set(&draft, key, rows)
        })
    }
    private func envSecret(_ key: String, _ index: Int) -> Binding<Bool> {
        Binding(get: {
            PromptCatalog.dicts(PromptCatalog.get(draft, key))[safe: index]?["secret"] as? Bool ?? false
        }, set: { value in
            var rows = PromptCatalog.dicts(PromptCatalog.get(draft, key))
            guard rows.indices.contains(index) else { return }
            rows[index]["secret"] = value
            if value { rows[index]["value"] = NSNull() }
            PromptCatalog.set(&draft, key, rows)
        })
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

private extension Dictionary where Key == String, Value == Any {
    var componentID: String { self["id"] as? String ?? "" }
}

/// Joined buttons, with an optional separator before a trailing choice.
struct ButtonGroup<Content: View>: View {
    @Environment(\.dearTheme) private var theme
    @ViewBuilder var content: Content

    var body: some View {
        HStack(spacing: 0) { content }
            .buttonStyle(ButtonGroupButtonStyle())
            .background(theme.backgroundColor.opacity(0.72), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(theme.textColor.opacity(0.16), lineWidth: 1))
    }
}

struct ButtonGroupSeparator: View {
    @Environment(\.dearTheme) private var theme

    var body: some View {
        Rectangle()
            .fill(theme.textColor.opacity(0.16))
            .frame(width: 1)
            .frame(maxHeight: .infinity)
            .padding(.vertical, 6)
    }
}

private struct ButtonGroupButtonStyle: ButtonStyle {
    @Environment(\.dearTheme) private var theme
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .frame(minHeight: 30)
            .contentShape(Rectangle())
            .opacity(enabled ? (configuration.isPressed ? 0.75 : 1) : 0.45)
            .foregroundStyle(theme.textColor)
    }
}

/// The web board's capsule buttons.
private struct PromptsButtonStyle: ButtonStyle {
    enum Tint { case plain, accent, danger }
    var tint: Tint = .plain
    var wide = false
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    @Environment(\.isEnabled) private var enabled

    private static let danger = Color(hex: "9D1717")

    @ViewBuilder func makeBody(configuration: Configuration) -> some View {
        if chrome.flat && tint != .danger {
            configuration.label
                .font(.system(size: 12.3, weight: .semibold))
                .frame(maxWidth: wide ? .infinity : nil)
                .designButtonFace(primary: tint == .accent, pressed: configuration.isPressed)
        } else {
            capsule(configuration)
        }
    }

    private func capsule(_ configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12.3, weight: .semibold))
            .foregroundStyle(tint == .plain ? theme.textColor : Color.white)
            .padding(.horizontal, 11.25)
            .padding(.vertical, 5.7)
            .frame(maxWidth: wide ? .infinity : nil, minHeight: 30)
            .background(fill, in: Capsule())
            .overlay(Capsule().strokeBorder(stroke, lineWidth: 1))
            .contentShape(Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
    }

    private var fill: Color {
        switch tint {
        case .plain: theme.backgroundColor.opacity(0.72)
        case .accent: theme.accentColor
        case .danger: Self.danger
        }
    }

    private var stroke: Color {
        switch tint {
        case .plain: theme.textColor.opacity(0.14)
        case .accent: theme.accentColor
        case .danger: Self.danger
        }
    }
}
