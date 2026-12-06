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
                .task { store.start() }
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
