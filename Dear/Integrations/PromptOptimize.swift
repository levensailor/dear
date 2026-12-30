import Foundation

/// Rewrites Instructions with the chosen model. CLI routes use a local login; API routes use a saved key.
enum PromptOptimize {
    struct Failure: LocalizedError {
        var message: String
        var errorDescription: String? { message }
    }

    static let instructions = """
    You rewrite prompts for autonomous coding agents.

    Below is a prompt with sections Project configuration, UI design, Instructions, and Context, followed by REFERENCE CONTEXT
    (API documentation and example code chosen for this project's build, data, runtime, access, and quality gates).

    Rewrite only the Instructions so an agent can execute them top to bottom:
    - Keep every requirement and opinion the author stated. Do not invent features.
    - Ground each step in the reference context: name the concrete libraries, endpoints, files, and commands it shows.
    - Make deliverables and acceptance checks specific and testable.
    - Remove filler and repetition. Use short markdown headings and bullet lists.
    - Leave out Project configuration, UI design, and Context; the app appends them again.
    - Reply with the rewritten Instructions markdown only. No preamble and no closing remarks.

    --- PROMPT ---

    """

    static func run(compiled: String, config: [String: Any]) async throws -> String {
        let modelID = PromptCatalog.string(config, "model.model_id")
        guard !modelID.isEmpty else { throw Failure(message: "Pick a model on the Optimize button first.") }
        let message = instructions + compiled + "\n\n--- REFERENCE CONTEXT ---\n\n" + reference(config)
        let text = try await send(message, modelID: modelID)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw Failure(message: "The model returned an empty reply.")
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func key(for route: String) -> String {
        let mapped = route == "openai" ? "openai" : route
        if AICredentialSync.providers.contains(mapped) { return AICredentialSync.key(mapped) }
        return Keychain.get("dear.prompt.\(route)") ?? ""
    }

    static func saveKey(_ value: String, route: String) {
        if AICredentialSync.providers.contains(route) {
            Task { @MainActor in AICredentialSync.save(value, provider: route) }
            return
        }
        if value.isEmpty { Keychain.delete("dear.prompt.\(route)") }
        else { Keychain.set(value, for: "dear.prompt.\(route)") }
    }

    static func send(_ message: String, modelID: String) async throws -> String {
        let split = PromptAI.split(modelID)
        switch split.route {
        case "claude", "codex", "gemini", "grok", "agent", "kilocli":
            return try runCLI(route: split.route, model: split.model, message: message)
        case "anthropic":
            return try await anthropic(message, model: split.model)
        case "openai":
            return try await openai(message, model: split.model)
        case "google":
            return try await google(message, model: split.model)
        case "xai":
            return try await xai(message, model: split.model)
        case "cursor":
            if !AICredentialSync.key("cursor").isEmpty {
                return try await cursorAPI(message, model: split.model)
            }
            return try runCLI(route: "agent", model: split.model, message: message)
        case "kilo":
            let key = key(for: "kilo")
            guard !key.isEmpty else { throw Failure(message: "Add a Kilo key to Optimize this prompt.") }
            return try await post("https://api.kilo.ai/api/gateway/chat/completions", headers: bearer(key), body: ["model": split.model, "messages": [["role": "user", "content": message]]], kind: .chat)
        default:
            throw Failure(message: "Pick a model on the Optimize button first.")
        }
    }

    private static func runCLI(route: String, model: String, message: String) throws -> String {
        #if os(macOS)
        switch route {
        case "claude":
            guard PromptIdentities.which("claude") != nil else { throw Failure(message: "Claude Code is not installed or not on PATH.") }
            var args = ["claude", "-p", "--tools", "", "--no-session-persistence", "--output-format", "text"]
            if model != "default" { args += ["--model", model] }
            return PromptIdentities.run(args, input: message, timeout: 900)
        case "codex":
            guard PromptIdentities.which("codex") != nil else { throw Failure(message: "Codex is not installed or not on PATH.") }
            var args = ["codex", "exec", "--ephemeral", "--skip-git-repo-check", "-s", "read-only"]
            if model != "default" { args += ["-m", model] }
            return PromptIdentities.run(args + ["-"], input: message, timeout: 900)
        case "gemini":
            guard PromptIdentities.which("gemini") != nil else { throw Failure(message: "Gemini CLI is not installed or not on PATH.") }
            var args = ["gemini", "-p", message]
            if model != "default" { args += ["-m", model] }
            return PromptIdentities.run(args, timeout: 900)
        case "grok":
            guard PromptIdentities.which("grok") != nil else { throw Failure(message: "Grok Build is not installed or not on PATH.") }
            var args = ["grok", "-p", message]
            if model != "default" { args += ["-m", model] }
            return PromptIdentities.run(args, timeout: 900)
        case "agent", "cursor":
            guard PromptIdentities.which("agent") != nil else { throw Failure(message: "Add a Cursor key or install the Cursor agent CLI to Optimize this prompt.") }
            var args = ["agent", "-p", message, "--trust"]
            if model != "default" { args += ["--model", model] }
            return PromptIdentities.run(args, timeout: 900)
        case "kilocli":
            guard PromptIdentities.which("kilo") != nil else { throw Failure(message: "Kilo CLI is not installed or not on PATH.") }
            return PromptIdentities.run(["kilo", "run", message], timeout: 900)
        default:
            throw Failure(message: "That command-line tool is not available.")
        }
        #else
        throw Failure(message: "Command-line models run on the Mac. Save a provider key in Settings to Optimize here.")
        #endif
    }

    private static func anthropic(_ message: String, model: String) async throws -> String {
        let key = AICredentialSync.key("anthropic")
        guard !key.isEmpty else { throw Failure(message: "Add an Anthropic key in Settings to Optimize this prompt.") }
        return try await post(
            "https://api.anthropic.com/v1/messages",
            headers: ["x-api-key": key, "anthropic-version": "2023-06-01", "content-type": "application/json"],
            body: ["model": model, "max_tokens": 8192, "messages": [["role": "user", "content": message]]],
            kind: .anthropic
        )
    }

    private static func openai(_ message: String, model: String) async throws -> String {
        let key = AICredentialSync.key("openai")
        guard !key.isEmpty else { throw Failure(message: "Add an OpenAI key in Settings to Optimize this prompt.") }
        return try await post("https://api.openai.com/v1/responses", headers: bearer(key), body: ["model": model, "input": message], kind: .openai)
    }

    private static func google(_ message: String, model: String) async throws -> String {
        let key = AICredentialSync.key("google")
        guard !key.isEmpty else { throw Failure(message: "Add a Google key in Settings to Optimize this prompt.") }
        let name = model.hasPrefix("models/") ? String(model.dropFirst(7)) : model
        return try await post(
            "https://generativelanguage.googleapis.com/v1beta/models/\(name):generateContent",
            headers: ["x-goog-api-key": key, "content-type": "application/json"],
            body: ["contents": [["parts": [["text": message]]]]],
            kind: .google
        )
    }

    private static func xai(_ message: String, model: String) async throws -> String {
        let key = AICredentialSync.key("xai")
        guard !key.isEmpty else { throw Failure(message: "Add an xAI key in Settings to Optimize this prompt.") }
        return try await post("https://api.grok.com/v1/responses", headers: bearer(key), body: ["model": model, "input": message], kind: .openai)
    }

    private static func cursorAPI(_ message: String, model: String) async throws -> String {
        let key = AICredentialSync.key("cursor")
        guard !key.isEmpty else { throw Failure(message: "Add a Cursor key in Settings to Optimize this prompt.") }
        var body: [String: Any] = ["prompt": ["text": message], "mode": "plan", "name": "Dear Optimize"]
        if model != "default" { body["model"] = ["id": model] }
        let created = try await json("https://api.cursor.com/v1/agents", method: "POST", headers: bearer(key), body: body)
        let agent = created["agent"] as? [String: Any]
        let run = created["run"] as? [String: Any]
        guard let agentID = agent?["id"] as? String, let runID = (run?["id"] as? String) ?? (agent?["latestRunId"] as? String) else {
            throw Failure(message: "Cursor did not start the rewrite.")
        }
        let deadline = Date().addingTimeInterval(900)
        while Date() < deadline {
            let status = try await json("https://api.cursor.com/v1/agents/\(agentID)/runs/\(runID)", method: "GET", headers: bearer(key), body: nil)
            let state = (status["status"] as? String ?? "").uppercased()
            if let result = status["result"] as? String, !result.isEmpty, ["FINISHED", "COMPLETED", "DONE"].contains(state) || state.isEmpty {
                return result
            }
            if ["FAILED", "CANCELLED", "ERROR"].contains(state) {
                throw Failure(message: "Cursor could not rewrite this prompt.")
            }
            try await Task.sleep(for: .seconds(2))
        }
        throw Failure(message: "Cursor timed out while rewriting this prompt.")
    }

    private enum ReplyKind { case openai, chat, anthropic, google }

    private static func bearer(_ key: String) -> [String: String] {
        ["Authorization": "Bearer \(key)", "Content-Type": "application/json"]
    }

    /// Cursor's List Models docs authenticate with the API key as the Basic username and an empty password.
    private static func cursorBasic(_ key: String) -> [String: String] {
        let token = Data("\(key):".utf8).base64EncodedString()
        return ["Authorization": "Basic \(token)", "Accept": "application/json"]
    }

    private static func cursorModels(_ key: String) async throws -> [String: Any] {
        do {
            return try await json("https://api.cursor.com/v1/models", method: "GET", headers: cursorBasic(key), body: nil)
        } catch {
            return try await json("https://api.cursor.com/v1/models", method: "GET", headers: bearer(key), body: nil)
        }
    }

    private static func post(_ url: String, headers: [String: String], body: [String: Any], kind: ReplyKind) async throws -> String {
        let json = try await json(url, method: "POST", headers: headers, body: body)
        switch kind {
        case .openai:
            let output = json["output"] as? [[String: Any]] ?? []
            let text = output.flatMap { $0["content"] as? [[String: Any]] ?? [] }.compactMap { $0["text"] as? String }.joined()
            return text.isEmpty ? (json["output_text"] as? String ?? "") : text
        case .chat:
            let choices = json["choices"] as? [[String: Any]] ?? []
            return ((choices.first?["message"] as? [String: Any])?["content"] as? String) ?? ""
        case .anthropic:
            let blocks = json["content"] as? [[String: Any]] ?? []
            return blocks.compactMap { $0["type"] as? String == "text" ? $0["text"] as? String : nil }.joined()
        case .google:
            let candidates = json["candidates"] as? [[String: Any]] ?? []
            let parts = ((candidates.first?["content"] as? [String: Any])?["parts"] as? [[String: Any]]) ?? []
            return parts.compactMap { $0["text"] as? String }.joined()
        }
    }

    private static func json(_ url: String, method: String, headers: [String: String], body: [String: Any]?) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = method
        for (key, value) in headers { request.setValue(value, forHTTPHeaderField: key) }
        if let body { request.httpBody = try JSONSerialization.data(withJSONObject: body) }
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code), let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure(message: "The model request failed (\(code)).")
        }
        return json
    }

    static func listModels(provider: String, key: String) async -> [String] {
        guard !key.isEmpty else { return PromptAI.fallbackModels[provider] ?? [] }
        do {
            switch provider {
            case "openai":
                let json = try await json("https://api.openai.com/v1/models", method: "GET", headers: bearer(key), body: nil)
                return ((json["data"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String }.filter { $0.hasPrefix("gpt-") }
            case "anthropic":
                let json = try await json("https://api.anthropic.com/v1/models?limit=50", method: "GET", headers: ["x-api-key": key, "anthropic-version": "2023-06-01"], body: nil)
                return ((json["data"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String }
            case "google":
                let json = try await json("https://generativelanguage.googleapis.com/v1beta/models?pageSize=50", method: "GET", headers: ["x-goog-api-key": key], body: nil)
                return ((json["models"] as? [[String: Any]]) ?? []).compactMap { row in
                    let methods = row["supportedGenerationMethods"] as? [String] ?? []
                    guard methods.contains("generateContent"), let name = row["name"] as? String else { return nil }
                    return name.hasPrefix("models/") ? String(name.dropFirst(7)) : name
                }.filter { $0.contains("gemini") }
            case "xai":
                let json = try await json("https://api.grok.com/v1/models", method: "GET", headers: bearer(key), body: nil)
                return ((json["data"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String }.filter { !$0.contains("imagine") }
            case "cursor":
                let json = try await cursorModels(key)
                return ((json["items"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String }
            default:
                return []
            }
        } catch {
            return PromptAI.fallbackModels[provider] ?? []
        }
    }

    private static func reference(_ config: [String: Any]) -> String {
        var lines = ["Use the project's chosen stack and quality gates."]
        if PromptCatalog.string(config, "stack.backend") == "python" { lines.append("Python projects use uv, FastAPI, and python-dotenv.") }
        if PromptCatalog.string(config, "data.store") == "sqlite" { lines.append("SQLite lives at DATABASE_PATH.") }
        return lines.joined(separator: "\n")
    }
}
