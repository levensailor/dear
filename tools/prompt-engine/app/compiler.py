"""Turns a project's config plus the editor text into one markdown prompt. Secret values never appear; only env var names."""

from __future__ import annotations

from pathlib import Path

from . import options as o
from .catalog import all_fields, build, evaluate
from .identities import detect
from .models import ContextItem, IdentitySummary, ProjectConfig, PromptRequest
from .themes import THEME_BY_ID

INLINE_LIMIT = 32 * 1024


def env_names(config: ProjectConfig, ids: IdentitySummary) -> list[str]:
    """Env vars the project needs, in catalog order, for every visible field that declares one."""
    catalog = build(ids, [], "fallback", None)
    data = config.model_dump(mode="json")
    names: list[str] = []
    for group, spec in all_fields(catalog):
        if spec.env and evaluate(group.visible_when, data) and evaluate(spec.visible_when, data) and spec.env not in names:
            names.append(spec.env)
    for item in config.env.vars:
        if item.name not in names:
            names.append(item.name)
    return names


def has_ci(config: ProjectConfig) -> bool:
    return config.scm.ci and config.scm.provider != "local"


def scm_lines(config: ProjectConfig, ids: IdentitySummary) -> list[str]:
    scm = config.scm
    if scm.provider == "local":
        return ["Source control: local git repository only, branch `main`. Do not create a remote."]
    owner = f" under `{scm.org_or_namespace}`" if scm.org_or_namespace else ""
    branching = "Later changes go through a feature branch and a pull or merge request."
    if scm.provider == "github":
        cred = (
            f"Authenticate with the existing `gh` CLI login ({ids.github_user})."
            if scm.use_saved_identity and ids.github_user
            else "Authenticate with `GITHUB_TOKEN` from `.env` (`gh auth login --with-token`)."
        )
        ci = " Add a GitHub Actions workflow that runs the quality gates on every push and pull request." if scm.ci else ""
        return [f"Source control: GitHub, {scm.repo_visibility} repository{owner}. Create it with `gh repo create` and push `main`.{ci} {branching} {cred}"]
    cred = (
        f"Authenticate with the existing `glab` login ({ids.gitlab_user})."
        if scm.use_saved_identity and ids.gitlab_user
        else "Authenticate with `GITLAB_TOKEN` from `.env`."
    )
    ci = " Add a `.gitlab-ci.yml` pipeline that runs the quality gates on every push and merge request." if scm.ci else ""
    return [f"Source control: GitLab at `{scm.gitlab_host}`, {scm.repo_visibility} project{owner}. Create it with `glab repo create` and push `main`.{ci} {branching} {cred}"]


def auth_lines(config: ProjectConfig) -> list[str]:
    auth = config.auth
    if auth.providers == ["none"]:
        return ["Authentication: none. Every page is public."]
    lines = ["Authentication: show the signed-in user's name and avatar at the top right with a dropdown that includes Log out."]
    for provider in auth.providers:
        if provider == "local":
            local = auth.local
            mfa = " with TOTP MFA" if local.mfa else ""
            lines.append(
                f"Local accounts: email + password hashed with {o.label_of(o.PASSWORD_HASHES, local.password_hash)}{mfa}; "
                f"{o.label_of(o.SESSION_STRATEGIES, local.session_strategy)} sessions expiring after {local.session_ttl_hours} h."
            )
        elif provider == "google":
            lines.append("Google sign-in: OpenID Connect authorization-code flow with PKCE using GOOGLE_CLIENT_ID, GOOGLE_CLIENT_SECRET, GOOGLE_REDIRECT_URI, GOOGLE_SCOPES.")
        elif provider == "microsoft":
            lines.append("Microsoft sign-in: Entra ID authorization-code flow (MSAL) against tenant AZURE_TENANT_ID using AZURE_CLIENT_ID, AZURE_CLIENT_SECRET, AZURE_REDIRECT_URI, AZURE_SCOPES.")
        elif provider == "webex":
            lines.append("Webex sign-in: OAuth 2.0 via https://webexapis.com/v1/authorize and /v1/access_token using WEBEX_CLIENT_ID, WEBEX_CLIENT_SECRET, WEBEX_SCOPES, WEBEX_REDIRECT_URI; fetch the profile from /v1/people/me.")
        elif provider == "apple":
            lines.append("Sign in with Apple: authorization-code flow with response_mode=form_post; client_secret is an ES256 JWT signed with APPLE_PRIVATE_KEY (APPLE_TEAM_ID, APPLE_KEY_ID, APPLE_SERVICE_ID); redirect APPLE_REDIRECT_URI must be HTTPS.")
    return lines


