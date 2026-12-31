import CoreSpotlight
import SwiftUI
import UniformTypeIdentifiers
import ImageIO
#if canImport(AppKit)
import AppKit
#else
import QuickLook
import UIKit
#endif

enum NoteDrag {
    static let marker = "dear-notes:"

    static func payload(_ ids: Set<UUID>) -> NSItemProvider {
        NSItemProvider(object: ([marker] + ids.map(\.uuidString)).joined(separator: "\n") as NSString)
    }

    static func ids(in raw: String) -> [UUID] {
        let lines = raw.split(whereSeparator: \.isNewline).map(String.init)
        guard lines.first == marker else { return [] }
        return lines.dropFirst().compactMap { UUID(uuidString: $0) }
    }
}

/// Drop highlight stays on this row. A shared sidebar flag rebuilt every folder while the pointer moved.
private struct FolderDropTarget<Content: View>: View {
    var highlight: Color
    var accept: ([NSItemProvider]) -> Bool
    @ViewBuilder var content: () -> Content
    @State private var targeted = false

    var body: some View {
        content()
            .background(targeted ? highlight : Color.clear)
            .onDrop(of: [.plainText, .utf8PlainText], isTargeted: $targeted, perform: accept)
    }
}

/// Raindrop delete confirmation and the Chrome Bookmarks retirement prompts. Kept out of `ContentView.body` so its modifier chain type-checks in time.
private struct BookmarkAlerts: ViewModifier {
    let store: NoteStore
    let integrations: IntegrationStore
    @Binding var addIntegration: AddIntegrationRequest?

    func body(content: Content) -> some View {
        content
            // Dismissal goes through the buttons only, so closing the alert can't race the choice.
            .alert(deleteTitle, isPresented: Binding(get: { integrations.pendingDeletes != nil }, set: { _ in })) {
                Button("Delete Bookmarks", role: .destructive) { integrations.confirmPendingDeletes(true) }
                Button("Keep Bookmarks", role: .cancel) { integrations.confirmPendingDeletes(false) }
            } message: {
                Text(deleteMessage)
            }
            .alert("Chrome Bookmarks has been retired", isPresented: Binding(get: { store.isLoaded && integrations.showRetiredBookmarksNotice }, set: { if !$0 { integrations.dismissRetiredBookmarksNotice() } })) {
                Button("Set up Raindrop") {
                    integrations.dismissRetiredBookmarksNotice()
                    addIntegration = AddIntegrationRequest(kind: .raindrop)
                }
                Button("Dismiss", role: .cancel) { integrations.dismissRetiredBookmarksNotice() }
            } message: {
                Text("Raindrop.io now replaces Chrome Bookmarks across Mac, iPhone, and web. Your existing notes in the Bookmarks folder are untouched and stay as ordinary notes until you choose to import them.")
            }
            .alert("Import my Dear bookmarks into Raindrop?", isPresented: Binding(get: { store.isLoaded && integrations.showImportBookmarksOffer }, set: { if !$0 { integrations.declineLegacyBookmarksImport() } })) {
                Button("Import my Dear bookmarks into Raindrop") {
                    Task { _ = try? await integrations.importLegacyBookmarksToRaindrop() }
                }
                Button("Keep as ordinary notes", role: .cancel) { integrations.declineLegacyBookmarksImport() }
            } message: {
                Text(importMessage)
            }
    }

    private var deleteTitle: String {
        let count: Int = integrations.pendingDeletes?.items.count ?? 0
        return "Delete \(count) bookmarks from Raindrop?"
    }

    private var deleteMessage: String {
        let names: String = integrations.pendingDeletes?.items.map(\.title).prefix(8).joined(separator: ", ") ?? ""
        return "These notes were moved to the Trash: \(names). Move the bookmarks to Raindrop's Trash too? Keeping them brings their notes back on the next sync."
    }

    private var importMessage: String {
        let count: Int = integrations.legacyBookmarkCount
        return "Dear found \(count) bookmark notes in your Bookmarks folder. Importing creates matching collections in Raindrop and links each note so nothing is duplicated."
    }
}

enum SidebarItem: Hashable {
    case all, pinned, untagged, todo, trash
    case folder(String)
    case tag(String)
    case integration(UUID)
    case clipboard
    case marketplace

    var title: String {
        switch self {
        case .all: "All Notes"
        case .pinned: "Pinned"
        case .untagged: "Untagged"
        case .todo: "Todo"
        case .trash: "Trash"
        case .folder(let f): (f as NSString).lastPathComponent
        case .tag(let t): "#" + t
        case .integration: "Integration"
        case .clipboard: "Clipboard"
        case .marketplace: "Marketplace"
        }
    }
}

