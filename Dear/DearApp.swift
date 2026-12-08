import SwiftUI

struct ThemedRoot<Content: View>: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.colorScheme) var scheme
    let content: Content
    init(@ViewBuilder _ content: () -> Content) { self.content = content() }

    var body: some View {
        let t = settings.resolved(scheme)
        content
            .environment(\.dearTheme, t)
            .preferredColorScheme(settings.themeID == AppSettings.systemThemeID ? nil : (t.isDark ? .dark : .light))
            .tint(t.accentColor)
    }
}

@main
struct DearApp: App {
    @State private var store = NoteStore()
    @State private var settings = AppSettings()
    @State private var integrations = IntegrationStore()
    #if os(macOS)
    @State private var updater = Updater()
    #endif
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ThemedRoot { ContentView() }
                .environment(store)
                .environment(settings)
                .environment(integrations)
                .task {
                    store.start()
                    integrations.start(notes: store)
                    #if DEBUG && os(macOS)
                    // Dev hook: Dear --import-bear <path> imports twice, prints results, and exits.
                    let args = CommandLine.arguments
                    if let i = args.firstIndex(of: "--bench"), i + 1 < args.count {
                        try? await Task.sleep(for: .seconds(1))
                        await Bench.run(store: store, backup: URL(fileURLWithPath: args[i + 1]))
                        exit(0)
                    }
                    if let i = args.firstIndex(of: "--import-bear"), i + 1 < args.count {
                        try? await Task.sleep(for: .seconds(1))
                        for run in 1...2 {
                            do {
                                let r = try await store.importFrom(URL(fileURLWithPath: args[i + 1]))
                                print("IMPORT run \(run): imported=\(r.imported) duplicates=\(r.duplicates) locked=\(r.locked) attachmentsFound=\(r.attachments) attachmentsAdded=\(r.attachmentsAdded)")
                            } catch { print("IMPORT run \(run) failed: \(error)") }
                        }
                        print("NOTES in store: \(store.notes.count)")
                        exit(0)
                    }
                    #endif
                }
                #if os(macOS)
                .frame(minWidth: 860, minHeight: 520)
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1200, height: 760)
        #endif
        .onChange(of: phase) { _, p in
            if p != .active { store.flushAll() } else { store.reload() }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Note") { store.newNoteTick += 1 }.keyboardShortcut("n", modifiers: .command)
            }
            #if os(macOS)
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updater.checkForUpdates() }.disabled(!updater.canCheck)
            }
            #endif
        }
        #if os(macOS)
        Settings {
            ThemedRoot { SettingsView() }
                .environment(store)
                .environment(settings)
                .environment(integrations)
                .environment(updater)
        }
        #endif
    }
}
