import Foundation

/// `~/Library/Application Support/Dear/index.json`: the titles launchers search without opening Dear.
/// It holds no note text, and nothing in the Trash. Launchers open a result with `dear://v1/open?id=`.
enum TitlesIndex {
    static let version = 1
    static let fileName = "index.json"

    struct Entry: Codable, Equatable, Sendable {
        var id: String
        var title: String
        var folder: String
        var kind: String
        var updatedAt: Date
    }

    struct File: Codable, Equatable, Sendable {
        var version: Int
        var notes: [Entry]
    }

    /// A note as the index sees it. `kind` is the CloudKit kind (`note`, `kanban`, `song`, ...).
    struct Source: Sendable {
        var id: UUID
        var path: String
        var title: String
        var folder: String
        var kind: String
        var modified: Date
    }

    /// Newest first, with the id breaking ties so the same library always writes the same bytes. Gift notes stay out.
    static func entries(_ sources: [Source], trashFolder: String = "_Trash") -> [Entry] {
        sources
            .filter { !$0.path.hasPrefix(trashFolder + "/") && $0.folder != trashFolder && !SearchExposure.isHidden(folder: $0.folder) }
            .map { Entry(id: $0.id.uuidString, title: $0.title, folder: $0.folder, kind: $0.kind, updatedAt: $0.modified) }
            .sorted { $0.updatedAt != $1.updatedAt ? $0.updatedAt > $1.updatedAt : $0.id < $1.id }
    }

    static func encode(_ entries: [Entry]) -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(File(version: version, notes: entries))
    }

    static func decode(_ data: Data) -> File? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(File.self, from: data)
    }
}
