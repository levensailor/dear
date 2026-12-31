import Foundation

/// Mirrors notes in a Skills integration with `~/.agents/skills/<name>/` on the Mac, including scripts, references, and assets.
@MainActor
enum SkillsSync {
    static let scaffoldName = "new_skill"
    static let defaultIcon = "file-text"

    /// "Skills" and "Skills 2" are the skills integration, even before this device has a config for them.
    static func isSkillRoot(_ folder: String) -> Bool {
        folder.range(of: #"^Skills(?: \d+)?$"#, options: .regularExpression) != nil
    }

    static func isSkillTree(_ folder: String) -> Bool {
        guard let top = folder.split(separator: "/").first else { return false }
        return isSkillRoot(String(top))
    }

    /// Writes one front-matter field, adding a fence when the file has none.
    static func withField(_ body: String, _ key: String, _ value: String) -> String {
        let line = "\(key): \(value)"
        let pattern = #"\A---\r?\n[\s\S]*?\r?\n---"#
        guard let range = body.range(of: pattern, options: .regularExpression) else {
            return "---\n\(line)\n---\n\n\(body)"
        }
        var block = String(body[range])
        let fieldPattern = "(?m)^\(NSRegularExpression.escapedPattern(for: key)):[ \\t]*.*$"
        if block.range(of: fieldPattern, options: .regularExpression) != nil {
            block = block.replacingOccurrences(of: fieldPattern, with: line, options: .regularExpression)
        } else if let start = block.range(of: "---\r\n") ?? block.range(of: "---\n") {
            block.insert(contentsOf: line + "\n", at: start.upperBound)
        }
        return block + body[range.upperBound...]
    }

    /// Writes `icon:` into the skill's front matter, adding a fence when the file has none.
    static func withIcon(_ body: String, _ icon: String) -> String {
        withField(body, "icon", icon)
    }

    /// A folder name already on disk. Hyphens stay, so `oauth-expert` is not renamed to `oauth_expert`.
    nonisolated static func folderName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "." || trimmed == ".." || trimmed.contains("/") || trimmed.contains("\\") { return "" }
        if trimmed.contains(where: \.isWhitespace) { return slug(trimmed) }
        return String(trimmed.prefix(200))
    }

    /// The note for an installed skill. A new note takes the subdirectory as its name, and a missing icon becomes the default.
    static func adopting(directory: String, text: String, stampName: Bool = false) -> String {
        var body = text
        if stampName {
            if field("name", in: body) != directory { body = withField(body, "name", directory) }
        } else if field("name", in: body) == nil, !hasKey("name", in: body) {
            body = withField(body, "name", directory)
        }
        if field("icon", in: body) == nil, !hasKey("icon", in: body) {
            body = withIcon(body, defaultIcon)
        }
        return body
    }

