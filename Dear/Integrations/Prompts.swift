import SwiftUI

/// The Prompts board: a prompt list, instructions, the eleven project menus, and the compiled prompt.
struct PromptsBoard: View {
    @Environment(NoteStore.self) private var store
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
    @State private var openComponent: String?
    @State private var identities = PromptCatalog.Identities.empty
    @State private var status = ""
    @State private var memo = NoteMemo<Row>()

    private struct Row: Identifiable {
        let id: UUID
        let title: String
    }

    private static let wideWidth: CGFloat = 220 + 240 + 320 + 2 * 14 + 2 * 16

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
    private var modelBinding: Binding<String> {
        Binding(get: { PromptCatalog.string(config, "model.model_id") }, set: { value in
            guard let selected else { return }
            var next = config
            PromptCatalog.set(&next, "model.model_id", value)
            store.prompts.saveConfig(selected, next)
        })
    }
    private var line: Color { theme.textColor.opacity(0.22) }
    private var muted: Color { theme.textColor.opacity(0.72) }

    var body: some View {
        let all = prompts
        VStack(spacing: 0) {
            toolbar
            GeometryReader { geo in
                if geo.size.width >= Self.wideWidth {
                    HStack(alignment: .top, spacing: 14) {
                        panel(fill: true) { list(all, scrolls: true) }.frame(width: 220)
                        panel(fill: true) { editor }
                        panel(fill: true) { preview }.frame(width: 320)
                    }
                    .padding(16)
                } else {
                    ScrollView {
                        VStack(spacing: 14) {
                            panel(fill: false) { list(all, scrolls: false) }
                            panel(fill: false) { editor }
                            panel(fill: false) { preview }
                        }
                        .padding(16)
                    }
                }
            }
        }
        .foregroundStyle(theme.textColor)
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .onAppear {
            loadSelected()
            #if os(macOS)
            identities = PromptIdentities.detect()
            #endif
        }
        .onChange(of: selected) { _, _ in loadSelected() }
        .onChange(of: selectedBody) { _, body in
            guard body != loadedBody else { return }
            loadSelected()
        }
        .onChange(of: all.map(\.id)) { _, ids in
            if selected == nil || !ids.contains(selected!) { selected = ids.first }
        }
        .sheet(item: Binding(get: { openComponent.map(ComponentID.init) }, set: { openComponent = $0?.id })) { item in
            if let selected {
                PromptComponentSheet(componentID: item.id, noteID: selected, identities: identities)
            }
        }
    }

