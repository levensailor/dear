import SwiftUI

struct SettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(NoteStore.self) private var store
    #if os(macOS)
    @Environment(Updater.self) private var updater
    #endif

    private var current: Theme? { settings.allThemes.first { $0.id == settings.themeID } }

    var body: some View {
        @Bindable var settings = settings
        Form {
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
            Section("Editor") {
                Picker("Font", selection: $settings.fontName) {
                    ForEach(AppSettings.fontChoices, id: \.self) { Text($0).tag($0) }
                }
                HStack { Text("Size"); Slider(value: $settings.fontSize, in: 11...28, step: 1); Text("\(Int(settings.fontSize))").monospacedDigit() }
                HStack { Text("Line spacing"); Slider(value: $settings.lineSpacing, in: 0...14, step: 1); Text("\(Int(settings.lineSpacing))").monospacedDigit() }
            }
            #if os(macOS)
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
                Text("Notes sync through your iCloud account (like Bear). iCloud Drive does not need to be on.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Settings")
        #if os(macOS)
        .frame(width: 520, height: 600)
        #endif
    }

    private func swatch(id: String, name: String, bg: Theme, fg: Theme) -> some View {
        Button { settings.themeID = id } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Aa").font(.system(.title3, design: .serif)).bold().foregroundStyle(fg.accentColor)
                Text(name).font(.caption2).foregroundStyle(fg.textColor).lineLimit(1)
            }
            .padding(8).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(bg.backgroundColor))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(settings.themeID == id ? Color.accentColor : Color.gray.opacity(0.3), lineWidth: settings.themeID == id ? 2 : 1))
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