def target_lines(config: ProjectConfig) -> list[str]:
    t = config.target
    if t.kind == "local":
        reload = " with hot reload" if t.local.hot_reload else ""
        return [f"Target: run locally with {o.label_of(o.LOCAL_RUNTIMES, t.local.runtime)} on port {t.local.port}{reload}. No deployment."]
    if t.kind == "vercel":
        v = t.vercel
        storage = f", provision {o.label_of(o.VERCEL_STORAGE, v.storage)} through the Vercel Marketplace" if v.storage != "none" else ""
        return [f"Target: Vercel, framework preset {o.label_of(o.VERCEL_FRAMEWORKS, v.framework)}, functions in {v.region}{storage}. Link with `vercel link`, set env vars with `vercel env add`, and deploy previews per branch. Use VERCEL_TOKEN only for non-interactive deploys."]
    if t.kind == "aws":
        a = t.aws
        compute = o.label_of(o.AWS_COMPUTE, a.compute)
        size = f" ({a.instance_type})" if a.compute == "ec2_free_tier" else ""
        domain = f" Serve it at {a.domain} through Route 53 with TLS." if a.domain else ""
        return [f"Target: AWS {compute}{size} in {a.region} using profile `{a.profile or 'default'}` (verify with `aws sts get-caller-identity`). Open ports {a.ingress_ports} to 0.0.0.0/0 in a dedicated security group, get it running first and harden later.{domain}"]
    if t.kind == "app_store":
        s = t.app_store
        return [
            f"Target: {o.label_of(o.APP_PLATFORMS, s.platform)} app, bundle ID `{s.bundle_id or 'TBD'}`, team `{s.team_id or 'TBD'}`, distributed via {o.label_of(o.APP_DISTRIBUTION, s.distribution)}.",
            f"Ship privacy policy ({s.privacy_policy_url or 'TBD'}), terms ({s.terms_url or 'TBD'}), and in-app account deletion plus a web page ({s.data_deletion_url or 'TBD'}).",
            "Automate uploads with the App Store Connect API key (ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY).",
        ]
    if t.kind == "systemd":
        s = t.systemd
        return [f"Target: systemd {s.unit_type} unit on `{s.host}`, running as `{s.service_user or 'app'}` in `{s.working_directory or '/opt/app'}`, Restart={s.restart}, hardening preset {o.label_of(o.SYSTEMD_HARDENING, s.hardening)}. Ship the .service file in the repo and a deploy script that copies it, reloads, and enables it."]
    c = t.container
    push = "Build locally only." if c.registry == "local_only" else f"Push to {o.label_of(o.CONTAINER_REGISTRIES, c.registry)} with REGISTRY_USERNAME / REGISTRY_TOKEN."
    return [f"Target: container on {o.label_of(o.CONTAINER_RUNTIMES, c.runtime)} from {o.label_of(o.CONTAINER_BASE_IMAGES, c.base_image)}, exposing port {c.expose_port}, built for {o.label_of(o.MULTI_ARCH, c.multi_arch)} from a multi-stage Dockerfile. {push} Run as a non-root user with a HEALTHCHECK."]


def interface_lines(config: ProjectConfig) -> list[str]:
    ui = config.ui
    if ui.surfaces == ["api"]:
        lines = ["Surfaces: API only. Build no user interface."]
    else:
        lines = [f"Surfaces: {', '.join(o.label_of(o.SURFACES, s) for s in ui.surfaces)}."]
    if "cli" in ui.surfaces:
        lines.append("CLI: `--help` on every command, output that pipes cleanly, and a non-zero exit code on failure.")
    if ui.locale == "externalized":
        lines.append("Language: every user-facing string lives in locale files and is looked up by key, so adding a language is translation only.")
    else:
        lines.append("Language: one language; user-facing text may be written inline.")
    if config.has_visual_ui():
        lines.append("Accessibility: every control has an accessible label, everything works from the keyboard, and text meets WCAG AA contrast.")
    return lines