struct ContentView: View {
    @Environment(NoteStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(IntegrationStore.self) private var integrations
    @Environment(SemanticSearchStore.self) private var semantic
    @Environment(\.dearTheme) private var theme
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    @State private var sidebar: SidebarItem? = .all
    @State private var selection: Set<UUID> = []
    @State private var search = ""
    @State private var query = ""       // search text after the user pauses typing
    @State private var semanticMode = false
    @State private var semanticIDs: [UUID] = []
    @State private var showSettings = false
    @State private var showImport = false
    /// The kind rides with the presentation, so the sheet never opens on the picker after a tile chose one.
    @State private var addIntegration: AddIntegrationRequest?
    @State private var showQuickOpen = false
    @State private var showCapture = false
    @State private var quickOpenQuery = ""
    @State private var importMessage: String?
    @State private var namingSkill = false
    @State private var namingNote = false
    @State private var pendingNoteFolder = ""
    @State private var pendingNoteTag = ""
    @State private var splitVisibility: NavigationSplitViewVisibility = .automatic

    var body: some View {
        columns
        .environment(\.dearEdgeToEdge, edgeToEdge)
        .environment(\.openNote, OpenNoteAction(open: open))
        .onChange(of: store.newNoteTick) { _, _ in newNote() }
        .onChange(of: store.importTick) { _, _ in showImport = true }
        .onChange(of: store.quickOpenTick) { _, _ in quickOpenQuery = ""; showQuickOpen = true }
        .onChange(of: selection) { _, ids in
            if ids.count == 1, let id = ids.first { UserDefaults.standard.set(id.uuidString, forKey: "lastOpenedNote") }
        }
        .onChange(of: skillsOpen, initial: true) { wasOpen, open in
            integrations.skillsPaneOpen = open
            #if os(macOS)
            // Load the skill files when Skills opens, and write them once more when leaving so an edit is not left only in the note.
            if open || wasOpen {
                for config in integrations.configs where config.kind == .skills { integrations.sync(config.id) }
            }
            #endif
        }
        .task { await restoreLastNote() }
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            if let id = SpotlightIndex.noteID(activity) { AppRequest.send(.open(id)) }
        }
        .sheet(isPresented: $showQuickOpen) {
            ThemedRoot { QuickOpenView(open: open, create: createNamed, initialQuery: quickOpenQuery) }.environment(store).environment(settings)
        }
        .sheet(isPresented: $showCapture) {
            ThemedRoot {
                QuickCaptureSheet { text in
                    showCapture = false
                    Task {
                        if let note = try? await NoteCommands.shared.capture(text) { open(note.id) }
                    }
                } cancel: { showCapture = false }
            }
            .environment(settings)
        }
        .modifier(DearLinkReceiver(store: store, route: followLink))
        .onReceive(NotificationCenter.default.publisher(for: AppRequest.notification)) { _ in takeAppRequest() }
        .onAppear { takeAppRequest() }
        .sheet(isPresented: $namingSkill) {
            ThemedRoot {
                SkillNameSheet(taken: skillSlugs) { slug in
                    namingSkill = false
                    if let folder = skillFolder {
                        newSkill(in: folder, name: slug)
                    }
                } install: { url in
                    guard let folder = skillFolder else { return "Open Skills to install a skill." }
                    return await installSkill(from: url, in: folder)
                } cancel: { namingSkill = false }
            }
            .environment(settings)
        }
        .sheet(isPresented: $namingNote) {
            ThemedRoot {
                NoteNameSheet { title in
                    namingNote = false
                    createAskedNote(title)
                } cancel: { namingNote = false }
            }
            .environment(settings)
        }
        #if DEBUG
        .task { await uiBench() }
        .task { await demoOpen() }
        #endif
        .fileImporter(isPresented: $showImport, allowedContentTypes: Self.importTypes) { result in
            importPicked(result)
        }
        .overlay {
            if store.importing {
                ProgressView("Importing notes…")
                    .padding(24)
                    .background(theme.backgroundColor.opacity(0.92), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.accentColor.opacity(0.45), lineWidth: 1))
            }
        }
        .alert("Import", isPresented: Binding(get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })) {
            Button("OK") {}
        } message: { Text(importMessage ?? "") }
        .sheet(item: $addIntegration) { request in
            ThemedRoot { AddIntegrationSheet(initial: request.kind) }.environment(store).environment(settings).environment(integrations)
        }
        .modifier(BookmarkAlerts(store: store, integrations: integrations, addIntegration: $addIntegration))
        #if os(iOS)
        .sheet(isPresented: $showSettings) { NavigationStack { ThemedRoot { SettingsView() }.environment(store).environment(settings).environment(integrations) } }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("dearOpenSettings"))) { _ in
            showSettings = true
        }
        #endif
    }

    private var detailSelection: [UUID] { selection.filter { store.note($0) != nil } }

    /// The skills folder open in the sidebar, from an integration or from a Skills folder in the library.
    private var skillFolder: String? {
        switch sidebar {
        case .integration(let id):
            if let config = integrations.config(id), config.kind == .skills { return config.folder }
        case .folder(let folder) where SkillsSync.isSkillTree(folder):
            return folder.split(separator: "/").first.map(String.init) ?? folder
        default:
            break
        }
        return nil
    }

    private var skillsOpen: Bool { skillFolder != nil }

    /// The Accounts folder open in the sidebar, from an integration or from an Accounts folder in the library.
    private var accountsFolder: String? {
        switch sidebar {
        case .integration(let id):
            if let config = integrations.config(id), config.kind == .accounts { return config.folder }
        case .folder(let folder) where Accounts.isAccountTree(folder):
            return folder.split(separator: "/").first.map(String.init) ?? folder
        default:
            break
        }
        return nil
    }

    private var accountsOpen: Bool { accountsFolder != nil }

    /// The House folder open in the sidebar, from an integration or from a House folder in the library.
    private var houseFolder: String? {
        switch sidebar {
        case .integration(let id):
            if let config = integrations.config(id), config.kind == .house { return config.folder }
        case .folder(let folder) where House.isHouseTree(folder):
            return folder.split(separator: "/").first.map(String.init) ?? folder
        default:
            break
        }
        return nil
    }

    private var houseOpen: Bool { houseFolder != nil }

    /// The Countdown folder open in the sidebar, from an integration or from a Countdown folder in the library.
    private var countdownFolder: String? {
        switch sidebar {
        case .integration(let id):
            if let config = integrations.config(id), config.kind == .countdown { return config.folder }
        case .folder(let folder) where Countdown.isTree(folder):
            return folder.split(separator: "/").first.map(String.init) ?? folder
        default:
            break
        }
        return nil
    }

    private var countdownOpen: Bool { countdownFolder != nil }

    /// The Top 10 folder open in the sidebar, from an integration or from a Top 10 folder in the library.
    private var topTenFolder: String? {
        switch sidebar {
        case .integration(let id):
            if let config = integrations.config(id), config.kind == .topten { return config.folder }
        case .folder(let folder) where TopTen.isTree(folder):
            return folder.split(separator: "/").first.map(String.init) ?? folder
        default:
            break
        }
        return nil
    }

    private var topTenOpen: Bool { topTenFolder != nil }

    /// The Gifts folder open in the sidebar, from the integration or from a Gifts folder in the library.
    private var giftsFolder: String? {
        switch sidebar {
        case .integration(let id):
            if let config = integrations.config(id), config.kind == .gifts { return config.folder }
        case .folder(let folder) where Gifts.isTree(folder):
            return folder.split(separator: "/").first.map(String.init) ?? folder
        default:
            break
        }
        return nil
    }

    private var giftsOpen: Bool { giftsFolder != nil }

    /// The Songs folder open in the sidebar.
    private var songsFolder: String? {
        switch sidebar {
        case .integration(let id):
            if let config = integrations.config(id), config.kind == .songs { return config.folder }
        case .folder(let folder) where Songs.isTree(folder):
            return folder.split(separator: "/").first.map(String.init) ?? folder
        default:
            break
        }
        return nil
    }

    private var songsOpen: Bool { songsFolder != nil }

    private var lightrFolder: String? {
        switch sidebar {
        case .integration(let id):
            if let config = integrations.config(id), config.kind == .lightr { return config.folder }
        case .folder(let folder) where Lightr.isTree(folder):
            return folder.split(separator: "/").first.map(String.init) ?? folder
        default:
            break
        }
        return nil
    }

    private var lightrOpen: Bool { lightrFolder != nil }

    /// A Prompts folder is the board only once the integration owns it; the old starter folder stays a plain folder.
    private var promptsFolder: String? {
        if case .integration(let id) = sidebar, let config = integrations.config(id), config.kind == .prompts { return config.folder }
        return nil
    }

    private var promptsOpen: Bool { promptsFolder != nil }

    /// Like Prompts, a Recipes folder is the card board only once the integration owns it.
    private var recipesFolder: String? {
        if case .integration(let id) = sidebar, let config = integrations.config(id), config.kind == .recipes { return config.folder }
        return nil
    }

    private var recipesOpen: Bool { recipesFolder != nil }

    private static let importTypes: [UTType] = [.folder, .archive, .zip, .plainText, .html,
                                                UTType(filenameExtension: "md") ?? .plainText,
                                                UTType(filenameExtension: "enex") ?? .xml,
                                                UTType(filenameExtension: "bear2bk") ?? .data]

    /// Import Notes. A Paprika export that still arrives here goes to the recipe import, as if chosen on the Recipes board.
    private func importPicked(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        Task {
            do {
                if BearImport.isPaprika(url.lastPathComponent) {
                    let folder = integrations.ensureRecipes()
                    let r = try await store.importRecipes(from: url, folder: folder)
                    importMessage = Self.importSummary(r, noun: "recipes")
                    await RecipeLibrary.fillPhotos(store, folder: folder)
                    return
                }
                let r = try await store.importFrom(url)
                importMessage = Self.importSummary(r)
            } catch {
                let reason: String = error.localizedDescription
                importMessage = "Import failed: " + reason
            }
        }
    }

    static func importSummary(_ r: ImportResult, noun: String = "notes") -> String {
        var msg = "Imported \(r.imported) \(noun)."
        if r.updated > 0 { msg += " Updated \(r.updated) recipes." }
        if r.duplicates > 0 { msg += " Skipped \(r.duplicates) already in Dear." }
        if r.locked > 0 { msg += " Skipped \(r.locked) locked notes (export them unlocked)." }
        if r.attachmentsAdded > 0 { msg += " Added \(r.attachmentsAdded) attachments." }
        if r.recipes > 0 { msg += " Left out \(r.recipes) Paprika \(r.recipes == 1 ? "export" : "exports"): use Import from Paprika on the Recipes board." }
        return msg
    }

    private var inspirationFolder: String? {
        switch sidebar {
        case .integration(let id):
            if let config = integrations.config(id), config.kind == .inspiration { return config.folder }
        case .folder(let folder) where Inspiration.isTree(folder):
            return folder.split(separator: "/").first.map(String.init) ?? folder
        default:
            break
        }
        return nil
    }

    private var inspirationOpen: Bool { inspirationFolder != nil }

    /// The Kanban board open in the sidebar. The folder name is the board name.
    private var kanbanFolder: String? {
        switch sidebar {
        case .integration(let id):
            if let config = integrations.config(id), config.kind == .kanban { return config.folder }
        case .folder(let folder):
            let top = folder.split(separator: "/").first.map(String.init) ?? folder
            if Kanban.containsBoard(top, store: store) { return top }
        default:
            break
        }
        return nil
    }

    private var kanbanOpen: Bool { kanbanFolder != nil }

    /// The mind map integration open in the sidebar. The folder holds one note per map tab.
    private var mindMapFolder: String? {
        switch sidebar {
        case .integration(let id):
            if let config = integrations.config(id), config.kind == .mindmap { return config.folder }
        case .folder(let folder):
            let top = folder.split(separator: "/").first.map(String.init) ?? folder
            if MindMap.containsMap(top, store: store) { return top }
        default:
            break
        }
        return nil
    }

    private var mindMapOpen: Bool { mindMapFolder != nil }

    private var clipboardOpen: Bool {
        if case .clipboard = sidebar { return true }
        return false
    }

    private var marketplaceOpen: Bool {
        if case .marketplace = sidebar { return true }
        return false
    }

    private var boardOpen: Bool { accountsOpen || houseOpen || countdownOpen || topTenOpen || giftsOpen || songsOpen || lightrOpen || promptsOpen || recipesOpen || inspirationOpen || kanbanOpen || mindMapOpen || clipboardOpen || marketplaceOpen }

    private func addFromMarketplace(_ kind: IntegrationKind) {
        addIntegration = AddIntegrationRequest(kind: kind)
    }

    /// A board on a wide iPhone or iPad hides the note list column.
    private var splitColumns: Binding<NavigationSplitViewVisibility> {
        Binding(get: { boardOpen && accountsUseDetail ? .doubleColumn : splitVisibility }, set: { splitVisibility = $0 })
    }

    /// On a phone the tiles replace the list. On a wider screen they fill the pane beside the sidebar.
    private var accountsUseDetail: Bool {
        #if os(iOS)
        sizeClass != .compact
        #else
        true
        #endif
    }

    /// An iPhone in either orientation, or an iPad window as narrow as one, fills the screen with no window around it.
    private var edgeToEdge: Bool {
        #if os(iOS)
        sizeClass == .compact || UIDevice.current.userInterfaceIdiom == .phone
        #else
        false
        #endif
    }

    private var openRepoKind: IntegrationKind? {
        if case .integration(let id) = sidebar { return integrations.config(id)?.kind }
        return nil
    }

    private var reposOpen: Bool { openRepoKind == .github || openRepoKind == .gitlab }
    private var devOpen: Bool { openRepoKind == .dev }

    private var searchPrompt: String {
        if openRepoKind == .gitlab || devOpen { return "Search projects" }
        if openRepoKind == .github { return "Search repos" }
        if skillsOpen { return "Search skills" }
        return "Search"
    }

    @ViewBuilder private var columns: some View {
        if settings.chromeStyle.flat {
            bloodColumns
        } else {
            liquidColumns
        }
    }

    @ViewBuilder private var liquidColumns: some View {
        #if os(macOS)
        macColumns(spacing: 10, glass: true)
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .glassWindow()
        .padding(16)
        .background { LiquidBackdrop(dark: theme.isDark).ignoresSafeArea() }
        #else
        NavigationSplitView(columnVisibility: splitColumns) {
            SidebarView(selection: $sidebar, showImport: $showImport, showSettings: $showSettings)
                .navigationSplitViewColumnWidth(min: 190, ideal: 230, max: 320)
                .dearSectionBackground(theme.sidebarColor, pane: .sidebar, base: 0.9)
                .edgeToEdgePage()
        } content: {
            Group {
            if accountsOpen && !accountsUseDetail, let folder = accountsFolder {
                AccountBoard(folder: folder)
            } else if houseOpen && !accountsUseDetail, let folder = houseFolder {
                HouseBoard(folder: folder)
            } else if countdownOpen && !accountsUseDetail, let folder = countdownFolder {
                CountdownBoard(folder: folder)
            } else if topTenOpen && !accountsUseDetail, let folder = topTenFolder {
                TopTenBoard(folder: folder)
            } else if giftsOpen && !accountsUseDetail, let folder = giftsFolder {
                GiftsBoard(folder: folder)
            } else if songsOpen && !accountsUseDetail, let folder = songsFolder {
                SongsBoard(folder: folder)
            } else if lightrOpen && !accountsUseDetail, let folder = lightrFolder {
                LightrBoard(folder: folder)
            } else if promptsOpen && !accountsUseDetail, let folder = promptsFolder {
                PromptsBoard(folder: folder)
            } else if recipesOpen && !accountsUseDetail, let folder = recipesFolder {
                RecipesBoard(folder: folder)
            } else if inspirationOpen && !accountsUseDetail, let folder = inspirationFolder {
                InspirationBoard(folder: folder)
            } else if kanbanOpen && !accountsUseDetail, let folder = kanbanFolder {
                KanbanBoardView(folder: folder)
            } else if mindMapOpen && !accountsUseDetail, let folder = mindMapFolder {
                MindMapTabsView(folder: folder)
            } else if clipboardOpen && !accountsUseDetail {
                ClipboardBoard()
            } else if marketplaceOpen && !accountsUseDetail {
                MarketplaceBoard(onAdd: addFromMarketplace, onOpen: { sidebar = .integration($0) })
            } else if !boardOpen {
                contentColumn
                    .navigationSplitViewColumnWidth(min: 260, ideal: 320, max: 460)
            }
            }
            .dearSectionBackground(theme.backgroundColor, pane: boardOpen && !accountsUseDetail ? .editor : .list)
            .edgeToEdgePage()
        } detail: {
            detail
                .dearSectionBackground(theme.backgroundColor, pane: .editor)
                .edgeToEdgePage()
        }
        .padding(edgeToEdge ? 0 : 14)
        .glassWindow()
        .dearClearNavigationBackground()
        .padding(edgeToEdge ? 0 : 16)
        .background {
            if edgeToEdge { theme.backgroundColor.ignoresSafeArea() }
            else { LiquidBackdrop(dark: theme.isDark).ignoresSafeArea() }
        }
        #endif
    }

    @ViewBuilder private var bloodColumns: some View {
        VStack(spacing: 0) {
            #if os(iOS)
            bloodToolbar
            #endif
            #if os(macOS)
            macColumns(spacing: 0, glass: false)
            #else
            NavigationSplitView(columnVisibility: splitColumns) {
                SidebarView(selection: $sidebar, showImport: $showImport, showSettings: $showSettings)
                    .navigationSplitViewColumnWidth(min: 190, ideal: 230, max: 320)
                    .designPane(.sidebar)
                    .edgeToEdgePage()
            } content: {
                Group {
                if accountsOpen && !accountsUseDetail, let folder = accountsFolder {
                    AccountBoard(folder: folder)
                } else if houseOpen && !accountsUseDetail, let folder = houseFolder {
                    HouseBoard(folder: folder)
                } else if countdownOpen && !accountsUseDetail, let folder = countdownFolder {
                    CountdownBoard(folder: folder)
                } else if topTenOpen && !accountsUseDetail, let folder = topTenFolder {
                    TopTenBoard(folder: folder)
                } else if giftsOpen && !accountsUseDetail, let folder = giftsFolder {
                    GiftsBoard(folder: folder)
                } else if songsOpen && !accountsUseDetail, let folder = songsFolder {
                    SongsBoard(folder: folder)
                } else if lightrOpen && !accountsUseDetail, let folder = lightrFolder {
                    LightrBoard(folder: folder)
                } else if promptsOpen && !accountsUseDetail, let folder = promptsFolder {
                    PromptsBoard(folder: folder)
                } else if recipesOpen && !accountsUseDetail, let folder = recipesFolder {
                    RecipesBoard(folder: folder)
                } else if inspirationOpen && !accountsUseDetail, let folder = inspirationFolder {
                    InspirationBoard(folder: folder)
                } else if kanbanOpen && !accountsUseDetail, let folder = kanbanFolder {
                    KanbanBoardView(folder: folder)
                } else if mindMapOpen && !accountsUseDetail, let folder = mindMapFolder {
                    MindMapTabsView(folder: folder)
                } else if clipboardOpen && !accountsUseDetail {
                    ClipboardBoard()
                } else if marketplaceOpen && !accountsUseDetail {
                    MarketplaceBoard(onAdd: addFromMarketplace, onOpen: { sidebar = .integration($0) })
                } else if !boardOpen {
                    contentColumn
                        .navigationSplitViewColumnWidth(min: 260, ideal: 320, max: 460)
                }
                }
                .designPane(boardOpen && !accountsUseDetail ? .editor : .list)
                .edgeToEdgePage()
            } detail: {
                detail
                    .designPane(.editor)
                    .edgeToEdgePage()
            }
            .dearClearNavigationBackground()
            #endif
            #if os(iOS)
            if showsBloodStatus { bloodStatus }
            #endif
        }
        .bloodWindow()
        .background { if edgeToEdge { theme.backgroundColor.ignoresSafeArea() } }
    }

    #if os(macOS)
    /// Width state lives in the layout view, so a drag does not rebuild the note list.
    private func macColumns(spacing: CGFloat, glass: Bool) -> some View {
        MacPaneLayout(
            spacing: spacing,
            listOpen: !boardOpen,
            sidebar: sidebarColumn(glass: glass),
            list: listColumn(glass: glass),
            detail: detailColumn(glass: glass)
        )
    }

    @ViewBuilder private func sidebarColumn(glass: Bool) -> some View {
        let column = SidebarView(selection: $sidebar, showImport: $showImport, showSettings: $showSettings)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        if glass {
            column
                .dearSectionBackground(theme.sidebarColor, pane: .sidebar, base: 0.9)
                .paperCard(dark: theme.isDark)
        } else {
            column.designPane(.sidebar, divider: true)
        }
    }

    @ViewBuilder private func listColumn(glass: Bool) -> some View {
        let column = VStack(spacing: 0) {
            macSearch
            contentColumn
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        if glass {
            column
                .dearSectionBackground(theme.backgroundColor, pane: .list, base: 0.9)
                .paperCard(dark: theme.isDark)
        } else {
            column.designPane(.list, divider: true)
        }
    }

    @ViewBuilder private func detailColumn(glass: Bool) -> some View {
        if glass {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .dearSectionBackground(theme.backgroundColor, pane: .editor, base: 0.92)
                .paperCard(dark: theme.isDark)
        } else {
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .designPane(.editor)
        }
    }
    #endif

    private var bloodToolbar: some View {
        let chrome = settings.chromeStyle
        let grouped = chrome == .te || chrome == .cisco || chrome == .miro
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                #if os(macOS)
                Button { store.quickOpenTick += 1 } label: {
                    Label("Quick Open", systemImage: "magnifyingglass.circle").labelStyle(.iconOnly)
                }
                .designToolButton()
                .help("Quick Open (⌘O)")
                #endif
                TextField(semantic.isEnabled && semanticMode ? "Search by meaning" : searchPrompt, text: $search)
                    .designField()
                    .font(.system(size: 13, weight: .medium))
                    .layoutPriority(1)
                if !search.isEmpty {
                    Button { search = "" } label: { Label("Clear search", systemImage: "xmark.circle").labelStyle(.iconOnly) }
                        .designToolButton().help("Clear search")
                }
                #if os(macOS)
                if semantic.isEnabled {
                    Button(semanticMode ? "Meaning" : "Text") { semanticMode.toggle() }
                        .designSecondaryButton().controlSize(.small)
                        .help("Toggle meaning-based search")
                }
                #endif
                if grouped { Divider().frame(height: 24) }
                Text(detailSelection.first.flatMap { store.note($0)?.title } ?? (sidebar ?? .all).title)
                    .font(.system(size: 13.5, weight: chrome == .te ? .regular : .semibold))
                    .lineLimit(1)
                    .frame(maxWidth: .infinity)
                if grouped { Divider().frame(height: 24) }
                Button(action: newNote) { Label("New Note", systemImage: "square.and.pencil").labelStyle(.iconOnly) }
                    .designToolButton()
                    .help("New Note")
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 55)
            #if os(iOS)
            if sizeClass == .compact {
                syncLabel.font(.caption).padding(.horizontal, 10).padding(.bottom, 6)
            }
            #endif
        }
        .designBand()
    }

    private var syncLabel: some View {
        Label(store.syncStatus, systemImage: store.isICloud ? "icloud" : "externaldrive")
            .lineLimit(2)
            .help(store.syncStatus)
    }

    /// The status band is for wide windows. On a phone page it would sit between the note and the home indicator.
    private var showsBloodStatus: Bool {
        #if os(iOS)
        sizeClass != .compact
        #else
        true
        #endif
    }

    private var bloodStatus: some View {
        HStack {
            Text((sidebar ?? .all).title)
            Spacer()
            if let id = detailSelection.first { BloodWordCount(noteID: id) }
            Spacer()
            syncLabel
        }
        .font(.system(size: 11.5, weight: .medium, design: settings.chromeStyle == .te ? .monospaced : .default))
        .padding(.horizontal, 12)
        .frame(height: 42)
        .designBand(status: true)
    }

    #if os(macOS)
    private var macSearch: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(theme.secondaryColor)
            TextField(semantic.isEnabled && semanticMode ? "Search by meaning" : searchPrompt, text: $search)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .medium))
            if semantic.isEnabled {
                Button(semanticMode ? "Meaning" : "Text") { semanticMode.toggle() }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .help("Toggle meaning-based search")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(theme.backgroundColor.opacity(0.72), in: Capsule())
        .overlay(Capsule().strokeBorder(theme.textColor.opacity(0.12), lineWidth: 1))
        .padding(.horizontal, 10)
        .padding(.top, 10)
        .padding(.bottom, 4)
    }
    #endif

    @ViewBuilder private var detail: some View {
        if clipboardOpen && accountsUseDetail {
            ClipboardBoard()
        } else if marketplaceOpen && accountsUseDetail {
            MarketplaceBoard(onAdd: addFromMarketplace, onOpen: { sidebar = .integration($0) })
        } else if let folder = accountsFolder, accountsUseDetail {
            AccountBoard(folder: folder)
        } else if let folder = houseFolder, accountsUseDetail {
            HouseBoard(folder: folder)
        } else if let folder = countdownFolder, accountsUseDetail {
            CountdownBoard(folder: folder)
        } else if let folder = topTenFolder, accountsUseDetail {
            TopTenBoard(folder: folder)
        } else if let folder = giftsFolder, accountsUseDetail {
            GiftsBoard(folder: folder)
        } else if let folder = songsFolder, accountsUseDetail {
            SongsBoard(folder: folder)
        } else if let folder = lightrFolder, accountsUseDetail {
            LightrBoard(folder: folder)
        } else if let folder = promptsFolder, accountsUseDetail {
            PromptsBoard(folder: folder)
        } else if let folder = recipesFolder, accountsUseDetail {
            RecipesBoard(folder: folder)
        } else if let folder = inspirationFolder, accountsUseDetail {
            InspirationBoard(folder: folder)
        } else if let folder = kanbanFolder, accountsUseDetail {
            KanbanBoardView(folder: folder)
        } else if let folder = mindMapFolder, accountsUseDetail {
            MindMapTabsView(folder: folder)
        } else if detailSelection.count > 1 {
            MultiNoteSelection(count: detailSelection.count, item: openRepoKind == .gitlab || devOpen ? "projects" : reposOpen ? "repos" : skillsOpen ? "skills" : "notes", permanent: detailSelection.allSatisfy { store.note($0)?.isTrashed == true }) {
                store.deleteNotes(detailSelection)
                selection = []
            }
        } else if let id = detailSelection.first {
            if let kind = integrations.links[id].flatMap({ integrations.config($0.integration)?.kind }), kind == .github || kind == .gitlab {
                RepoDetailView(noteID: id).id(id)
            } else if let kind = integrations.links[id].flatMap({ integrations.config($0.integration)?.kind }), kind == .dev {
                DevProjectView(noteID: id).id(id)
            } else if let note = store.note(id), SkillFiles.isRootNote(note) {
                SkillBrowserView(noteID: id).id(id)
            } else {
                EditorPane(noteID: id).id(id)
            }
        } else {
            EmptyState(
                item: openRepoKind == .gitlab || devOpen ? "project" : reposOpen ? "repo" : skillsOpen ? "skill" : "note",
                onCreate: newNote,
                onAddIntegration: { sidebar = .marketplace },
                onDocs: openWelcome,
                onKind: addFromMarketplace
            )
        }
    }

    @ViewBuilder private var contentColumn: some View {
        switch sidebar {
        case .integration(let id):
            if let c = integrations.config(id), c.kind == .vault {
                VaultView(selection: $selection)
            } else if let c = integrations.config(id), c.kind == .calendar {
                CalendarPane(config: c, selection: $selection)
            } else if let c = integrations.config(id), c.kind == .wordpress {
                WordPressPanel(configID: c.id).id(c.id)
            } else if let c = integrations.config(id) {
                notesList(.folder(c.folder), title: c.displayName, integration: c.id)
            } else {
                notesList(.all)
            }
        default:
            notesList(sidebar ?? .all)
        }
    }

    private func listPrompt(_ integration: UUID?, _ item: SidebarItem) -> String {
        if let kind = integration.flatMap({ integrations.config($0)?.kind }) {
            if kind == .gitlab || kind == .dev { return "Search projects" }
            if kind == .github { return "Search repos" }
            if kind == .skills { return "Search skills" }
        }
        if SkillsSync.isSkillTree(item.title) { return "Search skills" }
        return "Search"
    }

    private func notesList(_ item: SidebarItem, title: String? = nil, integration: UUID? = nil) -> some View {
        NoteListView(item: item, title: title, integrationID: integration, search: query, semanticMode: semantic.isEnabled && semanticMode, semanticIDs: semanticIDs, selection: $selection, newNote: newNote, clearSearch: { search = "" })
            #if os(iOS)
            .searchable(text: $search, prompt: semantic.isEnabled && semanticMode ? "Search by meaning" : listPrompt(integration, item))
            .toolbar {
                if semantic.isEnabled {
                    ToolbarItem(placement: .primaryAction) {
                        Button(semanticMode ? "Meaning" : "Text") { semanticMode.toggle() }
                    }
                }
            }
            #endif
            .task(id: "\(semantic.isEnabled)-\(store.isLoaded)-\(store.listGeneration)") {
                guard semantic.isEnabled else {
                    semanticMode = false
                    semanticIDs = []
                    return
                }
                // Before the library loads there are no notes, and indexing none of them would empty the saved index.
                guard store.isLoaded else { return }
                let inputs = store.notes.map { SemanticNoteInput(id: $0.id.uuidString, path: $0.path, title: $0.title, body: $0.body) }
                await semantic.reconcile(notes: inputs)
            }
            .task(id: "\(search)-\(semanticMode)-\(semantic.version)") {
                // Debounce: filter once per pause, not per keypress. Clearing is immediate.
                if !search.isEmpty { try? await Task.sleep(for: .milliseconds(150)) }
                guard !Task.isCancelled else { return }
                query = search
                if semantic.isEnabled && semanticMode && !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let inputs = store.notes.map { SemanticNoteInput(id: $0.id.uuidString, path: $0.path, title: $0.title, body: $0.body) }
                    let hits = await semantic.search(query: search, notes: inputs)
                    if !Task.isCancelled {
                        semanticIDs = hits.compactMap { UUID(uuidString: $0.id) }
                    }
                } else {
                    semanticIDs = []
                }
            }
    }

    #if DEBUG
    /// Dev hook: DEAR_UI_BENCH=1 switches the sidebar between a small tag and All Notes and times the main-thread stall.
    private func uiBench() async {
        guard ProcessInfo.processInfo.environment["DEAR_UI_BENCH"] != nil else { return }
        while !store.isLoaded || store.counts.all == 0 { try? await Task.sleep(for: .milliseconds(200)) }
        try? await Task.sleep(for: .seconds(3))
        let tag = store.counts.tags.first { $0.count >= 3 && $0.count <= 10 }?.tag ?? ""
        for _ in 1...3 {
            for target in [SidebarItem.tag(tag), .all] {
                let t = CFAbsoluteTimeGetCurrent()
                sidebar = target
                await withCheckedContinuation { c in DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { c.resume() } }
                print(String(format: "UIBENCH -> %@: %.0f ms", target.title, (CFAbsoluteTimeGetCurrent() - t) * 1000))
                try? await Task.sleep(for: .seconds(2))
            }
        }
        exit(0)
    }

    /// Dev hook: with DEAR_DEMO_LIBRARY set, opens DEAR_DEMO_OPEN (a library path) or the first pinned note.
    private func demoOpen() async {
        guard NoteStore.demoLibrary != nil else { return }
        let wanted = ProcessInfo.processInfo.environment["DEAR_DEMO_OPEN"]
        if wanted == "none" { return }
        while !store.isLoaded || store.notes.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
        // DEAR_DEMO_FOLDER opens a folder instead, such as a Songs folder for its board.
        if let folder = ProcessInfo.processInfo.environment["DEAR_DEMO_FOLDER"] {
            sidebar = .folder(folder)
            return
        }
        let note = store.notes.first { $0.path == wanted } ?? store.notes.first { store.pinned.contains($0.path) }
        if let note { open(note.id) }
    }
    #endif

    /// Reopens the note that was open when the app last quit, unless a link or demo already chose one.
    private func restoreLastNote() async {
        #if DEBUG
        if NoteStore.demoLibrary != nil { return }
        #endif
        while !store.isLoaded { try? await Task.sleep(for: .milliseconds(100)) }
        guard selection.isEmpty, let raw = UserDefaults.standard.string(forKey: "lastOpenedNote"), let id = UUID(uuidString: raw), store.note(id) != nil else { return }
        open(id)
    }

    /// Shows a note: clears the search and, if the current list doesn't include it, switches to one that does.
    private func open(_ id: UUID) {
        guard let n = store.note(id) else { return }
        search = ""
        query = ""
        let current = sidebar ?? .all
        let visible: Bool
        switch current {
        case .integration(let cid): visible = integrations.config(cid).map { !$0.folder.isEmpty && n.folder == $0.folder } ?? false
        case .clipboard, .marketplace: visible = false
        default: visible = !filter([n], item: current, pinned: store.pinned) { !$0.isTrashed && !NotePaths.isIntegrationOwned($0, owned: []) }.isEmpty
        }
        if !visible {
            if n.isTrashed { sidebar = .trash }
            else if let top = n.folder.split(separator: "/").first, Accounts.isAccountRoot(String(top)) { sidebar = .folder(String(top)) }
            else if let top = n.folder.split(separator: "/").first, SkillsSync.isSkillRoot(String(top)) { sidebar = .folder(String(top)) }
            else { sidebar = .all }
        }
        selection = [id]
    }

    /// A control, widget, Shortcut, Spotlight result, or Quick Capture link asked for the capture sheet or a note.
    private func takeAppRequest() {
        switch AppRequest.take() {
        case .capture:
            showQuickOpen = false
            showCapture = true
        case .open(let id):
            Task {
                while !store.isLoaded { try? await Task.sleep(for: .milliseconds(100)) }
                open(id)
            }
        case nil:
            break
        }
    }

    /// Shows what a `dear://` link did: the note, Quick Open with the query, or the board.
    private func followLink(_ outcome: DearActions.Outcome) {
        switch outcome {
        case .openNote(let id):
            open(id)
        case .search(let query):
            quickOpenQuery = query
            showQuickOpen = true
        case .openBoard(let folder):
            if let config = integrations.configs.first(where: { $0.kind == .kanban && $0.folder == folder }) {
                sidebar = .integration(config.id)
            } else {
                sidebar = .folder(folder)
            }
        }
    }

    /// Quick Open's "create": a note with this title in the current folder.
    private func createNamed(_ title: String) {
        var folder = ""
        switch sidebar {
        case .folder(let f):
            if let skillFolder, SkillsSync.isSkillTree(f) {
                newSkill(in: skillFolder, name: title)
                return
            }
            folder = f
        case .integration(let id):
            if integrations.config(id)?.kind == .skills {
                newSkill(in: integrations.config(id)?.folder ?? "", name: title)
                return
            }
            if let kind = integrations.config(id)?.kind, kind == .github || kind == .gitlab || kind == .dev { return }
            folder = integrations.config(id)?.folder ?? ""
        default: break
        }
        if let id = store.createNamed(in: folder, body: "# \(title)\n\n") { open(id) }
    }

    private var skillSlugs: Set<String> {
        guard let folder = skillFolder else { return [] }
        return Set(store.notes.compactMap { note -> String? in
            guard !note.isTrashed, note.folder == folder else { return nil }
            let named = SkillsSync.slug(SkillsSync.field("name", in: store.currentBody(note.id)) ?? "")
            let slug = named.isEmpty ? SkillsSync.slug(note.title) : named
            return slug.isEmpty ? nil : slug
        })
    }

    private func newSkill(in folder: String, name: String) {
        let slug = SkillsSync.slug(name)
        guard !slug.isEmpty, !skillSlugs.contains(slug) else { return }
        let body = SkillsSync.scaffold(named: slug, title: slug)
        guard let id = store.createNamed(in: folder, body: body, name: slug) else { return }
        writeSkillFiles(SkillFiles.templateFiles, skill: slug, folder: folder)
        open(id)
    }

    private func writeSkillFiles(_ files: [SkillFiles.File], skill: String, folder: String) {
        for file in files where file.relative != "SKILL.md" {
            let place = SkillFiles.notePath(root: folder, skill: skill, relative: file.relative)
            _ = store.createNamed(in: place.folder, body: file.body, name: place.base)
        }
    }

    private func installSkill(from url: String, in folder: String) async -> String? {
        do {
            let installed = try await SkillInstall.install(url)
            if skillSlugs.contains(SkillsSync.slug(installed.name)) || skillSlugs.contains(installed.name) { return "A skill with this name already exists." }
            guard let skill = installed.files.first(where: { $0.relative == "SKILL.md" }) else {
                return "That address does not contain a SKILL.md file."
            }
            guard let id = store.createNamed(in: folder, body: skill.body, name: installed.name) else {
                return "The skill could not be saved."
            }
            writeSkillFiles(installed.files, skill: installed.name, folder: folder)
            namingSkill = false
            open(id)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private func newNote() {
        var folder = ""
        var tag = ""
        switch sidebar {
        case .folder(let f):
            if SkillsSync.isSkillTree(f) { namingSkill = true; return }
            if Accounts.isAccountTree(f) || House.isHouseTree(f) || Countdown.isTree(f) || TopTen.isTree(f) || Gifts.isTree(f) || Songs.isTree(f) || Lightr.isTree(f) || Inspiration.isTree(f) || Kanban.containsBoard(f.split(separator: "/").first.map(String.init) ?? f, store: store) || MindMap.containsMap(f, store: store) { return }
            folder = f
        case .tag(let t): tag = t
        case .integration(let id):
            if let config = integrations.config(id) {
                if config.kind == .accounts || config.kind == .calendar || config.kind == .house || config.kind == .countdown || config.kind == .topten || config.kind == .gifts || config.kind == .kanban || config.kind == .mindmap || config.kind == .songs || config.kind == .lightr || config.kind == .prompts || config.kind == .recipes || config.kind == .inspiration { return }
                if config.kind == .skills { namingSkill = true; return }
                if config.kind == .github || config.kind == .gitlab || config.kind == .dev { return }
                folder = config.folder
            }
        default: break
        }
        pendingNoteFolder = folder
        pendingNoteTag = tag
        namingNote = true
    }

    private func createAskedNote(_ title: String) {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        var body = "# \(name)\n\n"
        if !pendingNoteTag.isEmpty { body += "#\(pendingNoteTag)\n" }
        if let id = store.createNamed(in: pendingNoteFolder, body: body, name: name) {
            if case .trash = sidebar { sidebar = .all }
            selection = [id]
        }
    }

    private func openWelcome() {
        guard let id = store.ensureWelcome() else { return }
        sidebar = store.note(id)?.isTrashed == true ? .trash : .all
        selection = [id]
    }
}

/// The open note's words in the Blood status band. They are counted in the background, as in the editor's footer, because
/// the band is drawn with the whole window.
private struct BloodWordCount: View {
    @Environment(NoteStore.self) private var store
    let noteID: UUID
    @State private var stats = TextStats()

    var body: some View {
        Text(stats.words > 0 ? "\(stats.words) words" : "")
            .onChange(of: store.note(noteID)?.body ?? "", initial: true) { _, text in stats.update(text, delay: .zero) }
    }
}

struct MultiNoteSelection: View {
    @Environment(\.dearTheme) private var theme
    let count: Int
    var item = "notes"
    let permanent: Bool
    let delete: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text("\(count)")
                .font(.system(size: 64, weight: .semibold))
                .foregroundStyle(theme.textColor)
            Text(item)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(theme.secondaryColor)
            Button(permanent ? "Delete Forever" : "Move to Trash", role: .destructive, action: delete)
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
    }
}

