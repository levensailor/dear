import Foundation

/// Skill folders as notes: SKILL.md stays in the Skills folder, and every other file is a note under Skills/<skill>/.
enum SkillFiles {
    static let fileLimit = 512
    static let byteLimit = 16 << 20
    static let binaryMark = "dear-skill-binary:\n"

    struct File: Equatable {
        var relative: String
        var body: String
    }

    static func skillRoot(of folder: String) -> String {
        guard let top = folder.split(separator: "/").first.map(String.init),
              top.range(of: #"^Skills(?: \d+)?$"#, options: .regularExpression) != nil else { return "" }
        return top
    }

    static func isRootNote(_ note: Note) -> Bool {
        let root = skillRoot(of: note.folder)
        return !root.isEmpty && note.folder == root
    }

    static func isFileNote(_ note: Note) -> Bool {
        let root = skillRoot(of: note.folder)
        return !root.isEmpty && note.folder != root
    }

    static func keys(for note: Note, body: String) -> [String] {
        let file = ((note.path as NSString).lastPathComponent as NSString).deletingPathExtension
        let named = nameField(in: body) ?? ""
        return Array(Set([named, file].filter { !$0.isEmpty }))
    }

    static func diskName(_ note: Note) -> String {
        ((note.path as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    static func relativePath(_ note: Note) -> String {
        if isRootNote(note) { return "SKILL.md" }
        let root = skillRoot(of: note.folder)
        guard !root.isEmpty, note.folder.hasPrefix(root + "/") else { return "" }
        let rest = String(note.folder.dropFirst(root.count + 1))
        let skill = rest.split(separator: "/").first.map(String.init) ?? ""
        let inside = rest.dropFirst(skill.count).drop(while: { $0 == "/" })
        let name = diskName(note)
        return inside.isEmpty ? name : "\(inside)/\(name)"
    }

    static func companions(of skill: Note, body: String, in notes: [Note]) -> [Note] {
        guard isRootNote(skill) else { return [] }
        let keys = Set(keys(for: skill, body: body).map { $0.lowercased() })
        let root = skill.folder
        return notes.filter { note in
            guard note.id != skill.id, note.folder.hasPrefix(root + "/") else { return false }
            let skillFolder = String(note.folder.dropFirst(root.count + 1)).split(separator: "/").first.map(String.init) ?? ""
            return keys.contains(skillFolder.lowercased())
        }
    }

    static func notePath(root: String, skill: String, relative: String) -> (folder: String, base: String) {
        if relative == "SKILL.md" { return (root, skill) }
        var parts = relative.split(separator: "/").map(String.init)
        let base = parts.popLast() ?? "file"
        return (([root, skill] + parts).joined(separator: "/"), base)
    }

    static func entries(files: [String], folder: String) -> [(name: String, path: String, directory: Bool)] {
        let prefix = folder.isEmpty ? "" : folder + "/"
        var seen: [String: Bool] = [:]
        for file in files {
            if !folder.isEmpty && file != folder && !file.hasPrefix(prefix) { continue }
            let rest = folder.isEmpty ? file : String(file.dropFirst(prefix.count))
            guard !rest.isEmpty else { continue }
            let name = rest.split(separator: "/").first.map(String.init) ?? ""
            guard !name.isEmpty else { continue }
            let directory = rest.contains("/")
            if seen[name] == nil || directory { seen[name] = directory || seen[name] == true }
        }
        return seen.map { (name: $0.key, path: folder.isEmpty ? $0.key : "\(folder)/\($0.key)", directory: $0.value) }
            .sorted { a, b in
                if a.directory != b.directory { return a.directory && !b.directory }
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
    }

    static func isBinary(_ body: String) -> Bool { body.hasPrefix(binaryMark) }

    static func binaryBody(_ data: Data) -> String {
        binaryMark + data.base64EncodedString()
    }

    static func binaryData(_ body: String) -> Data? {
        guard isBinary(body) else { return nil }
        return Data(base64Encoded: String(body.dropFirst(binaryMark.count)).filter { !$0.isWhitespace })
    }

    static func isImage(_ name: String) -> Bool {
        name.range(of: #"\.(png|jpe?g|gif|webp|bmp|ico)$"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static let templateFiles: [File] = [
        File(relative: "references/guidelines.md", body: "# Guidelines\n\nAdd reference material this skill should load only when needed.\n"),
        File(relative: "assets/template.md", body: "# Template\n\nReplace this with a template the skill fills in.\n"),
        File(relative: "scripts/validate.py", body: "#!/usr/bin/env python3\n\"\"\"Validate this skill's output.\"\"\"\n\n\ndef main() -> None:\n    print(\"ok\")\n\n\nif __name__ == \"__main__\":\n    main()\n"),
    ]

    static func validSegment(_ part: String) -> Bool {
        !part.isEmpty && !part.hasPrefix(".") && !part.contains("/") && !part.contains("\\") && !part.contains("\0") && part != ".."
    }

    static func validRelative(_ relative: String) -> Bool {
        let parts = relative.split(separator: "/").map(String.init)
        return !parts.isEmpty && parts.allSatisfy(validSegment)
    }

    static func body(from data: Data) -> String {
        if let text = String(data: data, encoding: .utf8) { return text }
        return binaryBody(data)
    }

    static func data(from body: String) -> Data {
        binaryData(body) ?? Data(body.utf8)
    }

    static func nameField(in body: String) -> String? {
        guard let block = body.range(of: #"\A---\r?\n([\s\S]*?)\r?\n---"#, options: .regularExpression) else { return nil }
        let start = body.index(block.lowerBound, offsetBy: body[block.lowerBound...].hasPrefix("---\r\n") ? 5 : 4)
        for line in body[start..<block.upperBound].split(whereSeparator: \.isNewline).dropLast() {
            let text = String(line)
            guard text.hasPrefix("name:") else { continue }
            var value = text.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if (value.hasPrefix("\"") && value.hasSuffix("\"") && value.count >= 2) || (value.hasPrefix("'") && value.hasSuffix("'") && value.count >= 2) {
                value = String(value.dropFirst().dropLast())
            }
            if value.isEmpty || value == ">" || value == "|" { return nil }
            return String(value)
        }
        return nil
    }
}
