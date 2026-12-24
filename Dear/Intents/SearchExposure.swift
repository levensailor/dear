import Foundation

/// What Dear shows outside itself: Spotlight, Siri and Shortcuts suggestions, App Shortcut parameters, and the launcher index.
/// Gift notes never appear there, so a surprise can't turn up in someone else's search on a shared Mac or iPhone.
enum SearchExposure {
    struct Entry: Equatable {
        var title: String
        var folder: String
    }

    static func isHidden(folder: String) -> Bool {
        Gifts.isTree(folder)
    }

    static func isExposed(_ note: Note) -> Bool {
        !note.isTrashed && !isHidden(folder: note.folder)
    }

    /// Titles and folders Spotlight may index, by note id.
    static func spotlightEntries(_ notes: [Note]) -> [UUID: Entry] {
        var out: [UUID: Entry] = [:]
        for note in notes where isExposed(note) {
            out[note.id] = Entry(title: note.title, folder: note.folder)
        }
        return out
    }
}
