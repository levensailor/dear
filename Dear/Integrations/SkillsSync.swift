import Foundation

/// Mirrors notes in a Skills integration with `~/.agents/skills/<name>/SKILL.md` on the Mac.
@MainActor
enum SkillsSync {
    static let scaffoldName = "new-skill"

    static func slug(_ name: String) -> String {
        let cleaned = name.lowercased().map { ch -> Character in
            ch.isLetter || ch.isNumber ? ch : "-"
        }
        let slug = String(cleaned).split(separator: "-").joined(separator: "-")
        return slug.isEmpty ? scaffoldName : String(slug.prefix(80))
    }

    static func scaffold(named name: String) -> String {
        let title = name.replacingOccurrences(of: "-", with: " ").capitalized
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

        # \(title)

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
    static var root: URL {
        URL(fileURLWithPath: home, isDirectory: true)
            .appendingPathComponent(".agents/skills", isDirectory: true)
    }

    private static var home: String {
        if let pw = getpwuid(getuid()), let dir = pw.pointee.pw_dir { return String(cString: dir) }
        return NSHomeDirectory()
    }

    static func reconcile(config: IntegrationConfig, notes: NoteStore, integrations: IntegrationStore) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let dirs = (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles])) ?? []
        var onDisk: [String: String] = [:]
        for dir in dirs {
            guard (try? dir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
            let file = dir.appendingPathComponent("SKILL.md")
            guard let text = try? String(contentsOf: file, encoding: .utf8) else { continue }
            onDisk[dir.lastPathComponent] = text
        }
        let linked = integrations.links.filter { $0.value.integration == config.id }
        for (name, text) in onDisk {
            if let id = linked.first(where: { $0.value.externalID == name })?.key {
                let current = notes.currentBody(id)
                if current != text && !notes.isEditing(id) { notes.replaceBody(id, with: text) }
            } else if let id = notes.createNamed(in: config.folder, body: text) {
                integrations.setLink(id, ExternalLink(integration: config.id, externalID: name, target: root.appendingPathComponent(name).path))
            }
        }
        let owned = notes.notes.filter { $0.folder == config.folder && !$0.isTrashed }
        for note in owned {
            let name = integrations.links[note.id]?.externalID ?? slug(note.title)
            let text = notes.currentBody(note.id)
            let body = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? scaffold(named: name) : text
            let dir = root.appendingPathComponent(name, isDirectory: true)
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let file = dir.appendingPathComponent("SKILL.md")
            if onDisk[name] != body {
                try body.write(to: file, atomically: true, encoding: .utf8)
                if body != text && !notes.isEditing(note.id) { notes.replaceBody(note.id, with: body) }
            }
            if integrations.links[note.id]?.externalID != name {
                integrations.setLink(note.id, ExternalLink(integration: config.id, externalID: name, target: dir.path))
            }
        }
    }

    static func remove(_ name: String) {
        let dir = root.appendingPathComponent(name, isDirectory: true)
        guard dir.path.hasPrefix(root.path) else { return }
        try? FileManager.default.removeItem(at: dir)
    }
    #else
    static func reconcile(config: IntegrationConfig, notes: NoteStore, integrations: IntegrationStore) throws {}
    static func remove(_ name: String) {}
    #endif
}
