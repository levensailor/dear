"""Discrete choices shared by the Pydantic models, the modal catalog, and the prompt compiler."""

from __future__ import annotations

from dataclasses import dataclass


@dataclass(frozen=True)
class Opt:
    id: str
    label: str
    description: str = ""


def ids(options: list[Opt]) -> tuple[str, ...]:
    return tuple(o.id for o in options)


def label_of(options: list[Opt], value: str | None) -> str:
    return next((o.label for o in options if o.id == value), value or "")


def description_of(options: list[Opt], value: str | None) -> str:
    return next((o.description for o in options if o.id == value), "")


# --- SCM ---------------------------------------------------------------------

SCM_PROVIDERS = [
    Opt("github", "GitHub", "Private repo on github.com, managed with the gh CLI; CI with GitHub Actions."),
    Opt("gitlab", "GitLab", "Private project on gitlab.com or self-hosted GitLab, managed with glab; CI with .gitlab-ci.yml."),
    Opt("local", "Local", "Git repository on this Mac only. No remote, no token."),
]

REPO_VISIBILITY = [
    Opt("private", "Private", "Only you and invited collaborators can see it."),
    Opt("internal", "Internal", "Visible to members of the organization or GitLab instance."),
    Opt("public", "Public", "Anyone can see the code."),
]

# --- Auth --------------------------------------------------------------------

AUTH_PROVIDERS = [
    Opt("none", "None", "Public app. Selecting this clears every other provider."),
    Opt("local", "Local", "Email + password accounts stored by the app itself."),
    Opt("google", "Google", "Sign in with Google (OAuth 2.0 / OpenID Connect)."),
    Opt("microsoft", "Microsoft", "Sign in with Microsoft Entra ID (work, school, or personal accounts)."),
    Opt("webex", "Webex", "Sign in with Webex through a Webex Integration (OAuth 2.0)."),
    Opt("apple", "Apple", "Sign in with Apple. Needs an HTTPS redirect URI; Apple rejects localhost."),
]

SESSION_STRATEGIES = [
    Opt("jwt_cookie", "JWT in HttpOnly cookie", "Stateless; short-lived access token plus rotating refresh token."),
    Opt("opaque_session", "Server session", "Random session id in an HttpOnly cookie, session rows in the database; easy revocation."),
]

PASSWORD_HASHES = [
    Opt("argon2id", "Argon2id", "OWASP first choice. Use argon2-cffi with library defaults."),
    Opt("bcrypt", "bcrypt", "Widely supported fallback; cost factor 12 or higher."),
]

# --- Personas ----------------------------------------------------------------

PERSONAS = [
    Opt("owner", "Owner", "Full control including billing, deleting the workspace, and transferring ownership. Usually the first account."),
    Opt("admin", "Admin", "Manages users, personas, and settings; can read and change all data."),
    Opt("user", "Standard user", "Creates, edits, and deletes their own data; reads shared data."),
    Opt("read_only", "Read-only", "Views everything they are allowed to see; cannot create, edit, or delete."),
    Opt("guest", "Guest", "Limited access to specific shared items, often via invite link; no settings."),
    Opt("moderator", "Moderator", "Reviews, hides, or removes other users' content; no settings or billing."),
    Opt("support", "Support agent", "Reads user accounts and data to help them; actions are audited; no billing."),
    Opt("billing", "Billing manager", "Manages plans, invoices, and payment methods only."),
    Opt("service_account", "Service account", "Non-human API client with a token and narrowly scoped permissions."),
]

AUTHZ_MODELS = [
    Opt("single_role", "One persona per user", "Each account has exactly one persona; simplest checks."),
    Opt("multi_role", "Multiple personas per user", "Accounts can hold several personas; permissions are the union."),
    Opt("scoped", "Personas per workspace", "A user's persona is set per organization, team, or project they belong to."),
]

# --- UI ----------------------------------------------------------------------

DENSITY = [
    Opt("compact", "Compact", "Tight padding, more on screen. Good for tools and dashboards."),
    Opt("comfortable", "Comfortable", "Default spacing for consumer apps."),
    Opt("spacious", "Spacious", "Generous whitespace for marketing and reading."),
]

SURFACES = [
    Opt("web", "Web", "Browser UI."),
    Opt("ios", "iOS", "iPhone and iPad app."),
    Opt("macos", "macOS", "Native Mac app."),
    Opt("cli", "CLI", "Command-line tool with --help and exit codes."),
    Opt("api", "API only", "Headless service; no user interface. Selecting this clears the others."),
]

VISUAL_SURFACES = frozenset({"web", "ios", "macos"})

