import AppIntents
import Foundation

struct NoteEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Note"
    static let defaultQuery = NoteEntityQuery()

    let id: UUID
    let title: String
    let folder: String

    init(_ note: LibraryNote) {
        id = note.id
        title = note.title
        folder = note.folder
    }

    var displayRepresentation: DisplayRepresentation {
        if folder.isEmpty { return DisplayRepresentation(title: "\(title)") }
        return DisplayRepresentation(title: "\(title)", subtitle: "\(folder)")
    }
}

struct NoteEntityQuery: EntityStringQuery {
    static let suggestionLimit = 12

    /// Siri, Shortcuts, and App Shortcut parameters list only the user's own notes, never a gift or another integration's note.
    @MainActor
    static func exposed(_ query: String, limit: Int) async throws -> [LibraryNote] {
        let found = try await NoteCommands.shared.actions().search(query, limit: NoteActions.maxResults)
        let store = DearRuntime.store
        return Array(found.filter { !SearchExposure.isHidden(folder: $0.folder) && (store.note($0.id).map(store.isGeneral) ?? false) }.prefix(limit))
    }

    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [NoteEntity] {
        let library = try await NoteCommands.shared.actions().library
        return identifiers.compactMap { library.note(id: $0) }.filter { !SearchExposure.isHidden(folder: $0.folder) }.map(NoteEntity.init)
    }

    @MainActor
    func entities(matching string: String) async throws -> [NoteEntity] {
        try await Self.exposed(string, limit: Self.suggestionLimit).map(NoteEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [NoteEntity] {
        try await Self.exposed("", limit: Self.suggestionLimit).map(NoteEntity.init)
    }
}

/// Saves text as a note without opening Dear: Shortcuts, Siri, the share sheet through Shortcuts, and the Action button.
struct CaptureNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Capture Note"
    static let description: IntentDescription? = IntentDescription("Saves text as a new note in Dear's Inbox. Without a title, on-device intelligence names it when that is on.")

    @Parameter(title: "Text")
    var text: String

    @Parameter(title: "Title")
    var noteTitle: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Capture \(\.$text) in Dear") {
            \.$noteTitle
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<NoteEntity> & ProvidesDialog {
        let note = try await NoteCommands.shared.capture(text, title: noteTitle, waitForTitle: true)
        return .result(value: NoteEntity(note), dialog: "Saved “\(note.title)” to \(NoteActions.inboxFolder).")
    }
}

struct AppendToNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Append to Note"
    static let description: IntentDescription? = IntentDescription("Adds text to the end of a Dear note. A list item joins the list it follows.")

    @Parameter(title: "Note")
    var note: NoteEntity

    @Parameter(title: "Text")
    var text: String

    static var parameterSummary: some ParameterSummary {
        Summary("Append \(\.$text) to \(\.$note)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let actions = try await NoteCommands.shared.actions()
        guard let target = actions.library.note(id: note.id) else { throw NoteEditError.noNote(note.title) }
        try actions.append(text, to: target)
        return .result(dialog: "Added to “\(target.title)”.")
    }
}

struct SearchNotesIntent: AppIntent {
    static let title: LocalizedStringResource = "Search Notes"
    static let description: IntentDescription? = IntentDescription("Finds Dear notes that contain the text, pinned first, then newest.")

    @Parameter(title: "Search for")
    var query: String

    /// The range must be literals (the parameter reads it at compile time); 50 is `NoteActions.maxResults`.
    @Parameter(title: "Limit", default: 10, inclusiveRange: (1, 50))
    var limit: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Search Dear for \(\.$query)") {
            \.$limit
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[NoteEntity]> {
        let found = try await NoteEntityQuery.exposed(query, limit: limit)
        return .result(value: found.map(NoteEntity.init))
    }
}

struct OpenNoteIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Note"
    static let description: IntentDescription? = IntentDescription("Opens a note in Dear.")

    @Parameter(title: "Note")
    var target: NoteEntity

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRequest.send(.open(target.id))
        return .result()
    }
}

struct DearShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: QuickCaptureIntent(),
                    phrases: ["Quick capture in \(.applicationName)", "New \(.applicationName) note"],
                    shortTitle: "Quick Capture", systemImageName: "square.and.pencil")
        AppShortcut(intent: CaptureNoteIntent(),
                    phrases: ["Capture a note in \(.applicationName)", "Save to \(.applicationName)"],
                    shortTitle: "Capture Note", systemImageName: "tray.and.arrow.down")
        AppShortcut(intent: SearchNotesIntent(),
                    phrases: ["Search \(.applicationName)", "Search my \(.applicationName) notes"],
                    shortTitle: "Search Notes", systemImageName: "magnifyingglass")
        AppShortcut(intent: OpenNoteIntent(),
                    phrases: ["Open a note in \(.applicationName)"],
                    shortTitle: "Open Note", systemImageName: "doc.text")
        AppShortcut(intent: AppendToNoteIntent(),
                    phrases: ["Append to \(\.$note) in \(.applicationName)", "Append to a note in \(.applicationName)"],
                    shortTitle: "Append to Note", systemImageName: "text.append")
        AppShortcut(intent: ResetChoreIntent(),
                    phrases: ["Reset \(\.$chore) in \(.applicationName)", "Reset a chore in \(.applicationName)"],
                    shortTitle: "Reset Chore", systemImageName: "checkmark.circle")
        AppShortcut(intent: AddCardToBoardIntent(),
                    phrases: ["Add a card to \(\.$board) in \(.applicationName)", "Add a card in \(.applicationName)"],
                    shortTitle: "Add Card", systemImageName: "rectangle.stack.badge.plus")
        AppShortcut(intent: CopyPromptIntent(),
                    phrases: ["Copy \(\.$prompt) from \(.applicationName)", "Copy a prompt from \(.applicationName)"],
                    shortTitle: "Copy Prompt", systemImageName: "doc.on.clipboard")
    }
}