struct EmptyState: View {
    @Environment(\.dearTheme) var theme
    @Environment(\.dearChrome) private var chrome
    var item = "note"
    var onCreate: (() -> Void)? = nil
    var onAddIntegration: (() -> Void)? = nil
    var onDocs: (() -> Void)? = nil
    var onKind: ((IntegrationKind) -> Void)? = nil

    private var home: Bool { item == "note" && onCreate != nil }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Image("DeerMark").resizable().scaledToFit().frame(width: home ? 56 : 72, height: home ? 56 : 72)
                if home {
                    Text("Open a note.")
                        .font(.system(size: 32, weight: .semibold))
                        .foregroundStyle(theme.textColor)
                        .multilineTextAlignment(.center)
                    Text("Choose a note from your library, or search by title, tag, or text.")
                        .font(.system(size: 15))
                        .foregroundStyle(theme.secondaryColor)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 420)
                    HStack(spacing: 10) {
                        Button("Create a note", action: { onCreate?() })
                            .designPrimaryButton()
                        Button("Add Integration", action: { onAddIntegration?() }).designAlternative()
                        Button("View Docs", action: { onDocs?() }).designAlternative()
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 88), spacing: 10)], spacing: 10) {
                        bubble("Note", icon: "book-open") { onCreate?() }
                        ForEach(IntegrationKind.allCases.filter(\.isAvailable)) { kind in
                            bubble(kind.title, icon: kind.icon) { onKind?(kind) }
                        }
                    }
                    .frame(maxWidth: 520)
                    .padding(.top, 8)
                } else {
                    Text("Dear")
                        .font(.system(size: 40, weight: .semibold))
                        .foregroundStyle(theme.textColor)
                    Text("No \(item) selected")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(theme.secondaryColor)
                }
            }
            .padding(28)
            .frame(maxWidth: .infinity)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
    }

    private func bubble(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 8) {
                FolderIconView(iconID: icon, size: 22, lineWidth: 1.75)
                    .foregroundStyle(theme.textColor)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(theme.textColor)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, minHeight: 84)
            .background {
                if chrome.flat {
                    Color.clear.designTile()
                } else {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(theme.backgroundColor.opacity(0.72))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.textColor.opacity(0.1), lineWidth: 1))
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }
}

// MARK: Sidebar

private struct FolderIconRequest: Identifiable {
    let folder: String
    let fallback: String?
    var id: String { folder }
}

private struct FolderIconGrid: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.dearTheme) private var theme
    let folder: String
    let fallback: String?
    let dismiss: () -> Void

    var body: some View {
        let current = settings.icon(for: folder)
        VStack(alignment: .leading, spacing: 8) {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 4), count: 6), spacing: 4) {
                    ForEach(FolderIcons.all) { spec in
                        Button {
                            settings.setFolderIcon(spec.id, for: folder)
                            dismiss()
                        } label: {
                            FolderIconView(iconID: spec.id, size: 16, lineWidth: 1.6)
                                .frame(width: 32, height: 32)
                                .background(spec.id == current ? theme.accentColor.opacity(0.18) : Color.clear)
                                .overlay(Rectangle().stroke(spec.id == current ? theme.accentColor : Color.clear, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(spec.label)
                    }
                }
            }
            .frame(height: 280)
            if settings.folderIcons[folder] != nil {
                Button("Reset to Default") {
                    settings.setFolderIcon(fallback, for: folder)
                    dismiss()
                }
                .buttonStyle(.borderless)
                .font(.caption)
            }
        }
        .padding(10)
        .frame(width: 236)
        .background(theme.backgroundColor)
    }
}

