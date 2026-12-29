import Foundation

/// Model Context Protocol over JSON-RPC: the requests an agent sends Dear's local server, and the answers.
/// Transport lives in `AgentServer`; this part is plain data in, data out.
@MainActor
enum MCPTools {
    static let serverName = "dear"
    static let latestProtocol = "2025-06-18"
    static let supportedProtocols: Set<String> = ["2025-06-18", "2025-03-26", "2024-11-05"]
    static let instructions = """
        Dear is the person's markdown notes app. Search, then read a note before editing it. \
        Detected secrets (passwords, keys, codes) appear as [redacted …] and are never sent; text around them can't be \
        matched for edits. Every edit takes the version from your latest read and fails if the note changed since, \
        so read again and retry. Dear keeps the previous text as a version the person can restore. \
        The person's agent skills are served as skill:// resources: skills/list names them, and resources/read reads \
        SKILL.md and the files beside it.
        """
    /// Listings change whenever a note or skill does, so clients shouldn't hold them, and they are this person's alone.
    static let cacheHints: [String: Any] = ["resultType": "complete", "ttlMs": 0, "cacheScope": "private"]

    struct Context {
        let actions: NoteActions
        let allowWrites: Bool
        let appVersion: String
        /// The skills folder for this request, or nil when no Skills integration is set up on this Mac.
        var skills: SkillCatalog? = nil
    }

    // MARK: JSON-RPC

    /// The reply to one message or a batch; nil when nothing needs an answer (notifications and responses).
    static func respond(to message: Any, _ context: Context) -> Any? {
        if let batch = message as? [Any] {
            let replies = batch.compactMap { respond(to: $0, context) }
            return replies.isEmpty ? nil : replies
        }
        guard let request = message as? [String: Any] else { return failure(id: NSNull(), code: -32600, "Invalid request") }
        guard let method = request["method"] as? String else {
            if request["id"] == nil || request["result"] != nil || request["error"] != nil { return nil }
            return failure(id: request["id"] ?? NSNull(), code: -32600, "Invalid request")
        }
        guard let id = request["id"] else { return nil }
        let params = request["params"] as? [String: Any] ?? [:]
        switch method {
        case "initialize":
            let asked = params["protocolVersion"] as? String ?? latestProtocol
            return success(id: id, [
                "protocolVersion": supportedProtocols.contains(asked) ? asked : latestProtocol,
                "capabilities": [
                    "tools": ["listChanged": false],
                    "resources": ["listChanged": false, "subscribe": false],
                    "extensions": [SkillCatalog.extensionID: ["directoryRead": true]],
                ],
                "serverInfo": ["name": serverName, "title": "Dear", "version": context.appVersion],
                "instructions": instructions,
            ])
        case "ping":
            return success(id: id, [:])
        case "tools/list":
            return success(id: id, ["tools": tools(allowWrites: context.allowWrites)])
        case "tools/call":
            guard let name = params["name"] as? String, toolNames(allowWrites: context.allowWrites).contains(name) else {
                return failure(id: id, code: -32602, "Unknown tool: \(params["name"] as? String ?? "")")
            }
            return success(id: id, call(name, params["arguments"] as? [String: Any] ?? [:], context))
        case "skills/list":
            return success(id: id, cached(["skills": context.skills?.list() ?? []]))
        case "resources/list":
            return success(id: id, cached(["resources": context.skills?.resources() ?? []]))
        case "resources/templates/list":
            return success(id: id, cached(["resourceTemplates": [Any]()]))
        case "skills/get", "resources/read", "resources/directory/read":
            let uri = params["uri"] as? String ?? ""
            guard let skills = context.skills else { return failure(id: id, code: -32602, "No skill resource is served at \(uri)") }
            do {
                switch method {
                case "skills/get": return success(id: id, cached(["skill": try skills.entry(uri: uri)]))
                case "resources/read": return success(id: id, cached(["contents": [try skills.read(uri)]]))
                default: return success(id: id, cached(["resources": try skills.children(uri)]))
                }
            } catch {
                return failure(id: id, code: -32602, error.localizedDescription)
            }
        default:
            return failure(id: id, code: -32601, "Method not found: \(method)")
        }
    }

    private static func cached(_ result: [String: Any]) -> [String: Any] {
        result.merging(cacheHints) { a, _ in a }
    }