def domain_active(config: ProjectConfig) -> bool:
    s = config.stack
    return config.target.kind == "vercel" and s.domain_source != "none" and bool((s.domain_name or "").strip())


def email_line(config: ProjectConfig) -> str:
    s = config.stack
    if s.email_provider == "resend":
        return "Email: send transactional mail through Resend's HTTP API with EMAIL_API_KEY behind one `send_email` function; templates live in the repo."
    profile = s.email_aws_profile or "default"
    region = f" --region {s.email_aws_region.strip()}" if (s.email_aws_region or "").strip() else ""
    domain = (s.domain_name or "").strip() if domain_active(config) else ""
    sender = (s.email_from or "").strip() or (f"no-reply@{domain}" if domain else "")
    if domain:
        identity = (
            f"Create the sender yourself with `aws sesv2 create-email-identity --email-identity {domain} --profile {profile}{region}` (Easy DKIM), "
            f"publish the three DKIM CNAME records it returns in the same DNS zone as the domain, and send from `{sender}`."
        )
    elif sender:
        identity = f"Create the sender yourself with `aws sesv2 create-email-identity --email-identity {sender} --profile {profile}{region}`; tell the user to click the verification link SES emails to that address."
    else:
        identity = "Ask for a sender address, then create it with `aws sesv2 create-email-identity` and the same profile."
    runtime = " On Vercel, create an IAM user limited to `ses:SendEmail` and set its keys with `vercel env add`; the local profile does not exist there." if config.target.kind == "vercel" else ""
    return (
        f"Email: send transactional mail through Amazon SES v2 behind one `send_email` function, using AWS profile `{profile}` locally (no keys in `.env`). {identity} "
        f"New SES accounts start in the sandbox: check `aws sesv2 get-account --profile {profile}{region}` and tell the user how to request production access if needed.{runtime} Templates live in the repo."
    )


def domain_line(config: ProjectConfig) -> str:
    s = config.stack
    name = (s.domain_name or "").strip()
    apex = ".".join(name.split(".")[-2:])
    finish = f"Do this last, after the first production deploy succeeds: run `vercel domains add {name}`, then confirm `vercel domains inspect {name}` reports a valid configuration and `curl -sI https://{name}` answers from the app."
    if s.domain_source == "vercel":
        return f"Domain: `{name}` is already in the user's Vercel account (check `vercel domains ls`). Vercel DNS is authoritative, so no records need hand-editing. {finish}"
    profile = s.domain_aws_profile or "default"
    return (
        f"Domain: `{name}` is hosted in Route 53 (profile `{profile}`). Find the zone with `aws route53 list-hosted-zones-by-name --dns-name {apex} --profile {profile}`. "
        f"Do not touch registration or nameservers. {finish} Then UPSERT the record Vercel asks for with `aws route53 change-resource-record-sets` "
        f"(apex: A to the IP shown by `vercel domains inspect`, normally 76.76.21.21; subdomain: CNAME to the target shown there, normally cname.vercel-dns.com), and re-run the inspect until it is valid."
    )


