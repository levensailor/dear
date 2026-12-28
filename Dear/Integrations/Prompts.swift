import SwiftUI

/// The Prompts board, laid out like the web: a prompt list, the template editor, and a field for each `{{name}}`.
/// Copy fills the template in, puts it on the clipboard, and records it in clipboard history.
struct PromptsBoard: View {
    @Environment(NoteStore.self) private var store
    @Environment(ClipboardStore.self) private var clipboard
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    @Environment(\.bloodPalette) private var palette
    let folder: String
    @State private var selected: UUID?
    @State private var title = ""
    @State private var template = ""
    @State private var values: [String: String] = [:]
    @State private var loaded: UUID?
    @State private var loadedBody = ""
    @State private var copied = false
    @State private var memo = NoteMemo<Row>()

    /// One line of the prompt list: its title and how many variables it has.
    private struct Row: Identifiable {
        let id: UUID
        let title: String
        let count: Int
    }

    /// Three columns once the editor keeps 240 points, as the web does above its 1100-pixel breakpoint.
    private static let wideWidth: CGFloat = 220 + 240 + 320 + 2 * 14 + 2 * 16

    /// By title, as the web lists them. Each prompt is read once per version of its note, because every letter typed in the
    /// template redraws the board.
    private var prompts: [Row] {
        let inFolder = store.ordered.filter { !$0.isTrashed && ($0.folder == folder || $0.folder.hasPrefix(folder + "/")) }
        let read = inFolder.map { note -> Row in
            let body = store.currentBody(note.id)
            return memo.value(for: note, body: body) {
                let prompt = PromptTemplate.read(title: note.title, body: body)
                return Row(id: note.id, title: prompt.title, count: PromptTemplate.variables(prompt.template).count)
            }
        }
        return read.sorted { $0.title.localizedCompare($1.title) == .orderedAscending }
    }

    private var names: [String] { PromptTemplate.variables(template) }
    private var filled: String { PromptTemplate.fill(template, values: values) }
    private var selectedBody: String { selected.map { store.currentBody($0) } ?? "" }
    private var line: Color { theme.textColor.opacity(0.22) }
    private var muted: Color { theme.textColor.opacity(0.72) }

    var body: some View {
        let all = prompts
        GeometryReader { geo in
            if geo.size.width >= Self.wideWidth {
                HStack(alignment: .top, spacing: 14) {
                    panel(fill: true) { list(all, scrolls: true) }.frame(width: 220)
                    panel(fill: true) { editor(templateHeight: nil) }
                    panel(fill: true) { ScrollView { fillIn }.scrollIndicators(.never) }.frame(width: 320)
                }
                .padding(16)
            } else {
                ScrollView {
                    VStack(spacing: 14) {
                        panel(fill: false) { list(all, scrolls: false) }
                        panel(fill: false) { editor(templateHeight: 220) }
                        panel(fill: false) { fillIn }
                    }
                    .padding(16)
                }
            }
        }
        .foregroundStyle(theme.textColor)
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .onAppear(perform: loadSelected)
        .onChange(of: selected) { _, _ in loadSelected() }
        .onChange(of: selectedBody) { _, body in
            guard body != loadedBody else { return }
            loadSelected()
        }
        .onChange(of: all.map(\.id)) { _, ids in
            if selected == nil || !ids.contains(selected!) { selected = ids.first }
        }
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

    // MARK: Prompt list

    @ViewBuilder private func list(_ prompts: [Row], scrolls: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("PROMPTS").font(.system(size: 12, weight: .heavy)).tracking(0.96)
                Spacer()
                Button("New prompt", action: create).buttonStyle(PromptsButtonStyle())
            }
            if prompts.isEmpty {
                Text(verbatim: "No prompts yet. Create one and write {{name}} where a value goes.")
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
                let count = prompt.count
                let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
                Button { selected = prompt.id } label: {
                    HStack(spacing: 8) {
                        Text(verbatim: prompt.title)
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: 0)
                        if count > 0 {
                            Text("\(count)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(chrome.flat ? Color(hex: palette.buttonText) : .white)
                                .frame(minWidth: 20, minHeight: 18)
                                .padding(.horizontal, 4)
                                .background(chrome.flat ? Color(hex: palette.button) : theme.accentColor, in: Capsule())
                        }
                    }
                    .padding(.horizontal, chrome.flat ? 0 : 12)
                    .frame(maxWidth: .infinity, minHeight: 30)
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
                .accessibilityLabel(count == 0 ? prompt.title : "\(prompt.title), \(count) \(count == 1 ? "variable" : "variables")")
            }
        }
    }

    // MARK: Editor

    private func editor(templateHeight: CGFloat?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField(PromptTemplate.untitled, text: $title)
                .font(.system(size: 28, weight: .heavy))
                .textFieldStyle(.plain)
                .padding(.top, 4)
                .padding(.bottom, 8)
                .overlay(alignment: .bottom) { Rectangle().fill(line).frame(height: 2) }
                .padding(.bottom, 8)
                .disabled(selected == nil)
                .accessibilityLabel("Prompt title")
            Text(verbatim: "Write {{name}} where a value goes. Each name becomes a field.")
                .font(.system(size: 13))
                .foregroundStyle(muted)
                .padding(.bottom, 12)
            TextEditor(text: $template)
                .font(.system(size: 15, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(12)
                .frame(height: templateHeight)
                .frame(maxHeight: templateHeight == nil ? .infinity : nil)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(line, lineWidth: 1))
                .disabled(selected == nil)
                .accessibilityLabel("Prompt")
            HStack {
                if let selected {
                    Button("Delete prompt", role: .destructive) { store.trash(selected); self.selected = nil }
                        .buttonStyle(PromptsButtonStyle(tint: .danger))
                }
                Spacer()
                Button("Save prompt", action: save).buttonStyle(PromptsButtonStyle()).disabled(selected == nil)
            }
            .padding(.top, 10)
        }
    }