/// Takes only `$state` bindings. A binding built from closures is new on every draw, so SwiftUI could never skip the sidebar.
struct SidebarView: View {
    @Environment(NoteStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(IntegrationStore.self) private var integrations
    @Environment(ClipboardStore.self) private var clipboard
    @Environment(\.dearTheme) private var theme
    @Binding var selection: SidebarItem?
    @Binding var showImport: Bool
    @Binding var showSettings: Bool
    @State private var newFolderName = ""
    @State private var askNewFolder = false
    @State private var removing: IntegrationConfig?
    @State private var removingBoard: String?
    @State private var editing: IntegrationConfig?
    @State private var raindropToken = false
    @State private var readwiseToken = false
    @State private var iconRequest: FolderIconRequest?
    @State private var skillsGrantID: UUID?

    private func rowInk(_ item: SidebarItem, icon: Bool = false) -> Color {
        let chrome = settings.chromeStyle
        if icon { return chrome == .nike ? theme.textColor : chrome.flat ? theme.accentInk : theme.accentColor }
        return theme.secondaryColor
    }

    /// Counts are precomputed by the store once per change, not filtered per row per render.
    private func count(_ item: SidebarItem) -> Int {
        let c = store.counts
        switch item {
        case .all: return c.all
        case .pinned: return c.pinned
        case .untagged: return c.untagged
        case .todo: return c.todo
        case .trash: return c.trash
        case .folder(let f):
            if SkillsSync.isSkillRoot(f) { return store.notes.filter { !$0.isTrashed && $0.folder == f }.count }
            return c.folders[f] ?? 0
        case .tag: return 0
        case .integration(let id):
            guard let config = integrations.config(id), !config.folder.isEmpty else { return 0 }
            if config.kind == .skills { return store.notes.filter { !$0.isTrashed && $0.folder == config.folder }.count }
            return c.folders[config.folder] ?? 0
        case .clipboard: return clipboard.items.count
        case .marketplace: return 0
        }
    }

    var body: some View {
        List(selection: $selection) {
            Section {
                row("All Notes", "tray.full", .all)
                row("Pinned", "pin", .pinned)
                row("Untagged", "tag.slash", .untagged)
                row("Todo", "checkmark.circle", .todo)
                row("Clipboard", "doc.on.clipboard", .clipboard)
                row("Trash", "trash", .trash)
            } header: {
                PlateHeader(title: "Library").edgeToEdgeRow(header: true)
            }
            let owned = integrations.ownedFolders
            let skillFolders = store.folders.filter { SkillsSync.isSkillRoot($0) && !owned.contains($0) }
            let accountFolders = store.folders.filter { Accounts.isAccountRoot($0) && !owned.contains($0) }
            let kanbanFolders = store.folders.filter { Kanban.containsBoard($0, store: store) && !owned.contains($0) }
            let mindMapFolders = store.folders.filter { !$0.contains("/") && MindMap.containsMap($0, store: store) && !owned.contains($0) }
            Section {
                HStack(spacing: 6) {
                    FolderIconView(iconID: "compass", size: 15).foregroundStyle(rowInk(.marketplace, icon: true)).frame(width: 18)
                    Text("Marketplace")
                    Spacer()
                }
                .menuRow(selected: selection == .marketplace, sidebar: true)
                .tag(SidebarItem.marketplace)
                ForEach(integrations.configs) { c in
                    integrationRow(c)
                        .contextMenu {
                            if c.kind != .vault && c.kind != .wordpress && c.kind != .calendar { Button("Sync Now") { integrations.sync(c.id) } }
                            if c.kind == .skills { Button("Choose Skills Folder…") { integrations.skillsGrant = c.id } }
                            if c.kind.isRepoHost { Button("Choose Repositories and Options…") { editing = c } }
                            if c.kind == .raindrop { Button("Raindrop Token…") { raindropToken = true } }
                            if c.kind == .readwise { Button("Readwise Token…") { readwiseToken = true } }
                            if !c.folder.isEmpty { chooseIcon(for: c.folder, defaultIcon: c.kind.icon) }
                            Button("Remove Integration…", role: .destructive) { removing = c }
                        }
                }
                ForEach(skillFolders, id: \.self) { f in
                    folderRow(f, iconID: settings.icon(for: f), item: .folder(f))
                        .contextMenu { chooseIcon(for: f, defaultIcon: "square.grid.2x2") }
                }
                ForEach(accountFolders, id: \.self) { f in
                    folderRow(f, iconID: settings.icon(for: f), item: .folder(f))
                        .contextMenu { chooseIcon(for: f, defaultIcon: "briefcase") }
                }
                ForEach(kanbanFolders, id: \.self) { f in
                    folderRow(f, iconID: settings.icon(for: f), item: .folder(f))
                        .contextMenu {
                            chooseIcon(for: f, defaultIcon: "file-text")
                            Button("Remove Integration…", role: .destructive) { removingBoard = f }
                        }
                }
                ForEach(mindMapFolders, id: \.self) { f in
                    folderRow(mapLabel(f), iconID: settings.icon(for: f), item: .folder(f))
                        .contextMenu {
                            chooseIcon(for: f, defaultIcon: IntegrationKind.mindmap.icon)
                            Button("Remove Integration…", role: .destructive) { removingBoard = f }
                        }
                }
                if integrations.configs.isEmpty && skillFolders.isEmpty && accountFolders.isEmpty && kanbanFolders.isEmpty && mindMapFolders.isEmpty {
                    Button { selection = .marketplace } label: { Label("Add Integration…", systemImage: "plus") }
                        .buttonStyle(.borderless).foregroundStyle(theme.secondaryColor)
                        .edgeToEdgeRow()
                        .edgeToEdgeClearRow()
                }
            } header: {
                HStack {
                    PlateHeader(title: "Integrations")
                    Spacer()
                    Button { selection = .marketplace } label: { Image(systemName: "plus") }
                        .buttonStyle(.borderless).help("Marketplace")
                }
                .edgeToEdgeRow(header: true)
            }
            let discovered = store.folders.filter { isLibraryFolder($0, owned: owned) }
            let named = settings.userFolders.filter { isLibraryFolder($0, owned: owned) }
            let folders = Array(Set(discovered).union(named)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            Section {
                ForEach(folders, id: \.self) { f in
                    let depth = f.filter { $0 == "/" }.count
                    folderRow((f as NSString).lastPathComponent, iconID: settings.icon(for: f), item: .folder(f), dropFolder: f)
                        .padding(.leading, CGFloat(depth) * 12)
                        .contextMenu { chooseIcon(for: f, defaultIcon: nil) }
                }
            } header: {
                HStack {
                    PlateHeader(title: "Folders")
                    Spacer()
                    Button { askNewFolder = true } label: { Image(systemName: "plus") }
                        .buttonStyle(.borderless).help("New Folder")
                }
                .edgeToEdgeRow(header: true)
            }
            let tags = store.counts.tags
            if !tags.isEmpty {
                Section {
                    ForEach(tags, id: \.tag) { t in
                        let depth = t.tag.filter { $0 == "/" }.count
                        row((t.tag as NSString).lastPathComponent, "number", .tag(t.tag), count: t.count).padding(.leading, CGFloat(depth) * 12)
                    }
                } header: {
                    PlateHeader(title: "Tags").edgeToEdgeRow(header: true)
                }
            }
        }
        .font(.system(size: 13, weight: settings.chromeStyle == .te ? .regular : .medium))
        .textCase(nil)
        #if os(iOS)
        .listRowSpacing(0)
        #endif
        #if os(macOS)
        .listStyle(.plain)
        #else
        .edgeToEdgeList()
        #endif
        .scrollContentBackground(.hidden)
        .tint(theme.accentColor)
        .hideMacListSelection()
        #if os(macOS)
        .safeAreaInset(edge: .top, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .center, spacing: 8) {
                    Text("DEAR")
                        .font(.system(size: 43, weight: .black))
                        .tracking(-2.2)
                        .foregroundStyle(theme.textColor)
                    Image("DeerWordmark")
                        .resizable()
                        .scaledToFit()
                        .frame(height: 39)
                        .accessibilityHidden(true)
                }
                HStack(spacing: 0) {
                    let tagline = Array("DATA ENCRYPTED AT REST")
                    ForEach(Array(tagline.enumerated()), id: \.offset) { index, character in
                        Text(String(character))
                        if index < tagline.count - 1 { Spacer(minLength: 0) }
                    }
                }
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.secondaryColor)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("DEAR, Data Encrypted At Rest")
        }
        #endif
        .safeAreaInset(edge: .bottom) {
            HStack {
                Menu {
                    Button("New Folder…") { askNewFolder = true }
                    Button("Add Starter Folders") { store.addStarterFolders() }
                    #if os(iOS)
                    Divider()
                    Button("Import Notes (Evernote, Notion, Obsidian, Apple Notes, Markdown)…") { showImport = true }
                    #endif
                    if store.counts.trash > 0 { Button("Empty Trash", role: .destructive) { store.emptyTrash() } }
                } label: { Image(systemName: "plus.circle") }
                .menuStyle(.borderlessButton).fixedSize()
                Spacer()
                #if os(iOS)
                Image(systemName: store.isICloud ? "icloud" : "externaldrive")
                    .foregroundStyle(theme.secondaryColor)
                    .help(store.syncStatus)
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
                #endif
            }
            .padding(10)
            .edgeToEdgeBar()
        }
        .dearSectionBackground(theme.sidebarColor, pane: .sidebar, base: 0.9)
        .alert("New Folder", isPresented: $askNewFolder) {
            TextField("Name", text: $newFolderName)
            Button("Create") { makeFolder() }
            Button("Cancel", role: .cancel) { newFolderName = "" }
        }
        .sheet(item: $editing) { c in
            ThemedRoot { IntegrationOptionsSheet(config: c) }.environment(store).environment(settings).environment(integrations)
        }
        .sheet(isPresented: $raindropToken) {
            ThemedRoot { RaindropTokenSheet() }.environment(store).environment(settings).environment(integrations)
        }
        .sheet(isPresented: $readwiseToken) {
            ThemedRoot { ReadwiseTokenSheet() }.environment(store).environment(settings).environment(integrations)
        }
        .popover(item: $iconRequest, arrowEdge: .trailing) { request in
            FolderIconGrid(folder: request.folder, fallback: request.fallback) { iconRequest = nil }
                .environment(settings)
        }
        #if os(macOS)
        .onChange(of: integrations.skillsGrant) { _, id in if let id { skillsGrantID = id } }
        .fileImporter(isPresented: Binding(get: { integrations.skillsGrant != nil }, set: { if !$0 { integrations.skillsGrant = nil } }), allowedContentTypes: [.folder]) { result in
            guard let id = skillsGrantID, case .success(let url) = result else { return }
            integrations.grantSkillsFolder(id, url)
        }
        .fileDialogDefaultDirectory(SkillsSync.root)
        #endif
        .confirmationDialog("Remove \(removing?.displayName ?? "integration")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
            Button("Remove", role: .destructive) {
                if let c = removing {
                    if selection == .integration(c.id) { selection = .all }
                    integrations.remove(c.id)
                    if c.kind == .kanban || c.kind == .mindmap, !c.folder.isEmpty { removeBoard(c.folder) }
                }
                removing = nil
            }
        } message: {
            if let c = removing {
                if c.kind == .kanban {
                    Text(Self.boardRemovalMessage)
                } else if c.kind == .mindmap {
                    Text(Self.mapRemovalMessage)
                } else {
                    Text(c.folder.isEmpty ? "Your notes are not changed." : "Its notes stay in the \(Gifts.displayPath(c.folder)) folder as ordinary notes.")
                }
            }
        }
        .confirmationDialog("Remove \(removingBoard ?? "board")?", isPresented: Binding(get: { removingBoard != nil }, set: { if !$0 { removingBoard = nil } })) {
            Button("Remove", role: .destructive) {
                if let folder = removingBoard { removeBoard(folder) }
                removingBoard = nil
            }
        } message: {
            Text(removingBoard.map { MindMap.containsMap($0, store: store) } == true ? Self.mapRemovalMessage : Self.boardRemovalMessage)
        }
    }

    private static let boardRemovalMessage = "The board and its cards move to the Trash on every device. Restore the board from the Trash to bring it back."
    private static let mapRemovalMessage = "Every map and its branches move to the Trash on every device. Restore a map from the Trash to bring it back."

    /// The integration shows its first map's name, which a rename on any device changes, rather than its folder name.
    private func mapLabel(_ folder: String) -> String { store.boards.maps[MindMap.topFolder(folder)] ?? folder }

    /// A board has no notes to leave behind, so removing it moves its board note, and with it the cards, to the Trash.
    private func removeBoard(_ folder: String) {
        for note in store.notes where !note.isTrashed && (note.folder == folder || note.folder.hasPrefix(folder + "/"))
            && (store.kanban.isBoard(note, body: store.currentBody(note.id)) || store.mindmap.isMap(note, body: store.currentBody(note.id))) {
            store.trash(note.id)
        }
        settings.retireIntegrationFolder(folder)
        if selection == .folder(folder) { selection = .all }
    }

    @ViewBuilder
    private func integrationRow(_ c: IntegrationConfig) -> some View {
        let n = c.folder.isEmpty ? 0 : (store.counts.folders[c.folder] ?? 0)
        let iconID = c.folder.isEmpty ? c.kind.icon : (settings.folderIcons[c.folder] ?? c.kind.icon)
        HStack(spacing: 6) {
            FolderIconView(iconID: iconID, size: 15).foregroundStyle(rowInk(.integration(c.id), icon: true)).frame(width: 18)
            Text(c.kind == .mindmap && !c.folder.isEmpty ? mapLabel(c.folder) : c.displayName)
            Spacer()
            if integrations.syncing.contains(c.id) {
                ProgressView().controlSize(.mini)
            } else if let e = c.lastError {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help(e)
            }
            if n > 0 { Text("\(n)").font(.caption).foregroundStyle(rowInk(.integration(c.id))) }
        }
        .menuRow(selected: selection == .integration(c.id), sidebar: true)
        .tag(SidebarItem.integration(c.id))
    }

    private func isLibraryFolder(_ folder: String, owned: Set<String>) -> Bool {
        folder != Note.trashFolder && !owned.contains { folder == $0 || folder.hasPrefix($0 + "/") } && !SkillsSync.isSkillTree(folder) && !Accounts.isAccountTree(folder) && !House.isHouseTree(folder) && !Countdown.isTree(folder) && !TopTen.isTree(folder) && !Gifts.isTree(folder) && !Songs.isTree(folder) && !Lightr.isTree(folder) && !Inspiration.isTree(folder) && !Kanban.containsBoard(folder, store: store) && !MindMap.containsMap(folder, store: store)
    }

    private func makeFolder() {
        let typed = newFolderName
        newFolderName = ""
        guard let name = NoteStore.folderName(typed) else { return }
        store.createFolder(name)
        settings.addUserFolder(name)
        selection = .folder(name)
    }

    private func acceptNotes(_ providers: [NSItemProvider], folder: String) -> Bool {
        guard let provider = providers.first else { return false }
        _ = provider.loadObject(ofClass: NSString.self) { object, _ in
            guard let raw = object as? String else { return }
            let ids = NoteDrag.ids(in: raw)
            guard !ids.isEmpty else { return }
            Task { @MainActor in
                for id in ids { store.moveNote(id, toFolder: folder) }
            }
        }
        return true
    }

    @ViewBuilder
    private func folderRow(_ title: String, iconID: String, item: SidebarItem, count: Int? = nil, dropFolder: String? = nil) -> some View {
        let n = count ?? self.count(item)
        let row = HStack(spacing: 6) {
            FolderIconView(iconID: iconID, size: 15).foregroundStyle(rowInk(item, icon: true)).frame(width: 18)
            Text(title)
            Spacer()
            if n > 0 { Text("\(n)").font(.caption).foregroundStyle(rowInk(item)) }
        }.menuRow(selected: selection == item, sidebar: true).tag(item)
        if let dropFolder {
            FolderDropTarget(highlight: theme.accentColor.opacity(0.22)) { acceptNotes($0, folder: dropFolder) } content: { row }
        } else {
            row
        }
    }

    private func chooseIcon(for folder: String, defaultIcon: String?) -> some View {
        Button("Folder Icon") { iconRequest = FolderIconRequest(folder: folder, fallback: defaultIcon) }
    }

    @ViewBuilder
    private func row(_ title: String, _ icon: String, _ item: SidebarItem, count: Int? = nil) -> some View {
        let n = count ?? self.count(item)
        HStack {
            Label(title, systemImage: icon)
            Spacer()
            if n > 0 { Text("\(n)").font(.caption).foregroundStyle(rowInk(item)) }
        }.menuRow(selected: selection == item, sidebar: true).tag(item)
    }
}

struct TypingCaret: View {
    var active: Bool
    @State private var on = true

    var body: some View {
        Text(active && on ? "▌" : " ")
            .font(.body.monospaced())
            .foregroundStyle(.tint)
            .accessibilityLabel(active ? "Typing" : "")
            .onChange(of: active) { _, typing in
                on = true
                guard typing else { return }
            }
            .task(id: active) {
                guard active else { return }
                while !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(530))
                    on.toggle()
                }
            }
    }
}