ACCENT_SWATCHES = [
    Opt("#FFDC00", "Signal yellow"),
    Opt("#FF3B30", "Alarm red"),
    Opt("#F97316", "Orange"),
    Opt("#FF4F81", "Hot pink"),
    Opt("#FF71CE", "Neon pink"),
    Opt("#7C3AED", "Violet"),
    Opt("#6E56CF", "Iris"),
    Opt("#0052CC", "Cobalt"),
    Opt("#5B8DEF", "Periwinkle"),
    Opt("#38BDF8", "Sky"),
    Opt("#2EC4B6", "Teal"),
    Opt("#10B981", "Emerald"),
    Opt("#A3FF12", "Acid green"),
    Opt("#2F4F4F", "Slate"),
]

LOCALES = [
    Opt("single", "Single language", "User-facing text written inline in one language."),
    Opt("externalized", "Externalized strings", "Every user-facing string lives in locale files, so a second language is translation only."),
]

# --- Target ------------------------------------------------------------------

TARGETS = [
    Opt("local", "Local", "Runs on this Mac only. No deploy step."),
    Opt("vercel", "Vercel", "Serverless deploys with preview URLs per branch."),
    Opt("aws", "AWS", "EC2, Lambda, ECS Fargate, or App Runner using your ~/.aws profile."),
    Opt("app_store", "App Store", "iOS or macOS app distributed through App Store Connect, TestFlight, or notarized download."),
    Opt("systemd", "Systemd", "Long-running service on a Linux host managed by a systemd unit."),
    Opt("container", "Container", "OCI image pushed to a registry and run with Docker, OrbStack, Podman, or Kubernetes."),
]

LOCAL_RUNTIMES = [
    Opt("uv", "uv (Python)", "uv run for Python apps."),
    Opt("npm", "npm (Node)", "npm run dev for Node apps."),
    Opt("swift", "Swift", "swift run / Xcode for Swift apps."),
    Opt("docker_compose", "Docker Compose", "docker compose up for multi-service apps."),
]

VERCEL_FRAMEWORKS = [
    Opt("nextjs", "Next.js", "App Router project; best-supported Vercel framework."),
    Opt("fastapi", "FastAPI", "Python serverless functions; app exported from api/index.py."),
    Opt("vite", "Vite", "Static SPA build served from the CDN."),
    Opt("remix", "Remix / React Router", "Full-stack React with server rendering."),
    Opt("other", "Other", "Let the agent pick and set vercel.json by hand."),
]

VERCEL_REGIONS = [
    Opt("iad1", "iad1 Washington, D.C.", "Default region; closest to most US-East databases."),
    Opt("cle1", "cle1 Cleveland"),
    Opt("pdx1", "pdx1 Portland"),
    Opt("sfo1", "sfo1 San Francisco"),
    Opt("fra1", "fra1 Frankfurt"),
    Opt("lhr1", "lhr1 London"),
    Opt("hnd1", "hnd1 Tokyo"),
    Opt("syd1", "syd1 Sydney"),
]

VERCEL_STORAGE = [
    Opt("none", "None"),
    Opt("supabase", "Supabase", "Postgres + auth + storage through the Vercel Marketplace integration."),
    Opt("neon", "Neon", "Serverless Postgres with branch-per-preview."),
    Opt("vercel_blob", "Vercel Blob", "Object storage for uploads."),
]

AWS_REGIONS = [
    Opt("us-east-1", "us-east-1 N. Virginia"),
    Opt("us-east-2", "us-east-2 Ohio"),
    Opt("us-west-1", "us-west-1 N. California"),
    Opt("us-west-2", "us-west-2 Oregon"),
    Opt("ca-central-1", "ca-central-1 Canada"),
    Opt("eu-west-1", "eu-west-1 Ireland"),
    Opt("eu-central-1", "eu-central-1 Frankfurt"),
    Opt("ap-northeast-1", "ap-northeast-1 Tokyo"),
    Opt("ap-southeast-2", "ap-southeast-2 Sydney"),
]

AWS_COMPUTE = [
    Opt("ec2_free_tier", "EC2 free tier", "One small instance with a public IP and a security group; cheapest for always-on apps."),
    Opt("lambda", "Lambda", "Pay per request; pair with API Gateway or a function URL."),
    Opt("ecs_fargate", "ECS Fargate", "Containers without managing servers."),
    Opt("apprunner", "App Runner", "Container or source deploys with managed HTTPS and autoscaling."),
]

AWS_INSTANCE_TYPES = [
    Opt("t4g.micro", "t4g.micro", "Graviton (arm64), free-tier eligible in many accounts."),
    Opt("t3.micro", "t3.micro", "x86_64, free-tier eligible."),
    Opt("t3.small", "t3.small", "2 GiB RAM for heavier apps."),
]

