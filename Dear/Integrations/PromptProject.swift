import Foundation

/// Compiles a project prompt from config, instructions, and context. Same markdown as `web/src/promptProject.ts`.
enum PromptProject {
    struct ContextItem: Equatable {
        var kind: String
        var value: String
    }

    static func body(title: String, instructions: String, context: [ContextItem] = []) -> String {
        let name = title.replacingOccurrences(of: #"[\r\n]+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var lines = ["# \(name.isEmpty ? PromptTemplate.untitled : name)", "", instructions.replacingOccurrences(of: "\r\n", with: "\n").trimmingCharacters(in: .newlines)]
        if !context.isEmpty {
            lines += ["", "## Context"]
            for item in context {
                if item.kind == "link" { lines.append("- Link: <\(item.value)>") }
                else if item.kind == "api-doc" { lines.append("- API documentation: <\(item.value)>") }
                else if item.kind == "folder" { lines.append("- Folder: `\(item.value)`") }
                else { lines.append("- Document: `\(item.value)`") }
            }
        }
        return lines.joined(separator: "\n").trimmingCharacters(in: .newlines) + "\n"
    }

    static func read(title: String, body: String) -> (title: String, instructions: String, context: [ContextItem]) {
        let text = body.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        func blank(_ line: String) -> Bool { line.trimmingCharacters(in: .whitespaces).isEmpty }
        var name = ""
        var start = lines.firstIndex { !blank($0) } ?? lines.count
        if let heading = MarkdownTree.leadingHeading(lines) {
            let first = lines[heading.lowerBound].trimmingCharacters(in: .whitespaces)
            name = heading.count == 1 ? first.replacingOccurrences(of: #"^#{1,6}(?:\s+|$)"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces) : first
            start = heading.upperBound + 1
        }
        while start < lines.count, blank(lines[start]) { start += 1 }
        let rest = Array(lines[start...])
        let split = rest.firstIndex { $0.trimmingCharacters(in: .whitespaces) == "## Context" }
        let instructionLines = split.map { Array(rest[..<$0]) } ?? rest
        let context = split.map { parseContext(Array(rest[($0 + 1)...])) } ?? []
        let fallback = title == "Untitled" ? "" : title
        let resolved = name.isEmpty ? fallback : name
        return (resolved.isEmpty ? PromptTemplate.untitled : resolved, instructionLines.joined(separator: "\n").trimmingCharacters(in: .newlines), context)
    }

    private static func parseContext(_ lines: [String]) -> [ContextItem] {
        lines.compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if let value = capture(trimmed, #"^- Link: <(.+)>$"#) { return ContextItem(kind: "link", value: value) }
            if let value = capture(trimmed, #"^- API documentation: <(.+)>$"#) { return ContextItem(kind: "api-doc", value: value) }
            if let value = capture(trimmed, #"^- Folder: `(.+)`$"#) { return ContextItem(kind: "folder", value: value) }
            if let value = capture(trimmed, #"^- Document: `(.+)`$"#) { return ContextItem(kind: "document", value: value) }
            return nil
        }
    }

    private static func capture(_ text: String, _ pattern: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(match.range(at: 1), in: text) else { return nil }
        return String(text[range])
    }

    static func compile(config raw: [String: Any], title: String, body: String, context: [ContextItem] = [], identities: PromptCatalog.Identities = .empty) -> String {
        let config = PromptCatalog.merge(raw)
        var bullets: [String] = []
        bullets += scmLines(config, identities)
        bullets += authLines(config)
        bullets += personaLines(config)
        bullets += interfaceLines(config)
        bullets += dataLines(config)
        bullets += qualityLines(config)
        bullets += buildLines(config)
        bullets += runtimeLines(config)
        bullets += docsLines(config)
        let names = envNames(config, identities)
        if !names.isEmpty {
            bullets.append("Secrets and settings are provided in a gitignored `.env` (never hardcode or commit them; read them with python-dotenv or the platform's env store): " + names.map { "`\($0)`" }.joined(separator: ", "))
        }
        bullets += standingRules(config)
        var sections = ["# \(title)", "## Project configuration", bullets.map { $0.hasPrefix("  ") ? $0 : "- \($0)" }.joined(separator: "\n")]
        if PromptCatalog.hasVisualUI(config) {
            let theme = PromptCatalog.theme(PromptCatalog.string(config, "ui.theme"))
            var ui = [theme["markdown"] as? String ?? "", "", "Density: \(PromptCatalog.labelOf("density", PromptCatalog.string(config, "ui.density")))."]
            let accent = PromptCatalog.string(config, "ui.accent_override")
            if !accent.isEmpty { ui.append("Replace the theme accent with \(accent).") }
            ui.append("Generate a custom favicon that matches the theme and the app's purpose.")
            sections += ["## UI design", ui.joined(separator: "\n")]
        }
        let instructions = body.trimmingCharacters(in: .whitespacesAndNewlines)
        sections += ["## Instructions", instructions.isEmpty ? "_No instructions yet._" : instructions]
        if !context.isEmpty { sections += ["## Context", renderContext(context)] }
        return sections.joined(separator: "\n\n") + "\n"
    }

    static func envNames(_ config: [String: Any], _ identities: PromptCatalog.Identities) -> [String] {
        var names: [String] = []
        for (group, field) in PromptCatalog.fields(PromptCatalog.catalog(for: identities)) {
            guard let env = field["env"] as? String, !env.isEmpty,
                  PromptCatalog.evaluate(group["visible_when"] as? [String: Any], config),
                  PromptCatalog.evaluate(field["visible_when"] as? [String: Any], config),
                  !names.contains(env) else { continue }
            names.append(env)
        }
        for item in PromptCatalog.get(config, "env.vars") as? [[String: Any]] ?? [] {
            if let name = item["name"] as? String, !names.contains(name) { names.append(name) }
        }
        return names
    }

    private static func hasCI(_ config: [String: Any]) -> Bool {
        PromptCatalog.bool(config, "scm.ci") && PromptCatalog.string(config, "scm.provider") != "local"
    }

    private static func scmLines(_ config: [String: Any], _ ids: PromptCatalog.Identities) -> [String] {
        let provider = PromptCatalog.string(config, "scm.provider")
        if provider == "local" { return ["Source control: local git repository only, branch `main`. Do not create a remote."] }
        let org = PromptCatalog.string(config, "scm.org_or_namespace")
        let owner = org.isEmpty ? "" : " under `\(org)`"
        let branching = "Later changes go through a feature branch and a pull or merge request."
        if provider == "github" {
            let cred = PromptCatalog.bool(config, "scm.use_saved_identity") && ids.githubUser != nil
                ? "Authenticate with the existing `gh` CLI login (\(ids.githubUser!))."
                : "Authenticate with `GITHUB_TOKEN` from `.env` (`gh auth login --with-token`)."
            let ci = PromptCatalog.bool(config, "scm.ci") ? " Add a GitHub Actions workflow that runs the quality gates on every push and pull request." : ""
            return ["Source control: GitHub, \(PromptCatalog.string(config, "scm.repo_visibility")) repository\(owner). Create it with `gh repo create` and push `main`.\(ci) \(branching) \(cred)"]
        }
        let cred = PromptCatalog.bool(config, "scm.use_saved_identity") && ids.gitlabUser != nil
            ? "Authenticate with the existing `glab` login (\(ids.gitlabUser!))."
            : "Authenticate with `GITLAB_TOKEN` from `.env`."
        let ci = PromptCatalog.bool(config, "scm.ci") ? " Add a `.gitlab-ci.yml` pipeline that runs the quality gates on every push and merge request." : ""
        return ["Source control: GitLab at `\(PromptCatalog.string(config, "scm.gitlab_host"))`, \(PromptCatalog.string(config, "scm.repo_visibility")) project\(owner). Create it with `glab repo create` and push `main`.\(ci) \(branching) \(cred)"]
    }

    private static func authLines(_ config: [String: Any]) -> [String] {
        let providers = PromptCatalog.list(config, "auth.providers")
        if providers == ["none"] { return ["Authentication: none. Every page is public."] }
        var lines = ["Authentication: show the signed-in user's name and avatar at the top right with a dropdown that includes Log out."]
        for provider in providers {
            switch provider {
            case "local":
                let mfa = PromptCatalog.bool(config, "auth.local.mfa") ? " with TOTP MFA" : ""
                lines.append("Local accounts: email + password hashed with \(PromptCatalog.labelOf("passwordHashes", PromptCatalog.string(config, "auth.local.password_hash")))\(mfa); \(PromptCatalog.labelOf("sessionStrategies", PromptCatalog.string(config, "auth.local.session_strategy"))) sessions expiring after \(PromptCatalog.int(config, "auth.local.session_ttl_hours", 24)) h.")
            case "google":
                lines.append("Google sign-in: OpenID Connect authorization-code flow with PKCE using GOOGLE_CLIENT_ID, GOOGLE_CLIENT_SECRET, GOOGLE_REDIRECT_URI, GOOGLE_SCOPES.")
            case "microsoft":
                lines.append("Microsoft sign-in: Entra ID authorization-code flow (MSAL) against tenant AZURE_TENANT_ID using AZURE_CLIENT_ID, AZURE_CLIENT_SECRET, AZURE_REDIRECT_URI, AZURE_SCOPES.")
            case "webex":
                lines.append("Webex sign-in: OAuth 2.0 via https://webexapis.com/v1/authorize and /v1/access_token using WEBEX_CLIENT_ID, WEBEX_CLIENT_SECRET, WEBEX_SCOPES, WEBEX_REDIRECT_URI; fetch the profile from /v1/people/me.")
            case "apple":
                lines.append("Sign in with Apple: authorization-code flow with response_mode=form_post; client_secret is an ES256 JWT signed with APPLE_PRIVATE_KEY (APPLE_TEAM_ID, APPLE_KEY_ID, APPLE_SERVICE_ID); redirect APPLE_REDIRECT_URI must be HTTPS.")
            default: break
            }
        }
        return lines
    }

    private static let clientLinesByID = [
        "local_web": "Client: Local web. Serve the browser UI from the local development server.",
        "vercel_web": "Client: Vercel web. Deploy the browser UI to Vercel with a preview URL for each branch.",
        "macos": "Client: macOS. Build a native SwiftUI Mac app.",
        "ios": "Client: iOS. Build a native SwiftUI iPhone app.",
        "ipados": "Client: iPadOS. Build a native SwiftUI iPad app.",
        "tvos": "Client: tvOS. Build a native SwiftUI Apple TV app.",
        "rhel": "Client: RHEL. Build a Tauri desktop app that wraps the web UI and package it for RHEL.",
        "debian": "Client: Debian. Build a Tauri desktop app that wraps the web UI and package it for Debian.",
        "windows": "Client: Windows. Build a Tauri desktop app that wraps the web UI and package it for Windows.",
    ]

    private static func clientLines(_ config: [String: Any]) -> [String] {
        let clients = PromptCatalog.shipClients(config)
        let tauriMac = PromptCatalog.macUsesTauri(clients)
        var lines = clients.map { id -> String in
            if id == "macos" {
                return tauriMac
                    ? "Client: macOS. Build a Tauri desktop app that wraps the web UI and package it for macOS."
                    : "Client: macOS. Build a native SwiftUI Mac app."
            }
            return clientLinesByID[id] ?? "Client: \(PromptCatalog.labelOf("clients", id))."
        }
        if tauriMac { lines.append("Desktop clients share one Tauri app that wraps the web UI, including macOS.") }
        let bundle = PromptCatalog.string(config, "target.app_store.bundle_id").ifEmpty("TBD")
        let team = PromptCatalog.string(config, "target.app_store.team_id").ifEmpty("TBD")
        let privacy = "Ship privacy policy (\(PromptCatalog.string(config, "target.app_store.privacy_policy_url").ifEmpty("TBD"))), terms (\(PromptCatalog.string(config, "target.app_store.terms_url").ifEmpty("TBD"))), and in-app account deletion plus a web page (\(PromptCatalog.string(config, "target.app_store.data_deletion_url").ifEmpty("TBD")))."
        let macStore = PromptCatalog.string(config, "target.app_store.macos_distribution") != "direct_notarized"
        if clients.contains("macos") {
            if macStore {
                lines.append("macOS distribution: ship through TestFlight, then the Mac App Store. Bundle ID `\(bundle)`, team `\(team)`.")
                lines.append(privacy)
                lines.append("Automate Mac App Store uploads with the App Store Connect API key (ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY).")
            } else {
                lines.append("macOS distribution: Developer ID sign and notarize the Mac app, then publish the download yourself. Bundle ID `\(bundle)`, team `\(team)`.")
            }
        }
        let stores = PromptCatalog.storeClients(clients)
        if !stores.isEmpty {
            lines.append("App Store: ship \(stores.map { PromptCatalog.labelOf("clients", $0) }.joined(separator: ", ")) through TestFlight, then the App Store. Bundle ID `\(bundle)`, team `\(team)`.")
            if !clients.contains("macos") || !macStore {
                lines.append(privacy)
                lines.append("Automate uploads with the App Store Connect API key (ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY).")
            }
        }
        return lines.isEmpty ? ["Clients: none. Build the server only."] : lines
    }

    private static func serverLines(_ config: [String: Any]) -> [String] {
        switch PromptCatalog.shipServer(config) {
        case "none":
            return ["Server: none. The clients do not call a server of their own."]
        case "local":
            let reload = PromptCatalog.bool(config, "target.local.hot_reload") ? " with hot reload" : ""
            return ["Server: run the API locally with \(PromptCatalog.labelOf("localRuntimes", PromptCatalog.string(config, "target.local.runtime"))) on port \(PromptCatalog.int(config, "target.local.port", 8000))\(reload). No deployment."]
        case "vercel":
            let storage = PromptCatalog.string(config, "target.vercel.storage")
            let extra = storage != "none" ? ", provision \(PromptCatalog.labelOf("vercelStorage", storage)) through the Vercel Marketplace" : ""
            let preset = PromptCatalog.matchIntent(config) ? "" : ", framework preset \(PromptCatalog.labelOf("vercelFrameworks", PromptCatalog.string(config, "target.vercel.framework")))"
            return ["Server: Vercel\(preset), functions in \(PromptCatalog.string(config, "target.vercel.region"))\(extra). Link with `vercel link`, set env vars with `vercel env add`, and deploy previews per branch. Use VERCEL_TOKEN only for non-interactive deploys."]
        case "aws":
            let compute = PromptCatalog.string(config, "target.aws.compute")
            let size = compute == "ec2_free_tier" ? " (\(PromptCatalog.string(config, "target.aws.instance_type")))" : ""
            let domain = PromptCatalog.string(config, "target.aws.domain")
            let serve = domain.isEmpty ? "" : " Serve it at \(domain) through Route 53 with TLS."
            let profile = PromptCatalog.string(config, "target.aws.profile")
            return ["Server: AWS \(PromptCatalog.labelOf("awsCompute", compute))\(size) in \(PromptCatalog.string(config, "target.aws.region")) using profile `\(profile.isEmpty ? "default" : profile)` (verify with `aws sts get-caller-identity`). Open ports \(PromptCatalog.string(config, "target.aws.ingress_ports")) to 0.0.0.0/0 in a dedicated security group, get it running first and harden later.\(serve)"]
        case "systemd":
            return ["Server: systemd \(PromptCatalog.string(config, "target.systemd.unit_type")) unit on `\(PromptCatalog.string(config, "target.systemd.host"))`, running as `\(PromptCatalog.string(config, "target.systemd.service_user").ifEmpty("app"))` in `\(PromptCatalog.string(config, "target.systemd.working_directory").ifEmpty("/opt/app"))`, Restart=\(PromptCatalog.string(config, "target.systemd.restart")), hardening preset \(PromptCatalog.labelOf("systemdHardening", PromptCatalog.string(config, "target.systemd.hardening"))). Ship the .service file in the repo and a deploy script that copies it, reloads, and enables it."]
        default:
            let registry = PromptCatalog.string(config, "target.container.registry")
            let push = registry == "local_only" ? "Build locally only." : "Push to \(PromptCatalog.labelOf("containerRegistries", registry)) with REGISTRY_USERNAME / REGISTRY_TOKEN."
            return ["Server: container on \(PromptCatalog.labelOf("containerRuntimes", PromptCatalog.string(config, "target.container.runtime"))) from \(PromptCatalog.labelOf("containerBaseImages", PromptCatalog.string(config, "target.container.base_image"))), exposing port \(PromptCatalog.int(config, "target.container.expose_port", 8000)), built for \(PromptCatalog.labelOf("multiArch", PromptCatalog.string(config, "target.container.multi_arch"))) from a multi-stage Dockerfile. \(push) Run as a non-root user with a HEALTHCHECK."]
        }
    }

    private static func interfaceLines(_ config: [String: Any]) -> [String] {
        let surfaces = PromptCatalog.list(config, "ui.surfaces")
        var lines = surfaces == ["api"] ? ["Surfaces: API only. Build no user interface."] : ["Surfaces: \(surfaces.map { PromptCatalog.labelOf("surfaces", $0) }.joined(separator: ", "))."]
        if surfaces.contains("cli") { lines.append("CLI: `--help` on every command, output that pipes cleanly, and a non-zero exit code on failure.") }
        lines.append(PromptCatalog.string(config, "ui.locale") == "externalized"
            ? "Language: every user-facing string lives in locale files and is looked up by key, so adding a language is translation only."
            : "Language: one language; user-facing text may be written inline.")
        if PromptCatalog.hasVisualUI(config) { lines.append("Accessibility: every control has an accessible label, everything works from the keyboard, and text meets WCAG AA contrast.") }
        return lines
    }

    private static func domainActive(_ config: [String: Any]) -> Bool {
        (PromptCatalog.shipServer(config) == "vercel" || PromptCatalog.shipClients(config).contains("vercel_web")) && PromptCatalog.string(config, "stack.domain_source") != "none" && !PromptCatalog.string(config, "stack.domain_name").trimmingCharacters(in: .whitespaces).isEmpty
    }

    private static func emailLine(_ config: [String: Any]) -> String {
        if PromptCatalog.string(config, "stack.email_provider") == "resend" {
            return "Email: send transactional mail through Resend's HTTP API with EMAIL_API_KEY behind one `send_email` function; templates live in the repo."
        }
        let profile = PromptCatalog.string(config, "stack.email_aws_profile").ifEmpty("default")
        let region = PromptCatalog.string(config, "stack.email_aws_region").trimmingCharacters(in: .whitespaces)
        let regionFlag = region.isEmpty ? "" : " --region \(region)"
        let domain = domainActive(config) ? PromptCatalog.string(config, "stack.domain_name").trimmingCharacters(in: .whitespaces) : ""
        let sender = PromptCatalog.string(config, "stack.email_from").trimmingCharacters(in: .whitespaces).ifEmpty(domain.isEmpty ? "" : "no-reply@\(domain)")
        let identity: String
        if !domain.isEmpty {
            identity = "Create the sender yourself with `aws sesv2 create-email-identity --email-identity \(domain) --profile \(profile)\(regionFlag)` (Easy DKIM), publish the three DKIM CNAME records it returns in the same DNS zone as the domain, and send from `\(sender)`."
        } else if !sender.isEmpty {
            identity = "Create the sender yourself with `aws sesv2 create-email-identity --email-identity \(sender) --profile \(profile)\(regionFlag)`; tell the user to click the verification link SES emails to that address."
        } else {
            identity = "Ask for a sender address, then create it with `aws sesv2 create-email-identity` and the same profile."
        }
        let runtime = PromptCatalog.shipServer(config) == "vercel" ? " On Vercel, create an IAM user limited to `ses:SendEmail` and set its keys with `vercel env add`; the local profile does not exist there." : ""
        return "Email: send transactional mail through Amazon SES v2 behind one `send_email` function, using AWS profile `\(profile)` locally (no keys in `.env`). \(identity) New SES accounts start in the sandbox: check `aws sesv2 get-account --profile \(profile)\(regionFlag)` and tell the user how to request production access if needed.\(runtime) Templates live in the repo."
    }

    private static func domainLine(_ config: [String: Any]) -> String {
        let name = PromptCatalog.string(config, "stack.domain_name").trimmingCharacters(in: .whitespaces)
        let apex = name.split(separator: ".").suffix(2).joined(separator: ".")
        let finish = "Do this last, after the first production deploy succeeds: run `vercel domains add \(name)`, then confirm `vercel domains inspect \(name)` reports a valid configuration and `curl -sI https://\(name)` answers from the app."
        if PromptCatalog.string(config, "stack.domain_source") == "vercel" {
            return "Domain: `\(name)` is already in the user's Vercel account (check `vercel domains ls`). Vercel DNS is authoritative, so no records need hand-editing. \(finish)"
        }
        let profile = PromptCatalog.string(config, "stack.domain_aws_profile").ifEmpty("default")
        return "Domain: `\(name)` is hosted in Route 53 (profile `\(profile)`). Find the zone with `aws route53 list-hosted-zones-by-name --dns-name \(apex) --profile \(profile)`. Do not touch registration or nameservers. \(finish) Then UPSERT the record Vercel asks for with `aws route53 change-resource-record-sets` (apex: A to the IP shown by `vercel domains inspect`, normally 76.76.21.21; subdomain: CNAME to the target shown there, normally cname.vercel-dns.com), and re-run the inspect until it is valid."
    }

    private static func buildLines(_ config: [String: Any]) -> [String] {
        let backend = PromptCatalog.string(config, "stack.backend")
        let frontend = PromptCatalog.string(config, "stack.frontend")
        var lines = PromptCatalog.matchIntent(config)
            ? ["Stack: Match the intent. Choose the language, framework, and package manager from the instructions and the selected clients. Do not pick a stack that disagrees with them."]
            : ["Backend: \(PromptCatalog.labelOf("backends", backend)) (\(PromptCatalog.descriptionOf("backends", backend)))"]
        if !PromptCatalog.matchIntent(config) && (frontend != "none" || PromptCatalog.hasVisualUI(config)) {
            lines.append("Frontend: \(PromptCatalog.labelOf("frontends", frontend)) (\(PromptCatalog.descriptionOf("frontends", frontend)))")
        }
        if !PromptCatalog.matchIntent(config) && PromptCatalog.webFrontends.contains(frontend) {
            lines.append("Styling: \(PromptCatalog.labelOf("styling", PromptCatalog.string(config, "stack.styling"))) (\(PromptCatalog.descriptionOf("styling", PromptCatalog.string(config, "stack.styling"))))")
        }
        if !PromptCatalog.matchIntent(config) && (PromptCatalog.shipServer(config) == "vercel" || PromptCatalog.shipClients(config).contains("vercel_web")) {
            lines.append("Vercel framework preset: \(PromptCatalog.labelOf("vercelFrameworks", PromptCatalog.string(config, "target.vercel.framework"))) (\(PromptCatalog.descriptionOf("vercelFrameworks", PromptCatalog.string(config, "target.vercel.framework"))))")
        }
        let storage = ["vercel": "Vercel Blob", "aws": "S3"][PromptCatalog.shipServer(config)] ?? "a local `uploads/` directory outside the web root"
        let queue = PromptCatalog.string(config, "data.cache") == "redis" ? "a Redis-backed queue (\(backend == "python" ? "RQ" : "BullMQ"))" : "a jobs table polled by a worker process"
        let integrationLines = [
            "stripe": "Stripe: create Checkout sessions server-side with STRIPE_SECRET_KEY and fulfil orders only from a signature-verified webhook (add STRIPE_WEBHOOK_SECRET to `.env` once the endpoint exists).",
            "email": emailLine(config),
            "uploads": "File uploads: enforce size and content-type limits on the server, store objects in \(storage), and serve them through short-lived signed URLs.",
            "jobs": "Background jobs: run slow work outside the request on \(queue), with retries, backoff, and idempotent handlers.",
            "realtime": "Realtime: push updates over WebSockets (server-sent events when one-way is enough), authenticated with the same session as HTTP.",
        ]
        for item in PromptCatalog.list(config, "stack.integrations") { if let line = integrationLines[item] { lines.append(line) } }
        if domainActive(config) { lines.append(domainLine(config)) }
        return lines
    }

    private static func dataLines(_ config: [String: Any]) -> [String] {
        let store = PromptCatalog.string(config, "data.store")
        var lines: [String] = []
        if store == "none" {
            lines.append("Data: no database; keep state in files or memory.")
        } else {
            let connection = [
                "sqlite": "a file path from `DATABASE_PATH` (default `data/app.db`)",
                "postgres": "`DATABASE_URL`",
                "supabase": "`SUPABASE_URL` and `SUPABASE_KEY` (service key on the server only) with row-level security on every table",
            ][store] ?? ""
            let access: String
            if PromptCatalog.string(config, "data.access") == "sql" { access = "plain parameterized SQL in a small repository layer" }
            else if !PromptCatalog.matchIntent(config) && PromptCatalog.string(config, "stack.backend") == "python" { access = "SQLAlchemy 2.0 models and Alembic migrations" }
            else if !PromptCatalog.matchIntent(config) && PromptCatalog.languages(config).contains("typescript") { access = "Prisma models and `prisma migrate`" }
            else if PromptCatalog.matchIntent(config) { access = "the ORM that matches the chosen stack" }
            else { access = "the platform's standard ORM" }
            lines.append("Data: \(PromptCatalog.labelOf("dataStores", store)) through \(connection), accessed with \(access).")
            let apply = PromptCatalog.shipServer(config) == "vercel" && (store == "postgres" || store == "supabase")
                ? "Apply them through the Supabase or Neon integration and keep a matching rollback."
                : "Also write each one as a plain SQL file the user runs by hand; never change the schema at startup."
            lines.append("Migrations: every schema change is a numbered migration in `migrations/`. \(apply)")
            if PromptCatalog.string(config, "data.tenancy") == "workspace" {
                lines.append("Tenancy: every table carries `workspace_id`, every query filters by the caller's workspace, and a test proves one workspace cannot read another's rows.")
            }
            if PromptCatalog.bool(config, "data.seed") { lines.append("Seed: a `seed` script fills a fresh database with realistic sample data for development.") }
        }
        if PromptCatalog.string(config, "data.cache") == "redis" { lines.append("Cache: Redis through `REDIS_URL` for caching and rate limits.") }
        return lines
    }

    private static func rate(_ config: [String: Any], _ prefix: String) -> String {
        let per = PromptCatalog.int(config, "\(prefix).rate_limit_per_sec")
        guard per > 0 else { return "" }
        let burst = PromptCatalog.int(config, "\(prefix).burst")
        return ", token-bucket filter \(per)/s burst \(burst > 0 ? burst : per * 2)"
    }

    private static func logsLines(_ config: [String: Any]) -> [String] {
        let destinations = PromptCatalog.list(config, "logs.destinations")
        guard !destinations.isEmpty else { return [] }
        var lines = ["Logging (Python `logging` module, one handler per destination on the root logger; timestamps in America/New_York):"]
        for name in destinations {
            switch name {
            case "file":
                let mode = PromptCatalog.string(config, "logs.file.rotation_mode")
                let rotation = mode == "size"
                    ? "RotatingFileHandler maxBytes=\(PromptCatalog.int(config, "logs.file.max_bytes")) backupCount=\(PromptCatalog.int(config, "logs.file.backup_count"))"
                    : mode == "timed"
                    ? "TimedRotatingFileHandler when='\(PromptCatalog.string(config, "logs.file.when"))' backupCount=\(PromptCatalog.int(config, "logs.file.backup_count"))"
                    : "FileHandler (no rotation)"
                lines.append("  - File `\(PromptCatalog.string(config, "logs.file.path"))`: \(rotation), level \(PromptCatalog.string(config, "logs.file.level")), format \(PromptCatalog.labelOf("logFormats", PromptCatalog.string(config, "logs.file.format")))\(rate(config, "logs.file")).")
            case "stdout":
                lines.append("  - Stdout: StreamHandler(sys.stdout), level \(PromptCatalog.string(config, "logs.stdout.level")), format \(PromptCatalog.labelOf("logFormats", PromptCatalog.string(config, "logs.stdout.format")))\(rate(config, "logs.stdout")).")
            case "syslog":
                lines.append("  - Syslog: SysLogHandler address `\(PromptCatalog.string(config, "logs.syslog.address"))` over \(PromptCatalog.string(config, "logs.syslog.socktype").uppercased()), facility \(PromptCatalog.string(config, "logs.syslog.facility")), level \(PromptCatalog.string(config, "logs.syslog.level")), format \(PromptCatalog.labelOf("logFormats", PromptCatalog.string(config, "logs.syslog.format")))\(rate(config, "logs.syslog")).")
            case "rest_api":
                lines.append("  - REST API: QueueHandler + QueueListener posting JSON batches of \(PromptCatalog.int(config, "logs.rest_api.batch_size")) (or every \(PromptCatalog.int(config, "logs.rest_api.flush_interval_sec"))s) to LOG_ENDPOINT with Bearer LOG_API_TOKEN; queue cap \(PromptCatalog.int(config, "logs.rest_api.max_queue")) records, payload cap \(PromptCatalog.int(config, "logs.rest_api.max_payload_bytes")) bytes, retry with backoff; level \(PromptCatalog.string(config, "logs.rest_api.level"))\(rate(config, "logs.rest_api")).")
            case "database":
                let maxRows = PromptCatalog.int(config, "logs.database.max_rows")
                let cap = maxRows > 0 ? ", max \(maxRows) rows" : ""
                lines.append("  - Database: \(PromptCatalog.labelOf("dbLogEngines", PromptCatalog.string(config, "logs.database.engine"))) table `\(PromptCatalog.string(config, "logs.database.table"))` (ts, level, logger, file, line, func, message, extra JSON) behind a QueueHandler; delete rows older than \(PromptCatalog.int(config, "logs.database.retention_days")) days\(cap); level \(PromptCatalog.string(config, "logs.database.level"))\(rate(config, "logs.database")).")
            default: break
            }
        }
        return lines
    }

    private static func runtimeLines(_ config: [String: Any]) -> [String] {
        var lines = clientLines(config) + serverLines(config)
        if PromptCatalog.bool(config, "target.health_check") && PromptCatalog.shipServer(config) != "none" {
            let check = PromptCatalog.string(config, "data.store") != "none" ? " and a database check" : ""
            lines.append("Health: `GET /health` returns 200 with the app version\(check); deploy probes and container HEALTHCHECKs use it.")
        }
        if PromptCatalog.bool(config, "logs.traces") { lines.append("Tracing: OpenTelemetry auto-instrumentation exports traces and metrics over OTLP to `OTEL_EXPORTER_OTLP_ENDPOINT`.") }
        return lines + logsLines(config)
    }

    private static func qualityLines(_ config: [String: Any]) -> [String] {
        var gates: [String] = []
        let units = PromptCatalog.unitFrameworks(config)
        if !units.isEmpty { gates.append("Unit and API tests with \(units.map { PromptCatalog.labelOf("unitTests", $0) }.joined(separator: " and ")).") }
        if PromptCatalog.hasWebUI(config) && PromptCatalog.string(config, "quality.browser") == "playwright" {
            gates.append("Playwright end-to-end tests that walk every main user flow in a real browser.")
        }
        let lint = PromptCatalog.linters(config)
        if !lint.isEmpty { gates.append("Lint and format with \(lint.map { PromptCatalog.labelOf("linters", $0) }.joined(separator: " and ")).") }
        var checkers: [String] = []
        let typeLangs = PromptCatalog.matchIntent(config)
            ? PromptCatalog.languages(config).filter { $0 == "python" || $0 == "typescript" }
            : PromptCatalog.languages(config)
        if typeLangs.contains("python") { checkers.append("mypy for Python") }
        if typeLangs.contains("typescript") { checkers.append("`tsc --noEmit` for TypeScript") }
        if PromptCatalog.bool(config, "quality.typecheck") && !checkers.isEmpty { gates.append("Type check with \(checkers.joined(separator: " and ")).") }
        let coverage = PromptCatalog.int(config, "quality.coverage_percent")
        if coverage > 0 { gates.append("Line coverage of at least \(coverage)%.") }
        if gates.isEmpty { return ["Quality gates: none requested."] }
        let place = hasCI(config) ? "CI runs every gate on each push and a failing gate blocks the merge" : "run every gate locally before each commit"
        return ["Quality gates (new behavior ships with a test; \(place)):"] + gates.map { "  - \($0)" }
    }

    private static func personaLines(_ config: [String: Any]) -> [String] {
        let presets = PromptCatalog.list(config, "personas.presets")
        let custom = PromptCatalog.get(config, "personas.custom") as? [String] ?? []
        guard !presets.isEmpty || !custom.isEmpty else { return [] }
        var lines = ["User personas (\(PromptCatalog.labelOf("authzModels", PromptCatalog.string(config, "personas.authorization")).lowercased())). Store the persona on the account, enforce it on every API route with a single authorization dependency, hide UI the persona cannot use, and add tests proving each persona is denied what it should not do:"]
        for id in presets { lines.append("  - \(PromptCatalog.labelOf("personas", id)): \(PromptCatalog.descriptionOf("personas", id))") }
        for entry in custom {
            let parts = entry.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            lines.append("  - \(parts.first ?? ""): \(parts.count > 1 && !parts[1].isEmpty ? parts[1] : "define its permissions")")
        }
        let fallback = PromptCatalog.string(config, "personas.default_persona")
        if !fallback.isEmpty {
            lines.append("  - New sign-ups get \(PromptCatalog.labelOf("personas", fallback)).\(presets.contains("owner") && fallback != "owner" ? " The first account becomes Owner." : "")")
        }
        if PromptCatalog.list(config, "auth.providers") == ["none"] {
            lines.append("  - Personas require sign-in: add local email + password accounts even though no Auth provider was chosen.")
        }
        return lines
    }

    private static func docsLines(_ config: [String: Any]) -> [String] {
        var lines: [String] = []
        let files = PromptCatalog.list(config, "docs.files")
        let formats = PromptCatalog.list(config, "docs.output_formats")
        if !files.isEmpty { lines.append("Documentation files: \(files.joined(separator: ", ")).") }
        if !formats.isEmpty { lines.append("Docs delivered as: \(formats.map { PromptCatalog.labelOf("docFormats", $0) }.joined(separator: ", ")).") }
        lines.append("Draw application flows and architecture in \(PromptCatalog.labelOf("diagramLanguages", PromptCatalog.string(config, "docs.diagram_language"))).")
        if PromptCatalog.string(config, "docs.docs_site") != "none" { lines.append("Publish a docs site with \(PromptCatalog.labelOf("docSites", PromptCatalog.string(config, "docs.docs_site"))).") }
        if PromptCatalog.hasHTTPAPI(config) {
            let prefix = PromptCatalog.string(config, "docs.api_versioning") == "url_v1" ? " under `/v1`" : ""
            lines.append("API: JSON routes\(prefix); list endpoints use \(PromptCatalog.labelOf("pagination", PromptCatalog.string(config, "docs.pagination")).lowercased()) pagination (\(PromptCatalog.descriptionOf("pagination", PromptCatalog.string(config, "docs.pagination"))))")
        }
        lines.append(PromptCatalog.string(config, "docs.license") == "proprietary"
            ? "License: proprietary, all rights reserved; add no open-source LICENSE file."
            : "License: \(PromptCatalog.labelOf("licenses", PromptCatalog.string(config, "docs.license"))); add the LICENSE file and set it in the package metadata.")
        if PromptCatalog.string(config, "docs.releases") == "semver" { lines.append("Releases: tag `vMAJOR.MINOR.PATCH`, publish release notes from CHANGELOG.md, and attach any built binaries.") }
        return lines
    }

    private static func standingRules(_ config: [String: Any]) -> [String] {
        var rules = ["Engineering rules:", "  - Validate every input at the boundary and reject what does not parse."]
        if PromptCatalog.hasHTTPAPI(config) {
            rules.append("  - Errors return JSON `{\"code\": ..., \"message\": ...}` with the matching HTTP status; never leak stack traces.")
            rules.append("  - CORS allows only the origins listed in `CORS_ORIGINS`.")
        }
        rules += [
            "  - Read secrets only from the environment; never hardcode names or commit credentials.",
            "  - Add no infrastructure beyond what Data and Ship above describe.",
            "  - Commit and push after each change.",
        ]
        return rules
    }

    private static func renderContext(_ items: [ContextItem]) -> String {
        items.map { item in
            if item.kind == "link" { return "- Link: <\(item.value)>" }
            if item.kind == "api-doc" { return "- API documentation: <\(item.value)>" }
            if item.kind == "folder" { return "- Folder: `\(item.value)`" }
            return "- Document: `\(item.value)`"
        }.joined(separator: "\n\n")
    }
}

private extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