    private static func hasKey(_ key: String, in body: String) -> Bool {
        guard let range = body.range(of: #"\A---\r?\n[\s\S]*?\r?\n---"#, options: .regularExpression) else { return false }
        let pattern = "(?m)^\(NSRegularExpression.escapedPattern(for: key)):"
        return body[range].range(of: pattern, options: .regularExpression) != nil
    }

    /// "research and analysis" becomes the folder `research_and_analysis`.
    nonisolated static func slug(_ name: String) -> String {
        let cleaned = name.lowercased().map { ch -> Character in
            ch.isLetter || ch.isNumber ? ch : "_"
        }
        let slug = String(cleaned).split(separator: "_").joined(separator: "_")
        return String(slug.prefix(80))
    }

    nonisolated static func field(_ key: String, in body: String) -> String? {
        guard let block = body.range(of: #"\A---\r?\n([\s\S]*?)\r?\n---"#, options: .regularExpression) else { return nil }
        let start = body.index(block.lowerBound, offsetBy: body[block.lowerBound...].hasPrefix("---\r\n") ? 5 : 4)
        let lines = body[start..<block.upperBound].split(whereSeparator: \.isNewline).dropLast()
        let prefix = key + ":"
        for line in lines {
            let text = String(line)
            guard text.hasPrefix(prefix) else { continue }
            var value = text.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
            if (value.hasPrefix("\"") && value.hasSuffix("\"") && value.count >= 2) || (value.hasPrefix("'") && value.hasSuffix("'") && value.count >= 2) {
                value = String(value.dropFirst().dropLast())
            }
            if value.isEmpty || value == ">" || value == "|" { return nil }
            return String(value)
        }
        return nil
    }

    enum Mark: Equatable { case icon(String), glyph(String) }

    static func mark(in body: String) -> Mark? {
        guard let icon = field("icon", in: body) else { return nil }
        if FolderIcons.byID[icon] != nil { return .icon(icon) }
        if icon.count <= 2 { return .glyph(icon) }
        return nil
    }

    static func scaffold(named name: String, title: String? = nil) -> String {
        let heading = title ?? name.replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ").capitalized
        return """
        ---
        name: \(name)
        description: >
          Describe what this skill accomplishes, when an agent
          should use it, and which tasks should trigger it.
        metadata:
          author: ""
          version: "1.0.0"
        ---

        # \(heading)

        ## Objective

        Describe the purpose and desired outcome of this skill.

        ## When to Use

        - Describe a relevant use case.
        - Describe another triggering scenario.

        ## When Not to Use

        - Describe scenarios outside the scope of this skill.

        ## Inputs

        - Required input.
        - Optional input.
        - Environmental prerequisites.

        ## Instructions

        1. Inspect the available context.
        2. Validate required inputs.
        3. Perform the primary workflow.
        4. Verify the results.
        5. Generate the expected output.

        ## Constraints

        - Follow existing project conventions.
        - Do not make assumptions about missing information.
        - Obtain approval before destructive operations.
        - Do not expose credentials or sensitive information.

        ## Output Format

        Describe the expected deliverable, structure,
        format and level of detail.

        ## Supporting Resources

        Load these resources only when necessary:

        - `references/guidelines.md`
        - `assets/template.md`
        - `scripts/validate.py`

        ## Completion Criteria

        - All required inputs have been processed.
        - The output conforms to the expected format.
        - Results have been validated.
        - Limitations and errors have been reported.
        """
    }

    #if os(macOS)
    struct Handle {
        let root: URL
        let stop: () -> Void
    }

    struct AccessError: LocalizedError {
        var errorDescription: String? { "Dear needs permission to read and write ~/.agents/skills." }
    }

    static var root: URL {
        URL(fileURLWithPath: home, isDirectory: true)
            .appendingPathComponent(".agents/skills", isDirectory: true)
    }

    /// The skills directory Dear can use. A saved folder choice wins. Otherwise the sandbox exception is tried, and a failure asks the user to choose the folder.
    static func open(_ config: IntegrationConfig) throws -> Handle {
        if let data = config.bookmark {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: data, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &stale) {
                let started = url.startAccessingSecurityScopedResource()
                if canUse(url, create: false) {
                    return Handle(root: url, stop: { if started { url.stopAccessingSecurityScopedResource() } })
                }
                if started { url.stopAccessingSecurityScopedResource() }
            }
        }
        if canUse(root, create: true) { return Handle(root: root, stop: {}) }
        throw AccessError()
    }

    static func skillCount(bookmark: Data?) throws -> Int {
        var probe = IntegrationConfig(kind: .skills, name: "Skills", folder: "Skills")
        probe.bookmark = bookmark
        let handle = try open(probe)
        defer { handle.stop() }
        return try directories(in: handle.root).filter {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent("SKILL.md").path)
        }.count
    }

    private static func canUse(_ url: URL, create: Bool) -> Bool {
        let fm = FileManager.default
        if create && !fm.fileExists(atPath: url.path) {
            guard (try? fm.createDirectory(at: url, withIntermediateDirectories: true)) != nil else { return false }
        }
        return (try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) != nil
    }