APP_PLATFORMS = [
    Opt("ios", "iOS"),
    Opt("macos", "macOS"),
    Opt("universal", "Universal", "One purchase across iOS, iPadOS, and macOS."),
]

APP_DISTRIBUTION = [
    Opt("app_store_connect", "App Store", "Public App Store listing; needs privacy, terms, and account-deletion URLs."),
    Opt("testflight", "TestFlight", "Beta testers through App Store Connect."),
    Opt("direct_notarized", "Direct (notarized)", "Developer ID signed and notarized download outside the store (macOS)."),
]

SYSTEMD_UNIT_TYPES = [
    Opt("system", "System unit", "/etc/systemd/system; starts at boot; needs sudo."),
    Opt("user", "User unit", "~/.config/systemd/user; runs as the login user; enable lingering to start at boot."),
]

SYSTEMD_RESTART = [
    Opt("on-failure", "on-failure", "Restart on non-zero exit or crash."),
    Opt("always", "always", "Restart no matter how it exits."),
    Opt("no", "no", "Never restart automatically."),
]

SYSTEMD_HARDENING = [
    Opt("standard", "Standard", "NoNewPrivileges, PrivateTmp, ProtectSystem=full."),
    Opt("strict_sandbox", "Strict sandbox", "Adds ProtectSystem=strict, ProtectHome, ReadWritePaths for data only, CapabilityBoundingSet empty."),
    Opt("minimal", "Minimal", "No sandboxing options; easiest to debug."),
]

CONTAINER_RUNTIMES = [
    Opt("docker", "Docker"),
    Opt("orbstack", "OrbStack", "Docker-compatible, fast on Apple silicon."),
    Opt("podman", "Podman", "Daemonless, rootless containers."),
    Opt("kubernetes", "Kubernetes", "Deploy with a Deployment, Service, and Ingress manifest."),
]

CONTAINER_BASE_IMAGES = [
    Opt("python-slim", "python:3.12-slim", "Debian slim with Python; good default for FastAPI."),
    Opt("node-alpine", "node:22-alpine", "Small Node image."),
    Opt("distroless", "Distroless", "No shell or package manager; smallest attack surface."),
    Opt("ubuntu", "ubuntu:24.04", "Full userland when native deps are needed."),
]

CONTAINER_REGISTRIES = [
    Opt("ghcr.io", "GitHub Container Registry"),
    Opt("ecr", "Amazon ECR"),
    Opt("docker.io", "Docker Hub"),
    Opt("gitlab", "GitLab Container Registry"),
    Opt("local_only", "Local only", "Build and run locally; no push."),
]

MULTI_ARCH = [
    Opt("arm64_amd64", "arm64 + amd64", "docker buildx --platform linux/arm64,linux/amd64."),
    Opt("native_only", "Native only", "Build for the host architecture."),
]

# --- Build -------------------------------------------------------------------

BACKENDS = [
    Opt("none", "None", "No server code of its own."),
    Opt("python", "Python", "Python 3.12+ with uv, FastAPI served by Uvicorn, and Pydantic v2 models."),
    Opt("node", "Node + TypeScript", "Node 22 LTS with strict-mode TypeScript."),
]

FRONTENDS = [
    Opt("none", "None", "No separate frontend; any pages are served by the backend."),
    Opt("react", "React", "React + TypeScript single-page app built with Vite."),
    Opt("nextjs", "Next.js", "App Router with server components and route handlers."),
    Opt("swiftui", "SwiftUI", "Native Apple UI with Swift 6 concurrency."),
]

WEB_FRONTENDS = ("react", "nextjs")

STYLING = [
    Opt("none", "Plain CSS", "CSS variables carry the theme tokens."),
    Opt("tailwind", "Tailwind CSS", "Utility-first styling; theme tokens in the Tailwind theme."),
]

INTEGRATIONS = [
    Opt("stripe", "Stripe", "Payments with Checkout and verified webhooks."),
    Opt("email", "Email", "Transactional email through one provider's HTTP API."),
    Opt("uploads", "File uploads", "Size- and type-checked uploads to object storage."),
    Opt("jobs", "Background jobs", "Work that runs outside the request, with retries."),
    Opt("realtime", "Realtime", "Server-pushed updates over WebSockets or server-sent events."),
]

EMAIL_PROVIDERS = [
    Opt("ses", "Amazon SES", "Creates the sender with your local AWS profile; no API key to paste."),
    Opt("resend", "Resend", "Hosted HTTP API with a sending key."),
]