/// `general` tells which notes All Notes, Pinned, Untagged, Todo, and tags may show. Integration notes are left out.
func filter(_ notes: [Note], item: SidebarItem, pinned: Set<String>, general: (Note) -> Bool) -> [Note] {
    let notes = notes.filter { !$0.isFolderMarker }
    switch item {
    case .all: return notes.filter(general)
    case .pinned: return notes.filter { general($0) && pinned.contains($0.path) }
    case .untagged: return notes.filter { general($0) && $0.tags.isEmpty }
    case .todo: return notes.filter { general($0) && $0.hasOpenTodo }
    case .trash: return notes.filter { $0.isTrashed }
    case .folder(let f):
        let sub = f + "/"
        return notes.filter { !$0.isTrashed && ($0.folder == f || $0.folder.hasPrefix(sub)) }
    case .tag(let t):
        let sub = t + "/"
        return notes.filter { general($0) && $0.tags.contains { $0 == t || $0.hasPrefix(sub) } }
    case .integration, .clipboard, .marketplace:
        return []   // ContentView shows an integration's folder, the Vault, or the clipboard instead
    }
}

// MARK: Note list

struct NoteListView: View {
    @Environment(NoteStore.self) private var store
    @Environment(IntegrationStore.self) private var integrations
    @Environment(AppSettings.self) private var settings
    @Environment(\.dearTheme) private var theme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    let item: SidebarItem
    var title: String? = nil
    /// Set when listing an integration's folder, which has its own sort.
    var integrationID: UUID? = nil
    let search: String
    var semanticMode: Bool = false
    var semanticIDs: [UUID] = []
    @Binding var selection: Set<UUID>
    #if os(iOS)
    @State private var choosing = false
    #endif
    let newNote: () -> Void
    let clearSearch: () -> Void

    private var skills: Bool {
        if integrationID.flatMap({ integrations.config($0)?.kind }) == .skills { return true }
        if case .folder(let folder) = item { return SkillsSync.isSkillTree(folder) }
        return false
    }
    private var github: Bool { integrationID.flatMap { integrations.config($0)?.kind } == .github }
    private var gitlab: Bool { integrationID.flatMap { integrations.config($0)?.kind } == .gitlab }
    private var dev: Bool { integrationID.flatMap { integrations.config($0)?.kind } == .dev }
    private var repos: Bool { github || gitlab }
    private var noun: String { skills ? "skill" : gitlab || dev ? "project" : github ? "repo" : "note" }
    private var nouns: String { skills ? "skills" : gitlab || dev ? "projects" : github ? "repos" : "notes" }

    /// `store.ordered` is already sorted (pinned first, newest first), so this is one linear filter. The store worked out
    /// which notes are general after the last change; doing it here read every note's text on each draw.
    private func filteredItems() -> [Note] {
        let general = store.generalIDs
        var list = filter(store.ordered, item: item, pinned: store.pinned) { general.contains($0.id) }
        if skills { list = list.filter(SkillFiles.isRootNote) }
        if !search.isEmpty {
            if semanticMode {
                let byID = Dictionary(uniqueKeysWithValues: list.map { ($0.id, $0) })
                return semanticIDs.compactMap { byID[$0] }
            }
            let q = Note.fold(search)
            list = list.filter { $0.matches(folded: q) }
        }
        if let c = integrationID.flatMap(integrations.config) { return sorted(list, c) }
        if settings.sortDirection == .oldestFirst {
            // Pinned notes stay on top; each group flips to oldest first.
            let split = list.firstIndex { !store.pinned.contains($0.path) } ?? list.count
            list = Array(list[..<split].reversed()) + Array(list[split...].reversed())
        }
        return list
    }

    /// Titles default to A to Z; dates follow the order chosen in Settings.
    private func ascending(_ c: IntegrationConfig) -> Bool {
        c.ascending ?? (c.sort == .title ? true : settings.sortDirection == .oldestFirst)
    }

    private func sorted(_ list: [Note], _ c: IntegrationConfig) -> [Note] {
        let asc = ascending(c)
        let links = integrations.links
        func date(_ n: Note) -> Date {
            switch c.sort {
            case .lastUpdated: links[n.id]?.updated ?? n.modified
            case .created: links[n.id]?.created ?? n.modified
            case .modified, .title: n.modified
            }
        }
        var keyed = list.map { (note: $0, pin: store.pinned.contains($0.path), date: date($0)) }
        keyed.sort { a, b in
            if a.pin != b.pin { return a.pin }
            if c.sort != .title && a.date != b.date { return asc ? a.date < b.date : a.date > b.date }
            let r = a.note.title.localizedStandardCompare(b.note.title)
            return c.sort == .title && !asc ? r == .orderedDescending : r == .orderedAscending
        }
        return keyed.map(\.note)
    }

    private func sortMenu(_ c: IntegrationConfig) -> some View {
        let asc = ascending(c)
        return Menu {
            Picker("Sort By", selection: Binding(get: { c.sort }, set: { integrations.setSort(c.id, $0, ascending: nil) })) {
                ForEach(IntegrationSort.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.inline)
            Picker("Order", selection: Binding(get: { asc }, set: { integrations.setSort(c.id, c.sort, ascending: $0) })) {
                Text(c.sort == .title ? "A to Z" : "Oldest First").tag(true)
                Text(c.sort == .title ? "Z to A" : "Newest First").tag(false)
            }
            .pickerStyle(.inline)
        } label: { Label("Sort", systemImage: "arrow.up.arrow.down") }
        .help("Sorted by \(c.sort.title.lowercased())")
    }

    var body: some View {
        let items = filteredItems()
        VStack(spacing: 0) {
            #if os(macOS)
            macListBar(items.count)
            #endif
            Group {
                if skills { skillRows(items) } else if gitlab { gitlabRows(items) } else if github { repoCards(items) } else if dev { devRows(items) } else { noteRows(items) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle(title ?? item.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let c = integrationID.flatMap(integrations.config) { ToolbarItem { sortMenu(c) } }
            #if os(iOS)
            ToolbarItem {
                Button(choosing ? "Done" : "Select") {
                    choosing.toggle()
                    if !choosing, selection.count > 1 { selection = [] }
                }
            }
            #endif
            if !selection.isEmpty {
                ToolbarItem {
                    Button(deleteTitle(selection), role: .destructive) { discard(selection) }
                }
            }
            ToolbarItem { Button { store.quickOpenTick += 1 } label: { Label("Quick Open", systemImage: "magnifyingglass.circle") }.help("Quick Open (⌘O)") }
            if !repos && !dev {
                ToolbarItem { Button(action: newNote) { Label(skills ? "New Skill" : "New Note", systemImage: "square.and.pencil") } }
            }
        }
        #endif
        .overlay {
            if items.isEmpty {
                VStack(spacing: 8) {
                    Text(search.isEmpty ? "No \(nouns)" : "No results").foregroundStyle(theme.secondaryColor)
                    if !search.isEmpty { Button("Clear search", action: clearSearch).designSecondaryButton() }
                }
            }
        }
    }

    #if os(macOS)
    private func macListBar(_ count: Int) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title ?? item.title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(theme.textColor)
                Text("\(count) \(nouns)")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.secondaryColor)
            }
            Spacer(minLength: 8)
            if let c = integrationID.flatMap(integrations.config) { sortMenu(c).labelStyle(.iconOnly) }
            if !selection.isEmpty {
                Button(deleteTitle(selection), role: .destructive) { discard(selection) }
                    .buttonStyle(.borderless)
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
            }
            if !repos && !dev {
                Button(action: newNote) {
                    Text(skills ? "New skill" : "New note")
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                }
                .designPromotedButton()
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
    #endif

    private func devRows(_ items: [Note]) -> some View {
        List(selection: $selection) {
            ForEach(items) { n in
                HStack(spacing: 8) {
                    #if os(macOS)
                    Image(nsImage: NSWorkspace.shared.icon(forFileType: "public.folder"))
                        .resizable()
                        .frame(width: 18, height: 18)
                    #else
                    Image(systemName: "folder.fill").foregroundStyle(Color(hex: "4A90E2"))
                    #endif
                    Text(n.title).lineLimit(1)
                    Spacer(minLength: 8)
                    Text(n.modified.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption)
                        .foregroundStyle(settings.chromeStyle.inverseRows && selection.contains(n.id) ? theme.backgroundColor : theme.secondaryColor)
                }
                .menuRow(selected: selection.contains(n.id))
                .tag(n.id)
                .contextMenu { menu(n, ids: selection.contains(n.id) ? selection : [n.id]) }
            }
        }
        .edgeToEdgeList()
        #if os(iOS)
        .listRowSpacing(0)
        #endif
        .onDeleteKey { discard(selection) }
    }

    /// Covers the system gray used when the editor, not the list, is focused. A selected row stays the accent.
    @ViewBuilder private func rowPlate(_ selected: Bool) -> some View {
        if selected && !settings.chromeStyle.flat {
            let factor = SectionOpacity.factor(percent: settings.sectionOpacity, scope: settings.opacityScope, pane: .list, reduceTransparency: reduceTransparency)
            ZStack {
                theme.backgroundColor.opacity(factor)
                theme.accentColor.opacity(0.18)
            }
        } else {
            Color.clear
        }
    }

    private func noteRows(_ items: [Note]) -> some View {
        List(selection: $selection) {
            ForEach(items) { n in
                NoteRow(note: n, pinned: store.pinned.contains(n.path), launch: integrations.launchKind(for: n.id), selected: selection.contains(n.id))
                    .listRowBackground(rowPlate(selection.contains(n.id)))
                    .designRow(selected: selection.contains(n.id))
                    .edgeToEdgeRow()
                    .tag(n.id)
                    // A tap selects at once. The drag is only for moving the note onto a folder.
                    .simultaneousGesture(TapGesture().onEnded { selection = [n.id] })
                    .onDrag { NoteDrag.payload(selection.contains(n.id) ? selection : [n.id]) }
                    .contextMenu { menu(n, ids: selection.contains(n.id) ? selection : [n.id]) }
                    .swipeActions { if n.isTrashed { Button("Restore") { store.restore(n.id) } } else { Button("Trash", role: .destructive) { store.trash(n.id) } } }
            }
        }
        .onDeleteKey { discard(selection) }
        #if os(iOS)
        .modifier(IOSSelectionMode(active: choosing))
        #endif
        // When the contents change wholesale, build a fresh list instead of diffing. On macOS a diff that inserts
        // thousands of rows makes the table measure every inserted row (seconds); a fresh list measures only visible rows.
        .id(ListIdentity(item: item, search: search, generation: store.listGeneration, empty: items.isEmpty))
        #if os(iOS)
        .listRowSpacing(0)
        #endif
        #if os(macOS)
        .listStyle(.plain)
        #else
        .edgeToEdgeList()
        #endif
        .scrollContentBackground(.hidden)
        .hideMacListSelection()
        .dearSectionBackground(theme.backgroundColor, pane: .list)
    }

    private func repoCards(_ items: [Note]) -> some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                ForEach(items) { n in
                    let card = repoFields(n)
                    RepoCard(title: card.title, detail: card.detail, language: card.language, stars: card.stars, forks: card.forks, visibility: card.visibility, selected: selection.contains(n.id), open: { choose(n.id, in: items) }) {
                        Menu {
                            menu(n, ids: selection.contains(n.id) ? selection : [n.id])
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(theme.secondaryColor)
                                .frame(width: 28, height: 28)
                        }
                        #if os(macOS)
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        #endif
                    }
                    .contextMenu { menu(n, ids: selection.contains(n.id) ? selection : [n.id]) }
                }
            }
            .padding(12)
        }
        .onDeleteKey { discard(selection) }
        .dearSectionBackground(theme.backgroundColor, pane: .list)
        .task {
            guard let id = integrationID, integrations.items[id] == nil else { return }
            integrations.sync(id)
        }
    }

    private func gitlabRows(_ items: [Note]) -> some View {
        ScrollView {
            LazyVStack(spacing: 10) {
                ForEach(items) { n in
                    let card = gitlabFields(n)
                    GitLabProjectRow(namespace: card.namespace, name: card.name, detail: card.detail, visibility: card.visibility, role: card.role, pipeline: card.pipeline, stars: card.stars, forks: card.forks, mergeRequests: card.mergeRequests, issues: card.issues, created: card.created, selected: selection.contains(n.id), open: { choose(n.id, in: items) }) {
                        Menu {
                            menu(n, ids: selection.contains(n.id) ? selection : [n.id])
                        } label: {
                            Image(systemName: "ellipsis")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(theme.secondaryColor)
                                .frame(width: 28, height: 28)
                        }
                        #if os(macOS)
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                        #endif
                    }
                    .contextMenu { menu(n, ids: selection.contains(n.id) ? selection : [n.id]) }
                }
            }
            .padding(12)
        }
        .onDeleteKey { discard(selection) }
        .dearSectionBackground(theme.backgroundColor, pane: .list)
        .task {
            guard let id = integrationID, integrations.items[id] == nil else { return }
            integrations.sync(id)
        }
    }

    private struct GitLabFields {
        var namespace: String
        var name: String
        var detail: String
        var visibility: String?
        var role: String
        var pipeline: String
        var stars: Int
        var forks: Int
        var mergeRequests: Int
        var issues: Int
        var created: Date?
    }

    private func gitlabFields(_ note: Note) -> GitLabFields {
        let link = integrations.links[note.id]
        let item = link.flatMap { l in integrations.items[l.integration]?.first { $0.id == l.externalID } }
        let detail = {
            let stored = item?.detail ?? link?.detail ?? ""
            return stored.isEmpty ? quotedDetail(store.currentBody(note.id)) : stored
        }()
        return GitLabFields(namespace: item?.namespace ?? link?.namespace ?? "",
                            name: item?.name ?? note.title,
                            detail: detail,
                            visibility: item?.visibility ?? link?.visibility,
                            role: item?.role ?? link?.role ?? "",
                            pipeline: item?.pipeline ?? link?.pipeline ?? "",
                            stars: item?.stars ?? link?.stars ?? 0,
                            forks: item?.forks ?? link?.forks ?? 0,
                            mergeRequests: item?.mergeRequests ?? link?.mergeRequests ?? 0,
                            issues: item?.issues ?? link?.issues ?? 0,
                            created: item?.created ?? link?.created)
    }

    private struct RepoFields {
        var title: String
        var detail: String
        var language: String?
        var stars: Int?
        var forks: Int?
        var visibility: String?
    }

    private func repoFields(_ note: Note) -> RepoFields {
        let link = integrations.links[note.id]
        let item = link.flatMap { l in integrations.items[l.integration]?.first { $0.id == l.externalID } }
        let account = link.flatMap { integrations.config($0.integration)?.account } ?? ""
        let fullName = item?.fullName ?? link?.fullName ?? ""
        let owner = fullName.split(separator: "/").first.map(String.init) ?? ""
        let name = item?.name ?? note.title
        let title = !owner.isEmpty && owner.caseInsensitiveCompare(account) != .orderedSame && !fullName.isEmpty ? fullName : name
        let detail = {
            let stored = item?.detail ?? link?.detail ?? ""
            return stored.isEmpty ? quotedDetail(store.currentBody(note.id)) : stored
        }()
        return RepoFields(title: title.isEmpty ? note.title : title, detail: detail,
                          language: item?.language ?? link?.language,
                          stars: item.map(\.stars) ?? link?.stars,
                          forks: item.map(\.forks) ?? link?.forks,
                          visibility: item?.visibility ?? link?.visibility)
    }

    private func quotedDetail(_ body: String) -> String {
        for line in body.split(separator: "\n") {
            let text = line.trimmingCharacters(in: .whitespaces)
            if text.hasPrefix("> ") { return String(text.dropFirst(2)) }
        }
        return ""
    }

    private func skillRows(_ items: [Note]) -> some View {
        List(selection: $selection) {
            ForEach(items) { n in
                let card = SkillCheck.card(id: n.id, title: n.title, body: store.currentBody(n.id), linkName: integrations.links[n.id]?.externalID)
                SkillRow(title: card.title, selected: selection.contains(n.id), mark: skillMark(card.icon), review: card.review, onOpen: { choose(n.id, in: items) }, onIcon: { icon in
                    store.flush(n.id)
                    store.replaceBody(n.id, with: SkillsSync.withIcon(store.currentBody(n.id), icon))
                })
                .menuRow(selected: selection.contains(n.id))
                .tag(n.id)
                .contextMenu { menu(n, ids: selection.contains(n.id) ? selection : [n.id]) }
            }
        }
        .listStyle(.plain)
        .onDeleteKey { discard(selection) }
        .dearSectionBackground(theme.backgroundColor, pane: .list)
    }

