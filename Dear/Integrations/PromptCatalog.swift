import Foundation

/// Catalog, defaults, labels, and visibility for project prompts. Same rules as `web/src/promptCatalog.ts`.
enum PromptCatalog {
    typealias JSON = Any

    struct Identities: Equatable {
        var githubUser: String?
        var gitlabUser: String?
        var gitName: String?
        var gitEmail: String?
        var sshKeys: [String] = []
        var awsProfiles: [String] = []
        var awsDefaultRegion: String?
        var vercelCLILinked = false
        var cursorMCPServers: [String] = []
        var appleTeamIDs: [String] = []
        var containerRuntimes: [String] = []

        static let empty = Identities()

        init() {}

        init(_ raw: [String: Any]) {
            githubUser = raw["github_user"] as? String
            gitlabUser = raw["gitlab_user"] as? String
            gitName = raw["git_name"] as? String
            gitEmail = raw["git_email"] as? String
            sshKeys = raw["ssh_keys"] as? [String] ?? []
            awsProfiles = raw["aws_profiles"] as? [String] ?? []
            awsDefaultRegion = raw["aws_default_region"] as? String
            vercelCLILinked = raw["vercel_cli_linked"] as? Bool ?? false
            cursorMCPServers = raw["cursor_mcp_servers"] as? [String] ?? []
            appleTeamIDs = raw["apple_team_ids"] as? [String] ?? []
            containerRuntimes = raw["container_runtimes"] as? [String] ?? []
        }
    }

    static let secretPaths = [
        "scm.pat", "auth.google.client_secret", "auth.google.refresh_token", "auth.microsoft.client_secret", "auth.microsoft.refresh_token",
        "auth.webex.client_secret", "auth.webex.bot_token", "auth.webex.refresh_token", "auth.apple.private_key",
        "target.vercel.token", "target.aws.secret_access_key", "target.app_store.asc_private_key", "target.container.registry_token",
        "stack.stripe_secret_key", "stack.email_api_key", "logs.rest_api.api_token",
    ]
    static let webFrontends = ["react", "nextjs"]
    static let visualSurfaces: Set<String> = ["web", "ios", "ipados", "macos", "tvos", "desktop"]
    static let appleClients = ["macos", "ios", "ipados", "tvos"]
    static let webClients = ["local_web", "vercel_web"]
    static let desktopClients = ["rhel", "debian", "windows"]

    static let catalog: [String: Any] = load("prompt-catalog")
    static let defaults: [String: Any] = load("prompt-defaults")
    static let options: [String: Any] = load("prompt-options")
    static let themes: [[String: Any]] = loadArray("prompt-themes")