def build_lines(config: ProjectConfig) -> list[str]:
    s = config.stack
    lines = [f"Backend: {o.label_of(o.BACKENDS, s.backend)} ({o.description_of(o.BACKENDS, s.backend)})"]
    if s.frontend != "none" or config.has_visual_ui():
        lines.append(f"Frontend: {o.label_of(o.FRONTENDS, s.frontend)} ({o.description_of(o.FRONTENDS, s.frontend)})")
    if s.frontend in o.WEB_FRONTENDS:
        lines.append(f"Styling: {o.label_of(o.STYLING, s.styling)} ({o.description_of(o.STYLING, s.styling)})")
    storage = {"vercel": "Vercel Blob", "aws": "S3"}.get(config.target.kind, "a local `uploads/` directory outside the web root")
    if config.data.cache == "redis":
        queue = f"a Redis-backed queue ({'RQ' if s.backend == 'python' else 'BullMQ'})"
    else:
        queue = "a jobs table polled by a worker process"
    integration_lines = {
        "stripe": "Stripe: create Checkout sessions server-side with STRIPE_SECRET_KEY and fulfil orders only from a signature-verified webhook (add STRIPE_WEBHOOK_SECRET to `.env` once the endpoint exists).",
        "email": email_line(config),
        "uploads": f"File uploads: enforce size and content-type limits on the server, store objects in {storage}, and serve them through short-lived signed URLs.",
        "jobs": f"Background jobs: run slow work outside the request on {queue}, with retries, backoff, and idempotent handlers.",
        "realtime": "Realtime: push updates over WebSockets (server-sent events when one-way is enough), authenticated with the same session as HTTP.",
    }
    lines += [integration_lines[i] for i in s.integrations]
    if domain_active(config):
        lines.append(domain_line(config))
    return lines


def data_lines(config: ProjectConfig) -> list[str]:
    d = config.data
    lines: list[str] = []
    if d.store == "none":
        lines.append("Data: no database; keep state in files or memory.")
    else:
        connection = {
            "sqlite": "a file path from `DATABASE_PATH` (default `data/app.db`)",
            "postgres": "`DATABASE_URL`",
            "supabase": "`SUPABASE_URL` and `SUPABASE_KEY` (service key on the server only) with row-level security on every table",
        }[d.store]
        if d.access == "sql":
            access = "plain parameterized SQL in a small repository layer"
        elif config.stack.backend == "python":
            access = "SQLAlchemy 2.0 models and Alembic migrations"
        elif "typescript" in config.languages():
            access = "Prisma models and `prisma migrate`"
        else:
            access = "the platform's standard ORM"
        lines.append(f"Data: {o.label_of(o.DATA_STORES, d.store)} through {connection}, accessed with {access}.")
        if config.target.kind == "vercel" and d.store in ("postgres", "supabase"):
            apply = "Apply them through the Supabase or Neon integration and keep a matching rollback."
        else:
            apply = "Also write each one as a plain SQL file the user runs by hand; never change the schema at startup."
        lines.append(f"Migrations: every schema change is a numbered migration in `migrations/`. {apply}")
        if d.tenancy == "workspace":
            lines.append("Tenancy: every table carries `workspace_id`, every query filters by the caller's workspace, and a test proves one workspace cannot read another's rows.")
        if d.seed:
            lines.append("Seed: a `seed` script fills a fresh database with realistic sample data for development.")
    if d.cache == "redis":
        lines.append("Cache: Redis through `REDIS_URL` for caching and rate limits.")
    return lines


def runtime_lines(config: ProjectConfig) -> list[str]:
    lines = target_lines(config)
    if config.target.health_check and config.target.kind != "app_store":
        check = " and a database check" if config.data.store != "none" else ""
        lines.append(f"Health: `GET /health` returns 200 with the app version{check}; deploy probes and container HEALTHCHECKs use it.")
    if config.logs.traces:
        lines.append("Tracing: OpenTelemetry auto-instrumentation exports traces and metrics over OTLP to `OTEL_EXPORTER_OTLP_ENDPOINT`.")
    return lines + logs_lines(config)


def quality_lines(config: ProjectConfig) -> list[str]:
    q = config.quality
    gates: list[str] = []
    units = config.unit_frameworks()
    if units:
        gates.append(f"Unit and API tests with {' and '.join(o.label_of(o.UNIT_TESTS, u) for u in units)}.")
    if config.has_web_ui() and q.browser == "playwright":
        gates.append("Playwright end-to-end tests that walk every main user flow in a real browser.")
    linters = config.linters()
    if linters:
        gates.append(f"Lint and format with {' and '.join(o.label_of(o.LINTERS, x) for x in linters)}.")
    checkers = [tool for lang, tool in (("python", "mypy for Python"), ("typescript", "`tsc --noEmit` for TypeScript")) if lang in config.languages()]
    if q.typecheck and checkers:
        gates.append(f"Type check with {' and '.join(checkers)}.")
    if q.coverage_percent:
        gates.append(f"Line coverage of at least {q.coverage_percent}%.")
    if not gates:
        return ["Quality gates: none requested."]
    where = "CI runs every gate on each push and a failing gate blocks the merge" if has_ci(config) else "run every gate locally before each commit"
    return [f"Quality gates (new behavior ships with a test; {where}):"] + [f"  - {g}" for g in gates]