    private func skillMark(_ icon: String?) -> SkillsSync.Mark? {
        guard let icon else { return nil }
        if FolderIcons.byID[icon] != nil { return .icon(icon) }
        if icon.count <= 2 { return .glyph(icon) }
        return nil
    }

    private func choose(_ id: UUID, in items: [Note]) {
        #if os(iOS)
        if choosing {
            if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
            return
        }
        #else
        let flags = NSEvent.modifierFlags
        if flags.contains(.command) {
            if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
            return
        }
        if flags.contains(.shift), let anchor = selection.first, let from = items.firstIndex(where: { $0.id == anchor }), let to = items.firstIndex(where: { $0.id == id }) {
            selection = Set(items[min(from, to)...max(from, to)].map(\.id))
            return
        }
        #endif
        selection = [id]
    }

    private func deleteTitle(_ ids: Set<UUID>) -> String {
        let notes = ids.compactMap { store.note($0) }
        let permanent = !notes.isEmpty && notes.allSatisfy(\.isTrashed)
        if notes.count > 1 { return permanent ? "Delete \(notes.count)" : "Trash \(notes.count)" }
        return permanent ? "Delete" : "Trash"
    }

    private func discard(_ ids: Set<UUID>) {
        var all = ids
        for id in ids {
            guard let note = store.note(id), SkillFiles.isRootNote(note) else { continue }
            for file in SkillFiles.companions(of: note, body: store.currentBody(id), in: store.notes) { all.insert(file.id) }
        }
        store.deleteNotes(all)
        selection.subtract(ids)
    }

    @ViewBuilder private func menu(_ n: Note, ids: Set<UUID>) -> some View {
        let many = ids.count > 1
        let trashed = ids.allSatisfy { store.note($0)?.isTrashed == true }
        if trashed {
            Button(many ? "Restore \(ids.count) \(nouns.capitalized)" : "Restore") { for id in ids { store.restore(id) } }
            Button(many ? "Delete \(ids.count) Forever" : "Delete Forever", role: .destructive) { discard(ids) }
        } else {
            if !many {
                Button(store.pinned.contains(n.path) ? "Unpin" : "Pin") { store.togglePin(n.id) }
                Menu("Move to") {
                    Button("No Folder") { store.moveNote(n.id, toFolder: "") }
                    ForEach(store.folders.filter { $0 != Note.trashFolder }, id: \.self) { f in Button(f) { store.moveNote(n.id, toFolder: f) } }
                }
                if let c = integrations.repoIntegration(for: n.id) {
                    Button("Remove from \(c.displayName)") { integrations.removeFromIntegration(n.id) }
                }
                Divider()
            }
            Button(many ? "Move \(ids.count) to Trash" : "Move to Trash", role: .destructive) { discard(ids) }
        }
    }
}

#if os(iOS)
private struct IOSSelectionMode: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        if active { content.environment(\.editMode, .constant(.active)) }
        else { content }
    }
}
#endif

private struct ListIdentity: Hashable {
    let item: SidebarItem
    let search: String
    let generation: Int
    let empty: Bool
}

struct NoteRow: View {
    @Environment(\.dearTheme) var theme
    @Environment(\.dearChrome) private var chrome
    let note: Note
    let pinned: Bool
    var launch: IntegrationKind? = nil
    var selected = false
    var body: some View {
        let inverse = selected && chrome.inverseRows
        let muted = inverse ? theme.backgroundColor : theme.secondaryColor
        let icon = inverse ? theme.backgroundColor : chrome.flat ? theme.accentInk : theme.accentColor
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                if pinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(icon) }
                Text(note.title).font(.system(size: 16, weight: .bold)).lineLimit(1)
                if let launch { LaunchButton(noteID: note.id, kind: launch).foregroundStyle(icon) }
            }
            if !note.snippet.isEmpty { Text(note.snippet).font(.subheadline).foregroundStyle(muted).lineLimit(2) }
            HStack {
                Text(note.modified, format: .dateTime.month(.abbreviated).day().year())
                if !note.folder.isEmpty && !note.isTrashed { Text("· " + Gifts.displayName((note.folder as NSString).lastPathComponent)) }
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(muted)
        }
        .padding(.vertical, 3)
    }
}

struct NoteNameSheet: View {
    @Environment(\.dearTheme) private var theme
    let create: (String) -> Void
    let cancel: () -> Void
    @State private var draft = ""
    @State private var created = false
    @FocusState private var focused: Bool

    private func submit() {
        guard !created, !name.isEmpty else { return }
        created = true
        create(name)
    }

    private var name: String {
        draft.replacingOccurrences(of: "[\r\n]+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Name this note")
                .font(.system(size: 32, weight: .black))
                .tracking(-1)
                .textCase(.uppercase)
            Text("You can rename it later from the title at the top of the note.")
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(theme.secondaryColor)
            TextField("Note name", text: $draft)
                .font(.system(size: 16, weight: .medium, design: .monospaced))
                .designField(focus: $focused, native: .name)
                .onSubmit { submit() }
            HStack {
                Button("Cancel", action: cancel).designAlternative()
                Spacer()
                Button("Create note") { submit() }
                    .designPrimaryButton()
                    .disabled(name.isEmpty || created)
            }
        }
        .padding(24)
        #if os(macOS)
        .frame(minWidth: 420)
        #endif
        .background(theme.backgroundColor)
        .onAppear { focused = true }
    }
}

struct SkillNameSheet: View {
    @Environment(\.dearTheme) private var theme
    let taken: Set<String>
    let create: (String) -> Void
    let install: (String) async -> String?
    let cancel: () -> Void
    @State private var draft = ""
    @State private var url = ""
    @State private var error = ""
    @State private var installing = false
    @FocusState private var focused: Bool

    private var slug: String { SkillsSync.slug(draft) }
    private var duplicate: Bool { !slug.isEmpty && taken.contains(slug) }
    private var canCreate: Bool { !slug.isEmpty && !duplicate }
    private var canInstall: Bool { !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !installing }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add a skill")
                .font(.system(size: 32, weight: .black))
                .tracking(-1)
                .textCase(.uppercase)
            Text("Paste a skill URL to install it, or name a new skill to start from the template.")
                .font(.system(size: 13, weight: .medium, design: .monospaced))
                .foregroundStyle(theme.secondaryColor)
            TextField("Skill URL", text: $url)
                .font(.system(size: 16, weight: .medium, design: .monospaced))
                .designField(focus: $focused, native: .name)
                .onSubmit { if canInstall { Task { await runInstall() } } }
            Text("GitHub, GitLab, or a SKILL.md address.")
                .font(.callout.monospaced()).foregroundStyle(theme.secondaryColor)
            TextField("Skill name", text: $draft)
                .font(.system(size: 16, weight: .medium, design: .monospaced))
                .designField(native: .name)
            Text("~/.agents/skills/\(slug.isEmpty ? "…" : slug)/SKILL.md")
                .font(.callout.monospaced()).foregroundStyle(theme.secondaryColor)
                .lineLimit(2)
            if duplicate { Text("A skill with this name already exists.").font(.callout).foregroundStyle(.red) }
            if !error.isEmpty { Text(error).font(.callout).foregroundStyle(.red) }
            HStack {
                Button("Cancel", action: cancel).designAlternative()
                Spacer()
                Button("Install") { Task { await runInstall() } }
                    .designAlternative()
                    .disabled(!canInstall)
                Button("Create skill") { create(slug) }
                    .designPrimaryButton()
                    .disabled(!canCreate)
            }
        }
        .padding(24)
        #if os(macOS)
        .frame(minWidth: 420)
        #endif
        .background(theme.backgroundColor)
        .onAppear { focused = true }
    }

    private func runInstall() async {
        installing = true
        error = ""
        if let message = await install(url) { error = message }
        installing = false
    }
}

struct SkillRow: View {
    @Environment(\.dearTheme) private var theme
    let title: String
    let selected: Bool
    let mark: SkillsSync.Mark?
    var review = 0
    let onOpen: () -> Void
    let onIcon: (String) -> Void
    @State private var choosingIcon = false

    private var currentID: String {
        if case .icon(let id) = mark { return id }
        return SkillsSync.defaultIcon
    }

    var body: some View {
        HStack(spacing: 8) {
            Button { choosingIcon = true } label: {
                Group {
                    if case .glyph(let glyph) = mark {
                        Text(glyph).font(.system(size: 15))
                    } else {
                        FolderIconView(iconID: currentID, size: 16, lineWidth: 1.6)
                    }
                }
                .frame(width: 22, height: 22)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose icon")
            .popover(isPresented: $choosingIcon, arrowEdge: .bottom) {
                SkillIconPicker(theme: theme, currentID: { if case .glyph = mark { return "" }; return currentID }()) { id in
                    onIcon(id)
                    choosingIcon = false
                }
                .presentationCompactAdaptation(.popover)
            }
            Text(title).lineLimit(1)
            Spacer(minLength: 8)
            if review > 0 { SkillReviewBadge(count: review) }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded { onOpen() })
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityAction { onOpen() }
    }
}

struct SkillTile: View {
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    let title: String
    let selected: Bool
    let mark: SkillsSync.Mark?
    var review = 0
    let onOpen: () -> Void
    let onIcon: (String) -> Void
    @State private var choosingIcon = false

    private var currentID: String {
        if case .icon(let id) = mark { return id }
        return SkillsSync.defaultIcon
    }

    private var swatch: (ink: Color, plate: Color) {
        let index = title.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % skillSwatches.count }
        let pair = skillSwatches[index]
        return (Color(hex: pair.ink), Color(hex: pair.plate))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { choosingIcon = true } label: {
                Group {
                    if case .glyph(let glyph) = mark {
                        Text(glyph).font(.system(size: 17))
                    } else {
                        FolderIconView(iconID: currentID, size: 19, lineWidth: 1.6)
                    }
                }
                .foregroundStyle(swatch.ink)
                .frame(width: 28, height: 28)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(swatch.plate)
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Choose icon")
            .popover(isPresented: $choosingIcon, arrowEdge: .bottom) {
                SkillIconPicker(theme: theme, currentID: { if case .glyph = mark { return "" }; return currentID }()) { id in
                    onIcon(id)
                    choosingIcon = false
                }
                .presentationCompactAdaptation(.popover)
            }
            Spacer(minLength: 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(theme.textColor).lineLimit(2).minimumScaleFactor(0.65).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(7)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .aspectRatio(1.5, contentMode: .fit)
        .background {
            // Shadow the plate only. A shadow on the whole tile stamps a second copy of the title.
            if chrome.flat {
                Color.clear.designTile(selected: selected)
            } else {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(theme.backgroundColor)
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.textColor.opacity(selected ? 0.28 : 0.1), lineWidth: 1))
                    .shadow(color: .black.opacity(0.08), radius: selected ? 10 : 6, y: 3)
            }
        }
        .overlay(alignment: .topTrailing) {
            if review > 0 { SkillReviewBadge(count: review).padding(7).allowsHitTesting(false) }
        }
        .contentShape(Rectangle())
        // A tap selects at once. Scroll views otherwise wait to see whether the press is a scroll.
        .simultaneousGesture(TapGesture().onEnded { onOpen() })
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityAction { onOpen() }
    }
}

/// Amber on near-black so the badge reads the same in light and dark themes.
struct SkillReviewBadge: View {
    static let fill = Color(hex: "F5B400")
    static let ink = Color(hex: "1A1A1A")
    let count: Int

