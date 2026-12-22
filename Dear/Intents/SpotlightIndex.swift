import AppIntents
import CoreSpotlight
import Foundation
import UniformTypeIdentifiers

/// Note titles and folders in Spotlight. The note text is never indexed. Choosing a result opens the note.
@MainActor
enum SpotlightIndex {
    static let domain = "com.levensailor.dear.notes"

    private struct Entry: Equatable {
        var title: String
        var folder: String
    }

    private static var indexed: [UUID: Entry]?
    private static var pending: Task<Void, Never>?
    private static let delay = Duration.seconds(2)

    /// Called whenever the library changes. Waits for a quiet moment, then sends only what changed.
    static func update(_ notes: [Note]) {
        guard NoteStore.demoLibrary == nil else { return }
        var current: [UUID: Entry] = [:]
        for note in notes where !note.isTrashed {
            current[note.id] = Entry(title: note.title, folder: note.folder)
        }
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            apply(current)
        }
    }

    private static func apply(_ current: [UUID: Entry]) {
        let index = CSSearchableIndex.default()
        let previous = indexed
        indexed = current
        let changed: [UUID: Entry]
        if let previous {
            let removed = previous.keys.filter { current[$0] == nil }.map(\.uuidString)
            if !removed.isEmpty { index.deleteSearchableItems(withIdentifiers: removed) { _ in } }
            changed = current.filter { previous[$0.key] != $0.value }
        } else {
            // First pass this launch: notes trashed while Dear was closed leave the index too.
            index.deleteSearchableItems(withDomainIdentifiers: [domain]) { _ in }
            changed = current
        }
        guard !changed.isEmpty else { return }
        let items = changed.map { id, entry in
            let attributes = CSSearchableItemAttributeSet(contentType: .text)
            attributes.title = entry.title
            attributes.displayName = entry.title
            if !entry.folder.isEmpty { attributes.contentDescription = entry.folder }
            return CSSearchableItem(uniqueIdentifier: id.uuidString, domainIdentifier: domain, attributeSet: attributes)
        }
        index.indexSearchableItems(items) { _ in }
        DearShortcuts.updateAppShortcutParameters()
    }

    /// The note a Spotlight result points to.
    static func noteID(_ activity: NSUserActivity) -> UUID? {
        guard activity.activityType == CSSearchableItemActionType,
              let raw = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String else { return nil }
        return UUID(uuidString: raw)
    }
}