DOMAIN_SOURCES = [
    Opt("none", "None", "Use the default *.vercel.app URL."),
    Opt("vercel", "Existing Vercel domain", "A domain already in your Vercel account; Vercel DNS is updated for you."),
    Opt("route53", "Route 53 domain", "A domain hosted in Route 53; the agent writes the DNS records that point at Vercel."),
]

# --- Data --------------------------------------------------------------------

DATA_STORES = [
    Opt("none", "None", "No database; state lives in files or memory."),
    Opt("sqlite", "SQLite", "Single-file database; ideal for local apps and prototypes."),
    Opt("postgres", "PostgreSQL", "Relational database reached through DATABASE_URL."),
    Opt("supabase", "Supabase", "Hosted Postgres with auth, storage, and row-level security."),
]

PERSISTENT_STORES = ("sqlite", "postgres", "supabase")

CACHES = [
    Opt("none", "None", "No cache."),
    Opt("redis", "Redis", "Cache, rate limiting, and job queues through REDIS_URL."),
]

DATA_ACCESS = [
    Opt("orm", "ORM", "SQLAlchemy 2.0 on Python, Prisma on TypeScript; typed models and generated migrations."),
    Opt("sql", "Plain SQL", "Parameterized queries in a small repository layer; schema lives in SQL migration files."),
]

TENANCY = [
    Opt("single", "Single tenant", "One shared dataset; rows belong to users."),
    Opt("workspace", "Workspace per tenant", "Every row carries a workspace id and every query is scoped to the caller's workspace."),
]

# --- Quality -----------------------------------------------------------------

UNIT_TESTS = [
    Opt("auto", "Match the stack", "Pytest for Python, Vitest for TypeScript, Swift Testing for Swift."),
    Opt("pytest", "Pytest"),
    Opt("vitest", "Vitest"),
    Opt("swift_testing", "Swift Testing"),
    Opt("none", "None", "No unit tests."),
]

BROWSER_TESTS = [
    Opt("none", "None", "No browser tests."),
    Opt("playwright", "Playwright", "End-to-end tests that drive the web UI like a user."),
]

LINTERS = [
    Opt("auto", "Match the stack", "Ruff for Python, ESLint + Prettier for TypeScript, SwiftFormat for Swift."),
    Opt("ruff", "Ruff", "Lint and format Python."),
    Opt("eslint_prettier", "ESLint + Prettier", "Lint and format TypeScript."),
    Opt("swiftformat", "SwiftFormat", "Format Swift."),
    Opt("none", "None", "No lint or format gate."),
]

UNIT_BY_LANGUAGE = {"python": "pytest", "typescript": "vitest", "swift": "swift_testing"}
LINT_BY_LANGUAGE = {"python": "ruff", "typescript": "eslint_prettier", "swift": "swiftformat"}

# --- Logs --------------------------------------------------------------------

LOG_DESTINATIONS = [
    Opt("file", "To File", "logging.handlers.RotatingFileHandler (size) or TimedRotatingFileHandler (time)."),
    Opt("stdout", "Stdout", "logging.StreamHandler(sys.stdout); what containers, systemd, and Vercel collect."),
    Opt("syslog", "Syslog", "logging.handlers.SysLogHandler to the local socket or a remote collector (UDP/TCP 514)."),
    Opt("rest_api", "REST API", "QueueHandler + QueueListener batching records to an HTTP endpoint so requests never block."),
    Opt("database", "Database", "Custom handler writing structured rows to a log table with retention."),
]

LOG_LEVELS = [
    Opt("DEBUG", "DEBUG", "Everything, including request payload summaries. Development only."),
    Opt("INFO", "INFO", "Normal operations: startup, requests, jobs."),
    Opt("WARNING", "WARNING", "Unexpected but handled conditions."),
    Opt("ERROR", "ERROR", "Failures that need attention."),
    Opt("CRITICAL", "CRITICAL", "The app cannot continue."),
]

LOG_FORMATS = [
    Opt("text_est_lineno_func", "Text (EST, file:line, function)", "'%(asctime)s [%(levelname)s] %(filename)s:%(lineno)d %(funcName)s - %(message)s' with America/New_York time."),
    Opt("json_structured", "JSON lines", "One JSON object per line: ts, level, logger, file, line, func, msg, extra fields."),
    Opt("syslog_rfc5424", "Syslog RFC 5424", "Structured syslog with app name and msgid."),
]

ROTATION_MODES = [
    Opt("size", "By size", "RotatingFileHandler(maxBytes, backupCount)."),
    Opt("timed", "By time", "TimedRotatingFileHandler(when, backupCount)."),
    Opt("none", "No rotation", "Plain FileHandler; use only with external logrotate."),
]

