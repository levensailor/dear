import AppIntents
import Foundation

/// The library and clipboard the windows use. Siri, Shortcuts, Spotlight, and the Action Button run against these
/// same objects, so a change made from an intent shows in an open window at once.
@MainActor
enum DearRuntime {
    static let store = NoteStore()
    static let clipboard = ClipboardStore()
}

enum DearIntentError: Error, CustomLocalizedStringResourceConvertible {
    case loading
    case missing
    case busy
    case empty
    case noLane

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .loading: "Dear is still opening your library. Try again in a moment."
        case .missing: "That note is no longer in Dear."
        case .busy: "That note is being edited. Try again once typing stops."
        case .empty: "There is nothing to add."
        case .noLane: "That board has no lanes yet."
        }
    }
}

/// A note as Siri and Shortcuts see it: a title and the folder it is in. The text stays in Dear.
struct LibraryItem: Sendable {
    let id: UUID
    let title: String
    let folder: String
}

@MainActor
enum IntentLibrary {
    enum Kind: Sendable { case note, chore, prompt }

    private static let suggestions = 20

    /// The library, loaded. Opening Dear from an intent waits here for the first scan.
    static func ready() async throws -> NoteStore {
        let store = DearRuntime.store
        store.start()
        for _ in 0..<100 where !store.isLoaded {
            try await Task.sleep(for: .milliseconds(100))
        }
        guard store.isLoaded else { throw DearIntentError.loading }
        return store
    }

    static func items(_ kind: Kind, matching query: String = "", ids: [UUID]? = nil) async throws -> [LibraryItem] {
        let store = try await ready()
        let key = WikiLink.key(query)
        let wanted = ids.map(Set.init)
        let found = store.ordered.filter { note in
            guard !note.isTrashed, wanted?.contains(note.id) ?? true else { return false }
            guard key.isEmpty || NoteStore.matchScore(note.titleKey, key) != nil else { return false }
            switch kind {
            case .note: return !Kanban.looksLikeBoard(note.body)
            case .chore: return House.isHouseTree(note.folder) && House.chore(title: note.title, body: note.body) != nil
            case .prompt: return PromptTemplate.isTree(note.folder)
            }
        }
        let limited = ids == nil && key.isEmpty ? Array(found.prefix(suggestions)) : found
        return limited.map { LibraryItem(id: $0.id, title: $0.title, folder: $0.folder) }
    }

    /// One entry per board, named by its folder.
    static func boards(matching query: String = "", ids: [UUID]? = nil) async throws -> [LibraryItem] {
        let store = try await ready()
        let key = WikiLink.key(query)
        var seen = Set<UUID>()
        return Kanban.targets(store: store).compactMap { target in
            guard seen.insert(target.board).inserted, ids?.contains(target.board) ?? true else { return nil }
            guard key.isEmpty || NoteStore.matchScore(WikiLink.key(target.folder), key) != nil else { return nil }
            return LibraryItem(id: target.board, title: target.folder, folder: target.folder)
        }
    }

    /// Writes the note's new text after any unsaved typing lands. Fails rather than dropping the change.
    static func replace(_ id: UUID, in store: NoteStore, with text: String) throws {
        store.flush(id)
        store.replaceBody(id, with: text)
        guard store.currentBody(id) == text else { throw DearIntentError.busy }
    }
}

// MARK: Entities

struct NoteEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Note" }
    static var defaultQuery: NoteQuery { NoteQuery() }
    let id: UUID
    let title: String
    let folder: String

    init(_ item: LibraryItem) { id = item.id; title = item.title; folder = item.folder }

    var displayRepresentation: DisplayRepresentation {
        folder.isEmpty ? DisplayRepresentation(title: "\(title)") : DisplayRepresentation(title: "\(title)", subtitle: "\(folder)")
    }
}

struct NoteQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [NoteEntity] {
        try await IntentLibrary.items(.note, ids: identifiers).map(NoteEntity.init)
    }
    func entities(matching string: String) async throws -> [NoteEntity] {
        try await IntentLibrary.items(.note, matching: string).map(NoteEntity.init)
    }
    func suggestedEntities() async throws -> [NoteEntity] {
        try await IntentLibrary.items(.note).map(NoteEntity.init)
    }
}