    static func load(_ name: String) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: data(name))) as? [String: Any] ?? [:]
    }

    static func loadArray(_ name: String) -> [[String: Any]] {
        dicts(try? JSONSerialization.jsonObject(with: data(name)))
    }

    /// JSONSerialization bridges arrays as `[Any]` of `NSDictionary`, which `as? [[String: Any]]` can miss.
    static func dicts(_ value: Any?) -> [[String: Any]] {
        if let rows = value as? [[String: Any]] { return rows }
        return (value as? [Any] ?? []).compactMap { $0 as? [String: Any] }
    }

    static func dict(_ value: Any?) -> [String: Any]? {
        value as? [String: Any]
    }

    static func data(_ name: String) -> Data {
        let bundle = Bundle.main
        let url = bundle.url(forResource: name, withExtension: "json")
            ?? Bundle(for: BundleToken.self).url(forResource: name, withExtension: "json")
        return (try? Data(contentsOf: url ?? URL(fileURLWithPath: "/dev/null"))) ?? Data()
    }

    static func optionList(_ name: String) -> [[String: Any]] {
        dicts(options[name])
    }

    static func labelOf(_ name: String, _ value: String?) -> String {
        optionList(name).first { ($0["id"] as? String) == value }?["label"] as? String ?? value ?? ""
    }

    static func descriptionOf(_ name: String, _ value: String?) -> String {
        optionList(name).first { ($0["id"] as? String) == value }?["description"] as? String ?? ""
    }

    static func theme(_ id: String) -> [String: Any] {
        themes.first { ($0["id"] as? String) == id } ?? themes.first ?? [:]
    }

    static func clone(_ value: [String: Any] = defaults) -> [String: Any] {
        (try? JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: value))) as? [String: Any] ?? [:]
    }

    static func get(_ data: Any?, _ path: String) -> Any? {
        var node: Any? = data
        for part in path.split(separator: ".") {
            guard let dict = node as? [String: Any] else { return nil }
            node = dict[String(part)]
        }
        if node is NSNull { return nil }
        return node
    }

    static func set(_ data: inout [String: Any], _ path: String, _ value: Any?) {
        let parts = path.split(separator: ".").map(String.init)
        func walk(_ node: inout [String: Any], _ index: Int) {
            let key = parts[index]
            if index == parts.count - 1 {
                node[key] = value ?? NSNull()
                return
            }
            var child = node[key] as? [String: Any] ?? [:]
            walk(&child, index + 1)
            node[key] = child
        }
        walk(&data, 0)
    }

    static func string(_ data: Any?, _ path: String) -> String { get(data, path) as? String ?? "" }
    static func bool(_ data: Any?, _ path: String) -> Bool {
        if let value = get(data, path) as? Bool { return value }
        if let value = get(data, path) as? NSNumber { return value.boolValue }
        return false
    }
    static func int(_ data: Any?, _ path: String, _ fallback: Int = 0) -> Int {
        if let value = get(data, path) as? Int { return value }
        if let value = get(data, path) as? Double { return Int(value) }
        if let value = get(data, path) as? NSNumber { return value.intValue }
        return fallback
    }
    static func list(_ data: Any?, _ path: String) -> [String] { get(data, path) as? [String] ?? [] }

    static func merge(_ raw: Any?) -> [String: Any] {
        var base = clone()
        guard let incoming = raw as? [String: Any] else {
            applyShip(&base)
            return stripSecrets(base)
        }
        func walk(_ target: inout [String: Any], _ source: [String: Any]) {
            for (key, value) in source {
                if let nested = value as? [String: Any], var current = target[key] as? [String: Any] {
                    walk(&current, nested)
                    target[key] = current
                } else {
                    target[key] = value
                }
            }
        }
        walk(&base, incoming)
        migrateShip(&base, incoming)
        return stripSecrets(base)
    }

    static func stripSecrets(_ config: [String: Any]) -> [String: Any] {
        var next = config
        for path in secretPaths { set(&next, path, nil) }
        if var vars = get(next, "env.vars") as? [[String: Any]] {
            vars = vars.map { item in
                var row = item
                if row["secret"] as? Bool == true { row["value"] = NSNull() }
                return row
            }
            set(&next, "env.vars", vars)
        }
        return next
    }

    static func evaluate(_ condition: [String: Any]?, _ data: [String: Any]) -> Bool {
        guard let condition else { return true }
        let all = dicts(condition["all"])
        if !all.isEmpty, !all.allSatisfy({ evaluate($0, data) }) { return false }
        let any = dicts(condition["any"])
        if !any.isEmpty, !any.contains(where: { evaluate($0, data) }) { return false }
        guard let key = condition["key"] as? String else { return true }
        let value = get(data, key)
        if let equals = condition["equals"], !(equals is NSNull), !equal(value, equals) { return false }
        if let contains = condition["contains"] as? String, !((value as? [Any])?.contains(where: { ($0 as? String) == contains }) ?? false) { return false }
        if let missing = condition["missing"] as? String, (value as? [Any])?.contains(where: { ($0 as? String) == missing }) == true { return false }
        if let oneOf = condition["one_of"] as? [String], !oneOf.contains(value as? String ?? "") { return false }
        return true
    }

    static func equal(_ left: Any?, _ right: Any) -> Bool {
        if left == nil || left is NSNull { return right is NSNull }
        if let a = left as? Bool, let b = right as? Bool { return a == b }
        if let a = left as? String, let b = right as? String { return a == b }
        if let a = left as? Int, let b = right as? Int { return a == b }
        if let a = left as? Double, let b = right as? Double { return a == b }
        if let a = left as? NSNumber, let b = right as? NSNumber { return a == b }
        return false
    }

    static func catalog(for ids: Identities) -> [String: Any] {
        var next = clone(catalog)
        var components = dicts(next["components"])
        guard let scmIndex = components.firstIndex(where: { ($0["id"] as? String) == "scm" }) else { return next }
        var scm = components[scmIndex]
        var groups = dicts(scm["groups"])
        func patch(_ groupID: String, user: String?, tool: String) {
            guard let user, let index = groups.firstIndex(where: { ($0["id"] as? String) == groupID }) else { return }
            var group = groups[index]
            var fields = dicts(group["fields"])
            fields.insert([
                "key": "scm.use_saved_identity",
                "label": "Use saved identity (\(user))",
                "kind": "boolean",
                "description": "Detected a logged-in \(group["title"] as? String ?? "") CLI session on this Mac. The agent uses it instead of a token.",
                "hint": "Switch accounts or refresh scopes with `\(tool) auth login` in Terminal.",
            ], at: 0)
            if let pat = fields.firstIndex(where: { ($0["key"] as? String) == "scm.pat" }) {
                fields[pat]["visible_when"] = ["key": "scm.use_saved_identity", "equals": false]
            }
            group["fields"] = fields
            groups[index] = group
        }
        patch("github", user: ids.githubUser, tool: "gh")
        patch("gitlab", user: ids.gitlabUser, tool: "glab")
        scm["groups"] = groups
        components[scmIndex] = scm
        next["components"] = components
        return next
    }

    static func fields(_ catalog: [String: Any]) -> [(group: [String: Any], field: [String: Any])] {
        dicts(catalog["components"]).flatMap { component in
            dicts(component["groups"]).flatMap { group in
                dicts(group["fields"]).map { (group, $0) }
            }
        }
    }

    /// Pill order on the Prompts board. DNS stays in the catalog so compiled env order does not change.
    static let pillOrder = ["scm", "env", "ui", "data", "auth", "quality", "logs", "integrations", "docs", "ship"]

    static func pills(_ catalog: [String: Any]) -> [[String: Any]] {
        let components = dicts(catalog["components"])
        return pillOrder.compactMap { id in components.first { ($0["id"] as? String) == id } }
    }

    static func sheetGroups(_ componentID: String, catalog: [String: Any]) -> [[String: Any]] {
        let components = dicts(catalog["components"])
        let groups = dicts(components.first { ($0["id"] as? String) == componentID }?["groups"])
        guard componentID == "ship" else { return groups }
        return groups + dicts(components.first { ($0["id"] as? String) == "dns" }?["groups"])
    }

    static func missingRequired(_ config: [String: Any], hasSecret: [String: Bool], catalog: [String: Any]) -> [String] {
        var missing: [String] = []
        for (group, field) in fields(catalog) {
            guard field["required"] as? Bool == true,
                  evaluate(dict(group["visible_when"]), config),
                  evaluate(dict(field["visible_when"]), config) else { continue }
            let key = field["key"] as? String ?? ""
            if field["kind"] as? String == "secret" {
                if hasSecret[key] != true { missing.append(key) }
                continue
            }
            let value = get(config, key)
            if value == nil || value as? String == "" || (value as? [Any])?.isEmpty == true { missing.append(key) }
        }
        if string(config, "model.model_id").isEmpty { missing.append("model.model_id") }
        return missing
    }

    static func shipClients(_ config: [String: Any]) -> [String] { list(config, "ship.clients") }
    static func shipServer(_ config: [String: Any]) -> String {
        let server = string(config, "ship.server")
        return server.isEmpty ? "none" : server
    }
    static func matchIntent(_ config: [String: Any]) -> Bool {
        guard get(config, "stack.match_intent") != nil else { return true }
        return bool(config, "stack.match_intent")
    }

    static func macUsesTauri(_ clients: [String]) -> Bool {
        clients.contains("macos") && clients.contains(where: { desktopClients.contains($0) })
    }

    static func storeClients(_ clients: [String]) -> [String] {
        clients.filter { $0 == "ios" || $0 == "ipados" || $0 == "tvos" }
    }

    static func surfacesFromClients(_ clients: [String]) -> [String] {
        var surfaces: [String] = []
        if clients.contains(where: { webClients.contains($0) }) { surfaces.append("web") }
        if clients.contains("ios") { surfaces.append("ios") }
        if clients.contains("ipados") { surfaces.append("ipados") }
        if clients.contains("macos") { surfaces.append("macos") }
        if clients.contains("tvos") { surfaces.append("tvos") }
        if clients.contains(where: { desktopClients.contains($0) }) { surfaces.append("desktop") }
        return surfaces.isEmpty ? ["api"] : surfaces
    }

    static func applyShip(_ config: inout [String: Any]) {
        set(&config, "ui.surfaces", surfacesFromClients(shipClients(config)))
    }

    private static func clientsFromSurfaces(_ surfaces: [String], webClient: String) -> [String] {
        var clients: [String] = []
        if surfaces.contains("web") || surfaces.contains("cli") { clients.append(webClient) }
        if surfaces.contains("ios") { clients.append("ios") }
        if surfaces.contains("macos") { clients.append("macos") }
        return clients
    }

    private static func migrateShip(_ config: inout [String: Any], _ incoming: [String: Any]) {
        let hadClients = get(incoming, "ship.clients") is [Any]
        if !hadClients, get(incoming, "target.kind") is String {
            let kind = string(incoming, "target.kind")
            let surfaces = list(config, "ui.surfaces")
            let backend = string(config, "stack.backend")
            if kind == "local" {
                set(&config, "ship.clients", clientsFromSurfaces(surfaces, webClient: "local_web"))
                set(&config, "ship.server", "local")
            } else if kind == "vercel" {
                set(&config, "ship.clients", ["vercel_web"])
                set(&config, "ship.server", "vercel")
            } else if kind == "app_store" {
                let platform = string(config, "target.app_store.platform")
                let clients = platform == "macos" ? ["macos"] : platform == "universal" ? ["ios", "macos"] : ["ios"]
                set(&config, "ship.clients", clients)
                set(&config, "ship.server", backend.isEmpty || backend == "none" ? "none" : "local")
            } else if kind == "aws" || kind == "systemd" || kind == "container" {
                set(&config, "ship.clients", clientsFromSurfaces(surfaces, webClient: "local_web"))
                set(&config, "ship.server", kind)
            }
            if get(incoming, "stack.match_intent") == nil { set(&config, "stack.match_intent", false) }
        }
        if string(config, "target.app_store.distribution") == "testflight" {
            set(&config, "target.app_store.distribution", "app_store_connect")
        }
        if get(incoming, "target.app_store.macos_distribution") == nil && string(incoming, "target.app_store.distribution") == "direct_notarized" {
            set(&config, "target.app_store.macos_distribution", "direct_notarized")
        }
        applyShip(&config)
    }

    static func languages(_ config: [String: Any]) -> [String] {
        var found: [String] = []
        if matchIntent(config) {
            let clients = shipClients(config)
            if shipServer(config) != "none" { found.append("python") }
            if clients.contains(where: { webClients.contains($0) || desktopClients.contains($0) }) || macUsesTauri(clients) { found.append("typescript") }
            if clients.contains(where: { $0 == "ios" || $0 == "ipados" || $0 == "tvos" }) || (clients.contains("macos") && !macUsesTauri(clients)) { found.append("swift") }
            return found
        }
        if string(config, "stack.backend") == "python" { found.append("python") }
        if string(config, "stack.backend") == "node" || webFrontends.contains(string(config, "stack.frontend")) { found.append("typescript") }
        if string(config, "stack.frontend") == "swiftui" { found.append("swift") }
        return found
    }

    static func hasHTTPAPI(_ config: [String: Any]) -> Bool {
        if matchIntent(config) { return shipServer(config) != "none" }
        return string(config, "stack.backend") != "none" || string(config, "stack.frontend") == "nextjs" || list(config, "ui.surfaces").contains("api")
    }

    static func hasVisualUI(_ config: [String: Any]) -> Bool {
        list(config, "ui.surfaces").contains { visualSurfaces.contains($0) }
    }

    static func hasWebUI(_ config: [String: Any]) -> Bool { list(config, "ui.surfaces").contains("web") }

    static func unitFrameworks(_ config: [String: Any]) -> [String] {
        let unit = string(config, "quality.unit")
        let map = options["unitByLanguage"] as? [String: String] ?? [:]
        if unit == "auto" { return languages(config).compactMap { map[$0] } }
        return unit == "none" || unit.isEmpty ? [] : [unit]
    }

    static func linters(_ config: [String: Any]) -> [String] {
        let lint = string(config, "quality.lint")
        let map = options["lintByLanguage"] as? [String: String] ?? [:]
        if lint == "auto" { return languages(config).compactMap { map[$0] } }
        return lint == "none" || lint.isEmpty ? [] : [lint]
    }

    static func summaries(_ config: [String: Any]) -> [String: String] {
        let providers = list(config, "auth.providers").map { labelOf("authProviders", $0) }
        var access = providers.count <= 2 ? providers.joined(separator: ", ") : "\(providers.count) providers"
        let personaCount = list(config, "personas.presets").count + ((get(config, "personas.custom") as? [Any])?.count ?? 0)
        if personaCount > 0 && list(config, "auth.providers") != ["none"] {
            access += " · \(personaCount) persona\(personaCount > 1 ? "s" : "")"
        }
        let themeLabel = theme(string(config, "ui.theme"))["label"] as? String ?? ""
        let interface = hasVisualUI(config) ? themeLabel : list(config, "ui.surfaces").map { labelOf("surfaces", $0) }.joined(separator: ", ")
        let clients = shipClients(config).map { labelOf("clients", $0) }
        let server = labelOf("servers", shipServer(config))
        let buildParts = matchIntent(config) ? [] : [("backends", string(config, "stack.backend")), ("frontends", string(config, "stack.frontend"))]
            .filter { $0.1 != "none" }
            .map { labelOf($0.0, $0.1) }
        var data = labelOf("dataStores", string(config, "data.store"))
        if string(config, "data.cache") != "none" { data += " + \(labelOf("caches", string(config, "data.cache")))" }
        var checks = unitFrameworks(config).map { labelOf("unitTests", $0) }
        if hasWebUI(config) && string(config, "quality.browser") != "none" { checks.append(labelOf("browserTests", string(config, "quality.browser"))) }
        let envVars = get(config, "env.vars") as? [Any] ?? []
        return [
            "model": string(config, "model.model_id").isEmpty ? "none" : string(config, "model.model_id"),
            "scm": labelOf("scmProviders", string(config, "scm.provider")) + (bool(config, "scm.ci") && string(config, "scm.provider") != "local" ? " + CI" : ""),
            "auth": access,
            "ui": interface,
            "data": data,
            "quality": checks.isEmpty ? "none" : checks.joined(separator: " + "),
            "ship": (buildParts + [clients.isEmpty ? "none" : clients.joined(separator: ", "), server]).joined(separator: " · "),
            "integrations": list(config, "stack.integrations").map { labelOf("integrations", $0) }.joined(separator: ", ").ifEmpty("none"),
            "dns": string(config, "stack.domain_name").trimmingCharacters(in: .whitespaces).ifEmpty(string(config, "target.aws.domain").trimmingCharacters(in: .whitespaces).ifEmpty("none")),
            "logs": list(config, "logs.destinations").map { labelOf("logDestinations", $0) }.joined(separator: ", ").ifEmpty("none"),
            "docs": "\(list(config, "docs.files").count) files",
            "env": envVars.isEmpty ? "none" : "\(envVars.count) vars",
        ]
    }
}

private final class BundleToken {}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
