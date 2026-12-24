import Foundation

/// `NoteStore` as seen by App Intents and agents: no Trash, and no edits to integration data or notes being typed in.
@MainActor
final class StoreLibrary: NoteLibrary {
    /// Integrations whose notes are plain markdown, so outside edits are safe. The rest hold boards, tiles, and wraps.
    static let editableKinds: Set<IntegrationKind> = [.skills, .prompts, .recipes]

    let store: NoteStore
    let integrations: IntegrationStore?

    init(store: NoteStore, integrations: IntegrationStore?) {
        self.store = store
        self.integrations = integrations
    }

    /// Integrations whose notes are boards, tiles, and wraps rather than prose. Agents skip them unless asked.
    static let boardKinds: Set<IntegrationKind> = [.songs, .lightr, .inspiration, .kanban, .house, .mindmap, .accounts]

    private var boardFolders: Set<String> {
        Set(integrations?.configs.filter { Self.boardKinds.contains($0.kind) }.map(\.folder).filter { !$0.isEmpty } ?? [])
    }

    private func summary(_ n: Note) -> LibraryNote {
        LibraryNote(id: n.id, title: n.title, folder: n.folder, modified: n.modified, snippet: n.snippet, tags: n.tags)
    }

    func search(_ query: String, folder: String?, tag: String?, includeBoards: Bool, limit: Int) -> [LibraryNote] {
        NoteActions.listing(store.ordered, query: query, folder: folder, tag: tag, boardFolders: boardFolders,
                            includeBoards: includeBoards, limit: limit).map(summary)
    }

    func folders() -> [FolderCount] {
        store.counts.folders
            .filter { !NotePaths.isTrashed($0.key + "/") && $0.key != NotePaths.trashFolder }
            .map { FolderCount(folder: $0.key, notes: $0.value) }
            .sorted { $0.folder.localizedStandardCompare($1.folder) == .orderedAscending }
    }

    func note(id: UUID) -> LibraryNote? {
        guard let n = store.note(id), !n.isTrashed else { return nil }
        return summary(n)
    }

    func note(titled title: String) -> LibraryNote? {
        if let id = store.resolve(title), let n = note(id: id) { return n }
        let folded = Note.fold(title.trimmingCharacters(in: .whitespaces))
        return store.ordered.first { !$0.isTrashed && Note.fold($0.title) == folded }.map(summary)
    }

    func body(_ id: UUID) -> String? {
        guard note(id: id) != nil else { return nil }
        return store.currentBody(id)
    }

    func editProblem(_ id: UUID) -> String? {
        guard let n = store.note(id), !n.isTrashed else { return "The note is in the Trash." }
        if store.isEditing(id) { return "The note has typing in Dear that isn't saved yet. Try again in a moment." }
        let top = n.folder.split(separator: "/").first.map(String.init) ?? ""
        if let config = integrations?.configs.first(where: { $0.folder == top && !$0.folder.isEmpty }), !Self.editableKinds.contains(config.kind) {
            return "This note belongs to \(config.name), so it can only be changed in Dear."
        }
        return nil
    }

    func create(title: String, body: String, folder: String) -> UUID? {
        store.createNamed(in: folder, body: body, name: title)
    }

    func save(_ id: UUID, body: String) -> Bool {
        store.replaceBody(id, with: body)
        return store.currentBody(id) == body
    }
}

/// The one way into the library from outside the window: App Intents, Shortcuts, Siri, and quick capture.
@MainActor
final class NoteCommands {
    static let shared = NoteCommands()
    static let loadTimeout: Duration = .seconds(8)

    var store: NoteStore?
    var integrations: IntegrationStore?

    private init() {}

    /// The library once the store has read the notes folder. Intents can run before any window opens.
    func actions() async throws -> NoteActions {
        guard let store else { throw NoteEditError.saveFailed }
        store.start()
        let deadline = ContinuousClock.now + Self.loadTimeout
        while !store.isLoaded, ContinuousClock.now < deadline { try? await Task.sleep(for: .milliseconds(100)) }
        return NoteActions(library: StoreLibrary(store: store, integrations: integrations))
    }

    /// Saves text as a new note in Inbox. Without a title or a heading, Apple Intelligence names it when it can;
    /// the note is saved first under a title from its first line, so nothing waits on the model.
    @discardableResult
    func capture(_ text: String, title: String? = nil, waitForTitle: Bool = false) async throws -> LibraryNote {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw NoteEditError.noText }
        let actions = try await actions()
        let given = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let fallback = given.isEmpty ? NoteEdits.fallbackTitle(text) : given
        let note = try actions.create(title: fallback, body: text)
        guard given.isEmpty, NoteEdits.leadingHeading(text) == nil, let store else { return note }
        let saved = store.currentBody(note.id)
        let naming = Task { @MainActor in
            guard let named = await CaptureTitler.title(for: text), named != fallback,
                  store.currentBody(note.id) == saved, !store.isEditing(note.id) else { return }
            store.rename(note.id, to: named)
        }
        if waitForTitle { await naming.value }
        return actions.library.note(id: note.id) ?? note
    }
}