    private var toolbar: some View {
        let lines = PromptCatalog.summaries(config)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button(copied ? "Copied" : "Copy", action: copy)
                    .buttonStyle(PromptsButtonStyle(tint: .accent))
                    .disabled(selected == nil || compiled.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                #if os(macOS)
                Button("Launch", action: launch).buttonStyle(PromptsButtonStyle()).disabled(selected == nil)
                Button("Optimize", action: optimize).buttonStyle(PromptsButtonStyle()).disabled(selected == nil)
                TextField("claude:sonnet", text: modelBinding)
                    .textFieldStyle(.plain)
                    .frame(width: 140)
                    .accessibilityLabel("Optimize model")
                #else
                Text("Launch and Optimize run on the Mac.").font(.system(size: 12)).foregroundStyle(muted)
                #endif
                Spacer()
                if !status.isEmpty { Text(status).font(.system(size: 12)).foregroundStyle(muted) }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(PromptCatalog.catalog["components"] as? [[String: Any]] ?? [], id: \.componentID) { component in
                        let id = component["id"] as? String ?? ""
                        let count = missing.filter { key in
                            (component["groups"] as? [[String: Any]] ?? []).contains { group in
                                (group["fields"] as? [[String: Any]] ?? []).contains { ($0["key"] as? String) == key }
                            }
                        }.count
                        Button {
                            openComponent = id
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(component["label"] as? String ?? id).font(.system(size: 12, weight: .heavy))
                                Text(lines[id] ?? "").font(.system(size: 11)).foregroundStyle(muted).lineLimit(1)
                                if count > 0 { Text("\(count)").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.accentColor) }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .designTile()
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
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

    @ViewBuilder private func list(_ prompts: [Row], scrolls: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("PROMPTS").font(.system(size: 12, weight: .heavy)).tracking(0.96)
                Spacer()
                Button("New prompt", action: create).buttonStyle(PromptsButtonStyle())
            }
            if prompts.isEmpty {
                Text("No prompts yet. Create one and write the instructions.")
                    .font(.system(size: 13))
                    .foregroundStyle(muted)
                    .padding(.top, 8)
            } else if scrolls {
                ScrollView { rows(prompts) }.scrollIndicators(.never)
            } else {
                rows(prompts)
            }
        }
    }

    private func rows(_ prompts: [Row]) -> some View {
        VStack(spacing: 8) {
            ForEach(prompts) { prompt in
                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                Button { selected = prompt.id } label: {
                    Text(verbatim: prompt.title)
                        .font(.system(size: 14, weight: .semibold))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, minHeight: 30, alignment: .leading)
                        .padding(.horizontal, chrome.flat ? 0 : 12)
                        .background {
                            if !chrome.flat {
                                shape.fill(theme.backgroundColor.opacity(0.72))
                                    .overlay(shape.strokeBorder(selected == prompt.id ? theme.textColor : theme.textColor.opacity(0.14), lineWidth: selected == prompt.id ? 2 : 1))
                            }
                        }
                        .designRow(selected: selected == prompt.id)
                        .contentShape(shape)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var editor: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField(PromptTemplate.untitled, text: $title)
                .font(.system(size: 28, weight: .heavy))
                .textFieldStyle(.plain)
                .padding(.top, 4)
                .padding(.bottom, 8)
                .overlay(alignment: .bottom) { Rectangle().fill(line).frame(height: 2) }
                .disabled(selected == nil)
                .accessibilityLabel("Prompt title")
            HStack {
                Button(source ? "Show rendered" : "Show source") { source.toggle() }.buttonStyle(PromptsButtonStyle())
                Spacer()
                if let selected {
                    Button("Delete prompt", role: .destructive) { store.trash(selected); self.selected = nil }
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
            contextStrip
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
            Button("Add context") {
                context.append(PromptProject.ContextItem(kind: "link", value: "https://"))
            }
            .buttonStyle(PromptsButtonStyle())
            .disabled(selected == nil)
        }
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
            title = ""; instructions = ""; context = []; loaded = nil; loadedBody = ""; return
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

    private func create() {
        let body = PromptProject.body(title: PromptTemplate.untitled, instructions: "")
        guard let id = store.createNamed(in: folder, body: body, name: PromptTemplate.untitled) else { return }
        store.prompts.saveConfig(id, PromptCatalog.clone())
        loaded = nil
        selected = id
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
    #endif
}

private struct ComponentID: Identifiable {
    var id: String
}

private struct PromptComponentSheet: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let componentID: String
    let noteID: UUID
    let identities: PromptCatalog.Identities
    @State private var draft: [String: Any] = [:]

    private var component: [String: Any] {
        (PromptCatalog.catalog(for: identities)["components"] as? [[String: Any]] ?? []).first { ($0["id"] as? String) == componentID } ?? [:]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(component["description"] as? String ?? "").font(.system(size: 13))
                    ForEach(Array(((component["groups"] as? [[String: Any]]) ?? []).enumerated()), id: \.offset) { _, group in
                        if PromptCatalog.evaluate(group["visible_when"] as? [String: Any], draft) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(group["title"] as? String ?? "").font(.system(size: 12, weight: .heavy))
                                ForEach(Array(((group["fields"] as? [[String: Any]]) ?? []).enumerated()), id: \.offset) { _, field in
                                    if PromptCatalog.evaluate(field["visible_when"] as? [String: Any], draft) {
                                        fieldView(field)
                                    }
                                }
                                #if os(macOS)
                                ForEach(Array(((group["links"] as? [[String: Any]]) ?? []).enumerated()), id: \.offset) { _, link in
                                    if (link["kind"] as? String) == "oauth_helper", let provider = link["provider"] as? String {
                                        Button(link["label"] as? String ?? "Sign in") {
                                            Task { try? await PromptOAuth.start(provider: provider, noteID: noteID, store: store.prompts) }
                                        }
                                    }
                                }
                                #endif
                            }
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle(component["label"] as? String ?? "Component")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        store.prompts.saveConfig(noteID, draft)
                        dismiss()
                    }
                }
            }
        }
        .onAppear { draft = store.prompts.config(for: noteID) }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 420)
        #endif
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
            Picker(label, selection: stringBinding(key)) {
                ForEach(options(field), id: \.self) { Text($0.label).tag($0.id) }
            }
        case "multiselect":
            VStack(alignment: .leading) {
                Text(label).font(.system(size: 12, weight: .heavy))
                ForEach(options(field), id: \.id) { option in
                    Toggle(option.label, isOn: listContains(key, option.id, exclusive: option.exclusive))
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
                    Picker(label, selection: stringBinding(key)) {
                        ForEach(options(field), id: \.self) { Text($0.label).tag($0.id) }
                    }
                    Text(PromptCatalog.theme(PromptCatalog.string(draft, key))["summary"] as? String ?? "")
                        .font(.system(size: 12))
                }
            } else {
                TextField(label, text: stringBinding(key))
            }
        }
    }

    private func options(_ field: [String: Any]) -> [Option] {
        (field["options"] as? [[String: Any]] ?? []).map {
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
        for (_, field) in PromptCatalog.fields(PromptCatalog.catalog(for: identities)) where (field["key"] as? String) == key {
            return options(field)
        }
        return []
    }

    @ViewBuilder private func envList(_ key: String, _ label: String) -> some View {
        let rows = PromptCatalog.get(draft, key) as? [[String: Any]] ?? []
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
            ((PromptCatalog.get(draft, key) as? [[String: Any]]) ?? [])[safe: index]?["name"] as? String ?? ""
        }, set: { value in
            var rows = PromptCatalog.get(draft, key) as? [[String: Any]] ?? []
            guard rows.indices.contains(index) else { return }
            rows[index]["name"] = value
            PromptCatalog.set(&draft, key, rows)
        })
    }
    private func envValue(_ key: String, _ index: Int) -> Binding<String> {
        Binding(get: {
            ((PromptCatalog.get(draft, key) as? [[String: Any]]) ?? [])[safe: index]?["value"] as? String ?? ""
        }, set: { value in
            var rows = PromptCatalog.get(draft, key) as? [[String: Any]] ?? []
            guard rows.indices.contains(index) else { return }
            rows[index]["value"] = value
            PromptCatalog.set(&draft, key, rows)
        })
    }
    private func envSecret(_ key: String, _ index: Int) -> Binding<Bool> {
        Binding(get: {
            ((PromptCatalog.get(draft, key) as? [[String: Any]]) ?? [])[safe: index]?["secret"] as? Bool ?? false
        }, set: { value in
            var rows = PromptCatalog.get(draft, key) as? [[String: Any]] ?? []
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