    var body: some View {
        HStack(spacing: 2) {
            Text("!").font(.system(size: 10, weight: .black, design: .monospaced))
            Text("\(count)").font(.system(size: 10, weight: .heavy, design: .monospaced))
        }
        .foregroundStyle(Self.ink)
        .padding(.horizontal, 5)
        .padding(.vertical, 1)
        .background(Capsule().fill(Self.fill).overlay(Capsule().strokeBorder(Self.ink, lineWidth: 1)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(SkillCheck.linesToReview(count))
        .help(SkillCheck.linesToReview(count))
    }
}

/// Lines in SKILL.md that match `shared/skill-checks.json`. It only lists them; the skill is never blocked or changed.
struct SkillReviewPanel: View {
    @Environment(\.dearTheme) private var theme
    let lines: [SkillCheck.ReviewLine]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                if !lines.isEmpty {
                    Text("!")
                        .font(.system(size: 10, weight: .black, design: .monospaced))
                        .foregroundStyle(SkillReviewBadge.ink)
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(SkillReviewBadge.fill).overlay(Circle().strokeBorder(SkillReviewBadge.ink, lineWidth: 1)))
                        .accessibilityHidden(true)
                }
                Text(lines.isEmpty ? "No lines to review" : SkillCheck.linesToReview(lines.count))
                    .font(.system(size: 12, weight: .heavy, design: .monospaced))
                    .textCase(.uppercase)
                    .foregroundStyle(theme.textColor)
            }
            if lines.count > 4 {
                ScrollView { rows }.frame(height: 190)
            } else if !lines.isEmpty {
                rows
            }
            Text("Dear checks only SKILL.md, on this device. Other files in the skill folder are not checked.")
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(theme.secondaryColor)
                .fixedSize(horizontal: false, vertical: true)
        }
        .noteMargin()
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .overlay(alignment: .bottom) { Rectangle().fill(theme.textColor.opacity(0.15)).frame(height: 1) }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(lines) { row in
                HStack(alignment: .top, spacing: 10) {
                    Text("Line \(row.line)")
                        .font(.system(size: 11, weight: .heavy, design: .monospaced))
                        .foregroundStyle(theme.textColor)
                        .frame(minWidth: 56, alignment: .leading)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.reasons.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(theme.secondaryColor)
                        Text(row.text.count > 240 ? String(row.text.prefix(240)) + "…" : row.text)
                            .font(.callout.monospaced())
                            .foregroundStyle(theme.textColor)
                            .lineLimit(2)
                            .textSelection(.enabled)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Icon-only skill picker. A system menu can only show the icon's name, and it paints the glyph in the label color, which is white on a white row.
private struct SkillIconPicker: View {
    let theme: Theme
    let currentID: String
    let choose: (String) -> Void

    var body: some View {
        let plate = theme.backgroundColor
        let ink = plate.contrastingInk
        ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(36), spacing: 4), count: 6), spacing: 4) {
                ForEach(FolderIcons.all) { spec in
                    let selected = spec.id == currentID
                    Button { choose(spec.id) } label: {
                        FolderIconView(iconID: spec.id, size: 18, lineWidth: 1.75)
                            .foregroundStyle(ink)
                            .frame(width: 34, height: 34)
                            .background(selected ? theme.accentColor.opacity(0.22) : Color.clear)
                            .overlay(Rectangle().stroke(selected ? ink : Color.clear, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(spec.label)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(10)
        }
        .frame(width: 248, height: 280)
        .background(plate)
        .presentationBackground(plate)
        .colorScheme(theme.isDark ? .dark : .light)
    }
}

private let skillSwatches: [(ink: String, plate: String)] = [
    ("C81D25", "FFE4E6"),
    ("1D4ED8", "DBEAFE"),
    ("15803D", "DCFCE7"),
    ("C2410C", "FFEDD5"),
    ("7E22CE", "F3E8FF"),
    ("0F766E", "CCFBF1"),
    ("BE185D", "FCE7F3"),
    ("A16207", "FEF3C7"),
]

// MARK: Editor pane

/// Word and character counts, recomputed off the main thread after typing pauses.
/// Only the footer reads it, so a keystroke never re-renders the editor pane.
@MainActor @Observable
final class TextStats {
    private(set) var words = 0
    private(set) var characters = 0
    @ObservationIgnored private var task: Task<Void, Never>?

    func update(_ text: String, delay: Duration = .milliseconds(250)) {
        task?.cancel()
        task = Task { [weak self] in
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            let (w, c) = await Task.detached(priority: .utility) { TextStats.count(text) }.value
            guard !Task.isCancelled, let self else { return }
            if w != self.words { self.words = w }
            if c != self.characters { self.characters = c }
        }
    }

    /// One pass over UTF-8 bytes: words are runs of non-whitespace.
    nonisolated static func count(_ text: String) -> (Int, Int) {
        var words = 0, inWord = false
        var t = text
        t.withUTF8 { buf in
            for b in buf {
                let space = b == 0x20 || b == 0x0A || b == 0x09 || b == 0x0D
                if !space && !inWord { words += 1 }
                inWord = !space
            }
        }
        return (words, text.count)
    }
}

struct EditorPane: View {
    @Environment(NoteStore.self) private var store
    @Environment(IntegrationStore.self) private var integrations
    @Environment(AppSettings.self) private var settings
    @Environment(\.dearTheme) private var theme
    @Environment(\.openNote) private var openNote
    @Environment(\.openURL) private var openURL
    let noteID: UUID
    @State private var stats = TextStats()
    @State private var controller = EditorController()
    @State private var showHistory = false
    @State private var attachError: String?
    @State private var sentMessage: String?
    @State private var copied = false
    @State private var publishing = false
    @State private var publishAlert: PublishAlert?
    @State private var welcomeSource = false
    @State private var titleDraft = ""
    @FocusState private var titleFocused: Bool
    #if os(macOS)
    /// A new key so a stored showPreview=false from earlier builds does not keep the source view.
    @AppStorage("renderMarkdown") private var renderMarkdown = true
    #else
    /// Typing stays in the Markdown editor on iPhone; the rendered page is a read-only view of the same note.
    @AppStorage("renderMarkdownPhone") private var renderOnPhone = false
    #endif

    var body: some View {
        let style = EditorStyle(theme: theme, fontName: settings.fontName, fontSize: settings.fontSize, lineSpacing: settings.lineSpacing)
        let id = noteID
        VStack(spacing: 0) {
            #if os(macOS)
            macEditorBar
            #endif
            if showsTitleField { titleField }
            if isSkillDocument {
                let card = SkillCheck.card(id: id, title: store.note(id)?.title ?? "", body: store.currentBody(id), linkName: integrations.links[id]?.externalID)
                SkillReviewPanel(lines: card.lines)
            }
            #if os(macOS)
            editor(style: style)
                .overlay(alignment: .topLeading) {
                    if !isSkillDocument && !showRendered && controller.wikiQuery != nil && !controller.wikiSuggestions.isEmpty {
                        GeometryReader { geo in
                            let r = controller.caretRect
                            WikiSuggestionList(controller: controller)
                                .offset(x: max(8, min(r.minX, geo.size.width - 288)),
                                        y: r.maxY + 220 < geo.size.height ? r.maxY + 4 : max(8, r.minY - 220))
                        }
                    }
                }
            #else
            editor(style: style)
            #endif
        }
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                #if os(iOS)
                // Sits above the keyboard while typing; the navigation bar is too narrow for these.
                if !showRendered && !isSkillDocument {
                    ScrollView(.horizontal, showsIndicators: false) {
                        if controller.wikiQuery != nil && !controller.wikiSuggestions.isEmpty {
                            HStack(spacing: 8) {
                                ForEach(controller.wikiSuggestions, id: \.self) { title in
                                    Button(title) { controller.completeWiki(title) }
                                        .buttonStyle(.bordered).lineLimit(1)
                                }
                            }
                            .noteMargin().padding(.vertical, 6)
                        } else {
                            HStack(spacing: 18) { FormatButtons(perform: controller.perform) }
                                .labelStyle(.iconOnly).noteMargin().padding(.vertical, 8)
                        }
                    }
                    .dearSectionBackground(theme.sidebarColor, pane: .editor)
                }
                #endif
                if !isSkillDocument { SemanticNotePanel(noteID: noteID) }
                BacklinksBar(noteID: noteID)
                AttachmentBar(noteID: noteID)
                EditorFooter(noteID: noteID, stats: stats)
            }
        }
        #if os(iOS)
        .toolbar {
            if let kind = integrations.launchKind(for: noteID) {
                ToolbarItem {
                    Button { integrations.launch(noteID) } label: { Label(kind.launchHelp, systemImage: "arrow.up.forward.app") }
                        .help(kind.launchHelp)
                }
            }
            if !isSkillDocument && !store.isWelcome(noteID) {
                ToolbarItem {
                    Button { renderOnPhone.toggle() } label: {
                        Label(renderOnPhone ? "Show Markdown" : "Render Markdown",
                              systemImage: renderOnPhone ? "chevron.left.forwardslash.chevron.right" : "eye")
                    }
                    .help(renderOnPhone ? "Show Markdown" : "Render Markdown")
                }
            }
            ToolbarItem {
                Button { copyNote() } label: { Label(copied ? "Copied" : "Copy", systemImage: "doc.on.doc") }
                    .help("Copy \(documentNoun)")
            }
            ToolbarItem {
                Menu { shareMenu } label: { Label("Share", systemImage: "square.and.arrow.up") }
                    .help("Share or export \(documentNoun)")
            }
            ToolbarItem {
                TypingCaret(active: controller.typing)
            }
            ToolbarItem {
                Button { store.togglePin(noteID) } label: {
                    Image(systemName: isPinned ? "pin.fill" : "pin")
                }
            }
            ToolbarItem {
                Button { store.flush(noteID); showHistory = true } label: { Label("Version History", systemImage: "clock.arrow.circlepath") }
                    .help("Version History")
            }
            ToolbarItem {
                let permanent = store.note(noteID)?.isTrashed == true
                Button(role: .destructive) {
                    if permanent { store.deleteForever(noteID) } else { store.trash(noteID) }
                } label: { Image(systemName: "trash") }
                .accessibilityLabel(permanent ? "Delete Forever" : "Move to Trash")
                .help(permanent ? "Delete Forever" : "Move to Trash")
            }
        }
        #endif
        .overlay(alignment: .bottom) {
            if let sentMessage {
                Text(sentMessage)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.backgroundColor)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(theme.textColor, in: Capsule())
                    .padding(.bottom, 72)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .onAppear {
            stats.update(store.currentBody(id), delay: .zero)
            store.markOpened(id)
            store.editorNoteID = id
            let notes = store
            controller.selectionTargets = { Kanban.targets(store: notes) }
            controller.sendSelection = { text, target in
                guard let current = notes.editorNoteID, let note = notes.note(current) else { return }
                let count = Kanban.send(text, from: note.title, to: target, store: notes)
                showSent(count == 0 ? "Nothing to send" : "\(count) \(count == 1 ? "card" : "cards") sent to \(target.label)")
            }
        }
        .onChange(of: noteID) { previous, next in
            store.snapshot(previous)
            stats.update(store.currentBody(next), delay: .zero)
            store.markOpened(next)
            store.editorNoteID = next
            controller.setWiki(nil, suggestions: [])
            welcomeSource = false
            copied = false
            showHistory = false
            attachError = nil
        }
        #if os(macOS)
        .onChange(of: renderMarkdown) { _, rendered in
            if rendered { controller.setWiki(nil, suggestions: []) }
        }
        #endif
        .onChange(of: store.externalRevision[id] ?? 0) { _, _ in stats.update(store.currentBody(id), delay: .zero) }
        .onDisappear {
            store.snapshot(id)
            if store.editorNoteID == id { store.editorNoteID = nil }
        }
        .sheet(isPresented: $showHistory) {
            ThemedRoot { VersionHistoryView(noteID: noteID) }.environment(store).environment(settings)
        }
        .alert("Couldn't Attach", isPresented: Binding(get: { attachError != nil }, set: { if !$0 { attachError = nil } })) {
            Button("OK") { attachError = nil }
        } message: {
            Text(attachError ?? "")
        }
        .alert(publishAlert?.title ?? "", isPresented: Binding(get: { publishAlert != nil }, set: { if !$0 { publishAlert = nil } }), presenting: publishAlert) { alert in
            if let url = alert.editURL { Button("Edit in WordPress") { openURL(url) } }
            Button("OK", role: .cancel) {}
        } message: { alert in
            Text(alert.message)
        }
    }

    struct PublishAlert {
        var title: String
        var message: String
        var editURL: URL?
    }

    /// Publishes this note to one WordPress site. Images are left out until media upload lands, and the alert says so.
    private func publishToWordPress(_ site: IntegrationConfig) {
        guard !publishing else { return }
        publishing = true
        let id = noteID
        Task { @MainActor in
            defer { publishing = false }
            do {
                let outcome = try await WordPress.publish(noteID: id, config: site, notes: store, integrations: integrations)
                let saved = outcome.created ? "Draft saved to WordPress" : "WordPress post updated"
                if outcome.skippedImages > 0 {
                    let images = outcome.skippedImages == 1 ? "1 image was" : "\(outcome.skippedImages) images were"
                    publishAlert = PublishAlert(title: "\(saved) Without Images",
                                                message: "\(images) left out. Uploading images to WordPress comes in a later update; add them in WordPress for now.",
                                                editURL: outcome.editURL)
                } else {
                    showSent(saved)
                }
            } catch {
                publishAlert = PublishAlert(title: "Couldn't Publish to WordPress", message: error.localizedDescription, editURL: nil)
            }
        }
    }

    private var showsTitleField: Bool {
        guard store.note(noteID) != nil else { return false }
        if isSkillDocument || integrations.links[noteID] != nil { return false }
        return true
    }

    private var editableTitle: String {
        let title = store.note(noteID)?.title ?? ""
        return title == "Untitled" ? "" : title
    }

    private var titleField: some View {
        TextField("Note title", text: $titleDraft)
            .textFieldStyle(.plain)
            .font(.system(size: 28, weight: .bold))
            .foregroundStyle(theme.textColor)
            .focused($titleFocused)
            .onSubmit { commitTitle() }
            .noteMargin()
            .padding(.top, 14)
            .padding(.bottom, 2)
            .onAppear { titleDraft = editableTitle }
            .onChange(of: noteID) { _, _ in titleDraft = editableTitle }
            .onChange(of: store.note(noteID)?.title) { _, _ in if !titleFocused { titleDraft = editableTitle } }
            .onChange(of: titleFocused) { _, focused in if !focused { commitTitle() } }
    }

    private func commitTitle() {
        let name = titleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { titleDraft = editableTitle; return }
        store.rename(noteID, to: name)
    }

    #if os(macOS)
    private var macEditorBar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(store.note(noteID)?.path ?? "")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .lineLimit(1)
                    .foregroundStyle(theme.secondaryColor)
                Spacer(minLength: 8)
                TypingCaret(active: controller.typing)
                if let kind = integrations.launchKind(for: noteID) {
                    Button(kind.launchHelp) { integrations.launch(noteID) }
                        .buttonStyle(.borderless)
                }
                Button(copied ? "Copied" : "Copy") { copyNote() }
                    .buttonStyle(.borderless)
                    .help("Copy \(documentNoun)")
                Menu("Share") { shareMenu }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Share or export \(documentNoun)")
                Button { store.togglePin(noteID) } label: {
                    Image(systemName: isPinned ? "pin.fill" : "pin")
                }
                .buttonStyle(.borderless)
                .help(isPinned ? "Unpin" : "Pin")
                Button { store.flush(noteID); showHistory = true } label: {
                    Image(systemName: "clock.arrow.circlepath")
                }
                .buttonStyle(.borderless)
                .help("Version History")
                if !isSkillDocument {
                    Button(renderMarkdown ? "Show Markdown" : "Render Markdown") { renderMarkdown.toggle() }
                        .buttonStyle(.borderless)
                        .help(renderMarkdown ? "Show Markdown (Shift-Command-P)" : "Render Markdown (Shift-Command-P)")
                }
                let permanent = store.note(noteID)?.isTrashed == true
                Button(permanent ? "Delete" : "Trash", role: .destructive) {
                    if permanent { store.deleteForever(noteID) } else { store.trash(noteID) }
                }
                .buttonStyle(.borderless)
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            if !showingWelcomeGuide && !isSkillDocument {
                HStack(spacing: 10) { FormatButtons(perform: controller.perform) }
                    .labelStyle(.iconOnly)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .dearSectionBackground(theme.backgroundColor, pane: .editor)
                    .overlay(alignment: .bottom) { Rectangle().fill(theme.textColor.opacity(0.35)).frame(height: 1) }
            }
        }
    }
    #endif

    @ViewBuilder private func editor(style: EditorStyle) -> some View {
        if showingWelcomeGuide {
            WelcomeGuide(markdown: store.currentBody(noteID), onShowSource: {
                #if os(iOS)
                welcomeSource = true
                #else
                renderMarkdown = false
                #endif
            })
        } else {
            #if os(macOS)
            if showRendered {
                let files = Dictionary((store.attachments[noteID] ?? []).map { ($0.name.lowercased(), $0.url) }, uniquingKeysWith: { a, _ in a })
                RenderedMarkdownEditor(noteID: noteID, text: store.currentBody(noteID), revision: store.externalRevision[noteID] ?? 0,
                                       style: style, controller: controller, files: files, onOpenLink: follow, onAttach: attach, onChange: changed)
            } else {
                sourceEditor(style: style)
            }
            #else
            if showRendered {
                let files = Dictionary((store.attachments[noteID] ?? []).map { ($0.name.lowercased(), $0.url) }, uniquingKeysWith: { a, _ in a })
                RenderedNoteView(text: store.currentBody(noteID), style: style, files: files, onOpenLink: follow)
            } else {
                VStack(spacing: 0) {
                    if store.isWelcome(noteID) {
                        Button("View guide") { welcomeSource = false }
                            .font(.system(size: 12, weight: .bold, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .noteMargin()
                            .padding(.vertical, 8)
                    }
                    sourceEditor(style: style)
                }
            }
            #endif
        }
    }

    private func sourceEditor(style: EditorStyle) -> some View {
        let id = noteID
        let full = store.currentBody(id)
        let hidesHeading = showsTitleField
        let images = Dictionary((store.attachments[id] ?? []).filter(\.isImage).map { ($0.name.lowercased(), $0.url) }, uniquingKeysWith: { a, _ in a })
        return MarkdownEditor(noteID: id, text: hidesHeading ? FrontMatter.sourceText(full) : full, revision: store.externalRevision[id] ?? 0, style: style, controller: controller,
                              onOpenLink: follow, titleCompletions: isSkillDocument ? nil : { q in store.titleMatches(q, limit: 12).filter { $0.id != id }.map(\.title) },
                              images: isSkillDocument ? [:] : images, onAttach: attach, plain: isSkillDocument, onChange: { edited in
                                  changed(hidesHeading ? FrontMatter.fromSourceText(full, edited) : edited)
                              })
    }

    private func showSent(_ message: String) {
        withAnimation { sentMessage = message }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation { if sentMessage == message { sentMessage = nil } }
        }
    }

    private func changed(_ text: String) {
        controller.noteTyping()
        store.update(noteID, body: text)
        stats.update(text)
    }

    private var isSkillDocument: Bool {
        guard let folder = store.note(noteID)?.folder, !folder.isEmpty else { return false }
        return SkillsSync.isSkillTree(folder) || integrations.configs.contains { $0.kind == .skills && (folder == $0.folder || folder.hasPrefix($0.folder + "/")) }
    }

    /// Notes follow the render preference. A skill is always the Markdown source.
    private var showRendered: Bool {
        #if os(macOS)
        renderMarkdown && !isSkillDocument
        #else
        renderOnPhone && !isSkillDocument && !store.isWelcome(noteID)
        #endif
    }

    /// The welcome note shows the page for this device. Show Markdown edits the whole file.
    private var showingWelcomeGuide: Bool {
        guard store.isWelcome(noteID) else { return false }
        #if os(macOS)
        return showRendered
        #else
        return !welcomeSource
        #endif
    }

    private var documentNoun: String { isSkillDocument ? "Skill" : "Note" }

    private func copyNote() {
        let text = store.currentBody(noteID)
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #else
        UIPasteboard.general.string = text
        #endif
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            copied = false
        }
    }

    private func shareNote() {
        let note = store.note(noteID)
        NoteShare.present(title: note?.title ?? "Note", body: store.currentBody(noteID), noteID: noteID)
    }

    /// One-time link first, then the note as a file to send, then (Mac) to save.
    @ViewBuilder private var shareMenu: some View {
        Button("Share Link and Markdown…") { shareNote() }
        Divider()
        ForEach(NoteExport.Format.allCases) { format in
            Button("Send as \(format.title)…") { NoteExporter.export(format, to: .share, noteID: noteID, store: store) }
        }
        #if os(macOS)
        Divider()
        ForEach(NoteExport.Format.allCases) { format in
            Button("Export as \(format.title)…") { NoteExporter.export(format, to: .save, noteID: noteID, store: store) }
        }
        let sites = integrations.configs.filter { $0.kind == .wordpress }
        if !sites.isEmpty {
            Divider()
            ForEach(sites) { site in
                let target = sites.count == 1 ? "WordPress" : site.name
                let linked = integrations.post(noteID, site: site.id) != nil
                Button(linked ? "Update on \(target)" : "Publish to \(target) (draft)") { publishToWordPress(site) }
                    .disabled(publishing)
            }
        }
        #endif
    }

    /// Copies pasted or dropped files into the note's attachments and puts markdown for them at the caret.
    private func attach(_ sources: [AttachmentSource]) {
        let id = noteID
        Task { @MainActor in
            var parts: [String] = []
            var y = 36
            for s in sources {
                guard let a = await store.addAttachment(to: id, s) else { continue }
                var line = NoteStore.markdown(for: a)
                if a.isImage, line.hasSuffix(")") {
                    line = String(line.dropLast()) + " \"320 36 \(y)\")"
                    y += 36
                }
                parts.append(line)
            }
            controller.insertAttachments(parts)
            if parts.count < sources.count {
                let limit = ByteCountFormatter.string(fromByteCount: Int64(NoteStore.attachmentLimit), countStyle: .file)
                attachError = "Files must be under \(limit), and readable by Dear."
            }
        }
    }

    private var isPinned: Bool { store.note(noteID).map(store.isPinned) ?? false }

    /// A click on a link: web links open in the browser; `[[Title]]` opens that note, creating it if needed.
    private func follow(_ target: LinkTarget) {
        switch target {
        case .url(let u):
            openURL(u)
        case .wiki(let title):
            if let id = store.resolve(title) { openNote(id); return }
            let folder = store.note(noteID).map { $0.isTrashed ? "" : $0.folder } ?? ""
            if let id = store.createNamed(in: folder, body: "# \(title)\n\n") { openNote(id) }
        case .file(let path):
            if let a = store.attachment(for: noteID, path: path) { openURL(a.url) }
        }
    }
}