    // MARK: Fill in

    private var fillIn: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("FILL IN").font(.system(size: 12, weight: .heavy)).tracking(0.96)
            if names.isEmpty {
                Text(verbatim: "No {{variables}} in this prompt. Copy sends it as written.")
                    .font(.system(size: 13))
                    .foregroundStyle(muted)
            } else {
                ForEach(names, id: \.self) { name in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: name).font(.system(size: 12, weight: .heavy))
                        HStack(spacing: 6) {
                            TextField("{{" + name + "}}", text: value(for: name))
                                .textFieldStyle(.plain)
                                .font(.system(size: 14))
                                .accessibilityLabel(name)
                            clipMenu(for: name)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(line, lineWidth: 1))
                    }
                }
            }
            Text(verbatim: filled)
                .font(.system(size: 13, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, minHeight: 60, alignment: .topLeading)
                .padding(12)
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(line, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                .padding(.top, 4)
                .accessibilityLabel("Filled prompt")
            Button(copied ? "Copied" : "Copy", action: copy)
                .buttonStyle(PromptsButtonStyle(tint: .accent, wide: true))
                .disabled(selected == nil || filled.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if let selected, clipboard.promptCopy?.note == selected, let result = clipboard.promptResult {
                resultOffer(result)
            }
            if !savedResults.isEmpty {
                DisclosureGroup("Results (\(resultCount))") {
                    Text(verbatim: savedResults)
                        .font(.system(size: 12, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .padding(.top, 6)
                }
                .font(.system(size: 12, weight: .heavy))
                .padding(.top, 4)
            }
        }
    }

    private var savedResults: String { PromptTemplate.results(selectedBody) }
    private var resultCount: Int { savedResults.split(separator: "\n").filter { $0.hasPrefix("### ") }.count }

    private func resultOffer(_ result: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Save as result?").font(.system(size: 13, weight: .heavy))
            Text(verbatim: result)
                .font(.system(size: 12))
                .foregroundStyle(muted)
                .lineLimit(4)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                Button("Dismiss") { clipboard.promptCopy = nil }.buttonStyle(PromptsButtonStyle())
                Spacer()
                Button("Save result") { saveResult(result) }.buttonStyle(PromptsButtonStyle(tint: .accent))
            }
        }
        .padding(12)
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.accentColor, lineWidth: 1.5))
        .accessibilityElement(children: .contain)
    }

    /// The last few copies, newest first. A pick fills the field.
    private func clipMenu(for name: String) -> some View {
        let choices = Array(clipboard.recentTexts.prefix(ClipboardStore.fillChoices))
        return Menu {
            if choices.isEmpty {
                Text("Nothing copied yet")
            }
            ForEach(choices, id: \.self) { text in
                Button(Self.menuLabel(text)) { values[name] = text }
            }
        } label: {
            Image(systemName: "doc.on.clipboard")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(muted)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Fill \(name) from clipboard")
    }

    private static func menuLabel(_ text: String) -> String {
        let line = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        return line.count > 60 ? String(line.prefix(59)) + "…" : line
    }

    // MARK: Actions

    private func value(for name: String) -> Binding<String> {
        Binding(get: { values[name] ?? "" }, set: { values[name] = $0 })
    }

    /// Values stay while the same prompt reloads after a save or sync, and clear when another prompt opens.
    private func loadSelected() {
        let id = selected ?? prompts.first?.id
        selected = id
        guard let id, let note = store.note(id) else { return }
        let body = store.currentBody(id)
        guard loaded != id || body != loadedBody else { return }
        let prompt = PromptTemplate.read(title: note.title, body: body)
        if loaded != id {
            values = [:]
            let texts = clipboard.recentTexts
            for name in PromptTemplate.variables(prompt.template) {
                if let text = PromptTemplate.clip(for: name, in: texts) { values[name] = text }
            }
        }
        loaded = id
        loadedBody = body
        title = prompt.title
        template = prompt.template
    }

    private func save() {
        guard let selected else { return }
        let body = PromptTemplate.body(title: title, template: template, results: PromptTemplate.results(store.currentBody(selected)))
        loadedBody = body
        store.replaceBody(selected, with: body)
    }

    private static let stampFormat: DateFormatter = {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH:mm"
        return format
    }()

    /// Adds the answer under the prompt it came from, with the values that were filled in.
    private func saveResult(_ result: String) {
        guard let copy = clipboard.promptCopy else { return }
        clipboard.promptCopy = nil
        let current = store.currentBody(copy.note)
        guard let note = store.note(copy.note) else { return }
        let prompt = PromptTemplate.read(title: note.title, body: current)
        let pairs = copy.names.map { ($0, copy.values[$0] ?? "") }
        let results = PromptTemplate.addResult(PromptTemplate.results(current), stamp: Self.stampFormat.string(from: Date()), values: pairs, text: result)
        let body = PromptTemplate.body(title: prompt.title, template: prompt.template, results: results)
        if copy.note == selected { loadedBody = body }
        store.replaceBody(copy.note, with: body)
    }

    private func create() {
        let body = PromptTemplate.body(title: PromptTemplate.untitled, template: "")
        guard let id = store.createNamed(in: folder, body: body, name: PromptTemplate.untitled) else { return }
        loaded = nil
        selected = id
    }

    private func copy() {
        let text = filled
        clipboard.copy(ClipboardEntry(id: UUID(), text: text, image: nil, date: Date()))
        if let selected {
            clipboard.promptCopy = PromptCopy(note: selected, names: names, values: values, text: text, date: Date())
        }
        copied = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            copied = false
        }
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