    nonisolated private static func directories(in root: URL) throws -> [URL] {
        try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]).filter {
            (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        }
    }

    private static var home: String {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir { return String(cString: dir) }
        return NSHomeDirectory()
    }

    /// One skill's SKILL.md as it is on disk.
    private struct Installed: Sendable {
        var text: String
        var modified: Date
    }

    /// Every SKILL.md under `root`, by skill name. This runs while Skills is open, so it stays off the main thread.
    nonisolated private static func installed(in root: URL) throws -> [String: Installed] {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        var found: [String: Installed] = [:]
        for dir in try directories(in: root) {
            let name = folderName(dir.lastPathComponent)
            guard !name.isEmpty else { continue }
            let file = dir.appendingPathComponent("SKILL.md")
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            let modified = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            found[name] = Installed(text: text, modified: modified)
        }
        return found
    }

    static func reconcile(config: IntegrationConfig, notes: NoteStore, integrations: IntegrationStore) async throws {
        let handle = try open(config)
        defer { handle.stop() }
        let root = handle.root
        let fm = FileManager.default
        let onDisk = try await Task.detached(priority: .utility) { try SkillsSync.installed(in: root) }.value
        // Skills may have been removed from Integrations while the files were being read.
        guard integrations.config(config.id) != nil else { return }
        let linked = integrations.links.filter { $0.value.integration == config.id }
        for (name, skill) in onDisk {
            let text = skill.text
            let body = adopting(directory: name, text: text)
            let id = linked.first(where: { $0.value.externalID == name })?.key ?? notes.notes.first { note in
                guard note.folder == config.folder, !note.isTrashed else { return false }
                if integrations.links[note.id]?.externalID == name { return true }
                if field("name", in: notes.currentBody(note.id)) == name { return true }
                let file = ((note.path as NSString).lastPathComponent as NSString).deletingPathExtension
                return file == name
            }?.id
            if let id {
                // The file wins only when it changed after the note. Otherwise a logo just set on the note is
                // replaced by the previous SKILL.md, which still has the default icon.
                let fileIsNewer = skill.modified.timeIntervalSince(notes.note(id)?.modified ?? .distantPast) > 1
                if fileIsNewer && notes.currentBody(id) != body && !notes.isEditing(id) { notes.replaceBody(id, with: body) }
                if integrations.links[id]?.externalID != name {
                    integrations.setLink(id, ExternalLink(integration: config.id, externalID: name, target: root.appendingPathComponent(name).path))
                }
            } else if let id = notes.createNamed(in: config.folder, body: adopting(directory: name, text: text, stampName: true), name: name) {
                integrations.setLink(id, ExternalLink(integration: config.id, externalID: name, target: root.appendingPathComponent(name).path))
            }
        }
        let owned = notes.notes.filter { $0.folder == config.folder && !$0.isTrashed }
        for note in owned {
            let text = notes.currentBody(note.id)
            let fromFile = folderName(field("name", in: text) ?? "")
            let linkedName = folderName(integrations.links[note.id]?.externalID ?? "")
            let derived = !fromFile.isEmpty ? fromFile : (!linkedName.isEmpty ? linkedName : folderName(note.title))
            let name = derived.isEmpty ? scaffoldName : derived
            let body = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? scaffold(named: name) : text
            let dir = root.appendingPathComponent(name, isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let file = dir.appendingPathComponent("SKILL.md")
            if onDisk[name]?.text != body {
                try body.write(to: file, atomically: true, encoding: .utf8)
                if body != text && !notes.isEditing(note.id) { notes.replaceBody(note.id, with: body) }
            }
            if integrations.links[note.id]?.externalID != name {
                integrations.setLink(note.id, ExternalLink(integration: config.id, externalID: name, target: dir.path))
            }
            try reconcileFiles(name: name, dir: dir, config: config, notes: notes)
        }
    }

    /// Companion files under the skill folder, kept as notes so iPhone and the web can open them.
    private static func reconcileFiles(name: String, dir: URL, config: IntegrationConfig, notes: NoteStore) throws {
        let fm = FileManager.default
        let disk = diskFiles(in: dir)
        let skill = notes.notes.first { note in
            guard note.folder == config.folder, !note.isTrashed else { return false }
            let file = ((note.path as NSString).lastPathComponent as NSString).deletingPathExtension
            return file == name || SkillsSync.field("name", in: notes.currentBody(note.id)) == name
        }
        let companions = skill.map { SkillFiles.companions(of: $0, body: notes.currentBody($0.id), in: notes.notes) } ?? notes.notes.filter {
            !$0.isTrashed && $0.folder.hasPrefix("\(config.folder)/\(name)")
        }
        var seen = Set<String>()
        for file in disk {
            seen.insert(file.relative)
            let place = SkillFiles.notePath(root: config.folder, skill: name, relative: file.relative)
            if let note = companions.first(where: { SkillFiles.relativePath($0) == file.relative && !$0.isTrashed }) {
                let fileIsNewer = file.modified.timeIntervalSince(note.modified) > 1
                if fileIsNewer && notes.currentBody(note.id) != file.body && !notes.isEditing(note.id) {
                    notes.replaceBody(note.id, with: file.body)
                } else if notes.currentBody(note.id) != file.body && !notes.isEditing(note.id) {
                    try SkillFiles.data(from: notes.currentBody(note.id)).write(to: dir.appendingPathComponent(file.relative), options: .atomic)
                }
            } else if notes.createNamed(in: place.folder, body: file.body, name: place.base) != nil {
                continue
            }
        }
        for note in companions where !note.isTrashed {
            let relative = SkillFiles.relativePath(note)
            guard SkillFiles.validRelative(relative), relative != "SKILL.md" else { continue }
            let target = dir.appendingPathComponent(relative)
            if !seen.contains(relative) {
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try SkillFiles.data(from: notes.currentBody(note.id)).write(to: target, options: .atomic)
            }
        }
        for note in notes.notes where note.isTrashed && note.folder.hasPrefix("\(config.folder)/\(name)") {
            let relative = SkillFiles.relativePath(note)
            let target = dir.appendingPathComponent(relative)
            if fm.fileExists(atPath: target.path) { try? fm.removeItem(at: target) }
        }
    }

    private struct DiskFile {
        var relative: String
        var body: String
        var modified: Date
    }

    private static func diskFiles(in dir: URL) -> [DiskFile] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: dir, includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles]) else { return [] }
        var found: [DiskFile] = []
        var total = 0
        let prefix = dir.path.hasSuffix("/") ? dir.path : dir.path + "/"
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey, .isSymbolicLinkKey])
            if values?.isSymbolicLink == true { enumerator.skipDescendants(); continue }
            guard values?.isRegularFile == true else { continue }
            guard url.path.hasPrefix(prefix) else { continue }
            let relative = String(url.path.dropFirst(prefix.count))
            if relative == "SKILL.md" || !SkillFiles.validRelative(relative) { continue }
            guard let data = try? Data(contentsOf: url) else { continue }
            let body = SkillFiles.body(from: data)
            total += data.count
            found.append(DiskFile(relative: relative, body: body, modified: values?.contentModificationDate ?? .distantPast))
            if found.count >= SkillFiles.fileLimit || total >= SkillFiles.byteLimit { break }
        }
        return found
    }

    /// The skills folder as MCP agents see it. A skill whose only Dear note is in the Trash stays hidden even if its
    /// folder hasn't been removed yet.
    static func agentCatalog(notes: NoteStore, integrations: IntegrationStore) -> (catalog: SkillCatalog, stop: () -> Void)? {
        let configs = integrations.configs.filter { $0.kind == .skills }
        guard let config = configs.first, let handle = try? open(config) else { return nil }
        let ids = Set(configs.map(\.id))
        var live = Set<String>(), trashed = Set<String>()
        for (id, link) in integrations.links where ids.contains(link.integration) {
            guard let note = notes.note(id) else { continue }
            if note.isTrashed { trashed.insert(link.externalID) } else { live.insert(link.externalID) }
        }
        return (SkillCatalog(root: handle.root, hidden: trashed.subtracting(live)), handle.stop)
    }

    static func remove(_ name: String, config: IntegrationConfig) {
        guard let handle = try? open(config) else { return }
        defer { handle.stop() }
        let dir = handle.root.appendingPathComponent(name, isDirectory: true)
        let prefix = handle.root.path.hasSuffix("/") ? handle.root.path : handle.root.path + "/"
        guard dir.path.hasPrefix(prefix) else { return }
        try? FileManager.default.removeItem(at: dir)
    }
    #else
    static func reconcile(config: IntegrationConfig, notes: NoteStore, integrations: IntegrationStore) async throws {}
    static func remove(_ name: String) {}
    #endif
}
