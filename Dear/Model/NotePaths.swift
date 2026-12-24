import Foundation

/// Path and name rules shared by the note store and sync. The web mirrors these in `web/src/library.ts`.
enum NotePaths {
    static let trashFolder = "_Trash"

    /// A note under the Trash folder. Only the top-level `_Trash/` counts.
    static func isTrashed(_ path: String) -> Bool { path.hasPrefix(trashFolder + "/") }

    /// An integration's folder name. Folders synced before a name was reserved are dropped instead of failing the list.
    static func isReservedFolder(_ name: String) -> Bool {
        name.range(of: #"^(?:Skills|GitHub|GitLab|Dev|Accounts|Bookmarks|Raindrop|House|Top 10|Gifts|Songs|Lightr|Inspiration|Prompts|_Trash)(?: \d+)?$"#, options: .regularExpression) != nil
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

    /// An attachment name not in `taken` (lowercased): "Photo.png", then "Photo 2.png", "Photo 3.png"...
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
