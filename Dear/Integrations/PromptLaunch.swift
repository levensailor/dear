#if os(macOS)
import AppKit
import Foundation

/// Writes ~/dev/<slug> with prompt.md, Cursor rules, a gitignored .env, and opens Cursor.
enum PromptLaunch {
    struct Failure: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    private static let gitignore = """
    .DS_Store
    .env
    .env.*
    !.env.example
    .venv/
    venv/
    __pycache__/
    *.pyc
    node_modules/
    .next/
    .vercel/
    dist/
    build/
    .build/
    logs/
    *.log
    """

    @MainActor
    static func run(title: String, prompt: String, config: [String: Any], secrets: PromptStore, noteID: UUID, identities: PromptCatalog.Identities) throws -> URL {
        let slug = slugify(PromptCatalog.string(config, "project_slug").isEmpty ? title : PromptCatalog.string(config, "project_slug"))
        guard !slug.isEmpty else { throw Failure(message: "Folder name is empty after removing unsupported characters.") }
        let root = try devRoot()
        let folder = root.appendingPathComponent(slug, isDirectory: true)
        if FileManager.default.fileExists(atPath: folder.path) {
            throw Failure(message: "\(folder.path) already exists. Pick another name.")
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try prompt.write(to: folder.appendingPathComponent("prompt.md"), atomically: true, encoding: .utf8)
        try gitignore.write(to: folder.appendingPathComponent(".gitignore"), atomically: true, encoding: .utf8)
        let rule = folder.appendingPathComponent(".cursor/rules/execute-prompt.mdc")
        try FileManager.default.createDirectory(at: rule.deletingLastPathComponent(), withIntermediateDirectories: true)
        try executeRule.write(to: rule, atomically: true, encoding: .utf8)
        let env = envFile(config: config, secrets: secrets, noteID: noteID, identities: identities)
        if !env.isEmpty {
            let path = folder.appendingPathComponent(".env")
            FileManager.default.createFile(atPath: path.path, contents: Data(env.utf8), attributes: [.posixPermissions: 0o600])
        }
        for args in [["init", "-b", "main"], ["add", "-A"], ["commit", "-m", "Initial prompt: \(title)"]] {
            _ = PromptIdentities.run(["git"] + args, cwd: folder, timeout: 60)
        }
        openCursor(folder)
        return folder
    }

    static func slugify(_ text: String) -> String {
        let folded = text.folding(options: .diacriticInsensitive, locale: .current).lowercased()
        let slug = folded.replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return String(slug.prefix(60)).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
    }

    @MainActor
    private static func devRoot() throws -> URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let dev = home.appendingPathComponent("dev", isDirectory: true)
        if FileManager.default.isWritableFile(atPath: home.path) || FileManager.default.fileExists(atPath: dev.path) {
            try? FileManager.default.createDirectory(at: dev, withIntermediateDirectories: true)
            if FileManager.default.isWritableFile(atPath: dev.path) { return dev }
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.directoryURL = home
        panel.message = "Dear needs access to ~/dev to launch a project."
        panel.prompt = "Allow"
        guard panel.runModal() == .OK, let url = panel.url else {
            throw Failure(message: "Dear cannot write ~/dev until you allow that folder.")
        }
        _ = url.startAccessingSecurityScopedResource()
        return url
    }

    @MainActor
    private static func envFile(config: [String: Any], secrets: PromptStore, noteID: UUID, identities: PromptCatalog.Identities) -> String {
        var lines: [String] = []
        for (group, field) in PromptCatalog.fields(PromptCatalog.catalog(for: identities)) {
            guard let env = field["env"] as? String, !env.isEmpty,
                  PromptCatalog.evaluate(group["visible_when"] as? [String: Any], config),
                  PromptCatalog.evaluate(field["visible_when"] as? [String: Any], config) else { continue }
            let key = field["key"] as? String ?? ""
            let value = field["kind"] as? String == "secret" ? secrets.secret(noteID: noteID, path: key) : PromptCatalog.string(config, key)
            guard !value.isEmpty else { continue }
            let line = "\(env)=\(quote(value))"
            if !lines.contains(line) { lines.append(line) }
        }
        for item in PromptCatalog.get(config, "env.vars") as? [[String: Any]] ?? [] {
            guard let name = item["name"] as? String, !name.isEmpty else { continue }
            let value = item["secret"] as? Bool == true ? secrets.secret(noteID: noteID, path: "env.\(name)") : (item["value"] as? String ?? "")
            guard !value.isEmpty else { continue }
            lines.removeAll { $0.hasPrefix("\(name)=") }
            lines.append("\(name)=\(quote(value))")
        }
        return lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n"
    }

    private static func quote(_ value: String) -> String {
        "\"\(value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: "\\n"))\""
    }

    private static func openCursor(_ folder: URL) {
        if let cli = PromptIdentities.which("cursor") {
            _ = PromptIdentities.run([cli, folder.path, folder.appendingPathComponent("prompt.md").path], timeout: 30)
            return
        }
        NSWorkspace.shared.open(folder)
        NSWorkspace.shared.open(folder.appendingPathComponent("prompt.md"))
    }

    private static let executeRule = """
    ---
    description: Execute prompt.md, the specification this project was launched with
    alwaysApply: true
    ---

    This workspace was created by Dear. `prompt.md` at the repository root is the specification.

    When a chat starts here without a more specific request, read `prompt.md` completely and execute it end to end:

    1. Plan the work from the Project configuration, UI design, and Instructions sections.
    2. Build it in small steps; run the tests and the app after each step.
    3. Commit after each meaningful change.
    4. Keep the documentation files listed in `prompt.md` up to date.

    Credentials and settings are in the gitignored `.env`. Read them from the environment; never print, hardcode, or commit them.
    """
}
#endif