def persona_lines(config: ProjectConfig) -> list[str]:
    p = config.personas
    if not p.presets and not p.custom:
        return []
    lines = [
        f"User personas ({o.label_of(o.AUTHZ_MODELS, p.authorization).lower()}). Store the persona on the account, enforce it on every API route "
        "with a single authorization dependency, hide UI the persona cannot use, and add tests proving each persona is denied what it should not do:"
    ]
    lines += [f"  - {o.label_of(o.PERSONAS, pid)}: {next(x.description for x in o.PERSONAS if x.id == pid)}" for pid in p.presets]
    for entry in p.custom:
        name, _, rights = entry.partition(":")
        lines.append(f"  - {name.strip()}: {rights.strip() or 'define its permissions'}")
    if p.default_persona:
        lines.append(f"  - New sign-ups get {o.label_of(o.PERSONAS, p.default_persona)}." + (" The first account becomes Owner." if "owner" in p.presets and p.default_persona != "owner" else ""))
    if config.auth.providers == ["none"]:
        lines.append("  - Personas require sign-in: add local email + password accounts even though no Auth provider was chosen.")
    return lines


def logs_lines(config: ProjectConfig) -> list[str]:
    logs = config.logs
    if not logs.destinations:
        return []
    lines = ["Logging (Python `logging` module, one handler per destination on the root logger; timestamps in America/New_York):"]

    def rate(dest) -> str:
        if not dest.rate_limit_per_sec:
            return ""
        burst = dest.burst or dest.rate_limit_per_sec * 2
        return f", token-bucket filter {dest.rate_limit_per_sec}/s burst {burst}"

    for name in logs.destinations:
        if name == "file":
            f = logs.file
            if f.rotation_mode == "size":
                rotation = f"RotatingFileHandler maxBytes={f.max_bytes} backupCount={f.backup_count}"
            elif f.rotation_mode == "timed":
                rotation = f"TimedRotatingFileHandler when='{f.when}' backupCount={f.backup_count}"
            else:
                rotation = "FileHandler (no rotation)"
            lines.append(f"  - File `{f.path}`: {rotation}, level {f.level}, format {o.label_of(o.LOG_FORMATS, f.format)}{rate(f)}.")
        elif name == "stdout":
            s = logs.stdout
            lines.append(f"  - Stdout: StreamHandler(sys.stdout), level {s.level}, format {o.label_of(o.LOG_FORMATS, s.format)}{rate(s)}.")
        elif name == "syslog":
            s = logs.syslog
            lines.append(f"  - Syslog: SysLogHandler address `{s.address}` over {s.socktype.upper()}, facility {s.facility}, level {s.level}, format {o.label_of(o.LOG_FORMATS, s.format)}{rate(s)}.")
        elif name == "rest_api":
            r = logs.rest_api
            lines.append(
                f"  - REST API: QueueHandler + QueueListener posting JSON batches of {r.batch_size} (or every {r.flush_interval_sec}s) to LOG_ENDPOINT "
                f"with Bearer LOG_API_TOKEN; queue cap {r.max_queue} records, payload cap {r.max_payload_bytes} bytes, retry with backoff; level {r.level}{rate(r)}."
            )
        elif name == "database":
            d = logs.database
            cap = f", max {d.max_rows} rows" if d.max_rows else ""
            lines.append(f"  - Database: {o.label_of(o.DB_LOG_ENGINES, d.engine)} table `{d.table}` (ts, level, logger, file, line, func, message, extra JSON) behind a QueueHandler; delete rows older than {d.retention_days} days{cap}; level {d.level}{rate(d)}.")
    return lines