    private static func success(id: Any, _ result: [String: Any]) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id, "result": result]
    }

    static func failure(id: Any, code: Int, _ message: String) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]]
    }

    // MARK: Tools

    static let readTools = ["search_notes", "list_notes", "list_folders", "read_note", "read_section"]
    static let writeTools = ["create_note", "append_to_note", "replace_section", "str_replace"]

    static func toolNames(allowWrites: Bool) -> [String] { allowWrites ? readTools + writeTools : readTools }

    private static func schema(_ properties: [String: [String: Any]], required: [String] = []) -> [String: Any] {
        var s: [String: Any] = ["type": "object", "properties": properties, "additionalProperties": false]
        if !required.isEmpty { s["required"] = required }
        return s
    }

    private static let noteKey: [String: [String: Any]] = [
        "id": ["type": "string", "description": "The note's id from search_notes or read_note."],
        "title": ["type": "string", "description": "The note's title, when you don't have its id."],
    ]

    private static func with(_ base: [String: [String: Any]], _ extra: [String: [String: Any]]) -> [String: [String: Any]] {
        base.merging(extra) { a, _ in a }
    }

    private static let listFilters: [String: [String: Any]] = [
        "folder": ["type": "string", "description": "Only notes in this folder or its subfolders."],
        "tag": ["type": "string", "description": "Only notes with this tag, with or without #."],
        "include_boards": ["type": "boolean", "description": "Also include integration boards such as Songs and Kanban (default false)."],
        "limit": ["type": "integer", "minimum": 1, "maximum": NoteActions.maxResults, "description": "At most this many notes (default 20)."],
    ]

    private static let versionField: [String: Any] = ["type": "string", "description": "The version from your latest read_note or read_section."]

    static func tools(allowWrites: Bool) -> [[String: Any]] {
        let read: [String: Any] = ["readOnlyHint": true, "openWorldHint": false]
        let write: [String: Any] = ["readOnlyHint": false, "destructiveHint": false, "openWorldHint": false]
        var list: [[String: Any]] = [
            ["name": "search_notes", "title": "Search notes",
             "description": "Finds notes whose title or text contains the query, pinned first, then newest, with a short snippet. "
                + "An empty query lists the most recent notes. Trashed notes are never included.",
             "inputSchema": schema(with(listFilters, ["query": ["type": "string", "description": "Text to find. Matching ignores case."]])),
             "annotations": read],
            ["name": "list_notes", "title": "List notes",
             "description": "Notes newest first, optionally only one folder or tag. Trashed notes are never included, and "
                + "integration boards (Songs, Lightr, Inspiration, Kanban, House, Countdown, Mind Map, Accounts) only with include_boards.",
             "inputSchema": schema(listFilters), "annotations": read],
            ["name": "list_folders", "title": "List folders",
             "description": "Every folder with the number of notes in it, including subfolders.",
             "inputSchema": schema([:]), "annotations": read],
            ["name": "read_note", "title": "Read a note",
             "description": "The note's markdown, its headings, and its version. Detected secrets are replaced with [redacted …].",
             "inputSchema": schema(noteKey), "annotations": read],
            ["name": "read_section", "title": "Read a section",
             "description": "One heading and the text under it, up to the next heading at the same level or above.",
             "inputSchema": schema(with(noteKey, ["heading": ["type": "string", "description": "The heading text, with or without #."]]), required: ["heading"]),
             "annotations": read],
        ]
        guard allowWrites else { return list }
        list += [
            ["name": "create_note", "title": "Create a note",
             "description": "Creates a markdown note. It goes in Inbox unless you name a folder.",
             "inputSchema": schema([
                "title": ["type": "string"],
                "body": ["type": "string", "description": "Markdown. A leading # heading becomes the title."],
                "folder": ["type": "string", "description": "Folder path such as Work/Projects. Integration folders are refused."],
             ], required: ["title"]), "annotations": write],
            ["name": "append_to_note", "title": "Append to a note",
             "description": "Adds markdown at the end of the note. A list item added under a list joins it.",
             "inputSchema": schema(with(noteKey, ["text": ["type": "string"], "version": versionField]), required: ["text"]),
             "annotations": write],
            ["name": "replace_section", "title": "Replace a section",
             "description": "Replaces the text under a heading and keeps the heading. Refused when that text holds a secret Dear hid.",
             "inputSchema": schema(with(noteKey, ["heading": ["type": "string"], "content": ["type": "string"], "version": versionField]),
                                   required: ["heading", "content", "version"]),
             "annotations": write],
            ["name": "str_replace", "title": "Replace text",
             "description": "Replaces one exact passage. `old` must appear exactly once in the note.",
             "inputSchema": schema(with(noteKey, ["old": ["type": "string"], "new": ["type": "string"], "version": versionField]),
                                   required: ["old", "new", "version"]),
             "annotations": write],
        ]
        return list
    }

    private static let dates: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static func summary(_ n: LibraryNote) -> [String: Any] {
        var s: [String: Any] = ["id": n.id.uuidString, "title": n.title, "folder": n.folder, "modified": dates.string(from: n.modified)]
        if !n.tags.isEmpty { s["tags"] = n.tags }
        return s
    }

    private static func reading(_ r: NoteReading, sectionOnly: Bool) -> [String: Any] {
        var out = summary(r.note)
        out["version"] = r.version
        out[sectionOnly ? "section" : "markdown"] = r.text
        if r.redactions > 0 { out["redacted"] = r.redactions }
        if !sectionOnly { out["headings"] = r.headings.map { String(repeating: "#", count: $0.level) + " " + $0.title } }
        return out
    }

    private static func string(_ args: [String: Any], _ key: String) -> String? { args[key] as? String }

    static func call(_ name: String, _ args: [String: Any], _ context: Context) -> [String: Any] {
        let actions = context.actions
        do {
            let payload: Any
            switch name {
            case "search_notes", "list_notes":
                let limit = (args["limit"] as? NSNumber)?.intValue ?? 20
                let query = name == "search_notes" ? string(args, "query") ?? "" : ""
                payload = actions.search(query, folder: string(args, "folder"), tag: string(args, "tag"),
                                         includeBoards: args["include_boards"] as? Bool ?? false, limit: limit).map { n -> [String: Any] in
                    var s = summary(n)
                    s["snippet"] = n.snippet
                    return s
                }
            case "list_folders":
                payload = actions.folders().map { ["folder": $0.folder, "notes": $0.notes] as [String: Any] }
            case "read_note":
                let note = try actions.resolve(id: string(args, "id"), title: string(args, "title"))
                let read = try actions.read(note)
                payload = reading(read, sectionOnly: false)
            case "read_section":
                let note = try actions.resolve(id: string(args, "id"), title: string(args, "title"))
                let read = try actions.readSection(note, heading: string(args, "heading") ?? "")
                payload = reading(read, sectionOnly: true)
            case "create_note":
                let note = try actions.create(title: string(args, "title") ?? "", body: string(args, "body") ?? "", folder: string(args, "folder"))
                var s = summary(note)
                if let body = actions.library.body(note.id) { s["version"] = NoteEdits.version(body) }
                payload = s
            case "append_to_note":
                let note = try actions.resolve(id: string(args, "id"), title: string(args, "title"))
                let version = try actions.append(string(args, "text") ?? "", to: note, version: string(args, "version"))
                payload = ["id": note.id.uuidString, "version": version]
            case "replace_section":
                let note = try actions.resolve(id: string(args, "id"), title: string(args, "title"))
                let version = try actions.replaceSection(string(args, "heading") ?? "", in: note,
                                                         with: string(args, "content") ?? "", version: string(args, "version") ?? "")
                payload = ["id": note.id.uuidString, "version": version]
            case "str_replace":
                let note = try actions.resolve(id: string(args, "id"), title: string(args, "title"))
                let version = try actions.replace(string(args, "old") ?? "", with: string(args, "new") ?? "",
                                                  in: note, version: string(args, "version") ?? "")
                payload = ["id": note.id.uuidString, "version": version]
            default:
                throw NoteEditError.readOnly("Unknown tool \(name).")
            }
            return ["content": [["type": "text", "text": json(payload)]], "isError": false]
        } catch {
            return ["content": [["type": "text", "text": error.localizedDescription]], "isError": true]
        }
    }

    static func json(_ value: Any) -> String {
        guard JSONSerialization.isValidJSONObject(value),
              let data = try? JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) else { return "null" }
        return String(decoding: data, as: UTF8.self)
    }
}