struct ChoreEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Chore" }
    static var defaultQuery: ChoreQuery { ChoreQuery() }
    let id: UUID
    let title: String
    let folder: String

    init(_ item: LibraryItem) { id = item.id; title = item.title; folder = item.folder }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

struct ChoreQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [ChoreEntity] {
        try await IntentLibrary.items(.chore, ids: identifiers).map(ChoreEntity.init)
    }
    func entities(matching string: String) async throws -> [ChoreEntity] {
        try await IntentLibrary.items(.chore, matching: string).map(ChoreEntity.init)
    }
    func suggestedEntities() async throws -> [ChoreEntity] {
        try await IntentLibrary.items(.chore).map(ChoreEntity.init)
    }
}

struct PromptEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Prompt" }
    static var defaultQuery: PromptQuery { PromptQuery() }
    let id: UUID
    let title: String
    let folder: String

    init(_ item: LibraryItem) { id = item.id; title = item.title; folder = item.folder }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

struct PromptQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [PromptEntity] {
        try await IntentLibrary.items(.prompt, ids: identifiers).map(PromptEntity.init)
    }
    func entities(matching string: String) async throws -> [PromptEntity] {
        try await IntentLibrary.items(.prompt, matching: string).map(PromptEntity.init)
    }
    func suggestedEntities() async throws -> [PromptEntity] {
        try await IntentLibrary.items(.prompt).map(PromptEntity.init)
    }
}

struct BoardEntity: AppEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation { "Board" }
    static var defaultQuery: BoardQuery { BoardQuery() }
    let id: UUID
    let title: String

    init(_ item: LibraryItem) { id = item.id; title = item.title }

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

struct BoardQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [BoardEntity] {
        try await IntentLibrary.boards(ids: identifiers).map(BoardEntity.init)
    }
    func entities(matching string: String) async throws -> [BoardEntity] {
        try await IntentLibrary.boards(matching: string).map(BoardEntity.init)
    }
    func suggestedEntities() async throws -> [BoardEntity] {
        try await IntentLibrary.boards().map(BoardEntity.init)
    }
}

// MARK: Intents

struct OpenNoteIntent: AppIntent {
    static var title: LocalizedStringResource { "Open Note" }
    static var description: IntentDescription { IntentDescription("Opens a note in Dear.") }
    static var openAppWhenRun: Bool { true }

    @Parameter(title: "Note")
    var note: NoteEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        let store = try await IntentLibrary.ready()
        guard store.note(note.id) != nil else { throw DearIntentError.missing }
        store.openRequest = note.id
        return .result()
    }
}

struct AppendToNoteIntent: AppIntent {
    static var title: LocalizedStringResource { "Append to Note" }
    static var description: IntentDescription { IntentDescription("Adds text to the end of a note.") }

    @Parameter(title: "Text")
    var text: String

    @Parameter(title: "Note")
    var note: NoteEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Append \(\.$text) to \(\.$note)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = try await IntentLibrary.ready()
        guard let current = store.note(note.id), !current.isTrashed else { throw DearIntentError.missing }
        let added = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !added.isEmpty else { throw DearIntentError.empty }
        store.flush(current.id)
        let body = store.currentBody(current.id)
        try IntentLibrary.replace(current.id, in: store, with: (body.isEmpty || body.hasSuffix("\n") ? body : body + "\n") + added + "\n")
        return .result(dialog: "Added to \(current.title).")
    }
}

struct ResetChoreIntent: AppIntent {
    static var title: LocalizedStringResource { "Reset Chore" }
    static var description: IntentDescription { IntentDescription("Marks a House chore done today and restarts its countdown.") }