/// Mac: note titles matching what's typed after `[[`, under the caret. Arrows choose, Return or Tab inserts, Esc hides.
struct WikiSuggestionList: View {
    @Environment(\.dearTheme) private var theme
    let controller: EditorController

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(controller.wikiSuggestions.prefix(8).enumerated()), id: \.offset) { i, title in
                Button { controller.completeWiki(title) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "doc.text").font(.caption).foregroundStyle(theme.secondaryColor)
                        Text(title).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(i == controller.wikiSelected ? theme.accentColor.opacity(0.22) : Color.clear)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
        .frame(width: 280, alignment: .leading)
        .background(theme.backgroundColor)
        .overlay(Rectangle().stroke(theme.textColor, lineWidth: 1))
    }
}

/// Duplicate hint and Related notes under the editor when on-device semantic search is enabled.
struct SemanticNotePanel: View {
    @Environment(NoteStore.self) private var store
    @Environment(SemanticSearchStore.self) private var semantic
    @Environment(\.dearTheme) private var theme
    @Environment(\.openNote) private var openNote
    let noteID: UUID
    @State private var expanded = true
    /// What the last look found, and the note it was for, so another note's matches never show here.
    @State private var found = SemanticSearchStore.Nearby()
    @State private var foundFor: UUID?

    var body: some View {
        let shown = semantic.isEnabled && foundFor == noteID
        let dups = shown ? notes(found.duplicates) : []
        let related = shown ? notes(found.related).map(\.note) : []
        // The outer stack is always there, so the look below runs even while there is nothing to show.
        VStack(spacing: 0) {
            if !dups.isEmpty || !related.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    if !dups.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "doc.on.doc").font(.caption2).foregroundStyle(theme.accentColor)
                            Text("Possible duplicate:").font(.caption.weight(.semibold)).foregroundStyle(theme.accentColor)
                            ForEach(dups, id: \.note.id) { item in
                                Button("\(item.note.title) (\(Int((item.score * 100).rounded()))%)") { openNote(item.note.id) }
                                    .buttonStyle(.bordered).controlSize(.mini)
                            }
                        }
                    }
                    if !related.isEmpty {
                        Button { withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() } } label: {
                            Label("\(related.count) related \(related.count == 1 ? "note" : "notes")", systemImage: expanded ? "chevron.down" : "chevron.right")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .textCase(.uppercase)
                                .tracking(0.8)
                                .foregroundStyle(theme.accentColor)
                        }
                        .buttonStyle(.plain)
                        if expanded {
                            ForEach(related) { n in
                                Button { openNote(n.id) } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "sparkles").font(.caption2)
                                        Text(n.title).lineLimit(1)
                                        if !n.folder.isEmpty { Text(n.folder).font(.caption).foregroundStyle(theme.secondaryColor) }
                                    }
                                    .font(.caption)
                                    .foregroundStyle(theme.textColor)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .noteMargin()
                .padding(.vertical, 8)
                .dearSectionBackground(theme.sidebarColor, pane: .editor, base: 0.6)
            }
        }
        .task(id: "\(noteID)-\(semantic.isEnabled)-\(semantic.version)-\(store.listGeneration)") { await look() }
    }

    /// Compares this note with the library in the background. Doing it while drawing held up every note that opened.
    private func look() async {
        guard semantic.isEnabled else { return }
        let id = noteID
        let inputs = store.notes.map { SemanticNoteInput(id: $0.id.uuidString, path: $0.path, title: $0.title, body: $0.body) }
        let nearby = await semantic.nearby(id.uuidString, notes: inputs)
        guard !Task.isCancelled else { return }
        found = nearby
        foundFor = id
    }

    /// Matches that are still in the library and outside the Trash.
    private func notes(_ matches: [SemanticMatch]) -> [(note: Note, score: Float)] {
        matches.compactMap { match in
            guard let id = UUID(uuidString: match.id), let note = store.note(id), !note.isTrashed else { return nil }
            return (note, match.score)
        }
    }
}

/// "N backlinks" under the editor, listing the notes that link here.
struct BacklinksBar: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    @Environment(\.openNote) private var openNote
    let noteID: UUID
    @State private var expanded = false

    var body: some View {
        let notes = store.linking(to: noteID)
        if !notes.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Button { withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() } } label: {
                    Label("\(notes.count) \(notes.count == 1 ? "backlink" : "backlinks")", systemImage: expanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .textCase(.uppercase)
                        .tracking(0.8)
                        .foregroundStyle(theme.accentColor)
                }
                .buttonStyle(.plain)
                if expanded {
                    ForEach(notes.prefix(30)) { n in
                        Button { openNote(n.id) } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.uturn.backward").font(.caption2)
                                Text(n.title).lineLimit(1)
                                if !n.folder.isEmpty { Text(Gifts.displayPath(n.folder)).font(.caption).foregroundStyle(theme.secondaryColor) }
                            }
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(theme.accentColor)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .noteMargin().padding(.vertical, 6)
            .dearSectionBackground(theme.backgroundColor, pane: .editor)
        }
    }
}

/// Markdown formatting controls: heading, bold, italic, code, quote, checklist, table.
struct FormatButtons: View {
    let perform: (MarkdownAction) -> Void

    var body: some View {
        Menu {
            Button("Heading 1") { perform(.heading(1)) }
            Button("Heading 2") { perform(.heading(2)) }
            Button("Heading 3") { perform(.heading(3)) }
            Divider()
            Button("Body Text") { perform(.heading(0)) }
        } label: { Label("Heading", systemImage: "textformat.size") }
        .menuIndicator(.hidden)
        .help("Heading")
        Button { perform(.bold) } label: { Label("Bold", systemImage: "bold") }
            .help("Bold (⌘B)").keyboardShortcut("b", modifiers: .command)
        Button { perform(.italic) } label: { Label("Italic", systemImage: "italic") }
            .help("Italic (⌘I)").keyboardShortcut("i", modifiers: .command)
        Button { perform(.code) } label: { Label("Code", systemImage: "chevron.left.forwardslash.chevron.right") }
            .help("Code: inline, or a code block for multiple lines")
        Button { perform(.quote) } label: { Label("Quote", systemImage: "text.quote") }
            .help("Quote")
        Button { perform(.checklist) } label: { Label("Checklist", systemImage: "checklist") }
            .help("Checklist")
        Button { perform(.table) } label: { Label("Table", systemImage: "tablecells") }
            .help("Insert table")
    }
}

struct EditorFooter: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    let noteID: UUID
    let stats: TextStats

    var body: some View {
        HStack {
            Text("\(stats.words) words · \(stats.characters) characters")
            Spacer()
            if let n = store.note(noteID), !n.tags.isEmpty { Text(n.tags.map { "#" + $0 }.joined(separator: " ")) }
        }
        .font(.system(size: 11, weight: .medium, design: .monospaced))
        .textCase(.uppercase)
        .tracking(0.8)
        .foregroundStyle(theme.secondaryColor)
        .noteMargin().padding(.vertical, 6)
        .dearSectionBackground(theme.backgroundColor, pane: .editor)
        .overlay(alignment: .top) { Rectangle().fill(theme.textColor.opacity(0.35)).frame(height: 1) }
    }
}

// MARK: Attachments

struct AttachmentBar: View {
    @Environment(NoteStore.self) private var store
    @Environment(\.dearTheme) private var theme
    let noteID: UUID
    @State private var preview: URL?

    var body: some View {
        let list = store.attachments[noteID] ?? []
        if !list.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(list) { a in
                        Button { open(a) } label: { chip(a) }.buttonStyle(.plain).help(a.name)
                    }
                }.noteMargin().padding(.vertical, 8)
            }
            .dearSectionBackground(theme.sidebarColor, pane: .editor)
            #if os(iOS)
            .quickLookPreview($preview)
            #endif
        }
    }

    @ViewBuilder private func chip(_ a: NoteAttachment) -> some View {
        if a.isImage {
            Thumbnail(url: a.url).frame(width: 64, height: 64).clipShape(Rectangle()).overlay(Rectangle().stroke(theme.textColor.opacity(0.4), lineWidth: 1))
        } else {
            VStack(spacing: 4) {
                Image(systemName: "doc").font(.title2)
                Text(a.name).font(.caption2).lineLimit(1)
            }
            .foregroundStyle(theme.textColor).frame(width: 80, height: 64)
            .background(theme.backgroundColor)
            .overlay(Rectangle().stroke(theme.textColor.opacity(0.4), lineWidth: 1))
        }
    }

    private func open(_ a: NoteAttachment) {
        #if os(macOS)
        NSWorkspace.shared.open(a.url)
        #else
        preview = a.url
        #endif
    }
}

struct Thumbnail: View {
    let url: URL
    @State private var image: CGImage?
    var body: some View {
        Group {
            if let image { Image(decorative: image, scale: 2).resizable().scaledToFill() }
            else { Color.gray.opacity(0.15) }
        }
        .task(id: url) {
            image = await Task.detached(priority: .utility) { () -> CGImage? in
                guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                             kCGImageSourceThumbnailMaxPixelSize: 160]
                return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
            }.value
        }
    }
}

#if os(macOS)
/// Widths shared with the web pane handles. They stay on this Mac.
private enum PaneWidths {
    static let sidebarMin = 168.0
    static let listMin = 220.0
    static let editorMin = 320.0
    static let sidebarDefault = 228.0
    static let listDefault = 296.0

    static func storedSidebar() -> Double { read("sidebarPaneWidth", sidebarDefault) }
    static func storedList() -> Double { read("listPaneWidth", listDefault) }

    static func clamp(_ value: Double, min lower: Double, max upper: Double) -> Double {
        min(max(value, lower), max(lower, upper))
    }

    /// Room left after the other column, the gaps, and a readable editor.
    static func maximum(total: Double, spacing: Double, other: Double, listOpen: Bool) -> Double {
        let gaps = listOpen ? spacing * 2 : spacing
        return total - gaps - other - editorMin
    }

    static func save(sidebar: Double, list: Double) {
        let defaults = UserDefaults.standard
        defaults.set(sidebar, forKey: "sidebarPaneWidth")
        defaults.set(list, forKey: "listPaneWidth")
    }

    private static func read(_ key: String, _ fallback: Double) -> Double {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: key) != nil else { return fallback }
        return defaults.double(forKey: key)
    }
}

/// Owns the column widths. ContentView passes the columns in, so moving a handle only changes frames.
private struct MacPaneLayout<Sidebar: View, List: View, Detail: View>: View {
    var spacing: CGFloat
    var listOpen: Bool
    var sidebar: Sidebar
    var list: List
    var detail: Detail
    @State private var sidebarWidth = PaneWidths.storedSidebar()
    @State private var listWidth = PaneWidths.storedList()

    var body: some View {
        GeometryReader { geo in
            let sidebarMax = PaneWidths.maximum(total: geo.size.width, spacing: spacing, other: listOpen ? listWidth : 0, listOpen: listOpen)
            let listMax = PaneWidths.maximum(total: geo.size.width, spacing: spacing, other: sidebarWidth, listOpen: listOpen)
            let sidebarWidth = PaneWidths.clamp(self.sidebarWidth, min: PaneWidths.sidebarMin, max: sidebarMax)
            let listWidth = PaneWidths.clamp(self.listWidth, min: PaneWidths.listMin, max: listMax)
            HStack(spacing: spacing) {
                sidebar
                    .frame(width: sidebarWidth, alignment: .leading)
                if listOpen {
                    list
                        .frame(width: listWidth, alignment: .leading)
                }
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    handle("Resize sidebar", value: sidebarWidth, min: PaneWidths.sidebarMin, max: sidebarMax, set: setSidebar)
                        .offset(x: sidebarWidth + spacing / 2 - 5)
                    if listOpen {
                        handle("Resize note list", value: listWidth, min: PaneWidths.listMin, max: listMax, set: setList)
                            .offset(x: sidebarWidth + spacing + listWidth + spacing / 2 - 5)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .onChange(of: geo.size.width) { _, _ in
                fit(sidebarMax: sidebarMax, listMax: listMax)
            }
        }
    }

    private func handle(_ label: String, value: Double, min: Double, max: Double, set: @escaping (Double) -> Void) -> PaneDrag {
        PaneDrag(label: label, value: value, min: min, max: max, onChange: set, onEnd: save)
    }

    private func setSidebar(_ width: Double) {
        if width != sidebarWidth { sidebarWidth = width }
    }

    private func setList(_ width: Double) {
        if width != listWidth { listWidth = width }
    }

    private func save() {
        PaneWidths.save(sidebar: sidebarWidth, list: listWidth)
    }

    private func fit(sidebarMax: Double, listMax: Double) {
        let sidebar = PaneWidths.clamp(sidebarWidth, min: PaneWidths.sidebarMin, max: sidebarMax)
        let list = PaneWidths.clamp(listWidth, min: PaneWidths.listMin, max: listMax)
        if sidebar != sidebarWidth { sidebarWidth = sidebar }
        if list != listWidth { listWidth = list }
    }
}

private struct PaneDrag: View {
    var label: String
    var value: Double
    var min: Double
    var max: Double
    var onChange: (Double) -> Void
    var onEnd: () -> Void
    @State private var origin: Double?
    @State private var hovering = false

    var body: some View {
        Rectangle()
            .fill(Color.clear)
            .frame(width: 10)
            .frame(maxHeight: .infinity)
            .overlay {
                Capsule()
                    .fill(Color.accentColor.opacity(hovering ? 0.65 : 0))
                    .frame(width: 2)
                    .padding(.vertical, 12)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1)
                .onChanged { drag in
                    if origin == nil { origin = value }
                    onChange(PaneWidths.clamp(((origin ?? value) + drag.translation.width).rounded(), min: min, max: max))
                }
                .onEnded { _ in
                    origin = nil
                    onEnd()
                })
            .onHover { inside in
                hovering = inside
                if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
            }
            .focusable()
            .focusEffectDisabled()
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityValue("\(Int(value.rounded()))")
            .accessibilityAdjustableAction { direction in
                let delta = direction == .increment ? 16.0 : -16.0
                onChange(PaneWidths.clamp(value + delta, min: min, max: max))
                onEnd()
            }
            .onKeyPress(.leftArrow) { nudge(-16); return .handled }
            .onKeyPress(.rightArrow) { nudge(16); return .handled }
    }

    private func nudge(_ delta: Double) {
        onChange(PaneWidths.clamp(value + delta, min: min, max: max))
        onEnd()
    }
}

#endif

extension View {
    /// The Delete key on a Mac. iOS has no delete command; swipe actions and menus cover it there.
    @ViewBuilder func onDeleteKey(perform action: @escaping () -> Void) -> some View {
        #if os(macOS)
        onDeleteCommand(perform: action)
        #else
        self
        #endif
    }
}