ROTATION_WHEN = [
    Opt("midnight", "midnight", "Roll over at local midnight."),
    Opt("H", "Hourly", "Roll over every hour."),
    Opt("D", "Daily", "Roll over every 24 hours from start."),
    Opt("W0", "Weekly (Monday)", "Roll over every Monday."),
]

SYSLOG_FACILITIES = [
    Opt("user", "user"),
    Opt("daemon", "daemon"),
    Opt("local0", "local0"),
    Opt("local1", "local1"),
    Opt("local7", "local7"),
]

SYSLOG_SOCKTYPES = [
    Opt("udp", "UDP", "Fire and forget; SysLogHandler default."),
    Opt("tcp", "TCP", "Reliable delivery to remote collectors."),
    Opt("unix", "Unix socket", "Local daemon socket (/var/run/syslog on macOS, /dev/log on Linux)."),
]

DB_LOG_ENGINES = [
    Opt("sqlite", "SQLite", "logs table in a local .db file."),
    Opt("postgres", "PostgreSQL", "logs table in the app database; index on ts and level."),
]

# --- Docs --------------------------------------------------------------------

DOC_FILES = [
    Opt("README.md", "README", "What it does, quick start, deploy steps, URLs, login steps, author."),
    Opt("CONTRIBUTING.md", "CONTRIBUTING", "Feature-branch and pull-request workflow."),
    Opt("CHANGELOG.md", "CHANGELOG", "Timestamped list of features."),
    Opt("API.md", "API", "Every endpoint: method, path, auth, request and response examples."),
    Opt("ARCHITECTURE.md", "ARCHITECTURE", "Components, data flow, and diagrams."),
    Opt("RUNBOOK.md", "RUNBOOK", "Deploy, rollback, rotate secrets, read logs."),
    Opt("SECURITY.md", "SECURITY", "How to report vulnerabilities; secret handling."),
]

DOC_FORMATS = [
    Opt("markdown", "Markdown", "Plain .md files in the repo."),
    Opt("webpage", "Webpage", "Static HTML docs site generated from the markdown."),
    Opt("swagger_ui", "Swagger UI", "Interactive OpenAPI browser (FastAPI serves it at /docs)."),
    Opt("redoc", "ReDoc", "Three-panel OpenAPI reference (FastAPI serves it at /redoc)."),
    Opt("scalar", "Scalar", "Modern OpenAPI reference with a built-in request client."),
]

DIAGRAM_LANGUAGES = [
    Opt("mermaid", "Mermaid", "Renders natively on GitHub, GitLab, and most docs sites. Best default."),
    Opt("d2", "D2", "Cleaner auto-layout and themes for architecture diagrams; render to SVG with the d2 CLI."),
    Opt("plantuml", "PlantUML", "Deepest UML coverage (sequence, class, state); needs Java or a render server."),
    Opt("graphviz_dot", "Graphviz DOT", "Precise graph layout for dependency and state graphs."),
    Opt("structurizr_dsl", "Structurizr DSL", "C4 model (context, container, component) from one model file."),
]

DOC_SITES = [
    Opt("none", "None", "Markdown in the repo only."),
    Opt("fumadocs", "Fumadocs", "Next.js docs framework with MDX, search, and OpenAPI pages."),
    Opt("readthedocs", "Read the Docs", "Hosted Sphinx or MkDocs builds with versioning per git tag."),
    Opt("mkdocs_material", "MkDocs Material", "Python-native static docs with search; deploy to GitHub Pages."),
    Opt("docusaurus", "Docusaurus", "React docs site with versioning and blog."),
    Opt("mintlify", "Mintlify", "Hosted docs with an API playground from OpenAPI."),
]

PAGINATION = [
    Opt("cursor", "Cursor", "Opaque next-cursor token; stable under inserts."),
    Opt("offset", "Offset", "limit + offset; simple, drifts when rows change."),
]

API_VERSIONING = [
    Opt("none", "None", "Unversioned paths."),
    Opt("url_v1", "/v1 prefix", "Every route lives under /v1 so a breaking change ships as /v2."),
]

LICENSES = [
    Opt("proprietary", "Proprietary", "All rights reserved; no LICENSE grant."),
    Opt("mit", "MIT", "Permissive; keep the copyright notice."),
    Opt("apache_2_0", "Apache-2.0", "Permissive with an explicit patent grant."),
]

RELEASES = [
    Opt("none", "None", "No version tags."),
    Opt("semver", "Semver tags", "vMAJOR.MINOR.PATCH tags with release notes from CHANGELOG."),
]
