import Foundation

/// Path and name rules shared by the note store and sync. The web mirrors these in `web/src/library.ts`.
enum NotePaths {
    static let trashFolder = "_Trash"

    /// A note under the Trash folder. Only the top-level `_Trash/` counts.
    static func isTrashed(_ path: String) -> Bool { path.hasPrefix(trashFolder + "/") }

    /// Top-level folder names that belong to an integration, also with a number ("Skills 2"). Kanban and Mind Map
    /// folders are named by the user, so their notes are recognized by body instead.
    static let integrationRoots: Set<String> = ["Skills", "GitHub", "GitLab", "Dev", "Accounts", "Bookmarks", "Raindrop", "House", "Top 10", "Gifts", "Songs", "Lightr", "Inspiration", "Prompts"]

    /// "Skills 2" is "Skills". Only ASCII digits after one space count, as on the web.
    private static func unnumbered(_ name: String) -> Substring {
        guard let space = name.lastIndex(of: " ") else { return Substring(name) }
        let digits = name[name.index(after: space)...]
        guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }) else { return Substring(name) }
        return name[..<space]
    }

    /// The name itself is checked first, since "Top 10" ends in a number.
    private static func isNamed(_ name: String, in names: Set<String>) -> Bool {
        names.contains(name) || names.contains(String(unnumbered(name)))
    }

    static func isIntegrationRoot(_ name: String) -> Bool { isNamed(name, in: integrationRoots) }

    /// An integration's folder name. Folders synced before a name was reserved are dropped instead of failing the list.
    static func isReservedFolder(_ name: String) -> Bool {
        isIntegrationRoot(name) || isNamed(name, in: [trashFolder])
    }

    /// A folder an integration owns: a reserved integration name at the top, or inside a folder an integration was given.
    static func isIntegrationFolder(_ folder: String, owned: Set<String>) -> Bool {
        if let top = folder.split(separator: "/", maxSplits: 1).first, isIntegrationRoot(String(top)) { return true }
        return owned.contains { !$0.isEmpty && (folder == $0 || folder.hasPrefix($0 + "/")) }
    }

    /// A note an integration owns. All Notes, Pinned, Untagged, Todo, tags, Quick Open, and Spotlight leave these out;
    /// each one shows only on its integration's page. The web mirrors this in `isIntegrationOwned`.
    static func isIntegrationOwned(_ note: Note, owned: Set<String>) -> Bool {
        isIntegrationFolder(note.folder, owned: owned) || Kanban.looksLikeBoard(note.body) || MindMap.looksLikeMap(note.body)
    }

    /// A folder the user typed. Slashes become dashes. Integration names are refused.
    static func folderName(_ name: String) -> String? {
        var s = name.replacingOccurrences(of: "[/:\\\\?*\"<>|]", with: "-", options: .regularExpression)
        let trim = CharacterSet(charactersIn: ". ").union(.whitespacesAndNewlines)
        s = s.trimmingCharacters(in: trim)
        if s.count > 60 { s = String(s.prefix(60)).trimmingCharacters(in: trim) }
        guard !s.isEmpty, !isReservedFolder(s) else { return nil }
        return s
    }

    /// The file name, without extension, for a note title.
    static func fileBase(_ title: String) -> String {
        var s = title.replacingOccurrences(of: "[/:\\\\?*\"<>|]", with: "-", options: .regularExpression)
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.whitespacesAndNewlines))
        if s.count > 60 { s = String(s.prefix(60)).trimmingCharacters(in: .whitespaces) }
        return s.isEmpty ? "Untitled" : s
    }

    /// "Photo.png", then "Photo 2.png", "Photo 3.png"...
    static func uniqueName(_ name: String, taken: Set<String>) -> String {
        let clean = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        guard taken.contains(clean.lowercased()) else { return clean }
        let base = (clean as NSString).deletingPathExtension, ext = (clean as NSString).pathExtension
        var n = 2
        while true {
            let candidate = ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)"
            if !taken.contains(candidate.lowercased()) { return candidate }
            n += 1
        }
    }
}
