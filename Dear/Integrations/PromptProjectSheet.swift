import SwiftUI

/// Shared Project settings dialog. A board pill opens this sheet on that tab.
struct PromptProjectSheet: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dearTheme) private var theme
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let componentID: String
    let noteID: UUID
    let identities: PromptCatalog.Identities
    var onClose: (() -> Void)? = nil
    @State private var draft: [String: Any] = [:]
    @State private var currentID: String
    @State private var revealed: Set<Int> = []

    private let dropGroup: Set<String> = ["repository", "variables", "surfaces", "theme", "checks", "logs", "integrations", "documentation", "providers", "store"]
    private let chipLimit = 6

    init(componentID: String, noteID: UUID, identities: PromptCatalog.Identities, onClose: (() -> Void)? = nil) {
        self.componentID = componentID
        self.noteID = noteID
        self.identities = identities
        self.onClose = onClose
        _currentID = State(initialValue: componentID)
    }

    private var muted: Color { theme.textColor.opacity(0.72) }
    private var catalog: [String: Any] { PromptCatalog.catalog(for: identities) }
    private var pills: [[String: Any]] { PromptCatalog.pills(catalog) }
    private var component: [String: Any] {
        PromptCatalog.dicts(catalog["components"]).first { ($0["id"] as? String) == currentID } ?? [:]
    }
    private var compact: Bool {
        #if os(iOS)
        horizontalSizeClass == .compact
        #else
        false
        #endif
    }
    private var missing: [String] {
        PromptCatalog.missingRequired(draft, hasSecret: store.prompts.hasSecrets(for: noteID), catalog: catalog)
    }

    var body: some View {
        ThemedRoot {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Project").font(.system(size: 18, weight: .heavy))
                    Spacer()
                    Button("Done") { saveAndClose() }
                        .buttonStyle(PromptsButtonStyle(tint: .accent))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                Divider()
                if compact {
                    tabStrip
                    Divider()
                    content
                } else {
                    HStack(alignment: .top, spacing: 0) {
                        tabRail.frame(width: 168)
                        Divider()
                        content
                    }
                }
                Divider()
                Text(missing.isEmpty ? "All required fields are filled." : "\(missing.count) required \(missing.count == 1 ? "field is" : "fields are") still empty.")
                    .font(.system(size: 12))
                    .foregroundStyle(muted)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .foregroundStyle(theme.textColor)
            .background(theme.backgroundColor)
        }
        .onAppear { draft = store.prompts.config(for: noteID) }
        #if os(macOS)
        .frame(minWidth: 860, minHeight: 620)
        #else
        .presentationDetents([.large])
        #endif
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Project")
    }

    private var tabRail: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(pills, id: \.componentID) { item in
                    tabButton(item)
                }
            }
            .padding(8)
        }
    }

    private var tabStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(pills, id: \.componentID) { item in
                    tabButton(item)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
    }

    private func tabButton(_ item: [String: Any]) -> some View {
        let id = item["id"] as? String ?? ""
        let label = item["label"] as? String ?? id
        let on = id == currentID
        let count = missingCount(id)
        return Button {
            currentID = id
        } label: {
            HStack(spacing: 8) {
                Image(systemName: promptSectionIcon(id))
                Text(label).font(.system(size: 12, weight: .semibold))
                if count > 0 {
                    Text("\(count)").font(.system(size: 11, weight: .semibold)).foregroundStyle(theme.accentColor)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .frame(maxWidth: compact ? nil : .infinity, alignment: .leading)
            .background(on ? theme.accentColor.opacity(0.16) : Color.clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var content: some View {
        let groups = PromptCatalog.sheetGroups(currentID, catalog: catalog).filter { PromptCatalog.evaluate(PromptCatalog.dict($0["visible_when"]), draft) }
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(component["description"] as? String ?? "")
                    .font(.system(size: 13))
                    .foregroundStyle(muted)
                ForEach(Array(groups.enumerated()), id: \.offset) { _, group in
                    groupBlock(group)
                }
            }
            .padding(16)
        }
    }

    private func groupBlock(_ group: [String: Any]) -> some View {
        let title = group["title"] as? String ?? ""
        let componentLabel = component["label"] as? String ?? ""
        let fields = PromptCatalog.dicts(group["fields"]).filter { PromptCatalog.evaluate(PromptCatalog.dict($0["visible_when"]), draft) }
        let instructions = group["instructions"] as? [String] ?? []
        let links = PromptCatalog.dicts(group["links"])
        return VStack(alignment: .leading, spacing: 8) {
            if showGroupTitle(title, componentLabel: componentLabel) {
                Text(title).font(.system(size: 12, weight: .heavy))
            }
            if let detail = group["description"] as? String, !detail.isEmpty {
                Text(detail).font(.system(size: 12)).foregroundStyle(muted)
            }
            if !instructions.isEmpty || !links.isEmpty {
                DisclosureGroup("Setup") {
                    ForEach(Array(instructions.enumerated()), id: \.offset) { index, step in
                        Text("\(index + 1). \(step)").font(.system(size: 12)).foregroundStyle(muted)
                    }
                    ForEach(Array(links.enumerated()), id: \.offset) { _, link in
                        linkView(link)
                    }
                }
                .font(.system(size: 12, weight: .semibold))
            }
            fieldStack(fields, groupTitle: title, componentLabel: componentLabel)
        }
    }

    /// Short fields share a row. Theme, density, and other wide fields take the full width, in catalog order.
    private func fieldStack(_ fields: [[String: Any]], groupTitle: String, componentLabel: String) -> some View {
        let columns = compact ? 1 : 2
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(fieldRows(fields, columns: columns).enumerated()), id: \.offset) { _, row in
                if row.count == 1, spans(row[0]) {
                    fieldView(row[0], groupTitle: groupTitle, componentLabel: componentLabel)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(Array(row.enumerated()), id: \.offset) { _, field in
                            fieldView(field, groupTitle: groupTitle, componentLabel: componentLabel)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if row.count < columns {
                            Color.clear.frame(maxWidth: .infinity)
                        }
                    }
                }
            }
        }
    }

    private func fieldRows(_ fields: [[String: Any]], columns: Int) -> [[[String: Any]]] {
        var rows: [[[String: Any]]] = []
        var narrow: [[String: Any]] = []
        func flush() {
            guard !narrow.isEmpty else { return }
            var index = 0
            while index < narrow.count {
                let end = min(index + columns, narrow.count)
                rows.append(Array(narrow[index..<end]))
                index = end
            }
            narrow.removeAll()
        }
        for field in fields {
            if spans(field) {
                flush()
                rows.append([field])
            } else {
                narrow.append(field)
            }
        }
        flush()
        return rows
    }

    private func spans(_ field: [String: Any]) -> Bool {
        span(for: field) > 1
    }

    @ViewBuilder private func linkView(_ link: [String: Any]) -> some View {
        if (link["kind"] as? String) == "oauth_helper", let provider = link["provider"] as? String {
            #if os(macOS)
            Button(link["label"] as? String ?? "Sign in") {
                Task { try? await PromptOAuth.start(provider: provider, noteID: noteID, store: store.prompts) }
            }
            #else
            Text("\(link["label"] as? String ?? "Sign in") runs on the Mac.")
                .font(.system(size: 12))
                .foregroundStyle(muted)
            #endif
        } else if let url = URL(string: link["url"] as? String ?? "") {
            Link(link["label"] as? String ?? url.absoluteString, destination: url)
                .font(.system(size: 12))
        }
    }

    @ViewBuilder private func fieldView(_ field: [String: Any], groupTitle: String, componentLabel: String) -> some View {
        let key = field["key"] as? String ?? ""
        let label = field["label"] as? String ?? key
        let kind = field["kind"] as? String ?? "text"
        let showLabel = label.lowercased() != groupTitle.lowercased() && label.lowercased() != componentLabel.lowercased()
        let help = (field["hint"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? (field["description"] as? String)
        VStack(alignment: .leading, spacing: 4) {
            if key == "ui.theme" {
                themeGallery
            } else if key == "ui.density" {
                densitySamples(label: label, key: key, field: field, showLabel: showLabel)
            } else if kind == "color" || key == "ui.accent_override" {
                accentSwatches(label: label, key: key, field: field, showLabel: showLabel)
            } else if kind == "secret" {
                if showLabel { Text(label).font(.system(size: 12, weight: .heavy)) }
                SecureField(label, text: secretBinding(key))
            } else if kind == "boolean" {
                Toggle(label, isOn: boolBinding(key))
            } else if kind == "select" || kind == "multiselect" {
                choiceField(label: label, key: key, field: field, multiple: kind == "multiselect", showLabel: showLabel)
            } else if kind == "number" {
                if showLabel { Text(label).font(.system(size: 12, weight: .heavy)) }
                Stepper("\(PromptCatalog.int(draft, key))", value: intBinding(key))
                    .accessibilityLabel(label)
            } else if kind == "envlist" {
                envList(key)
            } else if kind == "list" {
                if showLabel { Text(label).font(.system(size: 12, weight: .heavy)) }
                TextField(label, text: listBinding(key), axis: .vertical)
            } else {
                if showLabel { Text(label).font(.system(size: 12, weight: .heavy)) }
                TextField(label, text: stringBinding(key))
            }
            if let help, !help.isEmpty, key != "ui.theme" {
                Text(help)
                    .font(.system(size: 11))
                    .foregroundStyle(muted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var themeGallery: some View {
        let selected = PromptCatalog.string(draft, "ui.theme")
        let density = PromptCatalog.string(draft, "ui.density")
        let accent = PromptCatalog.string(draft, "ui.accent_override")
        return VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: compact ? [GridItem(.flexible())] : [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(PromptCatalog.themes, id: \.themeID) { item in
                    let id = item["id"] as? String ?? ""
                    let on = id == selected
                    Button {
                        PromptCatalog.set(&draft, "ui.theme", id)
                    } label: {
                        PromptThemeSample(theme: item, density: density, accentOverride: accent)
                    }
                    .buttonStyle(.plain)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(on ? theme.accentColor : Color.clear, lineWidth: 2))
                    .accessibilityLabel(item["label"] as? String ?? id)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    private func densitySamples(label: String, key: String, field: [String: Any], showLabel: Bool) -> some View {
        let selected = PromptCatalog.string(draft, key)
        return VStack(alignment: .leading, spacing: 6) {
            if showLabel { Text(label).font(.system(size: 12, weight: .heavy)) }
            HStack(spacing: 8) {
                ForEach(options(field), id: \.id) { option in
                    let on = selected == option.id
                    Button {
                        PromptCatalog.set(&draft, key, option.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            densityPreview(option.id)
                            Text(option.label).font(.system(size: 12, weight: .semibold))
                        }
                        .padding(8)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(on ? theme.accentColor : theme.textColor.opacity(0.16), lineWidth: on ? 2 : 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.label)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        }
    }

    private func densityPreview(_ id: String) -> some View {
        let gap: CGFloat = id == "spacious" ? 8 : id == "comfortable" ? 5 : 2
        let pad: CGFloat = id == "spacious" ? 10 : id == "comfortable" ? 7 : 4
        return VStack(spacing: gap) {
            ForEach(0..<3, id: \.self) { _ in
                Rectangle().fill(theme.textColor.opacity(0.35)).frame(height: 6)
            }
        }
        .padding(pad)
        .frame(width: 72)
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(theme.textColor.opacity(0.16), lineWidth: 1))
    }

    private func accentSwatches(label: String, key: String, field: [String: Any], showLabel: Bool) -> some View {
        let current = PromptCatalog.string(draft, key)
        return VStack(alignment: .leading, spacing: 6) {
            if showLabel { Text(label).font(.system(size: 12, weight: .heavy)) }
            HStack(spacing: 6) {
                Button {
                    PromptCatalog.set(&draft, key, NSNull())
                } label: {
                    Circle().strokeBorder(theme.textColor.opacity(0.3), lineWidth: 1).frame(width: 22, height: 22)
                        .overlay(Circle().stroke(current.isEmpty ? theme.accentColor : Color.clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Theme default")
                ForEach(options(field), id: \.id) { option in
                    Button {
                        PromptCatalog.set(&draft, key, option.id)
                    } label: {
                        Circle().fill(Color(hex: option.id)).frame(width: 22, height: 22)
                            .overlay(Circle().stroke(current.lowercased() == option.id.lowercased() ? theme.accentColor : Color.clear, lineWidth: 2))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(option.label)
                }
                ColorPicker("Custom accent", selection: accentBinding(key), supportsOpacity: false)
                    .labelsHidden()
                    .accessibilityLabel("Custom accent")
            }
        }
    }

    private func choiceField(label: String, key: String, field: [String: Any], multiple: Bool, showLabel: Bool) -> some View {
        let items = filteredOptions(field)
        let useChips = multiple || items.count <= chipLimit
        return VStack(alignment: .leading, spacing: 6) {
            if showLabel { Text(label).font(.system(size: 12, weight: .heavy)) }
            if key == "ui.surfaces" || key == "ui.locale" {
                buttonGroup(items: items, selected: multiple ? Set(PromptCatalog.list(draft, key)) : Set([PromptCatalog.string(draft, key)])) { option in
                    if multiple {
                        listContains(key, option.id, exclusive: option.exclusive).wrappedValue.toggle()
                    } else {
                        PromptCatalog.set(&draft, key, option.id)
                    }
                }
            } else if useChips {
                chipWrap(items: items, selected: multiple ? Set(PromptCatalog.list(draft, key)) : Set([PromptCatalog.string(draft, key)])) { option in
                    if multiple {
                        listContains(key, option.id, exclusive: option.exclusive).wrappedValue.toggle()
                    } else {
                        PromptCatalog.set(&draft, key, option.id)
                    }
                }
            } else {
                Picker(label, selection: stringBinding(key)) {
                    ForEach(items, id: \.self) { Text($0.label).tag($0.id) }
                }
                .labelsHidden()
                .accessibilityLabel(label)
            }
        }
    }

    @ViewBuilder private func envList(_ key: String) -> some View {
        let rows = PromptCatalog.dicts(PromptCatalog.get(draft, key))
        VStack(alignment: .leading, spacing: 8) {
            if rows.isEmpty {
                Button("Add variable") { addEnv(key, rows) }
                    .buttonStyle(PromptsButtonStyle())
            } else {
                ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                    HStack {
                        TextField("Name", text: envName(key, index))
                        if row["secret"] as? Bool == true && !revealed.contains(index) {
                            SecureField("Secret", text: secretBinding("env.\(row["name"] as? String ?? "")"))
                        } else if row["secret"] as? Bool == true {
                            TextField("Secret", text: secretBinding("env.\(row["name"] as? String ?? "")"))
                        } else {
                            TextField("Value", text: envValue(key, index))
                        }
                        Toggle("Secret", isOn: envSecret(key, index)).labelsHidden().accessibilityLabel("Secret")
                        if row["secret"] as? Bool == true {
                            Button(revealed.contains(index) ? "Hide" : "Show") {
                                if revealed.contains(index) { revealed.remove(index) } else { revealed.insert(index) }
                            }
                            .accessibilityLabel(revealed.contains(index) ? "Hide secret" : "Show secret")
                        }
                        Button("×") { removeEnv(key, index) }.accessibilityLabel("Remove variable")
                    }
                }
                Button("Add variable") { addEnv(key, rows) }
                    .buttonStyle(PromptsButtonStyle())
            }
        }
    }

    private func span(for field: [String: Any]) -> Int {
        let key = field["key"] as? String ?? ""
        let kind = field["kind"] as? String ?? ""
        if compact { return 1 }
        if key == "ui.theme" || key == "ui.density" || key == "ui.accent_override" || key == "ui.locale" || kind == "envlist" || kind == "list" || kind == "multiselect" { return 2 }
        return 1
    }

    private func showGroupTitle(_ title: String, componentLabel: String) -> Bool {
        let value = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return value != componentLabel.lowercased() && !dropGroup.contains(value)
    }

    private func missingCount(_ id: String) -> Int {
        let keys = Set(PromptCatalog.sheetGroups(id, catalog: catalog).flatMap { group in
            PromptCatalog.dicts(group["fields"]).compactMap { $0["key"] as? String }
        })
        return missing.filter { keys.contains($0) }.count
    }

    private func saveAndClose() {
        store.prompts.saveConfig(noteID, draft)
        if let onClose { onClose() } else { dismiss() }
    }

    private func options(_ field: [String: Any]) -> [Option] {
        PromptCatalog.dicts(field["options"]).map {
            Option(id: $0["id"] as? String ?? "", label: $0["label"] as? String ?? "", exclusive: $0["exclusive"] as? Bool ?? false)
        }
    }

    private func filteredOptions(_ field: [String: Any]) -> [Option] {
        let items = options(field)
        guard let source = field["options_from"] as? String, !source.isEmpty else { return items }
        let allowed = Set(PromptCatalog.list(draft, source))
        return items.filter { allowed.contains($0.id) }
    }

    private struct Option: Hashable { var id: String; var label: String; var exclusive: Bool }

    private func chipWrap(items: [Option], selected: Set<String>, pick: @escaping (Option) -> Void) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
            ForEach(items, id: \.id) { option in
                let on = selected.contains(option.id)
                Button(option.label) { pick(option) }
                    .buttonStyle(PromptsButtonStyle(tint: on ? .accent : .plain))
                    .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private func buttonGroup(items: [Option], selected: Set<String>, pick: @escaping (Option) -> Void) -> some View {
        HStack(spacing: 6) {
            ForEach(items, id: \.id) { option in
                let on = selected.contains(option.id)
                Button(option.label) { pick(option) }
                    .buttonStyle(PromptsButtonStyle(tint: on ? .accent : .plain, wide: true))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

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
    private func accentBinding(_ key: String) -> Binding<Color> {
        Binding(get: {
            let value = PromptCatalog.string(draft, key)
            return value.isEmpty ? theme.accentColor : Color(hex: value)
        }, set: { PromptCatalog.set(&draft, key, $0.hexString) })
    }
    private func listContains(_ key: String, _ id: String, exclusive: Bool) -> Binding<Bool> {
        Binding(get: { PromptCatalog.list(draft, key).contains(id) }, set: { on in
            var next = PromptCatalog.list(draft, key)
            if on {
                next = exclusive ? [id] : next.filter { $0 != id } + [id]
                if !exclusive { next.removeAll { item in filteredOptionsFor(key).first { $0.id == item }?.exclusive == true } }
            } else {
                next.removeAll { $0 == id }
            }
            PromptCatalog.set(&draft, key, next)
        })
    }
    private func filteredOptionsFor(_ key: String) -> [Option] {
        for (_, field) in PromptCatalog.fields(catalog) where (field["key"] as? String) == key {
            return filteredOptions(field)
        }
        return []
    }

    private func addEnv(_ key: String, _ rows: [[String: Any]]) {
        var next = rows
        next.append(["name": "", "value": "", "secret": false])
        PromptCatalog.set(&draft, key, next)
    }
    private func removeEnv(_ key: String, _ index: Int) {
        var rows = PromptCatalog.dicts(PromptCatalog.get(draft, key))
        guard rows.indices.contains(index) else { return }
        rows.remove(at: index)
        PromptCatalog.set(&draft, key, rows)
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

private struct PromptThemeSample: View {
    let theme: [String: Any]
    let density: String
    let accentOverride: String

    var body: some View {
        let preview = PromptCatalog.dict(theme["preview"]) ?? [:]
        let accent = accentOverride.isEmpty ? color(preview, "accent", fallback: "5B6CFF") : Color(hex: accentOverride)
        let onAccent = color(preview, "on_accent", fallback: "FFFFFF")
        let pad: CGFloat = density == "spacious" ? 28 : density == "comfortable" ? 20 : 12
        let radius = number(preview, "radius", 8)
        let title = theme["label"] as? String ?? ""
        let summary = theme["summary"] as? String ?? ""
        VStack(alignment: .leading, spacing: 8) {
            Text("Nav")
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(onAccent)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(accent, in: RoundedRectangle(cornerRadius: min(number(preview, "control_radius", radius), 12)))
            Text(title).font(.system(size: 22, weight: .heavy)).lineLimit(2)
            Text("Body line").font(.system(size: 22)).foregroundStyle(color(preview, "muted", fallback: "666666"))
            HStack(alignment: .center, spacing: 8) {
                Text(summary)
                    .font(.system(size: 11))
                    .foregroundStyle(color(preview, "muted", fallback: "666666"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Go")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(onAccent)
                    .padding(.horizontal, 12)
                    .frame(height: 32)
                    .background(accent, in: RoundedRectangle(cornerRadius: min(number(preview, "control_radius", radius), 12)))
            }
            .padding(12)
            .background(color(preview, "surface", fallback: "FFFFFF"))
            .overlay(RoundedRectangle(cornerRadius: radius).stroke(color(preview, "border", fallback: "111111"), lineWidth: 1))
        }
        .padding(pad)
        .frame(maxWidth: .infinity, minHeight: 184, alignment: .topLeading)
        .foregroundStyle(color(preview, "text", fallback: "111111"))
        .background(background(preview))
        .overlay(RoundedRectangle(cornerRadius: radius).stroke(color(preview, "border", fallback: "111111"), lineWidth: max(1, number(preview, "border_width", 1))))
        .clipShape(RoundedRectangle(cornerRadius: radius))
        .textCase(preview["uppercase"] as? Bool == true ? .uppercase : nil)
    }

    private func background(_ preview: [String: Any]) -> Color {
        if let list = preview["background"] as? [String], let first = list.first { return Color(hex: first) }
        if let value = preview["background"] as? String { return Color(hex: value) }
        return .white
    }

    private func color(_ preview: [String: Any], _ key: String, fallback: String) -> Color {
        if let value = preview[key] as? String, !value.isEmpty { return Color(hex: String(value.prefix(7))) }
        return Color(hex: fallback)
    }

    private func number(_ preview: [String: Any], _ key: String, _ fallback: CGFloat) -> CGFloat {
        if let value = preview[key] as? Double { return CGFloat(value) }
        if let value = preview[key] as? Int { return CGFloat(value) }
        if let value = preview[key] as? NSNumber { return CGFloat(truncating: value) }
        return fallback
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

private extension Dictionary where Key == String, Value == Any {
    var themeID: String { self["id"] as? String ?? "" }
    var componentID: String { self["id"] as? String ?? "" }
}
