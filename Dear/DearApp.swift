import SwiftUI
#if os(macOS)
import AppKit
#endif

struct ThemedRoot<Content: View>: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let content: Content
    init(@ViewBuilder _ content: () -> Content) { self.content = content() }

    var body: some View {
        let t = settings.resolved(scheme)
        let flat = settings.chromeStyle.flat
        content
            .environment(\.dearTheme, t)
            .environment(\.dearChrome, settings.chromeStyle)
            .environment(\.bloodPalette, settings.bloodPalette(scheme))
            .preferredColorScheme(settings.themeID == AppSettings.systemThemeID ? nil : (t.isDark ? .dark : .light))
            .tint(t.accentColor)
            .buttonBorderShape(.roundedRectangle(radius: settings.chromeStyle == .te ? 2 : flat ? 7 : 12))
            .fontWeight(settings.chromeStyle == .te ? .light : nil)
            .background {
                if flat {
                    Color(hex: settings.bloodPalette(scheme).bar)
                        .opacity(SectionOpacity.factor(percent: settings.sectionOpacity, scope: settings.opacityScope, pane: .sidebar, reduceTransparency: reduceTransparency))
                        .ignoresSafeArea()
                }
                else { LiquidBackdrop(dark: t.isDark).ignoresSafeArea() }
            }
    }
}

@main
struct DearApp: App {
    @State private var store: NoteStore
    @State private var settings = AppSettings()
    @State private var appearanceSync = AppearanceSync()
    @State private var integrations: IntegrationStore
    @State private var clipboard = DearRuntime.clipboard
    @State private var semantic = SemanticSearchStore()
    #if os(macOS)
    @State private var updater = Updater()
    #endif
    @Environment(\.scenePhase) private var phase

    /// App Intents can run before any window opens, so the stores they use exist from launch.
    init() {
        let store = DearRuntime.store
        let integrations = IntegrationStore()
        _store = State(initialValue: store)
        _integrations = State(initialValue: integrations)
        NoteCommands.shared.store = store
        NoteCommands.shared.integrations = integrations
    }

    var body: some Scene {
        WindowGroup {
            ThemedRoot { ContentView() }
                .environment(store)
                .environment(settings)
                .environment(integrations)
                .environment(clipboard)
                .environment(semantic)
                .task(id: phase) {
                    guard phase == .active else { return }
                    while !Task.isCancelled {
                        await appearanceSync.refresh(settings)
                        await HostTokenSync.refresh(integrations)
                        await RaindropTokenSync.refresh(integrations)
                        await RepoSelectionSync.refresh(integrations)
                        await Statements.refresh()
                        await clipboard.refreshCloud()
                        try? await Task.sleep(for: .seconds(5))
                    }
                }
                .task(id: settings.folderIcons) {
                    guard phase == .active else { return }
                    await appearanceSync.refresh(settings)
                }
                .task(id: settings.userFolders) {
                    guard phase == .active else { return }
                    store.materializeFolders(settings.userFolders)
                    await appearanceSync.refresh(settings)
                }
                .onChange(of: settings.excludedIntegrationFolders.union(integrations.ownedFolders), initial: true) { _, folders in
                    store.integrationFolders = folders
                }
                .onChange(of: phase) { _, phase in
                    if phase == .active, NoteStore.demoLibrary == nil { clipboard.captureIfActive() }
                }
                .task {
                    store.start()
                    store.materializeFolders(settings.userFolders)
                    guard NoteStore.demoLibrary == nil else { return }
                    clipboard.start()
                    integrations.start(notes: store, settings: settings)
                    #if os(macOS)
                    AgentServer.shared.library = StoreLibrary(store: store, integrations: integrations)
                    AgentServer.shared.skills = { SkillsSync.agentCatalog(notes: store, integrations: integrations) }
                    AgentServer.shared.startIfEnabled()
                    #endif
                    if settings.organizeOnStartup && (settings.cleanEmptyNotes || settings.autoArchive) {
                        Task {
                            while !store.isLoaded { try? await Task.sleep(for: .milliseconds(250)) }
                            // Let the first sync land so recent edits from other devices count.
                            try? await Task.sleep(for: .seconds(5))
                            store.organize(cleanEmpty: settings.cleanEmptyNotes,
                                           archiveAfterMonths: settings.autoArchive ? settings.archiveAfterMonths : nil,
                                           skipFolders: integrations.ownedFolders)
                        }
                    }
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
                .background(MainWindowChrome())
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1200, height: 760)
        #endif
        .onChange(of: phase) { _, p in
            if p != .active {
                store.flushAll()
                integrations.flush()
            } else {
                store.reload()
                store.refreshSync()
            }
        }
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Note") { store.newNoteTick += 1 }.keyboardShortcut("n", modifiers: .command)
                Button("Quick Open…") { store.quickOpenTick += 1 }.keyboardShortcut("o", modifiers: .command)
                Button("Quick Capture…") { AppRequest.send(.capture) }.keyboardShortcut("n", modifiers: [.command, .control])
            }
            #if os(macOS)
            CommandGroup(replacing: .importExport) {
                Menu("Export") {
                    ForEach(NoteExport.Format.allCases) { format in
                        Button("\(format.title)…") {
                            if let id = store.editorNoteID { NoteExporter.export(format, to: .save, noteID: id, store: store) }
                        }
                    }
                }
                .disabled(store.editorNoteID == nil)
            }
            CommandGroup(after: .sidebar) {
                if !sourceOnly { RenderMarkdownToggle() }
            }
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
                .environment(semantic)
                .environment(updater)
        }
        #endif
    }

    #if os(macOS)
    /// Skills and GitHub repositories have no render command.
    private var sourceOnly: Bool {
        guard let id = store.editorNoteID else { return false }
        if let kind = integrations.links[id].flatMap({ integrations.config($0.integration)?.kind }), kind == .github || kind == .gitlab || kind == .dev { return true }
        guard let folder = store.note(id)?.folder, !folder.isEmpty else { return false }
        return SkillsSync.isSkillTree(folder) || integrations.configs.contains { $0.kind == .skills && (folder == $0.folder || folder.hasPrefix($0.folder + "/")) }
    }
    #endif
}

#if os(macOS)
/// Keeps close, minimize, and zoom on the main window. Hiding the toolbar collapses that title bar.
private struct MainWindowChrome: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { ChromeView() }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { Self.apply(view.window) }
    }

    private final class ChromeView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            MainWindowChrome.apply(window)
        }
    }

    private static func apply(_ window: NSWindow?) {
        guard let window else { return }
        window.styleMask.formUnion([.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView])
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isOpaque = false
        window.backgroundColor = .clear
        window.toolbar?.isVisible = true
        for kind in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            guard let button = window.standardWindowButton(kind) else { continue }
            button.isHidden = false
            button.alphaValue = 1
        }
    }
}
#endif
