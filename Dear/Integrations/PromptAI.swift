import Foundation

/// Available Optimize routes: installed CLIs on the Mac, plus providers with a saved key.
enum PromptAI {
    struct Option: Equatable, Identifiable {
        var id: String
        var label: String
        var source: String
    }

    static let cliRoutes: [(id: String, binary: String, label: String, models: [String])] = [
        ("claude", "claude", "Claude Code", ["sonnet", "opus", "haiku", "default"]),
        ("codex", "codex", "Codex", ["default"]),
        ("gemini", "gemini", "Gemini CLI", ["default"]),
        ("grok", "grok", "Grok Build", ["default"]),
        ("agent", "agent", "Cursor agent", ["default"]),
    ]

    static let apiProviders: [(id: String, label: String)] = [
        ("anthropic", "Anthropic"),
        ("openai", "OpenAI"),
        ("google", "Google"),
        ("xai", "xAI"),
        ("cursor", "Cursor"),
    ]

    static let fallbackModels: [String: [String]] = [
        "anthropic": ["claude-sonnet-4-5", "claude-opus-4-5", "claude-haiku-4-5"],
        "openai": ["gpt-5.5", "gpt-5.4"],
        "google": ["gemini-2.5-pro", "gemini-2.5-flash"],
        "xai": ["grok-4.7", "grok-4"],
        "cursor": ["composer-2.5", "composer-2", "claude-4.6-sonnet-thinking", "gpt-5.4"],
    ]

    static func split(_ modelID: String) -> (route: String, model: String) {
        let parts = modelID.split(separator: ":", maxSplits: 1).map(String.init)
        let known = Set(cliRoutes.map(\.id) + apiProviders.map(\.id) + ["kilocli", "kilo", "cursor"])
        if parts.count == 2, known.contains(parts[0]) { return (parts[0], parts[1]) }
        return ("cursor", modelID)
    }

    static func cliOptions(installed: Set<String>) -> [Option] {
        cliRoutes.flatMap { route -> [Option] in
            guard installed.contains(route.binary) else { return [] }
            return route.models.map { model in
                Option(id: "\(route.id):\(model)", label: "\(route.label) · \(model == "default" ? "Default" : model.capitalized)", source: route.label)
            }
        }
    }

    static func apiOptions(keys: [String: String], models: [String: [String]]) -> [Option] {
        apiProviders.flatMap { provider -> [Option] in
            guard !(keys[provider.id] ?? "").isEmpty else { return [] }
            let ids = models[provider.id]?.isEmpty == false ? models[provider.id]! : (fallbackModels[provider.id] ?? [])
            return ids.map { model in
                Option(id: "\(provider.id):\(model)", label: "\(provider.label) · \(model)", source: provider.label)
            }
        }
    }

    static func options(installed: Set<String>, keys: [String: String], models: [String: [String]]) -> [Option] {
        cliOptions(installed: installed) + apiOptions(keys: keys, models: models)
    }
}
