import Foundation

struct LibraryNote: Equatable {
    let id: UUID
    let title: String
    let folder: String
    let modified: Date
    let snippet: String
    var tags: [String] = []
}

struct FolderCount: Equatable {
    let folder: String
    let notes: Int
}

/// The notes an App Intent or an agent can reach. The app backs it with `NoteStore`; tests use a fake.
@MainActor
protocol NoteLibrary: AnyObject {
    /// Notes outside the Trash that contain `query` (all of them when it is empty), pinned first, then newest.
    /// Integration boards (Songs, Lightr, Kanban…) count only with `includeBoards` or when `folder` is inside one.
    func search(_ query: String, folder: String?, tag: String?, includeBoards: Bool, limit: Int) -> [LibraryNote]
    func folders() -> [FolderCount]
    func note(id: UUID) -> LibraryNote?
    /// The newest note outside the Trash with this title, ignoring case.
    func note(titled title: String) -> LibraryNote?
    /// Latest text, including typing that hasn't been saved yet.
    func body(_ id: UUID) -> String?
    /// Why the note can't be changed from outside the editor right now, or nil.
    func editProblem(_ id: UUID) -> String?
    func create(title: String, body: String, folder: String) -> UUID?
    /// Replaces the text and keeps the old text as a version.
    func save(_ id: UUID, body: String) -> Bool
}

struct NoteReading: Equatable {
    let note: LibraryNote
    let version: String
    let text: String
    let redactions: Int
    let headings: [NoteEdits.Heading]
}

/// What App Intents and the MCP server can do with notes. Reads hide detected secrets; edits check the version.
@MainActor
struct NoteActions {
    nonisolated static let inboxFolder = "Inbox"
    nonisolated static let maxResults = 50

    let library: NoteLibrary

    func search(_ query: String, folder: String? = nil, tag: String? = nil, includeBoards: Bool = true, limit: Int = 20) -> [LibraryNote] {
        library.search(query.trimmingCharacters(in: .whitespacesAndNewlines), folder: folder, tag: tag, includeBoards: includeBoards,
                       limit: min(max(limit, 1), Self.maxResults))
            .map { LibraryNote(id: $0.id, title: $0.title, folder: $0.folder, modified: $0.modified, snippet: NoteEdits.redact($0.snippet).text, tags: $0.tags) }
    }

    /// The notes a search may return, in the order given: never the Trash, and boards only when asked for.
    nonisolated static func listing(_ notes: some Sequence<Note>, query: String, folder: String?, tag: String?,
                                    boardFolders: Set<String>, includeBoards: Bool, limit: Int) -> [Note] {
        let folded = Note.fold(query)
        let inside = folder.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")) }.flatMap { $0.isEmpty ? nil : $0 }
        let wanted = tag.map { Note.fold($0.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "#"))) }
            .flatMap { $0.isEmpty ? nil : $0 }
        func within(_ folder: String, _ root: String) -> Bool { folder == root || folder.hasPrefix(root + "/") }
        let boards = includeBoards ? [] : boardFolders.filter { board in inside.map { !within($0, board) } ?? true }
        var out: [Note] = []
        for n in notes where !n.isTrashed && n.folder != NotePaths.trashFolder {
            if let inside, !within(n.folder, inside) { continue }
            if boards.contains(where: { within(n.folder, $0) }) { continue }
            if let wanted, !n.tags.contains(where: { Note.fold($0) == wanted }) { continue }
            if !folded.isEmpty, !n.matches(folded: folded) { continue }
            out.append(n)
            if out.count >= limit { break }
        }
        return out
    }

    func folders() -> [FolderCount] { library.folders() }

    /// A note by id, or else by title.
    func resolve(id: String?, title: String?) throws -> LibraryNote {
        if let id, !id.isEmpty {
            guard let uuid = UUID(uuidString: id), let note = library.note(id: uuid) else { throw NoteEditError.noNote(id) }
            return note
        }
        if let title, !title.isEmpty {
            guard let note = library.note(titled: title) else { throw NoteEditError.noNote(title) }
            return note
        }
        throw NoteEditError.noNote("")
    }

    func read(_ note: LibraryNote) throws -> NoteReading {
        guard let body = library.body(note.id) else { throw NoteEditError.noNote(note.title) }
        let redacted = NoteEdits.redact(body)
        return NoteReading(note: note, version: NoteEdits.version(body), text: redacted.text, redactions: redacted.count,
                           headings: NoteEdits.headings(body))
    }

    func readSection(_ note: LibraryNote, heading: String) throws -> NoteReading {
        guard let body = library.body(note.id) else { throw NoteEditError.noNote(note.title) }
        let redacted = NoteEdits.redact(try NoteEdits.readSection(heading, in: body))
        return NoteReading(note: note, version: NoteEdits.version(body), text: redacted.text, redactions: redacted.count, headings: [])
    }

    // MARK: Edits

    @discardableResult
    func create(title: String, body: String, folder: String? = nil) throws -> LibraryNote {
        let name = title.replacingOccurrences(of: "[\r\n]+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty || !text.isEmpty else { throw NoteEditError.noText }
        let place = try Self.folder(folder ?? Self.inboxFolder)
        let title = name.isEmpty ? NoteEdits.fallbackTitle(text) : name
        let full = NoteEdits.leadingHeading(text) != nil ? text + "\n" : NoteEdits.captureBody(text, title: title)
        guard let id = library.create(title: title, body: full, folder: place), let note = library.note(id: id) else { throw NoteEditError.saveFailed }
        return note
    }

    /// Appends text and returns the new version.
    @discardableResult
    func append(_ text: String, to note: LibraryNote, version: String? = nil) throws -> String {
        try edit(note, version: version) { try NoteEdits.append(text, to: $0) }
    }

    @discardableResult
    func replaceSection(_ heading: String, in note: LibraryNote, with content: String, version: String) throws -> String {
        try edit(note, version: version) { try NoteEdits.replaceSection(heading, in: $0, with: content) }
    }

    @discardableResult
    func replace(_ old: String, with new: String, in note: LibraryNote, version: String) throws -> String {
        try edit(note, version: version) { try NoteEdits.replace(old, with: new, in: $0) }
    }

    private func edit(_ note: LibraryNote, version: String?, _ change: (String) throws -> String) throws -> String {
        if let problem = library.editProblem(note.id) { throw NoteEditError.readOnly(problem) }
        guard let body = library.body(note.id) else { throw NoteEditError.noNote(note.title) }
        let current = NoteEdits.version(body)
        if let version, !version.isEmpty, version != current { throw NoteEditError.stale(current: current) }
        let updated = try change(body)
        guard updated != body else { return current }
        guard library.save(note.id, body: updated) else { throw NoteEditError.saveFailed }
        return NoteEdits.version(updated)
    }

    /// A folder path an agent or Shortcut named: each part must be a name a person could type.
    static func folder(_ raw: String) throws -> String {
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/ ").union(.whitespacesAndNewlines))
        guard !trimmed.isEmpty else { return "" }
        let parts = trimmed.split(separator: "/").map(String.init)
        var clean: [String] = []
        for part in parts {
            guard let name = NotePaths.folderName(part), name == part.trimmingCharacters(in: .whitespaces) else { throw NoteEditError.badFolder(raw) }
            clean.append(name)
        }
        return clean.joined(separator: "/")
    }
}