def docs_lines(config: ProjectConfig) -> list[str]:
    d = config.docs
    lines = []
    if d.files:
        lines.append(f"Documentation files: {', '.join(d.files)}.")
    if d.output_formats:
        lines.append(f"Docs delivered as: {', '.join(o.label_of(o.DOC_FORMATS, f) for f in d.output_formats)}.")
    lines.append(f"Draw application flows and architecture in {o.label_of(o.DIAGRAM_LANGUAGES, d.diagram_language)}.")
    if d.docs_site != "none":
        lines.append(f"Publish a docs site with {o.label_of(o.DOC_SITES, d.docs_site)}.")
    if config.has_http_api():
        prefix = " under `/v1`" if d.api_versioning == "url_v1" else ""
        lines.append(f"API: JSON routes{prefix}; list endpoints use {o.label_of(o.PAGINATION, d.pagination).lower()} pagination ({o.description_of(o.PAGINATION, d.pagination)})")
    if d.license == "proprietary":
        lines.append("License: proprietary, all rights reserved; add no open-source LICENSE file.")
    else:
        lines.append(f"License: {o.label_of(o.LICENSES, d.license)}; add the LICENSE file and set it in the package metadata.")
    if d.releases == "semver":
        lines.append("Releases: tag `vMAJOR.MINOR.PATCH`, publish release notes from CHANGELOG.md, and attach any built binaries.")
    return lines


def standing_rules(config: ProjectConfig) -> list[str]:
    rules = ["Engineering rules:", "  - Validate every input at the boundary and reject what does not parse."]
    if config.has_http_api():
        rules += [
            "  - Errors return JSON `{\"code\": ..., \"message\": ...}` with the matching HTTP status; never leak stack traces.",
            "  - CORS allows only the origins listed in `CORS_ORIGINS`.",
        ]
    rules += [
        "  - Read secrets only from the environment; never hardcode names or commit credentials.",
        "  - Add no infrastructure beyond what Data and Ship above describe.",
        "  - Commit and push after each change.",
    ]
    return rules


def render_context(items: list[ContextItem]) -> str:
    blocks: list[str] = []
    for item in items:
        if item.kind == "link":
            blocks.append(f"- Link: <{item.value}>")
        elif item.kind == "api-doc":
            blocks.append(f"- API documentation: <{item.value}>")
        else:
            path = Path(item.value)
            text = None
            try:
                if path.is_file() and path.stat().st_size <= INLINE_LIMIT:
                    text = path.read_text(encoding="utf-8")
            except (OSError, UnicodeDecodeError):
                text = None
            if text is None:
                blocks.append(f"- Document: `{item.value}`")
            else:
                blocks.append(f"### {path.name}\n\nSource: `{item.value}`\n\n````\n{text.strip()}\n````")
    return "\n\n".join(blocks)


def compile_prompt(config: ProjectConfig, request: PromptRequest, ids: IdentitySummary | None = None) -> str:
    ids = ids or detect()
    sections = [f"# {request.title}", "## Project configuration"]
    bullets: list[str] = []
    bullets += scm_lines(config, ids)
    bullets += auth_lines(config)
    bullets += persona_lines(config)
    bullets += interface_lines(config)
    bullets += data_lines(config)
    bullets += quality_lines(config)
    bullets += build_lines(config)
    bullets += runtime_lines(config)
    bullets += docs_lines(config)
    names = env_names(config, ids)
    if names:
        bullets.append(
            "Secrets and settings are provided in a gitignored `.env` (never hardcode or commit them; read them with python-dotenv or the platform's env store): "
            + ", ".join(f"`{n}`" for n in names)
        )
    bullets += standing_rules(config)
    sections.append("\n".join(b if b.startswith("  ") else f"- {b}" for b in bullets))

    if config.has_visual_ui():
        theme = THEME_BY_ID[config.ui.theme]
        ui = [theme.markdown(), "", f"Density: {o.label_of(o.DENSITY, config.ui.density)}."]
        if config.ui.accent_override:
            ui.append(f"Replace the theme accent with {config.ui.accent_override}.")
        ui.append("Generate a custom favicon that matches the theme and the app's purpose.")
        sections += ["## UI design", "\n".join(ui)]

    body = request.body.strip()
    sections += ["## Instructions", body or "_No instructions yet._"]
    if request.context:
        sections += ["## Context", render_context(request.context)]
    return "\n\n".join(sections) + "\n"