    @Parameter(title: "Chore")
    var chore: ChoreEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = try await IntentLibrary.ready()
        store.flush(chore.id)
        guard let note = store.note(chore.id), !note.isTrashed,
              var fields = House.chore(title: note.title, body: store.currentBody(note.id)) else { throw DearIntentError.missing }
        fields.name = note.title == "Untitled" ? fields.name : note.title
        fields.done = House.today()
        let text = House.body(fields)
        try IntentLibrary.replace(note.id, in: store, with: text)
        let status = House.status(title: note.title, body: text)
        return .result(dialog: "\(note.title) reset. \(status.label).")
    }
}

struct AddCardToBoardIntent: AppIntent {
    static var title: LocalizedStringResource { "Add Card to Board" }
    static var description: IntentDescription { IntentDescription("Adds a card to the first lane of a Kanban board.") }

    @Parameter(title: "Card")
    var card: String

    @Parameter(title: "Board")
    var board: BoardEntity

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$card) to \(\.$board)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = try await IntentLibrary.ready()
        guard store.note(board.id) != nil, let doc = Kanban.parse(store.currentBody(board.id)) else { throw DearIntentError.missing }
        guard let lane = Kanban.sortedLanes(doc).first else { throw DearIntentError.noLane }
        let after = Kanban.place(doc, store.kanban.cards(board: board.id))[lane.id]?.last?.rank
        let made = Kanban.selectionCards(board: board.id.uuidString, lane: lane.id, after: after, titles: [card], text: "", now: Kanban.now())
        guard let first = made.first else { throw DearIntentError.empty }
        store.kanban.change(first)
        return .result(dialog: "Added \(first.title) to \(board.title) / \(lane.name).")
    }
}

struct CopyPromptIntent: AppIntent {
    static var title: LocalizedStringResource { "Copy Prompt" }
    static var description: IntentDescription {
        IntentDescription("Fills a prompt and copies it. Give values as one \"name: value\" per line; a variable without one stays as written.")
    }

    @Parameter(title: "Prompt")
    var prompt: PromptEntity

    @Parameter(title: "Values")
    var values: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Copy \(\.$prompt)") { \.$values }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let store = try await IntentLibrary.ready()
        guard let note = store.note(prompt.id), !note.isTrashed else { throw DearIntentError.missing }
        let read = PromptTemplate.read(title: note.title, body: store.currentBody(note.id))
        let names = PromptTemplate.variables(read.template)
        var filled: [String: String] = [:]
        for line in (values ?? "").split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2, names.contains(parts[0]), !parts[1].isEmpty else { continue }
            filled[parts[0]] = parts[1]
        }
        let text = PromptTemplate.fill(read.template, values: filled)
        let clipboard = DearRuntime.clipboard
        clipboard.copy(ClipboardEntry(id: UUID(), text: text, image: nil, date: Date()))
        clipboard.promptCopy = PromptCopy(note: note.id, names: names, values: filled, text: text, date: Date())
        return .result(value: text, dialog: "Copied \(read.title).")
    }
}

struct DearShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ResetChoreIntent(),
            phrases: ["Reset \(\.$chore) in \(.applicationName)", "Reset a chore in \(.applicationName)"],
            shortTitle: "Reset Chore",
            systemImageName: "checkmark.circle"
        )
        AppShortcut(
            intent: AddCardToBoardIntent(),
            phrases: ["Add a card to \(\.$board) in \(.applicationName)", "Add a card in \(.applicationName)"],
            shortTitle: "Add Card",
            systemImageName: "rectangle.stack.badge.plus"
        )
        AppShortcut(
            intent: CopyPromptIntent(),
            phrases: ["Copy \(\.$prompt) from \(.applicationName)", "Copy a prompt from \(.applicationName)"],
            shortTitle: "Copy Prompt",
            systemImageName: "doc.on.clipboard"
        )
        AppShortcut(
            intent: AppendToNoteIntent(),
            phrases: ["Append to \(\.$note) in \(.applicationName)", "Append to a note in \(.applicationName)"],
            shortTitle: "Append to Note",
            systemImageName: "text.append"
        )
        AppShortcut(
            intent: OpenNoteIntent(),
            phrases: ["Open \(\.$note) in \(.applicationName)", "Open a note in \(.applicationName)"],
            shortTitle: "Open Note",
            systemImageName: "note.text"
        )
    }
}
