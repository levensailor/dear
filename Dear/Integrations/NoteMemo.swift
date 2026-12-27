import Foundation

/// What a board read from each note, kept until that note changes. A board draws far more often than its notes change,
/// and reading one can mean decoding JSON or checking a photo.
@MainActor
final class NoteMemo<Value> {
    private var known: [UUID: (note: Note, body: String, value: Value)] = [:]

    /// `body` is the text to read, which can be newer than the note's own while someone is typing in it.
    func value(for note: Note, body: String, _ read: () -> Value) -> Value {
        if let saved = known[note.id], saved.body == body, saved.note == note { return saved.value }
        let value = read()
        known[note.id] = (note, body, value)
        return value
    }
}
