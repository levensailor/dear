import SwiftUI
import UniformTypeIdentifiers
import ImageIO
#if canImport(AppKit)
import AppKit
#endif

enum SidebarItem: Hashable {
    case all, pinned, untagged, todo, trash
    case folder(String)
    case tag(String)

    var title: String {
        switch self {
        case .all: "All Notes"
        case .pinned: "Pinned"
        case .untagged: "Untagged"
        case .todo: "Todo"
        case .trash: "Trash"
        case .folder(let f): (f as NSString).lastPathComponent
        case .tag(let t): "#" + t
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var store: NoteStore
    @EnvironmentObject var settings: AppSettings
    @Environment(\.dearTheme) var theme

    @State private var sidebar: SidebarItem? = .all
    @State private var selection: UUID?
    @State private var search = ""
    @State private var showSettings = false
    @State private var showImport = false
    @State private var importMessage: String?

    var body: some View {
        NavigationSplitView {
            SidebarView(selection: $sidebar, showImport: $showImport, showSettings: $showSettings)
                .navigationSplitViewColumnWidth(min: 190, ideal: 230, max: 320)
        } content: {
            NoteListView(item: sidebar ?? .all, search: search, selection: $selection, newNote: newNote)
                .navigationSplitViewColumnWidth(min: 260, ideal: 320, max: 460)
                .searchable(text: $search, prompt: "Search")
        } detail: {
            if let id = selection, store.note(id) != nil {
                EditorPane(noteID: id).id(id)
            } else {
                EmptyState()
            }
        }
        .background(theme.backgroundColor)
        .onChange(of: store.newNoteTick) { _, _ in newNote() }
        .fileImporter(isPresented: $showImport, allowedContentTypes: [.folder, .archive, .zip, UTType(filenameExtension: "bear2bk") ?? .data]) { result in
            guard case .success(let url) = result else { return }
            Task {
                do {
                    let r = try await store.importFrom(url)
                    var msg = "Imported \(r.imported) notes."
                    if r.duplicates > 0 { msg += " Skipped \(r.duplicates) already in Dear." }
                    if r.locked > 0 { msg += " Skipped \(r.locked) locked notes (export them unlocked from Bear)." }
                    if r.attachmentsAdded > 0 { msg += " Added \(r.attachmentsAdded) attachments." }
                    importMessage = msg
                } catch {
                    importMessage = "Import failed: \(error.localizedDescription)"
                }
            }
        }
        .overlay {
            if store.importing {
                ProgressView("Importing notes…").padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .alert("Import", isPresented: Binding(get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })) {
            Button("OK") {}
        } message: { Text(importMessage ?? "") }
        #if os(iOS)
        .sheet(isPresented: $showSettings) { NavigationStack { ThemedRoot { SettingsView() }.environmentObject(store).environmentObject(settings) } }
        #endif
    }

    private func newNote() {
        var folder = ""
        var body = ""
        switch sidebar {
        case .folder(let f): folder = f
        case .tag(let t): body = "\n\n#\(t)"
        default: break
        }
        if let id = store.create(in: folder, body: body) {
            if case .trash = sidebar { sidebar = .all }
            selection = id
        }
    }
}

struct EmptyState: View {
    @Environment(\.dearTheme) var theme
    var body: some View {
        VStack(spacing: 14) {
            Image("DeerMark").resizable().scaledToFit().frame(width: 96, height: 96).opacity(0.35)
            Text("No note selected").foregroundStyle(theme.secondaryColor)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.backgroundColor)
    }
}

// MARK: Sidebar

struct SidebarView: View {
    @EnvironmentObject var store: NoteStore
    @Environment(\.dearTheme) var theme
    @Binding var selection: SidebarItem?
    @Binding var showImport: Bool
    @Binding var showSettings: Bool
    @State private var newFolderName = ""
    @State private var askNewFolder = false

    private func count(_ item: SidebarItem) -> Int { filter(store.notes, item: item, pinned: store.pinned).count }

    var body: some View {
        List(selection: $selection) {
            Section("Library") {
                row("All Notes", "tray.full", .all)
                row("Pinned", "pin", .pinned)
                row("Untagged", "tag.slash", .untagged)
                row("Todo", "checkmark.circle", .todo)
                row("Trash", "trash", .trash)
            }
            if !store.folders.filter({ $0 != Note.trashFolder }).isEmpty {
                Section("Folders") {
                    ForEach(store.folders.filter { $0 != Note.trashFolder }, id: \.self) { f in
                        let depth = f.filter { $0 == "/" }.count
                        row((f as NSString).lastPathComponent, icon(for: f), .folder(f)).padding(.leading, CGFloat(depth) * 12)
                    }
                }
            }
            let tags = store.tagCounts
            if !tags.isEmpty {
                Section("Tags") {
                    ForEach(tags, id: \.tag) { t in
                        let depth = t.tag.filter { $0 == "/" }.count
                        row((t.tag as NSString).lastPathComponent, "number", .tag(t.tag), count: t.count).padding(.leading, CGFloat(depth) * 12)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(theme.sidebarColor)
        .safeAreaInset(edge: .bottom) {
            HStack {
                Menu {
                    Button("New Folder…") { askNewFolder = true }
                    Button("Add Starter Folders") { store.addStarterFolders() }
                    Divider()
                    Button("Import Bear Backup (.bear2bk) or Folder…") { showImport = true }
                    if store.notes.contains(where: \.isTrashed) { Button("Empty Trash", role: .destructive) { store.emptyTrash() } }
                } label: { Image(systemName: "plus.circle") }
                .menuStyle(.borderlessButton).fixedSize()
                Spacer()
                Image(systemName: store.isICloud ? "icloud" : "externaldrive")
                    .foregroundStyle(theme.secondaryColor)
                    .help(store.syncStatus)
                #if os(iOS)
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
                #endif
            }
            .padding(10).background(theme.sidebarColor)
        }
        .alert("New Folder", isPresented: $askNewFolder) {
            TextField("Name", text: $newFolderName)
            Button("Create") { if !newFolderName.isEmpty { store.createFolder(newFolderName) }; newFolderName = "" }
            Button("Cancel", role: .cancel) { newFolderName = "" }
        }
    }

    private func icon(for folder: String) -> String {
        NoteStore.starterFolders.first { $0.name == folder }?.icon ?? "folder"
    }

    @ViewBuilder
    private func row(_ title: String, _ icon: String, _ item: SidebarItem, count: Int? = nil) -> some View {
        let n = count ?? (item == .trash || item == .pinned || item == .todo || item == .untagged || item == .all || { if case .folder = item { return true }; return false }() ? self.count(item) : 0)
        HStack {
            Label(title, systemImage: icon)
            Spacer()
            if n > 0 { Text("\(n)").font(.caption).foregroundStyle(theme.secondaryColor) }
        }.tag(item)
    }
}

func filter(_ notes: [Note], item: SidebarItem, pinned: Set<String>) -> [Note] {
    switch item {
    case .all: return notes.filter { !$0.isTrashed }
    case .pinned: return notes.filter { !$0.isTrashed && pinned.contains($0.path) }
    case .untagged: return notes.filter { !$0.isTrashed && $0.tags.isEmpty }
    case .todo: return notes.filter { !$0.isTrashed && $0.hasOpenTodo }
    case .trash: return notes.filter { $0.isTrashed }
    case .folder(let f): return notes.filter { !$0.isTrashed && ($0.folder == f || $0.folder.hasPrefix(f + "/")) }
    case .tag(let t): return notes.filter { !$0.isTrashed && $0.tags.contains { $0 == t || $0.hasPrefix(t + "/") } }
    }
}

// MARK: Note list

struct NoteListView: View {
    @EnvironmentObject var store: NoteStore
    @Environment(\.dearTheme) var theme
    let item: SidebarItem
    let search: String
    @Binding var selection: UUID?
    let newNote: () -> Void

    private var items: [Note] {
        var list = filter(store.notes, item: item, pinned: store.pinned)
        if !search.isEmpty {
            list = list.filter { $0.title.localizedCaseInsensitiveContains(search) || $0.body.localizedCaseInsensitiveContains(search) }
        }
        return list.sorted {
            let a = store.pinned.contains($0.path), b = store.pinned.contains($1.path)
            return a != b ? a : $0.modified > $1.modified
        }
    }

    var body: some View {
        List(selection: $selection) {
            ForEach(items) { n in
                NoteRow(note: n, pinned: store.pinned.contains(n.path)).tag(n.id)
                    .contextMenu { menu(n) }
                    .swipeActions { if n.isTrashed { Button("Restore") { store.restore(n.id) } } else { Button("Trash", role: .destructive) { store.trash(n.id) } } }
            }
        }
        .scrollContentBackground(.hidden)
        .background(theme.backgroundColor)
        .navigationTitle(item.title)
        .toolbar {
            ToolbarItem { Button(action: newNote) { Label("New Note", systemImage: "square.and.pencil") } }
        }
        .overlay { if items.isEmpty { Text(search.isEmpty ? "No notes" : "No results").foregroundStyle(theme.secondaryColor) } }
    }

    @ViewBuilder private func menu(_ n: Note) -> some View {
        if n.isTrashed {
            Button("Restore") { store.restore(n.id) }
            Button("Delete Forever", role: .destructive) { store.deleteForever(n.id) }
        } else {
            Button(store.pinned.contains(n.path) ? "Unpin" : "Pin") { store.togglePin(n.id) }
            Menu("Move to") {
                Button("No Folder") { store.moveNote(n.id, toFolder: "") }
                ForEach(store.folders.filter { $0 != Note.trashFolder }, id: \.self) { f in Button(f) { store.moveNote(n.id, toFolder: f) } }
            }
            Divider()
            Button("Move to Trash", role: .destructive) { store.trash(n.id) }
        }
    }
}

struct NoteRow: View {
    @Environment(\.dearTheme) var theme
    let note: Note
    let pinned: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                if pinned { Image(systemName: "pin.fill").font(.caption2).foregroundStyle(theme.accentColor) }
                Text(note.title).font(.headline).lineLimit(1)
            }
            if !note.snippet.isEmpty { Text(note.snippet).font(.subheadline).foregroundStyle(theme.secondaryColor).lineLimit(2) }
            HStack {
                Text(note.modified, format: .dateTime.month(.abbreviated).day().year()).font(.caption)
                if !note.folder.isEmpty && !note.isTrashed { Text("· " + (note.folder as NSString).lastPathComponent).font(.caption) }
            }.foregroundStyle(theme.secondaryColor)
        }
        .padding(.vertical, 3)
    }
}

// MARK: Editor pane

struct EditorPane: View {
    @EnvironmentObject var store: NoteStore
    @EnvironmentObject var settings: AppSettings
    @Environment(\.dearTheme) var theme
    let noteID: UUID

    var body: some View {
        let style = EditorStyle(theme: theme, fontName: settings.fontName, fontSize: settings.fontSize, lineSpacing: settings.lineSpacing)
        MarkdownEditor(text: store.binding(for: noteID), style: style)
            .background(theme.backgroundColor)
            .safeAreaInset(edge: .bottom) { VStack(spacing: 0) { AttachmentBar(noteID: noteID); footer } }
            .toolbar {
                ToolbarItem {
                    Button { store.togglePin(noteID) } label: {
                        Image(systemName: isPinned ? "pin.fill" : "pin")
                    }
                }
                ToolbarItem {
                    Button(role: .destructive) { store.trash(noteID) } label: { Image(systemName: "trash") }
                }
            }
            .onDisappear { store.flush(noteID) }
    }

    private var isPinned: Bool { store.note(noteID).map(store.isPinned) ?? false }

    private var footer: some View {
        let body = store.note(noteID)?.body ?? ""
        let words = body.split { $0.isWhitespace || $0.isNewline }.count
        return HStack {
            Text("\(words) words · \(body.count) characters")
            Spacer()
            if let n = store.note(noteID), !n.tags.isEmpty { Text(n.tags.map { "#" + $0 }.joined(separator: " ")) }
        }
        .font(.caption).foregroundStyle(theme.secondaryColor)
        .padding(.horizontal, 16).padding(.vertical, 6)
        .background(theme.backgroundColor.opacity(0.95))
    }
}

// MARK: Attachments

struct AttachmentBar: View {
    @EnvironmentObject var store: NoteStore
    @Environment(\.dearTheme) var theme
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
                }.padding(.horizontal, 16).padding(.vertical, 8)
            }
            .background(theme.sidebarColor)
            #if os(iOS)
            .quickLookPreview($preview)
            #endif
        }
    }

    @ViewBuilder private func chip(_ a: NoteAttachment) -> some View {
        if a.isImage {
            Thumbnail(url: a.url).frame(width: 64, height: 64).clipShape(RoundedRectangle(cornerRadius: 8))
        } else {
            VStack(spacing: 4) {
                Image(systemName: "doc").font(.title2)
                Text(a.name).font(.caption2).lineLimit(1)
            }
            .foregroundStyle(theme.textColor).frame(width: 80, height: 64)
            .background(RoundedRectangle(cornerRadius: 8).fill(theme.backgroundColor))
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
