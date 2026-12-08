import SwiftUI

struct ThemedRoot<Content: View>: View {
    @EnvironmentObject var settings: AppSettings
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
    @StateObject private var store = NoteStore()
    @StateObject private var settings = AppSettings()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            ThemedRoot { ContentView() }
                .environmentObject(store)
                .environmentObject(settings)
                .task {
                    store.start()
                    #if DEBUG && os(macOS)
                    // Dev hook: Dear --import-bear <path> imports twice, prints results, and exits.
                    let args = CommandLine.arguments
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
        .onChange(of: phase) { _, p in
            if p != .active { store.flushAll() } else { store.reload() }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Note") { store.newNoteTick += 1 }.keyboardShortcut("n", modifiers: .command)
            }
        }
        #if os(macOS)
        Settings {
            ThemedRoot { SettingsView() }
                .environmentObject(store)
                .environmentObject(settings)
        }
        #endif
    }
}
