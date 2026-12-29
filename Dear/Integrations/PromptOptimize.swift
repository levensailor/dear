#if os(macOS)
import Foundation

/// Rewrites Instructions with the chosen model. CLI routes use a local login; API routes use a Keychain key.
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
        Keychain.get("dear.prompt.\(route)") ?? ""
    }

    static func saveKey(_ value: String, route: String) {
        if value.isEmpty { Keychain.delete("dear.prompt.\(route)") }
        else { Keychain.set(value, for: "dear.prompt.\(route)") }
    }

    private static func send(_ message: String, modelID: String) async throws -> String {
        let parts = modelID.split(separator: ":", maxSplits: 1).map(String.init)
        let route = parts.count == 2 && ["claude", "codex", "kilocli", "openai", "kilo", "cursor"].contains(parts[0]) ? parts[0] : "cursor"
        let model = parts.count == 2 ? parts[1] : modelID
        switch route {
        case "claude":
            guard PromptIdentities.which("claude") != nil else { throw Failure(message: "Claude Code is not installed or not on PATH.") }
            var args = ["claude", "-p", "--tools", "", "--no-session-persistence", "--output-format", "text"]
            if model != "default" { args += ["--model", model] }
            return PromptIdentities.run(args, input: message, timeout: 900)
        case "codex":
            guard PromptIdentities.which("codex") != nil else { throw Failure(message: "Codex is not installed or not on PATH.") }
            return PromptIdentities.run(["codex", "exec", "--ephemeral", "--skip-git-repo-check", "-s", "read-only", "-"], input: message, timeout: 900)
        case "kilocli":
            guard PromptIdentities.which("kilo") != nil else { throw Failure(message: "Kilo CLI is not installed or not on PATH.") }
            return PromptIdentities.run(["kilo", "run", message], timeout: 900)
        case "openai":
            let key = key(for: "openai")
            guard !key.isEmpty else { throw Failure(message: "Add an OpenAI key to Optimize this prompt.") }
            return try await post("https://api.openai.com/v1/responses", key: key, body: ["model": model, "input": message], openai: true)
        case "kilo":
            let key = key(for: "kilo")
            guard !key.isEmpty else { throw Failure(message: "Add a Kilo key to Optimize this prompt.") }
            return try await post("https://api.kilo.ai/api/gateway/chat/completions", key: key, body: ["model": model, "messages": [["role": "user", "content": message]]], openai: false)
        default:
            if PromptIdentities.which("agent") != nil {
                return PromptIdentities.run(["agent", "-p", message], timeout: 900)
            }
            throw Failure(message: "Add a Cursor key or install the Cursor agent CLI to Optimize this prompt.")
        }
    }

    private static func post(_ url: String, key: String, body: [String: Any], openai: Bool) async throws -> String {
        var request = URLRequest(url: URL(string: url)!)
        request.httpMethod = "POST"
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code), let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw Failure(message: "The model request failed (\(code)).")
        }
        if openai {
            let output = json["output"] as? [[String: Any]] ?? []
            let text = output.flatMap { $0["content"] as? [[String: Any]] ?? [] }.compactMap { $0["text"] as? String }.joined()
            return text.isEmpty ? (json["output_text"] as? String ?? "") : text
        }
        let choices = json["choices"] as? [[String: Any]] ?? []
        return ((choices.first?["message"] as? [String: Any])?["content"] as? String) ?? ""
    }

    private static func reference(_ config: [String: Any]) -> String {
        var lines = ["Use the project's chosen stack and quality gates."]
        if PromptCatalog.string(config, "stack.backend") == "python" { lines.append("Python projects use uv, FastAPI, and python-dotenv.") }
        if PromptCatalog.string(config, "data.store") == "sqlite" { lines.append("SQLite lives at DATABASE_PATH.") }
        return lines.joined(separator: "\n")
    }
}
#endif
